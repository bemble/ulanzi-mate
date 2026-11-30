/// The physical units currently connected, built from ``DiscoveryEvent``s.
///
/// Pure value type: apply events in order, then ask how many units match.
/// Interfaces that report the same location ID count as one unit.
public struct ConnectedDevices: Equatable, Sendable {
    private var interfaces: [DiscoveredDevice.ID: DiscoveredDevice] = [:]

    public init() {}

    public mutating func apply(_ event: DiscoveryEvent) {
        switch event {
        case let .attached(device):
            interfaces[device.id] = device
        case let .removed(id):
            interfaces[id] = nil
        }
    }

    /// Number of distinct physical units connected for `match`.
    public func unitCount(for match: HIDMatch) -> Int {
        Set(interfaces.values.filter { $0.match == match }.map(UnitKey.init)).count
    }

    private enum UnitKey: Hashable {
        case location(UInt32)
        case interface(DiscoveredDevice.ID)

        init(_ device: DiscoveredDevice) {
            if let locationID = device.locationID {
                self = .location(locationID)
            } else {
                self = .interface(device.id)
            }
        }
    }
}
