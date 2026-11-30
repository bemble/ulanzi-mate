import Foundation
import Observation
import UlanziDevices
import UlanziTransport

/// App state shown in the menu: connected devices and the permission status.
@MainActor
@Observable
final class AppModel {
    private(set) var devices = ConnectedDevices()
    private(set) var permissionStatus: InputMonitoringStatus

    private let discovery: any DeviceDiscovery
    private let permission: any InputMonitoringPermission
    private let permissionPollInterval: Duration
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    init(
        discovery: any DeviceDiscovery,
        permission: any InputMonitoringPermission,
        permissionPollInterval: Duration = .seconds(2)
    ) {
        self.discovery = discovery
        self.permission = permission
        self.permissionPollInterval = permissionPollInterval
        permissionStatus = permission.status
    }

    /// Starts watching devices and, while access is missing, the permission.
    func start() {
        guard tasks.isEmpty else { return }
        let matches = Set(DeviceModel.allCases.map(\.hidMatch))
        let events = discovery.events(for: matches)
        tasks.append(Task { [weak self] in
            for await event in events {
                self?.devices.apply(event)
            }
        })
        tasks.append(Task { [weak self] in
            await self?.watchPermission()
        })
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
    }

    /// Number of connected units of `model`.
    func unitCount(for model: DeviceModel) -> Int {
        devices.unitCount(for: model.hidMatch)
    }

    /// What the "Grant access…" button should do.
    enum GrantAction: Equatable {
        case showPrompt
        case openSystemSettings
    }

    /// Shows the macOS prompt the first time; afterwards the user has to go
    /// to System Settings, so the caller opens it.
    func grantAccess() -> GrantAction {
        guard permissionStatus == .undetermined else { return .openSystemSettings }
        permission.request()
        refreshPermission()
        return .showPrompt
    }

    func refreshPermission() {
        permissionStatus = permission.status
    }

    private func watchPermission() async {
        while !Task.isCancelled, permissionStatus != .granted {
            try? await Task.sleep(for: permissionPollInterval)
            refreshPermission()
        }
    }
}
