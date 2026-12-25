# Hardening proposals

Status: **proposals only**. Nothing here has been implemented. Each section
ends with the decision that is needed.

## 1. Package ID migration

`com.example.pennypilot` is a placeholder. Google Play rejects `com.example`
IDs, so it has to change before any store release.

### Where the ID appears

| Area | Files |
| --- | --- |
| Android build | `android/app/build.gradle.kts`: `namespace`, `applicationId`, `appAuthRedirectScheme` |
| Kotlin sources | `android/app/src/main/kotlin/com/example/pennypilot/*.kt` (4 files) |
| Outlook redirect | `lib/src/services/auth_service.dart`, `lib/src/presentation/screens/auth/connect_email_screen.dart` |
| iOS | `ios/Runner.xcodeproj/project.pbxproj` (app and test bundle IDs) |
| Linux, Windows | `linux/CMakeLists.txt`, `windows/runner/Runner.rc` |
| CI and tools | `.github/workflows/android-launch.yml`, `tool/android_smoke.py`, `tool/check_google_client.py` |
| Tests | `test/ui/month_book_test.dart` |
| Docs | `docs/RELEASE.md`, `docs/android-setup.md` |

### Recommendation

Use `io.github.gkapelakos.pennypilot`. The repository owner controls that
namespace. Choose `com.pennypilot.app` only if the matching domain is owned.

### Impact

- **Existing installs do not update.** Android treats a new `applicationId` as
  a different app with an empty data directory. The old app stays installed
  next to it.
- **The ledger cannot be copied across.** The database key lives in the old
  app's Keystore entry. Users need an export and import. The current `.ppl`
  file covers transactions only. It leaves out budgets, subscriptions,
  categories, splits, receipt line items and settings.
- **Google sign-in** needs a new Android OAuth client for the new package name
  with the same release SHA-1, and a new `GOOGLE_SERVICES_JSON` secret. Keep the
  old client until the old app is retired.
- **Outlook sign-in** needs the new redirect URI in the Microsoft Entra app.
- **Release signing** is unaffected. The same keystore can sign both IDs.
- **The CI upgrade test** installs alpha 2.7 under the old ID and needs a new
  baseline.

### Steps

1. Add a complete encrypted backup and restore to the current app and release
   it under the old ID.
2. Register the new OAuth client and redirect URI.
3. Change the ID everywhere in one commit and release it as a new app.
4. Show a move notice in a final release of the old app.

The Kotlin `namespace` can change at any time without affecting users. Only
`applicationId` has the impact above.

**Decision:** which ID, and whether to do it before the first beta.

## 2. One database instead of two

### What lives where

| | Drift, `pennypilot_v2.db` | Isar models |
| --- | --- | --- |
| Android | SQLCipher | `objects.cipher`, an SQLCipher file that stores each object as JSON |
| Other platforms | Plain SQLite | Real Isar, `default.isar` |
| Live data | Scans from the Intelligence screen (`PremiumOCRScanner`) and imported v1 receipts | Everything else: manual entries, mail imports, reviewed receipt scans, budgets, categories, rules, splits, subscriptions |

On Android, Isar is already only a set of generated JSON codecs. `ObjectStore`
reimplements part of the Isar query API on SQLite and throws on operations it
does not support.

### Problems this causes

- The Intelligence screen lists subscriptions from Drift, but detection writes
  them to the Isar models. No reachable code fills the Drift table.
- Both stores have their own categories and IDs, so `ledger_provider.dart`
  merges two lists for every screen.
- Export, sync and wipe must each handle both stores.
- "Delete all data" clears tables in `pennypilot_v2.db` and the object store but
  leaves the older `pennypilot.sqlite` and `pennypilot.db` files on disk if they
  exist.
- Isar needs its own code generator setup (`tool/generate_isar.sh`).

### Recommendation

Keep **Drift with SQLCipher**. SQLCipher is already the storage engine for both
stores on Android, Drift has real migrations and typed SQL, and SQLite files
remain readable for decades. Isar has no built-in encryption.

`package:sqlite3` 3.x can bundle SQLCipher with `source: sqlcipher4`, which
would also encrypt desktop and iOS. That needs a newer Drift, whose generator
needs `analyzer` 8 or later, which needs Riverpod 3. The order is therefore
Riverpod 3, then Drift, then storage.

### Migration without data loss

1. Extend the Drift schema (version 4) to hold every field in the Isar models.
   Add a `legacy_id` column and a source marker to each table.
2. In one transaction, copy each collection from `objects.cipher`, map category
   IDs, and keep the original creation times.
3. Verify inside the transaction: row counts, totals per currency and month, and
   a field-by-field comparison. Roll back on any mismatch and keep using the old
   store.
4. Record completion in the new database. Rename the old file. Do not delete it.
5. Move the providers over one at a time, with the old store read-only.
6. Delete the old file after at least two releases and one successful backup.
7. Remove Isar, `ObjectStore` and the separate generator.

