# Releasing MXBlood

The macOS workflow tests changes and builds a **preview** disk image. Signing and drafting a release require a separate manual run on a matching version tag. The workflow never publishes a release.

## Preview the installer

```sh
./scripts/setup.sh
./test.sh --ci
./package.sh
(cd build/preview && shasum -a 256 -c *.dmg.sha256)
```

After all checks pass, `build/MXBlood.zip.sha256` records checksums for `build/MXBlood.zip` and `build/MXBlood.inputs`. The latter lists file hashes for the build inputs. Rebuilding invalidates the test result. The packager verifies both files against the current checkout, mounts the finished disk image read-only, checks the Applications link and compares the app with the original bundle. Preview images use ad hoc signatures and are for local testing only.

## Prepare a signed build

1. Check permission to redistribute the [mouse artwork and screenshots](../README.md#inspiration-and-artwork) before publishing. Replace those assets and refresh the screenshots if needed.
2. Set `CFBundleShortVersionString` and increment `CFBundleVersion` in `mac/Info.plist`. Both bundles receive those versions at build time. Keep the bundle IDs and signing team stable across updates.
3. Run the preview steps above. Inspect the Devices, mouse details and Setup Guide screens. Test shortcut access and login on a separate Mac or user account.
4. Ensure the release commit has a version tag such as `v0.4.3`. The part after `v` must match `CFBundleShortVersionString`.

### GitHub Actions

The workflow runs ShellCheck and actionlint on Ubuntu before testing and packaging on Apple silicon. Pull requests, pushes to `main` and matching version tags produce a preview and checksum. New commits cancel older checks on the same ref. A manual run with `draft_release` enabled runs separately.

Use the **distribution** environment. Limit deployments to `v*` tags, restrict who can create those tags and use a reviewer where available. Keep signing secrets in this environment. Ordinary builds need no signing credentials.

| Environment secret | Value |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Base64 of the exported Developer ID Application certificate and private key in a password-protected .p12 |
| `DEVELOPER_ID_PASSWORD` | Password for that .p12 |
| `ASC_KEY_BASE64` | Base64 of a team App Store Connect API private key (.p8) authorized for notarization |
| `ASC_KEY_ID` | Key ID |
| `ASC_ISSUER_ID` | Team issuer UUID |

Run the workflow from the **existing tag** after the workflow is on the default branch. For example, to prepare version 0.4.3, run

```sh
gh workflow run macos.yml --repo scttcper/mxblood --ref v0.4.3 -f draft_release=true
```

The test job passes the verified archive, manifest and checksums to an isolated signing job. A temporary keychain holds the certificate on a hosted Mac. The helper is signed first, followed by the editor and disk image. Apple notarization, ticket stapling and Gatekeeper assessment must all succeed. A separate job with release write access checks the tag and checksum before creating a draft with the DMG and its SHA-256 file. Review the draft and test its download before publication.

### Local signing

On a Mac with Xcode, a Developer ID Application identity and a saved `notarytool` profile, run the preview steps, then use your identity and profile in place of these examples.

```sh
MXBLOOD_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' \
MXBLOOD_NOTARY_PROFILE='mxblood' ./package.sh --release
```

This submits the signed DMG to Apple. The finished files go in `build/release/`. See Apple’s [distribution guide](https://developer.apple.com/documentation/xcode/packaging-mac-software-for-distribution) and [notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

## Updating an installed copy

To update an existing Developer ID installation from this checkout, quit the editor, mount the signed DMG and run

```sh
./install.sh --update-from /Volumes/MXBlood/MXBlood.app
```

The installer checks both signing identities against the installed app and helper, then [restores the login item](development.md#build-and-update) if the helper changes. Eject the DMG when the command finishes. If macOS asks for shortcut access, open **MXBlood → Setup Guide**.

For a manual update using Finder, follow these steps.

1. In the current app, turn off **Start at login** and pause shortcuts if they are running. Quit the editor.
2. Open the signed DMG, drag **MXBlood** to **Applications**, replace the existing copy and eject the image. Open the app from Applications.
3. Check **MXBlood → Setup Guide** and resume shortcuts. The first switch from a local build to a Developer ID build may require approval for **MXBlood Shortcuts** again. Choose **Check Access**. If the helper is enabled but access still fails, remove just the old **MXBlood Shortcuts** entry and add the helper from the new installation. Re-enable login if desired.

Check that profiles survive, a thumb click and swipes work, and login starts just the helper. Verify a fresh install as well as an upgrade. An installer must never grant macOS access on the user's behalf.

## Windows release builds

Keep the versions in `editor/package.blood` and `mapper/package.blood` in sync with the release tag and `mac/Info.plist`. The [Windows workflow](../.github/workflows/windows.yml) tests setup and saves an unsigned preview and checksums for seven days. It does not publish a release. Check [artwork redistribution rights](../README.md#inspiration-and-artwork) before distributing either package.

For a signed candidate, run from a clean checkout on a Windows signing machine with the [build prerequisites](windows.md#build-from-source), Windows SDK `signtool.exe` on PATH and an accessible code signing certificate in the current user's certificate store. Set `MXBLOOD_SIGNING_THUMBPRINT` to its 40-character thumbprint.

```powershell
pwsh -File .\build.ps1 -Test -Installer -SigningThumbprint $env:MXBLOOD_SIGNING_THUMBPRINT
```

The build signs and timestamps the helper and editor before packaging. Inno Setup signs the uninstaller and final setup EXE. The build checks the app and setup signatures and writes SHA-256 checksums. Omit the signing parameter for a local unsigned preview.

On a clean Windows x64 account, check the publisher and install the exact setup EXE. Test pairing, Task View, login, updating with shortcuts active and uninstalling from Settings. Verify that the saved profiles survive reinstallation. Attach the tested setup EXE, portable ZIP and matching checksum files from `build\` to the corresponding draft release.
