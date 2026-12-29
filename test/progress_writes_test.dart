/// Progress writes must not lose a transition or pretend a failed write worked.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/data/database/daos/srs_dao.dart';
import 'package:original_bible/data/database/daos/user_data_dao.dart';
import 'package:original_bible/data/database/reader_progress.dart';
import 'package:original_bible/data/database/user_database_helper.dart';
import 'package:original_bible/features/paths/daily_session.dart';
import 'package:original_bible/features/settings/settings_provider.dart';
import 'package:original_bible/shared/utils/reader_mode.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CountingStore extends InMemorySharedPreferencesStore {
  _CountingStore(super.data) : super.withData();

  int writes = 0;
  final List<String> keys = [];

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    writes++;
    keys.add(key);
    return super.setValue(valueType, key, value);
  }
}

class _FailingKeyStore extends InMemorySharedPreferencesStore {
  _FailingKeyStore(super.data, this.failKeys) : super.withData();
  final List<String> failKeys;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failKeys.any(key.contains)) return false;
    return super.setValue(valueType, key, value);
  }
}




class _FailingProgressStore extends ReaderProgressStore {
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<String?> readOrThrow(String key) async => null;
  @override
  Future<bool> write(String key, String value) async => false;
}

class _DelayedProgressStore extends ReaderProgressStore {
  Completer<bool> firstWrite = Completer<bool>();
  bool delayNext = false;
  final Map<String, String> values = {};

