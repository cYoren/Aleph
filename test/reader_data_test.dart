/// Export and delete cover everything the reader owns, and report failure.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/core/reader_data.dart';
import 'package:original_bible/core/review_reminder.dart';
import 'package:original_bible/data/database/user_database_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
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


class _NoClearStore extends InMemorySharedPreferencesStore {
  _NoClearStore(super.data) : super.withData();

  @override
  Future<bool> clear() async => false;

  @override
  Future<bool> clearWithPrefix(String prefix) async => false;

  @override
  Future<bool> remove(String key) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('aleph-reader-data-');
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride =
        '${temp.path}/user_data.db';
    SharedPreferences.setMockInitialValues({
      'appLanguage': 'pt',
      'hasCompletedOnboarding': true,
      'usageSharingEnabled': true,
      'analyticsDistinctId': 'reader-1',
      'aiExplainEnabled': true,
      'aiExplainQuota': jsonEncode({'day': '2026-12-29', 'used': 3}),
      'reviewReminderEnabled': true,
      // v1.0.9 keys still present on an upgraded install.
      'lastReadBook': 'EXO',
      'lastReadChapter': 7,
      'verse:EXO:7': 12,
      'streakCount': 4,
      'streakLastDay': '2026-12-28',
      'firstRunLaunchAt': 1000,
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

  Future<void> seed() async {
    final db = await UserDatabaseHelper.instance.database;
    await db.insert('bookmarks', {
      'verse_id': 'GEN.1.1',
      'created_at': 100,
      'collection_name': 'favourites',
    });
    await db.insert('srs_progress', {
      'strongs_id': 'H430',
      'exposure_count': 3,
      'mastery_score': 0.5,
      'next_review_at': 200,
      'last_reviewed_at': 150,
      'repetitions': 2,
      'easiness': 2.5,
      'interval_days': 6.0,
      'fsrs_state': 2,
      'fsrs_reps': 2,
      'fsrs_lapses': 0,
      'fsrs_floor_pending': 0,
    });
    await db.insert('srs_reviews', {
      'strongs_id': 'H430',
      'reviewed_at': 150,
      'grade': 1,
      'rating': 3,
    });
    await db.insert('memorization_passages', {
      'book_id': 'PSA',
      'chapter': 23,
      'created_at': 100,
      'next_review_at': 300,
    });
    await db.insert('notes', {
      'verse_id': 'GEN.1.1',
      'content': 'note',
      'created_at': 100,
      'updated_at': 100,
    });
    await db.insert('highlights', {
      'verse_id': 'GEN.1.1',
      'color': 'yellow',
      'created_at': 100,
    });
    await db.insert('reading_progress', {
      'plan_id': 'plan',
      'day_number': 1,
      'completed_at': 100,
    });
    await db.update(
      'reader_progress',
      {'value': '{"count":12,"day":"2026-12-29"}'},
      where: "key = 'streak'",
    );
  }

  test('export is versioned and carries every table and preference', () async {
    await seed();
    final service = ReaderDataService(temporaryDirectory: () async => temp);
    final now = DateTime.utc(2026, 12, 29, 12);
    final document = await service.buildExport(now: now);

    expect(document['format'], 'aleph-reader-export');
    expect(document['formatVersion'], 1);
    expect(document['exportedAt'], '2026-12-29T12:00:00.000Z');
    final tables = document['tables'] as Map<String, Object?>;
    expect((tables['bookmarks'] as List).single, containsPair('verse_id', 'GEN.1.1'));
    expect((tables['srs_progress'] as List).single, containsPair('strongs_id', 'H430'));
    expect((tables['srs_reviews'] as List).single, containsPair('strongs_id', 'H430'));
    expect((tables['memorization_passages'] as List).single, containsPair('book_id', 'PSA'));
    expect((tables['notes'] as List).single, containsPair('content', 'note'));
    expect((tables['highlights'] as List).single, containsPair('color', 'yellow'));
    expect((tables['reading_progress'] as List).single, containsPair('plan_id', 'plan'));
    expect(
      tables['reader_progress'] as List,
      contains(containsPair('key', 'streak')),
    );
    final prefs = document['preferences'] as Map<String, Object?>;
    expect(prefs['usageSharingEnabled'], isTrue);
    expect(prefs['analyticsDistinctId'], 'reader-1');
    expect(prefs['streakCount'], 4);
    expect(prefs['lastReadBook'], 'EXO');
    expect(prefs['aiExplainQuota'], contains('"used":3'));

    final stale = File('${temp.path}/aleph-reader-data-20200101-000000.json');
    await stale.writeAsString('old export');
    final file = await service.export(directory: temp, now: now);
    expect(await stale.exists(), isFalse);
    expect(file.path, endsWith('aleph-reader-data-20261229-120000.json'));
    final decoded = jsonDecode(await file.readAsString()) as Map;
    expect(decoded['formatVersion'], 1);
    expect((decoded['tables'] as Map)['bookmarks'], hasLength(1));
  });

  test('delete removes database rows, preferences and identity, and repeats',
      () async {
    await seed();
    final service = ReaderDataService(temporaryDirectory: () async => temp);

    final first = await service.deleteAll();
    expect(first.success, isTrue, reason: first.failedParts.join(', '));

    final db = await UserDatabaseHelper.instance.database;
    for (final table in kReaderDataTables) {
      final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM $table');
      expect(rows.first['n'], 0, reason: '$table still has rows');
    }
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
    expect(prefs.getString('analyticsDistinctId'), isNull);

    final second = await service.deleteAll();
    expect(second.success, isTrue);
  });

  test('a failed delete reports the part that failed and can be retried',
      () async {
    await seed();
    final db = await UserDatabaseHelper.instance.database;
    await db.execute('''
      CREATE TRIGGER block_bookmark_delete BEFORE DELETE ON bookmarks
      BEGIN SELECT RAISE(ABORT, 'blocked'); END
    ''');
    final service = ReaderDataService(temporaryDirectory: () async => temp);

    final failed = await service.deleteAll();
    expect(failed.success, isFalse);
    expect(failed.failedParts, contains('database'));
    expect(await db.query('bookmarks'), isNotEmpty);

    await db.execute('DROP TRIGGER block_bookmark_delete');
    final retried = await service.deleteAll();
    expect(retried.success, isTrue, reason: retried.failedParts.join(', '));
    expect(await db.query('bookmarks'), isEmpty);
  });
  test('delete all removes temporary export files', () async {
    await seed();
    final service = ReaderDataService(temporaryDirectory: () async => temp);
    final file = await service.export(directory: temp);
    expect(await file.exists(), isTrue);

    final result = await service.deleteAll();
    expect(result.success, isTrue, reason: result.failedParts.join(', '));
    expect(await file.exists(), isFalse);
  });

  test('delete all leaves database rows when preferences cannot be cleared',
      () async {
    await seed();
    final db = await UserDatabaseHelper.instance.database;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('legacyProgress', 'keep');

    // A store whose clear and remove both fail.
    SharedPreferencesStorePlatform.instance = _NoClearStore({
      'flutter.legacyProgress': 'keep',
      'flutter.streakCount': 5,
    });
    SharedPreferences.resetStatic();
    final service = ReaderDataService(temporaryDirectory: () async => temp);
    final failed = await service.deleteAll();
    expect(failed.success, isFalse);
    expect(failed.failedParts, contains('settings'));
    // Database rows were not deleted, so the next start cannot resurrect a
    // mixture: the delete simply did not happen yet.
    expect(await db.query('bookmarks'), isNotEmpty);
    expect(await db.query('reader_progress'), isNotEmpty);

    // Retry with working preferences succeeds.
    SharedPreferences.setMockInitialValues({});
    final retried = await service.deleteAll();
    expect(retried.success, isTrue, reason: retried.failedParts.join(', '));
    expect(await db.query('bookmarks'), isEmpty);
    expect(await db.query('reader_progress'), isEmpty);
  });

}
