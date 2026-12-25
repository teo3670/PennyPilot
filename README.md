# PennyPilot

[![CI](https://github.com/gkapelakos/PennyPilot/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/gkapelakos/PennyPilot/actions/workflows/ci.yml)
[![Android Release](https://github.com/gkapelakos/PennyPilot/actions/workflows/release.yml/badge.svg)](https://github.com/gkapelakos/PennyPilot/actions/workflows/release.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A local-first personal finance app built with Flutter. It scans receipts on the device, detects subscriptions and tracks spending. There is no PennyPilot account or server. Some optional features do use the network, and [Privacy and optional integrations](#privacy-and-optional-integrations) lists all of them.

## Screenshots

<!-- TODO: add screenshots or a short demo GIF, for example under docs/images/. -->
_Coming soon._

## What it does

- **Receipt scanning**: extracts merchants, dates, totals and line items from receipt photos on the device
- **Subscription tracking**: identifies recurring charges and flags price changes
- **Local-first storage**: your ledger stays on the device and is encrypted on Android
- **Biometric lock**: optional app lock using fingerprint, face or device credentials
- **Manual sync**: pair two devices over local Wi-Fi or merge an encrypted ledger file. Only new transactions transfer.

## Supported platforms

| Platform | Status |
| --- | --- |
| Android 7.0+ (API 24), arm64 | **Supported.** Built and launch-tested in CI. The only published release target. |
| Linux, Windows | Experimental. Runner projects exist but are not built in CI. Receipt OCR and Google Sign-In are unavailable and local data is **not encrypted**. |
| iOS | Not supported yet. A runner project exists, but it is not built in CI, lacks required permission descriptions and local data is **not encrypted** by the app. |
| Web | Does not compile. The storage layer depends on `dart:ffi`. |
| macOS | No runner project. |

## Privacy and optional integrations

**Stays on the device**

- The ledger, budgets, categories, subscriptions and receipt text
- Receipt recognition and subscription detection
- Mail credentials, which are kept in platform secure storage

PennyPilot has no analytics or crash reporting of its own.

**Uses the network**

| Feature | Contacts | When |
| --- | --- | --- |
| Update check | `api.github.com` | At app launch and when Settings opens |
| Exchange rates | `open.er-api.com` | When the converter or the add entry form opens |
| Gmail import | Google Sign-In and the Gmail API, or `imap.gmail.com` with an app password | Only after you connect Gmail, when you scan |
| Outlook import | Microsoft sign-in and Microsoft Graph | Only after you connect Outlook, when you scan |
| iCloud Mail import | `imap.mail.me.com` | Only after you connect iCloud, when you scan |
| Wi-Fi sync | The paired device on your local network | Only while both devices have the sync screen open |

Mail access is read-only. None of these requests upload your ledger to a third party. The Wi-Fi sync payload is encrypted and goes directly to the other device.

Turn on **Settings → Local-Only Mode** to disable everything in this table.

Google's ML Kit library processes images on the device, but [Google documents](https://developers.google.com/ml-kit/android-data-disclosure) that the library can send its own diagnostic and usage metrics to Google. Local-Only Mode does not control this.

CSV exports are plain text. Anyone who receives the file can read it.

### Storage and encryption

PennyPilot currently keeps data in two local stores: a Drift (SQLite) database, and an object store that uses Isar models.

| | Android | Other platforms |
| --- | --- | --- |
| Drift database | SQLCipher (`pennypilot_v2.db`) | Plain SQLite |
| Object store | SQLCipher (`objects.cipher`) | Plain Isar database (`default.isar`) |
| Encryption key | Random 256-bit key held in Android Keystore-backed secure storage | None |

On Android the key never leaves the device and Android backup is disabled. Uninstalling the app or clearing its data removes the key and the ledger with it.

### OCR languages

Android bundles these recognition models, so scanning works offline:

- **ML Kit**: Latin, Chinese, Japanese, Korean and Devanagari scripts
- **Tesseract**: Greek with English

Automatic mode picks a model from the app language and retries with a second one if the result looks uncertain. It does not try every script, so choose the script by hand for a receipt in another language. Cyrillic, Arabic, Hebrew, Thai and other scripts are not supported. PDF receipts and the scanner on the Intelligence screen use the Latin model only. Handwriting and low-contrast prints often need manual correction.

## Tech stack

- Flutter 3.47+ and Dart 3.13+
- Riverpod for state management
- Drift and Isar collection codecs, with SQLCipher on Android
- Google ML Kit and Tesseract for OCR
- MediaPipe and TensorFlow Lite hooks exist in the code but are experimental. No model ships with the app, so they are inactive.

## Getting started

**Requirements:** Flutter 3.47 or newer from the stable channel, and Android Studio or the Android SDK with JDK 17. CI builds with the latest stable Flutter.

```bash
# Clone
git clone https://github.com/gkapelakos/PennyPilot.git
cd PennyPilot

# Install dependencies
flutter pub get

# Generate code
dart run build_runner build --delete-conflicting-outputs
bash tool/generate_isar.sh

# Generate localization strings
flutter gen-l10n

# Check
flutter analyze --no-fatal-infos
flutter test

# Run
flutter run
```

Android builds also need `android/app/google-services.json`. See [docs/android-setup.md](docs/android-setup.md) for Google, Outlook and iCloud setup.

## Releases

See [docs/RELEASE.md](docs/RELEASE.md) for release signing, tagging and how Android updates preserve data.

## Contributing

1. Fork the repo
2. Create a feature branch
3. Make sure `flutter analyze --no-fatal-infos` and `flutter test` pass
4. Open a PR

See [CONTRIBUTING.md](CONTRIBUTING.md) for details and the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

MIT. See [LICENSE](LICENSE).
