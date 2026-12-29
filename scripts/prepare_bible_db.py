#!/usr/bin/env python3
"""Compact the release database and pack the asset the app ships.

Run this after `build_full_bible_db.py` (and after the gloss / lexicon
post-steps it documents) and before `scripts/validate_release.sh`. It changes
nothing a reader can observe; it only changes how the same data is stored.

Lossless packaging steps:

1. **Compact `assets/bible.db` in place.** MACULA stores one JSON syntax-tree
   document per verse, which costs ~52 MB of the file. Re-storing them as one
   gzip block per book returns byte-identical JSON for every verse while
   shrinking that to ~5 MB. The now-dead `idx_translation_ref_map_target` index
   is dropped too: nothing in the app, the build, or the validators reads
   `translation_ref_map` by target reference.

2. Cluster translated definitions by lemma so every language shares a gzip
   window with the same source hashes. Use the reader's composite lookup keys
   as the table storage order for the smaller rows, avoiding duplicate trees.

3. **Write `assets/bible.db.gz`.** The app ships this compressed file and
   unpacks it on first launch (see `lib/data/database/database_mobile.dart`).
   Platforms that store bundle resources uncompressed (iOS, macOS) then carry
   the compressed form instead of the raw one.

The compressors are both deterministic (`mtime=0`, fixed level), so the same
input database always produces the same bytes.

Usage:
    python3 scripts/prepare_bible_db.py            # compact + pack
    python3 scripts/prepare_bible_db.py --check    # verify only, change nothing
"""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import pathlib
import shutil
import sqlite3
import sys
import zlib

REPO = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_DB = REPO / "assets" / "bible.db"

# Record separator for the per-book syntax-tree blocks. JSON text cannot contain
# a raw NUL, and the tree documents contain no tab or newline either, so
# `chapter:verse<TAB>json` records joined by NUL round-trip exactly.
RECORD_SEP = b"\x00"
KEY_SEP = b"\t"

_COMPACTED_COLUMNS = ("book_id", "verses", "blob")


def _compress(data: bytes) -> bytes:
    """gzip with a fixed mtime so repeated runs produce identical bytes."""
    return gzip.compress(data, compresslevel=9, mtime=0)


def _tree_blocks(db: sqlite3.Connection) -> dict[str, tuple[int, bytes]]:
    """Group the per-verse trees into one gzip block per book.

    Returns `{book_id: (verse_count, gzipped_block)}`.
    """
    blocks: dict[str, bytearray] = {}
    counts: dict[str, int] = {}
    rows = db.execute(
        "SELECT book_id, chapter, verse, trees FROM syntax_trees "
        "WHERE trees IS NOT NULL AND length(trees) > 0 "
        "ORDER BY book_id, chapter, verse"
    )
    for book_id, chapter, verse, trees in rows:
        block = blocks.setdefault(book_id, bytearray())
        if block:
            block += RECORD_SEP
        block += f"{chapter}:{verse}".encode("utf-8")
        block += KEY_SEP
        block += trees.encode("utf-8")
        counts[book_id] = counts.get(book_id, 0) + 1
    return {book: (counts[book], _compress(bytes(block))) for book, block in blocks.items()}


def is_compacted(db: sqlite3.Connection) -> bool:
    """True when `syntax_trees` already has the block-per-book shape."""
    columns = [row[1] for row in db.execute("PRAGMA table_info(syntax_trees);")]
    return bool(columns) and columns[:1] == ["book_id"] and "blob" in columns


# Only the read-only release copy uses these keys. Retain the original id
# values and column order. The builder still needs auto-assigned integer ids.
_RELEASE_TABLES = {
    "translation_verses": """
        id INTEGER NOT NULL, translation_id TEXT NOT NULL, book_id TEXT NOT NULL,
        chapter INTEGER NOT NULL, verse_number INTEGER NOT NULL, text TEXT NOT NULL,
        PRIMARY KEY (translation_id, book_id, chapter, verse_number)
    """,
    "translation_ref_map": """
        translation_id TEXT NOT NULL, source_book_id TEXT NOT NULL,
        source_chapter INTEGER NOT NULL, source_verse INTEGER NOT NULL,
        target_book_id TEXT NOT NULL, target_chapter INTEGER NOT NULL,
        target_verse INTEGER NOT NULL, match_type TEXT NOT NULL,
        PRIMARY KEY (translation_id, source_book_id, source_chapter, source_verse)
    """,
    "cross_references": """
        id INTEGER NOT NULL, from_book TEXT NOT NULL, from_chapter INTEGER NOT NULL,
        from_verse INTEGER NOT NULL, to_book TEXT NOT NULL, to_chapter INTEGER NOT NULL,
        to_verse_start INTEGER NOT NULL, to_verse_end INTEGER NOT NULL,
        votes INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (from_book, from_chapter, from_verse, id)
    """,
    "lexicon_gloss_i18n": """
        strongs_id TEXT NOT NULL, lang TEXT NOT NULL, gloss TEXT NOT NULL,
        PRIMARY KEY (lang, strongs_id)
    """,
}


