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
        MenuBarExtra("Ulanzi Mate", systemImage: "dial.medium") {
            MenuContent(model: model)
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
