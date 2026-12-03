import Synchronization
import Testing
import UlanziDevices
@testable import UlanziMate
import UlanziProtocol
import UlanziTestSupport
import UlanziTransport

private final class FakePermission: InputMonitoringPermission, @unchecked Sendable {
    // Only touched from the main actor in these tests.
    var status: InputMonitoringStatus
    var requestCount = 0
    var statusAfterRequest: InputMonitoringStatus

    init(_ status: InputMonitoringStatus, afterRequest: InputMonitoringStatus = .granted) {
        self.status = status
        statusAfterRequest = afterRequest
    }

    func request() -> Bool {
        requestCount += 1
        status = statusAfterRequest
        return status == .granted
    }
}

private func device(_ id: UInt64, _ model: DeviceModel, location: UInt32) -> DiscoveredDevice {
    DiscoveredDevice(id: .init(id), match: model.hidMatch, locationID: location)
}

/// A ``VibeKeyMonitor`` driven by the test. Thread-safe: the model calls it
/// from tasks off the main actor.
private final class FakeVibeKeyMonitor: VibeKeyMonitor {
    let statusUpdates: AsyncStream<VibeKeyStatus>
    let continuation: AsyncStream<VibeKeyStatus>.Continuation
    private let recorded = Mutex<[String]>([])

    init() {
        (statusUpdates, continuation) = AsyncStream.makeStream(of: VibeKeyStatus.self)
    }

    var events: [String] {
        recorded.withLock { $0 }
    }

    func start() async {
        record("start")
    }

    func hostWillSleep() async {
        record("sleep")
    }

    func hostDidWake() async {
        record("wake")
    }

    func close() async {
        record("close")
        continuation.finish()
    }

    /// Set to make ``change(_:)`` fail.
    let changeError = Mutex<VibeKeySettingError?>(nil)

    func change(_ setting: VibeKeySetting) async throws(VibeKeySettingError) {
        record("change \(setting)")
        if let error = changeError.withLock({ $0 }) {
            throw error
        }
    }

    private func record(_ event: String) {
        recorded.withLock { $0.append(event) }
    }
}

/// Opens fake monitors and remembers them by device ID.
private final class FakeOpener: Sendable {
    private let state = Mutex<(monitors: [UInt64: FakeVibeKeyMonitor], failing: Set<UInt64>)>(([:], []))

    var monitors: [UInt64: FakeVibeKeyMonitor] {
        state.withLock { $0.monitors }
    }

    func fail(_ id: UInt64) {
        state.withLock { _ = $0.failing.insert(id) }
    }

    func open(_ id: DiscoveredDevice.ID) throws -> any VibeKeyMonitor {
        try state.withLock { state in
            if state.failing.contains(id.rawValue) {
                throw HIDConnectionError.deviceNotFound
            }
            let monitor = FakeVibeKeyMonitor()
            state.monitors[id.rawValue] = monitor
            return monitor
        }
    }
}

@MainActor
private func makeModel(
    discovery: FakeDeviceDiscovery = FakeDeviceDiscovery(),
    permission: FakePermission = FakePermission(.granted),
    permissionPollInterval: Duration = .seconds(2),
    opener: FakeOpener = FakeOpener(),
    deviceSettingsStore: InMemoryVibeKeyDeviceSettingsStore = InMemoryVibeKeyDeviceSettingsStore()
) -> AppModel {
    AppModel(
        discovery: discovery,
        permission: permission,
        permissionPollInterval: permissionPollInterval,
        deviceSettingsStore: deviceSettingsStore,
        openVibeKey: { try opener.open($0) }
    )
}

@MainActor
struct AppModelTests {
    @Test func countsConnectedDevicesPerModel() async {
        let discovery = FakeDeviceDiscovery(initial: [.attached(device(1, .vibeKey, location: 1))])
        let model = makeModel(discovery: discovery)
        model.start()
        await waitUntil { model.unitCount(for: .vibeKey) == 1 }
        #expect(model.unitCount(for: .d100h) == 0)

        discovery.send(.attached(device(2, .d100h, location: 2)))
        discovery.send(.removed(.init(1)))
        await waitUntil { model.unitCount(for: .vibeKey) == 0 && model.unitCount(for: .d100h) == 1 }
        model.stop()
    }

    @Test func grantPromptsWhenUndetermined() {
        let permission = FakePermission(.undetermined, afterRequest: .granted)
        let model = makeModel(permission: permission)
        #expect(model.grantAccess() == .showPrompt)
        #expect(permission.requestCount == 1)
        #expect(model.permissionStatus == .granted)
    }

