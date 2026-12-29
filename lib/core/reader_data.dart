/// Export and delete of everything the reader owns.
///
/// The format is documented in `docs/READER_DATA.md`. Version 1 is a JSON
/// object with `format`, `formatVersion`, `exportedAt`, `appVersion`, `tables`
/// and `preferences`. Import is deliberately not part of this file.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database/user_database_helper.dart';
import 'posthog.dart';
import 'review_reminder.dart';
import 'usage_events.dart';

const String kReaderDataExportFormat = 'aleph-reader-export';
const int kReaderDataExportVersion = 1;

/// Every table that holds reader-created data in `user_data.db`.
const List<String> kReaderDataTables = [
  'bookmarks',
  'srs_progress',
  'srs_reviews',
  'memorization_passages',
  'notes',
  'highlights',
  'reading_progress',
  'reader_progress',
];

final readerDataServiceProvider = Provider<ReaderDataService>(
  (ref) => ReaderDataService(),
);

class ReaderDataDeletion {
  const ReaderDataDeletion({required this.failedParts});

  final List<String> failedParts;

  bool get success => failedParts.isEmpty;
}

class ReaderDataService {
  ReaderDataService({Future<Directory> Function()? temporaryDirectory})
    : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  final Future<Directory> Function() _temporaryDirectory;

  /// Builds the versioned export document. Pure with respect to the app's
  /// storage: it only reads.
  Future<Map<String, Object?>> buildExport({DateTime? now}) async {
    final db = await UserDatabaseHelper.instance.database;
    final tables = <String, List<Map<String, Object?>>>{};
    for (final table in kReaderDataTables) {
      final exists = await db.rawQuery(
        "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
        [table],
      );
      if (exists.isEmpty) continue;
      final rows = await db.query(table);
      tables[table] = rows
          .map((row) => Map<String, Object?>.from(row))
          .toList(growable: false);
    }
    final prefs = await SharedPreferences.getInstance();
    final preferences = <String, Object?>{};
    for (final key in prefs.getKeys()) {
      preferences[key] = prefs.get(key);
    }
    return {
      'format': kReaderDataExportFormat,
      'formatVersion': kReaderDataExportVersion,
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'appVersion': kAnalyticsAppVersion,
      'tables': tables,
      'preferences': preferences,
    };
  }

  /// Writes the export to a JSON file the reader can share or save.
  Future<File> export({Directory? directory, DateTime? now}) async {
    final targetDir = directory ?? await _temporaryDirectory();
    await targetDir.create(recursive: true);
    // Old exports contain notes, preferences and the analytics identity; do
    // not let them accumulate in temporary storage.
    try {
      await for (final entity in targetDir.list()) {
        final name = path.basename(entity.path);
        if (entity is File &&
            name.startsWith('aleph-reader-data-') &&
            name.endsWith('.json')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
    final stamp = (now ?? DateTime.now()).toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    final name =
        'aleph-reader-data-${stamp.year}${two(stamp.month)}${two(stamp.day)}'
        '-${two(stamp.hour)}${two(stamp.minute)}${two(stamp.second)}.json';
    final file = File(path.join(targetDir.path, name));
    final document = await buildExport(now: now);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(document),
      flush: true,
    );
    return file;
  }

  Future<void> share(File file, {Rect? sharePositionOrigin}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        sharePositionOrigin: sharePositionOrigin,
      ),
    );
  }

  /// Deletes all reader data. Every step reports its own failure so a partial
  /// delete is never presented as done, and running it again retries the rest.
  ///
  /// Preferences are cleared before the database rows: if preferences cannot
  /// be cleared, the database rows are left alone too, so the next start
  /// cannot migrate the old preference progress back.
  Future<ReaderDataDeletion> deleteAll() async {
    final failed = <String>[];
    UsageEvents.cancelInFlight();
    UsageEvents.clearPendingMilestones();

    try {
      final cancelled = await ReviewReminder.cancelPending();
      if (!cancelled) failed.add('reminder');
    } catch (_) {
      failed.add('reminder');
    }

    var settingsCleared = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      var cleared = await prefs.clear();
      if (!cleared) {
        for (final key in prefs.getKeys().toList()) {
          if (!await prefs.remove(key)) cleared = false;
        }
      }
      try {
        await prefs.reload();
      } catch (_) {}
      if (prefs.getKeys().isNotEmpty) cleared = false;
      settingsCleared = cleared;
      if (!cleared) failed.add('settings');
    } catch (_) {
      failed.add('settings');
    }

    try {
      final dir = await _temporaryDirectory();
      if (await dir.exists()) {
        await for (final entity in dir.list()) {
          final name = path.basename(entity.path);
          if (entity is File &&
              name.startsWith('aleph-reader-data-') &&
              name.endsWith('.json')) {
            await entity.delete();
          }
        }
      }
    } catch (_) {
      failed.add('exports');
    }

    if (settingsCleared) {
      try {
        final db = await UserDatabaseHelper.instance.database;
        await db.transaction((txn) async {
          for (final table in kReaderDataTables) {
            final exists = await txn.rawQuery(
              "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
              [table],
            );
            if (exists.isNotEmpty) await txn.delete(table);
          }
          final hasSequence = await txn.rawQuery(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name = 'sqlite_sequence'",
          );
          if (hasSequence.isNotEmpty) {
            final placeholders = kReaderDataTables.map((_) => '?').join(',');
            await txn.delete(
              'sqlite_sequence',
              where: 'name IN ($placeholders)',
              whereArgs: kReaderDataTables,
            );
          }
          for (final table in kReaderDataTables) {
            final exists = await txn.rawQuery(
              "SELECT 1 FROM sqlite_master WHERE type='table' AND name = ?",
              [table],
            );
            if (exists.isEmpty) continue;
            final rows = await txn.rawQuery('SELECT COUNT(*) AS n FROM $table');
            if (((rows.first['n'] as num?)?.toInt() ?? 0) != 0) {
              throw StateError('$table still has rows');
            }
          }
        });
      } catch (_) {
        failed.add('database');
      }
    }

    try {
      if (!await clearAnalyticsIdentity()) failed.add('analytics');
    } catch (_) {
      failed.add('analytics');
    }

    ReviewReminder.clearCachedFailure();
    return ReaderDataDeletion(failedParts: failed);
  }
}
