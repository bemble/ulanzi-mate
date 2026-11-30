import Foundation

/// What the app reads from a device's standard Bluetooth LE services.
public struct BLEDeviceInfo: Equatable, Sendable {
    public var batteryPercent: Int?
    public var serialNumber: String?
    public var firmwareRevision: String?

    public init(batteryPercent: Int? = nil, serialNumber: String? = nil, firmwareRevision: String? = nil) {
        self.batteryPercent = batteryPercent
        self.serialNumber = serialNumber
        self.firmwareRevision = firmwareRevision
    }
}

/// The macOS Bluetooth permission and radio state, as far as the app can use it.
public enum BluetoothAccess: Equatable, Sendable {
    case undetermined
    case granted
    case denied
    /// Granted, but Bluetooth is off or unsupported.
    case unavailable
}

/// One update from a ``BLEBatteryReader``.
public struct BLEReaderUpdate: Equatable, Sendable {
    public var access: BluetoothAccess
    /// The matching connected device, or `nil` if none is connected or readable.
    public var device: BLEDeviceInfo?

    public init(access: BluetoothAccess, device: BLEDeviceInfo?) {
        self.access = access
        self.device = device
    }
}

/// Reads battery and device information of a connected Bluetooth LE device
/// identified by its PnP ID. Read-only: never writes to the device.
public protocol BLEBatteryReader: Sendable {
    /// Starts reading (this may show the macOS Bluetooth prompt the first time).
    func updates(vendorID: UInt16, productID: UInt16) -> AsyncStream<BLEReaderUpdate>
    /// Looks for the device again, e.g. after its HID interface reappeared.
    func refresh()
}

/// Parsers for standard GATT characteristic values.
public enum GATTValue {
    /// PnP ID (`2A50`): vendor-ID source, vendor ID, product ID, version (little-endian).
    public struct PnPID: Equatable, Sendable {
        public let vendorIDSource: UInt8
        public let vendorID: UInt16
        public let productID: UInt16
        public let version: UInt16
    }

    public static func pnpID(_ bytes: [UInt8]) -> PnPID? {
        guard bytes.count >= 7 else { return nil }
        func uint16(_ offset: Int) -> UInt16 {
            UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
        }
        return PnPID(vendorIDSource: bytes[0], vendorID: uint16(1), productID: uint16(3), version: uint16(5))
    }

    /// Battery Level (`2A19`): one byte, 0–100. Out-of-range values are rejected.
    public static func batteryLevel(_ bytes: [UInt8]) -> Int? {
        guard let level = bytes.first, level <= 100 else { return nil }
        return Int(level)
    }

    /// UTF-8 string characteristics (serial number, firmware revision…), trimmed
    /// of trailing NULs and whitespace. Empty or non-UTF-8 values are rejected.
    public static func string(_ bytes: [UInt8]) -> String? {
        guard let text = String(bytes: bytes, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        return trimmed.isEmpty ? nil : trimmed
    }
}
