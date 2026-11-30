---
spec: docs/specs/0002-vibekey-status.md
status: in-progress
---

# Plan 0002: VibeKey status

## Context

- Spec: [0002](../specs/0002-vibekey-status.md). Read-only status, no settings changes.
- Protocol reference: [docs/specs/devices/vibekey.md](../specs/devices/vibekey.md). Use **only** the commands it documents. This spec needs: software online/offline, heartbeat, and the queries for battery, firmware, serial and standby timeout. Nothing else is sent.
- Builds on plan 0001: `HIDMatch`, `DeviceDiscovery`, `AppModel`, `MenuContent`.
- [AGENT.md](../../AGENT.md): protocol code is pure (`UlanziProtocol/VibeKey/`), behaviour lives in `UlanziDevices/VibeKey/`, fixtures in `Tests/UlanziProtocolTests/Fixtures/vibekey/`. Treat device input as untrusted.
- A VibeKey dongle (AU05) is attached to the development Mac: `hidutil` shows interfaces `0xFFFC/0x01` (commands) and `0x0C/0x01` (Consumer, the wake signal) at location `0x8320000`.

## Steps

- [x] 1. **TEA codec.** Add `UlanziProtocol/VibeKey/TEA.swift`: encrypt and decrypt whole 8-byte blocks, 32 rounds, the key and delta from the spec, little-endian words. Throw on lengths that aren't a multiple of 8. Tests: both spec test vectors, round-trip of random 64-byte buffers, invalid lengths. Add a `UlanziProtocolTests` target. — verify: `make check`
- [x] 2. **Framing.** Add `VibeKeyFrame`: `outputReport(plaintext:)` (pad to 64 bytes, encrypt, then `[0x55] + 63 bytes`) and `plaintext(fromInputReport:hasReportID:)` (strip the ID if present, decrypt whole blocks). Test the heartbeat round trip and short or odd-length inputs (error, no crash). — verify: `make check`
- [x] 3. **Messages.** Add a `VibeKeyCommand` enum limited to `softwareOnline(Bool)`, `heartbeat`, `queryBattery`, `queryFirmware`, `querySerial` and `queryStandbyTimeout`, with `plaintext` bytes exactly as in the spec tables. Add a `VibeKeyMessage` parser for input events, notices, and the battery, firmware, serial-chunk and standby responses. It mirrors the spec's matching rules (`byte0 & 0x1F`, bounds checks) and returns `nil` for anything else. Fixture tests: one per command (bytes from the spec) and one per message kind, plus truncated and garbage inputs. — files: `Sources/UlanziProtocol/VibeKey/*`, `Tests/UlanziProtocolTests/*` — verify: `make check`
- [x] 4. **HID connection.** In `UlanziTransport`, add a `HIDConnection` protocol (`inputReports: AsyncStream<[UInt8]>`, `send(report:reportID:) throws`, `close()`) and `IOKitHIDConnection`, which opens a discovered device **without seizing it** (`kIOHIDOptionsTypeNone`), registers an input-report callback with a buffer sized from `kIOHIDMaxInputReportSizeKey`, and sends with `IOHIDDeviceSetReport(kIOHIDReportTypeOutput)`. Extend `DeviceDiscovery` so the app can open the `IOHIDDevice` behind a `DiscoveredDevice` (keep a handle in the session). Add `FakeHIDConnection` for tests. — verify: `make check`
- [x] 5. **Hardware investigation (gate).** Add a debug-only executable target `ulanzi-probe`. It is never bundled into the app; record it in AGENT.md under Commands as a dev tool. Commands: `observe` (open the VibeKey, print decrypted input; send nothing), `query` (send only the battery, firmware and serial queries, **without** online mode, then print the responses), and `online` (send offline → online → heartbeat every 0.8 s, print everything; offline on Ctrl-C). With the user, answer and record in Notes and in the device spec (promote to **confirmed** where applicable):
  a. In `observe`, what do key and knob presses produce on the Mac (keystrokes in a text field, events on the vendor channel)?
  b. Does `query` get answers without online mode?
  c. In `online`, do the keys still produce their factory keystrokes, or only vendor events?
  d. Are status notices (on/off, standby) sent without online mode?

  **Stop and report to the user** if (c) shows the factory keystrokes stop in online mode **and** (b) shows queries need online mode: the spec then needs a decision. Otherwise, write down which mode the session will use (prefer no online mode if (b) works). — verify: findings recorded; user confirmed the observations on hardware
