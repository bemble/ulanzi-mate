import Testing
import UlanziProtocol

/// Report sequences captured on 2026-11-30 (vibekey.md › Composite interface).
struct VibeKeyCompositeTests {
    private func decode(_ reports: [[UInt8]]) -> [VibeKeyCompositeEvent] {
        var decoder = VibeKeyCompositeDecoder()
        return reports.flatMap { decoder.decode($0) }
    }

    @Test func key1IsCommandH() {
        #expect(decode([
            [0x03, 0x08, 0, 0, 0, 0, 0, 0, 0],
            [0x03, 0x08, 0, 0x0B, 0, 0, 0, 0, 0],
            [0x03, 0x00, 0, 0x0B, 0, 0, 0, 0, 0],
            [0x03, 0x00, 0, 0, 0, 0, 0, 0, 0]
        ]) == [.key(.key1, isDown: true), .key(.key1, isDown: false)])
    }

    @Test(arguments: [(UInt8(0x28), VibeKeyControl.key2), (0x29, .key3), (0x2A, .knobPress)])
    func plainKeys(usage: UInt8, control: VibeKeyControl) {
        #expect(decode([
            [0x03, 0, 0, usage, 0, 0, 0, 0, 0],
            [0x03, 0, 0, 0, 0, 0, 0, 0, 0]
        ]) == [.key(control, isDown: true), .key(control, isDown: false)])
    }

    @Test func repeatedEmptyReportsAreIgnored() {
        #expect(decode([[0x03, 0, 0, 0, 0, 0, 0, 0, 0], [0x03, 0, 0, 0, 0, 0, 0, 0, 0]]).isEmpty)
    }

    @Test func wheelStepsAndRelease() {
        #expect(decode([
            [0x02, 0, 0, 0, 0xFF, 0], [0x02, 0, 0, 0, 0, 0],
            [0x02, 0, 0, 0, 0x01, 0], [0x02, 0, 0, 0, 0, 0]
        ]) == [.knobStep(.knobLeft), .knobStep(.knobRight)])
    }

    @Test func multiStepWheel() {
        #expect(decode([[0x02, 0, 0, 0, 0xFD, 0]]) == Array(repeating: .knobStep(.knobLeft), count: 3))
    }

    @Test func unknownKeyPassesThroughWithItsModifiers() {
        #expect(decode([
            [0x03, 0x02, 0, 0x04, 0, 0, 0, 0, 0], // ⇧A
            [0x03, 0x00, 0, 0, 0, 0, 0, 0, 0]
        ]) == [.otherKey(usage: 0x04, modifiers: 0x02, isDown: true), .otherKey(usage: 0x04, modifiers: 0x02, isDown: false)])
    }

    @Test func plainHIsNotK1() {
        #expect(decode([[0x03, 0, 0, 0x0B, 0, 0, 0, 0, 0]]) == [.otherKey(usage: 0x0B, modifiers: 0, isDown: true)])
    }

    @Test func otherReportsAreUnhandled() {
        #expect(decode([[0x01, 0xE9, 0x00]]) == [.unhandled([0x01, 0xE9, 0x00])])
        #expect(decode([[0x02, 0x01, 0, 0, 0, 0]]) == [.unhandled([0x02, 0x01, 0, 0, 0, 0])])
    }
}
