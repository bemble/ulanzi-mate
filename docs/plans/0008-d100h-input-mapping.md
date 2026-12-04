---
spec: docs/specs/0008-d100h-input-mapping.md
status: done
---

# Plan 0008: D100H input mapping

## Context

- Spec: [0008](../specs/0008-d100h-input-mapping.md). Device facts: [d100h.md](../specs/devices/d100h.md) (HID interfaces, Consumer Control report format; most of it **upstream** from Windows).
- Same engine as the VibeKey: plan [0004](0004-vibekey-input-mapping.md) and [ADR 0002](../adr/0002-vibekey-input-override-by-seizing.md) (seize only while overriding, re-create factory). Functions: plan [0005](0005-functions.md).
- Code today is VibeKey-specific: `Trigger` and `MappedKey` (UlanziActions/Mapping.swift, GestureRecognizer.swift), `VibeKeyFactory`, `InputController` (one device, one pipeline), `VibeKeySettings` in SettingsView.swift. The mappings file is already keyed per device (`"vibeKey"`).
- On macOS the D100H is **one** HID device over Bluetooth LE (VID `0xFFF1`, PID `0x0082`) carrying Keyboard and Consumer Control collections: seizing it takes every control at once.

## Steps

- [x] 1. **Probe (gate).** `ulanzi-probe d100h [seconds]` prints every report from the D100H; `ulanzi-probe d100h-seize [seconds]` does the same with the device opened exclusively. With the user: each control's reports (keyboard report layout, dial press collection, fast dial turns); whether seizing stops volume, media and Ctrl keys over Bluetooth; whether the battery still reads while seized; what happens on disconnect and reconnect. Record in d100h.md (promote to **confirmed**) and write ADR 0003 if seizing works. **Stop and report** if seizing doesn't work over Bluetooth: the spec needs another approach. — verify: findings recorded, user confirmed
- [x] 2. **Triggers per device.** Add the D100H triggers and keys to `Trigger` / `MappedKey` (no long press for the dial; raw values prefixed `d100h…`, so existing VibeKey JSON keys don't change), with `Trigger.all(for: MappedDevice)` grouping used by the UI. — verify: `make check`, mapping and recognizer tests for D100H keys
- [x] 3. **Decoder.** `D100HDecoder` (UlanziProtocol): Consumer Control and Keyboard reports → control down/up and dial steps; unknown keystrokes pass through. Byte-fixture tests from step 1's captures. — verify: `make check`
- [x] 4. **Factory and input.** `D100HFactory` (media and volume through the existing system functions, editing keys ⌘V, ⌘C, ⌘⇧Z, ⌘Z as keystrokes, held keys down/up). `InputController` handles one pipeline per device: the VibeKey seized as today, the D100H read non-exclusively with an event tap dropping events from its event service (ADR 0003), looked up on each attach. `AppModel` hands it the D100H's device ID as it attaches and detaches. — verify: `make check`, controller tests with fakes (seize only with overrides, release, re-seize on reconnect)
- [x] 5. **Settings.** The D100H page shows the profile picker and its seventeen triggers, sharing the VibeKey page's views. — verify: `make check`
- [x] 6. **Manual verification**: spec criteria 1–7 on the hardware. — verify: Notes filled in
- [x] 7. **Docs**: README, device spec; plan done, spec implemented. — verify: `make check`

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1, 2, 3, 5, 6 | step 4 tests + manual (step 6) |
| 4 long press | step 2 tests + manual |
| 7 Settings page | step 5 + manual |
| 8 decoding and factory tests | steps 3, 4 |

## Notes

- **Step 1 (2026-12-04).** Developer terminals lack Input Monitoring, so the capture ran inside Ulanzi Mate itself (a temporary, defaults-gated logger, removed afterwards); the `ulanzi-probe d100h` modes stay for terminals that have the permission. Findings in d100h.md › Input on macOS:
  - **Seizing is refused** (`kIOReturnNotPrivileged`: keyboard devices need root). A per-device `UserKeyMapping` silences media and volume but not the editing keys. An **event tap dropping events whose `CGEvent` field 87 equals the D100H's event-service registry ID** silences every control, precisely. Recorded as ADR 0003; this replaces "takes the D100H's input exclusively" in the spec and step 4.
  - The editing keys send **⌘V, ⌘C, ⌘⇧Z, ⌘Z** on macOS, not Ctrl as the Windows research says.
  - The **dial press has no hold** (press and release in the same millisecond): no dial long press. **Spec 0008 needs updating** (triggers, factory column, motivation); flagged to the user.
  - The event service's registry ID changes on every reconnect: look it up on attach.
- **Step 6 (2026-12-04).** The user tested spec criteria 1–7 on the hardware (no mapping, a single remap with factory re-creation, a per-app dial, long press, reconnect, the real keyboard unaffected): all passed.