- [x] 6. **Test clock.** Add a minimal `TestClock: Clock` in a test-support target (`UlanziTestSupport`) to drive timers by hand. Production code takes `any Clock<Duration>`. — verify: `make check`
- [x] 7. **VibeKey session.** In `UlanziDevices/VibeKey/`, add `VibeKeySession` (an actor): it owns a `HIDConnection` and a clock, and publishes `VibeKeyStatus` (power on/off, battery, charging, fully charged, firmware, serial, standby flag, last-updated time) through an `AsyncStream`. It implements the mode chosen in step 5: the handshake if needed, queries 25 ms apart, a 0.8 s heartbeat only in online mode, battery polling every 180 s, power saving after the standby timeout without input or on host sleep (traffic stops; offline is sent if online mode is used), resume on input or Consumer wake, and release on `close()`. Host sleep and wake come in as method calls (`hostWillSleep()` / `hostDidWake()`), so the session doesn't depend on AppKit. Tests with `FakeHIDConnection` + `TestClock`: handshake bytes, heartbeat cadence, no traffic after the standby timeout, resume on a key event, sleep and wake, serial chunk assembly, malformed reports ignored. — verify: `make check`
- [x] 8. **App wiring.** `AppModel` opens a `VibeKeySession` for the first VibeKey discovered and closes it on removal. Forward `NSWorkspace.willSleepNotification` and `didWakeNotification`. Send release on `NSApplication.willTerminateNotification` (bounded wait, ≤ 200 ms). Extend the `AppModel` tests with a fake session factory. — verify: `make check`
- [x] 9. **Menu.** Update the VibeKey row and the details exactly as in the spec table (powered off, battery %, charging, charged, stale while asleep, firmware and serial). Add the row text as pure functions with tests, like `DeviceRow.status(for:)`. — verify: `make check`
- [x] 9b. **Menu-bar indicator** (spec amendment of 2026-11-30). Add `KnownDevices`: the set of `DeviceModel`s seen at least once, persisted in `UserDefaults` behind a small store protocol (in-memory in tests). `AppModel` records a model on its first `.attached`. Add a pure `IndicatorDot.color(model:count:vibeKey:)` per the spec table (thresholds `< 15` orange, `< 30` yellow; stale keeps the battery color). Render the dial symbol (template-colored via `labelColor` inside an `NSImage` drawing handler, so it follows appearance changes) plus a vertical column of dots into one non-template `NSImage`, and use it as the `MenuBarExtra` label with an accessibility description. Tests: colors (including 14/15/29/30), known-devices persistence and ordering, image size grows with the dot count. — files: `Sources/UlanziMate/{KnownDevices,StatusIndicator}.swift`, `AppModel.swift`, `UlanziMateApp.swift` — verify: `make check`; manual check in step 10
- [ ] 10. **Manual verification.** With the user and the hardware, go through spec acceptance criteria 1–7. Check traffic with `log stream --predicate 'subsystem == "app.ulanzimate"'` (log every send at debug level, with the command name only and no payload bytes). Record the results in Notes. — verify: Notes filled in
- [ ] 11. **Docs.** Update the CHANGELOG (`Unreleased`), the README's supported-devices or feature line if it changed, and the device spec labels. Set the plan to done and the spec to implemented. — verify: `make check`; README stays under 100 lines

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1–3 status shown, on/off, charging | session tests (step 7) + manual step 10 |
| 4–5 power saving, Mac sleep | session tests with `TestClock` (step 7) + logs in step 10 |
| 6 keys unchanged | hardware gate (step 5) + manual step 10 |
| 7 released on quit | session test (step 7) + manual step 10 |
| 8 malformed reports | parser and framing tests (steps 2–3), session test (step 7) |
| 9 test vectors | steps 1–3 |

## Notes

