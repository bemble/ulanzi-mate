import Testing
@testable import UlanziProtocol

struct VibeKeyFrameTests {
    private let heartbeat: [UInt8] = [0x06, 0x01, 0x23, 0x00, 0x01]

    @Test func outputReportShape() throws {
        let report = try VibeKeyFrame.outputReport(plaintext: heartbeat)
        #expect(report.count == 64)
        #expect(report[0] == 0x55)
        let padded = heartbeat + [UInt8](repeating: 0, count: 59)
        #expect(try Array(report.dropFirst()) == Array(TEA.encrypt(padded).prefix(63)))
    }

    @Test func roundTripThroughOutputReport() throws {
        // The device answers with full blocks; the first 56 bytes (7 blocks) survive framing.
        let report = try VibeKeyFrame.outputReport(plaintext: heartbeat)
        let decoded = try VibeKeyFrame.plaintext(fromInputReport: report, hasReportID: true)
        #expect(decoded.count == 56)
        #expect(Array(decoded.prefix(5)) == heartbeat)
        #expect(decoded.dropFirst(5).allSatisfy { $0 == 0 })
    }

    @Test func inputWithoutReportID() throws {
        let block: [UInt8] = [0x57, 0xDF, 0x12, 0xE6, 0x02, 0xD7, 0x9D, 0xFD]
        let decoded = try VibeKeyFrame.plaintext(fromInputReport: block + [0xAA], hasReportID: false)
        #expect(decoded == [0x01, 0x06, 0x50, 0x01, 0x00, 0x00, 0x00, 0x00])
    }

    @Test(arguments: [[], [0x55], [0x55, 1, 2, 3, 4, 5, 6, 7]] as [[UInt8]])
    func shortReportsThrow(report: [UInt8]) {
        #expect(throws: VibeKeyFrame.Error.reportTooShort(report.count)) {
            try VibeKeyFrame.plaintext(fromInputReport: report, hasReportID: true)
        }
    }

    @Test func plaintextTooLongThrows() {
        #expect(throws: VibeKeyFrame.Error.plaintextTooLong(65)) {
            try VibeKeyFrame.outputReport(plaintext: [UInt8](repeating: 0, count: 65))
        }
    }
}