def _cluster_tables(db: sqlite3.Connection) -> bool:
    schema = dict(db.execute("SELECT name, sql FROM sqlite_master WHERE type='table'"))
    changed = False
    for name, columns in _RELEASE_TABLES.items():
        if name not in schema or "WITHOUT ROWID" in schema[name].upper():
            continue
        db.execute(f"CREATE TABLE packed ({columns}) WITHOUT ROWID")
        # Fail closed on schema drift instead of silently changing columns.
        def names(table):
            return [r[1] for r in db.execute(f"PRAGMA table_info({table})")]
        if names(name) != names("packed"):
            raise ValueError(f"Unexpected columns in {name}")
        db.execute(f"INSERT INTO packed SELECT * FROM {name}")
        db.execute(f"DROP TABLE {name}")
        db.execute(f"ALTER TABLE packed RENAME TO {name}")
        changed = True

    # Keep large definitions in a rowid table. WITHOUT ROWID spills many long
    # entries to overflow pages. The existing (lemma, lang) index serves the
    # reader. The translation writer recreates the language index on refresh.
    table = "lexicon_definition_i18n"
    if table in schema and (changed or db.execute(
        "SELECT 1 FROM sqlite_master WHERE name='idx_lexicon_definition_i18n_lang'"
    ).fetchone()):
        db.execute(f"ALTER TABLE {table} RENAME TO unclustered")
        db.execute(schema[table])
        db.execute(f"INSERT INTO {table} SELECT * FROM unclustered ORDER BY lemma, lang")
        db.execute("DROP TABLE unclustered")
        changed = True
    # May have been recreated by the gloss post-step on a previously packed DB.
    for index in ("idx_gloss_i18n_lang", "idx_translation_ref_map_target"):
        if db.execute("SELECT 1 FROM sqlite_master WHERE type='index' AND name=?", (index,)).fetchone():
            db.execute(f"DROP INDEX {index}")
            changed = True
    return changed


def compact(db_path: pathlib.Path) -> bool:
    """Upgrade both raw builds and previously tree-compacted releases."""
    db = sqlite3.connect(db_path)
    try:
        db.execute("BEGIN IMMEDIATE")
        changed = _cluster_tables(db)
        if not is_compacted(db):
            blocks = _tree_blocks(db)
            verses = sum(count for count, _ in blocks.values())
            print(f"[info] syntax_trees: {verses} verses across {len(blocks)} books")
            db.execute("DROP TABLE syntax_trees")
            db.execute(
                "CREATE TABLE syntax_trees ("
                "book_id TEXT PRIMARY KEY, "
                "verses INTEGER NOT NULL, "
                "blob BLOB NOT NULL)"
            )
            db.executemany(
                "INSERT INTO syntax_trees (book_id, verses, blob) VALUES (?, ?, ?)",
                [(book, blocks[book][0], blocks[book][1]) for book in sorted(blocks)],
            )
            changed = True
        db.commit()
        if changed or db.execute("PRAGMA freelist_count").fetchone()[0]:
            db.execute("PRAGMA page_size=4096")
            db.execute("VACUUM")
            return True
        return False
    finally:
        db.close()


def manifest_path(db_path: pathlib.Path) -> pathlib.Path:
    """The tiny build-time manifest that ties the app to this database content."""
    return db_path.with_name(db_path.stem + "_manifest.json")


def write_manifest(db_path: pathlib.Path) -> pathlib.Path:
    """Write the content hash the app checks against the bundled asset.

    The version of the bundled database is no longer a hand-bumped constant:
    it is the SHA-256 of the exact database packed into the app, so a new
    database always gets a new stamp and nobody has to remember a number.
    """
    manifest = manifest_path(db_path)
    payload = {
        "format": 1,
        "sha256": _sha256(db_path),
        "size": db_path.stat().st_size,
    }
    tmp = manifest.with_name(manifest.name + ".part")
    tmp.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    tmp.replace(manifest)
    return manifest


def pack(db_path: pathlib.Path, gz_path: pathlib.Path) -> None:
    """Write the gzip asset the app ships and the manifest that stamps it."""
    tmp = gz_path.with_name(gz_path.name + ".part")
    with db_path.open("rb") as source, tmp.open("wb") as raw:
        with gzip.GzipFile(fileobj=raw, mode="wb", compresslevel=9, mtime=0) as sink:
            shutil.copyfileobj(source, sink, 1 << 20)
    tmp.replace(gz_path)
    write_manifest(db_path)


