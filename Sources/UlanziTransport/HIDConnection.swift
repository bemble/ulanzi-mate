/// An input report received from a device.
public struct HIDInputReport: Equatable, Sendable {
    /// The report ID IOKit delivered (0 when the device doesn't use IDs).
    public let reportID: UInt32
    /// The report bytes as delivered by IOKit. For numbered reports this
    /// usually starts with the report ID.
    public let bytes: [UInt8]

    public init(reportID: UInt32, bytes: [UInt8]) {
        self.reportID = reportID
        self.bytes = bytes
    }
}

public enum HIDConnectionError: Error, Equatable {
    /// No device with this registry ID is attached any more.
    case deviceNotFound
    /// `IOHIDDeviceOpen` failed (for example without Input Monitoring).
    case openFailed(Int32)
    /// `IOHIDDeviceSetReport` failed.
    case sendFailed(Int32)
    case closed
}

/// An open, non-exclusive connection to one HID interface.
public protocol HIDConnection: Sendable {
    /// Input reports, in order. Ends when the connection closes or the device goes away.
    var inputReports: AsyncStream<HIDInputReport> { get }
    /// Sends an output report. `report` includes the report ID as its first byte.
    func send(_ report: [UInt8], reportID: UInt8) throws(HIDConnectionError)
    func close()
}

/// Opens connections to discovered interfaces.
public protocol HIDConnector: Sendable {
    /// Opens an interface. With `exclusive`, the interface is seized: macOS
    /// stops receiving its input until the connection closes.
    func open(_ id: DiscoveredDevice.ID, exclusive: Bool) throws(HIDConnectionError) -> any HIDConnection
}

public extension HIDConnector {
    /// Opens an interface without seizing it.
    func open(_ id: DiscoveredDevice.ID) throws(HIDConnectionError) -> any HIDConnection {
        try open(id, exclusive: false)
    }
}
