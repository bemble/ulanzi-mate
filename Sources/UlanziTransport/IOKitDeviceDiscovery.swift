import Foundation
import IOKit.hid
import os

/// ``DeviceDiscovery`` backed by `IOHIDManager`.
///
/// Matches on *any* of a device's usage pairs, not only its primary usage:
/// a Bluetooth HID device exposing several top-level collections (such as the
/// D100H) may appear as one `IOHIDDevice` whose primary usage is a different
/// collection. Devices are never opened.
public final class IOKitDeviceDiscovery: DeviceDiscovery {
    public init() {}

    public func events(for matches: Set<HIDMatch>) -> AsyncStream<DiscoveryEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: DiscoveryEvent.self)
        let session = Session(matches: matches, continuation: continuation)
        continuation.onTermination = { _ in session.stop() }
        session.start()
        return stream
    }
}

private let logger = Logger(subsystem: "app.ulanzimate", category: "transport")

/// One running `IOHIDManager`. All IOKit callbacks and state changes happen on
/// `queue`, which is what makes the mutable state safe to share.
private final class Session: @unchecked Sendable {
    private let matches: Set<HIDMatch>
    private let continuation: AsyncStream<DiscoveryEvent>.Continuation
    private let queue = DispatchQueue(label: "app.ulanzimate.discovery")
    private let manager: IOHIDManager
    /// Attached devices, keyed by their `IOHIDDevice` reference.
    private var attached: [UnsafeMutableRawPointer: DiscoveredDevice.ID] = [:]
    private var isStopped = false

    init(matches: Set<HIDMatch>, continuation: AsyncStream<DiscoveryEvent>.Continuation) {
        self.matches = matches
        self.continuation = continuation
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func start() {
        let criteria = matches.map { match -> [String: Any] in
            [
                kIOHIDVendorIDKey: Int(match.vendorID),
                kIOHIDProductIDKey: Int(match.productID),
                kIOHIDDeviceUsagePageKey: Int(match.usagePage),
                kIOHIDDeviceUsageKey: Int(match.usage)
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, criteria as CFArray)

        // Retained by the manager's callbacks until the cancel handler runs.
        let context = Unmanaged.passRetained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<Session>.fromOpaque(context).takeUnretainedValue().deviceAttached(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<Session>.fromOpaque(context).takeUnretainedValue().deviceRemoved(device)
        }, context)
        IOHIDManagerSetCancelHandler(manager) {
            Unmanaged<Session>.fromOpaque(context).release()
        }
        IOHIDManagerSetDispatchQueue(manager, queue)
        IOHIDManagerActivate(manager)
        logger.info("Discovery started for \(self.matches.count, privacy: .public) device kinds")
    }

    func stop() {
        queue.async { [self] in
            guard !isStopped else { return }
            isStopped = true
            IOHIDManagerCancel(manager)
            logger.info("Discovery stopped")
        }
    }

    // MARK: - Callbacks (on `queue`)

    private func deviceAttached(_ device: IOHIDDevice) {
        guard !isStopped else { return }
        let key = Unmanaged.passUnretained(device).toOpaque()
        guard attached[key] == nil else { return }
        guard let match = matchedCriteria(of: device) else {
            logger.debug("Ignoring a device that matched no known criteria")
            return
        }
        guard let id = registryID(of: device) else {
            logger.error("Skipping a device without a registry entry ID")
            return
        }
        let discovered = DiscoveredDevice(id: id, match: match, locationID: locationID(of: device))
        attached[key] = id
        logger.info("Attached \(match.description, privacy: .public)")
        continuation.yield(.attached(discovered))
    }

    private func deviceRemoved(_ device: IOHIDDevice) {
        guard !isStopped else { return }
        let key = Unmanaged.passUnretained(device).toOpaque()
        guard let id = attached.removeValue(forKey: key) else { return }
        logger.info("Removed device \(id.rawValue, privacy: .public)")
        continuation.yield(.removed(id))
    }

    // MARK: - Device properties (missing or malformed values mean "skip")

    private func matchedCriteria(of device: IOHIDDevice) -> HIDMatch? {
        guard let vendorID = uint16Property(device, kIOHIDVendorIDKey),
              let productID = uint16Property(device, kIOHIDProductIDKey) else { return nil }
        let pairs = usagePairs(of: device)
        return matches.first { match in
            match.vendorID == vendorID && match.productID == productID
                && pairs.contains(UsagePair(page: match.usagePage, usage: match.usage))
        }
    }

    private struct UsagePair: Hashable {
        let page: UInt16
        let usage: UInt16
    }

    private func usagePairs(of device: IOHIDDevice) -> Set<UsagePair> {
        var pairs = Set<UsagePair>()
        if let list = IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Any]] {
            for entry in list {
                guard let page = (entry[kIOHIDDeviceUsagePageKey] as? NSNumber).flatMap(Self.uint16),
                      let usage = (entry[kIOHIDDeviceUsageKey] as? NSNumber).flatMap(Self.uint16) else { continue }
                pairs.insert(UsagePair(page: page, usage: usage))
            }
        }
        if let page = uint16Property(device, kIOHIDPrimaryUsagePageKey),
           let usage = uint16Property(device, kIOHIDPrimaryUsageKey)
        {
            pairs.insert(UsagePair(page: page, usage: usage))
        }
        return pairs
    }

    private func registryID(of device: IOHIDDevice) -> DiscoveredDevice.ID? {
        let service = IOHIDDeviceGetService(device)
        guard service != IO_OBJECT_NULL else { return nil }
        var entryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS else { return nil }
        return DiscoveredDevice.ID(entryID)
    }

    private func locationID(of device: IOHIDDevice) -> UInt32? {
        (IOHIDDeviceGetProperty(device, kIOHIDLocationIDKey as CFString) as? NSNumber)
            .map { UInt32(truncatingIfNeeded: $0.int64Value) }
    }

    private func uint16Property(_ device: IOHIDDevice, _ key: String) -> UInt16? {
        (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber).flatMap(Self.uint16)
    }

    private static func uint16(_ number: NSNumber) -> UInt16? {
        UInt16(exactly: number.int64Value)
    }
}
