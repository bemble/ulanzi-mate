import Foundation
import Synchronization
import Testing
import UlanziActions
@testable import UlanziMate
import UlanziTestSupport
import UlanziTransport

private let inputID = DiscoveredDevice.ID(42)
private let save = Shortcut(keyCode: 1, modifiers: .command)
private let overriding = MappingSet(global: Profile(behaviors: [.key2Press: .shortcut(save)]))

/// Records which interfaces were opened (always exclusively in the app).
private final class Opener: Sendable {
    let connector = FakeHIDConnector()
    private let count = Mutex(0)

    var openCount: Int {
        count.withLock { $0 }
    }

    func open(_ id: DiscoveredDevice.ID) throws -> any HIDConnection {
        count.withLock { $0 += 1 }
        return try connector.open(id, exclusive: true)
    }
}

@MainActor
private struct Harness {
    let controller: InputController
    let opener = Opener()
    let poster = RecordingEventPoster()
    let accessibility: FakeAccessibilityPermission

    init(granted: Bool = true, store: MappingStore? = nil) {
        let opener = opener
        accessibility = FakeAccessibilityPermission(granted: granted)
        controller = InputController(
            store: store, accessibility: accessibility, poster: poster, pollInterval: .milliseconds(10),
            openInput: { try opener.open($0) }
        )
    }
}

@MainActor
struct InputControllerTests {
    @Test func neverOpensTheDeviceWithoutOverrides() {
        let harness = Harness()
        let (controller, opener, accessibility) = (harness.controller, harness.opener, harness.accessibility)
        controller.setVibeKeyInput(inputID)
        controller.updateVibeKey(MappingSet(global: Profile(behaviors: [.key1Press: .factory])))
        #expect(opener.openCount == 0)
        #expect(!controller.isOverriding)
        #expect(accessibility.requestCount == 0)
    }

    @Test func seizesWithAnOverrideAndReleasesWhenBackToFactory() throws {
        let harness = Harness()
        let (controller, opener) = (harness.controller, harness.opener)
        controller.setVibeKeyInput(inputID)
        controller.updateVibeKey(overriding)
        #expect(controller.isOverriding)
        #expect(opener.openCount == 1)

        controller.updateVibeKey(MappingSet())
        #expect(!controller.isOverriding)
        #expect(try #require(opener.connector.connection(for: inputID)).isClosed)
    }

    @Test func withoutAccessibilityKeepsFactoryAndAsks() async {
        let harness = Harness(granted: false)
        let (controller, opener, accessibility) = (harness.controller, harness.opener, harness.accessibility)
        controller.setVibeKeyInput(inputID)
        controller.updateVibeKey(overriding)
        #expect(!controller.isOverriding)
        #expect(controller.needsAccessibility)
        #expect(accessibility.requestCount == 1)

        accessibility.isGranted = true
        await waitUntil { controller.isOverriding }
        #expect(opener.openCount == 1)
        #expect(!controller.needsAccessibility)
    }

    @Test func releasesWhenTheDeviceGoesAway() throws {
        let harness = Harness()
        let (controller, opener) = (harness.controller, harness.opener)
        controller.updateVibeKey(overriding)
        #expect(opener.openCount == 0)
        controller.setVibeKeyInput(inputID)
        #expect(controller.isOverriding)
        controller.setVibeKeyInput(nil)
        #expect(!controller.isOverriding)
        #expect(try #require(opener.connector.connection(for: inputID)).isClosed)
    }

    @Test func reportsBecomeShortcutsAndFactoryEvents() async throws {
        let harness = Harness()
        let (controller, opener, poster) = (harness.controller, harness.opener, harness.poster)
        controller.setVibeKeyInput(inputID)
        controller.updateVibeKey(overriding)
        let connection = try #require(opener.connector.connection(for: inputID))

        // K2 (mapped to ⌘S), then K3 (factory Escape), then one knob step left (factory scroll).
        for bytes: [UInt8] in [
            [3, 0, 0, 0x28, 0, 0, 0, 0, 0], [3, 0, 0, 0, 0, 0, 0, 0, 0],
            [3, 0, 0, 0x29, 0, 0, 0, 0, 0], [3, 0, 0, 0, 0, 0, 0, 0, 0],
            [2, 0, 0, 0, 0xFF, 0], [2, 0, 0, 0, 0, 0]
        ] {
            connection.receive(HIDInputReport(reportID: UInt32(bytes[0]), bytes: bytes))
        }
        await waitUntil { poster.posted.count == 5 }
        #expect(poster.posted == [
            .key(keyCode: 1, modifiers: .command, isDown: true), .key(keyCode: 1, modifiers: .command, isDown: false),
            .key(keyCode: 53, modifiers: [], isDown: true), .key(keyCode: 53, modifiers: [], isDown: false),
            .scroll(lines: -1)
        ])
        controller.stop()
    }

    @Test func mappingsArePersisted() {
        let url = FileManager.default.temporaryDirectory.appending(path: "ulanzi-mate-\(UUID().uuidString)/mappings.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = MappingStore(url: url)
        let first = Harness(store: store).controller
        first.updateVibeKey(overriding)

        let second = Harness(store: store).controller
        #expect(second.vibeKeyMappings == overriding)
    }
}
