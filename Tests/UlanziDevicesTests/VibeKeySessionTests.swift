import Testing
@testable import UlanziDevices
import UlanziProtocol
import UlanziTestSupport
import UlanziTransport

// MARK: - Helpers

/// Encrypts a plaintext into an input report as the device would send it.
private func report(_ plaintext: [UInt8]) -> HIDInputReport {
    // swiftlint:disable:next force_try
    HIDInputReport(reportID: 0x55, bytes: try! VibeKeyFrame.outputReport(plaintext: plaintext))
}

/// Plaintexts captured from a real VibeKey (docs/specs/devices/vibekey.md).
private enum Captured {
    static let battery: [UInt8] = [0x81, 0x01, 0x02, 0x11, 0xBF, 0x0E, 0x3C, 0x00, 0x2A, 0x02, 0x00]
    static let firmware: [UInt8] = [0x81, 0x04, 0x04, 0x11, 0x41, 0x00, 0x00, 0x28, 0x28, 0x01, 0x04, 0x04, 0x02]
    static let serial0: [UInt8] = [0x81, 0x01, 0x0B, 0x11, 0x0A, 0x00] + Array("C4D35I018U".utf8)
    static let serial1: [UInt8] = [0x81, 0x01, 0x0B, 0x11, 0x07, 0x01] + Array("3677605".utf8)
    static let standby: [UInt8] = [0x81, 0x01, 0x2C, 0x11, 0x08, 0x07, 0x00, 0x00]
    static let sleep: [UInt8] = [0x81, 0x01, 0x42, 0x11, 0x10, 0x0E, 0x00, 0x00]
    static let standbySetTo60: [UInt8] = [0x81, 0x01, 0x2C, 0x12, 0x3C, 0x00, 0x00, 0x00]
    static let standby60: [UInt8] = [0x81, 0x01, 0x2C, 0x11, 0x3C, 0x00, 0x00, 0x00]
    static let ledOn: [UInt8] = [0x81, 0x0B, 0x88, 0x14, 0x01, 0x00, 0x01]
    static let batteryReport: [UInt8] = [0x0B, 0x7B, 0xB9, 0x0E, 0x00, 0x3C, 0x27, 0x02]
    static let key1Down: [UInt8] = [0x8B, 0x10, 0x6F, 0x01, 0x00]
    static let powerOff: [UInt8] = [0x0B, 0x0B, 0x00]
}

/// The commands a connection has sent, decoded back from their reports.
private func sentCommands(_ connection: FakeHIDConnection) -> [VibeKeyCommand] {
    let all: [VibeKeyCommand] = [
        .queryBattery,
        .queryFirmware,
        .querySerial,
        .queryStandbyTimeout,
        .querySleepTimeout,
        .setStandbyTimeout(seconds: 60),
        .setLED(.on),
        .setLED(.off),
        .heartbeat,
        .softwareOnline(true),
        .softwareOnline(false)
    ]
    return connection.sentReports.compactMap { sent in all.first { $0.outputReport() == sent } }
}

private struct Fixture {
    let connection = FakeHIDConnection()
    let clock = TestClock()
    let session: VibeKeySession<TestClock>

    init() {
        var configuration = VibeKeySessionConfiguration()
        configuration.queryGap = .zero
        session = VibeKeySession(connection: connection, clock: clock, configuration: configuration)
    }

    /// Advances the clock one tick at a time, letting the session run each tick.
    func advance(seconds: Int) async {
        for _ in 0 ..< seconds {
            await waitUntil { clock.sleeperCount >= 1 }
            clock.advance(by: .seconds(1))
            await waitUntil { clock.sleeperCount >= 1 }
        }
    }

    func receive(_ plaintext: [UInt8]) {
        connection.receive(report(plaintext))
    }

    func answerAllQueries() {
        [Captured.battery, Captured.firmware, Captured.serial0, Captured.serial1, Captured.standby, Captured.sleep].forEach(receive)
    }
}

// MARK: - Tests

