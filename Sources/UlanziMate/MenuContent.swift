import AppKit
import SwiftUI
import UlanziDevices

/// The window shown from the menu-bar icon.
struct MenuContent: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Devices")
                .font(.headline)
            ForEach(DeviceModel.allCases) { device in
                DeviceRow(name: device.displayName, count: model.unitCount(for: device))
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

struct DeviceRow: View {
    let name: String
    let count: Int

    var body: some View {
        HStack {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(count > 0 ? .green : .secondary)
            Text(name)
            Spacer()
            Text(Self.status(for: count))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    static func status(for count: Int) -> String {
        switch count {
        case 0: "Not connected"
        case 1: "Connected"
        default: "Connected (\(count))"
        }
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
