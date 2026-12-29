/// Android backup keeps progress in user_data.db while preferences stay out.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/core/reader_data.dart';
import 'package:original_bible/core/review_reminder.dart';
import 'package:original_bible/core/usage_events.dart';
import 'package:original_bible/data/database/reader_progress.dart';
import 'package:original_bible/data/database/user_database_helper.dart';
import 'package:original_bible/features/onboarding/first_run.dart';
import 'package:original_bible/features/paths/book_path.dart';
import 'package:original_bible/features/paths/daily_session.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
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

String _day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Future<void> _createV6Database(String path) async {
  final db = await databaseFactory.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 6, onCreate: (db, version) async {}),
  );
  await db.close();
}

Future<void> _waitUntil(bool Function() ready) async {
  for (var i = 0; i < 100; i++) {
    if (ready()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('condition not reached in time');
}


class _FailingProgressStore extends ReaderProgressStore {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<bool> write(String key, String value) async => false;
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

/// The database row is there, but the next read fails.
class _UnreadableOnceStore extends ReaderProgressStore {
  _UnreadableOnceStore(this.value);

  String value;
  bool failNextRead = false;

  @override
  Future<String?> readOrThrow(String key) async {
    if (failNextRead) {
      failNextRead = false;
      throw StateError('disk error');
    }
    return value;
  }

  @override
  Future<bool> write(String key, String next) async {
    value = next;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('aleph-backup-progress-');
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = '${temp.path}/user_data.db';
    ReviewReminder.resetForTesting();
    ReviewReminder.debugPlatform = _FakeReminderPlatform();
    await ReviewReminder.init((_) {});
  });

  tearDown(() async {
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = null;
    ReviewReminder.resetForTesting();
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('merge keeps the newest day, then the higher count', () {
    expect(
      mergeStreakValues(
        '{"count":10,"day":"2026-12-01"}',
        '{"count":3,"day":"2026-12-02"}',
      ),
      '{"count":3,"day":"2026-12-02"}',
    );
    expect(
      mergeStreakValues(
        '{"count":10,"day":"2026-12-02"}',
        '{"count":4,"day":"2026-12-02"}',
      ),
      '{"count":10,"day":"2026-12-02"}',
    );
    expect(
      mergeStreakValues(null, '{"count":7,"day":"2026-12-02"}'),
      '{"count":7,"day":"2026-12-02"}',
    );
  });

  test('upgrade from exact v1.0.9 preferences keeps the streak', () async {
    final today = _day(DateTime.now());
    SharedPreferences.setMockInitialValues({
      'streakCount': 200,
      'streakLastDay': today,
    });
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    UserDatabaseHelper.debugDatabasePathOverride = path;

    final notifier = StreakNotifier();
    addTearDown(notifier.dispose);
    await _waitUntil(() => notifier.state == 200);
    expect(notifier.state, 200);

    final db = await UserDatabaseHelper.instance.database;
    final rows = await db.query(kReaderProgressTable);
    expect(rows.single['key'], kProgressStreak);
    expect(
      rows.single['value'],
      '{"count":200,"day":"$today"}',
    );
    // The old preference value stays in place.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('streakCount'), 200);
  });

  test('new phone: database present, preferences empty keeps progress and '
      'starts consent off', () async {
    final today = _day(DateTime.now());
    final path = '${temp.path}/user_data.db';
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = path;
    final store = ReaderProgressStore();
    await store.write(
      kProgressStreak,
      '{"count":150,"day":"$today"}',
    );
    await store.write(kProgressActivePath, 'RUT');
    await store.write(
      kProgressReadingPosition,
      '{"book":"EXO","chapter":7,"verse":12}',
    );
    await store.write('firstRunLaunchAt', '1234567');
    await store.write('firstRunGreek', 'true');
    await UserDatabaseHelper.instance.close();

    // New phone: only the backed-up database came across.
    SharedPreferences.setMockInitialValues({});
    final streak = StreakNotifier();
    addTearDown(streak.dispose);
    await _waitUntil(() => streak.state == 150);
    expect(streak.state, 150);

    final settings = SettingsNotifier();
    addTearDown(settings.dispose);
    await _waitUntil(() => settings.state.isLoaded);
    expect(settings.state.aiExplainEnabled, isFalse);
    expect(settings.state.lastReadBook, 'EXO');
    expect(settings.state.lastReadChapter, 7);
    expect(settings.state.lastReadVerse, 12);

    final sharing = UsageSharingNotifier();
    addTearDown(sharing.dispose);
    await _waitUntil(() => sharing.state.loaded);
    expect(sharing.state.enabled, isFalse);

    final pathNotifier = ActivePathNotifier();
    addTearDown(pathNotifier.dispose);
    await _waitUntil(() => pathNotifier.state != null);
    expect(pathNotifier.state, 'RUT');

    final firstRun = FirstRunNotifier();
    addTearDown(firstRun.dispose);
    await _waitUntil(() => firstRun.state.isLoaded);
    expect(
      firstRun.state.launchedAt?.millisecondsSinceEpoch,
      1234567,
    );
    expect(firstRun.state.greek, isTrue);
  });

  test('interrupted migration falls back to preferences and retries', () async {
    final today = _day(DateTime.now());
    SharedPreferences.setMockInitialValues({
      'streakCount': 88,
      'streakLastDay': today,
    });
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    final raw = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(version: 6),
    );
    await raw.execute('''
      CREATE TABLE IF NOT EXISTS reader_progress (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await raw.execute('''
      CREATE TRIGGER block_progress BEFORE INSERT ON reader_progress
      BEGIN SELECT RAISE(ABORT, 'blocked'); END
    ''');
    await raw.close();
    UserDatabaseHelper.debugDatabasePathOverride = path;

    final first = StreakNotifier();
    addTearDown(first.dispose);
    await _waitUntil(() => first.state == 88);
    expect(first.state, 88, reason: 'must fall back, never show 0');

    final db = await UserDatabaseHelper.instance.database;
    expect(await db.query(kReaderProgressTable), isEmpty);
    await db.execute('DROP TRIGGER block_progress');
    await UserDatabaseHelper.instance.close();

    // Next start retries the migration.
    final second = StreakNotifier();
    addTearDown(second.dispose);
    await _waitUntil(() => second.state == 88);
    final rows = await (await UserDatabaseHelper.instance.database).query(
      kReaderProgressTable,
    );
    expect(rows, hasLength(1));
    expect(rows.single['value'], '{"count":88,"day":"$today"}');
  });

  test('migrates active path, reading position and learning milestones',
      () async {
    SharedPreferences.setMockInitialValues({
      'activePathBook': 'RUT',
      'lastReadBook': 'EXO',
      'lastReadChapter': 7,
      'verse:EXO:7': 12,
      'firstRunLaunchAt': 1111,
      'firstRunLettersAt': 2222,
      'firstRunVerseAt': 3333,
      'firstRunReviewAt': 4444,
      'firstRunGreek': true,
      'firstRunSkipped': false,
    });
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    UserDatabaseHelper.debugDatabasePathOverride = path;

    final db = await UserDatabaseHelper.instance.database;
    final rows = await db.query(kReaderProgressTable);
    final map = {for (final r in rows) r['key'] as String: r['value'] as String};
    expect(map[kProgressActivePath], 'RUT');
    expect(
      map[kProgressReadingPosition],
      '{"book":"EXO","chapter":7,"verse":12}',
    );
    expect(map['firstRunLaunchAt'], '1111');
    expect(map['firstRunLettersAt'], '2222');
    expect(map['firstRunVerseAt'], '3333');
    expect(map['firstRunReviewAt'], '4444');
    expect(map['firstRunGreek'], 'true');
    expect(map['firstRunSkipped'], 'false');
  });

  test('delete all leaves streak 0 and it stays 0 after restart', () async {
    final today = _day(DateTime.now());
    SharedPreferences.setMockInitialValues({
      'streakCount': 200,
      'streakLastDay': today,
      'activePathBook': 'RUT',
      'firstRunLaunchAt': 1234,
      'usageSharingEnabled': true,
      'analyticsDistinctId': 'reader-1',
    });
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    UserDatabaseHelper.debugDatabasePathOverride = path;

    final before = StreakNotifier();
    addTearDown(before.dispose);
    await _waitUntil(() => before.state == 200);
    expect(before.state, 200);

    final result = await ReaderDataService(temporaryDirectory: () async => temp).deleteAll();
    expect(result.success, isTrue, reason: result.failedParts.join(', '));
    final db = await UserDatabaseHelper.instance.database;
    expect(await db.query(kReaderProgressTable), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);

    final after = StreakNotifier();
    addTearDown(after.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(after.state, 0);

    // Restart: the old preference value must not migrate back.
    await UserDatabaseHelper.instance.close();
    final restarted = StreakNotifier();
    addTearDown(restarted.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(restarted.state, 0);
    final rows = await (await UserDatabaseHelper.instance.database).query(
      kReaderProgressTable,
    );
    expect(rows, isEmpty);
  });
  test('streak merge runs through the migration with an existing row',
      () async {
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    UserDatabaseHelper.debugDatabasePathOverride = path;
    final db = await UserDatabaseHelper.instance.database;
    await db.insert(
      kReaderProgressTable,
      {'key': kProgressStreak, 'value': '{"count":10,"day":"2026-12-01"}'},
    );
    await UserDatabaseHelper.instance.close();
    SharedPreferences.setMockInitialValues({
      'streakCount': 3,
      'streakLastDay': '2026-12-02',
    });
    final reopened = await UserDatabaseHelper.instance.database;
    final rows = await reopened.query(
      kReaderProgressTable,
      where: 'key = ?',
      whereArgs: [kProgressStreak],
    );
    expect(rows.single['value'], '{"count":3,"day":"2026-12-02"}');

    await reopened.update(
      kReaderProgressTable,
      {'value': '{"count":10,"day":"2026-12-02"}'},
      where: 'key = ?',
      whereArgs: [kProgressStreak],
    );
    await UserDatabaseHelper.instance.close();
    final third = await UserDatabaseHelper.instance.database;
    final rows2 = await third.query(kReaderProgressTable);
    expect(rows2.single['value'], '{"count":10,"day":"2026-12-02"}');
  });

  test('interrupted migration falls back for position, path and milestones',
      () async {
    SharedPreferences.setMockInitialValues({
      'activePathBook': 'RUT',
      'lastReadBook': 'EXO',
      'lastReadChapter': 7,
      'verse:EXO:7': 12,
      'firstRunLaunchAt': 5555,
    });
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    final raw = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(version: 6),
    );
    await raw.execute(
      'CREATE TABLE IF NOT EXISTS reader_progress (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
    await raw.execute(
      "CREATE TRIGGER block_progress BEFORE INSERT ON reader_progress BEGIN SELECT RAISE(ABORT, 'blocked'); END",
    );
    await raw.close();
    UserDatabaseHelper.debugDatabasePathOverride = path;

    final settings = SettingsNotifier();
    addTearDown(settings.dispose);
    await _waitUntil(() => settings.state.isLoaded);
    expect(settings.state.lastReadBook, 'EXO');
    expect(settings.state.lastReadChapter, 7);
    expect(settings.state.lastReadVerse, 12);

    final pathNotifier = ActivePathNotifier();
    addTearDown(pathNotifier.dispose);
    await _waitUntil(() => pathNotifier.state != null);
    expect(pathNotifier.state, 'RUT');

    final firstRun = FirstRunNotifier();
    addTearDown(firstRun.dispose);
    await _waitUntil(() => firstRun.state.isLoaded);
    expect(firstRun.state.launchedAt?.millisecondsSinceEpoch, 5555);

    final db = await UserDatabaseHelper.instance.database;
    await db.execute('DROP TRIGGER block_progress');
    await UserDatabaseHelper.instance.close();
    await UserDatabaseHelper.instance.database;
    final rows = await (await UserDatabaseHelper.instance.database).query(
      kReaderProgressTable,
    );
    final map = {for (final r in rows) r['key'] as String: r['value'] as String};
    expect(map[kProgressActivePath], 'RUT');
    expect(
      map[kProgressReadingPosition],
      '{"book":"EXO","chapter":7,"verse":12}',
    );
    expect(map['firstRunLaunchAt'], '5555');
  });

  test('first-run writes do not report success when the database fails',
      () async {
    SharedPreferences.setMockInitialValues({});
    ReaderProgressStore.debugOverride = _FailingProgressStore();
    addTearDown(() => ReaderProgressStore.debugOverride = null);
    final notifier = FirstRunNotifier();
    addTearDown(notifier.dispose);
    await notifier.touchLaunch();
    await notifier.chooseGreek(true);
    await notifier.skipLesson();
    expect(notifier.state.launchedAt, isNull);
    expect(notifier.state.greek, isFalse);
    expect(notifier.state.skipped, isFalse);
    expect(notifier.state.showLesson, isTrue);
  });

  test('failed delete all does not resurrect or report success after restart',
      () async {
    final today = _day(DateTime.now());
    SharedPreferences.setMockInitialValues({
      'streakCount': 200,
      'streakLastDay': today,
    });
    final path = '${temp.path}/user_data.db';
    await _createV6Database(path);
    UserDatabaseHelper.debugDatabasePathOverride = path;
    final db = await UserDatabaseHelper.instance.database;
    expect(await db.query(kReaderProgressTable), hasLength(1));

    SharedPreferencesStorePlatform.instance = _NoClearStore({
      'flutter.streakCount': 200,
      'flutter.streakLastDay': today,
    });
    SharedPreferences.resetStatic();
    final failed = await ReaderDataService(
      temporaryDirectory: () async => temp,
    ).deleteAll();
    expect(failed.success, isFalse);
    expect(failed.failedParts, contains('settings'));
    // Preferences failed to clear, so the database rows were not deleted.
    expect(await db.query(kReaderProgressTable), hasLength(1));

    await UserDatabaseHelper.instance.close();
    final restarted = StreakNotifier();
    addTearDown(restarted.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(restarted.state, 200, reason: 'delete did not complete, still truth');

    SharedPreferences.setMockInitialValues({});
    final retried = await ReaderDataService(
      temporaryDirectory: () async => temp,
    ).deleteAll();
    expect(retried.success, isTrue, reason: retried.failedParts.join(', '));
    await UserDatabaseHelper.instance.close();
    final zero = StreakNotifier();
    addTearDown(zero.dispose);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(zero.state, 0);
  });

  test('active path write failure keeps the previous state', () async {
    SharedPreferences.setMockInitialValues({});
    ReaderProgressStore.debugOverride = _FailingProgressStore();
    addTearDown(() => ReaderProgressStore.debugOverride = null);
    final notifier = ActivePathNotifier();
    addTearDown(notifier.dispose);
    await notifier.choose('RUT');
    expect(notifier.state, isNull);
  });

  test(
    'a failed read never replaces a newer streak with the old preference',
    () async {
      final now = DateTime.now();
      final yesterday = _day(DateTime(now.year, now.month, now.day - 1));
      SharedPreferences.setMockInitialValues({
        'streakRecord': encodeStreakRecord(5, '2026-01-01'),
      });
      final store = _UnreadableOnceStore(encodeStreakRecord(200, yesterday));
      ReaderProgressStore.debugOverride = store;
      addTearDown(() => ReaderProgressStore.debugOverride = null);
      final notifier = StreakNotifier();
      addTearDown(notifier.dispose);
      await _waitUntil(() => notifier.state == 200);

      store.failNextRead = true;
      expect(await notifier.completeToday(), isFalse);
      expect(store.value, encodeStreakRecord(200, yesterday));
      expect(notifier.state, 200);

      expect(await notifier.completeToday(), isTrue);
      expect(notifier.state, 201);
    },
  );
}
