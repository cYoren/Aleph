import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:original_bible/data/database/daos/bible_dao.dart';
import 'package:original_bible/data/database/daos/lexicon_headword.dart';
import 'package:original_bible/data/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

HeadwordCandidate _c(
  String id,
  String lemma,
  int count, [
  String? transliteration,
]) => HeadwordCandidate(
  strongsId: id,
  lemma: lemma,
  count: count,
  transliteration: transliteration,
);

/// Hebrew points in a fixed order, so two spellings of the same pointed word
/// compare equal (the database and this file order dagesh and vowel
/// differently).
String _canon(String s) {
  final out = <int>[];
  final marks = <int>[];
  void flush() {
    marks.sort();
    out.addAll(marks);
    marks.clear();
  }

  for (final r in s.runes) {
    if (r >= 0x0591 &&
        r <= 0x05C7 &&
        r != 0x05BE &&
        r != 0x05C0 &&
        r != 0x05C3) {
      marks.add(r);
    } else {
      flush();
      out.add(r);
    }
  }
  flush();
  return String.fromCharCodes(out);
}

void main() {
  group('prefersHeadword', () {
    test('a real word beats a numeric name marker, whatever the counts', () {
      // H7262: the compound marker "7262+" ties with רַבְשָׁקֵה at 16.
      expect(
        prefersHeadword(
          _c('H7262', 'רַבְשָׁקֵה', 16),
          _c('H7262', '7262+', 16),
        ),
        isTrue,
      );
      expect(
        prefersHeadword(_c('H7262', '7262+', 99), _c('H7262', 'רַבְשָׁקֵה', 1)),
        isFalse,
      );
    });

    test('a Hebrew one-consonant proclitic form loses to the full word', () {
      // H4480: the prefix מִ is counted more often than מִן־.
      expect(
        prefersHeadword(_c('H4480', 'מִן־', 1225), _c('H4480', 'מִ', 6392)),
        isTrue,
      );
    });

    test('the lemma most of the text uses wins', () {
      expect(
        prefersHeadword(_c('H1121', 'בֵּן', 4942), _c('H1121', 'בְּנוֹ', 2)),
        isTrue,
      );
    });

    test('a Greek tie goes to the lemma that matches the transliteration', () {
      // G1530 eispēdáō "rush in": both rows have one word each.
      expect(
        prefersHeadword(
          _c('G1530', 'εἰσπηδάω', 1, 'eispēdáō'),
          _c('G1530', 'ἐκπηδάω', 1, 'eispēdáō'),
        ),
        isTrue,
      );
      expect(romanizeGreek('λόγος'), 'logos');
      expect(foldDiacritics('eispēdáō'), 'eispedao');
    });

    test('a full tie is settled by length, then alphabetically', () {
      expect(prefersHeadword(_c('H1', 'אב', 0), _c('H1', 'אבג', 0)), isTrue);
      expect(prefersHeadword(_c('H1', 'אב', 0), _c('H1', 'בב', 0)), isTrue);
      expect(prefersHeadword(_c('H1', 'בב', 0), _c('H1', 'אב', 0)), isFalse);
    });
  });

  // Runs only where the real database has been built (scripts/
  // build_full_bible_db.py, then prepare_bible_db.py): it is not in git.
  final realDb = File('assets/bible.db');
  group('on the real bible.db', () {
    setUpAll(sqfliteFfiInit);
    tearDown(() async => DatabaseHelper.instance.resetForTesting());

    test(
      'the deck shows the dictionary word for numbers with several rows',
      () async {
        final db = await databaseFactoryFfi.openDatabase(
          realDb.absolute.path,
          options: OpenDatabaseOptions(readOnly: true),
        );
        DatabaseHelper.debugOverrideDatabase = db;
        final expected = {
          'H1121': ('בֵּן', 'son'),
          'H1961': ('הָיָה', 'be'),
          'H0834': ('אֲשֶׁר', 'that'),
          'H3588': ('כִּי', 'for'),
          'H0518': ('אִם', 'if'),
          'H4480': ('מִן־', 'from'),
          'H7262': ('רַבְשָׁקֵה', 'shaqeh'),
          'G1530': ('εἰσπηδάω', 'rushed in'),
        };
        final entries = await BibleDAO().getLexiconEntriesForStrongs(
          expected.keys.toList(),
        );
        for (final e in expected.entries) {
          expect(
            _canon(entries[e.key]?.lemma ?? ''),
            _canon(e.value.$1),
            reason: e.key,
          );
          expect(entries[e.key]?.gloss, e.value.$2, reason: e.key);
        }
        // No number ends up with a numeric marker as its headword, except the
        // few whose every row is a marker (a gap in the built data).
        final onlyMarkers = (await db.rawQuery(
          "SELECT strongs_id FROM lexicon GROUP BY strongs_id "
          "HAVING SUM(lemma GLOB '*[^0-9+]*') = 0",
        )).map((r) => r['strongs_id'].toString()).toSet();
        final ids = (await db.rawQuery(
          'SELECT DISTINCT strongs_id FROM lexicon',
        )).map((r) => r['strongs_id'].toString()).toList();
        final all = await BibleDAO().getLexiconEntriesForStrongs(ids);
        expect(all.length, ids.length);
        final markers = all.entries
            .where(
              (e) =>
                  !onlyMarkers.contains(e.key) &&
                  !RegExp(r'\p{L}', unicode: true).hasMatch(e.value.lemma),
            )
            .map((e) => e.key);
        expect(markers, isEmpty);
        await db.close();
      },
    );
  }, skip: realDb.existsSync() ? false : 'assets/bible.db not built');
}
