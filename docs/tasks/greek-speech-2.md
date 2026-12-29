# Greek speech: sherpa-onnx 2 migration

Status: current migration record, classified 2026-12-24. Owner: Greek speech runtime (sherpa-onnx 2) and why eSpeak is excluded. Supersedes the 1.13.8 research in the embedded-voices files. Index: ../README.md.

The historical 1.13.8 licensing blocker is resolved in this integration by using
sherpa-onnx 2.0.1 and its lexicon frontend. This is a runtime migration, not a
notice added to the old binaries.

Primary upstream evidence:

- https://github.com/k2-fsa/sherpa-onnx/pull/4055 removes eSpeak NG and
  piper-phonemize from the runtime (merged 2026-10-20).
- https://pub.dev/packages/sherpa_onnx/changelog records removal in 2.0.0 and
  publishes 2.0.1 (2026-10-26, older than the seven-day dependency cooldown).
- The pinned v2.0.1 Dart example uses `OfflineTtsVitsModelConfig.lexicon`:
  https://github.com/k2-fsa/sherpa-onnx/blob/v2.0.1/dart-api-examples/tts/bin/piper-lexicon.dart

## Optional Greek download

In Settings, Automatic uses the downloaded voice for Greek chapters. Before
download and after deletion, the device reads Greek. A specific device voice
selection takes precedence. Hebrew and single words always use device speech.

`lib/features/audio/voice_pack.dart` pins all three files to Aleph commit
`ff369ecfb664dfc85212578ba9fd3bb5464230f1` on raw.githubusercontent.com.
Only a download action sends requests. They include no reader text. The
client checks byte counts and SHA-256, then publishes the complete directory
under Application Support in one rename. The same checks let upgrades reuse
the old extracted files. When updating the pack, publish and verify the
matching model, tokens and lexicon before changing the revision and hashes.
The native readiness test needs network access for the initial download.

The original Greek model and token file keep their pinned hashes. A table of
28,475 Greek word forms is generated from all New Testament verses, Greek
tokens and lexicon lemmas. It contains IPA output only. The model remains MIT
(the original Hugging Face repository declares MIT); its dataset is CC0.
The build-time eSpeak NG executable, source and dictionary data are excluded
from Flutter assets. The bundle test excludes all voice files and verifies the download pins.

`data/greek_pronunciation_lexicon.json` records generation provenance and the
content hash. `scripts/fetch_embedded_voices.py` verifies each individual file,
reuses unchanged assets and copies the generated table. Release validation
requires pronunciation coverage for every corpus form.

To reproduce with the existing local build-tool checkout, without installing
anything system-wide or using an API:

```bash
cd /home/gustvmar/Documents/Coding/Aleph
python3 scripts/build_greek_pronunciation_lexicon.py --espeak-library /home/gustvmar/Work/aleph-readiness/tools/espeak-ng/build/src/libespeak-ng/libespeak-ng.so
python3 scripts/fetch_embedded_voices.py
python3 scripts/build_greek_pronunciation_lexicon.py --check
```

The tool source is the official espeak-ng 1.52.0 tag. It is used during
preparation, not runtime. The archive is a local build cache. It is excluded from the app.

The native probe produces non-silent 16 kHz WAV for John 1:1 and individual
words at ordinary and slow speeds. A reference probe on 1.13.8 confirms that
the low-quality model's long single-word output is pre-existing; this migration
does not claim native-speaker pronunciation review. Modern Greek remains the
stated pronunciation tradition. Hebrew continues to use the device voice;
adding an experimental Hebrew model is a separate feature, not a requirement
for the existing reader to work.
