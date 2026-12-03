import Foundation
import UlanziDevices
import UlanziProtocol

/// The VibeKey's own settings as last reported by the device (spec 0007).
/// Kept across launches: shown while the device is off, and the only way to
/// know the LED mode, which the device can't be asked for.
struct VibeKeyDeviceSettings: Codable, Equatable, Sendable {
    var standbySeconds: UInt32?
    var turnOffSeconds: UInt32?
    var ledMode: VibeKeyLEDMode?

    /// These values, updated with whatever `status` reports.
    func merging(_ status: VibeKeyStatus) -> Self {
        Self(
            standbySeconds: status.standbyTimeoutSeconds ?? standbySeconds,
            turnOffSeconds: status.sleepTimeoutSeconds ?? turnOffSeconds,
            ledMode: status.ledMode ?? ledMode
        )
    }
}

/// Where ``VibeKeyDeviceSettings`` are kept.
protocol VibeKeyDeviceSettingsStore: Sendable {
    func load() -> VibeKeyDeviceSettings
    func save(_ settings: VibeKeyDeviceSettings)
}

/// ``VibeKeyDeviceSettingsStore`` backed by `UserDefaults`.
struct UserDefaultsVibeKeyDeviceSettingsStore: VibeKeyDeviceSettingsStore {
    private let key = "vibeKeyDeviceSettings"

    func load() -> VibeKeyDeviceSettings {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(VibeKeyDeviceSettings.self, from: $0) } ?? VibeKeyDeviceSettings()
    }

    func save(_ settings: VibeKeyDeviceSettings) {
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: key)
    }
}

/// An in-memory store, for tests and previews.
final class InMemoryVibeKeyDeviceSettingsStore: VibeKeyDeviceSettingsStore, @unchecked Sendable {
    /// Only used from the main actor.
    private(set) var stored: VibeKeyDeviceSettings

    init(_ settings: VibeKeyDeviceSettings = VibeKeyDeviceSettings()) {
        stored = settings
    }

    func load() -> VibeKeyDeviceSettings {
        stored
    }

    func save(_ settings: VibeKeyDeviceSettings) {
        stored = settings
    }
}

/// Pure state behind the Device section of the VibeKey page.
enum DeviceSettingsEditor {
    static let standbyChoices: [UInt32] = [60, 300, 600, 1800, 3600]
    static let turnOffChoices: [UInt32] = [600, 1800, 3600, 7200, 14400, 28800]
    /// Automatic is left out: without Ulanzi's own app it keeps the ring dark,
    /// like Off. It only shows when it's the current mode (after a restore).
    static let ledChoices: [VibeKeyLEDMode] = [.on, .off]

    static func ledChoices(current: VibeKeyLEDMode?) -> [VibeKeyLEDMode] {
        guard let current, !ledChoices.contains(current) else { return ledChoices }
        return ledChoices + [current]
    }

    /// Factory values (vibekey.md: standby 300 s, sleep 3600 s, LED automatic).
    static let factory: [VibeKeySetting] = [.standbyTimeout(seconds: 300), .sleepTimeout(seconds: 3600), .ledMode(.auto)]

    /// The menu's values, plus the device's current one if it's another.
    static func choices(_ base: [UInt32], current: UInt32?) -> [UInt32] {
        guard let current, !base.contains(current) else { return base }
        return (base + [current]).sorted()
    }

    /// "45 s", "5 min", "1 h", "1 h 30 min".
    static func label(seconds: UInt32) -> String {
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        let rest = seconds % 60
        var parts: [String] = []
        if hours > 0 {
            parts.append("\(hours) h")
        }
        if minutes > 0 {
            parts.append("\(minutes) min")
        }
        if rest > 0 || parts.isEmpty {
            parts.append("\(rest) s")
        }
        return parts.joined(separator: " ")
    }

    static func label(_ mode: VibeKeyLEDMode) -> String {
        switch mode {
        case .auto: "Factory (dark)"
        case .on: "On"
        case .off: "Off"
        }
    }

    /// Whether settings can be changed now: the device is on and awake.
    static func isEditable(_ status: VibeKeyStatus?) -> Bool {
        guard let status else { return false }
        return status.power == .on && !status.isStale
    }

    /// Why the section is greyed out, if it is.
    static func unavailableReason(_ status: VibeKeyStatus?) -> String? {
        guard !isEditable(status) else { return nil }
        if status == nil {
            return "Connect the VibeKey's receiver to change these settings."
        }
        return status?.isStale == true
            ? "The VibeKey is asleep. Press a key to wake it, then change these settings."
            : "Turn on the VibeKey to change these settings."
    }

    static func message(for error: VibeKeySettingError) -> String {
        switch error {
        case .deviceOff: "The VibeKey is off. Turn it on, then try again."
        case .notConfirmed: "The VibeKey didn't confirm the change. Press a key to wake it, then try again."
        }
    }
}
