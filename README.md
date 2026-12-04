<p align="center">
  <img src="docs/images/logo.png" width="128" alt="Ulanzi Mate icon">
</p>

<h1 align="center">Ulanzi Mate</h1>

<p align="center">A small, native macOS menu-bar app for Ulanzi controllers.<br>No Ulanzi Studio, no account, nothing running in the Dock.</p>

<p align="center">
  <img src="docs/images/menu.png" width="320" alt="The Ulanzi Mate menu">
  <img src="docs/images/settings.png" width="520" alt="The VibeKey settings page">
</p>

## What it does

- **Status at a glance.** One dot per device in the menu bar: gray when off, then green, yellow, orange or red as the battery runs down. The menu shows battery, charging, firmware and serial number.
- **Remap your controls.** Each key (press and long press), knob or dial (turn and press) of the VibeKey and the D100H can send a keyboard shortcut, a single key such as Caps Lock or right ⌘, or a system function: media, volume, brightness, scrolling, dictation, Mission Control, Spotlight, lock screen…
- **Per-app profiles.** Set controls for all apps, then change some of them for a given app. Anything left alone keeps its factory behavior.
- **VibeKey device settings.** Standby delay, turn-off delay and LED ring, written to the device itself.
- **Battery friendly.** The app goes quiet when the VibeKey is idle or the Mac sleeps.

## Supported devices

| Device | Connection | Support |
| --- | --- | --- |
| Ulanzi VibeKey (AU05) | USB dongle | Status, remapping, device settings |
| Ulanzi D100H Dial | Bluetooth | Status, battery, remapping |

## Install

Needs macOS 15 or later.

```sh
brew install --cask bemble/tap/ulanzi-mate
```

Ulanzi Mate isn't notarized by Apple, so macOS blocks it the first time. Unblock it from the Terminal:

```sh
xattr -dr com.apple.quarantine "/Applications/Ulanzi Mate.app"
```

Or open it once, then click **Open Anyway** in *System Settings → Privacy & Security*. Do this again after each `brew upgrade`; your permissions are kept.

To build from source instead:

```sh
make bootstrap   # installs SwiftFormat and SwiftLint (needs Xcode)
make install     # builds "Ulanzi Mate.app" and copies it to /Applications
```

## Permissions

- **Input Monitoring**, to read your Ulanzi devices.
- **Accessibility**, to send shortcuts and functions when you remap a device.
- **Bluetooth**, only if you have a D100H, to read its battery.

The app asks for each one when it needs it, or grant them in *System Settings → Privacy & Security*.

## More

- How the project works: [AGENT.md](AGENT.md)
- Specs, plans and decisions: [docs/](docs/)
- Changes: [CHANGELOG.md](CHANGELOG.md)

Ulanzi Mate is an independent project and isn't affiliated with Ulanzi. Released under the [MIT License](LICENSE).
