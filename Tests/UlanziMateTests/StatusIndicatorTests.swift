import AppKit
import Testing
import UlanziDevices
@testable import UlanziMate
import UlanziProtocol
import UlanziTestSupport
import UlanziTransport

private func vibeKey(power: VibeKeyStatus.Power = .on, percent: Int? = nil, stale: Bool = false) -> VibeKeyStatus {
    var status = VibeKeyStatus()
    status.power = power
    status.battery = percent.map { VibeKeyBattery(percent: $0, millivolts: 3700, isCharging: false, isFullyCharged: false) }
    status.isStale = stale
    return status
}

struct IndicatorColorTests {
    @Test func disconnectedIsGray() {
        #expect(IndicatorColor.of(model: .vibeKey, count: 0, vibeKey: nil) == .gray)
        #expect(IndicatorColor.of(model: .d100h, count: 0, vibeKey: nil) == .gray)
    }

    @Test func poweredOffIsGray() {
        #expect(IndicatorColor.of(model: .vibeKey, count: 1, vibeKey: vibeKey(power: .off, percent: 80)) == .gray)
    }

    @Test(arguments: [
        (100, IndicatorColor.green), (31, .green), (30, .yellow), (21, .yellow),
        (20, .orange), (11, .orange), (10, .red), (0, .red),
    ])
    func batteryThresholds(percent: Int, color: IndicatorColor) {
        #expect(IndicatorColor.of(model: .vibeKey, count: 1, vibeKey: vibeKey(percent: percent)) == color)
    }

    @Test func unknownBatteryIsGreen() {
        #expect(IndicatorColor.of(model: .vibeKey, count: 1, vibeKey: nil) == .green)
        #expect(IndicatorColor.of(model: .vibeKey, count: 1, vibeKey: vibeKey(power: .unknown)) == .green)
        #expect(IndicatorColor.of(model: .d100h, count: 1, vibeKey: nil) == .green)
    }

    @Test func staleKeepsBatteryColor() {
        #expect(IndicatorColor.of(model: .vibeKey, count: 1, vibeKey: vibeKey(percent: 25, stale: true)) == .yellow)
    }

    @Test func rowDotMatchesMenuBarDot() {
        for count in [0, 1] {
            for status in [nil, vibeKey(percent: 5), vibeKey(percent: 50), vibeKey(power: .off)] as [VibeKeyStatus?] {
                let row = DeviceRowState(model: .vibeKey, count: count, vibeKey: status)
                #expect(row.dot == IndicatorColor.of(model: .vibeKey, count: count, vibeKey: status))
            }
        }
    }

    @Test func d100hIgnoresVibeKeyBattery() {
        #expect(IndicatorColor.of(model: .d100h, count: 1, vibeKey: vibeKey(percent: 5)) == .green)
    }
}

struct StatusIndicatorImageTests {
    @Test func sizeGrowsOnlyWithDots() {
        let bare = StatusIndicator.size(dotCount: 0)
        let one = StatusIndicator.size(dotCount: 1)
        let two = StatusIndicator.size(dotCount: 2)
        #expect(one.width > bare.width)
        #expect(two.width == one.width)
        #expect(bare.height == StatusIndicator.height && two.height == StatusIndicator.height)
    }

    @Test(arguments: [1, 2, 3, 4])
    func dotsFitTheHeight(count: Int) {
        let diameter = StatusIndicator.dotDiameter(count: count)
        #expect(diameter > 0)
        #expect(CGFloat(count) * diameter + CGFloat(count - 1) * 2 <= StatusIndicator.height)
    }

    @Test func imageIsNotTemplate() {
        let image = StatusIndicator.image(dots: [.green, .gray])
        #expect(!image.isTemplate)
        #expect(image.size == StatusIndicator.size(dotCount: 2))
    }
}

@MainActor
struct KnownDevicesTests {
    private func model(store: InMemoryKnownDevicesStore, discovery: FakeDeviceDiscovery) -> AppModel {
        AppModel(
            discovery: discovery,
            permission: GrantedPermission(),
            knownDevicesStore: store,
            openVibeKey: { _ in throw HIDConnectionError.deviceNotFound }
        )
    }

    @Test func noDotsBeforeAnyDeviceIsSeen() {
        let app = model(store: InMemoryKnownDevicesStore(), discovery: FakeDeviceDiscovery())
        #expect(app.indicatorDots.isEmpty)
    }

    @Test func firstAttachRemembersTheModel() async {
        let store = InMemoryKnownDevicesStore()
        let discovery = FakeDeviceDiscovery()
        let app = model(store: store, discovery: discovery)
        app.start()
        discovery.send(.attached(DiscoveredDevice(id: .init(1), match: DeviceModel.d100h.hidMatch, locationID: 1)))
        await waitUntil { app.indicatorDots.count == 1 }
        #expect(app.indicatorDots.first?.model == .d100h)
        #expect(app.indicatorDots.first?.color == .green)
        #expect(store.stored == [.d100h])

        discovery.send(.removed(.init(1)))
        await waitUntil { app.indicatorDots.first?.color == .gray }
        #expect(app.indicatorDots.count == 1, "a known device keeps its dot, gray, when it goes away")
        app.stop()
    }

    @Test func knownModelsSurviveARestartInMenuOrder() {
        let app = model(store: InMemoryKnownDevicesStore([.d100h, .vibeKey]), discovery: FakeDeviceDiscovery())
        #expect(app.indicatorDots.map(\.model) == [.vibeKey, .d100h])
        #expect(app.indicatorDots.map(\.color) == [.gray, .gray])
    }

    @Test func accessibilityText() {
        let text = MenuBarLabel.accessibilityText([(.vibeKey, .yellow), (.d100h, .gray)])
        #expect(text == "Ulanzi Mate, VibeKey: battery 30 % or less, D100H: off or disconnected")
    }
}

private struct GrantedPermission: InputMonitoringPermission {
    var status: InputMonitoringStatus {
        .granted
    }

    func request() -> Bool {
        true
    }
}
