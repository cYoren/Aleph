/// The bundled database is repaired from the app bundle when broken or
/// incomplete, and its version comes from the content packed into the build.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/core/free_space.dart';
import 'package:original_bible/data/database/database_mobile.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _tables = {'books', 'verses'};
const _minimums = {'books': 1, 'verses': 2};

Future<Uint8List> _makeDb(
  String filePath, {
  int books = 1,
  int verses = 2,
  String marker = 'bundled',
}) async {
  final file = File(filePath);
  if (await file.exists()) await file.delete();
  final db = await openDatabase(
    filePath,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, version) async {
        await db.execute('CREATE TABLE books (id INTEGER PRIMARY KEY, name TEXT)');
        await db.execute(
          'CREATE TABLE verses (id INTEGER PRIMARY KEY, book_id INTEGER, text TEXT)',
        );
      },
    ),
  );
  for (var i = 0; i < books; i++) {
    await db.insert('books', {'id': i + 1, 'name': 'book-$marker'});
  }
  for (var i = 0; i < verses; i++) {
    await db.insert('verses', {'id': i + 1, 'book_id': 1, 'text': '$marker-$i'});
  }
  await db.close();
  return file.readAsBytes();
}

String _manifestFor(Uint8List dbBytes) => jsonEncode({
  'format': 1,
  'sha256': sha256.convert(dbBytes).toString(),
  'size': dbBytes.length,
});

BundledDatabaseInstaller _installer({
  required String directory,
  required Future<Uint8List> Function() loadAsset,
  required Future<String> Function() loadManifest,
  Future<int?> Function()? freeBytes,
}) {
  return BundledDatabaseInstaller(
    directory: directory,
    loadAsset: loadAsset,
    loadManifest: loadManifest,
    requiredTables: _tables,
    minimumRows: _minimums,
    freeBytes: freeBytes,
  );
}

