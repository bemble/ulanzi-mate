---
status: accepted
plan: docs/plans/0003-d100h-battery.md
---

# 0003: D100H battery

## Summary

Ulanzi Mate shows the D100H's battery level, as it does for the VibeKey: in the D100H's menu row and in its menu-bar dot. The level comes from macOS's Bluetooth stack, which already reads it from the dial (macOS reports "Battery Level: 100 %" for the D100H). The D100H row also gets the same ⓘ info icon as the VibeKey, with its serial number and, if available, its firmware version.

## Motivation

The D100H is wireless, and Ulanzi claims only about 2.5 hours of continuous rotation per charge. Users have no easy way to see its battery on a Mac. The D100H has no known vendor protocol, but it implements the standard Bluetooth LE **Battery Service**, which macOS can read.

## Behavior

### Battery

- When the D100H is connected, its row shows the battery percentage, e.g. "82 %", instead of "Connected".
- The D100H's dot (in the menu bar and in its menu row) uses the same colors as the VibeKey's: gray when disconnected, red at 10 % or less, orange at 20 % or less, yellow at 30 % or less, green otherwise.
- The level updates when the dial reports a change, or at least every 5 minutes while it is connected.
- If the level can't be read (permission refused, or the service isn't available), the row shows "Connected" and the dot is green, exactly as today.
- Charging state: shown only if the dial reports it. The standard Battery Service usually doesn't, so no charging indicator is expected.

### Info tooltip

- At the end of the D100H row, an ⓘ icon like the VibeKey's, whose tooltip shows the **serial number** and the **firmware version** when known.
- The serial number comes from the device's standard Device Information, or from what macOS's HID layer reports (`20250600` on our unit; this may be a date code shared by many units).

### Permission

- Reading the battery needs the macOS **Bluetooth** permission, a new prompt on top of Input Monitoring.
- The app asks for it only when a D100H has been seen, never for VibeKey-only users. The menu shows a "Bluetooth access needed" notice with a **Grant access…** button, like the Input Monitoring notice.
- Without the permission, everything else keeps working.

### Device traffic

Read-only. The app only reads the standard Battery and Device Information services, and may subscribe to battery notifications. It never writes to the dial and never touches its HID service, so the dial's buttons and knob behave exactly as before.

## Out of scope

- D100H remapping, haptics, LEDs.
- The vendor HID collections (`0xFFF1`, `0xFFFD`).
- Showing more than one D100H.

## Acceptance criteria

1. With the Bluetooth permission granted and a D100H connected, its row shows the same percentage macOS reports (`system_profiler SPBluetoothDataType`), within 5 s of the app starting.
2. The D100H dot follows the battery colors (thresholds covered by tests).
3. Disconnecting the D100H turns its row to "Not connected" and its dot gray; reconnecting shows the battery again within 5 s.
4. The ⓘ tooltip shows the serial number, and the firmware version if available.
5. Without the Bluetooth permission: the notice appears, the row shows "Connected", and nothing else changes. A VibeKey-only user is never asked for Bluetooth.
6. The dial's buttons and knob behave exactly as before while the app runs.

## Open questions

- Does Core Bluetooth (`retrieveConnectedPeripherals`) give access to the dial's Battery Service while macOS holds it as a HID device? The plan checks this on hardware first.
- Does the dial send battery notifications, or does it have to be polled?
- Does its Device Information service report a real per-unit serial number and a firmware version?
- How do we pair the Core Bluetooth peripheral with the HID device: by name, or by Bluetooth address (`DeviceAddress` in the I/O Registry)?