    @Test func grantOpensSettingsWhenDenied() {
        let permission = FakePermission(.denied)
        let model = makeModel(permission: permission)
        #expect(model.grantAccess() == .openSystemSettings)
        #expect(permission.requestCount == 0)
    }

    @Test func permissionChangeIsPickedUpWithoutRestart() async {
        let permission = FakePermission(.denied)
        let model = makeModel(permission: permission, permissionPollInterval: .milliseconds(10))
        model.start()
        permission.status = .granted
        await waitUntil { model.permissionStatus == .granted }
        model.stop()
    }

    @Test(arguments: [(0, "Not connected"), (1, "Connected"), (2, "Connected (2)")])
    func connectionText(count: Int, text: String) {
        #expect(DeviceRowState.connection(count) == text)
    }

    // MARK: - VibeKey

    @Test func opensASessionForTheFirstVibeKeyAndShowsItsStatus() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { opener.monitors[7]?.events == ["start"] }

        var status = VibeKeyStatus()
        status.power = .on
        status.firmware = "4.4.2"
        opener.monitors[7]?.continuation.yield(status)
        await waitUntil { model.vibeKeyStatus?.firmware == "4.4.2" }
        model.stop()
    }

    // MARK: - VibeKey device settings (spec 0007)

    @Test func deviceSettingsAreRememberedAcrossLaunches() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let store = InMemoryVibeKeyDeviceSettingsStore(VibeKeyDeviceSettings(ledMode: .on))
        let model = makeModel(discovery: discovery, opener: opener, deviceSettingsStore: store)
        #expect(model.vibeKeyDeviceSettings.ledMode == .on, "last known values before any device")
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { opener.monitors[7] != nil }

        var status = VibeKeyStatus()
        status.power = .on
        status.standbyTimeoutSeconds = 1800
        status.sleepTimeoutSeconds = 3600
        opener.monitors[7]?.continuation.yield(status)
        await waitUntil { model.vibeKeyDeviceSettings.turnOffSeconds == 3600 }
        #expect(store.stored == VibeKeyDeviceSettings(standbySeconds: 1800, turnOffSeconds: 3600, ledMode: .on))

        discovery.send(.removed(.init(7)))
        await waitUntil { model.vibeKeyStatus == nil }
        #expect(model.vibeKeyDeviceSettings.standbySeconds == 1800, "kept while the device is gone")
        model.stop()
    }

    @Test func changesGoToTheSession() async throws {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { opener.monitors[7]?.events == ["start"] }

        try await model.changeVibeKeySetting(.ledMode(.off))
        try await model.restoreVibeKeyFactorySettings()
        #expect(opener.monitors[7]?.events == [
            "start",
            "change ledMode(UlanziProtocol.VibeKeyLEDMode.off)",
            "change standbyTimeout(seconds: 300)",
            "change sleepTimeout(seconds: 3600)",
            "change ledMode(UlanziProtocol.VibeKeyLEDMode.auto)"
        ])
        model.stop()
    }

    @Test func restoreStopsAtTheFirstFailure() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { opener.monitors[7]?.events == ["start"] }
        opener.monitors[7]?.changeError.withLock { $0 = .notConfirmed }

        await #expect(throws: VibeKeySettingError.notConfirmed) { try await model.restoreVibeKeyFactorySettings() }
        #expect(opener.monitors[7]?.events.count == 2)
        model.stop()
    }

    @Test func changeWithoutASessionIsDeviceOff() async {
        let model = makeModel()
        await #expect(throws: VibeKeySettingError.deviceOff) { try await model.changeVibeKeySetting(.ledMode(.on)) }
    }

    @Test func removingTheVibeKeyClosesItsSession() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { opener.monitors[7] != nil }
        opener.monitors[7]?.continuation.yield(VibeKeyStatus())
        await waitUntil { model.vibeKeyStatus != nil }

        discovery.send(.removed(.init(7)))
        await waitUntil { opener.monitors[7]?.events.contains("close") == true }
        #expect(model.vibeKeyStatus == nil)
        model.stop()
    }

    @Test func secondVibeKeyTakesOverWhenTheFirstIsRemoved() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        discovery.send(.attached(device(8, .vibeKey, location: 2)))
        await waitUntil { opener.monitors[7] != nil }
        #expect(opener.monitors[8] == nil, "only the first VibeKey gets a session")

        discovery.send(.removed(.init(7)))
        await waitUntil { opener.monitors[8]?.events == ["start"] }
        model.stop()
    }

    @Test func failingToOpenKeepsThePlainRow() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        opener.fail(7)
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { model.unitCount(for: .vibeKey) == 1 }
        #expect(model.vibeKeyStatus == nil)
        model.stop()
    }

    @Test func sleepAndWakeAreForwarded() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(7, .vibeKey, location: 1)))
        await waitUntil { opener.monitors[7] != nil }
        model.hostWillSleep()
        model.hostDidWake()
        await waitUntil { opener.monitors[7]?.events == ["start", "sleep", "wake"] }
        model.stop()
    }

    @Test func d100hNeverOpensASession() async {
        let discovery = FakeDeviceDiscovery()
        let opener = FakeOpener()
        let model = makeModel(discovery: discovery, opener: opener)
        model.start()
        discovery.send(.attached(device(9, .d100h, location: 3)))
        await waitUntil { model.unitCount(for: .d100h) == 1 }
        #expect(opener.monitors.isEmpty)
        model.stop()
    }
}

