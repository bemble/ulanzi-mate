import AppKit
import SwiftUI
import UlanziDevices
import UlanziTransport

@main
struct UlanziMateApp: App {
    /// The app struct is created once, so the model lives for the whole session.
    private let model: AppModel

    init() {
        let connector = IOKitHIDConnector()
        let model = AppModel(
            discovery: IOKitDeviceDiscovery(),
            permission: SystemInputMonitoringPermission(),
            knownDevicesStore: UserDefaultsKnownDevicesStore(),
            bluetooth: CoreBluetoothBatteryReader(),
            openVibeKey: { id in
                try VibeKeySession(connection: connector.open(id), clock: ContinuousClock())
            }
        )
        // Start now (not when the menu first opens) so the state is already correct.
        model.start()
        SystemEvents.forward(to: model)
        self.model = model
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Forwards Mac sleep, wake and quit to the model.
@MainActor
enum SystemEvents {
    private static var observers: [NSObjectProtocol] = []

    static func forward(to model: AppModel) {
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { model.hostWillSleep() }
            },
            workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { model.hostDidWake() }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { model.stop() }
            }
        ]
    }
}

/// The menu-bar icon: the dial plus one status dot per known device.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        let dots = model.indicatorDots
        Image(nsImage: StatusIndicator.image(dots: dots.map(\.color)))
            .accessibilityLabel(Self.accessibilityText(dots))
    }

    static func accessibilityText(_ dots: [(model: DeviceModel, color: IndicatorColor)]) -> String {
        let parts = dots.map { "\($0.model.displayName): \($0.color.accessibilityName)" }
        return (["Ulanzi Mate"] + parts).joined(separator: ", ")
    }
}
