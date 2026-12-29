# Developing MXBlood

For Windows, see [Building and testing on Windows](windows.md#build-from-source). The shell commands below target macOS.

The [README](../README.md) covers installation and shortcut access. Use `./scripts/setup.sh` to prepare a development checkout without installing the app. The installer runs setup automatically for a fresh build. For direct compiler commands, use `export PATH="$PWD/.tools:$PATH"` from the repository root.

| Package | Responsibility |
| --- | --- |
| [core](../core/) | Bluetooth products, HID++ reports, gesture detection and profile storage |
| [mapper](../mapper/) | Background helper, IOKit or Windows HID, Core Graphics or SendInput |
| [editor](../editor/) | Blood UI, platform menus, device inventory and login settings |
| [compat](../compat/) | Separate command-line tool for checking a recorded control table offline |

## Build and update

`./build.sh` builds the editor and helper with the hardened runtime, applies ad hoc signatures and verifies the nested bundle. The result is `build/MXBlood.zip`. Keeping a second app out of Finder prevents accidentally opening the wrong copy.

For local development builds, quit the editor and run `./install.sh`. It compares a SHA-256 manifest of source, resources, lockfile and build scripts before reusing an archive. You need write access to Applications. For a Developer ID installation, use a [signed release](releasing.md#updating-an-installed-copy). The installer refuses to replace a Developer ID app with a local ad hoc build.

The installer targets `/Applications/MXBlood.app`. It skips an identical install and keeps a compatible installed helper in place when updating the editor. This preserves the helper’s signing identity. If the installer finds an old personal copy, disable its login item and quit it before moving or retiring it. Leave the settings directory in place.

To update **both the editor and helper**, quit the editor and run

```sh
./install.sh --replace-mapper
```

Keep your current **Start at login** setting. When the helper changes, the installer pauses active shortcuts, replaces the helper and restores the previous login and pause settings. If macOS reports an enabled login item but fails to start it, the installer unregisters just MXBlood and its helper from Launch Services, registers both paths again and retries once. A repeated startup failure rolls the update back.

A changed signature may require your approval. Open **MXBlood → Setup Guide** and choose **Check Access**. If the helper is already enabled but blocked, remove only the old **MXBlood Shortcuts** entry and add the new helper. The installer never grants shortcut access.

## Updating Blood

The compiler, standard library and Blood packages move together. Normal setup uses the version in [workspace.blood](../workspace.blood), the [Apple silicon archive checksum](../scripts/blood.sha256) and [package.lock](../package.lock). Builds and tests use the frozen package graph.

After setup, check the [latest release](https://github.com/anomalyco/blood/releases/latest) and package lock with the following command. It requires the GitHub CLI and leaves the pins unchanged.

```sh
./scripts/setup.sh --check
```

If an update is available, review the release notes and run

```sh
./scripts/setup.sh --update
./test.sh --ci
```

The updater runs `blood pkg update` in a temporary copy. For a new compiler it also previews Blood’s source migrations. It applies the pins only after the copy passes checks and tests. Review the three pin files together. If the compiler changed, setup prints the backup path for the previous local toolchain. You can remove that backup after testing. The updater leaves application source, the installed app and your global Blood installation alone.

## Checks

- `./test.sh` runs Blood checks, tests and lint, builds the bundle, checks its signatures and exercises the helper lock and clean shutdown. It renders the editor offscreen and tests installation, conflicts, upgrades and rollback in a temporary root.
- `./test.sh --ci` adds optimized, guarded tests against the synchronized workspace. On a runner without Metal it skips the native window tests and offscreen rendering. CPU layout, input routing, helper and installer checks still run.
- `./test.sh --screenshots` also renders the grid, list, mouse details and setup images for the README. The examples use an isolated library and never load personal profile names.
- `./package.sh` verifies the tested ZIP, builds a preview disk image, mounts it read-only, compares the app with the original and writes a SHA-256 checksum. See [releasing](releasing.md).
- `blood test --release --guard` checks optimized builds. Replay tests cover two million synthetic reports and 10,000 in-memory shortcut changes with zero Blood heap allocations or buffer copies in the measured paths.
- `./measure.sh --idle` samples the archived helper in an empty directory. It never opens a device. For a connected measurement, close the editor and run `./measure.sh`. Compare the physical footprint reported by `vmmap` separately from RSS. The benchmark covers report decoding only.

To check login registration, run `/Applications/MXBlood.app/Contents/MacOS/MXBlood --login-status`. A printed status of 1 means enabled and 2 means awaiting approval. Shortcut access is separate. Check **MXBlood → Setup Guide** for the helper’s live status. Running `--check-access` in a terminal can report a different result from launching the login item through macOS.

## Memory

With the editor closed, only the helper runs. It waits for events without a polling timer and never loads the UI or mouse images.

| Helper state | Build | Physical footprint |
| --- | --- | ---: |
| Waiting for Bluetooth, 3 minutes after startup | 0.4.3 | **1.9 MiB** |
| One mouse connected after 14 minutes | 0.4 | **4.2 MiB** |
| Waiting for Bluetooth after 9 hours | 0.4 | **4.4 MiB** |

These are `vmmap` measurements on an M4 Max running macOS 27.3. The installed 0.4.3 helper used 1,984 KiB (about 2 MB) in all seven samples over 31 seconds with no mouse connected. Both 0.4 readings came from the same earlier session. Usage varies with device activity and macOS.

```sh
./measure.sh --idle   # Sample the built helper in isolation
./measure.sh          # Inspect the installed helper and benchmark report decoding
```

## Checking another mouse

Use a recorded [OpenLogi control table](https://github.com/AprilNEA/OpenLogi/tree/6e55f3773c7e629d7a81d270532466c16395574d/fixtures/devices) to compare a mouse with the catalog. For example, run these commands in the checkout on a Mac with the GitHub CLI installed.

```sh
capture=fixtures/devices/mx-master-4-001/cases/reprogrammable-controls.json
ref=6e55f3773c7e629d7a81d270532466c16395574d
mkdir -p build
gh api "repos/AprilNEA/OpenLogi/contents/$capture?ref=$ref" --jq .content |
  base64 -D > build/controls.json
blood run compat.main -- "MX Master 4" build/controls.json
blood run compat.main -- --table "MX Master 4" build/controls.json > build/controls.tsv
```

The optional model name defaults to MX Master 3S. The tool reads one local file of up to 1 MiB. It checks the feature lookup, control count and indexed replies, including both [flag bytes](https://github.com/AprilNEA/OpenLogi/blob/6e55f3773c7e629d7a81d270532466c16395574d/crates/openlogi-hidpp/src/feature/reprog_controls.rs). It never opens a mouse. The table preserves 16-bit control and task IDs, firmware order and the target address. Exit 0 means the expected layout matched, 1 means a control or capability was missing, 2 means the capture was invalid and 64 means the arguments were invalid.

### Bluetooth catalog and evidence

The [Options+ catalog](https://assets.openlogi.org/index.json) supplies model IDs and artwork. The table lists the Bluetooth product IDs used in [core/devices.blood](../core/devices.blood). Business, Mac and refreshed variants with the same controls share a selection. Each model has a synthetic setup, input and restore test. Six layouts also matched recorded OpenLogi exchanges. A receiver recording verifies control IDs and flags only. Even a direct recording cannot establish that this build works over Bluetooth on a particular computer.

| Model | Bluetooth product IDs (hex) | Additional evidence |
| --- | --- | --- |
| MX Master | B012, B017, B01E | [Click-only firmware report](https://github.com/pwr-Solaar/Solaar/issues/1587) |
| MX Master 2S | B019 | Receiver capture, 5 controls |
| MX Master 3 | B023, B028 | Direct capture, 5 controls |
| MX Master 3S | B034, B035, B043, B044 | Direct capture, 5 controls. A Mac Bluetooth probe also confirmed all five controls and raw XY on B034. |
| MX Master 4 | B042, B048 | Receiver capture, 6 controls including the panel |
| MX Anywhere 2 | B013, B018, B01F | [ReprogControlsV4 report](https://github.com/pwr-Solaar/Solaar/issues/283) |
| MX Anywhere 2S | B01A | [Wheel tilt report](https://github.com/pwr-Solaar/Solaar/issues/1703) |
| MX Anywhere 3 | B025, B02D | [Mode shift report](https://github.com/pwr-Solaar/Solaar/issues/1977) |
| MX Anywhere 3S | B037, B038 | Direct capture, 4 controls |
| MX Vertical | B020 | [DPI switch report](https://github.com/pwr-Solaar/Solaar/issues/3026) |
| MX Ergo | B01D | Receiver capture, 6 controls including precision and tilt |
| MX Ergo S | B03E | [DPI switch and tilt report](https://github.com/pwr-Solaar/Solaar/issues/3403) |

For a **read-only check on hardware**, pause shortcuts, pair the mouse directly over Bluetooth, and run the installed helper. On Windows use the [PowerShell probe](windows.md#read-only-hardware-check).

```sh
"/Applications/MXBlood.app/Contents/Library/LoginItems/MXBlood Shortcuts.app/Contents/MacOS/mxagent" --probe
```

The probe prints each responding model, its HID++ feature index, battery reading, thumb motion support and usable control IDs in decimal. Battery 0 means unavailable. It sends only discovery and battery queries. Exit 4 means no supported mouse completed discovery. Resume shortcuts in Settings after probing.

## Adding a Bluetooth product ID

1. Confirm vendor `046D`, transport, product ID and vendor-defined HID usage. The editor can use the paired name for offline inventory. The helper requires a matching hardware ID.
2. Check the [control table](../core/controls.blood) and [setup sequence](../mapper/handshake.blood). Read the complete ReprogControlsV4 (`1B04`) table before writing. Only known physical controls with temporary diversion qualify. Gesture directions require raw XY on the gesture control. The Master 4 panel (`01A0`) is a separate press.
3. For a variant of an existing layout, add one row to `products()` and adjust its array length. For a new model, assign a unique tag, append a storage slot, version the profile layout and add a name, controls, [images](../editor/artwork.blood), [diagram anchors](../editor/diagram.blood) and replay tests. Keep storage order independent of display order.
4. Run `./test.sh --ci`. Use `--setup --model=5` with the headless editor to render a specific model by its internal tag, or `--all` to check the entire inventory. On hardware, verify click and release, any swipes, passthrough, pause, sleep, reconnection and profile changes. If the helper crashes, power-cycle the mouse to clear temporary diversion.

The helper can track four live devices. Its [status word](../core/telemetry.blood) reports a model and charge for each, with an optional click-only flag. If firmware exposes fewer controls, the editor uses a missing-button mask in place of the charge. Two identical models share a card and the lower known charge.

## Settings and recovery

The editor and helper share `~/Library/Application Support/MXMap/` for compatibility. On first use, the editor reads older `profile` and `gestures` records as Default. The first edit saves a versioned `profiles` snapshot and leaves those originals alone. Both executables can read MXP1. The next edit writes MXP2, preserving named profiles, both legacy private copies and saved swipe directions. Use the updated helper and editor together. Older builds cannot read MXP2. Each profile stays at 64 bytes and the helper retains just 13 action bytes per model.

The profile menu lists saved choices with the active one checked. **New Profile** uses the built-in button and gesture mappings, even if Default has changed. **Duplicate** copies the active buttons and saved gesture directions. Neither operation changes an existing profile. Previous model-only copies remain available as **Device Profile** on the corresponding device.

The editor checks both legacy files before migration and the saved snapshot before later writes. It refuses to overwrite a damaged file or a newer edit. The helper keeps each model’s last valid mappings on a failed reload. If a file is damaged, preserve it before restoring a known-good copy. Choose **Reload Profiles** to resume editing.

The helper holds the `session` file lock while active. [Status messages](../core/session.blood) are shared across the editor and helper and profile saves require a compatible running helper when shortcuts are active. **Request Access…** asks macOS for permission. **Check Access** starts the helper without another prompt. The editor waits for a fresh reply when a retry returns the same denial. A saved status line by itself doesn’t prove a process is still running.

The helper checks posting access before sending a batch of shortcuts. If macOS reports that access has been revoked, the helper attempts to restore the diverted controls, reports the denial and exits. This check does not wake the helper while idle.
