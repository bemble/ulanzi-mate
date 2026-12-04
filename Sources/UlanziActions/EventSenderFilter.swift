import CoreGraphics
import Synchronization

/// Drops the events macOS creates from given HID event services, so a device
/// that can't be seized (the D100H, a keyboard) stops acting (ADR 0003).
@MainActor
public protocol EventSenderFilter: AnyObject {
    /// Drops key, modifier and system-defined (media, volume) events whose
    /// sender is one of `senders`; an empty set stops filtering. Returns false
    /// if filtering can't start (no Accessibility).
    @discardableResult
    func drop(senders: Set<UInt64>) -> Bool
}

/// The undocumented `CGEvent` field holding the registry ID of the HID event
/// service that sent the event (d100h.md › Silencing the device's own actions).
private let senderField = CGEventField(rawValue: 87)

/// ``EventSenderFilter`` backed by a `CGEventTap` at the HID level.
@MainActor
public final class CGEventSenderFilter: EventSenderFilter {
    private let state = SenderFilterState()
    private var source: CFRunLoopSource?

    public init() {}

    public func drop(senders: Set<UInt64>) -> Bool {
        state.senders.withLock { $0 = senders }
        guard !senders.isEmpty else {
            stop()
            return true
        }
        return state.tap != nil || start()
    }

    private func start() -> Bool {
        guard senderField != nil else { return false }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue) | (1 << 14) // NX_SYSDEFINED: media and volume keys
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: senderFilterCallback,
            userInfo: Unmanaged.passUnretained(state).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        state.tap = tap
        self.source = source
        return true
    }

    private func stop() {
        if let tap = state.tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        state.tap = nil
        source = nil
    }
}

/// Shared with the tap callback, which runs on the main run loop.
private final class SenderFilterState: Sendable {
    let senders = Mutex<Set<UInt64>>([])
    nonisolated(unsafe) var tap: CFMachPort?
}

private func senderFilterCallback(
    proxy _: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon, let senderField else { return Unmanaged.passUnretained(event) }
    let state = Unmanaged<SenderFilterState>.fromOpaque(refcon).takeUnretainedValue()
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = state.tap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }
    let sender = UInt64(bitPattern: event.getIntegerValueField(senderField))
    return state.senders.withLock { $0.contains(sender) } ? nil : Unmanaged.passUnretained(event)
}
