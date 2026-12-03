import Testing
@testable import UlanziProtocol

/// A zero-filled 56-byte plaintext (7 decrypted blocks) with `bytes` set from offset 0.
private func plaintext(_ bytes: [UInt8: UInt8]) -> [UInt8] {
    var buffer = [UInt8](repeating: 0, count: 56)
    for (offset, value) in bytes {
        buffer[Int(offset)] = value
    }
    return buffer
}

struct VibeKeyCommandTests {
    /// Bytes from docs/specs/devices/vibekey.md › Host → device commands.
    @Test(arguments: [
        (VibeKeyCommand.softwareOnline(true), [0x01, 0x01, 0x10, 0x00, 0x03]),
        (.softwareOnline(false), [0x01, 0x01, 0x10, 0x00, 0x00]),
        (.heartbeat, [0x06, 0x01, 0x23, 0x00, 0x01]),
        (.queryBattery, [0x01, 0x01, 0x02, 0x01]),
        (.queryFirmware, [0x01, 0x04, 0x04, 0x01]),
        (.querySerial, [0x01, 0x01, 0x0B, 0x01]),
        (.queryStandbyTimeout, [0x01, 0x01, 0x2C, 0x01]),
        (.querySleepTimeout, [0x01, 0x01, 0x42, 0x01]),
        (.queryMicEnabled, [0x01, 0x01, 0x2A, 0x01]),
        (.queryNoiseReduction, [0x01, 0x01, 0x90, 0x01]),
        (.setStandbyTimeout(seconds: 1800), [0x01, 0x01, 0x2C, 0x02, 0x08, 0x07, 0x00, 0x00]),
        (.setSleepTimeout(seconds: 3600), [0x01, 0x01, 0x42, 0x02, 0x10, 0x0E, 0x00, 0x00]),
        (.setMicEnabled(true), [0x01, 0x01, 0x2A, 0x00, 0x01]),
        (.setNoiseReduction(9), [0x01, 0x01, 0x90, 0x04, 0x03]),
        (.setLED(.off), [0x01, 0x0B, 0x88, 0x04, 0x01, 0x00, 0x00]),
        (.setLED(.on), [0x01, 0x0B, 0x88, 0x04, 0x01, 0x00, 0x01]),
        (.setLED(.auto), [0x01, 0x0B, 0x88, 0x04, 0x01, 0x00, 0x02]),
        (
            .setLEDBreathing(channel: 2),
            [0x01, 0x0B, 0x88, 0x04, 0x7C, 0x02, 0x00, 0x00]
                + [0x02, 0x0A, 0x02, 0x02, 0x02, 0x02, 0x0A, 0x02, 0x02, 0x02, 0x02, 0x0A, 0x02, 0x02, 0x02, 0x02, 0x0A, 0x02, 0x02, 0x02]
        )
    ] as [(VibeKeyCommand, [UInt8])])
    func plaintextMatchesSpec(command: VibeKeyCommand, bytes: [UInt8]) throws {
        #expect(command.plaintext == bytes)
        let report = command.outputReport()
        #expect(report.count == 64 && report[0] == 0x55)
        let decoded = try VibeKeyFrame.plaintext(fromInputReport: report, hasReportID: true)
        #expect(Array(decoded.prefix(bytes.count)) == bytes)
    }

    @Test func descriptionsNeverContainPayload() {
        #expect(VibeKeyCommand.softwareOnline(false).description == "softwareOffline")
        #expect(VibeKeyCommand.heartbeat.description == "heartbeat")
    }
}

