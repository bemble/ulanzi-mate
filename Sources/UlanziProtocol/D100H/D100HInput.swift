/// A D100H control (docs/specs/devices/d100h.md › Physical layout).
public enum D100HControl: CaseIterable, Sendable {
    case topLeft, topMiddle, topRight
    case leftTop, leftBottom, rightTop, rightBottom
    case dialPress, dialLeft, dialRight
}

/// An event decoded from the D100H's input reports.
public enum D100HEvent: Equatable, Sendable {
    /// A key or the dial press went down or up.
    case key(D100HControl, isDown: Bool)
    /// One dial detent: `.dialLeft` or `.dialRight`.
    case dialStep(D100HControl)
    /// A keyboard usage the factory firmware isn't known to send. Passed through as is.
    case otherKey(usage: UInt8, modifiers: UInt8, isDown: Bool)
    /// A report with nothing known in it (another consumer usage, an unknown report).
    case unhandled([UInt8])
}

/// Turns D100H input reports into ``D100HEvent``s.
///
/// See `docs/specs/devices/d100h.md` › Input on macOS. Report bytes include the
/// report ID: `01 mods 00 k1…k6` for the keyboard, `02 usage-LE16` for Consumer
/// Control (usage 0 = released). Modifier-only changes (the editing keys'
/// leading ⌘) produce no event; they belong to the key that follows.
public struct D100HDecoder: Sendable {
    /// A factory keystroke: HID keyboard usage plus HID modifier bits.
    public struct FactoryKey: Equatable, Sendable {
        public let usage: UInt8
        public let modifiers: UInt8
        public let control: D100HControl
    }

    /// The editing keys, from the macOS captures (left ⌘ = 0x08, left ⇧ = 0x02).
    public static let factoryKeys: [FactoryKey] = [
        FactoryKey(usage: 0x19, modifiers: 0x08, control: .leftTop), // ⌘V
        FactoryKey(usage: 0x06, modifiers: 0x08, control: .leftBottom), // ⌘C
        FactoryKey(usage: 0x1D, modifiers: 0x0A, control: .rightTop), // ⌘⇧Z
        FactoryKey(usage: 0x1D, modifiers: 0x08, control: .rightBottom) // ⌘Z
    ]

    /// Consumer usages of the factory layout.
    public static let consumerUsages: [UInt16: D100HControl] = [
        0xB6: .topLeft, // Previous track
        0xCD: .topMiddle, // Play/Pause
        0xB5: .topRight, // Next track
        0xE2: .dialPress, // Mute
        0xEA: .dialLeft, // Volume down
        0xE9: .dialRight // Volume up
    ]

    /// Keyboard keys currently down, with what they were decoded as on key-down.
    private var keysDown: [UInt8: D100HEvent] = [:]
    /// The consumer usage currently down, if any.
    private var consumerDown: UInt16?

    public init() {}

    public mutating func decode(_ bytes: [UInt8]) -> [D100HEvent] {
        switch bytes.first {
        case 1 where bytes.count >= 3: keyboard(modifiers: bytes[1], usages: bytes.dropFirst(3))
        case 2 where bytes.count >= 3: consumer(UInt16(bytes[1]) | UInt16(bytes[2]) << 8, bytes: bytes)
        default: [.unhandled(bytes)]
        }
    }

    private mutating func keyboard(modifiers: UInt8, usages: ArraySlice<UInt8>) -> [D100HEvent] {
        let pressed = Set(usages.filter { $0 > 0x03 }) // 0 = none, 1–3 = error codes
        var events: [D100HEvent] = []
        for usage in keysDown.keys.sorted() where !pressed.contains(usage) {
            switch keysDown.removeValue(forKey: usage) {
            case let .key(control, _): events.append(.key(control, isDown: false))
            case let .otherKey(usage, modifiers, _): events.append(.otherKey(usage: usage, modifiers: modifiers, isDown: false))
            default: break
            }
        }
        for usage in pressed.sorted() where keysDown[usage] == nil {
            let event: D100HEvent = if let factory = Self.factoryKeys.first(where: {
                $0.usage == usage && $0.modifiers == modifiers
            }) {
                .key(factory.control, isDown: true)
            } else {
                .otherKey(usage: usage, modifiers: modifiers, isDown: true)
            }
            keysDown[usage] = event
            events.append(event)
        }
        return events
    }

    private mutating func consumer(_ usage: UInt16, bytes: [UInt8]) -> [D100HEvent] {
        guard usage != consumerDown else { return [] }
        var events: [D100HEvent] = []
        // Release whatever was down: a key's up; nothing for a dial step.
        if let previous = consumerDown.flatMap({ Self.consumerUsages[$0] }), !Self.isStep(previous) {
            events.append(.key(previous, isDown: false))
        }
        consumerDown = usage == 0 ? nil : usage
        guard usage != 0 else { return events }
        switch Self.consumerUsages[usage] {
        case let control? where Self.isStep(control): events.append(.dialStep(control))
        case let control?: events.append(.key(control, isDown: true))
        case nil: events.append(.unhandled(bytes))
        }
        return events
    }

    private static func isStep(_ control: D100HControl) -> Bool {
        control == .dialLeft || control == .dialRight
    }
}
