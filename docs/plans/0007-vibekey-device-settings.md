---
spec: docs/specs/0007-vibekey-device-settings.md
status: in-progress
---

# Plan 0007: VibeKey device settings

## Context

- Spec: [0007](../specs/0007-vibekey-device-settings.md). Device facts: [vibekey.md](../specs/devices/vibekey.md) › Host → device commands, Device responses. Only the standby-timeout query is confirmed so far.
- Builds on: `VibeKeyCommand` / `VibeKeyMessage` (UlanziProtocol), `VibeKeySession` (UlanziDevices), the Settings window (plan 0004).
- [AGENT.md](../../AGENT.md): exploratory device commands only behind `ulanzi-probe`; factory behavior must not break.

## Steps

- [x] 1. **Protocol and probe (gate).** Add queries and sets for standby, sleep, microphone, noise reduction, and LED mode to `VibeKeyCommand`, responses to `VibeKeyMessage` (tests from the documented layouts). `ulanzi-probe settings` reads them all; `ulanzi-probe set <setting> <value>` writes one, then reads back. With the user watching the device: each set changes behavior and survives a power cycle; what standby and sleep do and how the device wakes; whether "never" exists (0 or 0xFFFFFFFF); LED factory mode. Record in vibekey.md. **Stop and report** any setting that doesn't confirm or misbehaves: it's left out. — verify: findings recorded, user confirmed
- [x] 2. **Session support**: `VibeKeySession` reads settings when the device comes on, exposes them, and sets one with read-back confirmation (timeout → error). Driven by `TestClock` and the fake connection. — verify: `make check`
- [x] 3. **Settings UI**: Device section on the VibeKey page (menus, switch, restore factory settings with confirmation), greyed out with the last values while the device is off; errors shown inline. Pure row state with tests. — verify: `make check`
- [ ] 4. **Manual verification**: spec criteria 1–5 on the hardware. — verify: Notes filled in
- [ ] 5. **Docs**: CHANGELOG, README, device spec; plan done, spec implemented. — verify: `make check`

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1–5 behavior | steps 2–3 + manual (step 4) |
| 6 encoding/decoding tests | step 1 |

## Notes

_(append-only, record discoveries during execution)_

- 2026-12-03, step 1 (details in vibekey.md › Confirmed observations):
  - **Kept:** standby, sleep, LED off/on/auto. Sets are acknowledged (timeouts: byte 3 `0x12` + new value; LED: `81 0B 88 14 01 00 <mode>`) and survive a power cycle.
  - **Sleep powers the VibeKey off** (long press on power to turn it on): the app calls it "Turn off after". No "Never": not tried, 0 might power it off at once. Values up to 8 h.
  - Standby: LEDs off, any key wakes it and that press only wakes it.
  - **Left out:** microphone (doesn't stick, isn't the USB mic), noise reduction (same unknown path), breathing (looks like steady on). Restore factory therefore covers standby, turn-off and LED auto.
  - **No LED query**: the app remembers the mode it last set; until then it shows no mode selected.
  - Commands sent while the device is asleep or just turned on can go unanswered: step 2 treats a missing acknowledgment as "not confirmed" and the UI asks to wake the device.
  - Device left with standby 1800 s, sleep 3600 s, LED on (user's choice to change).
- 2026-12-03, step 2: `VibeKeySession` reads standby and sleep on every refresh (start, Mac wake, device back), since another computer can change them; `status.ledMode` only comes from acknowledgments. `change(_:)` throws `deviceOff` without sending when the device is off; otherwise it waits up to 1 s for the acknowledgment and, for timeouts, 1 s for the read-back at the new value, else `notConfirmed`. The status always follows what the device reports, so a failed change leaves the device's value.
- 2026-12-03, step 3: `AppModel.vibeKeyDeviceSettings` keeps the last reported values in UserDefaults (`vibeKeyDeviceSettings`), so they show while the device is off and the LED mode set from this Mac survives restarts. Editable only while the device is on and not stale (silent 60 s = asleep). Restore factory sends standby 300 s (upstream default; this unit shipped with 1800 s), turn off 3600 s, LED automatic, in order, stopping at the first failure.
- 2026-12-03, step 4: user: "led automatic does not work, it's always off" (as in step 1). The LED menu now offers On / Off; Automatic shows as "Factory (dark)" only when it's the current mode.
- 2026-12-03, step 4: user confirmed LED On and Off, and standby (LEDs off, any key wakes). Standby 1 min from the app: not yet confirmed. Greyed-out state and relaunch persistence still to check.
