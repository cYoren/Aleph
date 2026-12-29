# Original Bible Agent Contract

## Mission and canonical location

Offline-first original-language Bible reader for iOS, Android, and macOS with Hebrew and Greek text, morphology, lexicons, translations, and SQLite data. Canonical VPS working copy: `/root/projects/original-bible-open-source`. GitHub: `https://github.com/cYoren/Aleph`.

## Start here

1. Check `git remote -v`, `git status --short --branch`, and the current branch.
2. Read `docs/README.md` (the docs index), then `README.md`, `CONTRIBUTING.md`,
   and `ROADMAP.md`.
3. Keep `assets/bible.db` untracked and generated from the documented source pipeline.
4. Preserve attribution, license compatibility, translation provenance, and strict coverage thresholds.

## Setup and verification

```bash
flutter pub get
python3 scripts/build_full_bible_db.py --output assets/bible.db --cache-dir /tmp/original_bible_db_cache --strict-coverage --fill-kjv-gaps --emit-coverage-report build/coverage_report.json
python3 scripts/prepare_bible_db.py         # compacts bible.db and writes bible.db.gz
./scripts/validate_release.sh               # data gates + the python pipeline tests
flutter analyze
flutter test
```

The release database carries five layers the definition sheet reads directly:
`lexicon` (flattened entry text), `lexicon_senses` (numbered senses from BDB and
Abbott-Smith), `lexicon_roots` (TWOT root per Strong's id), the participant
columns on `words` (`subject_text`/`referent_text`), and `syntax_trees`.
`validate_release.sh` fails if senses, roots or participant links are thin, so a
build that skips the extended lexicon (or a source that moved) stops there rather
than shipping a sheet with nothing in it.

Before any store build, run `scripts/release_preflight.sh`: release data
gates, `flutter analyze`, `flutter test`, the bundled-database asset, and (on a
Mac) a simulator launch pass that fails unless the app actually paints on an
iPhone and an iPad. `scripts/sim_launch_check.py` is the launch pass on its own.

Telemetry is release-only by construction (`lib/core/telemetry_gate.dart` and
`lib/core/telemetry_startup.dart`): a release build reports, every other build is
silent. A build that must stay silent skips `SentryFlutter.init` entirely, because
the SDK throws on a null DSN rather than ignoring it.

Release artifacts require separate verification for Android, iOS, and macOS. Do not claim a store release from a successful local build alone. Never commit keystores, provisioning files, credentials, generated databases, or private exports.

## Over-the-air updates (Shorebird)

`shorebird.yaml` is committed, bundled as an asset, and carries the id of the
`Aleph` app in our Shorebird organisation (`3ed447b0-…`, created 2026-11-23).
`shorebird_code_push` is a dependency so the app can read patch state.

**A patch only reaches a build made by the Shorebird CLI.** `flutter build`
produces a binary with no updater in it, so the first OTA-capable build is the
next store release, built like this on the Mac (CLI at `~/.local/bin/shorebird`;
it reads `SHOREBIRD_TOKEN` from the ops vault, so
`bwenv .config/shorebird/env -- shorebird …`):

```bash
shorebird release android
shorebird release ios
```

The release takes its version from `pubspec.yaml` (`--release-version` is only for aar and
ios-framework releases), so bump the version before releasing, not on the command line.

Once that build is live, a Dart-only fix ships without a review (an asset change needs `--allow-asset-diffs` and the
warning that comes with it):

```bash
shorebird patch android --release-version 1.0.8+31
shorebird patch ios     --release-version 1.0.8+31
```

What a patch cannot do: change native code, the plist or manifest, or the
version the store shows. It has to name the exact release version it targets,
so never delete a release whose patches are still in the wild. `shorebird
release` builds with the Flutter bundled in the CLI (3.50.1, Dart 3.14, at the
time of writing), not the local SDK, so treat it as a Flutter bump: run
`scripts/release_preflight.sh` against the Shorebird build too, including the
simulator launch pass.

A Shorebird release build asks Shorebird's servers for a patch at launch. `android/app/src/main/AndroidManifest.xml`
declares `android.permission.INTERNET` for exactly that reason: the CLI refuses to release or
patch a manifest without it (the debug and profile manifests already had it). There
is no privacy file in this repo: the policy is published per locale through
`fastlane/metadata/*/privacy_url.txt`, so the update check has to be disclosed
there and in the store privacy answers before such a build ships.

## Data and product safety

Treat translation, morphology, lexicon, and attribution changes as content correctness changes. Read the relevant source and coverage report before changing generated data. Keep the product positioned as an offline Bible reader, not a clinical or general-purpose app.

Use Git-backed branches and PRs. Include the exact database command, coverage result, platform checks, and attribution impact in PRs.

## The tip jar (2026-11-11)

Aleph has nothing to buy and stays that way. Settings has one row, **Support
Aleph**, which opens a sheet with three CONSUMABLE tips. They unlock nothing, and
the sheet says so before the buttons.

| Product | Price | Kind | Store state |
| --- | --- | --- | --- |
| `support_small` | 2.99 | CONSUMABLE | App Store: created, IAP version + en-US localization, needs a review screenshot |
| `support_medium` | 9.99 | CONSUMABLE | same |
| `support_large` | 24.99 | CONSUMABLE | same |
| all three | — | — | **Google Play: the products do not exist yet.** Create them in the Play Console (consumables, same ids and prices) before shipping: the Play publishing API refuses every IAP call with `403: migrate to the new publishing API`. The default 1.0.9+33 candidate keeps `ALEPH_TIPS` off until both stores have the products and a sandbox purchase passes |

Code: `lib/core/support_service.dart` (products, pricing from the store, purchase
and completion handling) and `lib/features/settings/support_sheet.dart` (the
sheet). Entry points: the Settings row only. Nothing prompts, nothing nags, and
there is no restore button because a tip is consumable and can be given again.

Never do these: never gate a feature behind a tip, never add a subscription or
ads, never hardcode a price, never thank the reader before the store confirms
the payment, and never add a tip jar anywhere except Settings.

Before a store release of this change:

1. `flutter test`, `flutter analyze` and `ls`-check the generated l10n: the
   eleven support strings exist in all eight `lib/l10n/app_*.arb` files and the
   generated files under `lib/l10n/generated/` are committed (regenerate with
   `flutter gen-l10n` after any string change).
2. Build on the Mac; the current source version is `1.0.9+33` in `pubspec.yaml`
   and `RELEASE_SUMMARY.md`. Check the next free build number on App Store
   Connect before uploading; do not reuse a number another upload took.
3. Attach a review screenshot to each of the three IAP versions
   (`asc iap versions images create`), then add them to the same review
   submission as the app version (`asc iap versions submit`).
4. Run the existing `./scripts/validate_release.sh` and the full test suite; the
   support sheet tests are `test/support_test.dart`.
5. Store copy is already updated: `fastlane/metadata/en-US/description.txt`,
   `release_notes.txt` and `review_information/notes.txt` name the tip jar and
   explain that nothing is delivered and how to test a tip.
6. A real sandbox tip on both platforms before submitting. Play first, App Store
   second.

## Docs write rules

`docs/README.md` is the only docs entry point: it lists every Markdown file,
its owner, and what is historical. Entry points point at that index, never at
a dated snapshot, launch kit, or session report.

Precedence: code and live systems (stores, CI, `pubspec.yaml`) over current
guidance over historical records. A doc with no status line and no index row
is unverified: check it against code before citing it, and fix or flag a
wrong doc in the PR that found it.

Canonical owner per fact, other copies are pointers:
- Version: `pubspec.yaml`. Release parity for the current candidate:
  `RELEASE_SUMMARY.md`, which expires at the next release and is rewritten,
  not appended to, for the next candidate.
- Direction: `ROADMAP.md`. Positioning and listing claims: `MARKETING.md`,
  re-checked against the shipped release before reuse. Launch material is
  per-release and historical the day the next version ships.
- Deployment procedure: `DEPLOYMENT.md`. Open-source channels:
  `PUBLISHING.md`. Windows packaging: `docs/WINDOWS_STORE_MSIX.md`.
- Greek speech runtime: `docs/tasks/greek-speech-2.md`. The embedded-voices
  1.13.8 files are superseded research, bannered in place.
- Screenshot sets: `screenshots/README.md`; capture provenance:
  `store-screenshots/README.md`.

Writing a doc:
- New doc needs an index row in `docs/README.md` and a status header
  (current or historical, date, owner, supersedes or expiry line) in the
  same PR. No new top-level doc when a canonical doc already owns the topic.
- Audits, plans, handoffs, session results and status reports are born
  historical with a date in the header. When superseded, move them to
  `docs/archive/` with an archived banner, leave a pointer stub at the old
  path, and add them to `docs/archive/README.md`. Never delete them.
- Generated files are stamped by their generator and never hand-edited.
  `fastlane/README.md` is generated by fastlane init.
- Agent prompts are not docs and get no status header: `WORKER.md` and the
  copy-whole-file prompts in `docs/tasks/` (`embedded-voices.md`,
  `international-lexicon.md`, `translation-volume-only.md`). They are listed
  as exempt in the index. `queue.md` is the living queue those prompts read;
  its task Status lines are the state, update them in the PR that does the
  work.
