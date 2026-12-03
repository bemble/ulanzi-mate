# AGENT.md

Guidance for AI coding agents (and humans who want the short version) working on **Ulanzi Mate**.

## Project

Ulanzi Mate is a native macOS companion app for Ulanzi hardware controllers. It replaces the vendor software with a lightweight, Mac-first app.

Supported devices (current scope):

| Device | Link | Host command channel | Spec |
| --- | --- | --- | --- |
| Ulanzi VibeKey (AU05) | 2.4 GHz USB dongle | Yes: TEA-encrypted vendor HID reports | [docs/specs/devices/vibekey.md](docs/specs/devices/vibekey.md) |
| Ulanzi D100H | Bluetooth LE | None known: standard HID codes, remapped on the Mac | [docs/specs/devices/d100h.md](docs/specs/devices/d100h.md) |

Adding a device is a spec-first change (see [Workflow](#workflow)).

Non-negotiables:

- **Native macOS.** Swift + SwiftUI (AppKit only where SwiftUI falls short). No Electron, no web views for core UI.
- **Installable with Homebrew.** `brew install --cask ulanzi-mate` must always work for the latest release.
- **Signed.** Every release is signed with the self-signed "Ulanzi Mate" identity (no paid Apple account, so not notarized). Keep that identity: macOS ties the user's permissions to it.
- **Local-first.** No account, no telemetry without explicit opt-in.
- **Never break the device's defaults.** A control the user hasn't mapped keeps its factory behaviour (for example, the D100H dial stays a volume knob). Quitting the app returns every device to its factory state.
- **Battery-friendly.** No device traffic while the device or the Mac is idle or asleep. Continuous polling drains wireless devices overnight.

## Documentation model: specs for humans, plans for agents

This repo separates *what/why* from *how*:

| Kind  | Location        | Audience | Purpose |
| ----- | --------------- | -------- | ------- |
| Spec  | `docs/specs/`   | Humans   | What we're building and why: user-facing behavior, device protocol facts, constraints, acceptance criteria. Readable without opening code. |
| Plan  | `docs/plans/`   | Agents   | How to build a spec: ordered, small, verifiable steps with exact files, commands, and done-checks. |
| ADR   | `docs/adr/`     | Both     | Architecture decisions that are expensive to reverse (one decision per file, never rewritten — superseded instead). |

### README (`README.md`)

The README is the front door for users, not documentation for contributors or agents. Keep it **short and human-readable**:

- Contains only: a one-line pitch, supported devices, install (`brew install --cask ulanzi-mate`), first-run permissions, a screenshot, and links to `docs/` and the license.
- Aim for **under about 100 lines**. If a section grows past a few paragraphs, move it to `docs/` and link to it.
- Plain language for a non-developer Mac user. No protocol details, architecture, internal APIs or agent instructions; those belong in specs, ADRs or this file.
- When you edit the README, make the smallest change that keeps it accurate, and don't let it grow without need. Reword or remove outdated content rather than appending to it.

### Specs (`docs/specs/NNNN-short-title.md`)

Written in plain prose for a product/engineering reader. Required sections:

1. **Summary** — one paragraph.
2. **Motivation** — the user problem.
3. **Behavior** — what the user sees and does. Screens, states, edge cases.
4. **Out of scope**
5. **Acceptance criteria** — testable bullet list.
6. **Open questions**

Device specs (`docs/specs/devices/<device>.md`) are the **source of truth for device protocols**. They additionally document USB/HID identifiers, capabilities (keys, dials, LEDs…), wire formats, session lifecycle, test vectors, and the upstream sources they were derived from. Label every protocol fact:

- **confirmed**: verified by us on our own hardware;
- **upstream**: taken from a cited source that exercised it on hardware, not yet re-verified by us;
- **assumed**: inferred or unclear; verify before relying on it.

Promote facts to **confirmed** as hardware tests land.

Status lives in front matter: `status: draft | accepted | implemented | superseded`.

### Plans (`docs/plans/NNNN-short-title.md`)

A plan implements exactly one accepted spec and shares its number. Written to be executed by an agent with no prior context:

```markdown
---
spec: docs/specs/0003-dial-brightness.md
status: todo | in-progress | done | abandoned
---

## Context
Links to relevant files, ADRs, and prior plans. Key constraints.

## Steps
- [ ] 1. <imperative action> — files: `Sources/...` — verify: `make test`
- [ ] 2. ...

## Done when
Mirrors the spec's acceptance criteria, each mapped to a test or manual check.

## Notes
Discoveries made during execution (append-only).
```

Rules for plans:

- Steps are small enough to land in one commit and leave the build green.
- Every step has a verification command or check.
- Tick boxes as you go and append to **Notes** when reality differs from the plan. The plan is the hand-off log for the next agent.
- If the spec turns out to be wrong or incomplete, stop and flag it — do not silently change behavior. Specs are edited by humans (or by agents only on explicit request).

## Workflow

1. **Spec** — a human writes or approves `docs/specs/NNNN-*.md` (`status: accepted`).
2. **Plan** — an agent drafts `docs/plans/NNNN-*.md`; a human reviews it.
3. **Implement** — the agent executes the plan step by step on a feature branch, one commit per step where practical.
4. **Verify** — `make check` passes; acceptance criteria are covered by tests or a documented manual check.
5. **Close** — plan `status: done`, spec `status: implemented`, `CHANGELOG.md` updated under `Unreleased`.

Small fixes (typos, obvious bugs, dependency bumps) don't need a spec or plan — a clear commit message is enough.

## Architecture

```
ulanzi-mate/
├── Package.swift            # single SwiftPM package: the only build definition (see ADR 0001)
├── Sources/
│   ├── UlanziTransport/     # IOKit HID (IOHIDManager) for USB dongles and Bluetooth HID alike: match, read, write, seize
│   ├── UlanziProtocol/      # Per-device message encoding/decoding (pure, no I/O)
│   ├── UlanziDevices/       # Device models: VibeKey, D100H; capability descriptions
│   ├── UlanziActions/       # Bindings: input event → action (shortcuts, apps, media…)
│   └── UlanziMate/          # Executable: the app (SwiftUI menu bar + settings window). Thin.
├── Tests/
│   └── <Target>Tests/       # one test target per library target
├── Bundle/                  # Info.plist, entitlements, app icon: inputs to the .app bundle
├── docs/
│   ├── specs/  plans/  adr/
├── scripts/                 # bundle the .app, sign, release, print the cask
├── Makefile
└── CHANGELOG.md
```

`UlanziKit` in this document means the four library targets together (`UlanziTransport`, `UlanziProtocol`, `UlanziDevices`, `UlanziActions`).

Principles:

- **Where protocol knowledge lives:**
  - `docs/specs/devices/<device>.md`: the human-readable reference (source of truth).
  - `UlanziProtocol/<Device>/`: wire format only (framing, encryption, encode and decode). Bytes in, typed messages out.
  - `UlanziDevices/<Device>/`: behaviour (capabilities, session lifecycle such as heartbeats and power saving, device state).
  - `Tests/UlanziProtocolTests/Fixtures/<device>/`: captured bytes and the test vectors from the spec.

  If the code and the spec disagree, fix the spec first, then the code.
- **Protocol code is pure.** `UlanziProtocol` takes bytes and returns typed values (and vice versa). It never touches IOKit, so it is fully unit-testable with captured fixtures.
- **Transport is behind a protocol** (`DeviceTransport`) so tests and previews use a fake device.
- **One device = one module surface.** Device-specific logic lives in `UlanziDevices/<Device>/`; shared code never branches on device model.
- **Two device integration styles; support both.**
  - *Vendor channel* (VibeKey): the app sends commands and reads state over a private HID interface.
  - *Standard-HID remapping* (D100H): the device only sends fixed keyboard and media codes. The app reads them, stops macOS from acting on them, and runs the user's action instead.

  Both feed the same input-event stream into `UlanziActions`.
- **Capability-driven.** Each device declares what it can do (controls, LEDs, battery, settings). The UI and the action system adapt to those declarations and never hard-code a device. Features a device lacks are hidden, not greyed out.
- **Device sessions own their lifecycle.** Heartbeats, polling and power saving live in the device session. Sessions react to macOS sleep and wake (`NSWorkspace` notifications) and to the device's own standby notices, and stop all timers when idle.
- **Matching:** both current devices share vendor ID `0xFFF1` (a generic chipset ID). Always match on vendor ID + product ID + usage page, never on vendor ID alone.
- **App target stays thin.** UI and wiring only; logic belongs in `UlanziKit`.
- **Concurrency:** Swift 6 strict concurrency. Device I/O runs on a dedicated actor; UI state is `@MainActor`.

## Tooling

| Concern        | Choice |
| -------------- | ------ |
| Language       | Swift 6 (strict concurrency on) |
| UI             | SwiftUI, AppKit interop when needed |
| Min macOS      | 15 (Sequoia) |
| Build          | **SwiftPM only** (`Package.swift`), buildable with the Xcode Command Line Tools; Xcode is optional. No `.xcodeproj` is committed. `scripts/bundle-app.sh` assembles `Ulanzi Mate.app` from the built executable and `Bundle/`. See [ADR 0001](docs/adr/0001-swiftpm-only-build.md). |
| Tests          | Swift Testing (`import Testing`) |
| Format / lint  | SwiftFormat + SwiftLint (configs at repo root) |
| CI             | GitHub Actions on macOS runners |
| Distribution   | GitHub Releases (signed `.zip`) + Homebrew cask in `bemble/homebrew-tap` |
| Runtime        | Hardened Runtime, **not** App Sandbox (exclusive HID access and event interception don't work under the sandbox); not distributed through the Mac App Store |
| Permissions    | **Input Monitoring** (to read HID devices) is required. **Accessibility** is needed only for actions that send keystrokes or mouse events, and is requested the first time such an action is configured. |

## Commands

Always use the Makefile targets; they are what CI runs.

```sh
make bootstrap   # install tools (swiftformat, swiftlint) via Homebrew
make build       # debug build (swift build)
make test        # run all tests (swift test)
make app         # build and assemble a runnable "Ulanzi Mate.app" in .build/
make run         # build the .app and launch it
make lint        # swiftformat --lint + swiftlint
make format      # apply swiftformat
make check       # lint + build + test — must pass before every commit
make release VERSION=1.x     # universal build, sign, zip (CI does this on publish)
```

Developer tools (never bundled into the app):

```sh
swift run ulanzi-probe observe [seconds]   # print what the VibeKey sends; sends nothing
swift run ulanzi-probe query               # send status queries only (no online mode)
swift run ulanzi-probe online [seconds]    # online mode + heartbeat; returns to offline on exit
```

The terminal running the probe needs Input Monitoring.

Hardware-dependent tests are tagged `.hardware` and skipped by default; run with `make test-hardware` when a device is attached.

## Coding standards

- Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
- Prefer value types and `async/await`; no Combine for new code, no completion-handler APIs.
- No force unwraps (`!`) or `try!` outside tests.
- Public API in `UlanziKit` gets doc comments.
- No new third-party dependency without an ADR. Prefer Apple frameworks.
- Log with `os.Logger` (subsystem `app.ulanzimate`, category per module). Never log raw user data.
- Every protocol change ships with a byte-fixture test in `Tests/UlanziProtocolTests/Fixtures/`.

## Git & releases

- Branch from `main`: `feat/…`, `fix/…`, `docs/…`, `chore/…`.
- [Conventional Commits](https://www.conventionalcommits.org/): `feat(d100h): support dial press`, `fix(transport): reconnect after sleep`. Reference the spec/plan number in the body when relevant.
- PRs: one plan (or one small fix) per PR; link the spec and plan; `make check` green.
- Versions are `1.x`: each release bumps `x` (`1.0`, `1.1`, …), set in `CFBundleShortVersionString`. No semantic versioning. Changes follow [Keep a Changelog](https://keepachangelog.com/).
- Release: every push to `main` refreshes a draft release (`.github/workflows/draft-release.yml`) with the next version and notes grouped from the commit types (`scripts/release-notes.sh`), so commit subjects are the release notes. A maintainer clicks *Publish release*: that creates the `v1.x` tag, and `.github/workflows/release.yml` builds, signs, attaches the zip, then writes the cask in `bemble/homebrew-tap` (`Casks/ulanzi-mate.rb`) with the new version and SHA-256 (skipped for a prerelease).
- Secrets (`SIGNING_P12_BASE64`, `SIGNING_P12_PASSWORD`, `TAP_DEPLOY_KEY`) live only in CI secrets. Never commit them, never print them in logs.

## Rules for agents

- **Read before you write:** the relevant spec, its plan, and any ADRs it links.
- **Stay inside the plan.** If you need to deviate, record why in the plan's Notes; if the deviation changes user-visible behavior, stop and ask.
- **Don't invent device facts.** Only build on what the device spec says. If you need a fact that isn't there, add it as *assumed* and flag it for hardware verification. Behaviour that rests on *assumed* facts needs a hardware check before release.
- **Be careful with real hardware.** Only send commands documented in the device spec. Exploratory or *assumed* commands (reboot, unknown modes, timeouts) go behind a debug-only flag and are never sent automatically. Treat everything a device sends as untrusted: validate lengths and bounds, and never crash on a malformed report.
- **Credit sources.** Protocol knowledge from third-party projects is cited in the spec's *Source* section (repo, commit, license). Copied code keeps its license header.
- **Keep the build green** after every step; run `make check` before declaring anything done.
- **Never** hand-edit generated files, commit an `.xcodeproj` or other build output, commit secrets, disable lint rules inline without a comment explaining why, or push to `main`.
- Report honestly: if a test was skipped, a check failed, or something couldn't be verified on hardware, say so.
