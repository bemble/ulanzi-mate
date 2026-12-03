import Foundation
import IOKit.hid
import os

private let logger = Logger(subsystem: "app.ulanzimate", category: "transport")

/// ``HIDConnector`` that reopens an interface from its IOKit registry entry ID.
public struct IOKitHIDConnector: HIDConnector {
    public init() {}

    public func open(_ id: DiscoveredDevice.ID, exclusive: Bool) throws(HIDConnectionError) -> any HIDConnection {
        try IOKitHIDConnection(registryID: id.rawValue, exclusive: exclusive)
    }
}

/// ``HIDConnection`` backed by `IOHIDDevice`. Non-exclusive by default: other
/// clients, including macOS itself, keep receiving its input. When opened
/// exclusively (seized), macOS stops receiving the interface's input until
/// the connection closes.
///
/// All callbacks run on a private serial queue; sends are serialized on it too.
final class IOKitHIDConnection: HIDConnection, @unchecked Sendable {
    let inputReports: AsyncStream<HIDInputReport>
    private let continuation: AsyncStream<HIDInputReport>.Continuation
    private let device: IOHIDDevice
    private let queue = DispatchQueue(label: "app.ulanzimate.hid-connection")
    private let buffer: UnsafeMutablePointer<UInt8>
    private let bufferSize: Int
    private let options: IOOptionBits
    private var isClosed = false // only touched on `queue`

    init(registryID: UInt64, exclusive: Bool = false) throws(HIDConnectionError) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(registryID))
        guard service != IO_OBJECT_NULL else { throw .deviceNotFound }
        defer { IOObjectRelease(service) }
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service) else { throw .deviceNotFound }

        let options = IOOptionBits(exclusive ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone)
        let status = IOHIDDeviceOpen(device, options)
        guard status == kIOReturnSuccess else { throw .openFailed(status) }

        self.options = options
        self.device = device
        let reported = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? NSNumber)?.intValue ?? 0
        bufferSize = max(reported, 64)
        buffer = .allocate(capacity: bufferSize)
        buffer.initialize(repeating: 0, count: bufferSize)
        (inputReports, continuation) = AsyncStream.makeStream(of: HIDInputReport.self)

        let context = Unmanaged.passRetained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, { context, result, _, _, reportID, report, length in
            guard let context, result == kIOReturnSuccess else { return }
            let bytes = Array(UnsafeBufferPointer(start: report, count: max(0, length)))
            Unmanaged<IOKitHIDConnection>.fromOpaque(context).takeUnretainedValue()
                .received(HIDInputReport(reportID: reportID, bytes: bytes))
        }, context)
        IOHIDDeviceRegisterRemovalCallback(device, { context, _, _ in
            guard let context else { return }
            Unmanaged<IOKitHIDConnection>.fromOpaque(context).takeUnretainedValue().closeOnQueue()
        }, context)
        IOHIDDeviceSetCancelHandler(device) { [buffer, bufferSize] in
            IOHIDDeviceClose(device, options)
            buffer.deinitialize(count: bufferSize)
            buffer.deallocate()
            Unmanaged<IOKitHIDConnection>.fromOpaque(context).release()
        }
        IOHIDDeviceSetDispatchQueue(device, queue)
        IOHIDDeviceActivate(device)
        continuation.onTermination = { [weak self] _ in self?.close() }
        logger.info("Opened HID interface \(registryID, privacy: .public)\(exclusive ? " exclusively" : "", privacy: .public)")
    }

    func send(_ report: [UInt8], reportID: UInt8) throws(HIDConnectionError) {
        let result: Result<Void, HIDConnectionError> = queue.sync {
            guard !isClosed else { return .failure(.closed) }
            let status = report.withUnsafeBufferPointer { bytes -> IOReturn in
                guard let base = bytes.baseAddress else { return kIOReturnBadArgument }
                return IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(reportID), base, bytes.count)
            }
            return status == kIOReturnSuccess ? .success(()) : .failure(.sendFailed(status))
        }
        try result.get()
    }

    func close() {
        queue.async { self.closeOnQueue() }
    }

    // MARK: - On `queue`

    private func received(_ report: HIDInputReport) {
        guard !isClosed else { return }
        continuation.yield(report)
    }

    private func closeOnQueue() {
        guard !isClosed else { return }
        isClosed = true
        continuation.finish()
        IOHIDDeviceCancel(device)
        logger.info("Closed HID interface")
    }
}
