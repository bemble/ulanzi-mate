/// Host → device commands used by Ulanzi Mate.
///
/// Deliberately limited to what the current specs need; every byte comes from
/// `docs/specs/devices/vibekey.md` › Host → device commands.
public enum VibeKeyCommand: Equatable, Sendable, CustomStringConvertible {
    case softwareOnline(Bool)
    case heartbeat
    case queryBattery
    case queryFirmware
    case querySerial
    case queryStandbyTimeout
    case querySleepTimeout
    case queryMicEnabled
    case queryNoiseReduction
    case setStandbyTimeout(seconds: UInt32)
    case setSleepTimeout(seconds: UInt32)
    case setMicEnabled(Bool)
    /// Level 0 (off) … 3 (high).
    case setNoiseReduction(UInt8)
    /// Solid, off or factory-driven, for the whole ring.
    case setLED(VibeKeyLEDMode)
    /// Breathing on one channel (0…3), with the only pattern known to work.
    case setLEDBreathing(channel: UInt8)

    /// The plaintext before framing; unlisted bytes are zero.
    public var plaintext: [UInt8] {
        switch self {
        case let .softwareOnline(online): [0x01, 0x01, 0x10, 0x00, online ? 0x03 : 0x00]
        case .heartbeat: [0x06, 0x01, 0x23, 0x00, 0x01]
        case .queryBattery: [0x01, 0x01, 0x02, 0x01]
        case .queryFirmware: [0x01, 0x04, 0x04, 0x01]
        case .querySerial: [0x01, 0x01, 0x0B, 0x01]
        case .queryStandbyTimeout: [0x01, 0x01, 0x2C, 0x01]
        case .querySleepTimeout: [0x01, 0x01, 0x42, 0x01]
        case .queryMicEnabled: [0x01, 0x01, 0x2A, 0x01]
        case .queryNoiseReduction: [0x01, 0x01, 0x90, 0x01]
        case let .setStandbyTimeout(seconds): [0x01, 0x01, 0x2C, 0x02] + Self.littleEndian(seconds)
        case let .setSleepTimeout(seconds): [0x01, 0x01, 0x42, 0x02] + Self.littleEndian(seconds)
        case let .setMicEnabled(enabled): [0x01, 0x01, 0x2A, 0x00, enabled ? 0x01 : 0x00]
        case let .setNoiseReduction(level): [0x01, 0x01, 0x90, 0x04, min(level, 3)]
        case let .setLED(mode): [0x01, 0x0B, 0x88, 0x04, 0x01, 0x00, mode.rawValue]
        case let .setLEDBreathing(channel):
            [0x01, 0x0B, 0x88, 0x04, 0x7C, min(channel, 3), 0x00, 0x00]
                + Array([[UInt8]](repeating: [0x02, 0x0A, 0x02, 0x02, 0x02], count: 4).joined())
        }
    }

    private static func littleEndian(_ value: UInt32) -> [UInt8] {
        (0 ..< 4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    /// The framed output report, ready to send.
    public func outputReport() -> [UInt8] {
        // Every plaintext above is shorter than 64 bytes, so framing can't fail.
        (try? VibeKeyFrame.outputReport(plaintext: plaintext)) ?? []
    }

    /// Name for logs (never the payload).
    public var description: String {
        switch self {
        case let .softwareOnline(online): online ? "softwareOnline" : "softwareOffline"
        case .heartbeat: "heartbeat"
        case .queryBattery: "queryBattery"
        case .queryFirmware: "queryFirmware"
        case .querySerial: "querySerial"
        case .queryStandbyTimeout: "queryStandbyTimeout"
        case .querySleepTimeout: "querySleepTimeout"
        case .queryMicEnabled: "queryMicEnabled"
        case .queryNoiseReduction: "queryNoiseReduction"
        case let .setStandbyTimeout(seconds): "setStandbyTimeout(\(seconds))"
        case let .setSleepTimeout(seconds): "setSleepTimeout(\(seconds))"
        case let .setMicEnabled(enabled): "setMicEnabled(\(enabled))"
        case let .setNoiseReduction(level): "setNoiseReduction(\(level))"
        case let .setLED(mode): "setLED(\(mode))"
        case let .setLEDBreathing(channel): "setLEDBreathing(\(channel))"
        }
    }
}

/// LED ring modes set by ``VibeKeyCommand/setLED(_:)`` (breathing is per channel).
public enum VibeKeyLEDMode: UInt8, CaseIterable, Codable, Sendable {
    case off = 0x00
    case on = 0x01
    /// Factory: the firmware drives the LEDs.
    case auto = 0x02
}