Future<Map<String, Object?>> _readDb(String filePath) async {
  final db = await openDatabase(
    filePath,
    readOnly: true,
    singleInstance: false,
  );
  try {
    final books = await db.rawQuery('SELECT name FROM books ORDER BY id');
    final verses = await db.rawQuery('SELECT text FROM verses ORDER BY id');
    return {
      'books': books.map((r) => r['name']).toList(),
      'verses': verses.map((r) => r['text']).toList(),
    };
  } finally {
    await db.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory temp;
  late Directory work;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('aleph-bundled-');
    work = Directory('${temp.path}/work')..createSync();
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('unpacks to a temporary file, verifies it and replaces in one step',
      () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    var loads = 0;
    final installer = _installer(
      directory: installDir,
      loadAsset: () async {
        loads++;
        return gz;
      },
      loadManifest: () async => _manifestFor(source),
    );

    final path = await installer.ensureInstalled('bible.db');

    expect(loads, 1);
    expect(path, '$installDir/bible.db');
    expect(await File('$path.part').exists(), isFalse);
    expect(
      await File('$path.version').readAsString(),
      sha256.convert(source).toString(),
    );
    expect(await _readDb(path), {
      'books': ['book-bundled'],
      'verses': ['bundled-0', 'bundled-1'],
    });

    // Second launch with the current stamp and a valid copy does not unpack.
    await installer.ensureInstalled('bible.db');
    expect(loads, 1);
  });

  test('repairs a truncated copy that still lists every table', () async {
    final source = await _makeDb('${work.path}/source.db');
    final truncated = await _makeDb(
      '${work.path}/truncated.db',
      verses: 1,
      marker: 'truncated',
    );
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    await Directory(installDir).create(recursive: true);
    final dbPath = '$installDir/bible.db';
    await File(dbPath).writeAsBytes(truncated);
    // Simulates a copy with the current stamp and all table names.
    await File(
      '$dbPath.version',
    ).writeAsString(sha256.convert(source).toString());

    var loads = 0;
    final installer = _installer(
      directory: installDir,
      loadAsset: () async {
        loads++;
        return gz;
      },
      loadManifest: () async => _manifestFor(source),
    );

    final path = await installer.ensureInstalled('bible.db');

    expect(loads, 1);
    expect(await _readDb(path), {
      'books': ['book-bundled'],
      'verses': ['bundled-0', 'bundled-1'],
    });
  });

  test('repairs a corrupt file from the bundle', () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    await Directory(installDir).create(recursive: true);
    final dbPath = '$installDir/bible.db';
    await File(dbPath).writeAsBytes(List<int>.filled(source.length, 7));
    await File(
      '$dbPath.version',
    ).writeAsString(sha256.convert(source).toString());

    final installer = _installer(
      directory: installDir,
      loadAsset: () async => gz,
      loadManifest: () async => _manifestFor(source),
    );

    await installer.ensureInstalled('bible.db');
    expect(await _readDb(dbPath), {
      'books': ['book-bundled'],
      'verses': ['bundled-0', 'bundled-1'],
    });
  });

  test('repairing the bundled database never touches user_data.db', () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    await Directory(installDir).create(recursive: true);
    final userDbPath = '$installDir/user_data.db';
    final userDb = await openDatabase(
      userDbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute(
            'CREATE TABLE srs_progress (strongs_id TEXT PRIMARY KEY, mastery REAL)',
          );
        },
      ),
    );
    await userDb.insert('srs_progress', {
      'strongs_id': 'H430',
      'mastery': 0.9,
    });
    await userDb.close();
    final userBytes = await File(userDbPath).readAsBytes();

    final dbPath = '$installDir/bible.db';
    await File(dbPath).writeAsBytes(List<int>.filled(10, 1));
    final installer = _installer(
      directory: installDir,
      loadAsset: () async => gz,
      loadManifest: () async => _manifestFor(source),
    );

    await installer.ensureInstalled('bible.db');

    expect(await File(userDbPath).readAsBytes(), userBytes);
    final reopened = await openDatabase(
      userDbPath,
      readOnly: true,
      singleInstance: false,
    );
    try {
      final rows = await reopened.query('srs_progress');
      expect(rows, [
        {'strongs_id': 'H430', 'mastery': 0.9},
      ]);
    } finally {
      await reopened.close();
    }
  });

  test('a stamp write failure does not throw or force a recopy loop', () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    await Directory(installDir).create(recursive: true);
    // Make the stamp path a directory so writing the stamp always fails.
    await Directory('$installDir/bible.db.version').create();
    var loads = 0;
    final installer = _installer(
      directory: installDir,
      loadAsset: () async {
        loads++;
        return gz;
      },
      loadManifest: () async => _manifestFor(source),
    );

    final path = await installer.ensureInstalled('bible.db');
    expect(loads, 1);
    await installer.ensureInstalled('bible.db');
    expect(loads, 1, reason: 'the valid copy must not be unpacked again');
    expect(await _readDb(path), {
      'books': ['book-bundled'],
      'verses': ['bundled-0', 'bundled-1'],
    });
  });

  test('a new manifest hash replaces the previous database content', () async {
    final oldDb = await _makeDb('${work.path}/old.db', marker: 'old');
    final newDb = await _makeDb('${work.path}/new.db', marker: 'new');
    final oldGz = Uint8List.fromList(gzip.encode(oldDb));
    final newGz = Uint8List.fromList(gzip.encode(newDb));
    final installDir = '${temp.path}/app';
    var asset = oldGz;
    var manifest = _manifestFor(oldDb);
    var loads = 0;
    final installer = _installer(
      directory: installDir,
      loadAsset: () async {
        loads++;
        return asset;
      },
      loadManifest: () async => manifest,
    );

    final path = await installer.ensureInstalled('bible.db');
    expect((await _readDb(path))['books'], ['book-old']);

    // A new build ships a new database and its manifest, with no hand-bumped
    // version constant anywhere.
    asset = newGz;
    manifest = _manifestFor(newDb);
    await installer.ensureInstalled('bible.db');
    expect(loads, 2);
    expect((await _readDb(path))['books'], ['book-new']);
  });

  test('a corrupt asset fails loudly and leaves no partial copy', () async {
    final source = await _makeDb('${work.path}/source.db');
    final other = await _makeDb('${work.path}/other.db', marker: 'other');
    final gz = Uint8List.fromList(gzip.encode(other));
    final installDir = '${temp.path}/app';
    final installer = _installer(
      directory: installDir,
      loadAsset: () async => gz,
      loadManifest: () async => _manifestFor(source),
    );

    await expectLater(
      installer.ensureInstalled('bible.db'),
      throwsA(
        isA<BundledDatabaseException>().having(
          (e) => e.reason,
          'reason',
          'checksum-mismatch',
        ),
      ),
    );
    expect(await File('$installDir/bible.db').exists(), isFalse);
    expect(await File('$installDir/bible.db.part').exists(), isFalse);
  });
  test('checks free space before unpacking and names the failure', () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    var loads = 0;
    final installer = _installer(
      directory: installDir,
      loadAsset: () async {
        loads++;
        return gz;
      },
      loadManifest: () async => _manifestFor(source),
      freeBytes: () async =>
          source.length + kBundledDatabaseHeadroomBytes - 1,
    );

    await expectLater(
      installer.ensureInstalled('bible.db'),
      throwsA(
        isA<BundledDatabaseException>().having(
          (e) => e.reason,
          'reason',
          'insufficient-space',
        ),
      ),
    );
    expect(loads, 0, reason: 'must not read the 78 MB asset without space');
    expect(await File('$installDir/bible.db').exists(), isFalse);
  });

  test('unpacks when enough free space is reported', () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    final installer = _installer(
      directory: installDir,
      loadAsset: () async => gz,
      loadManifest: () async => _manifestFor(source),
      freeBytes: () async => source.length + kBundledDatabaseHeadroomBytes,
    );
    await installer.ensureInstalled('bible.db');
    expect(await File('$installDir/bible.db').exists(), isTrue);
  });

  test('freeDiskBytes reports a positive free space on this platform', () async {
    final bytes = await freeDiskBytes(temp.path);
    if (Platform.isLinux || Platform.isMacOS || Platform.isAndroid || Platform.isIOS) {
      expect(bytes, isNotNull);
      expect(bytes!, greaterThan(0));
    }
  });

  test('replacement counts the existing database in the free-space check',
      () async {
    final source = await _makeDb('${work.path}/source.db');
    final gz = Uint8List.fromList(gzip.encode(source));
    final installDir = '${temp.path}/app';
    await Directory(installDir).create(recursive: true);
    final dbPath = '$installDir/bible.db';
    await File(dbPath).writeAsBytes(List<int>.filled(source.length, 1));
    final required =
        source.length + source.length + kBundledDatabaseHeadroomBytes;
    var loads = 0;
    final installer = _installer(
      directory: installDir,
      loadAsset: () async {
        loads++;
        return gz;
      },
      loadManifest: () async => _manifestFor(source),
      freeBytes: () async => required - 1,
    );
    await expectLater(
      installer.ensureInstalled('bible.db'),
      throwsA(
        isA<BundledDatabaseException>().having(
          (e) => e.reason,
          'reason',
          'insufficient-space',
        ),
      ),
    );
    expect(loads, 0);
  });

}
