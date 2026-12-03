---
status: accepted
date: 2026-11-30
---

# ADR 0001: Build with SwiftPM only

## Context

Ulanzi Mate is a native macOS app. The usual setup is an Xcode project, either committed directly or generated with a tool such as XcodeGen. That requires a full Xcode install to build, and it leaves `.pbxproj` files that agents and humans edit badly.

The main development machine has only the Xcode Command Line Tools. The app's needs are modest: a menu-bar UI, IOKit HID access, and no asset-heavy screens.

## Decision

- A single root `Package.swift` is the only build definition. Library targets hold the logic, and one executable target (`UlanziMate`) holds the app.
- `swift build` and `swift test` work with the Command Line Tools alone. Xcode is optional; it can open `Package.swift` directly for editing and debugging.
- `scripts/bundle-app.sh` turns the built executable into `Ulanzi Mate.app`. It copies `Bundle/Info.plist`, the icon and the entitlements, then signs the bundle: ad hoc for local builds, Developer ID for releases.
- No `.xcodeproj` and no project generator are used.

## Consequences

- Positive: one source of truth that's easy to review and to edit by script; lightweight CI; nothing generated to drift out of date.
- Negative: we maintain the bundling script ourselves (Info.plist, code signing, entitlements). Asset catalogs aren't compiled, so the icon ships as an `.icns` file. SwiftUI previews need Xcode.
- Revisit if the app needs features that SwiftPM can't build without Xcode, such as App Extensions, compiled asset catalogs, or a Mac App Store submission.
