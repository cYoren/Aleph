/// The released v1.0.9 database shape (user_version 6) is read, exported and
/// deleted without any migration step.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/core/reader_data.dart';
import 'package:original_bible/core/review_reminder.dart';
import 'package:original_bible/data/database/daos/srs_dao.dart';
import 'package:original_bible/data/database/user_database_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';


class _FakeReminderPlatform implements ReviewReminderPlatform {
  @override
  Future<bool> initialize(void Function(String route) onOpen) async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<bool> cancel() async => true;
  @override
  Future<bool> schedule({
    required DateTime when,
    required String title,
    required String body,
    required String payload,
  }) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('aleph-v109-');
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = '${temp.path}/user_data.db';
    SharedPreferences.setMockInitialValues({
      'usageSharingEnabled': true,
      'analyticsDistinctId': 'reader-1',
      'lastReadBook': 'EXO',
      'lastReadChapter': 7,
      'streakCount': 4,
      'streakLastDay': '2026-12-28',
    });
    ReviewReminder.resetForTesting();
    ReviewReminder.debugPlatform = _FakeReminderPlatform();
    await ReviewReminder.init((_) {});
  });

  tearDown(() async {
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = null;
    if (await temp.exists()) await temp.delete(recursive: true);
    ReviewReminder.resetForTesting();
  });

  test('v1.0.9 rows survive the upgrade and are exported and deleted',
      () async {
    final path = '${temp.path}/user_data.db';
    // Exact schema from the v1.0.9 tag, user_version 6.
    final v109 = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 6,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE bookmarks (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              verse_id TEXT NOT NULL UNIQUE,
              created_at INTEGER NOT NULL,
              collection_name TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_bookmarks_verse_id ON bookmarks(verse_id)',
          );
          await db.execute('''
            CREATE TABLE notes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              verse_id TEXT NOT NULL,
              content TEXT NOT NULL,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE highlights (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              verse_id TEXT NOT NULL,
              color TEXT NOT NULL,
              created_at INTEGER NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE reading_progress (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              plan_id TEXT NOT NULL,
              day_number INTEGER NOT NULL,
              completed_at INTEGER,
              UNIQUE(plan_id, day_number)
            )
          ''');
          await db.execute('''
            CREATE TABLE srs_progress (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              strongs_id TEXT NOT NULL UNIQUE,
              exposure_count INTEGER NOT NULL DEFAULT 0,
              mastery_score REAL NOT NULL DEFAULT 0.0,
              next_review_at INTEGER NOT NULL,
              last_reviewed_at INTEGER NOT NULL,
              repetitions INTEGER NOT NULL DEFAULT 0,
              easiness REAL NOT NULL DEFAULT 2.5,
              interval_days REAL NOT NULL DEFAULT 0.0,
              fsrs_stability REAL,
              fsrs_difficulty REAL,
              fsrs_state INTEGER NOT NULL DEFAULT 1,
              fsrs_step INTEGER,
              fsrs_reps INTEGER NOT NULL DEFAULT 0,
              fsrs_lapses INTEGER NOT NULL DEFAULT 0,
              fsrs_floor_pending INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.execute('''
            CREATE TABLE srs_reviews (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              strongs_id TEXT NOT NULL,
              reviewed_at INTEGER NOT NULL,
              grade INTEGER NOT NULL,
              rating INTEGER,
              repetitions_before INTEGER NOT NULL DEFAULT 0,
              easiness_before REAL NOT NULL DEFAULT 2.5,
              interval_before REAL NOT NULL DEFAULT 0.0,
              stability_before REAL,
              difficulty_before REAL,
              elapsed_days REAL
            )
          ''');
          await db.execute('''
            CREATE TABLE memorization_passages (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              book_id TEXT NOT NULL,
              chapter INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              repetitions INTEGER NOT NULL DEFAULT 0,
              easiness REAL NOT NULL DEFAULT 2.5,
              interval_days REAL NOT NULL DEFAULT 0.0,
              mastery_score REAL NOT NULL DEFAULT 0.0,
              next_review_at INTEGER NOT NULL,
              last_practiced_at INTEGER,
              UNIQUE(book_id, chapter)
            )
          ''');
        },
      ),
    );
    await v109.insert('bookmarks', {
      'verse_id': 'JHN.3.16',
      'created_at': 50,
    });
    await v109.insert('srs_progress', {
      'strongs_id': 'G26',
      'exposure_count': 2,
      'mastery_score': 0.4,
      'next_review_at': 500,
      'last_reviewed_at': 400,
      'repetitions': 2,
      'easiness': 2.6,
      'interval_days': 6.0,
      'fsrs_state': 2,
      'fsrs_reps': 2,
    });
    await v109.insert('srs_reviews', {
      'strongs_id': 'G26',
      'reviewed_at': 400,
      'grade': 1,
      'rating': 3,
    });
    await v109.close();

    UserDatabaseHelper.debugDatabasePathOverride = path;
    final progress = await SrsDao().getProgress('G26');
    expect(progress, isNotNull);
    expect(progress!.exposureCount, 2);
    expect(progress.masteryScore, 0.4);

    final service = ReaderDataService(temporaryDirectory: () async => temp);
    final exported = await service.buildExport();
    final tables = exported['tables'] as Map<String, Object?>;
    expect(
      (tables['bookmarks'] as List).single,
      containsPair('verse_id', 'JHN.3.16'),
    );
    expect(
      (tables['srs_reviews'] as List).single,
      containsPair('strongs_id', 'G26'),
    );

    final deleted = await service.deleteAll();
    expect(deleted.success, isTrue, reason: deleted.failedParts.join(', '));
    expect(await SrsDao().getProgress('G26'), isNull);
  });
}
