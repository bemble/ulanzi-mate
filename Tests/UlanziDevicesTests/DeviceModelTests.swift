import Testing
@testable import UlanziDevices
import UlanziTransport

struct DeviceModelTests {
    @Test func vibeKeyMatchesSpec() {
        let match = DeviceModel.vibeKey.hidMatch
        #expect(match == HIDMatch(vendorID: 0xFFF1, productID: 0x00DD, usagePage: 0xFFFC, usage: 0x0001))
    }

    @Test func d100hMatchesSpec() {
        let match = DeviceModel.d100h.hidMatch
        #expect(match == HIDMatch(vendorID: 0xFFF1, productID: 0x0082, usagePage: 0x000C, usage: 0x0001))
    }

    @Test func matchesAreUnique() {
        let matches = Set(DeviceModel.allCases.map(\.hidMatch))
        #expect(matches.count == DeviceModel.allCases.count)
    }

    @Test(arguments: DeviceModel.allCases)
    func modelRoundTripsThroughMatch(model: DeviceModel) {
        #expect(DeviceModel(match: model.hidMatch) == model)
    }

    @Test func unknownMatchHasNoModel() {
        let other = HIDMatch(vendorID: 0xFFF1, productID: 0x0082, usagePage: 0x0001, usage: 0x0006)
        #expect(DeviceModel(match: other) == nil)
    }

    @Test func displayNames() {
        #expect(DeviceModel.vibeKey.displayName == "VibeKey")
        #expect(DeviceModel.d100h.displayName == "D100H")
    }
}
