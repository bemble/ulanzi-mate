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
    var isConnected: Bool
    /// The value is the last known one (device asleep or silent).
    var isStale = false
    var isCharging = false
    /// Smaller second line, e.g. firmware and serial number.
    var detail: String?

    init(status: String, isConnected: Bool, isStale: Bool = false, isCharging: Bool = false, detail: String? = nil) {
        self.status = status
        self.isConnected = isConnected
        self.isStale = isStale
        self.isCharging = isCharging
        self.detail = detail
    }

    init(model: DeviceModel, count: Int, vibeKey: VibeKeyStatus?) {
        guard count > 0 else {
            self.init(status: DeviceRowState.connection(0), isConnected: false)
            return
        }
        guard model == .vibeKey, let vibeKey else {
            self.init(status: DeviceRowState.connection(count), isConnected: true)
            return
        }
        let details = [vibeKey.firmware.map { "Firmware \($0)" }, vibeKey.serialNumber.map { "S/N \($0)" }]
            .compactMap(\.self)
        let detail = details.isEmpty ? nil : details.joined(separator: " · ")

        switch vibeKey.power {
        case .off:
            self.init(status: "Powered off", isConnected: true, detail: detail)
        case .unknown:
            self.init(status: DeviceRowState.connection(count), isConnected: true, detail: detail)
        case .on:
            let status = vibeKey.battery.map(Self.battery) ?? DeviceRowState.connection(count)
            let isCharging = vibeKey.battery.map { $0.isCharging && !$0.isFullyCharged } ?? false
            self.init(status: status, isConnected: true, isStale: vibeKey.isStale, isCharging: isCharging, detail: detail)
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
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Image(systemName: "circle.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(state.isConnected ? .green : .secondary)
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
            }
            if let detail = state.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 16)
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
