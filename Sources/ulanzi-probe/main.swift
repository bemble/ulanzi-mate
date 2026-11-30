// ulanzi-probe: developer tool to investigate devices on real hardware.
// Never shipped in the app bundle. See AGENT.md › Commands.
//
//   swift run ulanzi-probe observe [seconds]   print everything the VibeKey sends; sends nothing
//   swift run ulanzi-probe query               send battery/firmware/serial/standby queries only (no online mode)
//   swift run ulanzi-probe online [seconds]    offline → online → heartbeat every 0.8 s; offline again on exit
//   swift run ulanzi-probe d100h-ble [seconds] read the D100H's Bluetooth LE battery/device info (read-only)

import Dispatch
import Foundation
import UlanziDevices
import UlanziProtocol
import UlanziTransport

let vibeKeyCommands = DeviceModel.vibeKey.hidMatch
let vibeKeyConsumer = HIDMatch(vendorID: 0xFFF1, productID: 0x00DD, usagePage: 0x000C, usage: 0x0001)

func hex(_ bytes: some Collection<UInt8>) -> String {
    bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
}

func timestamp() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss.SSS"
    return formatter.string(from: Date())
}

func log(_ message: String) {
    print("[\(timestamp())] \(message)")
    fflush(stdout)
}

/// Discovers the VibeKey interfaces currently attached (waits briefly for IOKit).
func discoverInterfaces() async -> [DiscoveredDevice] {
    let stream = IOKitDeviceDiscovery().events(for: [vibeKeyCommands, vibeKeyConsumer])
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
    return await collector.value
}

func describe(_ report: HIDInputReport, on interface: HIDMatch) -> String {
    guard interface == vibeKeyCommands else {
        return "consumer  id=\(report.reportID) raw=\(hex(report.bytes))"
    }
    let hasID = report.reportID == UInt32(VibeKeyFrame.reportID) && report.bytes.first == VibeKeyFrame.reportID
    guard let plain = try? VibeKeyFrame.plaintext(fromInputReport: report.bytes, hasReportID: hasID) else {
        return "commands  id=\(report.reportID) undecryptable raw=\(hex(report.bytes))"
    }
    let message = VibeKeyMessage(plaintext: plain).map { "\($0)" } ?? "unknown"
    return "commands  \(message)  plain=\(hex(plain.prefix(16)))…"
}

func send(_ command: VibeKeyCommand, on connection: any HIDConnection) {
    do {
        try connection.send(command.outputReport(), reportID: VibeKeyFrame.reportID)
        log("→ sent \(command)")
    } catch {
        log("→ FAILED to send \(command): \(error)")
    }
}

// MARK: - Main

let arguments = CommandLine.arguments.dropFirst()
let mode = arguments.first ?? "help"
let seconds = arguments.dropFirst().first.flatMap(Double.init) ?? 30

if mode == "d100h-ble" {
    let probe = D100HBLEProbe()
    probe.start()
    log("reading the D100H over Bluetooth LE for \(Int(seconds)) s (read-only)…")
    try? await Task.sleep(for: .seconds(seconds))
    log("done")
    exit(0)
}

guard ["observe", "query", "online"].contains(mode) else {
    print("usage: ulanzi-probe observe [seconds] | query | online [seconds] | d100h-ble [seconds]")
    exit(mode == "help" ? 0 : 2)
}

let interfaces = await discoverInterfaces()
guard let commandInterface = interfaces.first(where: { $0.match == vibeKeyCommands }) else {
    log("No VibeKey dongle found (VID 0xFFF1, PID 0x00DD, usage page 0xFFFC).")
    exit(1)
}

let connector = IOKitHIDConnector()
var connections: [(HIDMatch, any HIDConnection)] = []
for interface in interfaces {
    do {
        try connections.append((interface.match, connector.open(interface.id)))
        log("opened \(interface.match)")
    } catch {
        log("could not open \(interface.match): \(error) — is Input Monitoring granted to this terminal?")
    }
}

guard let commands = connections.first(where: { $0.0 == commandInterface.match })?.1 else { exit(1) }

for (match, connection) in connections {
    Task {
        for await report in connection.inputReports {
            log("← \(describe(report, on: match))")
        }
    }
}

var heartbeat: Task<Void, Never>?

@MainActor
func finish() -> Never {
    heartbeat?.cancel()
    if mode == "online" {
        send(.softwareOnline(false), on: commands)
    }
    connections.forEach { $0.1.close() }
    log("done")
    exit(0)
}

signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
interrupt.setEventHandler { MainActor.assumeIsolated { finish() } }
interrupt.resume()

switch mode {
case "query":
    for command in [VibeKeyCommand.queryBattery, .queryFirmware, .querySerial, .queryStandbyTimeout] {
        send(command, on: commands)
        try? await Task.sleep(for: .milliseconds(25))
    }
    log("waiting 3 s for answers…")
    try? await Task.sleep(for: .seconds(3))
case "online":
    send(.softwareOnline(false), on: commands)
    try? await Task.sleep(for: .milliseconds(25))
    send(.softwareOnline(true), on: commands)
    try? await Task.sleep(for: .milliseconds(25))
    for command in [VibeKeyCommand.queryBattery, .queryFirmware, .querySerial, .queryStandbyTimeout] {
        send(command, on: commands)
        try? await Task.sleep(for: .milliseconds(25))
    }
    heartbeat = Task {
        while !Task.isCancelled {
            try? commands.send(VibeKeyCommand.heartbeat.outputReport(), reportID: VibeKeyFrame.reportID)
            try? await Task.sleep(for: .milliseconds(800))
        }
    }
    log("online for \(Int(seconds)) s — press keys and turn the knob. Ctrl-C to stop.")
    try? await Task.sleep(for: .seconds(seconds))
default:
    log("observing for \(Int(seconds)) s, sending nothing — press keys and turn the knob. Ctrl-C to stop.")
    try? await Task.sleep(for: .seconds(seconds))
}
finish()
