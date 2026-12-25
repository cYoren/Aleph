import 'dart:convert';

import 'package:flutter/foundation.dart';
import '../../models/book.dart';
import '../../models/verse.dart';
import '../../models/word.dart';
import '../../models/cross_reference.dart';
import '../../models/lexicon_entry.dart';
import '../../models/lexicon_root.dart';
import '../../models/lexicon_sense.dart';
import '../../models/textual_variant.dart';
import '../../models/translation.dart';
import '../../../shared/utils/vocabulary_filter.dart';
import '../database_helper.dart';
import '../gunzip.dart';
import 'lexicon_headword.dart';

@visibleForTesting
List<String> buildSearchQueryVariants(String query) {
  final normalized = query.trim();
  if (normalized.isEmpty) {
    return const [];
  }

  final variants = <String>{
    normalized,
    normalized.toLowerCase(),
    normalized.toUpperCase(),
  };

  if (normalized.length > 1) {
    final titleCaseFirst =
        '${normalized[0].toUpperCase()}${normalized.substring(1).toLowerCase()}';
    variants.add(titleCaseFirst);
  }

  return variants.where((variant) => variant.trim().isNotEmpty).toList();
}

@visibleForTesting
String escapeLikePattern(String query) {
  return query
      .replaceAll('\\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
}

/// Parses one decompressed syntax-tree block into `chapter:verse` → trees JSON.
///
/// The layout is written by `scripts/prepare_bible_db.py`: records are
/// `chapter:verse<TAB>json`, separated by NUL. JSON cannot contain a raw NUL and
/// the split is on the *first* tab, so a document holding either byte still
/// round-trips.
@visibleForTesting
Map<String, String> parseSyntaxTreeBlock(String block) {
  final parsed = <String, String>{};
  for (final record in block.split('\u0000')) {
    final separator = record.indexOf('\t');
    if (separator <= 0) continue;
    parsed[record.substring(0, separator)] = record.substring(separator + 1);
  }
  return parsed;
}

class BibleDAO {
  /// Interface language the short glosses should be read in.
  ///
  /// Applied centrally, in the three lexicon reads below, so the definition
  /// sheet, the long-press peek, reader-mode inline glosses, the vocabulary
  /// deck and word search all speak the reader's language without each of
  /// them having to know that translated glosses exist.
  BibleDAO({this.glossLanguage = 'en'});

  final String glossLanguage;

  /// True once the reader is on something other than the language the lexicon
  /// was written in.
  bool get _needsGlossTranslation =>
      glossLanguage.isNotEmpty && glossLanguage != 'en';

  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  List<String> _normalizedLookupKeys(List<String> keys) => keys
      .map((key) => key.trim())
      .where((key) => key.isNotEmpty)
      .toSet()
      .toList();

  Future<List<Book>> getBooks() async {
    try {
      final db = await _dbHelper.database;
      final List<Map<String, dynamic>> maps = await db.query(
        'books',
        orderBy: 'book_order ASC',
      );
      if (maps.isNotEmpty) {
        if (kDebugMode) {
          debugPrint('BibleDAO: Found ${maps.length} books');
        }
        return List.generate(maps.length, (i) => Book.fromMap(maps[i]));
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO: books table unavailable, using fallback: $e');
      }
    }

    return _buildFallbackBooks();
  }

  Future<List<Verse>> getVersesForChapter(String bookId, int chapter) async {
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> maps = await db.query(
      'verses',
      columns: ['id', 'book_id', 'chapter', 'verse_number', 'text'],
      where: 'book_id = ? AND chapter = ?',
      whereArgs: [bookId, chapter],
      orderBy: 'verse_number ASC',
    );
    return List.generate(maps.length, (i) => Verse.fromMap(maps[i]));
  }

  Future<List<Word>> getWordsForVerse(String verseId) async {
    final db = await _dbHelper.database;

    // If verse ID is canonical (e.g. GEN.1.1), map it to numeric row ID first.
    if (verseId.contains('.')) {
      final parts = verseId.split('.');
      if (parts.length >= 3) {
        final chapter = int.tryParse(parts[1]) ?? 0;
        final verseNumber = int.tryParse(parts[2]) ?? 0;
        if (chapter > 0 && verseNumber > 0) {
          try {
            final verseRows = await db.query(
              'verses',
              columns: ['id'],
              where: 'book_id = ? AND chapter = ? AND verse_number = ?',
              whereArgs: [parts[0], chapter, verseNumber],
              limit: 1,
            );
            if (verseRows.isNotEmpty) {
              final mappedId = verseRows.first['id']?.toString() ?? verseId;
              final maps = await db.query(
                'words',
                where: 'verse_id = ?',
                whereArgs: [mappedId],
                orderBy: 'position ASC',
              );
              return List.generate(maps.length, (i) => Word.fromMap(maps[i]));
            }
          } catch (_) {
            // Fallback to direct query below.
          }
        }
      }
    }

    final maps = await db.query(
      'words',
      where: 'verse_id = ?',
      whereArgs: [verseId],
      orderBy: 'position ASC',
    );
    return List.generate(maps.length, (i) => Word.fromMap(maps[i]));
  }

  /// Translated short glosses for [strongsIds], keyed by Strong's id.
  ///
  /// Returns empty for English readers, and also for any database built before
  /// `lexicon_gloss_i18n` existed — an untranslated gloss is a far better
  /// outcome than a crash, so a missing table is silently an empty result.
  Future<Map<String, String>> _translatedGlosses(
    Iterable<String> strongsIds,
  ) async {
    if (!_needsGlossTranslation) return const {};
    final ids = strongsIds.where((id) => id.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return const {};

    try {
      final db = await _dbHelper.database;
      final placeholders = List.filled(ids.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT strongs_id, gloss FROM lexicon_gloss_i18n '
        'WHERE lang = ? AND strongs_id IN ($placeholders)',
        [glossLanguage, ...ids],
      );

      final result = <String, String>{};
      for (final row in rows) {
        final id = row['strongs_id']?.toString() ?? '';
        final gloss = row['gloss']?.toString() ?? '';
        if (id.isNotEmpty && gloss.isNotEmpty) {
          result[id] = gloss;
        }
      }
      return result;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO translated glosses unavailable: $e');
      }
      return const {};
    }
  }

  /// Copy of [row] with its `gloss` replaced by the reader's language, where
  /// one has been translated.
  Map<String, dynamic> _withTranslatedGloss(
    Map<String, dynamic> row,
    Map<String, String> translations,
  ) {
    if (translations.isEmpty) return row;
    final gloss = translations[row['strongs_id']?.toString() ?? ''];
    if (gloss == null) return row;
    return {...row, 'gloss': gloss};
  }

  /// Translated long-form content for [lemmas], keyed by lemma.
  ///
  /// `lemma` is the lexicon's primary key: Strong's alone is not unique (H1121
  /// has seven distinct lemma rows), so the long-form content is keyed and
  /// looked up by lemma. Returns empty for English readers, for a database
  /// built before `lexicon_definition_i18n` existed, or for any entry that has
  /// no translation — in which case the English original is still there.
  Future<Map<String, ({String? definition, String? extended})>>
  _translatedDefinitions(Iterable<String> lemmas) async {
    if (!_needsGlossTranslation) return const {};
    final keys = lemmas.where((lemma) => lemma.isNotEmpty).toSet().toList();
    if (keys.isEmpty) return const {};

    try {
      final db = await _dbHelper.database;
      final placeholders = List.filled(keys.length, '?').join(',');
      final rows = await db.rawQuery(
        'SELECT lemma, definition, extended_definition '
        'FROM lexicon_definition_i18n '
        'WHERE lang = ? AND lemma IN ($placeholders)',
        [glossLanguage, ...keys],
      );
      final result = <String, ({String? definition, String? extended})>{};
      for (final row in rows) {
        final lemma = row['lemma']?.toString() ?? '';
        if (lemma.isEmpty) continue;
        result[lemma] = (
          definition: row['definition']?.toString(),
          extended: row['extended_definition']?.toString(),
        );
      }
      return result;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO translated definitions unavailable: $e');
      }
      return const {};
    }
  }

  /// Copy of [row] with its long-form fields replaced by the reader's language
  /// where translations exist, and per-field language provenance so the UI can
  /// label a row that fell back to the English original.
  Map<String, dynamic> _withTranslatedContent(
    Map<String, dynamic> row,
    Map<String, ({String? definition, String? extended})> translations,
  ) {
    if (translations.isEmpty) return row;
    final entry = translations[row['lemma']?.toString() ?? ''];
    if (entry == null) return row;

    var result = row;
    final definition = entry.definition;
    if (definition != null && definition.trim().isNotEmpty) {
      result = {
        ...result,
        'definition': definition,
        'definition_language': glossLanguage,
      };
    }
    final extended = entry.extended;
    if (extended != null && extended.trim().isNotEmpty) {
      result = {
        ...result,
        'extended_definition': extended,
        'extended_definition_language': glossLanguage,
      };
    }
    return result;
  }

  Future<LexiconEntry?> getLexiconEntry(String key) async {
    if (key.isEmpty) return null;

    final db = await _dbHelper.database;

    Future<LexiconEntry> localized(Map<String, dynamic> row) async {
      final strongsId = row['strongs_id']?.toString() ?? '';
      final lemma = row['lemma']?.toString() ?? '';
      final glosses = await _translatedGlosses([strongsId]);
      final definitions = await _translatedDefinitions([lemma]);
      return LexiconEntry.fromMap(
        _withTranslatedContent(_withTranslatedGloss(row, glosses), definitions),
      );
    }

    try {
      final maps = await db.query(
        'lexicon',
        where: 'strongs_id = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (maps.isNotEmpty) {
        return await localized(maps.first);
      }
    } catch (_) {
      // strongs_id may not exist in the current schema.
    }

    try {
      final maps = await db.query(
        'lexicon',
        where: 'lemma = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (maps.isNotEmpty) {
        return await localized(maps.first);
      }
    } catch (_) {
      // No compatible lexicon schema found.
    }

    return null;
  }

  /// How many words of the text carry each of [lemmas]. Empty when the
  /// database has no words table (lexicon-only test fixtures). Queried in
  /// chunks, because older Android SQLite allows 999 bound variables.
  Future<Map<String, int>> _lemmaTokenCounts(Iterable<String> lemmas) async {
    final keys = lemmas.where((l) => l.isNotEmpty).toSet().toList();
    if (keys.isEmpty) return {};
    try {
      final db = await _dbHelper.database;
      final counts = <String, int>{};
      for (var start = 0; start < keys.length; start += _sqlChunk) {
        final chunk = keys.sublist(
          start,
          start + _sqlChunk > keys.length ? keys.length : start + _sqlChunk,
        );
        final placeholders = chunk.map((_) => '?').join(',');
        final rows = await db.rawQuery(
          'SELECT lemma, COUNT(*) AS n FROM words '
          'WHERE lemma IN ($placeholders) GROUP BY lemma',
          chunk,
        );
        for (final row in rows) {
          counts[row['lemma'].toString()] = (row['n'] as num?)?.toInt() ?? 0;
        }
      }
      return counts;
    } catch (e) {
      if (kDebugMode) debugPrint('lemma token counts unavailable: $e');
      return {};
    }
  }

  static const int _sqlChunk = 500;

  /// Batch fetch lexicon entries for a list of Strong's numbers.
  Future<Map<String, LexiconEntry>> getLexiconEntriesForStrongs(
    List<String> strongsNumbers,
  ) async {
    final lookupKeys = _normalizedLookupKeys(strongsNumbers);
    if (lookupKeys.isEmpty) return {};

    final requestedKeys = lookupKeys.toSet();

    try {
      final db = await _dbHelper.database;
      final List<Map<String, dynamic>> maps = [];
      for (var start = 0; start < lookupKeys.length; start += _sqlChunk) {
        final chunk = lookupKeys.sublist(
          start,
          start + _sqlChunk > lookupKeys.length
              ? lookupKeys.length
              : start + _sqlChunk,
        );
        final placeholders = chunk.map((_) => '?').join(',');
        maps.addAll(
          await db.rawQuery(
            'SELECT * FROM lexicon WHERE strongs_id IN ($placeholders)',
            chunk,
          ),
        );
      }

      final translations = await _translatedGlosses(
        maps.map((m) => m['strongs_id']?.toString() ?? ''),
      );
      final definitions = await _translatedDefinitions(
        maps.map((m) => m['lemma']?.toString() ?? ''),
      );

      // One Strong's number can own several lexicon rows, one per lemma the
      // source text uses (בֵּן and the inflected בְּנוֹ are both H1121).
      // prefersHeadword (lexicon_headword.dart) picks the one to show, so a
      // rare form and its gloss ("beno") never stand in for the dictionary
      // word ("son"). Only numbers with more than one row need counting.
      final rowsPerId = <String, int>{};
      for (final m in maps) {
        final id = m['strongs_id']?.toString() ?? '';
        rowsPerId[id] = (rowsPerId[id] ?? 0) + 1;
      }
      final tokenCounts = await _lemmaTokenCounts(
        maps
            .where(
              (m) => (rowsPerId[m['strongs_id']?.toString() ?? ''] ?? 0) > 1,
            )
            .map((m) => m['lemma']?.toString() ?? ''),
      );
      final Map<String, LexiconEntry> result = {};
      final Map<String, HeadwordCandidate> chosen = {};
      for (final map in maps) {
        final strongsId = map['strongs_id']?.toString() ?? '';
        if (strongsId.isEmpty || !requestedKeys.contains(strongsId)) continue;
        final candidate = HeadwordCandidate(
          strongsId: strongsId,
          lemma: map['lemma']?.toString() ?? '',
          count: tokenCounts[map['lemma']?.toString() ?? ''] ?? 0,
          transliteration: map['transliteration']?.toString(),
        );
        final previous = chosen[strongsId];
        if (previous != null && !prefersHeadword(candidate, previous)) {
          continue;
        }
        chosen[strongsId] = candidate;
        result[strongsId] = LexiconEntry.fromMap(
          _withTranslatedContent(
            _withTranslatedGloss(map, translations),
            definitions,
          ),
        );
      }

      if (result.isNotEmpty) {
        return result;
      }
    } catch (_) {
      // Fallback to lemma-based schema below.
    }

    try {
      final db = await _dbHelper.database;
      final placeholders = lookupKeys.map((_) => '?').join(',');

      final List<Map<String, dynamic>> maps = await db.rawQuery(
        'SELECT * FROM lexicon WHERE lemma IN ($placeholders)',
        lookupKeys,
      );

      final translations = await _translatedGlosses(
        maps.map((m) => m['strongs_id']?.toString() ?? ''),
      );
      final definitions = await _translatedDefinitions(
        maps.map((m) => m['lemma']?.toString() ?? ''),
      );

      final Map<String, LexiconEntry> result = {};
      for (final map in maps) {
        final lemma = map['lemma']?.toString() ?? '';
        if (lemma.isNotEmpty && requestedKeys.contains(lemma)) {
          result[lemma] = LexiconEntry.fromMap(
            _withTranslatedContent(
              _withTranslatedGloss(map, translations),
              definitions,
            ),
          );
        }
      }

      return result;
    } catch (_) {
      return {};
    }
  }

  Future<List<Verse>> search(
    String query, {
    required String translationId,
  }) async {
    final db = await _dbHelper.database;
    final normalizedQuery = query.trim();
    if (normalizedQuery.isEmpty) {
      return [];
    }

    final normalizedTranslationId = translationId.trim().toUpperCase().isEmpty
        ? 'KJV'
        : translationId.trim().toUpperCase();
    final queryVariants = buildSearchQueryVariants(normalizedQuery);
    if (queryVariants.isEmpty) {
      return [];
    }
    final escapedPatterns = queryVariants
        .map(escapeLikePattern)
        .map((variant) => '%$variant%')
        .toList();
    final modernWhereClause = List.generate(
      escapedPatterns.length,
      (_) =>
          "COALESCE(tv_sel.text, tv_fallback.text, v.text) LIKE ? ESCAPE '\\'",
    ).join(' OR ');
    final modernArgs = <Object>[normalizedTranslationId, ...escapedPatterns];

    try {
      // Search selected translation with controlled fallback to KJV/canonical text.
      final List<Map<String, dynamic>> maps = await db.rawQuery('''
        SELECT DISTINCT
          v.id,
          v.book_id,
          v.chapter,
          v.verse_number,
          COALESCE(tv_sel.text, tv_fallback.text, v.text) AS text
        FROM verses v
        JOIN books b ON b.abbreviation = v.book_id
        LEFT JOIN translation_verses tv_sel
          ON tv_sel.book_id = v.book_id
         AND tv_sel.chapter = v.chapter
         AND tv_sel.verse_number = v.verse_number
         AND tv_sel.translation_id = ?
        LEFT JOIN translation_verses tv_fallback
          ON tv_fallback.book_id = v.book_id
         AND tv_fallback.chapter = v.chapter
         AND tv_fallback.verse_number = v.verse_number
         AND tv_fallback.translation_id = 'KJV'
        WHERE ($modernWhereClause)
        ORDER BY b.book_order, v.chapter, v.verse_number
        LIMIT 50
      ''', modernArgs);
      return List.generate(maps.length, (i) => Verse.fromMap(maps[i]));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO search error: $e');
      }
      return [];
    }
  }

  /// Batch fetch pronunciations for a list of Strong's numbers
  Future<Map<String, String>> getPronunciationsForStrongs(
    List<String> strongsNumbers,
  ) async {
    final lookupKeys = _normalizedLookupKeys(strongsNumbers);
    if (lookupKeys.isEmpty) return {};

    try {
      final db = await _dbHelper.database;
      final placeholders = lookupKeys.map((_) => '?').join(',');

      final List<Map<String, dynamic>> maps = await db.rawQuery(
        'SELECT strongs_id, pronunciation FROM lexicon WHERE strongs_id IN ($placeholders)',
        lookupKeys,
      );

      final Map<String, String> result = {};
      for (final map in maps) {
        final strongsId = map['strongs_id']?.toString() ?? '';
        final pronunciation = map['pronunciation']?.toString() ?? '';
        if (strongsId.isNotEmpty && pronunciation.isNotEmpty) {
          result[strongsId] = pronunciation;
        }
      }

      return result;
    } catch (_) {
      return {};
    }
  }

  /// Get the top 5 books where a specific Strong's number appears the most
  Future<List<Map<String, dynamic>>> getStrongsUsageFrequencies(
    String strongs,
  ) async {
    if (strongs.isEmpty) return [];

    try {
      final db = await _dbHelper.database;
      final columns = await db.rawQuery('PRAGMA table_info(words)');
      final hasStrongsColumn = columns.any((column) {
        return (column['name']?.toString() ?? '').toLowerCase() == 'strongs';
      });
      final hasStrongsIdColumn = columns.any((column) {
        return (column['name']?.toString() ?? '').toLowerCase() == 'strongs_id';
      });

      if (!hasStrongsColumn && !hasStrongsIdColumn) {
        return [];
      }

      final whereClauses = <String>[];
      final args = <Object>[];
      if (hasStrongsColumn) {
        whereClauses.add('w.strongs = ?');
        args.add(strongs);
      }
      if (hasStrongsIdColumn) {
        whereClauses.add('w.strongs_id = ?');
        args.add(strongs);
      }

      // We join verses and words to count occurrences of the strongs number grouped by book_id
      final List<Map<String, dynamic>> maps = await db.rawQuery('''
        SELECT v.book_id, COUNT(*) as count 
        FROM words w
        JOIN verses v ON w.verse_id = v.id
        WHERE ${whereClauses.join(' OR ')}
        GROUP BY v.book_id
        ORDER BY count DESC
        LIMIT 5
        ''', args);

      if (maps.isNotEmpty) {
        return maps;
      }
    } catch (_) {
      // Fall back to lemma-based schema below.
    }

    try {
      final db = await _dbHelper.database;
      final List<Map<String, dynamic>> maps = await db.rawQuery(
        '''
        SELECT v.book_id, COUNT(*) as count
        FROM words w
        JOIN verses v ON w.verse_id = v.id
        WHERE w.lemma = ?
        GROUP BY v.book_id
        ORDER BY count DESC
        LIMIT 5
        ''',
        [strongs],
      );
      return maps;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO usage frequency error: $e');
      }
      return [];
    }
  }

  /// Total number of verses containing a word keyed by Strong's id or lemma.
  Future<int> countOccurrencesForLexiconKey(String key) async {    if (key.isEmpty) return 0;

    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT COUNT(DISTINCT w.verse_id) as total
        FROM words w
        WHERE w.strongs = ? OR w.lemma = ?
        ''',
        [key, key],
      );
      if (rows.isNotEmpty) {
        return (rows.first['total'] as num?)?.toInt() ?? 0;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO occurrence count error: $e');
      }
    }
    return 0;
  }

  /// Whole-Bible occurrence counts for a batch of lexicon keys (Strong's ids
  /// or lemmas). Used by reader mode to decide which words are rare enough
  /// to gloss inline.
  ///
  /// Batched in chunks: the adaptive reader bar can ask about every word the
  /// reader has in review, and a single statement with thousands of bound
  /// variables fails outright on builds whose SQLite keeps the older cap.
  Future<Map<String, int>> getFrequenciesForLexiconKeys(
    List<String> keys,
  ) async {
    final requested = keys.where((k) => k.isNotEmpty).toSet().toList();
    if (requested.isEmpty) return {};

    const chunkSize = 500;
    final result = <String, int>{};
    try {
      final db = await _dbHelper.database;

      for (var start = 0; start < requested.length; start += chunkSize) {
        final chunk = requested.sublist(
          start,
          (start + chunkSize).clamp(0, requested.length),
        );
        final placeholders = chunk.map((_) => '?').join(',');

        final strongsRows = await db.rawQuery(
          'SELECT strongs AS k, COUNT(*) AS c FROM words '
          'WHERE strongs IN ($placeholders) GROUP BY strongs',
          chunk,
        );
        for (final row in strongsRows) {
          final key = row['k']?.toString() ?? '';
          if (key.isNotEmpty) {
            result[key] = (row['c'] as num?)?.toInt() ?? 0;
          }
        }

        final remaining = chunk.where((k) => !result.containsKey(k)).toList();
        if (remaining.isEmpty) continue;
        final remainingPlaceholders = remaining.map((_) => '?').join(',');
        final lemmaRows = await db.rawQuery(
          'SELECT lemma AS k, COUNT(*) AS c FROM words '
          'WHERE lemma IN ($remainingPlaceholders) GROUP BY lemma',
          remaining,
        );
        for (final row in lemmaRows) {
          final key = row['k']?.toString() ?? '';
          if (key.isNotEmpty) {
            result[key] = (row['c'] as num?)?.toInt() ?? 0;
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO frequency batch error: $e');
      }
    }
    return result;
  }

  /// Lightweight dump of the whole lexicon for the in-memory word-search
  /// index (~13k rows; loaded once and cached by the provider).
  Future<List<Map<String, dynamic>>> getLexiconIndex() async {
    try {
      final db = await _dbHelper.database;
      // Word search matches on the gloss, so it has to index the gloss the
      // reader would actually type. LEFT JOIN keeps every entry, translated or
      // not; COALESCE falls back to the English one.
      if (_needsGlossTranslation) {
        try {
          return await db.rawQuery(
            'SELECT lx.lemma, lx.strongs_id, lx.transliteration, '
            'COALESCE(i18n.gloss, lx.gloss) AS gloss, lx.language '
            'FROM lexicon lx '
            'LEFT JOIN lexicon_gloss_i18n i18n '
            '  ON i18n.strongs_id = lx.strongs_id AND i18n.lang = ?',
            [glossLanguage],
          );
        } catch (_) {
          // Database predates lexicon_gloss_i18n; fall through to English.
        }
      }

      return await db.rawQuery(
        'SELECT lemma, strongs_id, transliteration, gloss, language '
        'FROM lexicon',
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO lexicon index error: $e');
      }
      return [];
    }
  }

  /// Random words with morphology codes for the parsing quiz.
  Future<List<Word>> getRandomMorphWords({
    required String language,
    int limit = 40,
  }) async {
    try {
      final db = await _dbHelper.database;
      final maps = await db.rawQuery(
        '''
        SELECT id, verse_id, position, word, lemma, morph, strongs, language
        FROM words
        WHERE language = ? AND morph IS NOT NULL AND morph != ''
        ORDER BY RANDOM()
        LIMIT ?
        ''',
        [language, limit],
      );
      return maps.map((m) => Word.fromMap(m)).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO random morph words error: $e');
      }
      return [];
    }
  }

  /// Most frequent Strong's-keyed words for one language ('heb' or 'grc'),
  /// for the frequency-ordered vocabulary deck.
  Future<List<Map<String, dynamic>>> getTopFrequencyWords({
    required String language,
    int limit = 100,
  }) async {
    try {
      final db = await _dbHelper.database;
      return await db.rawQuery(
        '''
        SELECT w.strongs AS key, COUNT(*) AS c
        FROM words w
        WHERE w.language = ? AND w.strongs IS NOT NULL AND w.strongs != ''
        GROUP BY w.strongs
        ORDER BY c DESC
        LIMIT ?
        ''',
        [language, limit],
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO top frequency error: $e');
      }
      return [];
    }
  }

  /// Hebrew lexicon keys that are grammar rather than vocabulary: the split-off
  /// prefixes (ו, ה, ב, ל, מ) and entry-less particles.
  ///
  /// They are almost a quarter of all Hebrew tokens, are learned with the
  /// alphabet rather than from flashcards, and never appear in a deck, so
  /// coverage counts them as known. Without that, no Hebrew book could reach
  /// the readability thresholds however many words the reader mastered.
  Future<List<String>> getGrammarLexiconKeys() async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery('''
        SELECT DISTINCT strongs, lemma FROM words
        WHERE language = 'heb' AND strongs IS NOT NULL AND strongs != ''
      ''');
      return {
        for (final row in rows)
          if (isProcliticPrefix(
            row['lemma']?.toString() ?? '',
            isHebrew: true,
          ))
            row['strongs'].toString(),
      }.toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO grammar keys error: $e');
      }
      return [];
    }
  }

  /// Token count of every lexicon key in one book, most frequent first.
  Future<Map<String, int>> getLexiconKeyCountsInBook(String bookId) async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT w.strongs AS key, COUNT(*) AS c
        FROM words w
        JOIN verses v ON v.id = w.verse_id
        WHERE v.book_id = ? AND w.strongs IS NOT NULL AND w.strongs != ''
        GROUP BY w.strongs
        ORDER BY c DESC
        ''',
        [bookId],
      );
      return {
        for (final row in rows)
          row['key'].toString(): (row['c'] as num?)?.toInt() ?? 0,
      };
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO book key counts error: $e');
      }
      return {};
    }
  }

  /// Total original-language token count for every book.
  ///
  /// The denominator of the readability map: how much text there is to read.
  Future<Map<String, int>> getTokenCountsByBook() async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery('''
        SELECT v.book_id AS book, COUNT(*) AS c
        FROM words w
        JOIN verses v ON v.id = w.verse_id
        GROUP BY v.book_id
      ''');

      final result = <String, int>{};
      for (final row in rows) {
        final book = row['book']?.toString() ?? '';
        if (book.isEmpty) continue;
        result[book] = (row['c'] as num?)?.toInt() ?? 0;
      }
      return result;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO token counts by book error: $e');
      }
      return {};
    }
  }

  /// Per-book count of tokens whose lexicon key is in [lexiconKeys].
  ///
  /// The numerator of the readability map: how much of each book the reader
  /// already knows. Keys are batched because SQLite caps how many bound
  /// variables a single statement may carry.
  Future<Map<String, int>> getTokenCountsByBookForKeys(
    List<String> lexiconKeys,
  ) async {
    final keys = lexiconKeys.where((k) => k.isNotEmpty).toSet().toList();
    if (keys.isEmpty) return {};

    const batchSize = 800;
    final result = <String, int>{};

    try {
      final db = await _dbHelper.database;

      for (int start = 0; start < keys.length; start += batchSize) {
        final batch = keys.sublist(
          start,
          start + batchSize > keys.length ? keys.length : start + batchSize,
        );
        final placeholders = batch.map((_) => '?').join(',');

        final rows = await db.rawQuery('''
          SELECT v.book_id AS book, COUNT(*) AS c
          FROM words w
          JOIN verses v ON v.id = w.verse_id
          WHERE w.strongs IN ($placeholders)
          GROUP BY v.book_id
          ''', batch);

        for (final row in rows) {
          final book = row['book']?.toString() ?? '';
          if (book.isEmpty) continue;
          result[book] =
              (result[book] ?? 0) + ((row['c'] as num?)?.toInt() ?? 0);
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO known token counts error: $e');
      }
      return {};
    }

    return result;
  }

  /// Total token count for one language, for vocabulary coverage stats.
  Future<int> getTotalWordCount(String language) async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS c FROM words WHERE language = ?',
        [language],
      );
      if (rows.isNotEmpty) {
        return (rows.first['c'] as num?)?.toInt() ?? 0;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO total word count error: $e');
      }
    }
    return 0;
  }

  /// All verses containing a word (by Strong's id or lemma), in canonical
  /// order. [limit] caps the result for very frequent words (particles,
  /// conjunctions) that appear tens of thousands of times.
  Future<List<Verse>> getOccurrencesForLexiconKey(
    String key, {
    int limit = 300,
  }) async {
    if (key.isEmpty) return [];

    try {
      final db = await _dbHelper.database;
      final List<Map<String, dynamic>> maps = await db.rawQuery(
        '''
        SELECT DISTINCT v.id, v.book_id, v.chapter, v.verse_number, v.text
        FROM words w
        JOIN verses v ON w.verse_id = v.id
        WHERE w.strongs = ? OR w.lemma = ?
        ORDER BY v.id
        LIMIT ?
        ''',
        [key, key, limit],
      );
      return maps.map((m) => Verse.fromMap(m)).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO occurrences error: $e');
      }
      return [];
    }
  }

  /// Top cross-references for a verse (OpenBible.info data), best-voted
  /// first. Returns [] when the DB predates the cross_references table.
  /// Cross-reference count for every verse of one chapter, in a single query.
  ///
  /// Feeds the badge on the reader's cross-reference button: the icon alone
  /// gave no sign that 61 references sit behind Genesis 1:1, so it read as
  /// absent. A per-verse count query inside the scrolling verse list would
  /// risk scroll jank, so this loads once per chapter instead.
  Future<Map<int, int>> getCrossReferenceCountsForChapter(
    String bookId,
    int chapter,
  ) async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT from_verse, COUNT(*) AS c
        FROM cross_references
        WHERE from_book = ? AND from_chapter = ?
        GROUP BY from_verse
        ''',
        [bookId, chapter],
      );

      final result = <int, int>{};
      for (final row in rows) {
        final verse = (row['from_verse'] as num?)?.toInt();
        final count = (row['c'] as num?)?.toInt();
        if (verse != null && count != null) {
          result[verse] = count;
        }
      }
      return result;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO cross-reference counts error: $e');
      }
      return {};
    }
  }

  Future<List<CrossReference>> getCrossReferencesForVerse(
    String bookId,
    int chapter,
    int verse, {
    int limit = 15,
  }) async {
    try {
      final db = await _dbHelper.database;
      final maps = await db.rawQuery(
        '''
        SELECT to_book, to_chapter, to_verse_start, to_verse_end, votes
        FROM cross_references
        WHERE from_book = ? AND from_chapter = ? AND from_verse = ?
        ORDER BY votes DESC
        LIMIT ?
        ''',
        [bookId, chapter, verse, limit],
      );
      return maps.map((m) => CrossReference.fromMap(m)).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO cross-references error: $e');
      }
      return [];
    }
  }

  /// Text of one verse in the given translation, falling back to KJV and
  /// then the original-language text.
  Future<String?> getVerseTextWithFallback({
    required String translationId,
    required String bookId,
    required int chapter,
    required int verse,
  }) async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT COALESCE(tv_sel.text, tv_kjv.text, v.text) AS text
        FROM verses v
        LEFT JOIN translation_verses tv_sel
          ON tv_sel.book_id = v.book_id
         AND tv_sel.chapter = v.chapter
         AND tv_sel.verse_number = v.verse_number
         AND tv_sel.translation_id = ?
        LEFT JOIN translation_verses tv_kjv
          ON tv_kjv.book_id = v.book_id
         AND tv_kjv.chapter = v.chapter
         AND tv_kjv.verse_number = v.verse_number
         AND tv_kjv.translation_id = 'KJV'
        WHERE v.book_id = ? AND v.chapter = ? AND v.verse_number = ?
        LIMIT 1
        ''',
        [translationId.toUpperCase(), bookId, chapter, verse],
      );
      if (rows.isNotEmpty) {
        return rows.first['text']?.toString();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO verse text lookup error: $e');
      }
    }
    return null;
  }

  /// Raw JSON array of MACULA sentence trees covering a verse, or null when
  /// the DB predates the syntax_trees table (or has no tree for the verse).
  ///
  /// The release database stores the trees as one gzip block per book
  /// (`scripts/prepare_bible_db.py`), because one JSON document per verse cost
  /// ~52 MB of the shipped file. Older local copies keep the original one-row-
  /// per-verse shape and are read by the fallback below.
  Future<String?> getSyntaxTreesForVerse(
    String bookId,
    int chapter,
    int verse,
  ) async {
    if (_treesAreCompacted != false) {
      try {
        final block = await _syntaxTreeBlock(bookId);
        if (block != null) {
          return block['$chapter:$verse'];
        }
      } catch (_) {
        // No `blob` column: this database predates the compaction step. Note it
        // so the fallback below is used without re-probing (and re-logging) on
        // every verse.
        _treesAreCompacted = false;
        if (kDebugMode) {
          debugPrint(
            'BibleDAO: syntax trees are not compacted, reading per-verse rows',
          );
        }
      }
    }

    // One row per verse (databases built before the trees were compacted).
    try {
      final db = await _dbHelper.database;
      final rows = await db.query(
        'syntax_trees',
        columns: ['trees'],
        where: 'book_id = ? AND chapter = ? AND verse = ?',
        whereArgs: [bookId, chapter, verse],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        return rows.first['trees']?.toString();
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO syntax trees error: $e');
      }
    }
    return null;
  }

  /// Every verse's trees JSON for one book, keyed `chapter:verse`.
  ///
  /// The block is ~100 KB decoded and serves every verse in the book, so a
  /// walk through a book decompresses once. Returns null only when the
  /// database has no block column at all (the legacy shape).
  Future<Map<String, String>?> _syntaxTreeBlock(String bookId) async {
    if (_treeBlockBookId == bookId && _treeBlock != null) {
      return _treeBlock;
    }

    final db = await _dbHelper.database;
    final rows = await db.query(
      'syntax_trees',
      columns: ['blob'],
      where: 'book_id = ?',
      whereArgs: [bookId],
      limit: 1,
    );
    _treesAreCompacted = true;
    if (rows.isEmpty) {
      return _cacheTreeBlock(bookId, const {});
    }

    final blob = rows.first['blob'];
    if (blob is! List<int>) {
      return null;
    }

    return _cacheTreeBlock(
      bookId,
      parseSyntaxTreeBlock(utf8.decode(gunzipBytes(blob))),
    );
  }

  Map<String, String> _cacheTreeBlock(
    String bookId,
    Map<String, String> block,
  ) {
    _treeBlockBookId = bookId;
    _treeBlock = block;
    return block;
  }

  /// Last decoded tree block. Books are read one at a time, so a single entry
  /// is enough and bounds the cache to roughly one block. Static because the
  /// block is a pure function of the (immutable) database, and rebuilding it
  /// per DAO instance would re-hash a whole book on every screen rebuild.
  static String? _treeBlockBookId;
  static Map<String, String>? _treeBlock;

  /// Whether `syntax_trees` uses the compacted block shape. Null until the
  /// first read settles it; false once a database without the `blob` column is
  /// seen, so the legacy fallback is used for the rest of the session.
  static bool? _treesAreCompacted;

  @visibleForTesting
  static void resetSyntaxTreeCache() {
    _treeBlockBookId = null;
    _treeBlock = null;
    _treesAreCompacted = null;
  }

  /// Resolves a verses-table row id to (book, chapter, verse).
  Future<(String, int, int)?> getVerseRefByRowId(int rowId) async {
    try {
      final db = await _dbHelper.database;
      final rows = await db.query(
        'verses',
        columns: ['book_id', 'chapter', 'verse_number'],
        where: 'id = ?',
        whereArgs: [rowId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        return (
          row['book_id']?.toString() ?? '',
          (row['chapter'] as num?)?.toInt() ?? 0,
          (row['verse_number'] as num?)?.toInt() ?? 0,
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO verse ref lookup error: $e');
      }
    }
    return null;
  }

  // ========== SENSES, ROOTS AND ATTESTED FORMS ==========

  /// Numbered senses of one entry, in the source dictionary's order.
  ///
  /// Returns [] for databases built before `lexicon_senses` existed and for
  /// entries the source left as plain prose, so the sheet keeps working with
  /// the flattened text.
  Future<List<LexiconSense>> getSensesForStrongs(
    String key, {
    int limit = 120,
  }) async {
    if (key.isEmpty) return const [];
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT strongs_id, source, level, number, heading, summary
        FROM lexicon_senses
        WHERE strongs_id = ?
           OR strongs_id = (
                SELECT strongs_id FROM lexicon WHERE lemma = ? LIMIT 1
              )
        ORDER BY id
        LIMIT ?
        ''',
        [key, key, limit],
      );
      return rows.map(LexiconSense.fromMap).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO senses error: $e');
      }
      return const [];
    }
  }

  /// Where another edition of the Greek New Testament reads differently from
  /// the base text in this verse.
  ///
  /// Returns [] for databases built before `textual_variants` existed, so the
  /// reader simply has no pane rather than an empty one.
  Future<List<TextualVariant>> getTextualVariants({
    required String bookId,
    required int chapter,
    required int verse,
  }) async {
    if (bookId.isEmpty) return const [];
    try {
      final db = await _dbHelper.database;
      final rows = await db.query(
        'textual_variants',
        where: 'book_id = ? AND chapter = ? AND verse = ?',
        whereArgs: [bookId, chapter, verse],
        orderBy: 'edition ASC, position ASC',
      );
      return rows.map(TextualVariant.fromMap).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO textual variants error: $e');
      }
      return const [];
    }
  }

  /// The Hebrew root behind a Strong's number, or null for Greek and for
  /// databases without the root layer.
  Future<LexiconRoot?> getRootForStrongs(String key) async {
    if (key.isEmpty) return null;
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT strongs_id, root, root_gloss, twot
        FROM lexicon_roots
        WHERE strongs_id = ?
           OR strongs_id = (
                SELECT strongs_id FROM lexicon WHERE lemma = ? LIMIT 1
              )
        LIMIT 1
        ''',
        [key, key],
      );
      if (rows.isEmpty) return null;
      return LexiconRoot.fromMap(rows.first);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO root error: $e');
      }
      return null;
    }
  }

  /// Every word built on one root, most frequent first.
  Future<List<RootMember>> getRootMembers(String twot) async {
    if (twot.isEmpty) return const [];
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT r.strongs_id,
               COALESCE(lx.lemma, '') AS lemma,
               COALESCE(lx.gloss, '') AS gloss,
               COUNT(w.id) AS count
        FROM lexicon_roots r
        LEFT JOIN lexicon lx ON lx.strongs_id = r.strongs_id
        LEFT JOIN words w ON w.strongs = r.strongs_id
        WHERE r.twot = ?
        GROUP BY r.strongs_id
        ORDER BY count DESC, lemma ASC
        ''',
        [twot],
      );
      return rows.map(RootMember.fromMap).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO root members error: $e');
      }
      return const [];
    }
  }

  /// Verses containing any word built on a root, in canonical order.
  Future<List<Verse>> getOccurrencesForRoot(
    String twot, {
    int limit = 300,
  }) async {
    if (twot.isEmpty) return const [];
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT DISTINCT v.id, v.book_id, v.chapter, v.verse_number, v.text
        FROM words w
        JOIN lexicon_roots r ON r.strongs_id = w.strongs
        JOIN verses v ON w.verse_id = v.id
        WHERE r.twot = ?
        ORDER BY v.id
        LIMIT ?
        ''',
        [twot, limit],
      );
      return rows.map(Verse.fromMap).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO root occurrences error: $e');
      }
      return const [];
    }
  }

  /// How many distinct verses contain a word built on this root.
  Future<int> countOccurrencesForRoot(String twot) async {
    if (twot.isEmpty) return 0;
    try {
      final db = await _dbHelper.database;
      final rows = await db.rawQuery(
        '''
        SELECT COUNT(DISTINCT w.verse_id) AS total
        FROM words w
        JOIN lexicon_roots r ON r.strongs_id = w.strongs
        WHERE r.twot = ?
        ''',
        [twot],
      );
      if (rows.isNotEmpty) {
        return (rows.first['total'] as num?)?.toInt() ?? 0;
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO root occurrence count error: $e');
      }
    }
    return 0;
  }

  /// Attested forms of one lemma with their morphology and counts.
  ///
  /// This is the honest version of a paradigm table: every form that actually
  /// occurs in the corpus, not a generated paradigm.
  Future<List<Map<String, dynamic>>> getAttestedForms(
    String lemma, {
    int limit = 400,
  }) async {
    if (lemma.isEmpty) return const [];
    try {
      final db = await _dbHelper.database;
      return await db.rawQuery(
        '''
        SELECT word AS form, morph, COUNT(*) AS count
        FROM words
        WHERE lemma = ? AND morph IS NOT NULL AND morph != ''
        GROUP BY word, morph
        ORDER BY count DESC
        LIMIT ?
        ''',
        [lemma, limit],
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO attested forms error: $e');
      }
      return const [];
    }
  }

  // ========== TRANSLATIONS ==========

  Future<List<Translation>> getTranslations() async {
    try {
      final db = await _dbHelper.database;
      List<Map<String, dynamic>> maps;
      try {
        maps = await db.query(
          'translations',
          where: 'enabled = 1',
          orderBy: 'id ASC',
        );
      } catch (_) {
        maps = await db.query('translations', orderBy: 'id ASC');
      }
      if (kDebugMode) {
        debugPrint('BibleDAO: Found ${maps.length} translations');
      }
      return List.generate(maps.length, (i) => Translation.fromMap(maps[i]));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO: translations table error: $e');
      }
      return [];
    }
  }

  Future<Map<String, String>> getTranslationVersesForChapter(
    String bookId,
    int chapter,
    String translationId,
  ) async {
    try {
      final db = await _dbHelper.database;
      // Ids are stored uppercase; an exact match keeps the index usable.
      final maps = await db.query(
        'translation_verses',
        columns: ['verse_number', 'text'],
        where: 'translation_id = ? AND book_id = ? AND chapter = ?',
        whereArgs: [translationId.toUpperCase(), bookId, chapter],
      );
      return {
        for (final map in maps)
          '$bookId.$chapter.${map['verse_number']}':
              map['text']?.toString() ?? '',
      };
    } catch (e) {
      if (kDebugMode) {
        debugPrint('BibleDAO: translation_verses error: $e');
      }
      return {};
    }
  }

  List<Book> _buildFallbackBooks() {
    return List<Book>.generate(_bookOrder.length, (index) {
      final abbr = _bookOrder[index];
      return Book(
        id: index + 1,
        abbreviation: abbr,
        name: _bookNames[abbr] ?? abbr,
        testament: index < 39 ? 'OT' : 'NT',
        order: index + 1,
        chapterCount: Book.standardChapterCounts[abbr] ?? 1,
      );
    });
  }
}

