# F-Droid flavour

Status: current, classified 2026-12-24. Owner: F-Droid flavour boundary. Recipe lives in android/fdroid/; verify there before quoting. Index: ../docs/README.md.

The store builds ship three plugins that F-Droid cannot build or redistribute:
`in_app_purchase`, `in_app_review` and `shorebird_code_push`.

Gus's decision: the tip jar, the App Store / Play review prompt and Shorebird
code push stay in the App Store and Play Store builds. The F-Droid build simply
does not include them.

A Flutter flavour alone does not drop Gradle dependencies, so the selection is
done by the F-Droid recipe in `android/fdroid/com.originalbible.original_bible.yml`:

1. It deletes the three plugin lines from `pubspec.yaml`.
2. It copies `fdroid/lib/.` over `lib/` and `fdroid/test/.` over `test/`.

The mirror layout is deliberate: a stub lives at the same repo-relative path as
the file it replaces, so the copy needs no rename list.

| Path | Store build | F-Droid build |
| --- | --- | --- |
| `lib/core/purchase_platform.dart` | re-exports `package:in_app_purchase` | `fdroid/lib/core/purchase_platform.dart` stub: store never available, no product, no purchase |
| `lib/core/review_platform.dart` | re-exports `package:in_app_review` | `fdroid/lib/core/review_platform.dart` stub: review never available, never requested |
| `test/support_test.dart`, `test/support/fake_support_store.dart` | store tip-jar tests | replaced by inert-behaviour tests that do not import the plugins |

`shorebird_code_push` has no Dart import anywhere in `lib/` or `android/`: it is
only a pubspec dependency that registers a native plugin and ships
`shorebird.yaml`. Stripping its pubspec line is the whole change, so there is no
wrapper file for it. `shorebird.yaml` stays in the tree as an asset of the store
builds and is harmless in the F-Droid build, which has no updater binary.

`lib/core/support_service.dart` and `lib/core/review_prompt_service.dart` import
their local boundary file instead of the plugin package. Store builds see the
same types through the re-export, so behaviour and Gradle dependencies are
unchanged there.

## Telemetry and network use in this build

Release builds (including F-Droid) start Sentry crash reporting unless the
reader turns off **Send crash reports** in Settings; that switch is read before
initialisation on the next launch, and `beforeSend` plus breadcrumb
sanitisation drop reader text, questions, request bodies and URL parameters.
Anonymous usage counts stay off unless opted in, and turning them off erases
the stored identity and install day. The recipe builds without
`ALEPH_AI_PROXY`, so the AI tutor is hidden in this flavour. The recipe
declares `AntiFeatures: NonFreeNet` and `Tracking` for the Sentry
crash-reporting service and the opt-in usage counts endpoint.

## Submitting the recipe

Copy `android/fdroid/com.originalbible.original_bible.yml` into fdroiddata as
`metadata/com.originalbible.original_bible.yml` after the change is merged. The
`commit` field points at the v1.0.9 release tag; re-pin it to the new release
tag before submitting a later version.

When the F-Droid scanner strips the sherpa-onnx native libraries from
`.pub-cache`, Aleph hides the Piper download and uses device speech for both
languages. Builds with a working sherpa runtime offer the same verified
download as the store builds. Only tapping the download action contacts
raw.githubusercontent.com for the model, tokens and Greek pronunciation table.
