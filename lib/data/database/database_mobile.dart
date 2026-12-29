import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:original_bible/core/free_space.dart';
import 'package:original_bible/shared/utils/async_once.dart';

/// The database ships gzip-compressed to keep the app bundle small; the
/// uncompressed form is written to the device on first launch.
const String kBundledDatabaseAsset = 'assets/bible.db.gz';

/// Tiny build-time manifest written by `scripts/prepare_bible_db.py`.
///
/// It carries the SHA-256 and byte size of the exact database packed into the
/// app, so the bundled database version is tied to the content in the build
/// instead of a hand-bumped number someone can forget to change.
const String kBundledDatabaseManifestAsset = 'assets/bible_manifest.json';

/// Extra room kept free beyond the unpacked database during an unpack.
const int kBundledDatabaseHeadroomBytes = 32 * 1024 * 1024;

/// Tables every usable bundled database must have.
const Set<String> kRequiredBundledTables = {
  'books',
  'verses',
  'translations',
  'translation_verses',
  'translation_ref_map',
  'words',
  'lexicon',
  'cross_references',
  'syntax_trees',
  // The depth layers. A stale install that lacks one of these would show a
  // sheet or a pane with nothing in it and report no error, which is the
  // defect PAPERCUTS records for cross-references.
  'lexicon_senses',
  'lexicon_roots',
  'textual_variants',
};

/// Minimum rows for a complete release database. A truncated copy that still
/// lists every table fails here instead of being trusted forever.
const Map<String, int> kMinimumBundledRows = {
  'books': 66,
  'verses': 31000,
  'translations': 8,
  'words': 600000,
  'lexicon': 13000,
  'syntax_trees': 1,
};

/// A named failure while preparing or checking the bundled database, so the
/// UI can tell a reader what went wrong instead of a bare exception.
class BundledDatabaseException implements Exception {
  const BundledDatabaseException(this.reason, [this.cause]);

  final String reason;
  final Object? cause;

  @override
  String toString() =>
      'BundledDatabaseException($reason${cause == null ? '' : ': $cause'})';
}

class BundledDatabaseManifest {
  const BundledDatabaseManifest({
    required this.sha256,
    required this.size,
    this.format = 1,
  });

  final int format;
  final String sha256;
  final int size;

  factory BundledDatabaseManifest.parse(String source) {
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) {
        throw const FormatException('manifest is not an object');
      }
      final format = decoded['format'];
      final hash = decoded['sha256'];
      final size = decoded['size'];
      if (format != 1 ||
          hash is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash) ||
          size is! int ||
          size <= 0) {
        throw const FormatException('manifest fields are invalid');
      }
      return BundledDatabaseManifest(format: format, sha256: hash, size: size);
    } on BundledDatabaseException {
      rethrow;
    } catch (e) {
      throw BundledDatabaseException('manifest-invalid', e);
    }
  }
}

/// Installs and verifies `bible.db` next to the reader's own `user_data.db`.
///
/// Only the bundled database files are touched here. The reader database is a
/// different file and is never opened, hashed, deleted or replaced.
class BundledDatabaseInstaller {
  BundledDatabaseInstaller({
    required this.directory,
    required this.loadAsset,
    required this.loadManifest,
    this.requiredTables = kRequiredBundledTables,
    this.minimumRows = kMinimumBundledRows,
    this.offIsolateRunner = _runOffIsolate,
    this.freeBytes,
  });

  final String directory;
  final Future<Uint8List> Function() loadAsset;
  final Future<String> Function() loadManifest;
  final Set<String> requiredTables;
  final Map<String, int> minimumRows;
  final OffIsolateRunner offIsolateRunner;
  final Future<int?> Function()? freeBytes;

  /// Returns the usable database path, repairing or unpacking it when needed.
  Future<String> ensureInstalled(String fileName) async {
    final manifest = BundledDatabaseManifest.parse(await loadManifest());
    final dbFilePath = path.join(directory, fileName);
    final stampFile = File('$dbFilePath.version');

    final existing = await _inspect(dbFilePath, manifest);
    if (existing) {
      final stamp = await _readStamp(stampFile);
      if (stamp == manifest.sha256) return dbFilePath;
      // The stamp can be missing or stale after an update, or because a
      // previous stamp write failed. Hash the existing copy to see whether it
      // already is the content in this build before paying for a recopy.
      final existingHash = await _hashFile(dbFilePath);
      if (existingHash == manifest.sha256) {
        await _writeStampBestEffort(stampFile, manifest.sha256);
        return dbFilePath;
      }
    }

    await _unpackAndReplace(dbFilePath, manifest, stampFile);
    return dbFilePath;
  }

