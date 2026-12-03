import CoreGraphics
import Foundation
import UlanziActions

/// While a shortcut is being recorded, takes the next keystroke system-wide,
/// before any app or global shortcut sees it, so recording a shortcut never
/// triggers it. Needs Accessibility (an event tap that can drop events).
///
/// A modifier pressed and released alone (Caps Lock, right ⌘…) is recorded
/// as a shortcut of its own. Modifier changes are swallowed while recording,
/// so apps listening for them (dictation tools) don't react. The tap removes
/// itself once the recorded key is released (or after a few seconds).
@MainActor
final class KeyCapture {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var handler: ((Shortcut?) -> Void)?
    /// The recorded key, whose repeats and key-up are still swallowed.
    private var capturedKey: Int64?
    /// A modifier held alone so far: recorded if released before any key.
    private var pendingModifier: ModifierKey?
    private var safetyStop: Task<Void, Never>?

    /// Starts waiting for a keystroke. Returns false if the tap can't be created
    /// (no Accessibility); the caller then records inside its own window.
    func start(_ handler: @escaping (Shortcut?) -> Void) -> Bool {
        stop()
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: keyCaptureCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        self.handler = handler
        return true
    }

    /// Stops waiting, unless a key was already recorded (its key-up is still to swallow).
    func cancel() {
        if handler != nil {
            stop()
        }
    }

    private func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        safetyStop?.cancel()
        tap = nil
        source = nil
        handler = nil
        capturedKey = nil
        pendingModifier = nil
        safetyStop = nil
    }

    /// While recording, swallows every modifier change and records a modifier
    /// released alone. Returns true to swallow the event.
    private func handleModifier(keyCode: Int64, flags: CGEventFlags) -> Bool {
        guard let handler else { return false }
        guard let key = ModifierKey(keyCode: UInt16(truncatingIfNeeded: keyCode)) else { return true }
        if key == .capsLock {
            // Caps Lock reports a change per press, not a press and a release.
            stop()
            handler(Shortcut(keyCode: key.rawValue))
        } else if key.isDown(in: flags) {
            pendingModifier = key
        } else if pendingModifier == key {
            stop()
            handler(Shortcut(keyCode: key.rawValue))
        }
        return true
    }

    /// Returns true to swallow the event.
    fileprivate func handle(type: CGEventType, keyCode: Int64, flags: CGEventFlags) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        case .flagsChanged:
            return handleModifier(keyCode: keyCode, flags: flags)
        case .keyDown:
            if let handler {
                pendingModifier = nil
                self.handler = nil
                capturedKey = keyCode
                // Never keep the tap for long once a key is recorded.
                safetyStop = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    self?.stop()
                }
                let shortcut = KeyNames.shortcut(keyCode: UInt16(keyCode), flags: flags)
                handler(shortcut.keyCode == 53 && shortcut.modifiers.isEmpty ? nil : shortcut) // Escape alone cancels
                return true
            }
            if keyCode == capturedKey {
                return true // auto-repeat of the recorded key
            }
            stop()
            return false
        case .keyUp:
            if handler == nil, keyCode == capturedKey {
                stop()
                return true
            }
            return false // e.g. a key held before recording started
        default:
            return false
        }
    }
}

private func keyCaptureCallback(
    proxy _: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags
    let address = UInt(bitPattern: refcon)
    // The tap's run loop source is on the main run loop.
    let swallow = MainActor.assumeIsolated {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return false }
        return Unmanaged<KeyCapture>.fromOpaque(pointer).takeUnretainedValue().handle(type: type, keyCode: keyCode, flags: flags)
    }
    return swallow ? nil : Unmanaged.passUnretained(event)
}
