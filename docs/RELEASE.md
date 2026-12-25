# Releasing PennyPilot for Android

## Android updates and data preservation

Android updates are installed over the existing PennyPilot package. For every
release:

- keep the application ID (`com.example.pennypilot`)
- sign with the same release key
- increase the Android version code, which is the number after `+` in the
  `version` field of `pubspec.yaml`

The app stores its encrypted databases (`pennypilot_v2.db` and
`objects.cipher`) in its private data directory. A normal in-place APK update
does not clear that directory. Uninstalling or clearing app data deletes the
databases and their encryption key.

## One-time GitHub release signing setup

Create an Android upload keystore and store these repository Actions secrets:

- `ANDROID_KEYSTORE_BASE64`: base64-encoded keystore file
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`
- `GOOGLE_SERVICES_JSON`: the full `google-services.json`, needed for Google
  Sign-In. See [android-setup.md](android-setup.md).

Never commit the keystore or passwords. Back up the keystore securely. Losing
it prevents publishing compatible updates.

The optional repository **variable** `OUTLOOK_CLIENT_ID` enables Outlook sign-in
without asking the user for a client ID.

## Publishing a release

1. Set `version` in `pubspec.yaml` and increase the build number.
2. Add release notes at `docs/releases/<tag>.md`. The workflow fails without
   them.
3. Create a Git tag that matches the version without the build suffix, for
   example `v2.0.0-alpha.x.y`. Alternatively, start the CI workflow by hand
   and fill in `release_tag`.

The Android Release workflow builds a signed APK, installs it over an earlier
signed release on an Android 16 emulator, verifies that existing data survives
three cold launches, and attaches the same APK to a GitHub Release. Users can
open that release from Settings and install the APK over the existing app.

Releases contain a single arm64 APK named `app-arm64-v8a-release.apk`. The
workflows refer to that name, so update them together if it changes. The app
itself only opens the release page and does not depend on the file name.

## Migrating from old CI builds

Early CI APKs were signed with the runner's temporary debug key because no
persistent release keystore was configured. Android rejects an APK signed with
a different key as an update. Devices running one of those APKs may require a
one-time uninstall and reinstall to move to the persistent release key. That
erases the local ledger, so export a CSV first. Later updates install in place
and preserve app data.
