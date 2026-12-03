import Testing
@testable import UlanziTransport

struct FakeHIDConnectionTests {
    @Test func recordsSendsAndDeliversInput() async throws {
        let connection = FakeHIDConnection()
        try connection.send([0x55, 1, 2], reportID: 0x55)
        #expect(connection.sentReports == [[0x55, 1, 2]])

        connection.receive(HIDInputReport(reportID: 0x55, bytes: [0x55, 9]))
        connection.close()
        var received: [HIDInputReport] = []
        for await report in connection.inputReports {
            received.append(report)
        }
        #expect(received == [HIDInputReport(reportID: 0x55, bytes: [0x55, 9])])
    }

    @Test func sendAfterCloseFails() {
        let connection = FakeHIDConnection()
        connection.close()
        #expect(throws: HIDConnectionError.closed) { try connection.send([0x55], reportID: 0x55) }
    }

    @Test func injectedSendErrors() throws {
        let connection = FakeHIDConnection()
        connection.failSends(with: .sendFailed(-1))
        #expect(throws: HIDConnectionError.sendFailed(-1)) { try connection.send([0x55], reportID: 0x55) }
        connection.failSends(with: nil)
        try connection.send([0x55], reportID: 0x55)
        #expect(connection.sentReports.count == 1)
    }
}
