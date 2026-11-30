import AppKit
import SwiftUI
import UlanziDevices
import UlanziProtocol
import UlanziTransport

/// The window shown from the menu-bar icon.
struct MenuContent: View {
    let model: AppModel
    let input: InputController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Devices")
                .font(.headline)
            ForEach(DeviceModel.allCases) { device in
                DeviceRow(
                    name: device.displayName,
                    state: DeviceRowState(
                        model: device,
                        count: model.unitCount(for: device),
                        vibeKey: model.vibeKeyStatus,
                        d100h: model.d100hInfo
                    )
                )
            }

            if model.permissionStatus != .granted {
                Divider()
                PermissionNotice(title: "Input Monitoring needed", grant: grantAccess)
            }
            if input.needsAccessibility {
                Divider()
                PermissionNotice(title: "Accessibility needed to send VibeKey shortcuts") {
                    input.requestAccessibility()
                    SystemSettings.openAccessibility()
                }
            }
            if model.needsBluetoothAccess {
                Divider()
                PermissionNotice(title: "Bluetooth access needed for the D100H battery") {
                    SystemSettings.openBluetoothPrivacy()
                }
            }

            Divider()
            Button("Settings…", action: showSettings)
                .buttonStyle(.plain)
                .keyboardShortcut(",")
            Button("About Ulanzi Mate", action: showAbout)
                .buttonStyle(.plain)
            Button("Quit Ulanzi Mate") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .keyboardShortcut("q")
        }
        .padding(14)
        .frame(width: 260, alignment: .leading)
        .onAppear {
            model.refreshPermission()
            input.refreshAccessibility()
        }
    }

    private func grantAccess() {
        if model.grantAccess() == .openSystemSettings {
            SystemSettings.openInputMonitoring()
        }
    }

    private func showSettings() {
        openWindow(id: SettingsView.windowID)
        NSApp.activate()
    }

    private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }
}

/// What a device row shows. Pure, so it can be tested without a UI.
struct DeviceRowState: Equatable {
    var status: String
    /// Same color as the device's dot in the menu bar.
    var dot: IndicatorColor
    /// The value is the last known one (device asleep or silent).
    var isStale = false
    var isCharging = false
    /// Shown in the tooltip of an info icon at the end of the row (firmware, serial number).
    var info: String?

    init(status: String, dot: IndicatorColor, isStale: Bool = false, isCharging: Bool = false, info: String? = nil) {
        self.status = status
        self.dot = dot
        self.isStale = isStale
        self.isCharging = isCharging
        self.info = info
    }

    init(model: DeviceModel, count: Int, vibeKey: VibeKeyStatus?, d100h: BLEDeviceInfo? = nil) {
        let dot = IndicatorColor.of(model: model, count: count, vibeKey: vibeKey, d100h: d100h)
        guard count > 0 else {
            self.init(status: DeviceRowState.connection(0), dot: dot)
            return
        }
        if model == .d100h {
            let status = d100h?.batteryPercent.map { "\($0) %" } ?? DeviceRowState.connection(count)
            self.init(status: status, dot: dot, info: Self.info(firmware: d100h?.firmwareRevision, serial: d100h?.serialNumber))
            return
        }
        guard let vibeKey else {
            self.init(status: DeviceRowState.connection(count), dot: dot)
            return
        }
        let info = Self.info(firmware: vibeKey.firmware, serial: vibeKey.serialNumber)

        switch vibeKey.power {
        case .off:
            self.init(status: "Powered off", dot: dot, info: info)
        case .unknown:
            self.init(status: DeviceRowState.connection(count), dot: dot, info: info)
        case .on:
            let status = vibeKey.battery.map(Self.battery) ?? DeviceRowState.connection(count)
            let isCharging = vibeKey.battery.map { $0.isCharging && !$0.isFullyCharged } ?? false
            self.init(status: status, dot: dot, isStale: vibeKey.isStale, isCharging: isCharging, info: info)
        }
    }

    /// Tooltip text: one line per known value, or `nil` when nothing is known.
    static func info(firmware: String?, serial: String?) -> String? {
        let lines = [firmware.map { "Firmware \($0)" }, serial.map { "Serial number \($0)" }].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// "Not connected", "Connected" or "Connected (n)".
    static func connection(_ count: Int) -> String {
        switch count {
        case 0: "Not connected"
        case 1: "Connected"
        default: "Connected (\(count))"
        }
    }

    static func battery(_ battery: VibeKeyBattery) -> String {
        if battery.isFullyCharged {
            return "Charged"
        }
        return battery.isCharging ? "\(battery.percent) % · Charging" : "\(battery.percent) %"
    }
}

struct DeviceRow: View {
    let name: String
    let state: DeviceRowState

    var body: some View {
        HStack {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(Color(nsColor: state.dot.nsColor))
            Text(name)
            Spacer()
            if state.isCharging {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(.secondary)
            }
            Text(state.status)
                .foregroundStyle(.secondary)
                .opacity(state.isStale ? 0.5 : 1)
                .help(state.isStale ? "Last known value — the device is asleep" : "")
            if let info = state.info {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .help(info)
                    .accessibilityLabel(info)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PermissionNotice: View {
    let title: String
    let grant: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            Button("Grant access…", action: grant)
        }
    }
}

enum SystemSettings {
    static func openInputMonitoring() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        guard let url = URL(string: pane) else { return }
        NSWorkspace.shared.open(url)
    }

    static func openAccessibility() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        guard let url = URL(string: pane) else { return }
        NSWorkspace.shared.open(url)
    }

    static func openBluetoothPrivacy() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        guard let url = URL(string: pane) else { return }
        NSWorkspace.shared.open(url)
    }
}
