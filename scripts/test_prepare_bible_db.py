#!/usr/bin/env python3
"""Tests for the release-database compaction step.

Run directly:

    python3 scripts/test_prepare_bible_db.py

Covers the properties the shrink work depends on:

* every verse's syntax-tree JSON round-trips byte-for-byte,
* the stored record layout is pinned (`chapter:verse<TAB>json`, NUL separated),
  so the Dart decoder in `lib/data/database/daos/bible_dao.dart` can rely on it,
* the dead `idx_translation_ref_map_target` index is gone,
* compaction is idempotent (a second run changes nothing),
* `--check` accepts a correctly prepared pair and rejects a stale pack.
"""

from __future__ import annotations

import gzip
import json
import pathlib
import sqlite3
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

import prepare_bible_db as prep  # noqa: E402

LEGACY_SCHEMA = """
    CREATE TABLE syntax_trees (
        book_id TEXT NOT NULL,
        chapter INTEGER NOT NULL,
        verse INTEGER NOT NULL,
        trees TEXT NOT NULL,
        PRIMARY KEY (book_id, chapter, verse)
    );
    CREATE TABLE translation_ref_map (
        translation_id TEXT NOT NULL,
        source_book_id TEXT NOT NULL,
        source_chapter INTEGER NOT NULL,
        source_verse INTEGER NOT NULL,
        target_book_id TEXT NOT NULL,
        target_chapter INTEGER NOT NULL,
        target_verse INTEGER NOT NULL,
        match_type TEXT NOT NULL,
        PRIMARY KEY (translation_id, source_book_id, source_chapter, source_verse)
    );
    CREATE INDEX idx_translation_ref_map_target
        ON translation_ref_map(translation_id, target_book_id, target_chapter, target_verse);
"""


def _block(db: sqlite3.Connection, book_id: str) -> bytes:
    blob = db.execute(
        "SELECT blob FROM syntax_trees WHERE book_id = ?", (book_id,)
    ).fetchone()[0]
    return gzip.decompress(blob)


def _decode(block: bytes) -> dict[str, str]:
    """Independent decoder mirroring the Dart reader."""
    out: dict[str, str] = {}
    for record in block.split(b"\x00"):
        key, _, value = record.partition(b"\t")
        out[key.decode("utf-8")] = value.decode("utf-8")
    return out


class PrepareBibleDbTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.db_path = pathlib.Path(self._tmp.name) / "bible.db"
        db = sqlite3.connect(self.db_path)
        db.executescript(LEGACY_SCHEMA)
        self.rows = [
            ("GEN", 1, 1, '[{"c":"cl"}]'),
            ("GEN", 1, 2, '[{"c":"cl","u":"PP-V-S-O"}]'),
            ("GEN", 2, 1, '[{"t":"בָּרָ֣א"}]'),
            ("EXO", 1, 1, '[{"c":"np"}]'),
        ]
        db.executemany("INSERT INTO syntax_trees VALUES (?, ?, ?, ?)", self.rows)
        db.commit()
        db.close()

    def test_already_compacted_release_reorders_without_losing_data(self):
        prep.compact(self.db_path)
        db = sqlite3.connect(self.db_path)
        self.addCleanup(db.close)
        db.executescript("""
            CREATE TABLE translation_verses (
                id INTEGER PRIMARY KEY, translation_id TEXT, book_id TEXT,
                chapter INTEGER, verse_number INTEGER, text TEXT,
                UNIQUE(translation_id, book_id, chapter, verse_number));
            INSERT INTO translation_verses VALUES (17, 'KJV', 'GEN', 1, 1, 'In the beginning');
            CREATE TABLE cross_references (
                id INTEGER PRIMARY KEY, from_book TEXT, from_chapter INTEGER,
                from_verse INTEGER, to_book TEXT, to_chapter INTEGER,
                to_verse_start INTEGER, to_verse_end INTEGER, votes INTEGER);
            INSERT INTO cross_references VALUES (8,'GEN',1,1,'JHN',1,1,2,3);
            INSERT INTO cross_references VALUES (2,'GEN',1,1,'PSA',1,1,1,3);
            CREATE TABLE lexicon_gloss_i18n (
                strongs_id TEXT, lang TEXT, gloss TEXT, PRIMARY KEY(strongs_id, lang));
            INSERT INTO lexicon_gloss_i18n VALUES ('G3056','pt','palavra');
            CREATE TABLE lexicon_definition_i18n (
                lemma TEXT, lang TEXT, definition TEXT, source_definition_sha256 TEXT,
                PRIMARY KEY(lemma,lang));
            CREATE INDEX idx_lexicon_definition_i18n_lang ON lexicon_definition_i18n(lang);
            INSERT INTO lexicon_definition_i18n VALUES ('λόγος','pt','palavra','hash');
            INSERT INTO lexicon_definition_i18n VALUES ('λόγος','de','Wort','hash');
            INSERT INTO lexicon_definition_i18n VALUES ('א','zh','字',NULL);
            INSERT INTO translation_ref_map VALUES ('KJV','GEN',1,1,'GEN',1,1,'exact');
        """)

        def snapshot():
            return {name: sorted(db.execute(f"SELECT * FROM {name}"))
                    for name in [*prep._RELEASE_TABLES, "lexicon_definition_i18n"]}

        original = snapshot()
        gz_path = self.db_path.with_name(self.db_path.name + ".gz")
        prep.pack(self.db_path, gz_path)
        errors = prep.check(self.db_path, gz_path)
        self.assertTrue(any("translation_verses is not compacted" in e for e in errors))
        self.assertTrue(prep.compact(self.db_path))
        prep.pack(self.db_path, gz_path)
        self.assertEqual(prep.check(self.db_path, gz_path), [])
        self.assertEqual(original, snapshot())
        self.assertEqual(db.execute("PRAGMA integrity_check").fetchone()[0], "ok")
        self.assertEqual(db.execute(
            "SELECT definition FROM lexicon_definition_i18n WHERE lang='pt' AND lemma='λόγος'"
        ).fetchone(), ("palavra",))
        self.assertFalse(prep.compact(self.db_path))

    def test_unknown_column_rolls_back_entire_rewrite(self):
        db = sqlite3.connect(self.db_path)
        self.addCleanup(db.close)
        db.execute("ALTER TABLE translation_ref_map ADD COLUMN provenance TEXT")
        with self.assertRaisesRegex(ValueError, "Unexpected columns"):
            prep.compact(self.db_path)
        self.assertFalse(prep.is_compacted(db))
        self.assertIn("provenance", [r[1] for r in db.execute("PRAGMA table_info(translation_ref_map)")])
        self.assertIsNone(db.execute("SELECT name FROM sqlite_master WHERE name='packed'").fetchone())

    def test_every_verse_round_trips(self) -> None:
        prep.compact(self.db_path)
        db = sqlite3.connect(self.db_path)
        try:
            expected = {(b, c, v): t for b, c, v, t in self.rows}
            got: dict[tuple[str, int, int], str] = {}
            for book_id, _, _ in db.execute("SELECT book_id, verses, blob FROM syntax_trees"):
                for key, value in _decode(_block(db, book_id)).items():
                    chapter, verse = key.split(":")
                    got[(book_id, int(chapter), int(verse))] = value
            self.assertEqual(got, expected)
        finally:
            db.close()

    def test_record_layout_is_pinned(self) -> None:
        prep.compact(self.db_path)
        db = sqlite3.connect(self.db_path)
        try:
            # One record per verse: `chapter:verse<TAB>json`, NUL separated, in
            # (chapter, verse) order. The Dart reader depends on exactly this.
            expected = b"\x00".join(
                f"{chapter}:{verse}".encode("utf-8") + b"\t" + trees.encode("utf-8")
                for book, chapter, verse, trees in self.rows
                if book == "GEN"
            )
            self.assertEqual(_block(db, "GEN"), expected)
            self.assertEqual(_block(db, "EXO"), b'1:1\t[{"c":"np"}]')
        finally:
            db.close()

    def test_verse_counts_are_stored(self) -> None:
        prep.compact(self.db_path)
        db = sqlite3.connect(self.db_path)
        try:
            counts = dict(db.execute("SELECT book_id, verses FROM syntax_trees"))
            self.assertEqual(counts, {"GEN": 3, "EXO": 1})
        finally:
            db.close()

    def test_dead_index_is_dropped(self) -> None:
        prep.compact(self.db_path)
        db = sqlite3.connect(self.db_path)
        try:
            remaining = db.execute(
                "SELECT COUNT(*) FROM sqlite_master "
                "WHERE type = 'index' AND name = 'idx_translation_ref_map_target'"
            ).fetchone()[0]
            self.assertEqual(remaining, 0)
        finally:
            db.close()

    def test_compaction_is_idempotent(self) -> None:
        self.assertTrue(prep.compact(self.db_path))
        digest_before = _block(sqlite3.connect(self.db_path), "GEN")
        self.assertFalse(prep.compact(self.db_path))
        digest_after = _block(sqlite3.connect(self.db_path), "GEN")
        self.assertEqual(digest_before, digest_after)

    def test_values_with_whitespace_survive_the_first_tab_split(self) -> None:
        # Parser robustness only: real MACULA JSON is minified, but a value
        # containing a tab or newline must still round-trip, because the reader
        # splits on the *first* tab and NUL can never appear in JSON.
        awkward = '[{"t":"a\tb\nc"}]'
        db = sqlite3.connect(self.db_path)
        db.execute(
            "INSERT INTO syntax_trees VALUES (?, ?, ?, ?)", ("EXO", 1, 2, awkward)
        )
        db.commit()
        db.close()
        prep.compact(self.db_path)
        db = sqlite3.connect(self.db_path)
        try:
            self.assertEqual(_decode(_block(db, "EXO"))["1:2"], awkward)
        finally:
            db.close()

    def test_check_accepts_prepared_pair_and_rejects_stale_pack(self) -> None:
        gz_path = self.db_path.with_name(self.db_path.name + ".gz")
        prep.compact(self.db_path)
        prep.pack(self.db_path, gz_path)
        self.assertEqual(prep.check(self.db_path, gz_path), [])

        # A pack that predates the database is a packaging bug the app would
        # ship silently, so it must fail loudly.
        gz_path.write_bytes(gzip.compress(b"not the database", mtime=0))
        problems = prep.check(self.db_path, gz_path)
        self.assertTrue(any("does not decode" in problem for problem in problems))

    def test_check_reports_an_uncompacted_database(self) -> None:
        gz_path = self.db_path.with_name(self.db_path.name + ".gz")
        prep.pack(self.db_path, gz_path)
        problems = prep.check(self.db_path, gz_path)
        self.assertTrue(any("not compacted" in problem for problem in problems))

    def test_pack_writes_a_manifest_tied_to_the_database_content(self) -> None:
        gz_path = self.db_path.with_name(self.db_path.name + ".gz")
        prep.compact(self.db_path)
        prep.pack(self.db_path, gz_path)
        manifest = prep.manifest_path(self.db_path)
        data = json.loads(manifest.read_text(encoding="utf-8"))
        self.assertEqual(data["format"], 1)
        self.assertEqual(data["sha256"], prep._sha256(self.db_path))
        self.assertEqual(data["size"], self.db_path.stat().st_size)
        self.assertEqual(prep.check(self.db_path, gz_path), [])

        # A stale manifest must fail the release gate.
        db = sqlite3.connect(self.db_path)
        db.execute("UPDATE syntax_trees SET verses = verses + 1 WHERE book_id = 'GEN'")
        db.commit()
        db.close()
        problems = prep.check(self.db_path, gz_path)
        self.assertTrue(any("manifest" in problem for problem in problems))

        # A manifest that is valid JSON but not an object must be reported, not
        # crash the check with an AttributeError.
        manifest.write_text("[]", encoding="utf-8")
        problems = prep.check(self.db_path, gz_path)
        self.assertTrue(any("not a JSON object" in problem for problem in problems))


class SyntaxCoverageTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.addCleanup(self.db.close)
        self.db.executescript('CREATE TABLE verses(book_id TEXT, chapter INTEGER, verse_number INTEGER); CREATE TABLE syntax_trees(book_id TEXT, verses INTEGER, blob BLOB);')
        self.db.execute("INSERT INTO verses VALUES ('GEN',1,1)")
        self.write('1:1\t[{"c":"cl"}]', 1)

    def write(self, text, count):
        self.db.execute('DELETE FROM syntax_trees')
        self.db.execute("INSERT INTO syntax_trees VALUES ('GEN',?,?)", (count, gzip.compress(text.encode())))

    def test_exact_coverage_passes(self):
        self.assertEqual(prep.check_syntax_blocks(self.db), [])

    def test_missing_canonical_verse_fails(self):
        self.db.execute("INSERT INTO verses VALUES ('GEN',1,2)")
        self.assertTrue(any('1 missing' in p for p in prep.check_syntax_blocks(self.db)))

    def test_declared_counts_cannot_hide_missing_records(self):
        self.write('1:1\t[{"c":"cl"}]', 31152)
        self.assertTrue(any('declared' in p for p in prep.check_syntax_blocks(self.db)))

    def test_duplicate_records_fail(self):
        self.write('1:1\t[{"c":"cl"}]\x001:1\t[{"c":"cl"}]', 2)
        self.assertTrue(any('duplicate' in p for p in prep.check_syntax_blocks(self.db)))

    def test_empty_or_invalid_tree_documents_fail(self):
        for document in ['[]', '{}', 'invalid json']:
            self.write('1:1\t' + document, 1)
            self.assertTrue(prep.check_syntax_blocks(self.db))

    def test_corrupt_compressed_data_fails(self):
        self.db.execute("UPDATE syntax_trees SET blob = X'000102'")
        self.assertTrue(prep.check_syntax_blocks(self.db))


if __name__ == "__main__":
    unittest.main(verbosity=2)
