import AppKit
import SwiftUI
import UlanziDevices
import UlanziProtocol

/// The window shown from the menu-bar icon.
struct MenuContent: View {
    let model: AppModel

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
                        vibeKey: model.vibeKeyStatus
                    )
                )
            }

            if model.permissionStatus != .granted {
                Divider()
                PermissionNotice(grant: grantAccess)
            }

            Divider()
            Button("About Ulanzi Mate", action: showAbout)
                .buttonStyle(.plain)
            Button("Quit Ulanzi Mate") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .keyboardShortcut("q")
        }
        .padding(14)
        .frame(width: 260, alignment: .leading)
        .onAppear { model.refreshPermission() }
    }

    private func grantAccess() {
        if model.grantAccess() == .openSystemSettings {
            SystemSettings.openInputMonitoring()
        }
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

    init(model: DeviceModel, count: Int, vibeKey: VibeKeyStatus?) {
        let dot = IndicatorColor.of(model: model, count: count, vibeKey: vibeKey)
        guard count > 0 else {
            self.init(status: DeviceRowState.connection(0), dot: dot)
            return
        }
        guard model == .vibeKey, let vibeKey else {
            self.init(status: DeviceRowState.connection(count), dot: dot)
            return
        }
        let details = [vibeKey.firmware.map { "Firmware \($0)" }, vibeKey.serialNumber.map { "Serial number \($0)" }]
            .compactMap(\.self)
        let info = details.isEmpty ? nil : details.joined(separator: "\n")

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
    let grant: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Input Monitoring needed", systemImage: "exclamationmark.triangle")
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
}
