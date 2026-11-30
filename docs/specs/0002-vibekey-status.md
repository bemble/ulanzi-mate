---
status: accepted
plan: docs/plans/0002-vibekey-status.md
---

# 0002: VibeKey status

## Summary

Ulanzi Mate starts talking to the VibeKey. The menu shows whether the VibeKey itself is on (not just its dongle), its battery level, whether it is charging, and its firmware version and serial number. The app handles the device's connection and power saving so it never drains the battery, and the keys and knob keep doing exactly what they did before.

This is the first spec that **sends data to a device**. It only reads status; it doesn't change any setting.

## Motivation

The VibeKey is wireless and has no screen, so users can't easily tell its battery level or whether it is on. Reading status is also the safest way to build the VibeKey connection (encryption, handshake, heartbeat, power saving), which every later VibeKey feature (LEDs, microphone, key mapping) will reuse.

## Behavior

### In the menu

The VibeKey row from spec 0001 gains status details when the dongle is connected:

| Situation | Row shows |
| --- | --- |
| Dongle not plugged in | "Not connected" (unchanged) |
| Dongle plugged in, VibeKey switched off | "Powered off" |
| VibeKey on, status known | Battery percentage, e.g. "82 %", with a charging indicator while charging and "Charged" when full |
| VibeKey on, status not read yet | "Connected" |
| VibeKey asleep (power saving) | The last known battery level, marked as possibly out of date (e.g. greyed) |

Below the row, in smaller text: **firmware version** and **serial number**, once known.

With several VibeKey dongles plugged in, the details show the first one only. Multi-device support comes later.

### Staying in sync

- Battery and status are read when the VibeKey connects or wakes up, then about **every 3 minutes** while it is in use.
- Turning the VibeKey on or off, or plugging in a charger, updates the row within a few seconds.

### Power saving

The VibeKey must sleep as it would without the app:

- When the VibeKey has been idle for its standby time (300 s by default), or when the Mac goes to sleep, the app stops all communication with it.
- Pressing a key, turning the knob, or the Mac waking up resumes communication immediately, with no lost input.
- Leaving the Mac and the VibeKey idle overnight drains no more battery than without the app.

### Keys keep their behavior

The three keys and the knob behave **exactly as they do without the app**: same keystrokes, same scrolling, same timing. If the VibeKey protocol forces the app to take over key handling (for example, if the device stops sending its own keystrokes once the app is connected), the app has to reproduce the factory behavior faithfully. That would bring in the Accessibility permission, so this spec would be revised before building it (see Open questions).

### Quitting

When the app quits, it releases the VibeKey: the device returns to the state it would be in without the app.

## Out of scope

- Changing settings: LEDs, microphone, standby or sleep timeouts.
- Key or knob remapping, actions.
- Low-battery notifications.
- Showing more than one VibeKey.
- The D100H (it has no status protocol).

## Acceptance criteria

1. With the VibeKey on, the menu shows its battery percentage within 5 s of the app starting, and the firmware version and serial number.
2. Switching the VibeKey off shows "Powered off" within 5 s; switching it on shows the battery again.
3. Plugging in a charger shows the charging indicator within about 3 minutes, or sooner if the device reports it on its own.
4. After the VibeKey has been idle for its standby time, the app sends nothing to it (checked in the logs), until a key, the knob or a Mac wake resumes it.
5. During Mac sleep the app sends nothing; after wake, status updates again within 5 s.
6. Every key and knob action gives the same result with the app running as without it (K1, K2, K3, knob left, right and press, short and long).
7. After quitting the app, the VibeKey behaves as if the app had never run.
8. Corrupted or unexpected reports from the device never crash the app (covered by tests).
9. The encryption and message formats pass the test vectors in [the VibeKey device spec](devices/vibekey.md).

## Open questions

- **Does online mode change the keys' behavior?** Upstream, the app emulates the key actions itself, which suggests the device may stop sending its own keystrokes in online mode. The first plan step checks this on hardware. If it does, this spec comes back for a decision before any code builds on it.
- **Can status be read without online mode?** If battery queries work without it, the app could skip online mode entirely, which would be simpler and safer.
- **What is the factory key behavior?** Upstream's defaults are K1 = Fn, K2 = Return, K3 = ⌘⌫, knob = scroll, knob press = ⌥⌘A. We don't know whether these come from the device or are upstream's own choices.
- **Where does the standby time come from?** Read from the device (preferred) or assumed to be 300 s.
