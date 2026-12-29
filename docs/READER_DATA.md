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
  "appVersion": "1.0.9",
  "tables": {
    "bookmarks": [],
    "srs_progress": [],
    "srs_reviews": [],
    "memorization_passages": [],
    "notes": [],
    "highlights": [],
    "reading_progress": []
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
  `memorization_passages`, `notes`, `highlights` and `reading_progress`
- every shared preference: settings, reading position, streak, consent
  choices, analytics identity, AI counters, first-run timestamps and review
  prompt state
- the pending review reminder notification
- in-flight analytics sends and pending milestone stamps

The operation reports any part that failed and can be run again. After it
succeeds the app reloads settings and returns to language selection, which is
what a fresh install shows.

## Platform backup

Android: `android/app/src/main/res/xml/backup_rules.xml` (Android 11 and
earlier) and `data_extraction_rules.xml` (Android 12 and later) back up only
`user_data.db`, which holds the reader's learning progress, bookmarks and
review history. They leave out `FlutterSharedPreferences.xml`, so consent
switches, analytics identifiers, settings and streak do not come back on a new
phone without a fresh choice. The bundled Bible database is generated again
from the app bundle and is not backed up.

iOS and macOS: `ios/Runner/AppDelegate.swift` and `macos/Runner/AppDelegate.swift`
mark the app container's `Library/Preferences` directory itself as excluded
from backup at launch. Excluding the directory, rather than the plist file,
survives `cfprefsd` rewriting the plist, so consent switches, the analytics id,
settings and streak stay out of iCloud backup and device transfer while
`user_data.db` stays in the standard backup.
