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
    /// Status of the first connected VibeKey, if a session is open.
    private(set) var vibeKeyStatus: VibeKeyStatus?
    /// Device models that have connected at least once, remembered across launches.
    private(set) var knownModels: Set<DeviceModel>

    /// Opens a session to a discovered VibeKey command interface.
    typealias VibeKeyOpener = @Sendable (DiscoveredDevice.ID) throws -> any VibeKeyMonitor

    private let discovery: any DeviceDiscovery
    private let permission: any InputMonitoringPermission
    private let permissionPollInterval: Duration
    private let openVibeKey: VibeKeyOpener
    private let knownDevicesStore: any KnownDevicesStore
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Attached VibeKey interfaces, in attach order; the first one gets a session.
    @ObservationIgnored private var vibeKeyIDs: [DiscoveredDevice.ID] = []
    @ObservationIgnored private var vibeKey: OpenVibeKey?

    /// An open session. Lifecycle calls go through `commands`, one at a time
    /// and in order, so a wake can never overtake the sleep before it.
    private struct OpenVibeKey {
        let id: DiscoveredDevice.ID
        let commands: AsyncStream<SessionCommand>.Continuation
        let statusTask: Task<Void, Never>
    }

    private enum SessionCommand {
        case hostWillSleep, hostDidWake, close
    }

    init(
        discovery: any DeviceDiscovery,
        permission: any InputMonitoringPermission,
        permissionPollInterval: Duration = .seconds(2),
        knownDevicesStore: any KnownDevicesStore = InMemoryKnownDevicesStore(),
        openVibeKey: @escaping VibeKeyOpener
    ) {
        self.knownDevicesStore = knownDevicesStore
        knownModels = knownDevicesStore.load()
        self.discovery = discovery
        self.permission = permission
        self.permissionPollInterval = permissionPollInterval
        self.openVibeKey = openVibeKey
        permissionStatus = permission.status
    }

    /// Starts watching devices and, while access is missing, the permission.
    func start() {
        guard tasks.isEmpty else { return }
        let matches = Set(DeviceModel.allCases.map(\.hidMatch))
        let events = discovery.events(for: matches)
        tasks.append(Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
        })
        tasks.append(Task { [weak self] in
            await self?.watchPermission()
        })
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        closeVibeKey()
    }

    func hostWillSleep() {
        vibeKey?.commands.yield(.hostWillSleep)
    }

    func hostDidWake() {
        vibeKey?.commands.yield(.hostDidWake)
    }

    // MARK: - Devices

    private func handle(_ event: DiscoveryEvent) {
        devices.apply(event)
        if case let .attached(device) = event, let model = DeviceModel(match: device.match), !knownModels.contains(model) {
            knownModels.insert(model)
            knownDevicesStore.save(knownModels)
        }
        switch event {
        case let .attached(device) where DeviceModel(match: device.match) == .vibeKey:
            if !vibeKeyIDs.contains(device.id) {
                vibeKeyIDs.append(device.id)
            }
        case let .removed(id):
            vibeKeyIDs.removeAll { $0 == id }
            if vibeKey?.id == id {
                closeVibeKey()
            }
        default:
            break
        }
        openVibeKeyIfNeeded()
    }

    private func openVibeKeyIfNeeded() {
        guard vibeKey == nil, let id = vibeKeyIDs.first else { return }
        let monitor: any VibeKeyMonitor
        do {
            monitor = try openVibeKey(id)
        } catch {
            // Can't talk to it (for example, unplugged in the meantime): keep the plain "Connected" row.
            vibeKeyIDs.removeAll { $0 == id }
            return
        }
        let (commands, continuation) = AsyncStream.makeStream(of: SessionCommand.self)
        Task {
            await monitor.start()
            for await command in commands {
                switch command {
                case .hostWillSleep: await monitor.hostWillSleep()
                case .hostDidWake: await monitor.hostDidWake()
                case .close: await monitor.close()
                }
            }
        }
        let statusTask = Task { [weak self] in
            for await status in monitor.statusUpdates {
                self?.vibeKeyStatus = status
            }
        }
        vibeKey = OpenVibeKey(id: id, commands: continuation, statusTask: statusTask)
    }

    private func closeVibeKey() {
        guard let current = vibeKey else { return }
        vibeKey = nil
        vibeKeyStatus = nil
        current.statusTask.cancel()
        current.commands.yield(.close)
        current.commands.finish()
    }

    /// Number of connected units of `model`.
    func unitCount(for model: DeviceModel) -> Int {
        devices.unitCount(for: model.hidMatch)
    }

    /// One dot per known model, in menu order.
    var indicatorDots: [(model: DeviceModel, color: IndicatorColor)] {
        DeviceModel.allCases.filter(knownModels.contains).map { model in
            (model, IndicatorColor.of(model: model, count: unitCount(for: model), vibeKey: vibeKeyStatus))
        }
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
