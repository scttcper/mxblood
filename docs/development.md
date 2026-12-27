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

Start with a recorded [OpenLogi device fixture](https://github.com/AprilNEA/OpenLogi/tree/e5cfa3f7d76d1e41020e21cbcb1b66da7f32ce5e/fixtures/devices). For example, from the MXBlood checkout on a Mac with the GitHub CLI installed, run

```sh
capture=fixtures/devices/mx-master-3s-001/cases/reprogrammable-controls.json
ref=e5cfa3f7d76d1e41020e21cbcb1b66da7f32ce5e
mkdir -p build
gh api "repos/AprilNEA/OpenLogi/contents/$capture?ref=$ref" --jq .content |
  base64 -D > build/controls.json
blood run compat.main -- build/controls.json
blood run compat.main -- --table build/controls.json > build/controls.tsv
```

The tool reads one local file, with a 1 MiB limit. It checks the feature lookup, control count and indexed responses against the same five control IDs the helper uses. It checks the temporary diversion and raw XY [flags](https://github.com/AprilNEA/OpenLogi/blob/e5cfa3f7d76d1e41020e21cbcb1b66da7f32ce5e/crates/openlogi-hidpp/src/feature/reprog_controls.rs). It never opens a mouse or changes the supported-device list.

Use `--table` to compare layouts. Each tab-separated row preserves the original control index, 16-bit control ID, task ID and two flag bytes in wire order. `Divert` indicates temporary diversion and `Raw XY` indicates raw motion. `MXBlood` names a matching slot or shows `Unmapped` for an extra button. `Target` identifies a direct device address or receiver slot. A direct address alone does not verify Bluetooth. The tool still prints the whole table when a required control is missing.

| Exit | Meaning |
| --- | --- |
| 0 | The recorded controls match. Verify transport and behavior separately. |
| 1 | A required control, temporary diversion or thumb motion is missing. |
| 2 | The file or capture is invalid or incomplete. |
| 64 | The arguments are invalid. |

These results describe the linked recordings. The only supported models are the MX Master 3 and 3S over Bluetooth.

| Recording | Target | Required controls | What to check next |
| --- | --- | ---: | --- |
| MX Master 3 and 3S | Direct | 5 of 5 | Use these as reference layouts. |
| MX Master 2S | Receiver | 5 of 5 | Verify Bluetooth transport and product ID. |
| MX Master 4 | Receiver | 5 of 5 | Verify Bluetooth and identify the extra `0x01a0` control. |
| MX Anywhere 3S | Direct | 4 of 5 | No `0x00c3` gesture button. |
| MX Ergo | Receiver | 3 of 5 | No `0x00c3` gesture button or `0x00c4` mode shift. |

## Adding a Bluetooth product ID

Start in [core/devices.blood](../core/devices.blood). The editor and the HID manager both use `products()`. The table covers Bluetooth Logitech devices with the existing MX Master layout.

| Internal tag | Model | Product IDs | Profile selection index |
| --- | --- | --- | --- |
| 3 | MX Master 3 | `0xB023` | 0 |
| 4 | MX Master 3S | `0xB034`, `0xB043` | 1 |

1. Verify the physical device’s vendor (`0x046D`), Bluetooth transport, product ID and vendor-defined usage page. The editor can fall back to names for offline inventory. Only the helper’s hardware match can enable remapping.
2. Verify ReprogControlsV4 (`0x1B04`) and [`CONTROL_IDS`](../core/main.blood). The rear, front, wheel click, mode shift and thumb controls use 83, 86, 82, 196 and 195 respectively. Gestures need raw motion on 195. Keep diversion temporary.
3. For a verified variant of an existing model, add one `Product` row, increase the array length and add a matching inventory test in [editor/macos.blood](../editor/macos.blood). Verify renamed devices, missing IDs and conflicting vendors. Run the full suite.
4. On hardware, check press and release, all four swipe directions, passthrough, pause, sleep and reconnect. Verify that pausing restores each button. If the helper crashes during a test, power-cycle the mouse to clear temporary diversion.

A **new model** needs its own identity. The current helper tracks two simultaneous mice. The [MXP1 format](../core/profiles.blood) stores two model selections and the status word reserves two bytes for device readings followed by a profile support flag. Version those formats before adding a third independent selection. Check control layout, gestures, artwork and [diagram anchors](../editor/diagram.blood) against the hardware.

## Settings and recovery

The editor and helper share `~/Library/Application Support/MXMap/` for compatibility. On first use, the editor reads older `profile` and `gestures` records as Default. The first edit saves a versioned `profiles` snapshot and leaves those originals alone. The helper retains two nine-byte action maps.

The profile menu lists saved choices with the active one checked. **New Profile** uses the built-in button and gesture mappings, even if Default has changed. **Duplicate** copies the active buttons and saved gesture directions. Neither operation changes an existing profile. Previous model-only copies remain available as **Device Profile** on the corresponding device.

The editor checks both legacy files before migration and the saved snapshot before later writes. It refuses to overwrite a damaged file or a newer edit. The helper keeps each model’s last valid mappings on a failed reload. If a file is damaged, preserve it before restoring a known-good copy. Choose **Reload Profiles** to resume editing.

The helper holds the `session` file lock while active. [Status messages](../core/session.blood) are shared across the editor and helper so either can be upgraded separately. **Request Access…** asks macOS for permission. **Check Access** starts the helper without another prompt. The editor waits for a fresh reply when a retry returns the same denial. A saved status line by itself doesn’t prove a process is still running.

The helper checks posting access before sending a batch of shortcuts. If macOS reports that access has been revoked, the helper attempts to restore the diverted controls, reports the denial and exits. This check does not wake the helper while idle.
