/// An event decoded from the VibeKey's composite keyboard / mouse interface.
public enum VibeKeyCompositeEvent: Equatable, Sendable {
    /// K1, K2, K3 or the knob press went down or up.
    case key(VibeKeyControl, isDown: Bool)
    /// One knob detent: `.knobLeft` or `.knobRight`.
    case knobStep(VibeKeyControl)
    /// A keyboard usage the factory firmware isn't known to send. Passed through as is.
    case otherKey(usage: UInt8, modifiers: UInt8, isDown: Bool)
    /// A report with nothing known in it (consumer usage, pointer motion, pan…).
    case unhandled([UInt8])
}

/// Turns composite input reports into ``VibeKeyCompositeEvent``s.
///
/// See `docs/specs/devices/vibekey.md` › Composite keyboard / mouse / media
/// interface. Report bytes include the report ID: `03 mods 00 k1…k6` for the
/// keyboard, `02 buttons x y wheel pan` for the mouse. Modifier-only changes
/// (K1's leading ⌘) produce no event; they belong to the key that follows.
public struct VibeKeyCompositeDecoder: Sendable {
    /// A factory keystroke: HID keyboard usage plus HID modifier bits.
    public struct FactoryKey: Equatable, Sendable {
        public let usage: UInt8
        public let modifiers: UInt8
        public let control: VibeKeyControl
    }

    /// Factory keystrokes, from the captures.
    public static let factoryKeys: [FactoryKey] = [
        FactoryKey(usage: 0x0B, modifiers: 0x08, control: .key1), // ⌘H
        FactoryKey(usage: 0x28, modifiers: 0x00, control: .key2), // Return
        FactoryKey(usage: 0x29, modifiers: 0x00, control: .key3), // Escape
        FactoryKey(usage: 0x2A, modifiers: 0x00, control: .knobPress) // Backspace
    ]

    /// Keys currently down, with what they were decoded as on key-down.
    private var down: [UInt8: VibeKeyCompositeEvent] = [:]

    public init() {}

    public mutating func decode(_ bytes: [UInt8]) -> [VibeKeyCompositeEvent] {
        switch bytes.first {
        case 3 where bytes.count >= 3: keyboard(modifiers: bytes[1], usages: bytes.dropFirst(3))
        case 2 where bytes.count >= 5: mouse(bytes)
        default: [.unhandled(bytes)]
        }
    }

    private mutating func keyboard(modifiers: UInt8, usages: ArraySlice<UInt8>) -> [VibeKeyCompositeEvent] {
        let pressed = Set(usages.filter { $0 > 0x03 }) // 0 = none, 1–3 = error codes
        var events: [VibeKeyCompositeEvent] = []
        for usage in down.keys.sorted() where !pressed.contains(usage) {
            switch down.removeValue(forKey: usage) {
            case let .key(control, _): events.append(.key(control, isDown: false))
            case let .otherKey(usage, modifiers, _): events.append(.otherKey(usage: usage, modifiers: modifiers, isDown: false))
            default: break
            }
        }
        for usage in pressed.sorted() where down[usage] == nil {
            let event: VibeKeyCompositeEvent = if let factory = Self.factoryKeys.first(where: {
                $0.usage == usage && $0.modifiers == modifiers
            }) {
                .key(factory.control, isDown: true)
            } else {
                .otherKey(usage: usage, modifiers: modifiers, isDown: true)
            }
            down[usage] = event
            events.append(event)
        }
        return events
    }

    private func mouse(_ bytes: [UInt8]) -> [VibeKeyCompositeEvent] {
        let wheel = Int(Int8(bitPattern: bytes[4]))
        let pan = bytes.count > 5 ? bytes[5] : 0
        let isPlainWheel = bytes[1] == 0 && bytes[2] == 0 && bytes[3] == 0 && pan == 0
        guard isPlainWheel else { return [.unhandled(bytes)] }
        let step: VibeKeyControl = wheel < 0 ? .knobLeft : .knobRight
        return Array(repeating: .knobStep(step), count: abs(wheel))
    }
}
