/// Criteria that identify one HID interface of a device.
///
/// Matching on vendor ID alone is never enough: several Ulanzi devices share
/// the generic chipset vendor ID `0xFFF1`.
public struct HIDMatch: Hashable, Sendable, CustomStringConvertible {
    public let vendorID: UInt16
    public let productID: UInt16
    public let usagePage: UInt16
    public let usage: UInt16

    public init(vendorID: UInt16, productID: UInt16, usagePage: UInt16, usage: UInt16) {
        self.vendorID = vendorID
        self.productID = productID
        self.usagePage = usagePage
        self.usage = usage
    }

    public var description: String {
        "HIDMatch(vid: \(Self.hex(vendorID)), pid: \(Self.hex(productID)), usagePage: \(Self.hex(usagePage)), usage: \(Self.hex(usage)))"
    }

    private static func hex(_ value: UInt16) -> String {
        "0x" + String(value, radix: 16, uppercase: true)
    }
}