struct VibeKeyMessageTests {
    @Test(arguments: [
        (0, VibeKeyControl.key1), (1, .key2), (2, .key3), (3, .knobPress)
    ] as [(UInt8, VibeKeyControl)])
    func keyEvents(code: UInt8, control: VibeKeyControl) {
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x10, 3: 1, 4: code])) == .input(control, isDown: true))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x10, 3: 0, 4: code])) == .input(control, isDown: false))
    }

    @Test func knobRotation() {
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x10, 3: 1, 4: 4])) == .input(.knobRight, isDown: true))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x10, 3: 0, 4: 4])) == .input(.knobRight, isDown: false))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x10, 3: 1, 4: 5])) == .input(.knobLeft, isDown: true))
    }

    @Test func typeByteIsMaskedToLowFiveBits() {
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x8B, 1: 0x10, 3: 1, 4: 0])) == .input(.key1, isDown: true))
    }

    @Test func notices() {
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x0D, 2: 1])) == .standby(true))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x0D, 2: 0])) == .standby(false))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x0B, 2: 0x01])) == .power(isOn: true))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0x0B, 2: 0x02])) == .power(isOn: false))
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x0B, 1: 0xF0])) == .poweredOn)
    }

    @Test func battery() {
        // 3700 mV (0x0E74), 75 %, charging, not full.
        let bytes = plaintext([0: 0x81, 1: 0x01, 2: 0x02, 3: 0x11, 4: 0x74, 5: 0x0E, 6: 75, 10: 1])
        #expect(VibeKeyMessage(plaintext: bytes) == .battery(.init(
            percent: 75, millivolts: 3700, isCharging: true, isFullyCharged: false
        )))
    }

    @Test func batteryPercentIsClampedAndFullFlagRead() {
        let bytes = plaintext([0: 0x81, 1: 0x01, 2: 0x02, 3: 0x11, 6: 0xFF, 7: 0x01, 11: 0x08])
        guard case let .battery(battery) = VibeKeyMessage(plaintext: bytes) else {
            Issue.record("expected a battery message")
            return
        }
        #expect(battery.percent == 100)
        #expect(battery.isFullyCharged)
        #expect(!battery.isCharging)
    }

    @Test func batteryRequiresResponseFlag() {
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x81, 1: 0x01, 2: 0x02, 3: 0x01, 6: 50])) == nil)
    }

    @Test func firmware() {
        let bytes = plaintext([0: 0x81, 1: 0x04, 2: 0x04, 10: 1, 11: 0, 12: 3])
        #expect(VibeKeyMessage(plaintext: bytes) == .firmware("1.0.3"))
    }

    @Test func serialChunk() {
        var bytes = plaintext([0: 0x81, 1: 0x01, 2: 0x0B, 4: 6, 5: 2])
        bytes.replaceSubrange(6 ..< 12, with: Array("VK-05A".utf8))
        #expect(VibeKeyMessage(plaintext: bytes) == .serialChunk(segment: 2, text: "VK-05A"))
    }

    @Test func serialChunkRejectsNonPrintableAndEmpty() {
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x81, 1: 0x01, 2: 0x0B, 4: 2, 6: 0x41, 7: 0x00])) == nil)
        #expect(VibeKeyMessage(plaintext: plaintext([0: 0x81, 1: 0x01, 2: 0x0B, 4: 0])) == nil)
    }

    @Test func serialChunkLengthIsBoundedByBuffer() {
        var bytes: [UInt8] = [0x81, 0x01, 0x0B, 0x11, 200, 0]
        bytes += Array("ABC".utf8)
        #expect(VibeKeyMessage(plaintext: bytes) == .serialChunk(segment: 0, text: "ABC"))
    }

    @Test func standbyTimeout() {
        // 600 s = 0x0258.
        let bytes = plaintext([0: 0x81, 1: 0x01, 2: 0x2C, 3: 0x11, 4: 0x58, 5: 0x02])
        #expect(VibeKeyMessage(plaintext: bytes) == .standbyTimeout(seconds: 600))
    }

    /// Captured on hardware (plan 0007 › Notes).
    @Test(arguments: [
        ([0x81, 0x01, 0x42, 0x11, 0x10, 0x0E, 0, 0], VibeKeyMessage.sleepTimeout(seconds: 3600)),
        ([0x81, 0x01, 0x2C, 0x12, 0x3C, 0, 0, 0], .standbyTimeout(seconds: 60)), // set acknowledgment
        ([0x81, 0x01, 0x42, 0x12, 0x78, 0, 0, 0], .sleepTimeout(seconds: 120)), // set acknowledgment
        ([0x81, 0x01, 0x2A, 0x11, 0x00, 0, 0, 0], .micEnabled(false)),
        ([0x81, 0x01, 0x90, 0x11, 0x00, 0x64, 0x00, 0x64], .noiseReduction(level: 0)),
        ([0x81, 0x0B, 0x88, 0x14, 0x01, 0x00, 0x00, 0], .ledMode(.off)),
        ([0x81, 0x0B, 0x88, 0x14, 0x01, 0x00, 0x01, 0], .ledMode(.on)),
        ([0x81, 0x0B, 0x88, 0x14, 0x01, 0x00, 0x02, 0], .ledMode(.auto))
    ] as [([UInt8], VibeKeyMessage)])
    func settings(bytes: [UInt8], message: VibeKeyMessage) {
        #expect(VibeKeyMessage(plaintext: bytes + [UInt8](repeating: 0, count: 8)) == message)
    }

    @Test(arguments: [
        [0x81, 0x01, 0x2A, 0x10, 0x01, 0, 0, 0], // mic set echo: not a confirmed value
        [0x81, 0x0B, 0x88, 0x14, 0x7C, 0x00, 0x00, 0x00], // breathing ack
        [0x81, 0x0B, 0x88, 0x14, 0x01, 0x00, 0x07, 0x00], // unknown mode
        [0x81, 0x0B, 0x88, 0x14, 0x01, 0x00]
    ] as [[UInt8]])
    func unconfirmedSettingAnswersAreNil(bytes: [UInt8]) {
        #expect(VibeKeyMessage(plaintext: bytes) == nil)
    }

    @Test(arguments: [
        [], [0x0B], [0x0B, 0x10], [0x0B, 0x10, 0, 1], [0x0B, 0x10, 0, 1, 9], [0x0B, 0x0D],
        [0x81, 0x04, 0x04, 0, 0, 0, 0, 0, 0, 0, 1, 2], [0x81, 0x01, 0x02, 0x11, 0, 0, 50],
        [0x81, 0x01, 0x2C, 0x11, 0, 0], [0x1F, 0x00, 0x00, 0x00], [0x81, 0x01, 0x99, 0x11, 0, 0, 0, 0],
    ] as [[UInt8]])
    func malformedOrUnknownInputIsNil(bytes: [UInt8]) {
        #expect(VibeKeyMessage(plaintext: bytes) == nil)
    }

    @Test func randomInputNeverTraps() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0 ..< 5000 {
            let length = Int.random(in: 0 ... 64, using: &generator)
            let bytes = (0 ..< length).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
            _ = VibeKeyMessage(plaintext: bytes)
        }
    }
}