  Future<void> _unpackAndReplace(
    String dbFilePath,
    BundledDatabaseManifest manifest,
    File stampFile,
  ) async {
    final dir = Directory(path.dirname(dbFilePath));
    await dir.create(recursive: true);
    final tempPath = '$dbFilePath.part';
    final tempFile = File(tempPath);
    try {
      final available = await freeBytes?.call();
      var existingBytes = 0;
      try {
        final existing = File(dbFilePath);
        if (await existing.exists()) existingBytes = (await existing.stat()).size;
      } catch (_) {}
      if (available != null &&
          available <
              manifest.size + existingBytes + kBundledDatabaseHeadroomBytes) {
        throw const BundledDatabaseException('insufficient-space');
      }
      if (await tempFile.exists()) await tempFile.delete();
      final bytes = await loadAsset();
      await unpackGzipBytes(bytes, tempPath, runOffIsolate: offIsolateRunner);

      final actualHash = await _hashFile(tempPath);
      if (actualHash != manifest.sha256) {
        throw const BundledDatabaseException('checksum-mismatch');
      }
      final tempStat = await tempFile.stat();
      if (tempStat.size != manifest.size) {
        throw const BundledDatabaseException('size-mismatch');
      }
      if (!await _inspect(tempPath, manifest, fullIntegrity: true)) {
        throw const BundledDatabaseException('unpacked-copy-invalid');
      }

      // One step from the reader's point of view: the old copy stays in place
      // until the new one is complete and verified, and the rename replaces it
      // atomically on the platforms this app ships on.
      try {
        await tempFile.rename(dbFilePath);
      } catch (_) {
        final target = File(dbFilePath);
        if (await target.exists()) await target.delete();
        await tempFile.rename(dbFilePath);
      }
      // The stamp is only a fast-path hint now. A failed write must not turn a
      // good unpack into a failed launch or force a recopy on the next launch.
      await _writeStampBestEffort(stampFile, manifest.sha256);
    } on BundledDatabaseException {
      await _deleteQuietly(tempFile);
      rethrow;
    } catch (e) {
      await _deleteQuietly(tempFile);
      throw BundledDatabaseException('unpack-failed', e);
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<bool> _inspect(
    String dbFilePath,
    BundledDatabaseManifest manifest, {
    bool fullIntegrity = false,
  }) async {
    final file = File(dbFilePath);
    if (!await file.exists()) return false;
    try {
      if ((await file.stat()).size != manifest.size) return false;
      final db = await openDatabase(
        dbFilePath,
        readOnly: true,
        singleInstance: false,
      );
      try {
        final check = await db.rawQuery(
          fullIntegrity ? 'PRAGMA integrity_check(1)' : 'PRAGMA quick_check(1)',
        );
        final verdict = check.isEmpty ? null : check.first.values.first;
        if (verdict != 'ok') return false;
        final tableRows = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table'",
        );
        final existingTables = tableRows
            .map((row) => row['name']?.toString() ?? '')
            .where((name) => name.isNotEmpty)
            .toSet();
        if (requiredTables.difference(existingTables).isNotEmpty) return false;
        for (final entry in minimumRows.entries) {
          final rows = await db.rawQuery(
            'SELECT COUNT(*) AS n FROM ${entry.key}',
          );
          final count = (rows.first['n'] as num?)?.toInt() ?? 0;
          if (count < entry.value) return false;
        }
      } finally {
        await db.close();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('Bundled database check failed: $e');
      return false;
    }
  }

  Future<String> _hashFile(String filePath) {
    return offIsolateRunner(() async {
      final sink = _DigestSink();
      final input = sha256.startChunkedConversion(sink);
      await for (final chunk in File(filePath).openRead()) {
        input.add(chunk);
      }
      input.close();
      final digest = sink.value;
      if (digest == null) {
        throw const BundledDatabaseException('hash-failed');
      }
      return digest.toString();
    });
  }

  Future<String?> _readStamp(File stampFile) async {
    try {
      if (!await stampFile.exists()) return null;
      return (await stampFile.readAsString()).trim();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeStampBestEffort(File stampFile, String value) async {
    try {
      await stampFile.writeAsString(value, flush: true);
    } catch (e) {
      if (kDebugMode) debugPrint('Bundled database stamp write failed: $e');
    }
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static final AsyncOnce<Database> _databaseLoader = AsyncOnce<Database>();

  /// Test seam: when set, [database] returns this connection instead of the
  /// bundled asset. Tests build a minimal in-memory schema to exercise the DAO
  /// against controlled rows.
  @visibleForTesting
  static Database? debugOverrideDatabase;

  /// Test seam: keep test installs out of the real databases directory.
  @visibleForTesting
  static String? debugDatabasesPathOverride;


  DatabaseHelper._init();

  Future<Database> get database async {
    final override = debugOverrideDatabase;
    if (override != null) return override;
    return _databaseLoader.getOrCreate(() => _initDB('bible.db'));
  }

  @visibleForTesting
  Future<void> resetForTesting() async {
    debugOverrideDatabase = null;
    debugDatabasesPathOverride = null;
    final database = _databaseLoader.valueOrNull;
    if (database != null && database.isOpen) {
      await database.close();
    }
    _databaseLoader.clear();
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = debugDatabasesPathOverride ?? await getDatabasesPath();
    final installer = BundledDatabaseInstaller(
      directory: dbPath,
      loadAsset: () async {
        final ByteData data = await rootBundle.load(kBundledDatabaseAsset);
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      },
      loadManifest: () => rootBundle.loadString(kBundledDatabaseManifestAsset),
      freeBytes: () => freeDiskBytes(dbPath),
    );
    final dbFilePath = await installer.ensureInstalled(fileName);
    return await openDatabase(dbFilePath, readOnly: true);
  }
}

/// Unpacks the bundled database into [targetPath], off the UI isolate.
///
/// The asset is ~78 MB compressed and ~234 MB on disk. Decompressing and writing
/// it on the main isolate blocks the Flutter UI for 2.5–4.1 s: Sentry ALEPH-1
/// and ALEPH-2 are exactly that, "App Hang Fully Blocked" on iPads, once per
/// fresh install. The bytes are handed to the isolate as
/// [TransferableTypedData] so the 78 MB is not copied a second time.
Future<void> unpackBundledDatabase(String targetPath) async {
  final ByteData data = await rootBundle.load(kBundledDatabaseAsset);
  final tempPath = '$targetPath.part';
  try {
    await unpackGzipBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      tempPath,
    );
    await File(tempPath).rename(targetPath);
  } catch (_) {
    try {
      if (await File(tempPath).exists()) await File(tempPath).delete();
    } catch (_) {}
    rethrow;
  }
}

/// Runs `action` somewhere other than the isolate that is painting the screen.
typedef OffIsolateRunner = Future<T> Function<T>(Future<T> Function() action);

/// The production runner, exposed so a test can prove it really is a different
/// isolate rather than trust the call site.
@visibleForTesting
OffIsolateRunner defaultOffIsolateRunner = _runOffIsolate;

Future<T> _runOffIsolate<T>(Future<T> Function() action) =>
    Isolate.run(action);

/// Writes the gunzipped [bytes] to [targetPath] in a background isolate.
///
/// Exposed for tests: it is the part that used to block the UI thread, and it
/// must produce the same file the streaming copy did.
@visibleForTesting
Future<void> unpackGzipBytes(
  Uint8List bytes,
  String targetPath, {
  OffIsolateRunner runOffIsolate = _runOffIsolate,
}) {
  final transferable = TransferableTypedData.fromList(<Uint8List>[bytes]);
  return runOffIsolate(() async {
    final compressed = Stream<List<int>>.value(
      transferable.materialize().asUint8List(),
    );
    await gzip.decoder.bind(compressed).pipe(File(targetPath).openWrite());
  });
}
