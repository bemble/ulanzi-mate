---
spec: docs/specs/0004-vibekey-input-mapping.md
status: in-progress
---

# Plan 0004: VibeKey input mapping

## Context

- Spec: [0004](../specs/0004-vibekey-input-mapping.md).
- Device facts: [vibekey.md](../specs/devices/vibekey.md): factory behavior comes from one composite HID interface (K1 ⌘H, K2 Return, K3 Escape, knob press Backspace, knob wheel ±1 per step), which needs Input Monitoring to open. The command channel (`0xFFFC`) only reports K1 and the knob turn. Technique: [ADR 0002](../adr/0002-vibekey-input-override-by-seizing.md).
- Builds on: `VibeKeySession` (input events), `AppModel`, `UlanziActions` (empty so far), `UlanziTestSupport` (`TestClock`).
- [AGENT.md](../../AGENT.md): factory behavior must not break; exploratory device commands only behind the probe.

## Steps

- [x] 1. **Hardware investigation (gate).** Extend `ulanzi-probe`:
  a. `observe` with Input Monitoring granted to the terminal: record the raw reports on both `0x0C` interfaces for every control, to learn the exact factory keystrokes (K1!) and how scrolling is encoded.
  b. `seize`: open those interfaces with `kIOHIDOptionsTypeSeizeDevice`. Check with the user whether the factory keystrokes stop, and whether the command channel still reports events. Release on exit.
  c. `online`: check whether online mode stops the factory keystrokes.
  d. Event tap: check whether keystrokes posted by the VibeKey can be told apart (CGEvent fields, timing against command-channel events).

  Record everything in the device spec. Choose the technique in **ADR 0002**. **Stop and report** if no technique keeps Factory controls identical. — verify: findings recorded, ADR written, user confirmed observations
- [x] 2. **Mapping model** (`UlanziActions`): `Trigger` (10 cases), `Shortcut` (key code + modifiers, display string), `Behavior` (`.factory`, `.shortcut`, `.disabled`; app mappings also `.useGlobal`), `MappingSet` (global + per-bundle-ID), and a pure `resolve(trigger, frontmostBundleID)`. Tests for every resolution rule. — verify: `make check`
- [x] 3. **Storage**: versioned JSON (`schemaVersion: 1`) in `~/Library/Application Support/Ulanzi Mate/mappings.json`, atomic writes. A corrupt or newer file is renamed aside and defaults are used. Round-trip and corruption tests. — verify: `make check`
- [x] 4. **Composite decoding and gesture recognition**: decode composite reports into control down/up events (ADR 0002), then turn them into `Trigger`s: immediate press without a custom long press; press-on-release under 0.5 s or long press at 0.5 s otherwise; one knob trigger per down event. Pure, driven by `TestClock`. — verify: `make check`
- [x] 5. **Suppression and factory re-creation**, per ADR 0002: seize the composite interface only while at least one trigger isn't Factory and Accessibility is granted; re-create Factory triggers with matching down/up timing. — verify: `make check`; manual
- [x] 6. **Shortcut sender**: post key down/up with `CGEvent` (Fn and media keys included), with an Accessibility check (`AXIsProcessTrusted` / `CGPreflightPostEventAccess`) and request. Behind a protocol, faked in tests. — verify: `make check`
- [x] 7. **Frontmost app**: track `NSWorkspace.didActivateApplicationNotification`; resolve at trigger time. — verify: `make check`
- [x] 8. **Settings window**: SwiftUI `Settings` scene (or `Window`), opened from the menu and ⌘,; device sidebar; profile picker with add/remove app; trigger table with behavior menu and a shortcut recorder. Row state as pure values with tests. — verify: `make check`; screenshot
- [x] 9. **Wiring and permission notice**: connect session events → recognizer → resolver → sender / factory; Accessibility notice in menu and Settings. — verify: `make check`
- [ ] 10. **Manual verification**: spec criteria 1–8 with the hardware. — verify: Notes filled in
- [ ] 11. **Docs**: CHANGELOG, README (Accessibility permission, Settings), device spec; plan done, spec implemented. — verify: `make check`; README under 100 lines

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1 factory untouched | gate (step 1) + step 5 + manual |
| 2–4 global, per-app, disabled | resolver tests (step 2) + manual |
| 5 long press | recognizer tests (step 4) + manual |
| 6 Accessibility | step 6 + manual |
| 7 persistence | storage tests (step 3) + manual |
| 8 Settings window | step 8 + manual |
| 9 tests | steps 2–4 |

## Notes

_(append-only, record discoveries during execution)_

- 2026-11-30, step 1: captures recorded in vibekey.md. K1 is ⌘H. K2, K3 and the knob press never appear on the command channel, so the composite interface is the input source. `seize` silenced every control (user: "no reaction") while the probe kept receiving all reports. Online mode (1c) and event tap (1d) not tested: ruled out in ADR 0002 on the captured facts.
- 2026-11-30, step 4: the recognizer is a pure state machine (caller passes instants and calls `advance(to:)` at `nextDeadline`) rather than driven by `TestClock`. It emits `began`/`ended` for plain presses so a Factory press can be held (Backspace auto-repeat), and `tap` otherwise.
- 2026-12-03: long-press delay raised from 0.5 s to 1 s at the user's request (0.5 s was too easy to reach by accident); spec updated.
