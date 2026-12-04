/// A device whose controls can be mapped.
public enum MappedDevice: String, CaseIterable, Sendable {
    case vibeKey
    case d100h
}

/// A customizable trigger: VibeKey (spec 0004 › Triggers) or D100H (spec 0008 › Triggers).
/// Raw values are the keys of the mappings file: never rename them.
public enum Trigger: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case key1Press, key1LongPress
    case key2Press, key2LongPress
    case key3Press, key3LongPress
    case knobPress, knobLongPress
    case knobLeft, knobRight

    case d100hTopLeftPress, d100hTopLeftLongPress
    case d100hTopMiddlePress, d100hTopMiddleLongPress
    case d100hTopRightPress, d100hTopRightLongPress
    case d100hLeftTopPress, d100hLeftTopLongPress
    case d100hLeftBottomPress, d100hLeftBottomLongPress
    case d100hRightTopPress, d100hRightTopLongPress
    case d100hRightBottomPress, d100hRightBottomLongPress
    case d100hDialPress
    case d100hDialLeft, d100hDialRight

    public var device: MappedDevice {
        rawValue.hasPrefix("d100h") ? .d100h : .vibeKey
    }

    /// The device's triggers, in display order.
    public static func all(for device: MappedDevice) -> [Self] {
        allCases.filter { $0.device == device }
    }

    public var title: String {
        switch self {
        case .key1Press: "K1 (mic icon)"
        case .key1LongPress: "K1 long press"
        case .key2Press: "K2 (check icon)"
        case .key2LongPress: "K2 long press"
        case .key3Press: "K3 (cross icon)"
        case .key3LongPress: "K3 long press"
        case .knobPress: "Knob press"
        case .knobLongPress: "Knob long press"
        case .knobLeft: "Knob left (per step)"
        case .knobRight: "Knob right (per step)"
        case .d100hTopLeftPress: "Top left (Previous)"
        case .d100hTopLeftLongPress: "Top left long press"
        case .d100hTopMiddlePress: "Top middle (Play/Pause)"
        case .d100hTopMiddleLongPress: "Top middle long press"
        case .d100hTopRightPress: "Top right (Next)"
        case .d100hTopRightLongPress: "Top right long press"
        case .d100hLeftTopPress: "Left top (Paste)"
        case .d100hLeftTopLongPress: "Left top long press"
        case .d100hLeftBottomPress: "Left bottom (Copy)"
        case .d100hLeftBottomLongPress: "Left bottom long press"
        case .d100hRightTopPress: "Right top (Redo)"
        case .d100hRightTopLongPress: "Right top long press"
        case .d100hRightBottomPress: "Right bottom (Undo)"
        case .d100hRightBottomLongPress: "Right bottom long press"
        case .d100hDialPress: "Dial press (Mute)"
        case .d100hDialLeft: "Dial left (per step)"
        case .d100hDialRight: "Dial right (per step)"
        }
    }

    public var isLongPress: Bool {
        switch self {
        case .key1LongPress, .key2LongPress, .key3LongPress, .knobLongPress,
             .d100hTopLeftLongPress, .d100hTopMiddleLongPress, .d100hTopRightLongPress,
             .d100hLeftTopLongPress, .d100hLeftBottomLongPress, .d100hRightTopLongPress, .d100hRightBottomLongPress: true
        default: false
        }
    }
}

/// Modifier keys of a ``Shortcut``.
public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let control = Self(rawValue: 1 << 0)
    public static let option = Self(rawValue: 1 << 1)
    public static let shift = Self(rawValue: 1 << 2)
    public static let command = Self(rawValue: 1 << 3)
    public static let function = Self(rawValue: 1 << 4)

    /// In the order macOS displays them.
    public var symbols: String {
        [(Self.function, "fn "), (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .filter { contains($0.0) }
            .map(\.1)
            .joined()
    }
}

/// One key with modifiers, identified by its macOS virtual key code
/// (a physical position, like `kVK_ANSI_S`), pressed and released at once.
public struct Shortcut: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// What a trigger does.
public enum Behavior: Hashable, Sendable {
    case factory
    case shortcut(Shortcut)
    /// A system action from the shared catalog (spec 0005).
    case function(SystemFunction)
    case disabled
}

/// The behaviors one profile sets. A trigger missing from `behaviors` means
/// Factory in the global profile, and "use global" in an app profile.
public struct Profile: Codable, Hashable, Sendable {
    public var behaviors: [Trigger: Behavior]

    public init(behaviors: [Trigger: Behavior] = [:]) {
        self.behaviors = behaviors
    }
}

/// An app-specific profile.
public struct AppProfile: Codable, Hashable, Sendable {
    /// Display name, remembered so it shows even when the app isn't installed.
    public var name: String
    public var profile: Profile

    public init(name: String, profile: Profile = Profile()) {
        self.name = name
        self.profile = profile
    }
}

/// All mappings of one device: global, plus one profile per bundle ID.
public struct MappingSet: Codable, Hashable, Sendable {
    public var global: Profile
    public var apps: [String: AppProfile]

    public init(global: Profile = Profile(), apps: [String: AppProfile] = [:]) {
        self.global = global
        self.apps = apps
    }

    /// Resolution: frontmost app's profile → global profile → factory.
    public func resolve(_ trigger: Trigger, frontmostBundleID: String?) -> Behavior {
        if let frontmostBundleID, let behavior = apps[frontmostBundleID]?.profile.behaviors[trigger] {
            return behavior
        }
        return global.behaviors[trigger] ?? .factory
    }

    /// Whether any trigger, in any profile, can resolve to something other than
    /// Factory. While false, the app must leave the device alone (ADR 0002).
    public var hasOverrides: Bool {
        ([global] + apps.values.map(\.profile)).contains { profile in
            profile.behaviors.values.contains { $0 != .factory }
        }
    }
}

// MARK: - Codable

extension Behavior: Codable {
    private enum Kind: String, Codable {
        case factory, shortcut, function, disabled
    }

    private enum CodingKeys: String, CodingKey {
        case type, shortcut, function
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .factory: self = .factory
        case .disabled: self = .disabled
        case .shortcut: self = try .shortcut(container.decode(Shortcut.self, forKey: .shortcut))
        case .function:
            // A function from a newer version falls back to Factory (spec 0005 › Compatibility).
            let name = try container.decode(String.self, forKey: .function)
            self = SystemFunction(rawValue: name).map(Behavior.function) ?? .factory
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .factory:
            try container.encode(Kind.factory, forKey: .type)
        case .disabled:
            try container.encode(Kind.disabled, forKey: .type)
        case let .shortcut(shortcut):
            try container.encode(Kind.shortcut, forKey: .type)
            try container.encode(shortcut, forKey: .shortcut)
        case let .function(function):
            try container.encode(Kind.function, forKey: .type)
            try container.encode(function, forKey: .function)
        }
    }
}
