// ulanzi-probe: developer tool to investigate devices on real hardware.
// Never shipped in the app bundle. See AGENT.md › Commands.
//
//   swift run ulanzi-probe observe [seconds]   print everything the VibeKey sends; sends nothing
//   swift run ulanzi-probe query               send battery/firmware/serial/standby queries only (no online mode)
//   swift run ulanzi-probe online [seconds]    offline → online → heartbeat every 0.8 s; offline again on exit
//   swift run ulanzi-probe d100h-ble [seconds] read the D100H's Bluetooth LE battery/device info (read-only)
//   swift run ulanzi-probe seize [seconds]     like observe, but opens the VibeKey's keyboard/mouse/media
//                                              interface exclusively, so macOS stops receiving it; released on exit
//   swift run ulanzi-probe d100h [seconds]     print every input report from the D100H; sends nothing
//   swift run ulanzi-probe d100h-seize [s]     the same, with the D100H opened exclusively; released on exit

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
        return "hid       \(describeComposite(report.bytes))  raw=\(hex(report.bytes))"
    }
    let hasID = report.reportID == UInt32(VibeKeyFrame.reportID) && report.bytes.first == VibeKeyFrame.reportID
    guard let plain = try? VibeKeyFrame.plaintext(fromInputReport: report.bytes, hasReportID: hasID) else {
        return "commands  id=\(report.reportID) undecryptable raw=\(hex(report.bytes))"
    }
    let message = VibeKeyMessage(plaintext: plain).map { "\($0)" } ?? "unknown"
    return "commands  \(message)  plain=\(hex(plain.prefix(16)))…"
}

/// Decodes the VibeKey composite interface (report descriptor in the device spec):
/// 1 = consumer usage, 2 = mouse, 3 = keyboard.
func describeComposite(_ bytes: [UInt8]) -> String {
    guard let id = bytes.first else { return "empty" }
    func int8(_ index: Int) -> Int {
        index < bytes.count ? Int(Int8(bitPattern: bytes[index])) : 0
    }
    switch id {
    case 1 where bytes.count >= 3:
        return String(format: "consumer usage 0x%04X", Int(bytes[1]) | Int(bytes[2]) << 8)
    case 2 where bytes.count >= 2:
        return "mouse buttons=\(bytes[1]) x=\(int8(2)) y=\(int8(3)) wheel=\(int8(4)) pan=\(int8(5))"
    case 3 where bytes.count >= 3:
        let keys = bytes.dropFirst(3).filter { $0 != 0 }.map { String(format: "0x%02X", $0) }
        return String(format: "keyboard modifiers=0x%02X keys=", bytes[1]) + "[\(keys.joined(separator: ", "))]"
    default:
        return "report \(id)"
    }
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

if mode == "d100h" || mode == "d100h-seize" {
    await runD100HInput(seize: mode == "d100h-seize", seconds: seconds)
}

guard ["observe", "query", "settings", "set", "online", "seize"].contains(mode) else {
    print(
        "usage: ulanzi-probe observe [seconds] | query | settings | set <standby|sleep|mic|noise|led> <value>"
            + " | online [seconds] | seize [seconds] | d100h-ble [seconds] | d100h [seconds] | d100h-seize [seconds]"
    )
    exit(mode == "help" ? 0 : 2)
}

let settingsQueries: [VibeKeyCommand] = [.queryStandbyTimeout, .querySleepTimeout, .queryMicEnabled, .queryNoiseReduction]

/// `set <setting> <value>` → the commands to send (plan 0007 step 1).
func setCommands(_ words: [String]) -> [VibeKeyCommand]? {
    guard words.count == 2 else { return nil }
    let value = words[1]
    switch words[0] {
    case "standby": return UInt32(value).map { [.setStandbyTimeout(seconds: $0)] }
    case "sleep": return UInt32(value).map { [.setSleepTimeout(seconds: $0)] }
    case "mic": return ["on": true, "off": false][value].map { [.setMicEnabled($0)] }
    case "noise": return UInt8(value).flatMap { $0 <= 3 ? [.setNoiseReduction($0)] : nil }
    case "led":
        if value == "breathing" {
            return (0 ... 3).map { .setLEDBreathing(channel: $0) }
        }
        return ["off": VibeKeyLEDMode.off, "on": .on, "auto": .auto][value].map { [.setLED($0)] }
    default: return nil
    }
}

let pendingSet: [VibeKeyCommand]
if mode == "set" {
    guard let commands = setCommands(Array(arguments.dropFirst())) else {
        print("usage: ulanzi-probe set standby <seconds> | sleep <seconds> | mic on|off | noise 0-3 | led auto|on|off|breathing")
        exit(2)
    }
    pendingSet = commands
} else {
    pendingSet = []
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
        let exclusive = mode == "seize" && interface.match == vibeKeyConsumer
        try connections.append((interface.match, connector.open(interface.id, exclusive: exclusive)))
        log("opened \(interface.match)\(exclusive ? " EXCLUSIVELY (macOS no longer receives it)" : "")")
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

/// Exits; declared as returning so older Swift (CI) can type the interrupt handler.
@MainActor
func finish() {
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
case "settings":
    for command in settingsQueries {
        send(command, on: commands)
        try? await Task.sleep(for: .milliseconds(25))
    }
    log("waiting 3 s for answers…")
    try? await Task.sleep(for: .seconds(3))
case "set":
    log("before:")
    for command in settingsQueries {
        send(command, on: commands)
        try? await Task.sleep(for: .milliseconds(25))
    }
    try? await Task.sleep(for: .seconds(1))
    for command in pendingSet {
        send(command, on: commands)
        try? await Task.sleep(for: .milliseconds(50))
    }
    log("waiting 1 s for any acknowledgment…")
    try? await Task.sleep(for: .seconds(1))
    log("after:")
    for command in settingsQueries {
        send(command, on: commands)
        try? await Task.sleep(for: .milliseconds(25))
    }
    try? await Task.sleep(for: .seconds(2))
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
case "seize":
    log("seized for \(Int(seconds)) s — press keys and turn the knob: the Mac should NOT react. Ctrl-C to stop.")
    try? await Task.sleep(for: .seconds(seconds))
default:
    log("observing for \(Int(seconds)) s, sending nothing — press keys and turn the knob. Ctrl-C to stop.")
    try? await Task.sleep(for: .seconds(seconds))
}
finish()
