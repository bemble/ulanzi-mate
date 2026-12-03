---
status: accepted
plan: docs/plans/0007-vibekey-device-settings.md
---

# 0007: VibeKey device settings

## Summary

The VibeKey page in Settings gains a **Device** section for settings stored in the VibeKey itself: when it goes to standby, when it turns off, and its LED ring. Values are read from the device and written to it, so they apply wherever the VibeKey is used.

## Motivation

These settings exist in the VibeKey's protocol (vibekey.md › Host → device commands) but there's no way to change them on a Mac. Users want, for example, a longer delay before sleep, or the LEDs off at night.

## Behavior

### Device section

On the VibeKey page, above the controls, a **Device** section (the controls become a second section or tab):

| Setting | Control | Values |
| --- | --- | --- |
| Standby after | Menu | 1, 5, 10, 30 min, 1 h (plus the device's current value if it's another) |
| Turn off after | Menu | 10, 30 min, 1, 2, 4, 8 h (plus the device's current value if it's another) |
| LED ring | Menu | On, Off (plus "Factory (dark)" when that's the current mode) |

- **Standby** turns the LED ring off; any key wakes the VibeKey, and that press only wakes it. **Turn off after** powers the VibeKey off; it then needs a long press on the power button. Each menu says so in a short note. There's no "Never": it couldn't be tested safely.
- The **LED ring** mode can't be read from the device: the menu shows the mode last set from this Mac, or none until one is set. The factory mode (Automatic) keeps the ring dark without Ulanzi's own app, like Off, so it isn't offered; it shows only after Restore factory settings.
- Microphone, noise reduction and breathing LEDs were checked on the device and are left out (plan 0007 › Notes).
- Values shown are **read from the device** when the page opens and when the VibeKey reconnects. Nothing is assumed (the standby default read 1800 s on this unit, not the documented 300 s).
- A change is **sent at once** and read back to confirm. If the device doesn't confirm, the setting returns to the device's value and a short message says so.
- While the VibeKey is off or asleep, the section shows the last known values, greyed out, with "Turn on the VibeKey to change these settings."
- A **Restore factory settings** button sets every setting back to the factory values, after confirmation.
- Settings the plan finds unsupported or unsafe on the device are left out, not shown disabled.

### Safety

- Only commands confirmed on hardware through `ulanzi-probe` (AGENT.md) are offered.
- No reboot, firmware or pairing commands.
- The app never changes a device setting on its own; only the user does, from this section.

## Out of scope

- D100H settings (its own spec, if it has any).
- LED colors, brightness, custom breathing patterns (not decoded).
- Showing LED or microphone state live in the menu bar.
- Hooks mode and audio-button system mode (effects unknown).

## Acceptance criteria

1. Opening the VibeKey page shows the device's current standby and turn-off values, and the LED mode last set from this Mac.
2. Changing each setting changes the device's behavior (for example, standby after 1 min: the VibeKey enters standby after a minute idle; LED On: the ring lights up), and the value survives an app restart and a VibeKey power cycle.
3. With the VibeKey off, the section shows the last values, greyed out, and can't be edited.
4. A setting the device doesn't confirm returns to the device's value with a message.
5. Restore factory settings sets all values back.
6. Command encoding and response decoding for every setting are covered by tests.

## Open questions

Answered on the device (plan 0007 › Notes, vibekey.md): the set commands work for standby, turn-off and LED on firmware 4.4.2 and survive a power cycle; standby turns the LEDs off, "sleep" powers the device off; "never" isn't offered; the microphone setting isn't the USB microphone and doesn't stick; the factory LED mode is Automatic (dark at rest).
