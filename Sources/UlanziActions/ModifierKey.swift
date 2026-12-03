import CoreGraphics

/// A modifier key used on its own as a shortcut (Caps Lock, right ⌘…).
/// macOS reports these as modifier changes, not key presses, with a
/// device-specific bit telling left from right (IOKit `NX_DEVICE*KEYMASK`).
public enum ModifierKey: UInt16, CaseIterable, Sendable {
    case leftCommand = 55
    case rightCommand = 54
    case leftShift = 56
    case rightShift = 60
    case leftOption = 58
    case rightOption = 61
    case leftControl = 59
    case rightControl = 62
    case capsLock = 57
    case function = 63

    public init?(keyCode: UInt16) {
        self.init(rawValue: keyCode)
    }

    /// The device-independent flag this key sets.
    public var flag: CGEventFlags {
        switch self {
        case .leftCommand, .rightCommand: .maskCommand
        case .leftShift, .rightShift: .maskShift
        case .leftOption, .rightOption: .maskAlternate
        case .leftControl, .rightControl: .maskControl
        case .capsLock: .maskAlphaShift
        case .function: .maskSecondaryFn
        }
    }

    /// The device-specific bit for this side of the keyboard, if any.
    public var sideMask: UInt64 {
        switch self {
        case .leftControl: 0x0001
        case .leftShift: 0x0002
        case .rightShift: 0x0004
        case .leftCommand: 0x0008
        case .rightCommand: 0x0010
        case .leftOption: 0x0020
        case .rightOption: 0x0040
        case .rightControl: 0x2000
        case .capsLock, .function: 0
        }
    }

    /// Whether `flags` (from a modifier change of this key) mean it went down.
    public func isDown(in flags: CGEventFlags) -> Bool {
        sideMask == 0 ? flags.contains(flag) : flags.rawValue & sideMask != 0
    }

    /// Flags for a synthetic press or release of this key on top of `base`.
    public func flags(isDown: Bool, base: CGEventFlags) -> CGEventFlags {
        guard isDown else { return base }
        return CGEventFlags(rawValue: base.union(flag).rawValue | sideMask)
    }
}
