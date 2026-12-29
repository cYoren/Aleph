import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// One Strong's number, several lexicon rows: the vocabulary deck and the
/// definition sheet must show the lemma the text actually uses, with its gloss.
/// Before, the last row SQLite returned won, so H1121 showed בְּנוֹ "beno" and
/// H1961 showed נִהְיָה "he will be" instead of בֵּן "son" and הָיָה "be".
Future<Database> _seed({bool withWords = true}) async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  for (final table in ['words', 'lexicon']) {
    await db.execute('DROP TABLE IF EXISTS $table');
  }
  await db.execute('''
    CREATE TABLE lexicon (
      lemma TEXT PRIMARY KEY,
      strongs_id TEXT,
      gloss TEXT NOT NULL,
      definition TEXT,
      part_of_speech TEXT,
      language TEXT,
      transliteration TEXT,
      pronunciation TEXT,
      extended_definition TEXT,
      extended_source TEXT
    )
  ''');
  // The dictionary form first and the rare inflected row after it, so that
  // "the last row SQLite returns wins" picks the wrong one.
  for (final row in [
    ['בֵּן', 'H1121', 'son', 'bēn'],
    ['בְּנוֹ', 'H1121', 'beno', 'bənô'],
    ['הָיָה', 'H1961', 'be', 'hāyāh'],
    ['נִהְיָה', 'H1961', 'he will be', 'nihyāh'],
  ]) {
    await db.insert('lexicon', {
      'lemma': row[0],
      'strongs_id': row[1],
      'gloss': row[2],
      'transliteration': row[3],
      'language': 'heb',
    });
  }
  if (withWords) {
    await db.execute('CREATE TABLE words (id INTEGER PRIMARY KEY, lemma TEXT)');
    var id = 0;
    Future<void> add(String lemma, int n) async {
      for (var i = 0; i < n; i++) {
        await db.insert('words', {'id': ++id, 'lemma': lemma});
      }
    }

    await add('בֵּן', 40);
    await add('בְּנוֹ', 2);
    await add('הָיָה', 30);
    await add('נִהְיָה', 3);
  }
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  tearDown(() async {
    await DatabaseHelper.instance.resetForTesting();
  });

  test('each Strong\'s number gets the lemma most of the text uses', () async {
    final db = await _seed();
    DatabaseHelper.debugOverrideDatabase = db;
    final entries = await BibleDAO().getLexiconEntriesForStrongs([
      'H1121',
      'H1961',
    ]);
    expect(entries['H1121']?.lemma, 'בֵּן');
    expect(entries['H1121']?.gloss, 'son');
    expect(entries['H1961']?.lemma, 'הָיָה');
    expect(entries['H1961']?.gloss, 'be');
    await db.close();
  });

  test('without a words table it still answers, one row per number', () async {
    final db = await _seed(withWords: false);
    DatabaseHelper.debugOverrideDatabase = db;
    final entries = await BibleDAO().getLexiconEntriesForStrongs(['H1121']);
    expect(entries.keys, ['H1121']);
    // Nothing to count, so the tie goes to the shorter lemma: never the
    // order SQLite happens to return.
    expect(entries['H1121']?.lemma, 'בֵּן');
    await db.close();
  });

  test(
    'a request longer than one SQL chunk still picks every headword',
    () async {
      final db = await _seed();
      // 1,200 more numbers, two rows each, the rarer row inserted last.
      await db.transaction((txn) async {
        for (var n = 5000; n < 6200; n++) {
          await txn.insert('lexicon', {
            'lemma': 'common$n',
            'strongs_id': 'H$n',
            'gloss': 'right',
            'language': 'heb',
          });
          await txn.insert('lexicon', {
            'lemma': 'rare$n',
            'strongs_id': 'H$n',
            'gloss': 'wrong',
            'language': 'heb',
          });
          await txn.insert('words', {'lemma': 'common$n'});
          await txn.insert('words', {'lemma': 'common$n'});
          await txn.insert('words', {'lemma': 'rare$n'});
        }
      });
      DatabaseHelper.debugOverrideDatabase = db;
      final keys = [for (var n = 5000; n < 6200; n++) 'H$n', 'H1121'];
      final entries = await BibleDAO().getLexiconEntriesForStrongs(keys);
      expect(entries.length, keys.length);
      expect(entries.values.where((e) => e.gloss == 'wrong'), isEmpty);
      expect(entries['H1121']?.gloss, 'son');
      await db.close();
    },
  );
}
