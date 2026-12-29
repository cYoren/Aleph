/// Progress that must survive a phone change on Android.
///
/// Android backup keeps `user_data.db` and leaves the shared preferences file
/// out (consent switches and analytics identifiers live there). This table is
/// the part of the reader's history that belongs in the backup: streak,
/// active path, reading position and the learning milestones.
///
/// The migration from preferences is idempotent, runs on every start (so a
/// failed or interrupted copy is retried) and keeps the old preference values
/// untouched. Readers fall back to the preference value whenever the table has
/// no row yet, so a failed migration never shows 0.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm, Database;

import 'user_database_helper.dart';

const String kReaderProgressTable = 'reader_progress';

const String kProgressStreak = 'streak';
const String kProgressActivePath = 'activePath';
const String kProgressReadingPosition = 'readingPosition';

/// Learning milestones from the first-run on-ramp.
const List<String> kProgressFirstRunKeys = [
  'firstRunLaunchAt',
  'firstRunLettersAt',
  'firstRunVerseAt',
  'firstRunReviewAt',
  'firstRunGreek',
  'firstRunSkipped',
];

const List<String> kReaderProgressKeys = [
  kProgressStreak,
  kProgressActivePath,
  kProgressReadingPosition,
  ...kProgressFirstRunKeys,
];

/// Parses a stored streak value (`{"count":N,"day":"YYYY-MM-DD"}`).
({int count, String? day})? parseStreakRecord(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['count'] is int && decoded['day'] is String) {
      final count = decoded['count'] as int;
      final day = decoded['day'] as String;
      if (count >= 0 && DateTime.tryParse(day) != null) {
        return (count: count, day: day);
      }
    }
  } catch (_) {}
  return null;
}

String encodeStreakRecord(int count, String day) =>
    jsonEncode({'count': count, 'day': day});

/// Merges two valid streak records: the newest day wins; on the same day the
/// higher count wins. Invalid or missing values lose to a valid one.
String? mergeStreakValues(String? first, String? second) {
  final a = parseStreakRecord(first);
  final b = parseStreakRecord(second);
  if (a == null && b == null) return null;
  if (a == null) return encodeStreakRecord(b!.count, b.day!);
  if (b == null) return encodeStreakRecord(a.count, a.day!);
  final aDay = DateTime.parse(a.day!);
  final bDay = DateTime.parse(b.day!);
  if (aDay.isAfter(bDay)) return encodeStreakRecord(a.count, a.day!);
  if (bDay.isAfter(aDay)) return encodeStreakRecord(b.count, b.day!);
  return encodeStreakRecord(
    a.count >= b.count ? a.count : b.count,
    a.day!,
  );
}

/// Reading position stored in the database as `{"book":..,"chapter":..,"verse":..}`.
({String book, int chapter, int verse})? parseReadingPositionRecord(
  String? raw,
) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map &&
        decoded['book'] is String &&
        decoded['chapter'] is int &&
        decoded['verse'] is int) {
      return (
        book: decoded['book'] as String,
        chapter: decoded['chapter'] as int,
        verse: decoded['verse'] as int,
      );
    }
  } catch (_) {}
  return null;
}

String encodeReadingPositionRecord(String book, int chapter, int verse) =>
    jsonEncode({'book': book, 'chapter': chapter, 'verse': verse});

/// Reads the legacy/current preference keys for reading position, used both
/// for migration and as the fallback when the database row is absent.
({String book, int chapter, int verse})? readPreferenceReadingPosition(
  SharedPreferences prefs,
) {
  final raw = prefs.getString(kProgressReadingPosition);
  if (raw != null && raw.isNotEmpty) {
    final parsed = parseReadingPositionRecord(raw);
    if (parsed != null) return parsed;
  }
  final book = prefs.getString('lastReadBook');
  final chapter = prefs.getInt('lastReadChapter');
  if (book == null || chapter == null) return null;
  final verse = prefs.getInt('verse:$book:$chapter') ?? 1;
  return (book: book, chapter: chapter, verse: verse);
}

/// Reads the streak from preferences (current record key first, then the
/// v1.0.9 legacy pair `streakCount` / `streakLastDay`).
({int count, String? day}) readPreferenceStreak(SharedPreferences prefs) {
  final current = parseStreakRecord(prefs.getString('streakRecord'));
  if (current != null) return current;
  final legacyCount = prefs.getInt('streakCount') ?? 0;
  final legacyDay = prefs.getString('streakLastDay');
  return (count: legacyCount, day: legacyDay);
}

