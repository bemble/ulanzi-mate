import Testing
@testable import UlanziTransport

private let dial = HIDMatch(vendorID: 0xFFF1, productID: 0x0082, usagePage: 0x000C, usage: 0x0001)
private let key = HIDMatch(vendorID: 0xFFF1, productID: 0x00DD, usagePage: 0xFFFC, usage: 0x0001)

private func device(_ id: UInt64, _ match: HIDMatch, location: UInt32? = nil) -> DiscoveredDevice {
    DiscoveredDevice(id: .init(id), match: match, locationID: location)
}

struct ConnectedDevicesTests {
    @Test func startsEmpty() {
        let devices = ConnectedDevices()
        #expect(devices.unitCount(for: dial) == 0)
        #expect(devices.unitCount(for: key) == 0)
    }

    @Test func attachThenRemove() {
        var devices = ConnectedDevices()
        devices.apply(.attached(device(1, dial, location: 10)))
        #expect(devices.unitCount(for: dial) == 1)
        #expect(devices.unitCount(for: key) == 0)

        devices.apply(.removed(.init(1)))
        #expect(devices.unitCount(for: dial) == 0)
    }

    @Test func duplicateAttachIsIdempotent() {
        var devices = ConnectedDevices()
        devices.apply(.attached(device(1, dial, location: 10)))
        devices.apply(.attached(device(1, dial, location: 10)))
        #expect(devices.unitCount(for: dial) == 1)
    }

    @Test func interfacesSharingALocationCountOnce() {
        var devices = ConnectedDevices()
        devices.apply(.attached(device(1, dial, location: 10)))
        devices.apply(.attached(device(2, dial, location: 10)))
        #expect(devices.unitCount(for: dial) == 1)

        // The unit stays connected while one of its interfaces remains.
        devices.apply(.removed(.init(1)))
        #expect(devices.unitCount(for: dial) == 1)
        devices.apply(.removed(.init(2)))
        #expect(devices.unitCount(for: dial) == 0)
    }

    @Test func removingAnUnknownDeviceIsHarmless() {
        var devices = ConnectedDevices()
        devices.apply(.attached(device(1, key, location: 20)))
        devices.apply(.removed(.init(99)))
        #expect(devices.unitCount(for: key) == 1)
    }

    @Test func severalUnitsAreCounted() {
        var devices = ConnectedDevices()
        devices.apply(.attached(device(1, dial, location: 10)))
        devices.apply(.attached(device(2, dial, location: 11)))
        devices.apply(.attached(device(3, key, location: 20)))
        #expect(devices.unitCount(for: dial) == 2)
        #expect(devices.unitCount(for: key) == 1)
    }

    @Test func interfacesWithoutLocationCountSeparately() {
        var devices = ConnectedDevices()
        devices.apply(.attached(device(1, dial)))
        devices.apply(.attached(device(2, dial)))
        #expect(devices.unitCount(for: dial) == 2)
    }

    @Test func fakeDiscoveryDeliversEvents() async {
        let fake = FakeDeviceDiscovery(initial: [.attached(device(1, dial, location: 10))])
        fake.send(.removed(.init(1)))
        fake.finish()

        var devices = ConnectedDevices()
        var seen: [DiscoveryEvent] = []
        for await event in fake.events(for: [dial]) {
            devices.apply(event)
            seen.append(event)
        }
        #expect(seen.count == 2)
        #expect(devices.unitCount(for: dial) == 0)
    }
}
