/// One HID interface found on the system that satisfies a ``HIDMatch``.
public struct DiscoveredDevice: Hashable, Sendable, Identifiable {
    /// Identifies the interface for as long as it stays attached
    /// (the IOKit registry entry ID).
    public struct ID: Hashable, Sendable {
        public let rawValue: UInt64

        public init(_ rawValue: UInt64) {
            self.rawValue = rawValue
        }
    }

    public let id: ID
    /// The criteria this interface satisfied.
    public let match: HIDMatch
    /// Where the physical unit is attached. Interfaces sharing a location ID
    /// belong to the same unit. `nil` when the OS doesn't report one.
    public let locationID: UInt32?

    public init(id: ID, match: HIDMatch, locationID: UInt32?) {
        self.id = id
        self.match = match
        self.locationID = locationID
    }
}

/// A change in the set of matching HID interfaces.
public enum DiscoveryEvent: Equatable, Sendable {
    case attached(DiscoveredDevice)
    case removed(DiscoveredDevice.ID)
}

/// Watches the system for HID interfaces satisfying a set of ``HIDMatch``.
///
/// Discovery only observes: it never opens a device or sends it anything.
public protocol DeviceDiscovery: Sendable {
    /// Events for the given matches. Interfaces already attached are reported
    /// first as `.attached`. The stream ends when the consumer cancels it.
    func events(for matches: Set<HIDMatch>) -> AsyncStream<DiscoveryEvent>
}
