import UlanziTransport

/// The Ulanzi device models Ulanzi Mate supports.
///
/// Identities come from the device specs in `docs/specs/devices/`.
public enum DeviceModel: String, CaseIterable, Sendable, Identifiable {
    case vibeKey
    case d100h

    public var id: String {
        rawValue
    }

    /// Name shown to the user.
    public var displayName: String {
        switch self {
        case .vibeKey: "VibeKey"
        case .d100h: "D100H"
        }
    }

    /// The HID interface used to detect the device. Exactly one interface per
    /// physical unit is matched, so each unit is counted once.
    public var hidMatch: HIDMatch {
        switch self {
        case .vibeKey:
            // VibeKey dongle, vendor command interface (docs/specs/devices/vibekey.md).
            HIDMatch(vendorID: 0xFFF1, productID: 0x00DD, usagePage: 0xFFFC, usage: 0x0001)
        case .d100h:
            // D100H over Bluetooth, Consumer Control interface (docs/specs/devices/d100h.md).
            HIDMatch(vendorID: 0xFFF1, productID: 0x0082, usagePage: 0x000C, usage: 0x0001)
        }
    }

    /// The VibeKey's composite keyboard / mouse interface, which carries its
    /// factory keystrokes and scrolling. Opened only to override controls (ADR 0002).
    public static let vibeKeyInputMatch = HIDMatch(vendorID: 0xFFF1, productID: 0x00DD, usagePage: 0x000C, usage: 0x0001)

    /// The model whose detection interface is `match`, if any.
    public init?(match: HIDMatch) {
        guard let model = Self.allCases.first(where: { $0.hidMatch == match }) else { return nil }
        self = model
    }
}
