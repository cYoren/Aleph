# Aleph: Hebrew and Greek Bible reader with interlinear lexicon and morphology

Aleph is a free, open source Bible study app for reading the Bible in its original
languages: the Hebrew Scriptures (Tanakh, Old Testament) and the Greek New Testament,
word by word. Tap any Hebrew or Greek word for its lexicon entry, morphology parsing
(stem, tense, person, number, gender, case), transliteration and occurrences, with a
translation in your own language beside the original text. The whole text, lexicons
and translations work offline on iOS, Android and macOS. No account needed to read.

It is made for seminary students, pastors, Bible teachers, biblical Hebrew and Koine
Greek learners, and anyone who wants to read Genesis in Hebrew or John in Greek
instead of only reading about them. Start from the Hebrew and Greek alphabet guide,
or open straight to a passage.

<p>
  <img src="screenshots/store/iphone/en-US/01_reading.png" alt="Reading Hebrew Bible text in Aleph" width="220">
  <img src="screenshots/store/iphone/en-US/02_word.png" alt="Hebrew word lexicon and morphology lookup in Aleph" width="220">
  <img src="screenshots/store/iphone/en-US/05_home.png" alt="Aleph home screen" width="220">
</p>

## Features

- **Interlinear original language reading:** Hebrew and Greek source text with
  transliteration, word level lexicon (Brown Driver Briggs for Hebrew, Abbott-Smith
  for Greek) and complete morphology parsing for every word.
- **Your translation beside the original:** eight enabled translations and eight
  interface languages, listed below.
- **Learn the vocabulary:** frequency ordered vocabulary decks with spaced repetition
  (FSRS), an alphabet guide, and parsing practice, so common words unlock most of
  the text first.
- **Study tools:** cross-references from OpenBible.info, syntax trees and participant
  data from MACULA Hebrew and Greek, Strong's dictionary definitions, and Hebrew root
  (shoresh) grouping. Data sources and licenses are credited below.
- **Hear Greek read aloud:** optional offline Greek recitation voice pack (Piper),
  downloaded in Settings. See the data sources section for details and limits.
- **Offline first:** the Bible text, lexicons and translations live in a local SQLite
  database on the device. Web is intentionally disabled for now.
- **Open source:** AGPL-3.0, built with Flutter. Build it from source below.

Enabled translations in current release DB:
- `KJV` (en; Berean Standard Bible text, shown as BSB)
- `LUTHER1912` (de)
- `SYNODAL` (ru)
- `ALMEIDA` (pt)
- `OSTERVALD` (fr)
- `VALERA1909` (es)
- `CUVS` (zh)
- `KOREAN` (ko)

Supported interface languages:
- English (`en`)
- Portuguese (`pt`)
- German (`de`)
- French (`fr`)
- Spanish (`es`)
- Russian (`ru`)
- Chinese Simplified (`zh`)
- Korean (`ko`)

## Platform Scope

Current release target:
- iOS
- Android
- macOS

Web is intentionally disabled for now because the local database workflow is offline-first.

## Prerequisites

- Flutter SDK (stable)
- Dart SDK (from Flutter)
- Python 3.9+
- SQLite CLI (`sqlite3`)
- Xcode (for iOS/macOS)
- Android Studio + Android SDK (for Android)

## Build from source (quickstart)

1. Install dependencies:
```bash
flutter pub get
```

2. Build the production database asset:
```bash
python3 scripts/build_full_bible_db.py \
  --output assets/bible.db \
  --cache-dir /tmp/original_bible_db_cache \
  --strict-coverage \
  --fill-kjv-gaps \
  --emit-coverage-report build/coverage_report.json
```

3. Fold the translated lexicon glosses into it. The build script recreates
   `assets/bible.db` from scratch, so this has to run after it every time:
```bash
python3 scripts/apply_gloss_translations.py
```
   Skipping this is not fatal: the app falls back to English glosses: but
   readers on the other seven languages lose their word meanings.

4. Compact the database and pack the asset the app bundles. This reshapes the
   syntax trees into compressed per-book blocks and writes `assets/bible.db.gz`,
   which is what `pubspec.yaml` ships; the app unpacks it on first launch. Run it
   after every database build, or the build fails on a missing asset:
```bash
python3 scripts/prepare_bible_db.py
```

5. Verify the reference files for the optional Greek voice pack.
```bash
python3 scripts/fetch_embedded_voices.py
```

