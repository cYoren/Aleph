# Reader data: export, delete and backup

Status: current, 2026-12-29. Owner: data and privacy. Describes the reader
data export format version 1 and the delete-all behaviour in Settings.

## Export format version 1

Settings > Your data > Export reader data writes a UTF-8 JSON file named
`aleph-reader-data-YYYYMMDD-HHmmss.json` and opens the system share sheet. The
document is self-describing and versioned:

```json
{
  "format": "aleph-reader-export",
  "formatVersion": 1,
  "exportedAt": "2026-12-29T12:00:00.000Z",
  "appVersion": "1.0.10",
  "tables": {
    "bookmarks": [],
    "srs_progress": [],
    "srs_reviews": [],
    "memorization_passages": [],
    "notes": [],
    "highlights": [],
    "reading_progress": [],
    "reader_progress": []
  },
  "preferences": {}
}
```

- `format` is always `aleph-reader-export`.
- `formatVersion` is `1`. A future change to the shape must increment it.
- `exportedAt` is UTC in ISO 8601.
- `appVersion` is the release version string.
- `tables` maps each table name to its rows exactly as stored in
  `user_data.db`. Tables that do not exist are omitted.
- `preferences` maps every stored preference key to its value. It includes
  settings, reading position, streak, consent choices, the analytics identity
  and AI usage counters.

Import is not part of format version 1. This file documents what the app
writes so an import can be designed against a stable shape later.

## Delete all reader data

Settings > Your data > Delete all reader data removes, after a confirmation
that names the items:

- every row in `bookmarks`, `srs_progress`, `srs_reviews`,
  `memorization_passages`, `notes`, `highlights`, `reading_progress` and
  `reader_progress`
- every shared preference: settings, reading position, streak, consent
  choices, analytics identity, AI counters, first-run timestamps and review
  prompt state
- the pending review reminder notification
- temporary `aleph-reader-data-*.json` export files
- in-flight analytics sends and pending milestone stamps

Preferences are cleared before the database rows: if preferences cannot be
cleared, the database rows are left untouched so the next start cannot migrate
the old preference progress back, and the failure is reported. The operation
reports any part that failed and can be run again. After it succeeds the app
reloads settings and returns to language selection, which is what a fresh
install shows.

## What counts as progress

`user_data.db` holds everything a reader would call progress and is the only
database file Android backup keeps. The `reader_progress` table (user_version 7)
stores these keys:

| Key | Decision | Stored in `reader_progress` |
| --- | --- | --- |
| `streak` (and v1.0.9 `streakCount`, `streakLastDay`; `streakRecord` from earlier unreleased builds) | Progress | yes, `{"count":N,"day":"YYYY-MM-DD"}` |
| `readingPosition` (and legacy `lastReadBook`, `lastReadChapter`, `verse:<book>:<chapter>`) | Progress | yes, `{"book":..,"chapter":..,"verse":..}` |
| `activePathBook` | Progress (the book path the reader chose) | yes, empty string means no active path |
| `firstRunLaunchAt`, `firstRunLettersAt`, `firstRunVerseAt`, `firstRunReviewAt`, `firstRunGreek`, `firstRunSkipped` | Learning milestones | yes |
| `usageSharingEnabled`, `analyticsDistinctId`, `installDay`, `lastOpenPingDay`, `firstValueAt` | Consent and identifiers | no, left out of backup |
| `aiExplainEnabled`, `aiProUnlocked`, `aiExplainQuota`, `aiExplainUsedToday`, `aiExplainUsageDay` | Consent and AI counters | no, left out of backup |
| `crashReportingEnabled`, `hasCompletedOnboarding`, `themeMode`, `fontSize`, `translation`, `appLanguage`, `tradition`, `learningModeEnabled`, `readerModeEnabled`, `hebrewTextDisplay`, `showPronunciation`, `showSenseUnits`, `showWordConnections`, `hasSeenReadingHint`, `hasManuallySelectedTranslation`, `reviewReminderEnabled`, `recitationRate`, `voice:<language>`, `explainHealthSamples`, `reviews/prompt-state-v1` | Settings and diagnostics | no; start fresh after a phone change on Android |

The migration runs on every database open in one transaction. It copies the
preference value into the table when the row is missing, keeps the old
preference value in place, and for the streak keeps the newest valid day and
then the higher count when both exist. Readers read the table first and fall
back to the preference value if the row is missing or the migration failed, so
an interrupted migration shows the old streak and retries on the next start.
Delete all reader data clears both the table and preferences, so an old
preference value cannot come back after a restart.

## Platform backup

Android: `android/app/src/main/res/xml/backup_rules.xml` (Android 11 and
earlier) and `data_extraction_rules.xml` (Android 12 and later) back up
`user_data.db` and its SQLite side files (`-journal`, `-wal`, `-shm`), which
hold the reader's learning progress, bookmarks and review history. sqflite on
Android leaves WAL disabled by default (`WAL_ENABLED_BY_DEFAULT = false`), so
the usual side file is `-journal`; `-wal` and `-shm` are included in case WAL is
ever enabled. The rules leave out `FlutterSharedPreferences.xml`, so consent
switches, analytics identifiers, AI counters and settings do not come back on a
new phone without a fresh choice. The bundled Bible database is generated again
from the app bundle and is not backed up.

iOS and macOS keep today's behaviour: standard backup and device transfer
include the app container, so preferences (including consent switches and the
analytics id) and `user_data.db` both return on a new device. Excluding
consent and identifiers on iOS and macOS is a follow-up, not part of this
ticket; no untested Swift change is shipped here.
