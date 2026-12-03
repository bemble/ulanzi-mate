---
spec: docs/specs/0003-d100h-battery.md
status: in-progress
---

# Plan 0003: D100H battery

## Context

- Spec: [0003](../specs/0003-d100h-battery.md). Read-only Bluetooth LE access; never write to the dial.
- Device facts: [d100h.md](../specs/devices/d100h.md). macOS reports the D100H as `Ulanzi Dial`, `DeviceAddress` `ca-61-f1-b9-18-55`, HID `SerialNumber` `20250600`, and `system_profiler` shows "Battery Level: 100 %".
- Builds on plan 0002: `DeviceRowState` (with `info`), `IndicatorColor`, `AppModel`, permission notice pattern.
- New framework: Core Bluetooth (Apple). Standard UUIDs: Battery Service `180F` / Battery Level `2A19`; Device Information `180A` / Serial Number `2A25`, Firmware Revision `2A26`.

## Steps

- [x] 1. **Hardware check (gate).** Add `ulanzi-probe d100h-ble`: create a `CBCentralManager`, wait for `.poweredOn`, call `retrieveConnectedPeripherals(withServices: [180F])` (and `[180A]`), connect, discover services and characteristics, read Battery Level, Serial Number and Firmware Revision, subscribe to Battery Level notifications for 60 s, print everything. Read-only: no writes. The terminal needs the Bluetooth permission. Record in Notes and in the D100H device spec: whether the peripheral is found, the battery value against `system_profiler`, whether notifications arrive, the DIS values, and the peripheral's identifier and name. **Stop and report** if the Battery Service can't be read from a connected D100H. — verify: findings recorded; user present to grant the permission
- [x] 2. **Bluetooth battery reader.** In `UlanziTransport`, add a `BLEBatteryReader` protocol (stream of `[peripheral name/ID: BLEDeviceInfo]` with battery percent, serial, firmware) and a Core Bluetooth implementation on its own queue: retrieve connected peripherals with Battery Service, read and subscribe, refresh at least every 5 min, follow connect and disconnect. Add a fake. Map the Core Bluetooth permission state to a `BluetoothPermission` value. — verify: `make check`
- [x] 3. **Matching.** Decide how a BLE peripheral maps to the discovered HID device (per step 1: name and/or address), as a pure, tested function. — verify: `make check`
- [x] 4. **App wiring.** `AppModel` starts the reader only once a D100H has been seen (`knownModels` contains `.d100h`) and exposes `d100hInfo`. Add `NSBluetoothAlwaysUsageDescription` to `Bundle/Info.plist`. Add the "Bluetooth access needed" notice. — verify: `make check`
- [x] 5. **Row, dot, tooltip.** Extend `DeviceRowState` and `IndicatorColor` for the D100H battery, and give the D100H row its ⓘ tooltip (serial, firmware). Tests for thresholds and fallbacks (no permission → "Connected", green). — verify: `make check`
- [ ] 6. **Manual verification.** Spec criteria 1–6 with the hardware. — verify: Notes filled in
- [ ] 7. **Docs.** CHANGELOG, README (new permission), device spec labels; plan done, spec implemented. — verify: `make check`

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1, 3 battery shown, reconnect | step 1 gate, reader fake tests (step 2), manual step 6 |
| 2 dot colors | step 5 tests |
| 4 tooltip | step 5 tests + manual |
| 5 permission | step 4 + manual |
| 6 buttons unchanged | read-only design + manual |

## Notes

_(append-only, record discoveries during execution)_
- 2026-11-30, step 1: **gate passed.** With the Bluetooth permission granted (to VS Code, which runs the probe), Core Bluetooth retrieved the connected D100H for both `180F` and `180A`, connected instantly, and read Battery Level 100 % (matching `system_profiler`) plus the full Device Information (firmware `5.3`, serial `20250600`, PnP ID VID `0xFFF1` / PID `0x0082`). Battery Level supports notify, and the subscription succeeded. Recorded in the D100H device spec.
- 2026-11-30, step 3 decided by the step 1 findings: identify the D100H peripheral by its **PnP ID** (VID `0xFFF1`, PID `0x0082`), not by name. Name is a fallback only if a peripheral has no PnP ID. With one D100H shown (spec), the first matching peripheral is used.
- 2026-11-30, step 1 (end of run): no battery notification arrived in 90 s while the level stayed at 100 %. Notifications only come on change, so the 5-minute re-read stays as the fallback.
- 2026-11-30, steps 2–5: done.
  - `CoreBluetoothBatteryReader` keeps all state on one queue. It retrieves the connected peripherals with `180A` or `180F`, reads the PnP ID first, and drops its app-level link to any peripheral that doesn't match. For the match, it reads serial, firmware and battery, subscribes to battery notifications, and re-reads every 300 s. It never writes. It isn't covered by automated tests (it needs real Bluetooth); the pure GATT parsers are, with captured D100H bytes.
  - `AppModel` starts Bluetooth only once `.d100h` is known (at launch or on its first attach), and calls `refresh()` on every D100H attach. The "Bluetooth access needed" notice shows only when a D100H is known and access is denied; its button opens Privacy & Security › Bluetooth. (An undetermined permission is prompted by macOS itself when reading starts.)
  - The D100H row shows "NN %", the dot follows the battery thresholds, and the ⓘ tooltip shows firmware and serial. Falls back to "Connected" / green with no data. Added `NSBluetoothAlwaysUsageDescription` to `Info.plist`.
  - 14 new tests; the suite is clean under `--sanitize=thread`.
- 2026-11-30, step 6 (partial, user): the D100H row shows 100 % (criterion 1 ✅) and the ⓘ tooltip shows firmware and serial (criterion 4 ✅). The app logged `access granted` and `Matched Bluetooth device by PnP ID` within 50 ms of launch. Screenshot: the D100H dot is green. Still open: criterion 3 (disconnect → gray, reconnect → battery back), 5 (denied permission; hard to test without resetting TCC, may be accepted on code review + tests), 6 (buttons unchanged).
- 2026-11-30, step 7 (partial): README (Bluetooth permission) and CHANGELOG updated. Spec and plan status will change once step 6 is complete.