6. Run the app. To hear Greek chapters with Piper, download the voice in Settings.
```bash
flutter run
```

## Release Checklist

1. Build `assets/bible.db`:
```bash
python3 scripts/build_full_bible_db.py \
  --output assets/bible.db \
  --cache-dir /tmp/original_bible_db_cache \
  --strict-coverage \
  --fill-kjv-gaps \
  --emit-coverage-report build/coverage_report.json
python3 scripts/apply_gloss_translations.py
```

   Pack after importing translations. The generated manifest fingerprints the
   database so upgrades install changed content automatically. Verify the
   voice sources against the pins used for the optional download.
```bash
python3 scripts/apply_lexicon_translations.py       # when translation caches exist
python3 scripts/prepare_bible_db.py
python3 scripts/fetch_embedded_voices.py
python3 scripts/fetch_embedded_voices.py --verify
```

2. Run quality gates:
```bash
./scripts/validate_release.sh
flutter analyze
flutter test
```

3. Build release artifacts:
```bash
# Android
flutter build appbundle

# iOS
flutter build ipa

# macOS
flutter build macos
```

## Notes

- `assets/bible.db` is intentionally not tracked in git.
- Release validation enforces full-corpus thresholds, strict multilingual gates, zero missing canonical refs for every enabled release translation, and lexicon enrichment coverage.
- `KOUGO` (ja) remains intentionally disabled and hidden from release UI.

## Roadmap

See [ROADMAP.md](ROADMAP.md) for direction and priorities (real lexicons, real syntax
trees, the personalized reader mode, passage memorization in Hebrew).

## Data Sources & Attribution

- Hebrew/Greek token data with morphology: [`themikejr/bible-mcp`](https://github.com/themikejr/bible-mcp) (MACULA-derived, CC BY 4.0)
- Translations: [`seven1m/open-bibles`](https://github.com/seven1m/open-bibles) (public domain / per-file licenses)
- Strong's dictionary definitions: [`openscriptures/strongs`](https://github.com/openscriptures/strongs) (CC BY-SA, © Open Scriptures)
- Cross-references: [OpenBible.info](https://www.openbible.info/labs/cross-references/) (CC Attribution)
- Syntax trees and participant data ("who is the subject of this verb", "what does this pronoun refer to"): [MACULA Hebrew](https://github.com/Clear-Bible/macula-hebrew) & [MACULA Greek](https://github.com/Clear-Bible/macula-greek) (Clear Bible, CC BY 4.0)
- Scholarly lexicons, including their numbered sense hierarchies: [BDB](https://github.com/openscriptures/HebrewLexicon) and [Abbott-Smith](https://github.com/translatable-exegetical-tools/Abbott-Smith) (public domain digitizations)
- Hebrew root (shoresh) grouping: TWOT root numbers from the [Open Scriptures HebrewLexicon](https://github.com/openscriptures/HebrewLexicon) index (public domain)
- Optional offline recitation voice: [Piper](https://huggingface.co/rhasspy/piper-voices) `el_GR/rapunzelina` (voice MIT, dataset CC0), run by [sherpa-onnx 2.0.4](https://github.com/k2-fsa/sherpa-onnx) (Apache-2.0) with generated corpus pronunciations. eSpeak code and dictionary data are excluded from the bundle; see [the runtime migration](docs/tasks/greek-speech-2.md). No suitable Hebrew model has been validated for this project (see `docs/tasks/embedded-voices-findings.md`).
- Long-form lexicon translations: the build imports the seven language caches in `data/lexicon_translations/`. All translations stay available offline.


## Android Signing

- Copy `android/key.properties.example` to `android/key.properties`.
- Fill in real keystore values.
- Keep signing files out of version control.

## Support

Aleph is free software. The tip jar in the app uses the App Store and Google Play when
available; these work everywhere, including builds from F-Droid or a source checkout:

- Ko-fi: https://ko-fi.com/gustvmar
- GitHub Sponsors: https://github.com/sponsors/cYoren
- PIX (Brazil): `6a68c216-64c3-48c8-99dd-e90b74281936`

## Contributing

Contributions are welcome! Please check out [CONTRIBUTING.md](CONTRIBUTING.md) for local development setup, code generation, and verification guidelines.

## License

AGPL-3.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Author: Gustavo Marcelino (medhub). A modified copy that people reach over a network has to publish its
source to those users.

The name, the app icon and the store listings are not part of the grant, so a fork ships under its
own name.
