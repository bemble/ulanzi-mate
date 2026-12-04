import Foundation
import UlanziDevices
import UlanziTransport

/// `d100h` / `d100h-seize`: prints every input report from the D100H (plan 0008 step 1).
/// With `seize`, the device is opened exclusively, so macOS stops acting on it
/// until the probe exits.
func runD100HInput(seize: Bool, seconds: Double) async {
    let match = DeviceModel.d100h.hidMatch
    let stream = IOKitDeviceDiscovery().events(for: [match])
    let collector = Task {
        var found: [DiscoveredDevice] = []
        for await event in stream {
            if case let .attached(device) = event {
                found.append(device)
            }
        }
        return found
    }
    try? await Task.sleep(for: .milliseconds(500))
    collector.cancel()
    guard let device = await collector.value.first else {
        log("No D100H found (VID 0xFFF1, PID 0x0082). Is it connected over Bluetooth?")
        exit(1)
    }

    let connection: any HIDConnection
    do {
        connection = try IOKitHIDConnector().open(device.id, exclusive: seize)
    } catch {
        log("could not open the D100H: \(error) — is Input Monitoring granted to this terminal?")
        exit(1)
    }
    log("opened the D100H\(seize ? " EXCLUSIVELY (macOS should no longer react to it)" : "")")

    let reader = Task {
        for await report in connection.inputReports {
            log("← id=\(report.reportID) \(describeD100H(report.bytes))  raw=\(hex(report.bytes))")
        }
        log("input stream ended (disconnected?)")
    }
    log("for \(Int(seconds)) s: press each key, press and turn the dial (slowly, then fast). Ctrl-C to stop.")
    try? await Task.sleep(for: .seconds(seconds))
    reader.cancel()
    connection.close()
    log("done")
    exit(0)
}

/// Best-effort reading of a D100H report (d100h.md › HID interfaces): Consumer
/// Control = report ID + 16-bit usage; keyboard = report ID, modifiers, reserved, keys.
func describeD100H(_ bytes: [UInt8]) -> String {
    guard let id = bytes.first else { return "empty" }
    if bytes.count == 3 {
        return String(format: "report %d: 16-bit usage 0x%04X?", id, Int(bytes[1]) | Int(bytes[2]) << 8)
    }
    if bytes.count >= 4 {
        let keys = bytes.dropFirst(3).filter { $0 != 0 }.map { String(format: "0x%02X", $0) }
        return String(format: "report %d: keyboard? modifiers=0x%02X keys=", id, bytes[1]) + "[\(keys.joined(separator: ", "))]"
    }
    return "report \(id)"
}
