---
spec: docs/specs/0001-foundation-and-device-detection.md
status: in-progress
---

# Plan 0001: Foundation and device detection

## Context

- Spec: [0001](../specs/0001-foundation-and-device-detection.md). Implement only what it describes.
- [AGENT.md](../../AGENT.md): architecture, tooling, commands, rules.
- [ADR 0001](../adr/0001-swiftpm-only-build.md): SwiftPM only, no `.xcodeproj`; the `.app` is assembled by a script.
- Device identities: [vibekey.md](../specs/devices/vibekey.md#usb--hid-identity) and [d100h.md](../specs/devices/d100h.md#bluetooth--hid-identity).

Constraints:
- The machine has only the Xcode Command Line Tools (Swift 6.4, macOS 27). No `xcodebuild`. A probe confirmed that `swift build`, Swift Testing and a SwiftUI `MenuBarExtra` executable all work.
- **Send nothing to devices.** Enumerate and observe only. Don't open devices with seize options.
- Swift 6 language mode with strict concurrency, deployment target macOS 15 (raised from 14 on 2026-11-30).

Device matching (from the device specs):

| Model | VID | PID | Usage page / usage to match |
| --- | --- | --- | --- |
| VibeKey | `0xFFF1` | `0x00DD` | `0xFFFC / 0x0001` (command interface) |
| D100H | `0xFFF1` | `0x0082` | `0x000C / 0x0001` (Consumer Control) |

Matching one interface per model gives one HID device per physical unit. Also deduplicate by `kIOHIDLocationIDKey` in case the OS exposes more than one service for that collection (acceptance criterion 6).

## Steps

- [x] 1. **Package skeleton.** Add `.gitignore` (`.build/`, `.swiftpm/`, `*.xcodeproj`, `.DS_Store`) and `Package.swift` (tools 6.0, `.macOS(.v14)`, Swift 6 mode). Library targets `UlanziTransport`, `UlanziProtocol`, `UlanziDevices`, `UlanziActions`; executable `UlanziMate`; test targets `UlanziDevicesTests` and `UlanziTransportTests`. Empty targets get one placeholder file. Dependencies: `UlanziDevices` → `UlanziProtocol`, `UlanziTransport`; `UlanziMate` → all libraries. — files: `Package.swift`, `Sources/*/`, `Tests/*/` — verify: `swift build && swift test`
- [x] 2. **Tooling.** Add `.swiftformat` and `.swiftlint.yml`: defaults, plus excluding `.build`, disabling `trailing_comma`, and line length 140. Add a `Makefile` with `bootstrap`, `build`, `test`, `lint`, `format`, `check`; leave `app` and `run` for step 7. Install the tools with `make bootstrap`. If `swiftlint` doesn't work with only the Command Line Tools, record it in Notes and stop. — files: `.swiftformat`, `.swiftlint.yml`, `Makefile` — verify: `make check`
- [x] 3. **Device models.** In `UlanziTransport`, add the generic `HIDMatch` struct (vendorID, productID, usagePage, usage; `Hashable`, `Sendable`). In `UlanziDevices`, add a `DeviceModel` enum (`vibeKey`, `d100h`) with `displayName` and an `hidMatch` taken from the table above. Transport owns the type; Devices owns the values. Add a test that checks each value against the specs. — files: `Sources/UlanziTransport/HIDMatch.swift`, `Sources/UlanziDevices/DeviceModel.swift`, `Tests/UlanziDevicesTests/DeviceModelTests.swift` — verify: `make check`
- [x] 4. **Discovery abstraction.** In `UlanziTransport`, add a `DeviceDiscovery` protocol that exposes an `AsyncStream<DiscoveryEvent>` (`.attached(DiscoveredDevice)` / `.removed(DiscoveredDevice.ID)`). `DiscoveredDevice` holds the match it satisfied and its location ID. Add a pure `ConnectedDevices` reducer that applies events, deduplicates by location ID, and counts units per match. Add `FakeDeviceDiscovery` for tests. Write reducer tests: attach, remove, duplicate attach, removing an unknown device, several units. — files: `Sources/UlanziTransport/{DeviceDiscovery,ConnectedDevices,FakeDeviceDiscovery}.swift`, `Tests/UlanziTransportTests/ConnectedDevicesTests.swift` — verify: `make check`
- [x] 5. **IOKit discovery.** Add `IOKitDeviceDiscovery`: an `IOHIDManager` with one matching dictionary per `HIDMatch`, matching and removal callbacks bridged to the `AsyncStream`, run on its own run loop or dispatch queue. Don't open devices for reading. Clean up on cancellation. Validate every property read from IOKit (missing values mean the device is skipped, never a crash). — files: `Sources/UlanziTransport/IOKitDeviceDiscovery.swift` — verify: `make check`; manual check in step 8
- [x] 6. **Permission.** Add `InputMonitoringPermission` with `status` (granted / denied / undetermined, from `IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)`), `request()` (`IOHIDRequestAccess`), and `openSystemSettings()` (URL `x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent`). Re-check the status when the app becomes active and every 2 s while access isn't granted; stop checking once it is. — files: `Sources/UlanziTransport/InputMonitoringPermission.swift` (the `openSystemSettings` part may live in the app target to avoid AppKit in the library) — verify: `make check`
- [x] 7. **App and bundle.** In `UlanziMate`, add a SwiftUI `App` with a `MenuBarExtra` (`dial.medium`) and a `@MainActor @Observable` `AppModel` that consumes discovery events through `ConnectedDevices` and holds the permission status. Build the menu exactly as in the spec: device rows, permission notice, About (with the version from `CFBundleShortVersionString`), Quit. Add `Bundle/Info.plist` (`CFBundleIdentifier app.ulanzimate`, `LSUIElement` true, `LSMinimumSystemVersion` 14.0, version 0.1.0, `NSInputMonitoringUsageDescription`) and `Bundle/UlanziMate.entitlements` (empty; Hardened Runtime, no sandbox). Add `scripts/bundle-app.sh`: build in release mode, create `.build/Ulanzi Mate.app/Contents/{MacOS,Resources}`, copy the binary and Info.plist, then `codesign --force --options runtime --entitlements … --sign -` (ad hoc). Add Makefile targets `app` and `run` (`open` the bundle). The single-instance behaviour comes from LaunchServices once the app is a bundle; check it rather than writing code for it. — files: `Sources/UlanziMate/*`, `Bundle/*`, `scripts/bundle-app.sh`, `Makefile` — verify: `make check && make app && codesign --verify --verbose ".build/Ulanzi Mate.app"`
- [ ] 8. **Manual verification.** Run `make run` and go through spec acceptance criteria 2–9 with the hardware. Record each result in Notes, plus whether detection works before permission is granted (spec open question). Note: the TCC permission is tied to the code signature, and ad hoc signatures change on every build, so you may have to re-grant access after rebuilding. Record whether that happens. — verify: Notes filled in for criteria 2–9
- [ ] 9. **CI.** Add `.github/workflows/ci.yml`: on pull request and on push to `main`, on `macos-latest` (or newer if it ships a recent enough Swift). Install SwiftFormat and SwiftLint with Homebrew, run `make check` and `make app`. No secrets. — files: `.github/workflows/ci.yml` — verify: the workflow passes on the PR
- [ ] 10. **Docs.** Add a short `README.md` following the README rules in AGENT.md: pitch, supported devices, "early development, build from source" (`make run`), the Input Monitoring permission, link to `docs/`. Add `CHANGELOG.md` with an `Unreleased` section. Update this plan's status and the spec's status. — files: `README.md`, `CHANGELOG.md`, the plan, the spec — verify: `make check`; README under 100 lines

## Done when

| Spec criterion | Covered by |
| --- | --- |
| 1 `make check` locally and in CI | steps 2, 9 |
| 2 menu-bar only | step 7, manual step 8 |
| 3–5 detection, hot-plug | reducer tests (step 4) + manual step 8 |
| 6 D100H counted once | reducer dedupe test (step 4) + manual step 8 |
| 7 permission flow | manual step 8 |
| 8 no device traffic | code review (no output reports, no seize) + manual step 8 |
| 9 single instance | manual step 8 |
| 10 README | step 10 |

## Notes

_(append-only, record discoveries during execution)_
- 2026-11-30, step 1: done. `swift build` and `swift test` pass with the Command Line Tools only.
- 2026-11-30, step 2: **blocked.** `brew install swiftlint` fails without Xcode ("An unsatisfied requirement failed this build"). SwiftFormat 0.64.7 installs and works. Trying SwiftLint's portable release binary was not permitted in this session. Waiting for a decision.
- 2026-11-30, step 2: decision (user): install Xcode so `brew install swiftlint` works; the plan stays as written. Resume step 2 once Xcode is installed. If `xcode-select -p` still points to the Command Line Tools, run `sudo xcode-select -s /Applications/Xcode.app`. Uncommitted step-2 files (`.swiftformat`, `.swiftlint.yml`, `Makefile`) are in the working tree. Note: SwiftLint is the only tool that needs Xcode; build and tests still work with the Command Line Tools (ADR 0001).
- 2026-11-30, step 2: done after installing Xcode and accepting its license. SwiftLint 0.65.1, SwiftFormat 0.64.7. `make check` passes.
- 2026-11-30, step 5: **deviation (internal, not user-visible):** matching uses `kIOHIDDeviceUsagePageKey`/`kIOHIDDeviceUsageKey` (any of the device's usage pairs), not the primary usage keys. Reason: over Bluetooth, macOS may present the D100H's five collections as one `IOHIDDevice` whose primary usage is another collection, so primary-only matching could miss it. *assumed* until checked with a D100H in step 8.
- 2026-11-30, step 5: smoke-tested with a throwaway test (deleted) against a real VibeKey dongle (`hidutil`: AU05, VID 0xFFF1, PID 0xDD, location 0x8320000). Discovery reported exactly one `.attached` for the `0xFFFC` interface (registry ID 0x1000380A1), unit count 1, and the stream ended cleanly on cancel. Couldn't tell whether the test process already had Input Monitoring.
- 2026-11-30, step 7: done, with these deviations:
  - **No `NSInputMonitoringUsageDescription`.** I couldn't confirm that macOS defines such a key; Input Monitoring has no purpose string as far as we know. Left out rather than invented.
  - **`MenuBarExtra` uses `.window` style, not `.menu`.** The spec requires the menu to update while open, and a SwiftUI `.menu`-style extra may not re-render an open NSMenu. It looks like a small popover with the same items.
  - **Added a `UlanziMateTests` target** to test `AppModel` (device counts, grant action, permission picked up without restart) with fakes. The first version flaked because it waited with `Task.yield()`; it now waits for the condition, with a timeout.
  - **The bundle is built for the host architecture only.** Universal (arm64 + x86_64) builds belong to the release spec.
- 2026-11-30, step 8 (partial, by the agent): `make run` launches the app; a single process runs; a second `open` doesn't start another (criterion 9 ✅). The logs show the VibeKey dongle detected at launch (`Attached HIDMatch(vid: 0xFFF1, pid: 0xDD, usagePage: 0xFFFC…)`). Visual checks, hot-plug, the D100H and the permission flow are waiting for the user.
- 2026-11-30, step 9: workflow written (`macos-15`, `make bootstrap`, `make check`, `make app`). **Not verified yet**: the branch hasn't been pushed. Tick step 9 once the PR run is green.
- 2026-11-30, step 10: README (36 lines) and CHANGELOG added. The README doesn't link a license because the repo has none yet (decision for the user). Spec and plan statuses will be updated once step 8 is complete.
- 2026-11-30, step 10: MIT license added (user decision); the README links to it.
- 2026-11-30 (from plan 0002 probe): HID enumeration works without Input Monitoring, so the spec's "Waiting for permission" fallback isn't needed.
- 2026-11-30 (from the plan 0002 manual run): a real D100H over Bluetooth LE was detected. macOS shows it as **one** HID device whose primary usage is Keyboard `0x01/0x06`; Consumer `0x0C/0x01` is a secondary usage pair. This confirms the step 5 deviation: primary-usage matching would have missed it. It's counted once (criterion 6 ✅ in the logs; the menu still needs checking).
