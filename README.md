# Input Pause for macOS

[![macOS checks](https://github.com/Majuximus/KeyNap-OpenSource/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/Majuximus/KeyNap-OpenSource/actions/workflows/check.yml)

[Deutsch](README.de.md) · [Privacy](Docs/Privacy.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [GPLv3](LICENSE)

Pause keyboard, mouse and trackpad input while keeping the screen visible. Use the same shortcut to resume. This free macOS utility runs locally, with no account, usage limit or in-app purchases.

This repository builds **Input Pause**, the open source edition of KeyNap. It shares the input handling, permissions and timer logic with the original app. Its name, icon and lock animation are distinct so you can build it without any original brand assets. You can inspect the code that handles [permissions](InputPause/SystemKeyAccess.swift), [key filtering](InputPause/MediaKeys.swift) and [ending a lock](InputPause/LockController.swift).

<img src="Docs/Menu-en.png" width="342" alt="Input Pause in light mode with its shortcut, timer and extended lock options">

## Build on a Mac

The app runs on macOS 14 or later. This source tree was tested with Xcode 27.3 and Swift 6.4.4. The app uses system frameworks only. Open `InputPause.xcodeproj`, select **InputPause** and **My Mac**, then run. For tests and a local universal release build, run this from the repository root.

```sh
bash Scripts/check.sh
```

The script verifies the local signature, both processor architectures and the bundled resources. The app is in `build/DerivedData/Build/Products/Release/Input Pause.app`. The build uses ad hoc signing for local development. Use your own identifier and signing credentials for distribution. If you change the identifier, update the matching checks in the script and tests.

## First use

1. Open Input Pause. Check that the shortcut is available. The default is **Control + Shift + Esc**.
2. Select **Unlock After → 1 min** for your first test. Press the shortcut to lock, then press it again to unlock.
3. For automatic launch, open the gear menu and turn on **Open at Login**. **Start Minimized** leaves only the menu bar icon visible. Reopening the running app in Finder shows the window.

On first launch the app requests permission for **Extended Lock**. Standard locking works if you decline. Volume, brightness, playback and some shortcuts can still work without permission. The warning shows how to grant access. To opt out, click **Extended Lock · No access** and select **Use Standard Lock Only**. If another copy owns the shortcut, quit it or choose a different shortcut.

The lock ends when the app loses focus or the Mac sleeps. Some system gestures, Touch ID and the power button remain available. This is a temporary input pause. Use the macOS lock screen to secure your session and always supervise children.

## Reusing this code

Input Pause, including its violet lock, is distributed under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). You can modify, share and sell it. When distributing binaries, make the corresponding source available to recipients as required by the GPL. Keep the [original notices](NOTICE) for the portions derived from MIT-licensed code.

Rebuild the icons with `swift Scripts/generate_icon.swift` and the sounds with `python3 Scripts/generate_sounds.py`. The original names, rabbit and logos are covered by the [branding notice](BRANDING.md).