struct VibeKeySessionTests {
    @Test func startSendsStatusQueriesOnly() async {
        let fixture = Fixture()
        await fixture.session.start()
        await waitUntil { fixture.connection.sentReports.count == 5 }
        #expect(sentCommands(fixture.connection) == [
            .queryBattery, .queryFirmware, .querySerial, .queryStandbyTimeout, .querySleepTimeout
        ])
        await fixture.session.close()
    }

    @Test func neverSendsOnlineModeOrHeartbeat() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.answerAllQueries()
        await fixture.advance(seconds: 200)
        let sent = sentCommands(fixture.connection)
        #expect(!sent.contains(.heartbeat))
        #expect(!sent.contains(.softwareOnline(true)))
        #expect(!sent.contains(.softwareOnline(false)))
        #expect(sent.count == fixture.connection.sentReports.count, "every sent report is a known query")
        await fixture.session.close()
    }

    @Test func answersBuildTheStatus() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.answerAllQueries()
        fixture.receive(Captured.serial1) // the device repeats chunks
        await waitUntil { await fixture.session.status.sleepTimeoutSeconds != nil }
        let status = await fixture.session.status
        #expect(status.power == .on)
        #expect(status.battery == VibeKeyBattery(percent: 60, millivolts: 3775, isCharging: false, isFullyCharged: false))
        #expect(status.firmware == "4.4.2")
        #expect(status.serialNumber == "C4D35I018U3677605")
        #expect(status.standbyTimeoutSeconds == 1800)
        #expect(status.sleepTimeoutSeconds == 3600)
        #expect(status.ledMode == nil, "the LED mode can't be queried")
        #expect(!status.isStale)
        await fixture.session.close()
    }

    @Test func noAnswerMeansPoweredOff() async {
        let fixture = Fixture()
        await fixture.session.start()
        await waitUntil { fixture.connection.sentReports.count == 5 }
        await fixture.advance(seconds: 2)
        #expect(await fixture.session.status.power == .unknown)
        await fixture.advance(seconds: 1)
        #expect(await fixture.session.status.power == .off)
        await fixture.session.close()
    }

    @Test func comingBackOnRefreshesStatus() async {
        let fixture = Fixture()
        await fixture.session.start()
        await waitUntil { fixture.connection.sentReports.count == 5 }
        await fixture.advance(seconds: 3)
        #expect(await fixture.session.status.power == .off)
        let sentBefore = fixture.connection.sentReports.count

        fixture.receive(Captured.batteryReport)
        await waitUntil { await fixture.session.status.power == .on }
        await waitUntil { fixture.connection.sentReports.count > sentBefore }
        #expect(sentCommands(fixture.connection).dropFirst(sentBefore).first == .queryBattery)
        await fixture.session.close()
    }

    @Test func unsolicitedBatteryReportUpdatesLevelAndKeepsChargingFlags() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.receive([0x81, 0x01, 0x02, 0x11, 0xBF, 0x0E, 0x3C, 0x00, 0x00, 0x00, 0x01]) // charging
        await waitUntil { await fixture.session.status.battery?.isCharging == true }
        fixture.receive(Captured.batteryReport)
        await waitUntil { await fixture.session.status.battery?.millivolts == 3769 }
        let battery = await fixture.session.status.battery
        #expect(battery?.percent == 60)
        #expect(battery?.isCharging == true)
        await fixture.session.close()
    }

    @Test func powerOffNotice() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.answerAllQueries()
        await waitUntil { await fixture.session.status.power == .on }
        fixture.receive(Captured.powerOff)
        await waitUntil { await fixture.session.status.power == .off }
        await fixture.session.close()
    }

    @Test func silenceMarksStaleAndStopsTraffic() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.answerAllQueries()
        await waitUntil { await fixture.session.status.sleepTimeoutSeconds != nil }
        await fixture.advance(seconds: 60)
        #expect(await fixture.session.status.isStale)
        #expect(await fixture.session.status.battery?.percent == 60, "last known value kept")

        let sentWhileStale = fixture.connection.sentReports.count
        await fixture.advance(seconds: 400)
        #expect(fixture.connection.sentReports.count == sentWhileStale, "nothing is sent while the device is silent")

        fixture.receive(Captured.key1Down)
        await waitUntil { await fixture.session.status.isStale == false }
        await waitUntil { fixture.connection.sentReports.count > sentWhileStale }
        await fixture.session.close()
    }

    @Test func pollsBatteryWhileActive() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.answerAllQueries()
        await waitUntil { await fixture.session.status.sleepTimeoutSeconds != nil }
        let afterStart = fixture.connection.sentReports.count

        // Device stays active: a battery report every 30 s.
        for _ in 0 ..< 6 {
            await fixture.advance(seconds: 30)
            fixture.receive(Captured.batteryReport)
        }
        await waitUntil { fixture.connection.sentReports.count == afterStart + 1 }
        #expect(sentCommands(fixture.connection).last == .queryBattery)
        await fixture.session.close()
    }

    @Test func hostSleepStopsTrafficAndWakeRefreshes() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.answerAllQueries()
        await waitUntil { await fixture.session.status.sleepTimeoutSeconds != nil }
        await fixture.session.hostWillSleep()
        let beforeSleep = fixture.connection.sentReports.count

        for _ in 0 ..< 8 {
            await fixture.advance(seconds: 30)
            fixture.receive(Captured.batteryReport)
        }
        #expect(fixture.connection.sentReports.count == beforeSleep, "no polling while the Mac sleeps")

        await fixture.session.hostDidWake()
        await waitUntil { fixture.connection.sentReports.count == beforeSleep + 3 }
        #expect(sentCommands(fixture.connection).suffix(3) == [.queryBattery, .queryStandbyTimeout, .querySleepTimeout])
        await fixture.session.close()
    }

    @Test func malformedReportsAreIgnored() async {
        let fixture = Fixture()
        await fixture.session.start()
        fixture.connection.receive(HIDInputReport(reportID: 0x55, bytes: []))
        fixture.connection.receive(HIDInputReport(reportID: 0x55, bytes: [0x55, 1, 2, 3]))
        fixture.connection.receive(HIDInputReport(reportID: 0, bytes: (0 ..< 64).map { UInt8($0) }))
        fixture.receive([0x81, 0x01, 0x99, 0x11])
        fixture.answerAllQueries()
        await waitUntil { await fixture.session.status.sleepTimeoutSeconds != nil }
        #expect(await fixture.session.status.firmware == "4.4.2")
        await fixture.session.close()
    }

    @Test func closeClosesConnectionAndEndsUpdates() async {
        let fixture = Fixture()
        await fixture.session.start()
        await fixture.session.close()
        #expect(fixture.connection.isClosed)
        var count = 0
        for await _ in fixture.session.statusUpdates {
            count += 1
        }
        #expect(count <= 2)
    }
}

