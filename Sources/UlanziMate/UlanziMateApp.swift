import AppKit
import SwiftUI
import UlanziActions
import UlanziDevices
import UlanziTransport

@main
struct UlanziMateApp: App {
    /// The app struct is created once, so the model lives for the whole session.
    private let model: AppModel
    private let input: InputController

    init() {
        let connector = IOKitHIDConnector()
        let input = InputController(
            store: MappingStore(url: MappingStore.defaultURL),
            accessibility: SystemAccessibilityPermission(),
            poster: CGEventPoster(),
            d100h: InputController.D100HInput(
                open: { id in try connector.open(id, exclusive: false) },
                filter: CGEventSenderFilter(),
                senders: {
                    let match = DeviceModel.d100h.hidMatch
                    return HIDEventServices.registryIDs(vendorID: match.vendorID, productID: match.productID)
                }
            ),
            openInput: { id in try connector.open(id, exclusive: true) }
        )
        let model = AppModel(
            discovery: IOKitDeviceDiscovery(),
            permission: SystemInputMonitoringPermission(),
            knownDevicesStore: UserDefaultsKnownDevicesStore(),
            deviceSettingsStore: UserDefaultsVibeKeyDeviceSettingsStore(),
            bluetooth: CoreBluetoothBatteryReader(),
            input: input,
            openVibeKey: { id in
                try VibeKeySession(connection: connector.open(id), clock: ContinuousClock())
            }
        )
        // Start now (not when the menu first opens) so the state is already correct.
        model.start()
        SystemEvents.forward(to: model, input: input)
        self.model = model
        self.input = input
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model, input: input)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Ulanzi Mate Settings", id: SettingsView.windowID) {
            SettingsView(model: model, input: input)
        }
        .windowResizability(.contentMinSize)

        Window("About Ulanzi Mate", id: AboutView.windowID) {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}

/// Forwards Mac sleep, wake and quit to the model.
@MainActor
enum SystemEvents {
    private static var observers: [NSObjectProtocol] = []

    static func forward(to model: AppModel, input: InputController) {
        let workspace = NSWorkspace.shared.notificationCenter
        input.setFrontmost(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        observers = [
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bundleID = app?.bundleIdentifier
                MainActor.assumeIsolated { input.setFrontmost(bundleID) }
            },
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