def _sha256(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def check(db_path: pathlib.Path, gz_path: pathlib.Path) -> list[str]:
    """Return a list of problems; empty means the packaging is sound."""
    problems: list[str] = []
    if not db_path.exists():
        return [f"missing database: {db_path.relative_to(REPO)}"]
    if not gz_path.exists():
        return [
            f"missing packed asset: {gz_path.relative_to(REPO)} "
            "(run without --check)"
        ]

    db = sqlite3.connect(db_path)
    try:
        if not is_compacted(db):
            problems.append(
                "syntax_trees is not compacted (expected book_id/verses/blob); "
                "run scripts/prepare_bible_db.py"
            )
        else:
            verses = db.execute("SELECT COALESCE(SUM(verses), 0) FROM syntax_trees;").fetchone()[0]
            if verses <= 0:
                problems.append("syntax_trees holds no verses")
            problems.extend(check_syntax_blocks(db))
        for name, sql in db.execute("SELECT name, sql FROM sqlite_master WHERE type='table'"):
            if name in _RELEASE_TABLES and "WITHOUT ROWID" not in sql.upper():
                problems.append(f"{name} is not compacted. Run scripts/prepare_bible_db.py")
        for (index,) in db.execute(
            "SELECT name FROM sqlite_master WHERE type='index' AND name IN "
            "('idx_translation_ref_map_target', 'idx_gloss_i18n_lang', "
            "'idx_lexicon_definition_i18n_lang')"
        ):
            problems.append(f"{index} is still present. Run scripts/prepare_bible_db.py")
    finally:
        db.close()

    # The packed asset must decode back to exactly the database on disk.
    unpacked_hash = hashlib.sha256()
    with gzip.open(gz_path, "rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            unpacked_hash.update(chunk)
    db_hash = _sha256(db_path)
    if unpacked_hash.hexdigest() != db_hash:
        problems.append(
            f"{gz_path.name} does not decode to {db_path.name}; re-run the pack step"
        )
    manifest = manifest_path(db_path)
    if not manifest.exists():
        problems.append(
            f"missing {manifest.name}; run scripts/prepare_bible_db.py to stamp the build"
        )
    else:
        try:
            data = json.loads(manifest.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                problems.append(f"{manifest.name} is not a JSON object")
            else:
                if data.get("format") != 1:
                    problems.append(f"{manifest.name} has an unsupported format")
                if data.get("sha256") != db_hash:
                    problems.append(
                        f"{manifest.name} does not match {db_path.name}; re-run the pack step"
                    )
                if data.get("size") != db_path.stat().st_size:
                    problems.append(
                        f"{manifest.name} size does not match {db_path.name}; re-run the pack step"
                    )
        except (OSError, ValueError, TypeError, AttributeError) as error:
            problems.append(f"unreadable {manifest.name}: {error}")
    return problems


def check_syntax_blocks(db: sqlite3.Connection) -> list[str]:
    """Validate the actual records, rather than trusting stored verse counts."""
    problems = []
    actual = set()
    for book, declared, blob in db.execute("SELECT book_id, verses, blob FROM syntax_trees"):
        try:
            records = gzip.decompress(blob).decode("utf-8").split("\x00")
            if len(records) != declared:
                problems.append(f"{book}: declared {declared} trees, decoded {len(records)}")
            for record in records:
                key, document = record.split("\t", 1)
                chapter, verse = map(int, key.split(":"))
                reference = (book, chapter, verse)
                if chapter < 1 or verse < 1 or reference in actual:
                    raise ValueError(f"invalid or duplicate reference {key}")
                trees = json.loads(document)
                if not isinstance(trees, list) or not trees or not all(isinstance(t, dict) for t in trees):
                    raise ValueError(f"invalid tree document at {key}")
                actual.add(reference)
        except (OSError, EOFError, UnicodeError, ValueError, TypeError, zlib.error) as error:
            problems.append(f"{book}: unreadable syntax block: {error}")
    # Small compaction fixtures can omit the corpus; release validation requires
    # this table before invoking us, so the production check is always exact.
    if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='verses'").fetchone():
        expected = set(db.execute("SELECT book_id, chapter, verse_number FROM verses"))
        missing, extra = expected - actual, actual - expected
        if missing or extra:
            problems.append(f"syntax coverage: {len(missing)} missing and {len(extra)} noncanonical verses")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", default=str(DEFAULT_DB), help="database to compact")
    parser.add_argument("--check", action="store_true", help="verify only, change nothing")
    args = parser.parse_args()

    db_path = pathlib.Path(args.db).resolve()
    gz_path = db_path.with_name(db_path.name + ".gz")

    if args.check:
        problems = check(db_path, gz_path)
        for problem in problems:
            print(f"[FAIL] {problem}", file=sys.stderr)
        if problems:
            return 1
        print(f"[ok  ] {db_path.name} is compacted and {gz_path.name} decodes to it")
        return 0

    if not db_path.exists():
        print(f"[FAIL] missing database: {db_path}", file=sys.stderr)
        return 1

    before = db_path.stat().st_size
    compact(db_path)
    after = db_path.stat().st_size
    pack(db_path, gz_path)

    print(f"[ok  ] {db_path.name}: {before / 1048576:.1f} MiB -> {after / 1048576:.1f} MiB")
    print(
        f"[ok  ] {gz_path.name}: {gz_path.stat().st_size / 1048576:.1f} MiB "
        f"(asset the app ships)"
    )

    problems = check(db_path, gz_path)
    for problem in problems:
        print(f"[FAIL] {problem}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    raise SystemExit(main())
