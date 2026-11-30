@preconcurrency import CoreBluetooth
import Foundation
import os

private let logger = Logger(subsystem: "app.ulanzimate", category: "bluetooth")

/// ``BLEBatteryReader`` backed by Core Bluetooth.
///
/// Finds the already-connected peripheral whose PnP ID matches, reads its
/// Battery Level and Device Information, subscribes to battery notifications
/// and re-reads the battery periodically. Read-only: it never writes to the
/// device and never touches its HID service.
public final class CoreBluetoothBatteryReader: BLEBatteryReader, Sendable {
    private let pollInterval: TimeInterval
    private let session = OSAllocatedUnfairLock<CoreBluetoothSession?>(initialState: nil)

    public init(pollInterval: TimeInterval = 300) {
        self.pollInterval = pollInterval
    }

    /// The current permission, without prompting.
    public static var currentAccess: BluetoothAccess {
        switch CBManager.authorization {
        case .allowedAlways: .granted
        case .denied, .restricted: .denied
        default: .undetermined
        }
    }

    public func updates(vendorID: UInt16, productID: UInt16) -> AsyncStream<BLEReaderUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: BLEReaderUpdate.self, bufferingPolicy: .bufferingNewest(1))
        let newSession = CoreBluetoothSession(
            vendorID: vendorID, productID: productID, pollInterval: pollInterval, continuation: continuation
        )
        session.withLock { $0 = newSession }
        continuation.onTermination = { [weak self] _ in
            newSession.stop()
            self?.session.withLock {
                if $0 === newSession {
                    $0 = nil
                }
            }
        }
        newSession.start()
        return stream
    }

    public func refresh() {
        session.withLock { $0 }?.refresh()
    }
}

