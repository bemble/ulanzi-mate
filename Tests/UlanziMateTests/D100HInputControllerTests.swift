import Foundation
import Synchronization
import Testing
import UlanziActions
@testable import UlanziMate
import UlanziTestSupport
import UlanziTransport

private let d100hID = DiscoveredDevice.ID(82)
private let playPauseOnPaste = MappingSet(global: Profile(behaviors: [.d100hLeftTopPress: .function(.playPause)]))

@MainActor
private final class FakeFilter: EventSenderFilter {
    private(set) var dropped: Set<UInt64> = []
    private(set) var calls = 0

    func drop(senders: Set<UInt64>) -> Bool {
        calls += 1
        dropped = senders
        return true
    }
}

/// The D100H's event services, as the lookup would return them.
private final class Services: Sendable {
    private let ids = Mutex<Set<UInt64>>([0x1_000A_66EA])

    var current: Set<UInt64> {
        get { ids.withLock { $0 } }
        set { ids.withLock { $0 = newValue } }
    }
}

@MainActor
private struct Harness {
    let controller: InputController
    let connector = FakeHIDConnector()
    let filter = FakeFilter()
    let services = Services()
    let poster = RecordingEventPoster()
    let accessibility: FakeAccessibilityPermission

    init(granted: Bool = true) {
        let (connector, services) = (connector, services)
        accessibility = FakeAccessibilityPermission(granted: granted)
        controller = InputController(
            store: nil, accessibility: accessibility, poster: poster, pollInterval: .milliseconds(10),
            d100h: InputController.D100HInput(
                open: { try connector.open($0, exclusive: false) },
                filter: filter,
                senders: { services.current }
            ),
            openInput: { try connector.open($0, exclusive: true) }
        )
    }
}

@MainActor
struct D100HInputControllerTests {
    @Test func leavesTheD100HAloneWithoutOverrides() {
        let harness = Harness()
        harness.controller.setD100HInput(d100hID)
        harness.controller.update(.d100h, MappingSet(global: Profile(behaviors: [.d100hDialPress: .factory])))
        #expect(harness.filter.calls == 0)
        #expect(harness.connector.connection(for: d100hID) == nil)
        #expect(!harness.controller.isOverridingD100H)
    }

    @Test func filtersItsEventsWhileOverridingAndStopsWhenBackToFactory() throws {
        let harness = Harness()
        harness.controller.setD100HInput(d100hID)
        harness.controller.update(.d100h, playPauseOnPaste)
        #expect(harness.controller.isOverridingD100H)
        #expect(harness.filter.dropped == [0x1_000A_66EA])
        #expect(harness.connector.connection(for: d100hID) != nil)

        harness.controller.update(.d100h, MappingSet())
        #expect(!harness.controller.isOverridingD100H)
        #expect(harness.filter.dropped.isEmpty)
        #expect(try #require(harness.connector.connection(for: d100hID)).isClosed)
    }

    @Test func vibeKeyMappingsDontTouchTheD100H() {
        let harness = Harness()
        harness.controller.setD100HInput(d100hID)
        harness.controller.updateVibeKey(MappingSet(global: Profile(behaviors: [.key2Press: .disabled])))
        #expect(harness.filter.calls == 0)
        #expect(!harness.controller.isOverridingD100H)
    }

    @Test func withoutAccessibilityNothingIsFiltered() {
        let harness = Harness(granted: false)
        harness.controller.setD100HInput(d100hID)
        harness.controller.update(.d100h, playPauseOnPaste)
        #expect(harness.filter.calls == 0)
        #expect(harness.controller.needsAccessibility)
    }

    @Test func waitsForTheEventServiceToAppear() async {
        let harness = Harness()
        harness.services.current = []
        harness.controller.setD100HInput(d100hID)
        harness.controller.update(.d100h, playPauseOnPaste)
        #expect(!harness.controller.isOverridingD100H)
        harness.services.current = [0x1_000A_7883]
        await waitUntil { harness.controller.isOverridingD100H }
        #expect(harness.filter.dropped == [0x1_000A_7883])
    }

    @Test func reconnectingFiltersTheNewService() {
        let harness = Harness()
        harness.controller.update(.d100h, playPauseOnPaste)
        harness.controller.setD100HInput(d100hID)
        harness.controller.setD100HInput(nil)
        #expect(!harness.controller.isOverridingD100H)
        #expect(harness.filter.dropped.isEmpty)

        harness.services.current = [0x1_000A_7883]
        harness.controller.setD100HInput(DiscoveredDevice.ID(83))
        #expect(harness.controller.isOverridingD100H)
        #expect(harness.filter.dropped == [0x1_000A_7883])
    }

    @Test func reportsBecomeActionsAndFactoryIsRecreated() async throws {
        let harness = Harness()
        harness.controller.setD100HInput(d100hID)
        harness.controller.update(.d100h, playPauseOnPaste)
        let connection = try #require(harness.connector.connection(for: d100hID))

        // Left-top (mapped to Play/Pause), right-bottom (factory ⌘Z), one dial step right (factory volume up).
        for bytes: [UInt8] in [
            [1, 0x08, 0, 0, 0, 0, 0, 0, 0], [1, 0x08, 0, 0x19, 0, 0, 0, 0, 0], [1, 0, 0, 0x19, 0, 0, 0, 0, 0], [1, 0, 0, 0, 0, 0, 0, 0, 0],
            [1, 0x08, 0, 0x1D, 0, 0, 0, 0, 0], [1, 0, 0, 0, 0, 0, 0, 0, 0],
            [2, 0xE9, 0], [2, 0, 0]
        ] {
            connection.receive(HIDInputReport(reportID: UInt32(bytes[0]), bytes: bytes))
        }
        await waitUntil { harness.poster.posted.count == 4 }
        #expect(harness.poster.posted == [
            .function(.playPause),
            .key(keyCode: 6, modifiers: .command, isDown: true), .key(keyCode: 6, modifiers: .command, isDown: false),
            .function(.volumeUp)
        ])
        harness.controller.stop()
    }
}