  void arm() {
    delayNext = true;
    firstWrite = Completer<bool>();
  }

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<bool> write(String key, String value) async {
    if (delayNext) {
      delayNext = false;
      final ok = await firstWrite.future;
      if (ok) values[key] = value;
      return ok;
    }
    values[key] = value;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('aleph-progress-');
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride =
        '${temp.path}/user_data.db';
  });

  tearDown(() async {
    ReaderProgressStore.debugOverride = null;
    await UserDatabaseHelper.instance.close();
    UserDatabaseHelper.debugDatabasePathOverride = null;
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  group('SRS writes', () {
    test('two concurrent reviews both land and keep a coherent log', () async {
      final dao = SrsDao();
      final before = await dao.countReviews();

      await Future.wait([
        dao.recordReview('H7001', isCorrect: true),
        dao.recordReview('H7001', isCorrect: true),
      ]);

      expect(await dao.countReviews(), before + 2);
      final progress = (await dao.getProgress('H7001'))!;
      expect(progress.exposureCount, 2);
      expect(progress.repetitions, greaterThanOrEqualTo(2));
      final db = await UserDatabaseHelper.instance.database;
      final rows = await db.query(
        'srs_reviews',
        where: 'strongs_id = ?',
        whereArgs: ['H7001'],
        orderBy: 'id ASC',
      );
      expect(rows, hasLength(2));
      // The second review saw the state the first one wrote.
      expect((rows.last['repetitions_before'] as num).toInt(), 1);
    });

    test('a failed review log rolls the progress change back and throws',
        () async {
      final dao = SrsDao();
      final db = await UserDatabaseHelper.instance.database;
      await db.execute('DROP TABLE srs_reviews');

      await expectLater(
        dao.recordReview('H7002', isCorrect: true),
        throwsA(isA<DatabaseException>()),
      );
      expect(await dao.getProgress('H7002'), isNull);
    });

    test('markKnown and a concurrent review keep both changes', () async {
      final dao = SrsDao();
      for (var i = 0; i < 12; i++) {
        final key = 'H71$i';
        await Future.wait([
          dao.markKnown(key, now: DateTime(2026, 11, 13, 9)),
          dao.recordReview(key, isCorrect: true),
        ]);
        final row = (await dao.getProgress(key))!;
        expect(
          row.masteryScore,
          greaterThanOrEqualTo(kReaderModeMasterySuppression),
          reason: 'markKnown was lost for $key',
        );
        expect(row.exposureCount, greaterThanOrEqualTo(1),
            reason: 'the review was lost for $key');
      }
    });
  });

  group('bookmark writes', () {
    test('two concurrent toggles cancel each other instead of both adding',
        () async {
      final dao = UserDataDAO();
      final results = await Future.wait([
        dao.toggleBookmark('GEN.1.1'),
        dao.toggleBookmark('GEN.1.1'),
      ]);
      expect(results, [true, false]);
      expect(await dao.isBookmarked('GEN.1.1'), isFalse);
    });
  });

  group('streak', () {
    test('a backwards clock keeps a live streak', () {
      expect(
        nextStreak(lastDay: '2026-10-02', count: 5, today: DateTime(2026, 10, 1)),
        5,
      );
    });

    test('legacy v1.0.9 streak keys are read', () async {
      SharedPreferences.setMockInitialValues({
        'streakCount': 4,
        'streakLastDay': '2026-10-01',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(readStreak(prefs), (count: 4, day: '2026-10-01'));
    });

    test('completing today writes one record and keeps a future day', () async {
      final store = _CountingStore({
        'flutter.streakCount': 4,
        'flutter.streakLastDay': '2999-01-01',
      });
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      final notifier = StreakNotifier();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await notifier.completeToday();
      notifier.dispose();

      expect(store.writes, 0);
      final db = await UserDatabaseHelper.instance.database;
      final rows = await db.query(kReaderProgressTable);
      expect(rows.single['key'], kProgressStreak);
      final record = jsonDecode(rows.single['value'] as String) as Map;
      expect(record['count'], 4);
      expect(record['day'], '2999-01-01');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('streakRecord'), isNull);
    });
  });

  group('reading position', () {
    test('v1.0.9 position keys are read', () async {
      SharedPreferences.setMockInitialValues({
        'lastReadBook': 'EXO',
        'lastReadChapter': 7,
        'verse:EXO:7': 12,
      });
      final prefs = await SharedPreferences.getInstance();
      final position = readReadingPosition(prefs);
      expect(position.book, 'EXO');
      expect(position.chapter, 7);
      expect(position.verse, 12);
    });

    test('setLastRead stores book, chapter and verse in one write', () async {
      final store = _CountingStore({});
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      for (var i = 0; i < 50 && !notifier.state.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      store.writes = 0;
      store.keys.clear();

      await notifier.setLastRead('JHN', 3, verse: 16);

      expect(store.writes, 0);
      final db = await UserDatabaseHelper.instance.database;
      final rows = await db.query(
        kReaderProgressTable,
        where: 'key = ?',
        whereArgs: [kProgressReadingPosition],
      );
      final decoded = jsonDecode(rows.single['value'] as String) as Map;
      expect(decoded, {'book': 'JHN', 'chapter': 3, 'verse': 16});

      final restored = SettingsNotifier();
      addTearDown(restored.dispose);
      for (var i = 0; i < 50 && !restored.state.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(restored.state.lastReadBook, 'JHN');
      expect(restored.state.lastReadChapter, 3);
      expect(restored.state.lastReadVerse, 16);
    });
  });
  group('failed writes are not reported as success', () {
    test('reading position reverts when the preference write fails', () async {
      ReaderProgressStore.debugOverride = _FailingProgressStore();
      SharedPreferencesStorePlatform.instance = _FailingKeyStore(
        {},
        ['readingPosition'],
      );
      SharedPreferences.resetStatic();
      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      for (var i = 0; i < 50 && !notifier.state.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final before = notifier.state;

      expect(await notifier.setLastRead('JHN', 3, verse: 16), isFalse);
      expect(notifier.state.lastReadBook, before.lastReadBook);
      expect(notifier.state.lastReadChapter, before.lastReadChapter);
      expect(notifier.state.lastReadVerse, before.lastReadVerse);

      final remembered = await notifier.rememberVerse(
        before.lastReadBook,
        before.lastReadChapter,
        9,
      );
      expect(remembered, isFalse);
      expect(notifier.state.lastReadVerse, before.lastReadVerse);
    });

    test('streak keeps its old state when the preference write fails',
        () async {
      ReaderProgressStore.debugOverride = _FailingProgressStore();
      SharedPreferencesStorePlatform.instance = _FailingKeyStore(
        {'flutter.streakCount': 4, 'flutter.streakLastDay': '2999-01-01'},
        ['streakRecord'],
      );
      SharedPreferences.resetStatic();
      final notifier = StreakNotifier();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(notifier.state, 4);

      expect(await notifier.completeToday(), isFalse);
      expect(notifier.state, 4);
      notifier.dispose();
    });
  });

  group('reading position failures', () {
    test('same-chapter setLastRead reports failure when the verse write fails',
        () async {
      ReaderProgressStore.debugOverride = _FailingProgressStore();
      SharedPreferencesStorePlatform.instance = _FailingKeyStore(
        {'flutter.lastReadBook': 'PSA', 'flutter.lastReadChapter': 119},
        ['readingPosition'],
      );
      SharedPreferences.resetStatic();
      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      for (var i = 0; i < 50 && !notifier.state.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      expect(await notifier.setLastRead('PSA', 119, verse: 137), isFalse);
      expect(notifier.state.lastReadVerse, 1);
    });

    test('an older failed write does not roll back a newer verse', () async {
      final progress = _DelayedProgressStore();
      ReaderProgressStore.debugOverride = progress;
      SharedPreferences.setMockInitialValues({});
      final notifier = SettingsNotifier();
      addTearDown(notifier.dispose);
      for (var i = 0; i < 50 && !notifier.state.isLoaded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // Seed a saved position first.
      expect(await notifier.setLastRead('PSA', 119), isTrue);
      progress.arm();

      final older = notifier.rememberVerse('PSA', 119, 5);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final newer = notifier.rememberVerse('PSA', 119, 6);
      expect(await newer, isTrue);
      progress.firstWrite.complete(false);
      expect(await older, isFalse);
      expect(notifier.state.lastReadVerse, 6);
    });
  });

}
