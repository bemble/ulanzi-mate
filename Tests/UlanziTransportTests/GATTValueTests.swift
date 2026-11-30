import Testing
@testable import UlanziTransport

struct GATTValueTests {
    /// Captured from a real D100H (docs/specs/devices/d100h.md).
    @Test func d100hPnPID() {
        let pnp = GATTValue.pnpID([0x02, 0xF1, 0xFF, 0x82, 0x00, 0x00, 0x00])
        #expect(pnp == .init(vendorIDSource: 2, vendorID: 0xFFF1, productID: 0x0082, version: 0))
    }

    @Test func shortPnPIDIsRejected() {
        #expect(GATTValue.pnpID([0x02, 0xF1, 0xFF, 0x82, 0x00, 0x00]) == nil)
    }

    @Test func batteryLevel() {
        #expect(GATTValue.batteryLevel([0x64]) == 100)
        #expect(GATTValue.batteryLevel([0x00]) == 0)
        #expect(GATTValue.batteryLevel([0x65]) == nil)
        #expect(GATTValue.batteryLevel([]) == nil)
    }

    @Test func strings() {
        #expect(GATTValue.string(Array("5.3".utf8)) == "5.3")
        #expect(GATTValue.string(Array("20250600".utf8) + [0, 0]) == "20250600")
        #expect(GATTValue.string([0x20, 0x00]) == nil)
        #expect(GATTValue.string([0xFF, 0xFE]) == nil)
    }
}
