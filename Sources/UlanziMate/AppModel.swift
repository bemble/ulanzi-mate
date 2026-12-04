import Foundation
import Observation
import UlanziDevices
import UlanziProtocol
import UlanziTransport

/// App state shown in the menu: connected devices and the permission status.
@MainActor
@Observable
final class AppModel {
    private(set) var devices = ConnectedDevices()
    private(set) var permissionStatus: InputMonitoringStatus
    /// Status of the first connected VibeKey, if a session is open.
    private(set) var vibeKeyStatus: VibeKeyStatus?
    /// The VibeKey's own settings as last reported, kept across launches (spec 0007).
    private(set) var vibeKeyDeviceSettings: VibeKeyDeviceSettings
    /// Device models that have connected at least once, remembered across launches.
    private(set) var knownModels: Set<DeviceModel>
    /// Battery and device information of the D100H, read over Bluetooth LE.
    private(set) var d100hInfo: BLEDeviceInfo?
    /// The Bluetooth permission, once reading has started (only after a D100H was seen).
    private(set) var bluetoothAccess: BluetoothAccess?

    /// Opens a session to a discovered VibeKey command interface.
    typealias VibeKeyOpener = @Sendable (DiscoveredDevice.ID) throws -> any VibeKeyMonitor

    private let discovery: any DeviceDiscovery
    private let permission: any InputMonitoringPermission
    private let permissionPollInterval: Duration
    private let openVibeKey: VibeKeyOpener
    private let knownDevicesStore: any KnownDevicesStore
    private let deviceSettingsStore: any VibeKeyDeviceSettingsStore
    private let bluetooth: any BLEBatteryReader
    /// Receives the VibeKey's composite interface, to override its controls.
    private let input: InputController?
    @ObservationIgnored private var vibeKeyInputIDs: [DiscoveredDevice.ID] = []
    /// Attached D100H units, in attach order; the first one can be overridden.
    @ObservationIgnored private var d100hIDs: [DiscoveredDevice.ID] = []
    @ObservationIgnored private var bluetoothTask: Task<Void, Never>?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    /// Attached VibeKey interfaces, in attach order; the first one gets a session.
    @ObservationIgnored private var vibeKeyIDs: [DiscoveredDevice.ID] = []
    @ObservationIgnored private var vibeKey: OpenVibeKey?

    /// An open session. Lifecycle calls go through `commands`, one at a time
    /// and in order, so a wake can never overtake the sleep before it.
    private struct OpenVibeKey {
        let id: DiscoveredDevice.ID
        let monitor: any VibeKeyMonitor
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
        deviceSettingsStore: any VibeKeyDeviceSettingsStore = InMemoryVibeKeyDeviceSettingsStore(),
        bluetooth: any BLEBatteryReader = FakeBLEBatteryReader(),
        input: InputController? = nil,
        openVibeKey: @escaping VibeKeyOpener
    ) {
        self.input = input
        self.knownDevicesStore = knownDevicesStore
        self.bluetooth = bluetooth
        knownModels = knownDevicesStore.load()
        self.deviceSettingsStore = deviceSettingsStore
        vibeKeyDeviceSettings = deviceSettingsStore.load()
        self.discovery = discovery
        self.permission = permission
        self.permissionPollInterval = permissionPollInterval
        self.openVibeKey = openVibeKey
        permissionStatus = permission.status
    }

    /// Starts watching devices and, while access is missing, the permission.
    func start() {
        guard tasks.isEmpty else { return }
        let matches = Set(DeviceModel.allCases.map(\.hidMatch) + [DeviceModel.vibeKeyInputMatch])
        let events = discovery.events(for: matches)
        tasks.append(Task { [weak self] in
            for await event in events {
                self?.handle(event)
            }
        })
        tasks.append(Task { [weak self] in
            await self?.watchPermission()
        })
        startBluetoothIfNeeded()
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        bluetoothTask?.cancel()
        bluetoothTask = nil
        closeVibeKey()
        input?.stop()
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
        if case let .attached(device) = event, let model = DeviceModel(match: device.match) {
            if !knownModels.contains(model) {
                knownModels.insert(model)
                knownDevicesStore.save(knownModels)
            }
            if model == .d100h {
                startBluetoothIfNeeded()
                bluetooth.refresh()
            }
        }
        track(event)
        openVibeKeyIfNeeded()
        input?.setVibeKeyInput(vibeKeyInputIDs.first)
        input?.setD100HInput(d100hIDs.first)
    }