const List<String> _bookOrder = [
  'GEN',
  'EXO',
  'LEV',
  'NUM',
  'DEU',
  'JOS',
  'JDG',
  'RUT',
  '1SA',
  '2SA',
  '1KI',
  '2KI',
  '1CH',
  '2CH',
  'EZR',
  'NEH',
  'EST',
  'JOB',
  'PSA',
  'PRO',
  'ECC',
  'SNG',
  'ISA',
  'JER',
  'LAM',
  'EZK',
  'DAN',
  'HOS',
  'JOL',
  'AMO',
  'OBA',
  'JON',
  'MIC',
  'NAM',
  'HAB',
  'ZEP',
  'HAG',
  'ZEC',
  'MAL',
  'MAT',
  'MRK',
  'LUK',
  'JHN',
  'ACT',
  'ROM',
  '1CO',
  '2CO',
  'GAL',
  'EPH',
  'PHP',
  'COL',
  '1TH',
  '2TH',
  '1TI',
  '2TI',
  'TIT',
  'PHM',
  'HEB',
  'JAS',
  '1PE',
  '2PE',
  '1JN',
  '2JN',
  '3JN',
  'JUD',
  'REV',
];

const Map<String, String> _bookNames = {
  'GEN': 'Genesis',
  'EXO': 'Exodus',
  'LEV': 'Leviticus',
  'NUM': 'Numbers',
  'DEU': 'Deuteronomy',
  'JOS': 'Joshua',
  'JDG': 'Judges',
  'RUT': 'Ruth',
  '1SA': '1 Samuel',
  '2SA': '2 Samuel',
  '1KI': '1 Kings',
  '2KI': '2 Kings',
  '1CH': '1 Chronicles',
  '2CH': '2 Chronicles',
  'EZR': 'Ezra',
  'NEH': 'Nehemiah',
  'EST': 'Esther',
  'JOB': 'Job',
  'PSA': 'Psalms',
  'PRO': 'Proverbs',
  'ECC': 'Ecclesiastes',
  'SNG': 'Song of Songs',
  'ISA': 'Isaiah',
  'JER': 'Jeremiah',
  'LAM': 'Lamentations',
  'EZK': 'Ezekiel',
  'DAN': 'Daniel',
  'HOS': 'Hosea',
  'JOL': 'Joel',
  'AMO': 'Amos',
  'OBA': 'Obadiah',
  'JON': 'Jonah',
  'MIC': 'Micah',
  'NAM': 'Nahum',
  'HAB': 'Habakkuk',
  'ZEP': 'Zephaniah',
  'HAG': 'Haggai',
  'ZEC': 'Zechariah',
  'MAL': 'Malachi',
  'MAT': 'Matthew',
  'MRK': 'Mark',
  'LUK': 'Luke',
  'JHN': 'John',
  'ACT': 'Acts',
  'ROM': 'Romans',
  '1CO': '1 Corinthians',
  '2CO': '2 Corinthians',
  'GAL': 'Galatians',
  'EPH': 'Ephesians',
  'PHP': 'Philippians',
  'COL': 'Colossians',
  '1TH': '1 Thessalonians',
  '2TH': '2 Thessalonians',
  '1TI': '1 Timothy',
  '2TI': '2 Timothy',
  'TIT': 'Titus',
  'PHM': 'Philemon',
  'HEB': 'Hebrews',
  'JAS': 'James',
  '1PE': '1 Peter',
  '2PE': '2 Peter',
  '1JN': '1 John',
  '2JN': '2 John',
  '3JN': '3 John',
  'JUD': 'Jude',
  'REV': 'Revelation',
};
