import Testing
@testable import UlanziProtocol

/// Parses bytes captured from real hardware (see Fixtures/VibeKeyCaptures.swift).
struct VibeKeyCaptureTests {
    @Test func statusResponses() {
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.battery) == .battery(.init(
            percent: 60, millivolts: 3775, isCharging: false, isFullyCharged: false
        )))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.firmware) == .firmware("4.4.2"))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.serial0) == .serialChunk(segment: 0, text: "C4D35I018U"))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.serial1) == .serialChunk(segment: 1, text: "3677605"))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.standby) == .standbyTimeout(seconds: 1800))
    }

    @Test func inputEvents() {
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.key1Down) == .input(.key1, isDown: true))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.key1Up) == .input(.key1, isDown: false))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.knobRightDown) == .input(.knobRight, isDown: true))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.knobRightUp) == .input(.knobRight, isDown: false))
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.knobLeftDown) == .input(.knobLeft, isDown: true))
    }

    @Test func unsolicitedBatteryReport() {
        #expect(VibeKeyMessage(plaintext: VibeKeyCaptures.batteryReport) == .batteryReport(percent: 60, millivolts: 3769))
    }
}
