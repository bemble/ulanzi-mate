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

    /// The plaintext before framing; unlisted bytes are zero.
    public var plaintext: [UInt8] {
        switch self {
        case let .softwareOnline(online): [0x01, 0x01, 0x10, 0x00, online ? 0x03 : 0x00]
        case .heartbeat: [0x06, 0x01, 0x23, 0x00, 0x01]
        case .queryBattery: [0x01, 0x01, 0x02, 0x01]
        case .queryFirmware: [0x01, 0x04, 0x04, 0x01]
        case .querySerial: [0x01, 0x01, 0x0B, 0x01]
        case .queryStandbyTimeout: [0x01, 0x01, 0x2C, 0x01]
        }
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
        }
    }
}