/// Copies reader progress from preferences into [kReaderProgressTable] in one
/// transaction. Safe to call on every start: existing rows win, except the
/// streak where the newest day and then the higher count win.
Future<void> migrateReaderProgressFromPreferences(Database db) async {
  final SharedPreferences prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {
    return;
  }
  final candidates = <String, String>{};

  final prefStreak = parseStreakRecord(
    prefs.getString('streakRecord'),
  );
  final legacyCount = prefs.getInt('streakCount');
  final legacyDay = prefs.getString('streakLastDay');
  String? prefStreakValue;
  if (prefStreak != null) {
    prefStreakValue = encodeStreakRecord(prefStreak.count, prefStreak.day!);
  } else if (legacyCount != null &&
      legacyCount >= 0 &&
      legacyDay != null &&
      DateTime.tryParse(legacyDay) != null) {
    prefStreakValue = encodeStreakRecord(legacyCount, legacyDay);
  }
  if (prefStreakValue != null) candidates[kProgressStreak] = prefStreakValue;

  final activePath = prefs.getString('activePathBook');
  if (activePath != null && activePath.isNotEmpty) {
    candidates[kProgressActivePath] = activePath;
  }

  final position = readPreferenceReadingPosition(prefs);
  if (position != null) {
    candidates[kProgressReadingPosition] = encodeReadingPositionRecord(
      position.book,
      position.chapter,
      position.verse,
    );
  }

  for (final key in kProgressFirstRunKeys) {
    if (!prefs.containsKey(key)) continue;
    final value = prefs.get(key);
    if (value != null) candidates[key] = value.toString();
  }

  if (candidates.isEmpty) return;

  await db.transaction((txn) async {
    final rows = await txn.query(kReaderProgressTable);
    final existing = <String, String>{
      for (final row in rows)
        row['key'] as String: (row['value'] as String?) ?? '',
    };
    for (final entry in candidates.entries) {
      if (entry.key == kProgressStreak) {
        final merged = mergeStreakValues(
          existing[kProgressStreak],
          entry.value,
        );
        if (merged != null && merged != existing[kProgressStreak]) {
          await txn.insert(
            kReaderProgressTable,
            {'key': kProgressStreak, 'value': merged},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      } else if (!existing.containsKey(entry.key)) {
        await txn.insert(
          kReaderProgressTable,
          {'key': entry.key, 'value': entry.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }
  });
}

/// Database-backed progress with a best-effort preference mirror.
///
/// The database is the source of truth for backup; the mirror keeps older app
/// versions and the pre-migration fallback readable and lets a failed database
/// write still survive locally until the next start retries the migration.
class ReaderProgressStore {
  ReaderProgressStore({UserDatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? UserDatabaseHelper.instance;

  static final ReaderProgressStore instance = ReaderProgressStore();

  final UserDatabaseHelper _dbHelper;

  Future<String?> read(String key) async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.query(
        kReaderProgressTable,
        where: 'key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isNotEmpty) return rows.first['value'] as String?;
    } catch (e) {
      if (kDebugMode) debugPrint('ReaderProgress read failed for $key: $e');
    }
    return null;
  }

  Future<bool> write(String key, String value) async {
    var saved = false;
    try {
      final db = await _dbHelper.database;
      await db.transaction((txn) async {
        await txn.insert(
          kReaderProgressTable,
          {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      });
      saved = true;
    } catch (e) {
      if (kDebugMode) debugPrint('ReaderProgress write failed for $key: $e');
    }
    final mirrored = await _mirrorPreference(key, value);
    return saved || mirrored;
  }

  Future<bool> remove(String key) async {
    var saved = false;
    try {
      final db = await _dbHelper.database;
      await db.delete(
        kReaderProgressTable,
        where: 'key = ?',
        whereArgs: [key],
      );
      saved = true;
    } catch (e) {
      if (kDebugMode) debugPrint('ReaderProgress remove failed for $key: $e');
    }
    final mirrored = await _mirrorPreference(key, null);
    return saved || mirrored;
  }

  Future<bool> _mirrorPreference(String key, String? value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (kProgressFirstRunKeys.contains(key)) {
        if (value == null) {
          return await prefs.remove(key);
        } else if (key == 'firstRunGreek' || key == 'firstRunSkipped') {
          return await prefs.setBool(key, value == 'true');
        } else {
          final parsed = int.tryParse(value);
          return parsed == null ? false : await prefs.setInt(key, parsed);
        }
      }
      final prefKey = switch (key) {
        kProgressActivePath => 'activePathBook',
        kProgressStreak => 'streakRecord',
        _ => key,
      };
      if (value == null || (key == kProgressActivePath && value.isEmpty)) {
        return await prefs.remove(prefKey);
      }
      return await prefs.setString(prefKey, value);
    } catch (_) {
      return false;
    }
  }
}