_(append-only, record discoveries during execution)_
- 2026-11-30, steps 1–3: done. The spec's vectors are inline in the tests; no captured fixtures yet (those come from the step 5 probe and go in `Tests/UlanziProtocolTests/Fixtures/vibekey/`).
- 2026-11-30, step 4: done, with a **deviation (internal):** instead of extending `DeviceDiscovery` to hand out `IOHIDDevice`s, a separate `HIDConnector` reopens an interface from the registry entry ID that discovery already reports (`IORegistryEntryIDMatching` → `IOHIDDeviceCreate`). Discovery stays observe-only and holds no device handles. `FakeHIDConnection` and `FakeHIDConnector` use `OSAllocatedUnfairLock` because `Mutex` needs macOS 15. The IOKit connection isn't exercised by automated tests; the step 5 probe exercises it on hardware.
- 2026-11-30: minimum macOS raised to 15 (user decision); the fakes use `Mutex` again.
- 2026-11-30, step 5 (agent runs, from a process **without** Input Monitoring):
  - Discovery found both dongle interfaces (`0xFFFC` and `0x0C`): **enumeration works without Input Monitoring** (also answers spec 0001's open question).
  - The `0xFFFC` command interface **opens without Input Monitoring**. The `0x0C` Consumer interface fails with `kIOReturnNotPermitted` (`-536870174`).
  - `query` (four status queries, no online mode): **no response within 3 s**, and no input reports at all. Undecided between "queries need online mode" and "the VibeKey was off or asleep". Waiting for the user's runs with the device awake.
- 2026-11-30, step 5 (b): **answered: queries work without online mode.** With the VibeKey switched on, `query` got battery (60 %, 3775 mV), firmware 4.4.2, serial `C4D35I018U3677605` (2 segments, each repeated 2–3×) and standby 1800 s, within ~20 ms each. The earlier silence was the device being off. Recorded as **confirmed** in the device spec, with captured plaintexts. Still open: (a) and (c) key behaviour, (d) notices without online mode.
- 2026-11-30, step 5 (a), (d) and gate decision:
  - `observe` (sending nothing): **input events arrive on the command interface without online mode.** Each knob detent sends a **down/up pair** (upstream: a single event). The parser now follows `byte 3` for rotation too.
  - **New message:** an unsolicited battery report (`0B 7B …`: mV at [2..3], % at [5]) arrives every 10–30 s without online mode. Added `VibeKeyMessage.batteryReport`.
  - **Factory key behaviour** reported by the user: K1 hides the front window, K2 Return, K3 Escape (probably), knob scroll, knob press Backspace. Recorded in the device spec. It differs from upstream's "defaults".
  - (c) was not tested: no longer needed.
  - (d) no on/off or standby notice was seen, but the device didn't change state during the run. To check in step 10.
  - Captured bytes saved as fixtures (`Tests/UlanziProtocolTests/Fixtures/VibeKeyCaptures.swift`).
  - **Gate decision: the session never uses online mode.** It sends only status queries (at connect, on wake, and as a fallback poll), relies on the unsolicited battery reports, and sends no heartbeat. The factory key behaviour can't be affected. Spec 0002's user-visible behaviour is unchanged; step 7 simplifies (no handshake, heartbeat or offline-on-sleep). Polling: query the battery only if no battery report arrived for 180 s.
- 2026-11-30, step 7: done, per the gate decision (no online mode, no heartbeat, nothing to release on close). Power is inferred: `.off` when the first queries get no answer within 3 s, or on a power-off notice. `isStale` (asleep or off, last values kept) after 60 s of silence; all traffic stops while stale or while the Mac sleeps. Any message brings it back and triggers one refresh. Battery is polled every 180 s only while active; the unsolicited reports update the level in between. 12 session tests with `FakeHIDConnection` + `TestClock`, stable over 5 runs.
- 2026-11-30, steps 8–9: done.
  - `AppModel` opens a `VibeKeySession` (through a `VibeKeyMonitor` protocol, faked in tests) for the first VibeKey interface, closes it on removal, and hands over to the next VibeKey if there is one. If the session can't be opened, the plain "Connected" row stays.
  - Mac sleep, wake and quit are forwarded from `NSWorkspace` / `NSApplication`. Nothing is sent on quit (there's no online mode to leave).
  - **Bug found by the tests:** forwarding sleep and wake as separate `Task`s could reorder them (wake before sleep leaves the session paused). Lifecycle calls now go through one ordered `AsyncStream` per session.
  - **Test flake fixed:** the first fake monitor wasn't thread-safe (`@unchecked Sendable` hid it) and crashed intermittently with SIGSEGV. The fakes now use `Mutex`. 8 consecutive runs green; the whole suite is clean under `--sanitize=thread`.
  - Menu: a `DeviceRowState` pure value (tested) drives the row: Not connected / Connected / Powered off / "60 %" / "40 % · Charging" with a bolt icon / "Charged" / dimmed when stale, plus a "Firmware · S/N" detail line.
  - `waitUntil` in `UlanziTestSupport` now inherits the caller's actor isolation.
- 2026-11-30, step 9b: done. Known models are kept in `UserDefaults` (`knownDeviceModels`). The label is one non-template `NSImage`: the dial is drawn with `labelColor` inside the drawing handler, and the dots use system colors. Tests cover the thresholds (30 green, 29 yellow, 15 yellow, 14 orange), stale keeping the battery color, ordering, persistence, red when a known device goes away, and image size. Visual check by screenshot: the dial plus two green dots stacked (VibeKey at 60 % and D100H, both connected) render correctly on a dark menu bar.
- 2026-11-30, step 10 (partial, user): the VibeKey row shows 60 % and the serial number (criterion 1 ✅ for battery and serial).
- 2026-11-30, step 9 amended (user request): firmware and serial number moved from a second line into the tooltip of an ⓘ icon at the end of the VibeKey row (`DeviceRowState.info`, one item per line).
- 2026-11-30, step 9b amended (user request): one color rule for both places. Gray = disconnected or off, red = ≤ 10 %, orange = 11–14 %, yellow = 15–29 %, green otherwise. The menu row's dot now uses the same `IndicatorColor` (`DeviceRowState.dot`), tested to always match the menu-bar dot.
- 2026-11-30, step 9b amended again (user request): thresholds are now red ≤ 10 %, orange ≤ 20 %, yellow ≤ 30 %, green > 30 % or unknown.
