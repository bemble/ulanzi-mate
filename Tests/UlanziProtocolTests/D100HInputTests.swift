import Testing
import UlanziProtocol

struct D100HInputTests {
    private func decode(_ reports: [[UInt8]]) -> [D100HEvent] {
        var decoder = D100HDecoder()
        return reports.flatMap { decoder.decode($0) }
    }

    @Test func mediaKeyGoesDownThenUp() {
        #expect(decode([D100HCaptures.previous, D100HCaptures.released]) == [
            .key(.topLeft, isDown: true), .key(.topLeft, isDown: false)
        ])
        #expect(decode([D100HCaptures.playPause, D100HCaptures.released]) == [
            .key(.topMiddle, isDown: true), .key(.topMiddle, isDown: false)
        ])
    }

    @Test func dialPressIsAKeyWithInstantRelease() {
        #expect(decode([D100HCaptures.mute, D100HCaptures.released]) == [
            .key(.dialPress, isDown: true), .key(.dialPress, isDown: false)
        ])
    }

    @Test func dialTurnIsOneStepPerPressAndReleaseIsSilent() {
        let reports = [
            D100HCaptures.volumeUp,
            D100HCaptures.released,
            D100HCaptures.volumeUp,
            D100HCaptures.released,
            D100HCaptures.volumeDown,
            D100HCaptures.released
        ]
        #expect(decode(reports) == [.dialStep(.dialRight), .dialStep(.dialRight), .dialStep(.dialLeft)])
    }

    @Test func editingKeysFoldTheirModifiers() {
        #expect(decode(D100HCaptures.paste) == [.key(.leftTop, isDown: true), .key(.leftTop, isDown: false)])
        #expect(decode(D100HCaptures.redo) == [.key(.rightTop, isDown: true), .key(.rightTop, isDown: false)])
    }

    @Test func undoAndCopyAreToldApartByModifiersAndUsage() {
        #expect(decode([[0x01, 0x08, 0, 0x1D, 0, 0, 0, 0, 0], D100HCaptures.keyboardReleased]) == [
            .key(.rightBottom, isDown: true), .key(.rightBottom, isDown: false)
        ])
        #expect(decode([[0x01, 0x08, 0, 0x06, 0, 0, 0, 0, 0], D100HCaptures.keyboardReleased]) == [
            .key(.leftBottom, isDown: true), .key(.leftBottom, isDown: false)
        ])
    }

    @Test func idleReleasePairProducesNothing() {
        #expect(decode([D100HCaptures.keyboardReleased, D100HCaptures.released]).isEmpty)
    }

    @Test func unknownKeystrokePassesThrough() {
        #expect(decode([[0x01, 0x00, 0, 0x04, 0, 0, 0, 0, 0], D100HCaptures.keyboardReleased]) == [
            .otherKey(usage: 0x04, modifiers: 0, isDown: true), .otherKey(usage: 0x04, modifiers: 0, isDown: false)
        ])
    }

    @Test func unknownConsumerUsageIsUnhandled() {
        #expect(decode([[0x02, 0x6F, 0x00]]) == [.unhandled([0x02, 0x6F, 0x00])])
    }

    @Test func aNewMediaKeyReleasesThePreviousOne() {
        #expect(decode([D100HCaptures.previous, D100HCaptures.playPause]) == [
            .key(.topLeft, isDown: true), .key(.topLeft, isDown: false), .key(.topMiddle, isDown: true)
        ])
    }
}