/// One Core Bluetooth session. Every delegate callback and all state live on `queue`.
private final class CoreBluetoothSession: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private static var batteryService: CBUUID {
        CBUUID(string: "180F")
    }

    private static var deviceInformationService: CBUUID {
        CBUUID(string: "180A")
    }

    private static var batteryLevel: CBUUID {
        CBUUID(string: "2A19")
    }

    private static var pnpID: CBUUID {
        CBUUID(string: "2A50")
    }

    private static var serialNumber: CBUUID {
        CBUUID(string: "2A25")
    }

    private static var firmwareRevision: CBUUID {
        CBUUID(string: "2A26")
    }

    private let vendorID: UInt16
    private let productID: UInt16
    private let pollInterval: TimeInterval
    private let continuation: AsyncStream<BLEReaderUpdate>.Continuation
    private let queue = DispatchQueue(label: "app.ulanzimate.bluetooth")

    private var central: CBCentralManager?
    /// Peripherals being inspected, and the one whose PnP ID matched.
    private var candidates: [UUID: CBPeripheral] = [:]
    private var matched: CBPeripheral?
    private var info = BLEDeviceInfo()
    private var access: BluetoothAccess = .undetermined
    private var timer: DispatchSourceTimer?
    private var isStopped = false

    init(vendorID: UInt16, productID: UInt16, pollInterval: TimeInterval, continuation: AsyncStream<BLEReaderUpdate>.Continuation) {
        self.vendorID = vendorID
        self.productID = productID
        self.pollInterval = pollInterval
        self.continuation = continuation
    }

    func start() {
        queue.async { [self] in
            central = CBCentralManager(delegate: self, queue: queue)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            self.timer = timer
        }
    }

    func refresh() {
        queue.async { [self] in
            if matched == nil {
                lookForDevice()
            }
        }
    }

    func stop() {
        queue.async { [self] in
            guard !isStopped else { return }
            isStopped = true
            timer?.cancel()
            for peripheral in candidates.values {
                central?.cancelPeripheralConnection(peripheral)
            }
            if let matched {
                central?.cancelPeripheralConnection(matched)
            }
            candidates.removeAll()
            matched = nil
            central?.delegate = nil
            central = nil
            continuation.finish()
        }
    }

    // MARK: - Lookup

    private func lookForDevice() {
        guard !isStopped, let central, central.state == .poweredOn else { return }
        let connected = central.retrieveConnectedPeripherals(withServices: [Self.deviceInformationService, Self.batteryService])
        for peripheral in connected where candidates[peripheral.identifier] == nil && matched?.identifier != peripheral.identifier {
            candidates[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
        }
    }

    private func poll() {
        guard let matched else {
            lookForDevice()
            return
        }
        if let level = characteristic(Self.batteryLevel, in: matched) {
            matched.readValue(for: level)
        }
    }

    private func publish() {
        continuation.yield(BLEReaderUpdate(access: access, device: matched == nil ? nil : info))
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch CBManager.authorization {
        case .denied, .restricted:
            access = .denied
        case .allowedAlways:
            access = central.state == .poweredOn ? .granted : .unavailable
        default:
            access = .undetermined
        }
        logger
            .info(
                "Bluetooth state \(central.state.rawValue, privacy: .public), access \(String(describing: self.access), privacy: .public)"
            )
        if central.state != .poweredOn {
            candidates.removeAll()
            matched = nil
        }
        publish()
        lookForDevice()
    }

    func centralManager(_: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.deviceInformationService, Self.batteryService])
    }

    func centralManager(_: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error _: (any Error)?) {
        candidates[peripheral.identifier] = nil
    }

    func centralManager(_: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error _: (any Error)?) {
        candidates[peripheral.identifier] = nil
        if matched?.identifier == peripheral.identifier {
            logger.info("Device disconnected")
            matched = nil
            info = BLEDeviceInfo()
            publish()
        }
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices _: (any Error)?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error _: (any Error)?) {
        guard service.uuid == Self.deviceInformationService else { return }
        // Identify the device first; everything else waits for a PnP ID match.
        if let pnp = service.characteristics?.first(where: { $0.uuid == Self.pnpID }) {
            peripheral.readValue(for: pnp)
        } else {
            release(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil else { return }
        let bytes = [UInt8](characteristic.value ?? Data())
        switch characteristic.uuid {
        case Self.pnpID:
            handlePnPID(bytes, of: peripheral)
        case Self.batteryLevel where peripheral.identifier == matched?.identifier:
            if let level = GATTValue.batteryLevel(bytes) {
                info.batteryPercent = level
                publish()
            }
        case Self.serialNumber where peripheral.identifier == matched?.identifier:
            info.serialNumber = GATTValue.string(bytes)
            publish()
        case Self.firmwareRevision where peripheral.identifier == matched?.identifier:
            info.firmwareRevision = GATTValue.string(bytes)
            publish()
        default:
            break
        }
    }

    // MARK: - Matching

    private func handlePnPID(_ bytes: [UInt8], of peripheral: CBPeripheral) {
        guard let pnp = GATTValue.pnpID(bytes), pnp.vendorID == vendorID, pnp.productID == productID, matched == nil else {
            release(peripheral)
            return
        }
        candidates[peripheral.identifier] = nil
        matched = peripheral
        info = BLEDeviceInfo()
        logger.info("Matched Bluetooth device by PnP ID")
        for uuid in [Self.serialNumber, Self.firmwareRevision, Self.batteryLevel] {
            if let characteristic = characteristic(uuid, in: peripheral) {
                peripheral.readValue(for: characteristic)
            }
        }
        if let level = characteristic(Self.batteryLevel, in: peripheral), level.properties.contains(.notify) {
            peripheral.setNotifyValue(true, for: level)
        }
        publish()
    }

    /// Drops the app's own link to a peripheral that isn't ours. This doesn't
    /// disconnect it from macOS.
    private func release(_ peripheral: CBPeripheral) {
        candidates[peripheral.identifier] = nil
        central?.cancelPeripheralConnection(peripheral)
    }

    private func characteristic(_ uuid: CBUUID, in peripheral: CBPeripheral) -> CBCharacteristic? {
        peripheral.services?.lazy.compactMap(\.characteristics).joined().first { $0.uuid == uuid }
    }
}
