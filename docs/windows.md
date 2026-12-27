# MXBlood for Windows

The Windows preview supports the same Bluetooth MX Master 3 and 3S models as the Mac app. It runs on Windows 10/11 x64 with Direct3D 12. USB receivers and ARM64 builds are outside this preview.

## Start using shortcuts

1. Extract **MXBlood-windows-x64.zip** to a permanent folder. Keep `MXBlood.exe`, `mxagent.exe` and the `artwork` folder together. Local builds are unsigned. If Windows reports a missing `VCRUNTIME140.dll`, install Microsoft's [x64 Visual C++ runtime](https://aka.ms/vs/17/release/vc_redist.x64.exe).
2. Pair the mouse in **Settings → Bluetooth & devices**. Quit any competing mouse remapper.
3. Open **MXBlood.exe** as a normal user. Select **Enable shortcuts**. You can close the editor and keep using the mouse. **Start at login** registers the helper for the current user only.
4. Choose **Done**, select your mouse, then click a label or dot to change an assignment. The profile selector supports creating, duplicating, renaming and deleting profiles. Edits save immediately.

| Control | Windows default |
| --- | --- |
| Rear / front | Back / forward (Alt+Left / Alt+Right) |
| Thumb click or swipe up | Task View (Win+Tab) |
| Swipe down | Show desktop (Win+D) |
| Swipe left / right | Previous / next desktop (Win+Ctrl+Left / Right) |
| Wheel click, mode shift, thumb wheel | Native mouse behavior |

For a swipe, hold the gesture button and move in one continuous direction. Windows ignores the first four movement reports on each press to prevent accidental swipes. A very short flick can count as a click. A recognized swipe suppresses the click on release. **Mouse default** leaves a physical button to the firmware. **No action** disables an individual thumb gesture. The Windows action for **Close window** is Alt+F4.

Use Ctrl+Z to undo an edit, Ctrl+P for profiles in mouse details, Ctrl+R to refresh, Ctrl+comma for settings and Esc to go back. The editor and helper use the same MXP1 profiles as macOS. Windows stores them in `%LOCALAPPDATA%\MXBlood`. The Windows equivalents of Mission Control, App Exposé and Spotlight are Task View, Show desktop and Search.

## Pause, update or uninstall

Choose **Settings → Pause** to restore the temporarily diverted buttons and stop the helper. Turn **Start at login** off before moving or removing the folder. To update, close the editor after pausing, extract the new build, then reopen MXBlood and resume shortcuts. Deleting the app folder leaves your profiles intact.

If shortcuts stop working, check that the mouse is using its Bluetooth channel, then pause, power-cycle the mouse and resume. Windows can block synthetic input to an elevated window. Try another app running with normal privileges. Ending the helper from Task Manager can bypass shutdown cleanup. Power-cycle the mouse to clear temporary diversion after a crash.

### Read-only hardware check

Pause shortcuts first. From the extracted app folder in PowerShell, run

```powershell
$probe = Start-Process .\mxagent.exe -ArgumentList '--probe' -Wait -PassThru -RedirectStandardError probe.txt
Get-Content probe.txt
$probe.ExitCode
```

The probe asks for ReprogControlsV4 and battery information for four seconds. It never diverts controls or sends keyboard input. Exit 0 means a mouse answered, 3 means the live helper owns the session or HID setup failed, and 4 means no supported mouse answered. A zero battery reading means unavailable.

## Build from source

Use [PowerShell 7](https://github.com/PowerShell/PowerShell/releases), Git, [LLVM](https://github.com/llvm/llvm-project/releases) with Clang 20 or newer and lld-link, and Visual Studio Build Tools with **Desktop development with C++** and a Windows SDK. Run from an x64 developer PowerShell if Clang cannot locate the SDK. See [Blood's Windows notes](https://github.com/anomalyco/blood/blob/v0.0.24/docs/windows-bootstrap.md).

```powershell
pwsh -File .\build.ps1 -Test
.\build\windows\MXBlood\MXBlood.exe
```

The script verifies the [pinned Windows compiler archive](../scripts/blood-windows.sha256) before extracting Blood under `.tools`, fetches the frozen package graph, checks the workspace and builds both programs. The ZIP is `build\MXBlood-windows-x64.zip`. Omit `-Test` for a build only. Dot-source `. .\scripts\setup.ps1` for direct Blood commands in the current shell.

Tests run optimized with Blood's allocation guards. They include an isolated [HID++ replay](../scripts/windows-replay.c) that captures Win32 input instead of sending keystrokes, a duplicate-helper and shutdown check, and native offscreen UI tests. The rendered previews use synthetic devices and profiles. On a runner without Direct3D, use `-Test -SkipGpu`. Neither test mode opens the user's mouse.

The [Blood helper loop](../mapper/windows.blood) shares the protocol, gesture state, battery logic and profile reloads with macOS. The [Win32 adapter](../mapper/windows.c) waits on overlapped HID reads, device notifications and session events. Only Bluetooth vendor collections with a supported product and the expected report lengths qualify. The [editor](../editor/windows.blood) uses Blood UI's Direct3D and DirectWrite backend with native [Windows dialogs and login integration](../editor/windows.c).
