import ApplicationServices
import CoreGraphics
import Foundation
import Synchronization

/// Posts synthetic keyboard and scroll events to macOS.
public protocol EventPoster: Sendable {
    func post(_ event: SyntheticEvent)
}

/// ``EventPoster`` backed by `CGEvent`. Needs the Accessibility permission;
/// without it macOS silently drops the events.
public struct CGEventPoster: EventPoster {
    public init() {}

    public func post(_ event: SyntheticEvent) {
        let source = CGEventSource(stateID: .hidSystemState)
        switch event {
        case let .key(keyCode, modifiers, isDown):
            if ModifierKey(keyCode: keyCode) == .capsLock {
                // Apps such as Claude follow the Caps Lock state, which a synthetic
                // event doesn't change: toggle the real state on press.
                if isDown {
                    CapsLock.toggle()
                }
                return
            }
            guard let cgEvent = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else { return }
            if let modifierKey = ModifierKey(keyCode: keyCode) {
                // A modifier alone (Caps Lock, right ⌘…) is a modifier change, not a key press.
                cgEvent.type = .flagsChanged
                cgEvent.flags = modifierKey.flags(isDown: isDown, base: Self.flags(modifiers))
            } else {
                cgEvent.flags = Self.flags(modifiers)
            }
            cgEvent.post(tap: .cghidEventTap)
        case let .scroll(lines):
            // Posted events skip the system's scroll-direction inversion, so apply it
            // here to match what the device's own wheel does (ADR 0002).
            let value = Int32(Self.isNaturalScrolling ? -lines : lines)
            guard let cgEvent = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: value, wheel2: 0, wheel3: 0)
            else { return }
            cgEvent.post(tap: .cghidEventTap)
        case let .scrollHorizontally(lines):
            let value = Int32(Self.isNaturalScrolling ? -lines : lines)
            guard let cgEvent = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2, wheel1: 0, wheel2: value, wheel3: 0)
            else { return }
            cgEvent.post(tap: .cghidEventTap)
        case let .function(function):
            SystemFunctionPerformer.perform(function)
        }
    }

    static func flags(_ modifiers: Modifiers) -> CGEventFlags {
        var flags: CGEventFlags = []
        if modifiers.contains(.command) {
            flags.insert(.maskCommand)
        }
        if modifiers.contains(.option) {
            flags.insert(.maskAlternate)
        }
        if modifiers.contains(.control) {
            flags.insert(.maskControl)
        }
        if modifiers.contains(.shift) {
            flags.insert(.maskShift)
        }
        if modifiers.contains(.function) {
            flags.insert(.maskSecondaryFn)
        }
        return flags
    }

    /// The "Natural scrolling" setting (on by default).
    private static var isNaturalScrolling: Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["com.apple.swipescrolldirection"] as? Bool ?? true
    }
}

/// Records posted events, for tests.
public final class RecordingEventPoster: EventPoster {
    private let events = Mutex<[SyntheticEvent]>([])

    public init() {}

    public var posted: [SyntheticEvent] {
        events.withLock { $0 }
    }

    public func post(_ event: SyntheticEvent) {
        events.withLock { $0.append(event) }
    }
}

/// The macOS Accessibility permission, needed to post events.
public protocol AccessibilityPermission: Sendable {
    var isGranted: Bool { get }
    /// Shows the macOS prompt (it opens System Settings) if not granted.
    func request()
}

public struct SystemAccessibilityPermission: AccessibilityPermission {
    public init() {}

    public var isGranted: Bool {
        AXIsProcessTrusted()
    }

    public func request() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

/// An ``AccessibilityPermission`` set by hand, for tests.
public final class FakeAccessibilityPermission: AccessibilityPermission {
    private let state: Mutex<(granted: Bool, requests: Int)>

    public init(granted: Bool) {
        state = Mutex((granted, 0))
    }

    public var isGranted: Bool {
        get { state.withLock { $0.granted } }
        set { state.withLock { $0.granted = newValue } }
    }

    public var requestCount: Int {
        state.withLock { $0.requests }
    }

    public func request() {
        state.withLock { $0.requests += 1 }
    }
}
