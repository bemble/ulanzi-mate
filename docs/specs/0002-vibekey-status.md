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

At the end of the row, an **info icon** (ⓘ) whose tooltip shows the **firmware version** and **serial number**, once known. *(Changed 2026-11-30 at the user's request; was a smaller second line.)*

With several VibeKey dongles plugged in, the details show the first one only. Multi-device support comes later.

### Menu-bar indicator

*Added 2026-11-30 at the user's request.*

Next to the dial icon in the menu bar, one small **colored dot per device**, stacked vertically, so device health is visible without opening the menu.

- **Which devices:** every supported device model that has connected to this Mac at least once. The app remembers them across restarts. A model the user has never connected gets no dot. With no device ever seen, only the dial icon shows.
- **Order:** top to bottom: VibeKey, then D100H (the menu's order).
- **Colors:**

| Color | Meaning |
| --- | --- |
| Gray | Disconnected, or powered off |
| Red | Battery 10 % or less |
| Orange | Battery below 15 % (11–14 %) |
| Yellow | Battery below 30 % |
| Green | Connected, battery 30 % or more, or battery unknown (the D100H never reports one) |

- **The same dot, with the same color, starts each device row in the menu**, so the menu bar and the menu always agree. *(Colors and this rule changed 2026-11-30 at the user's request: gray replaces red for disconnected/off, and red now means ≤ 10 %.)*
- While a VibeKey is **asleep** (its status is the last known one), its dot keeps the color of the last known battery level.
- The dots must stay readable in both light and dark menu bars. The dial icon follows the menu bar's normal (template) color.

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
10. The menu bar shows one dot per device seen before, in the order above, with the colors from the table. A device never connected has no dot, and the dots survive an app restart.
11. Unplugging or switching off a device turns its dot gray (in the menu bar and in the menu) within a few seconds; reconnecting turns it back.
12. Battery thresholds: 30 % is green, 29 % and 15 % are yellow, 14 % and 11 % are orange, 10 % is red (covered by tests). The menu row's dot is always the same color as the menu-bar dot (covered by tests).

## Resolved questions

Answered on hardware on 2026-11-30 (see plan 0002, step 5, and the device spec):

- **Can status be read without online mode?** Yes. Battery, firmware, serial number and standby time are all answered, and the device also reports its battery on its own every 10–30 s. **The app never uses online mode.**
- **Does online mode change the keys' behavior?** No longer relevant: the app doesn't use it, so the keys keep their factory behavior.
- **What is the factory key behavior?** K1 hides the front window, K2 Return, K3 Escape, knob scrolls, knob press deletes a character. This comes from the device, not from upstream's choices.
- **Where does the standby time come from?** It's read from the device (1800 s on our unit, not 300 s).

## Open questions

- Does the device send on/off and standby notices without online mode? If not, "Powered off" is inferred from queries going unanswered. To check in the plan's manual verification.
