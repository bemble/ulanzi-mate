import CoreBluetooth
import Foundation

/// `ulanzi-probe d100h-ble`: read-only look at the D100H's standard Bluetooth
/// LE services (Battery 180F, Device Information 180A). Never writes.
final class D100HBLEProbe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    // All delegate callbacks arrive on `queue`.
    private let queue = DispatchQueue(label: "app.ulanzimate.probe.ble")
    private var central: CBCentralManager?
    private var peripherals: [CBPeripheral] = []

    static var battery: CBUUID {
        CBUUID(string: "180F")
    }

    static var deviceInformation: CBUUID {
        CBUUID(string: "180A")
    }

    static var hid: CBUUID {
        CBUUID(string: "1812")
    }

    func start() {
        central = CBCentralManager(delegate: self, queue: queue)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let states = ["unknown", "resetting", "unsupported", "unauthorized", "poweredOff", "poweredOn"]
        let state = states[safe: central.state.rawValue] ?? "\(central.state.rawValue)"
        log(
            "Bluetooth state: \(state), authorization: \(CBManager.authorization.rawValue)"
        )
        guard central.state == .poweredOn else { return }
        for services in [[Self.battery], [Self.deviceInformation], [Self.hid]] {
            let found = central.retrieveConnectedPeripherals(withServices: services)
            log("connected peripherals with \(services[0]): \(found.map { "\($0.name ?? "?") \($0.identifier)" })")
            for peripheral in found where !peripherals.contains(peripheral) {
                peripherals.append(peripheral)
            }
        }
        for peripheral in peripherals where (peripheral.name ?? "").localizedCaseInsensitiveContains("ulanzi") {
            log("connecting to \(peripheral.name ?? "?") \(peripheral.identifier)")
            peripheral.delegate = self
            central.connect(peripheral)
        }
        if peripherals.isEmpty {
            log("No connected peripheral exposes Battery, Device Information or HID.")
        }
    }

    func centralManager(_: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("connected: \(peripheral.name ?? "?")")
        peripheral.discoverServices(nil)
    }

    func centralManager(_: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        log("failed to connect \(peripheral.name ?? "?"): \(String(describing: error))")
    }

    func centralManager(_: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        log("disconnected \(peripheral.name ?? "?"): \(String(describing: error))")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        let services = peripheral.services ?? []
        log("services: \(services.map(\.uuid)) error: \(String(describing: error))")
        for service in services where [Self.battery, Self.deviceInformation].contains(service.uuid) {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        for characteristic in service.characteristics ?? [] {
            log("  \(service.uuid) › \(characteristic.uuid) properties=\(characteristic.properties.rawValue)")
            if characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            if characteristic.properties.contains(.notify) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
        if let error {
            log("  error: \(error)")
        }
    }

    func peripheral(_: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        let bytes = [UInt8](characteristic.value ?? Data())
        let hexBytes = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        var decoded = ""
        if characteristic.uuid == CBUUID(string: "2A19"), let level = bytes.first {
            decoded = "battery \(level) %"
        } else if let text = String(bytes: bytes, encoding: .utf8), !text.isEmpty,
                  text.allSatisfy({ !$0.isASCII || $0.isLetter || $0.isNumber || $0.isPunctuation || $0 == " " })
        {
            decoded = "\"\(text)\""
        }
        log("← \(characteristic.uuid): \(hexBytes) \(decoded) \(error.map { "error: \($0)" } ?? "")")
    }

    func peripheral(_: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        log("notify \(characteristic.uuid): \(characteristic.isNotifying) \(error.map { "error: \($0)" } ?? "")")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
