import SwiftUI
import UlanziTransport

@main
struct UlanziMateApp: App {
    /// The app struct is created once, so the model lives for the whole session.
    private let model: AppModel

    init() {
        let model = AppModel(
            discovery: IOKitDeviceDiscovery(),
            permission: SystemInputMonitoringPermission()
        )
        // Start now (not when the menu first opens) so the state is already correct.
        model.start()
        self.model = model
    }

    var body: some Scene {
        MenuBarExtra("Ulanzi Mate", systemImage: "dial.medium") {
            MenuContent(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}