struct DeviceRowStateTests {
    private func vibeKey(_ configure: (inout VibeKeyStatus) -> Void) -> VibeKeyStatus {
        var status = VibeKeyStatus()
        configure(&status)
        return status
    }

    private func battery(_ percent: Int, charging: Bool = false, full: Bool = false) -> VibeKeyBattery {
        VibeKeyBattery(percent: percent, millivolts: 3700, isCharging: charging, isFullyCharged: full)
    }

    @Test func notConnected() {
        #expect(DeviceRowState(model: .vibeKey, count: 0, vibeKey: nil).status == "Not connected")
        #expect(DeviceRowState(model: .vibeKey, count: 0, vibeKey: nil).dot == .gray)
    }

    @Test func connectedWithoutSession() {
        #expect(DeviceRowState(model: .vibeKey, count: 1, vibeKey: nil).status == "Connected")
        #expect(DeviceRowState(model: .d100h, count: 2, vibeKey: nil).status == "Connected (2)")
    }

    @Test func d100hIgnoresVibeKeyStatus() {
        let status = vibeKey { $0.power = .off }
        #expect(DeviceRowState(model: .d100h, count: 1, vibeKey: status).status == "Connected")
    }

    @Test func poweredOff() {
        let state = DeviceRowState(model: .vibeKey, count: 1, vibeKey: vibeKey { $0.power = .off })
        #expect(state.status == "Powered off")
    }

    @Test func unknownPowerShowsConnected() {
        #expect(DeviceRowState(model: .vibeKey, count: 1, vibeKey: VibeKeyStatus()).status == "Connected")
    }

    @Test func batteryStates() {
        let onBattery = DeviceRowState(model: .vibeKey, count: 1, vibeKey: vibeKey { $0.power = .on; $0.battery = battery(82) })
        #expect(onBattery.status == "82 %")
        #expect(!onBattery.isCharging)

        let charging = DeviceRowState(
            model: .vibeKey,
            count: 1,
            vibeKey: vibeKey { $0.power = .on; $0.battery = battery(40, charging: true) }
        )
        #expect(charging.status == "40 % · Charging")
        #expect(charging.isCharging)

        let full = DeviceRowState(
            model: .vibeKey,
            count: 1,
            vibeKey: vibeKey { $0.power = .on; $0.battery = battery(100, charging: true, full: true) }
        )
        #expect(full.status == "Charged")
        #expect(!full.isCharging)
    }

    @Test func staleKeepsLastValueDimmed() {
        let state = DeviceRowState(model: .vibeKey, count: 1, vibeKey: vibeKey {
            $0.power = .on
            $0.battery = battery(60)
            $0.isStale = true
        })
        #expect(state.status == "60 %")
        #expect(state.isStale)
    }

    @Test func infoShowsFirmwareAndSerial() {
        let state = DeviceRowState(model: .vibeKey, count: 1, vibeKey: vibeKey {
            $0.power = .on
            $0.firmware = "4.4.2"
            $0.serialNumber = "C4D35I018U3677605"
        })
        #expect(state.info == "Firmware 4.4.2\nSerial number C4D35I018U3677605")
        #expect(DeviceRowState(model: .vibeKey, count: 1, vibeKey: VibeKeyStatus()).info == nil)
    }
}