    /// Keeps the attached VibeKey interfaces and D100H units, in attach order.
    private func track(_ event: DiscoveryEvent) {
        switch event {
        case let .attached(device) where device.match == DeviceModel.vibeKeyInputMatch:
            vibeKeyInputIDs.append(device.id)
        case let .attached(device) where DeviceModel(match: device.match) == .vibeKey:
            if !vibeKeyIDs.contains(device.id) {
                vibeKeyIDs.append(device.id)
            }
        case let .attached(device) where DeviceModel(match: device.match) == .d100h:
            if !d100hIDs.contains(device.id) {
                d100hIDs.append(device.id)
            }
        case let .removed(id):
            vibeKeyIDs.removeAll { $0 == id }
            vibeKeyInputIDs.removeAll { $0 == id }
            d100hIDs.removeAll { $0 == id }
            if vibeKey?.id == id {
                closeVibeKey()
            }
        default:
            break
        }
    }

    // MARK: - D100H over Bluetooth

    /// Starts reading the D100H battery, only once a D100H has been seen
    /// (this is what triggers the macOS Bluetooth prompt).
    private func startBluetoothIfNeeded() {
        guard bluetoothTask == nil, knownModels.contains(.d100h) else { return }
        let match = DeviceModel.d100h.hidMatch
        let updates = bluetooth.updates(vendorID: match.vendorID, productID: match.productID)
        bluetoothTask = Task { [weak self] in
            for await update in updates {
                self?.bluetoothAccess = update.access
                self?.d100hInfo = update.device
            }
        }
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
                self?.remember(status)
            }
        }
        vibeKey = OpenVibeKey(id: id, monitor: monitor, commands: continuation, statusTask: statusTask)
    }

    private func closeVibeKey() {
        guard let current = vibeKey else { return }
        vibeKey = nil
        vibeKeyStatus = nil
        current.statusTask.cancel()
        current.commands.yield(.close)
        current.commands.finish()
    }

    // MARK: - VibeKey device settings

    /// Writes one setting to the VibeKey; the device confirms it or the call throws.
    func changeVibeKeySetting(_ setting: VibeKeySetting) async throws(VibeKeySettingError) {
        guard let monitor = vibeKey?.monitor else { throw .deviceOff }
        try await monitor.change(setting)
    }

    /// Sets every setting back to its factory value, one at a time; stops at the first failure.
    func restoreVibeKeyFactorySettings() async throws(VibeKeySettingError) {
        for setting in DeviceSettingsEditor.factory {
            try await changeVibeKeySetting(setting)
        }
    }

    private func remember(_ status: VibeKeyStatus) {
        let updated = vibeKeyDeviceSettings.merging(status)
        guard updated != vibeKeyDeviceSettings else { return }
        vibeKeyDeviceSettings = updated
        deviceSettingsStore.save(updated)
    }

    /// Number of connected units of `model`.
    func unitCount(for model: DeviceModel) -> Int {
        devices.unitCount(for: model.hidMatch)
    }

    /// One dot per known model, in menu order.
    var indicatorDots: [(model: DeviceModel, color: IndicatorColor)] {
        DeviceModel.allCases.filter(knownModels.contains).map { model in
            (model, IndicatorColor.of(model: model, count: unitCount(for: model), vibeKey: vibeKeyStatus, d100h: d100hInfo))
        }
    }

    /// The Bluetooth notice shows only when a D100H is known and access is refused.
    var needsBluetoothAccess: Bool {
        knownModels.contains(.d100h) && bluetoothAccess == .denied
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