The signed upgrade test in CI should seed budgets, splits and subscriptions
before this ships. It currently seeds one purchase.

**Decision:** approve Drift as the target, and Riverpod 3 as the first step.

## 3. Encryption and security audit

### How it works today

| Part | Implementation |
| --- | --- |
| Database key | 256-bit value from `Random.secure()`, stored with `flutter_secure_storage` in its own `pilot_vault` namespace, passed to SQLCipher as a raw key. A lost key is never silently replaced. |
| Plaintext upgrade | Encrypts into a sibling file, checks integrity and row counts, then renames |
| Device binding | The wrapping key is in the Android Keystore. `allowBackup` is false. |
| Biometric lock | A widget that hides the app until `local_auth` succeeds. It locks on pause. |
| Encrypted file | PBKDF2-HMAC-SHA256 with 600,000 rounds, 16-byte salt, AES-256-GCM, 12-character minimum |
| Wi-Fi sync | One-time 120-bit code, AES-256-GCM, fresh challenges bound to every message, private IPv4 addresses only |
| Widgets | Separate encrypted preferences. Hidden while masking or lock is on. |
| Other platforms | No database encryption |

The design is sound. These are the gaps, most important first.

1. **Unneeded permissions.** `nearby_connections` is not imported anywhere, but
   it adds precise location, Bluetooth and Wi-Fi control permissions to the
   release APK. Remove the package.
2. **Do not upgrade `flutter_secure_storage` casually.** From version 10,
   `resetOnError` defaults to true. One failed read would delete the database key
   and make the ledger unreadable. Set `resetOnError: false`, test the automatic
   cipher migration on a device with existing data, and only then upgrade.
3. **"Delete all data" is incomplete.** Delete the old database files, the
   encrypted files and the key itself. Create a new key afterwards. Removing the
   key makes any leftover data unreadable.
4. **App content can appear in screenshots and the recent apps view.** Set
   `FLAG_SECURE` while the biometric lock or masking is on.
5. **The biometric lock is a screen, not a key.** The database opens before the
   user unlocks. Consider a Keystore key that requires user authentication, with
   care for the background task and widgets, which need access while locked.
6. **CSV exports stay in the cache folder** in plain text after sharing. Delete
   them once the share sheet returns. `DataExportService` is unused and does not
   neutralise spreadsheet formulas the way `BackupService` does. Remove it.
7. **Device transfer.** On Android 12 and later, `allowBackup="false"` may not
   stop device-to-device transfer. A transferred database without its key makes
   startup fail. Add `dataExtractionRules` that exclude everything.
8. **CI does not run `flutter analyze` or `flutter test`.** Add both, with a
   SQLCipher library so the encryption tests are not skipped.
9. **CI builds from `main` fall back to the debug key**, so they cannot be
   installed over a release. Give them a separate application ID suffix.

**Decision:** which items to schedule. Items 1, 3, 6 and 8 are small.

## 4. OCR and ML packages

Sizes are compressed bytes in the arm64 release APK (61.4 MB in total).

| Package | Used | Size | Recommendation |
| --- | --- | --- | --- |
| `google_mlkit_text_recognition` and the native ML Kit scripts | Yes. Main scanner and PDF receipts | about 14.7 MB | Keep |
| Tesseract (native, Greek and English) | Yes. Only engine here that reads Greek | about 10.2 MB | Keep. ML Kit has no Greek model. Download on demand if size matters. |
| `receipt_recognition` | Yes, but only by the scanner on the Intelligence screen | small, Dart only | Replace with the main scanner, then drop |
| `tflite_flutter` | No. The provider is never read and its model file is not in the repository. Discontinued. | about 7.2 MB | Drop |
| `mediapipe_genai` 0.0.1 | No. Startup looks for a Gemma model that nothing installs. No native library is in the APK. Discontinued. | Dart only | Drop. Reconsider its successor if on-device LLM extraction becomes a goal. |

Dropping `tflite_flutter` saves about 12% of the APK. It may also allow turning
AGP's built-in Kotlin back on and removing `android.uniquePackageNames=false`,
which exists for the TensorFlow Lite libraries. That would unblock
`file_picker` 11.

Replacing the Intelligence scanner also removes the last code that writes new
rows to Drift, which makes proposal 2 simpler. It saves results without review
today, while the main scanner asks the user to confirm.

Other declared packages that no Dart code imports: `cupertino_icons`,
`flutter_hooks`, `googleapis_auth`, `introduction_screen`, `isolate_agents`,
`json_annotation`, `json_serializable`, `lottie` and `nearby_connections`.
`flutter_hooks` still comes in through `hooks_riverpod`. The app uses no hooks,
so moving to plain `flutter_riverpod` would drop both.

**Decision:** approve dropping `tflite_flutter` and `mediapipe_genai`, replacing
the Intelligence scanner, and removing the unused packages.
