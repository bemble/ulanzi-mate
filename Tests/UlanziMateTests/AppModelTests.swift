import Testing
import UlanziDevices
@testable import UlanziMate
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

/// Waits until `condition` holds, or fails after `timeout`.
@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    _ condition: @MainActor () -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) async {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("Condition not met within \(timeout)", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
}

@MainActor
struct AppModelTests {
    @Test func countsConnectedDevicesPerModel() async {
        let discovery = FakeDeviceDiscovery(initial: [.attached(device(1, .vibeKey, location: 1))])
        let model = AppModel(discovery: discovery, permission: FakePermission(.granted))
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
        let model = AppModel(discovery: FakeDeviceDiscovery(), permission: permission)
        #expect(model.grantAccess() == .showPrompt)
        #expect(permission.requestCount == 1)
        #expect(model.permissionStatus == .granted)
    }

    @Test func grantOpensSettingsWhenDenied() {
        let permission = FakePermission(.denied)
        let model = AppModel(discovery: FakeDeviceDiscovery(), permission: permission)
        #expect(model.grantAccess() == .openSystemSettings)
        #expect(permission.requestCount == 0)
    }

    @Test func permissionChangeIsPickedUpWithoutRestart() async {
        let permission = FakePermission(.denied)
        let model = AppModel(
            discovery: FakeDeviceDiscovery(),
            permission: permission,
            permissionPollInterval: .milliseconds(10)
        )
        model.start()
        permission.status = .granted
        await waitUntil { model.permissionStatus == .granted }
        model.stop()
    }

    @Test(arguments: [(0, "Not connected"), (1, "Connected"), (2, "Connected (2)")])
    func rowStatusText(count: Int, text: String) {
        #expect(DeviceRow.status(for: count) == text)
    }
}
