import Foundation

/// Physical controls on the VibeKey.
public enum VibeKeyControl: String, CaseIterable, Sendable {
    case key1, key2, key3, knobPress, knobLeft, knobRight
}

public struct VibeKeyBattery: Equatable, Sendable {
    public var percent: Int
    public var millivolts: Int
    public var isCharging: Bool
    public var isFullyCharged: Bool

    public init(percent: Int, millivolts: Int, isCharging: Bool, isFullyCharged: Bool) {
        self.percent = percent
        self.millivolts = millivolts
        self.isCharging = isCharging
        self.isFullyCharged = isFullyCharged
    }
}

/// Device → host messages, decoded from decrypted plaintext.
///
/// See `docs/specs/devices/vibekey.md` › Device → host messages. Anything that
/// doesn't match a documented layout parses to `nil`; parsing never traps.
public enum VibeKeyMessage: Equatable, Sendable {
    /// A key or knob event. Each knob detent sends a down/up pair: count steps on `isDown` only.
    case input(VibeKeyControl, isDown: Bool)
    /// Battery level the device sends on its own every 10–30 s.
    case batteryReport(percent: Int, millivolts: Int)
    case standby(Bool)
    case power(isOn: Bool)
    case poweredOn
    case battery(VibeKeyBattery)
    case firmware(String)
    case serialChunk(segment: Int, text: String)
    case standbyTimeout(seconds: UInt32)
    case sleepTimeout(seconds: UInt32)
    case micEnabled(Bool)
    case noiseReduction(level: Int)
    /// Acknowledgment of a ``VibeKeyCommand/setLED(_:)``; the mode can't be queried.
    case ledMode(VibeKeyLEDMode)

    public init?(plaintext bytes: [UInt8]) {
        guard bytes.count >= 2 else { return nil }
        switch bytes[0] & 0x1F {
        case 0x0B: self.init(event: bytes)
        case 0x01: self.init(response: bytes)
        default: return nil
        }
    }

    private init?(event bytes: [UInt8]) {
        switch bytes[1] {
        case 0x10:
            guard let input = Self.input(bytes) else { return nil }
            self = input
        case 0x0D:
            guard bytes.count >= 3 else { return nil }
            self = .standby(bytes[2] != 0)
        case 0x0B:
            guard bytes.count >= 3 else { return nil }
            self = .power(isOn: bytes[2] & 0x01 != 0)
        case 0xF0:
            self = .poweredOn
        case 0x7B:
            guard bytes.count >= 6 else { return nil }
            self = .batteryReport(percent: min(Int(bytes[5]), 100), millivolts: Int(Self.uint16(bytes, at: 2)))
        default:
            return nil
        }
    }

    private init?(response bytes: [UInt8]) {
        guard bytes.count >= 4 else { return nil }
        let message: Self? = switch (bytes[1], bytes[2]) {
        case (0x04, 0x04): Self.firmware(bytes)
        case (0x01, 0x0B): Self.serialChunk(bytes)
        case (0x01, 0x02): Self.battery(bytes)
        default: Self.setting(bytes)
        }
        guard let message else { return nil }
        self = message
    }

    // MARK: - One parser per message kind (layouts from the device spec)

    private static let controls: [UInt8: VibeKeyControl] = [
        0: .key1, 1: .key2, 2: .key3, 3: .knobPress, 4: .knobRight, 5: .knobLeft
    ]

    private static func input(_ bytes: [UInt8]) -> Self? {
        guard bytes.count >= 5, let control = controls[bytes[4]] else { return nil }
        return .input(control, isDown: bytes[3] == 1)
    }

    private static func firmware(_ bytes: [UInt8]) -> Self? {
        guard bytes.count >= 13 else { return nil }
        return .firmware("\(bytes[10]).\(bytes[11]).\(bytes[12])")
    }

    private static func serialChunk(_ bytes: [UInt8]) -> Self? {
        guard bytes.count >= 6 else { return nil }
        let end = min(6 + Int(bytes[4]), bytes.count)
        guard end > 6 else { return nil }
        let chunk = bytes[6 ..< end]
        guard chunk.allSatisfy({ (0x20 ..< 0x7F).contains($0) }),
              let text = String(bytes: chunk, encoding: .ascii) else { return nil }
        return .serialChunk(segment: Int(bytes[5]), text: text)
    }

    private static func battery(_ bytes: [UInt8]) -> Self? {
        guard bytes[3] & 0x11 == 0x11, bytes.count >= 11 else { return nil }
        return .battery(VibeKeyBattery(
            percent: min(Int(uint16(bytes, at: 6)), 100),
            millivolts: Int(uint16(bytes, at: 4)),
            isCharging: bytes[10] != 0,
            isFullyCharged: bytes.count >= 12 && bytes[11] & 0x08 != 0
        ))
    }

    /// Device settings: query answers and set acknowledgments (plan 0007).
    private static func setting(_ bytes: [UInt8]) -> Self? {
        switch (bytes[1], bytes[2]) {
        case (0x01, 0x2C): timeout(bytes).map(standbyTimeout)
        case (0x01, 0x42): timeout(bytes).map(sleepTimeout)
        case (0x01, 0x2A): answer(bytes).map { .micEnabled($0 != 0) }
        case (0x01, 0x90): answer(bytes).map { .noiseReduction(level: Int($0)) }
        case (0x0B, 0x88): ledMode(bytes)
        default: nil
        }
    }

    /// Seconds of a standby or sleep timeout answer, or of a set's
    /// acknowledgment (byte 3 `0x12`), which echoes the new value.
    private static func timeout(_ bytes: [UInt8]) -> UInt32? {
        guard bytes[3] & 0x11 == 0x11 || bytes[3] == 0x12, bytes.count >= 8 else { return nil }
        return uint32(bytes, at: 4)
    }

    /// LED acknowledgment: `81 0B 88 14 01 00 <mode>` (breathing acks don't match).
    private static func ledMode(_ bytes: [UInt8]) -> Self? {
        guard bytes.count >= 7, bytes[3] == 0x14, bytes[4] == 0x01, bytes[5] == 0x00,
              let mode = VibeKeyLEDMode(rawValue: bytes[6])
        else { return nil }
        return .ledMode(mode)
    }

    /// The one-byte value of a query answer.
    private static func answer(_ bytes: [UInt8]) -> UInt8? {
        guard bytes[3] & 0x11 == 0x11, bytes.count >= 5 else { return nil }
        return bytes[4]
    }

    private static func uint16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    private static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(uint16(bytes, at: offset)) | UInt32(uint16(bytes, at: offset + 2)) << 16
    }
}
