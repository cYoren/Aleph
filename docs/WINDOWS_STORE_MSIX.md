# Windows Store MSIX packaging

Status: current, classified 2026-12-24. Owner: Windows Store MSIX packaging. Config lives in pubspec.yaml msix_config; verify there before quoting. Index: README.md in this folder.

The Microsoft Store listing is an MSIX package generated from this Flutter
project by the `msix` package, which is a dev dependency and is configured
under `msix_config` in `pubspec.yaml`.

This adds a fourth platform beside the three that `AGENTS.md` names (iOS,
Android, macOS). Treat the Windows build as a new surface that needs its own
verification, not as a desktop mirror of macOS.

## Reserved product

| Field | Value |
| --- | --- |
| Product name | Aleph Bible |
| Store ID | `9NPL4LFRM551` |
| Store URL | https://apps.microsoft.com/detail/9NPL4LFRM551 |
| `Package/Identity/Name` | `Medhub.AlephBible` |
| `Package/Identity/Publisher` | `CN=40A67A59-1CA1-4580-B2FD-6432C3C48584` |
| `Package/Properties/PublisherDisplayName` | `Medhub` |
| Package Family Name | `Medhub.AlephBible_dtednexpr1cs2` |

The product name is "Aleph Bible", not "Aleph": the bare name is already
reserved by another publisher on the Store.

## Building

Windows only; the Flutter Windows toolchain and Visual Studio's "Desktop
development with C++" workload are required.

```bat
flutter pub get
dart run msix:create --store
```

`--store` produces an unsigned package meant for Store upload; the Store signs
it again, so no purchased code-signing certificate is needed. The artifact is
`build\windows\x64\runner\Release\original_bible.msix`.

Keep `msix_version` in step with `version:` in `pubspec.yaml`. The MSIX version
is four parts and must increase for every upload; `1.0.8+31` ships as
`1.0.8.0`.

## Uploading

1. Open the product at
   https://partner.microsoft.com/en-us/dashboard/products/9NPL4LFRM551/overview
2. Start a submission, then **Packages** and upload the `.msix`. The same
   submission needs **Pricing and availability**, **Properties**, **Age
   ratings** and **Store listings** before certification.

## What to check on Windows before submitting

- `assets/bible.db.gz` is generated, not committed. A Windows build without it
  ships an app with no Bible text, exactly as the iOS build 27 failure did.
- `sherpa_onnx` offline recitation is the primary audio path. Confirm the
  Windows build finds its voice model, and that the platform TTS fallback works
  when it does not.
- `in_app_purchase` has no Windows implementation. Aleph's optional tips unlock
  nothing; confirm that their unsupported Windows state is handled clearly.
- `flutter_local_notifications` has a Windows implementation, but Aleph's
  reminder setup does not initialize it or request Windows permission. Verify
  that reminders are unavailable rather than presenting a broken switch.
- `in_app_review` has no Windows implementation, and Shorebird OTA patches do
  not reach Windows builds.
