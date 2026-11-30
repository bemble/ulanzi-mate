import Testing
import UlanziDevices
@testable import UlanziMate
import UlanziTestSupport
import UlanziTransport

private struct GrantedPermission: InputMonitoringPermission {
    var status: InputMonitoringStatus {
        .granted
    }

    func request() -> Bool {
        true
    }
}

@MainActor
private func makeModel(
    known: Set<DeviceModel> = [],
    discovery: FakeDeviceDiscovery = FakeDeviceDiscovery(),
    bluetooth: FakeBLEBatteryReader
) -> AppModel {
    AppModel(
        discovery: discovery,
        permission: GrantedPermission(),
        knownDevicesStore: InMemoryKnownDevicesStore(known),
        bluetooth: bluetooth,
        openVibeKey: { _ in throw HIDConnectionError.deviceNotFound }
    )
}

private let d100hAttached = DiscoveryEvent.attached(DiscoveredDevice(id: .init(9), match: DeviceModel.d100h.hidMatch, locationID: 3))

@MainActor
struct D100HBluetoothTests {
    @Test func bluetoothNeverStartsForVibeKeyOnlyUsers() async {
        let bluetooth = FakeBLEBatteryReader()
        let discovery = FakeDeviceDiscovery()
        let model = makeModel(known: [.vibeKey], discovery: discovery, bluetooth: bluetooth)
        model.start()
        discovery.send(.attached(DiscoveredDevice(id: .init(1), match: DeviceModel.vibeKey.hidMatch, locationID: 1)))
        await waitUntil { model.unitCount(for: .vibeKey) == 1 }
        #expect(bluetooth.startedProductIDs.isEmpty)
        #expect(!model.needsBluetoothAccess)
        model.stop()
    }

    @Test func startsWhenAD100HIsKnownAtLaunch() {
        let bluetooth = FakeBLEBatteryReader()
        let model = makeModel(known: [.d100h], bluetooth: bluetooth)
        model.start()
        #expect(bluetooth.startedProductIDs == [0x0082])
        model.stop()
    }

    @Test func startsOnFirstD100HAndRefreshesOnEachAttach() async {
        let bluetooth = FakeBLEBatteryReader()
        let discovery = FakeDeviceDiscovery()
        let model = makeModel(discovery: discovery, bluetooth: bluetooth)
        model.start()
        #expect(bluetooth.startedProductIDs.isEmpty)
        discovery.send(d100hAttached)
        await waitUntil { bluetooth.startedProductIDs == [0x0082] }
        await waitUntil { bluetooth.refreshCount == 1 }
        model.stop()
    }

    @Test func batteryAndInfoReachTheModel() async {
        let bluetooth = FakeBLEBatteryReader()
        let model = makeModel(known: [.d100h], bluetooth: bluetooth)
        model.start()
        bluetooth.send(.init(access: .granted, device: .init(batteryPercent: 18, serialNumber: "20250600", firmwareRevision: "5.3")))
        await waitUntil { model.d100hInfo?.batteryPercent == 18 }
        #expect(model.bluetoothAccess == .granted)
        model.stop()
    }

    @Test func deniedAccessShowsTheNotice() async {
        let bluetooth = FakeBLEBatteryReader()
        let model = makeModel(known: [.d100h], bluetooth: bluetooth)
        model.start()
        bluetooth.send(.init(access: .denied, device: nil))
        await waitUntil { model.needsBluetoothAccess }
        model.stop()
    }
}

struct D100HRowTests {
    @Test func batteryShownWithDotColor() {
        let info = BLEDeviceInfo(batteryPercent: 18, serialNumber: "20250600", firmwareRevision: "5.3")
        let state = DeviceRowState(model: .d100h, count: 1, vibeKey: nil, d100h: info)
        #expect(state.status == "18 %")
        #expect(state.dot == .orange)
        #expect(state.info == "Firmware 5.3\nSerial number 20250600")
    }

    @Test func noBatteryFallsBackToConnectedGreen() {
        let state = DeviceRowState(model: .d100h, count: 1, vibeKey: nil, d100h: nil)
        #expect(state.status == "Connected")
        #expect(state.dot == .green)
        #expect(state.info == nil)
    }

    @Test func disconnectedIgnoresStaleBluetoothInfo() {
        let state = DeviceRowState(model: .d100h, count: 0, vibeKey: nil, d100h: .init(batteryPercent: 80))
        #expect(state.status == "Not connected")
        #expect(state.dot == .gray)
    }

    @Test(arguments: [(100, IndicatorColor.green), (30, .yellow), (20, .orange), (10, .red)])
    func dotFollowsBatteryThresholds(percent: Int, color: IndicatorColor) {
        #expect(IndicatorColor.of(model: .d100h, count: 1, vibeKey: nil, d100h: .init(batteryPercent: percent)) == color)
    }

    @Test func vibeKeyIgnoresD100HInfo() {
        #expect(IndicatorColor.of(model: .vibeKey, count: 1, vibeKey: nil, d100h: .init(batteryPercent: 5)) == .green)
    }
}