// MARK: - Settings (plan 0007)

/// A session whose device is on and has answered its first queries.
private func activeFixture() async -> Fixture {
    let fixture = Fixture()
    await fixture.session.start()
    fixture.answerAllQueries()
    await waitUntil { await fixture.session.status.sleepTimeoutSeconds != nil }
    return fixture
}

private func waitUntilSent(_ command: VibeKeyCommand, times: Int = 1, _ fixture: Fixture) async {
    await waitUntil { sentCommands(fixture.connection).count { $0 == command } >= times }
}

struct VibeKeySessionSettingsTests {
    @Test func timeoutChangeIsAcknowledgedThenReadBack() async throws {
        let fixture = await activeFixture()
        let change = Task { try await fixture.session.change(.standbyTimeout(seconds: 60)) }
        await waitUntilSent(.setStandbyTimeout(seconds: 60), fixture)
        fixture.receive(Captured.standbySetTo60)
        await waitUntilSent(.queryStandbyTimeout, times: 2, fixture)
        fixture.receive(Captured.standby60)
        try await change.value
        #expect(await fixture.session.status.standbyTimeoutSeconds == 60)
        await fixture.session.close()
    }

    @Test func ledChangeIsConfirmedByItsAcknowledgment() async throws {
        let fixture = await activeFixture()
        let change = Task { try await fixture.session.change(.ledMode(.on)) }
        await waitUntilSent(.setLED(.on), fixture)
        fixture.receive(Captured.ledOn)
        try await change.value
        #expect(await fixture.session.status.ledMode == .on)
        await fixture.session.close()
    }

    @Test func noAcknowledgmentIsNotConfirmedAndKeepsTheDeviceValue() async {
        let fixture = await activeFixture()
        let change = Task { try await fixture.session.change(.standbyTimeout(seconds: 60)) }
        await waitUntilSent(.setStandbyTimeout(seconds: 60), fixture)
        await waitUntil { fixture.clock.sleeperCount >= 2 } // tick loop + confirmation timeout
        fixture.clock.advance(by: .seconds(1))
        await #expect(throws: VibeKeySettingError.notConfirmed) { try await change.value }
        #expect(await fixture.session.status.standbyTimeoutSeconds == 1800)
        await fixture.session.close()
    }

    @Test func readBackOfAnotherValueIsNotConfirmed() async {
        let fixture = await activeFixture()
        let change = Task { try await fixture.session.change(.standbyTimeout(seconds: 60)) }
        await waitUntilSent(.setStandbyTimeout(seconds: 60), fixture)
        fixture.receive(Captured.standbySetTo60)
        await waitUntilSent(.queryStandbyTimeout, times: 2, fixture)
        fixture.receive(Captured.standby) // still 1800
        await waitUntil { fixture.clock.sleeperCount >= 2 }
        fixture.clock.advance(by: .seconds(1))
        await #expect(throws: VibeKeySettingError.notConfirmed) { try await change.value }
        #expect(await fixture.session.status.standbyTimeoutSeconds == 1800)
        await fixture.session.close()
    }

    @Test func deviceOffSendsNothing() async {
        let fixture = Fixture()
        await fixture.session.start()
        await waitUntil { fixture.connection.sentReports.count == 5 }
        await fixture.advance(seconds: 3)
        #expect(await fixture.session.status.power == .off)
        let sentBefore = fixture.connection.sentReports.count
        await #expect(throws: VibeKeySettingError.deviceOff) {
            try await fixture.session.change(.ledMode(.off))
        }
        #expect(fixture.connection.sentReports.count == sentBefore)
        await fixture.session.close()
    }

    @Test func closingEndsAPendingChange() async {
        let fixture = await activeFixture()
        let change = Task { try await fixture.session.change(.ledMode(.off)) }
        await waitUntilSent(.setLED(.off), fixture)
        await fixture.session.close()
        await #expect(throws: VibeKeySettingError.notConfirmed) { try await change.value }
    }
}
