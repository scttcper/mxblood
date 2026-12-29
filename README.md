# MXBlood

Customize the buttons on your Logitech **MX Master, MX Anywhere, MX Vertical or MX Ergo**. MXBlood connects over Bluetooth on Apple silicon Macs with macOS 15 or later and on [Windows 10/11 x64](docs/windows.md) (preview).

| Overview | Mouse details |
| :---: | :---: |
| [![Devices showing an MX Master 4 at 55% and an offline MX Ergo S](docs/images/overview.png)](docs/images/overview.png) | [![MX Master 4 with its gesture button, haptic panel and assigned shortcuts](docs/images/mouse-details.png)](docs/images/mouse-details.png) |

- **[About 2 MB of RAM when idle on macOS.](docs/development.md#memory)** Start at login and keep your shortcuts active with the editor closed.
- **Map a button by clicking it on the mouse diagram.** On compatible MX Masters, assign a click and four swipes to the thumb button. Edits save immediately. Press ⌘Z on Mac or Ctrl+Z on Windows to undo.
- **Switch profiles from Devices.** Choose a saved profile, start fresh or duplicate your current shortcuts. You can even edit a mouse while it’s offline.

Built with [Blood](https://blood-lang.org/) and [Blood UI](https://github.com/anomalyco/blood/tree/HEAD/pkg/ui). No account, menu bar item or network service.

## Install from a release

1. Open the [latest GitHub release](https://github.com/scttcper/mxblood/releases/latest) and download the file for your computer under **Assets**.
   - **Mac** · Open the signed, notarized `-arm64.dmg`, drag **MXBlood** to **Applications**, then eject the disk image.
   - **Windows x64** · Run the `-windows-x64-setup.exe` installer. The Windows preview is unsigned and may trigger a warning. A [portable ZIP](docs/windows.md#pause-update-or-uninstall) is also available.
2. Pair your mouse over **Bluetooth** and quit any other utility that remaps its buttons.
3. Open **MXBlood** from Applications or Start. Follow the [macOS setup guide](#set-up-macos-shortcuts) or choose **Enable shortcuts** on Windows. Select your mouse to start mapping buttons.

Already using MXBlood? Follow the upgrade steps for [macOS](docs/releasing.md#updating-an-installed-copy) or [Windows](docs/windows.md#pause-update-or-uninstall) to update the background helper too.

## Install from source

Install Apple’s Command Line Tools on Mac (`xcode-select --install`) or the [Windows build tools](docs/windows.md#build-from-source). Both builds download and verify the pinned Blood compiler automatically.

```sh
git clone https://github.com/scttcper/mxblood.git
cd mxblood
```

- **Mac** · Run `./install.sh`, then open **MXBlood** from Applications. For an existing local build, [update both the editor and helper](docs/development.md#build-and-update). Use the signed DMG to update a signed installation.
- **Windows** · Run `pwsh -File .\build.ps1 -Test -Installer` in PowerShell, then run the setup EXE in `build\`.

## Set up macOS shortcuts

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

## Supported mice

Use a direct **Bluetooth** connection. Every model below has back and forward buttons and a middle button or wheel click. The diagram shows the extra controls for that model.

| Model | Additional controls |
| --- | --- |
| MX Master, MX Master 2S, 3 and 3S | Mode shift and gesture button |
| MX Master 4 | Mode shift, gesture button and haptic panel press |
| MX Anywhere 2 and 2S | Left and right wheel tilt |
| MX Anywhere 3 and 3S | Mode shift |
| MX Vertical | DPI button |
| MX Ergo and Ergo S | Left and right wheel tilt and precision button |

MXBlood checks the controls the mouse actually reports. Older MX Masters may offer a click without swipes. The Master thumb wheel keeps its native horizontal scroll. The haptic panel can trigger a shortcut, with feedback left to the mouse.

We’ve tested the MX Master 3S on a Mac. Other models have varying levels of hardware testing. See the [tested layouts and Bluetooth product IDs](docs/development.md#checking-another-mouse) before relying on a new model. This build handles up to four connected mice at once. Bolt and Unifying receivers, wired mice, the original Anywhere Mouse MX and Performance MX are outside the Bluetooth support listed here.

## Customize your mouse

Select a mouse, then click a dot or label on the diagram. Choose the action you want. For example, on an MX Master with swipe support, select **Gesture button → Left** and change **Previous desktop** to **Previous tab**. Press ⌘Z or Ctrl+Z to undo the last edit.

| Control | Default action on macOS |
| --- | --- |
| Rear and front buttons | Back and forward (⌘[ and ⌘]) |
| Thumb click or swipe up | Mission Control |
| Swipe down | App Exposé |
| Swipe left or right | Previous or next desktop |
| Wheel click, middle button and mode shift | Mouse default |
| Wheel tilt, precision button, DPI button and haptic panel | Mouse default |
| Thumb wheel | Native horizontal scrolling |

Hold the thumb button while moving the mouse to swipe. **Use one action for all gestures** makes every direction follow the click. **Customize gestures** restores your previous directions. Desktop actions depend on the corresponding Control-arrow shortcuts in macOS.

## Profiles

The active profile appears on each device card and in [list view](docs/images/list.png). Click the profile name to see your choices. A checkmark shows which one is active. In mouse details, press ⌘P or Ctrl+P to open the same menu.

- **New Profile…** starts with MXBlood’s original shortcuts, even if you’ve edited **Default**.
- **Duplicate “Work”…** copies Work’s buttons and gestures, including any swipe directions you’ve turned off. You can edit the copy independently.

Creating a profile switches only the selected model. Choose the same profile on another model to share changes. The **Shared** label means edits apply everywhere that profile is selected. **Restore defaults** resets just the controls shown for the selected mouse. Other models using that profile keep their extra bindings.

You can keep 16 named profiles. Profiles apply across apps, and mice of the same model share a selection. Per-app rules and custom key combinations aren’t supported.

## Uninstall on macOS

Turn off **Start at login**, pause shortcuts and quit the editor. Move MXBlood from Applications to the Trash and remove **MXBlood Shortcuts** from the privacy pane where you granted access. MXBlood keeps your profiles in `~/Library/Application Support/MXMap/` for a future installation.

## Development

[Windows](docs/windows.md) · [macOS build and test](docs/development.md) · [Update Blood](docs/development.md#updating-blood) · [Check a new mouse](docs/development.md#checking-another-mouse) · [Package a release](docs/releasing.md)

## Inspiration and artwork

[OpenLogi](https://github.com/AprilNEA/OpenLogi) inspired the device grid and button diagram. [Mouse Master](https://github.com/burakgon/mouse-master-mac) was a reference for native macOS mouse controls and HID++.

The mouse images originate in Logitech Options+ and came via the [OpenLogi asset catalog](https://assets.openlogi.org/). Redistribution rights for the artwork and screenshots containing it haven’t been verified.
