---
status: draft
plan: docs/plans/0001-foundation-and-device-detection.md
---

# 0001: Foundation and device detection

## Summary

The first version of Ulanzi Mate is a menu-bar app that knows which supported Ulanzi devices are connected, and nothing else. It sets up everything later features rely on: the project structure, build, tests, lint, CI, the app bundle, and the Input Monitoring permission flow.

## Motivation

Every later feature (VibeKey settings, D100H remapping, actions) needs the same foundations: finding the devices, getting permission to read them, and somewhere in the UI to show their state. Building those first, on their own, means the risky device-specific work starts on solid, tested ground. It also gives us a real app to run on real hardware from day one.

## Behavior

### Launch

- Ulanzi Mate runs as a **menu-bar-only app**: a dial icon in the menu bar, no Dock icon, no main window.
- Launching it again while it is already running doesn't start a second copy.

### Menu contents

Clicking the menu-bar icon shows, top to bottom:

1. **Devices.** One row per supported device model:
   - **VibeKey**: "Connected" when its USB dongle is plugged in, otherwise "Not connected".
   - **D100H**: "Connected" when it is connected to this Mac over Bluetooth, otherwise "Not connected".
   - If several units of the same model are connected, the row says how many (for example "Connected (2)").
2. **Permission.** If Input Monitoring hasn't been granted, a notice "Input Monitoring needed" with a **Grant access…** button. The button triggers the macOS prompt; if the user has already denied it, the button opens *System Settings → Privacy & Security → Input Monitoring* instead. Once access is granted, the notice disappears without restarting the app.
3. **About Ulanzi Mate**, showing the version.
4. **Quit Ulanzi Mate.**

### Live updates

- Plugging in or removing the VibeKey dongle, or connecting or disconnecting the D100H over Bluetooth, updates the menu within about 1 second, even while the menu is open.
- Device states are correct right after launch, without any device being plugged in again.

### Device traffic

- The app **only observes**: it sends nothing to any device, and it doesn't change how any device behaves. The VibeKey keeps its factory LED behaviour; the D100H dial still changes the volume.
- **Note for the VibeKey:** "Connected" means the dongle is present. Whether the VibeKey itself is powered on can only be learned from its protocol, which is out of scope here.

## Out of scope

- Any communication with the devices: VibeKey commands, battery, key events, D100H remapping.
- Settings window, launch at login, preferences.
- Signed and notarized releases, and the Homebrew cask (next spec).
- Accessibility permission (only needed once actions exist).

## Acceptance criteria

1. `make check` (lint, build, tests) passes locally with only the Xcode Command Line Tools installed, and in CI on every pull request.
2. `make run` builds `Ulanzi Mate.app` and launches it; a menu-bar icon appears and there is no Dock icon.
3. With no supported device attached, both rows show "Not connected".
4. Plugging in the VibeKey dongle switches its row to "Connected" within about 1 s; unplugging it switches it back.
5. Connecting the D100H over Bluetooth switches its row to "Connected" within about 1 s; disconnecting it switches it back.
6. A D100H shows as one device, not five (it exposes five HID interfaces).
7. Without Input Monitoring, the permission notice is shown and **Grant access…** leads to the macOS prompt or the right System Settings pane; once access is granted, the notice disappears without a restart.
8. While the app runs, the VibeKey LEDs and the D100H volume dial behave exactly as without the app.
9. Starting a second copy doesn't create a second menu-bar icon.
10. The README explains in plain language what the app does today, how to build it, and which permission it asks for.

## Open questions

- **Bundle identifier.** Proposed: `app.ulanzimate`, the same as the logging subsystem in AGENT.md. It is hard to change after the first release.
- **Menu-bar icon.** Proposed: the SF Symbol `dial.medium` until there is a real icon.
- **Minimum macOS.** AGENT.md says macOS 14 (Sonoma). Keep it?
- **Detection before permission.** Can devices be detected before Input Monitoring is granted? (assumed yes for enumeration, to verify). If not, the device rows say "Waiting for permission" instead of "Not connected".
