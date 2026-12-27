# MXBlood

Map the buttons and thumb gestures on your Logitech **MX Master 3 or 3S**. MXBlood connects over Bluetooth on Apple silicon Macs with macOS 15 or later and on [Windows 10/11 x64](docs/windows.md) (preview).

| Overview | Mouse details |
| :---: | :---: |
| [![Devices showing an MX Master 3S at 55% and an offline MX Master 3](docs/images/overview.png)](docs/images/overview.png) | [![MX Master 3S diagram with five thumb gestures and their assigned actions](docs/images/mouse-details.png)](docs/images/mouse-details.png) |

- **[About 2 MB of RAM when idle on macOS.](docs/development.md#memory)** Start at login and keep your shortcuts active with the editor closed.
- **Map a button by clicking it on the mouse diagram.** Give the thumb button a click and four swipes. Edits save immediately. Press ⌘Z on Mac or Ctrl+Z on Windows to undo.
- **Switch profiles from Devices.** Choose a saved profile, start fresh or duplicate your current shortcuts. You can even edit a mouse while it’s offline.

Built with [Blood](https://blood-lang.org/) and [Blood UI](https://github.com/anomalyco/blood/tree/HEAD/pkg/ui). No account, menu bar item or network service.

## Install

### Windows preview

Extract the entire Windows ZIP and open **MXBlood.exe**. Choose **Enable shortcuts** to start the background helper. **Start at login** is optional. To build the ZIP from source, run `pwsh -File .\build.ps1` with LLVM and the Visual Studio C++ tools installed. See [Windows setup, shortcuts and troubleshooting](docs/windows.md).

### macOS from source

Until the first signed release, use a local build. Install Apple’s Command Line Tools, then run this in the project folder.

```sh
./install.sh
```

The installer builds MXBlood and installs it in **Applications**. If the [pinned Blood compiler](workspace.blood) is missing, the installer downloads it into `.tools/` and [checks its SHA-256 digest](scripts/blood.sha256). Open **MXBlood** there. A fresh install won’t launch the app or request access. [Updating an existing copy?](docs/development.md#build-and-update)

### macOS from a release

When a signed DMG is available on [Releases](https://github.com/scttcper/mxblood/releases), open it, drag **MXBlood** onto **Applications**, eject the disk image and open MXBlood from Applications. Files ending in `-preview.dmg` are local test builds without Apple notarization.

### Set up macOS shortcuts

1. Pair your mouse over Bluetooth. Quit any other utility that remaps its buttons.
2. Choose **Request Access…** in the setup guide. The helper **MXBlood Shortcuts.app** sends the keystrokes. Grant access only if you trust it with broad control of your Mac.
3. If approval is needed, click **Copy Path & Open Settings**. Under **Privacy & Security**, enable **MXBlood Shortcuts** in **System & App Protection Override** on macOS 27 or **Accessibility** on earlier versions.
4. If prompted to check permissions, return to MXBlood and click **Check Access**. Once you see **Shortcuts enabled**, choose whether to **Start at login** and click **Done**.

<details>
<summary>Can’t find the helper in System Settings?</summary>

[![MXBlood setup showing Copy Path & Open Settings and Check Access](docs/images/allow-shortcuts.png)](docs/images/allow-shortcuts.png)

Use **Copy Path & Open Settings** to copy the helper’s location. In the privacy pane click **+** and browse for an app. In the file picker press **⇧⌘G**, paste with **⌘V** and press **Return**. Confirm **MXBlood Shortcuts.app** is selected, choose **Add**, then return to MXBlood and click **Check Access**.

A standard installation puts the helper here.

```text
/Applications/MXBlood.app/Contents/Library/LoginItems/MXBlood Shortcuts.app
```

If **Check Access** still fails after an update and the helper is already enabled, remove only the old **MXBlood Shortcuts** entry and add the current helper again. You can reopen **MXBlood → Setup Guide** at any time.

</details>

## Customize your mouse

Select a mouse, then click a dot or label on the diagram. Choose the action you want. For example, select **Gesture button → Left** and change **Previous desktop** to **Previous tab**. Press ⌘Z or Ctrl+Z to undo the last edit.

| Control | Default action on macOS |
| --- | --- |
| Rear and front buttons | Back and forward (⌘[ and ⌘]) |
| Thumb click or swipe up | Mission Control |
| Swipe down | App Exposé |
| Swipe left or right | Previous or next desktop |
| Wheel click and mode shift | Native middle click and scroll mode |
| Thumb wheel | Native horizontal scrolling |

Hold the thumb button while moving the mouse to swipe. **Use one action for all gestures** makes every direction follow the click. **Customize gestures** restores your previous directions. Desktop actions depend on the corresponding Control-arrow shortcuts in macOS.

## Profiles

The active profile appears on each device card and in [list view](docs/images/list.png). Click the profile name to see your choices. A checkmark shows which one is active. In mouse details, press ⌘P or Ctrl+P to open the same menu.

- **New Profile…** starts with MXBlood’s original shortcuts, even if you’ve edited **Default**.
- **Duplicate “Work”…** copies Work’s buttons and gestures, including any swipe directions you’ve turned off. You can edit the copy independently.

Creating a profile switches only the selected model. Choose the same profile on another model to share changes. The **Shared** label means edits apply everywhere that profile is selected.

You can keep 16 named profiles. Profiles apply across apps, and mice of the same model share a selection. USB receivers, per-app rules and custom key combinations aren’t supported.

## Uninstall on macOS

Turn off **Start at login**, pause shortcuts and quit the editor. Move MXBlood from Applications to the Trash and remove **MXBlood Shortcuts** from the privacy pane where you granted access. MXBlood keeps your profiles in `~/Library/Application Support/MXMap/` for a future installation.

## Development

[Windows](docs/windows.md) · [macOS build and test](docs/development.md) · [Update Blood](docs/development.md#updating-blood) · [Check a new mouse](docs/development.md#checking-another-mouse) · [Package a release](docs/releasing.md)

## Inspiration and artwork

[OpenLogi](https://github.com/AprilNEA/OpenLogi) inspired the device grid and button diagram. [Mouse Master](https://github.com/burakgon/mouse-master-mac) was a reference for native macOS mouse controls and HID++.

The mouse images originate in Logitech Options+ and came via the [OpenLogi asset catalog](https://assets.openlogi.org/). Redistribution rights for the artwork and screenshots containing it haven’t been verified.
