import os
import UlanziProtocol
import UlanziTransport

private let logger = Logger(subsystem: "app.ulanzimate", category: "vibekey")

/// What the app knows about a VibeKey.
public struct VibeKeyStatus: Equatable, Sendable {
    public enum Power: Equatable, Sendable {
        /// Not determined yet (just connected).
        case unknown
        case on
        /// Switched off, or not answering at all.
        case off
    }

    public var power: Power = .unknown
    public var battery: VibeKeyBattery?
    public var firmware: String?
    public var serialNumber: String?
    public var standbyTimeoutSeconds: UInt32?
    /// Idle time before the device powers itself off (its "sleep").
    public var sleepTimeoutSeconds: UInt32?
    /// The LED mode, known only from a set acknowledgment: the device can't be queried.
    public var ledMode: VibeKeyLEDMode?
    /// The device was on but has been silent for a while (asleep or switched
    /// off); `battery` is the last known value.
    public var isStale = false

    public init() {}
}

/// A device setting the app can change (plan 0007: only those confirmed on hardware).
public enum VibeKeySetting: Equatable, Sendable {
    case standbyTimeout(seconds: UInt32)
    case sleepTimeout(seconds: UInt32)
    case ledMode(VibeKeyLEDMode)

    var command: VibeKeyCommand {
        switch self {
        case let .standbyTimeout(seconds): .setStandbyTimeout(seconds: seconds)
        case let .sleepTimeout(seconds): .setSleepTimeout(seconds: seconds)
        case let .ledMode(mode): .setLED(mode)
        }
    }

    /// The query that reads the value back, when the device has one.
    var readBack: VibeKeyCommand? {
        switch self {
        case .standbyTimeout: .queryStandbyTimeout
        case .sleepTimeout: .querySleepTimeout
        case .ledMode: nil
        }
    }

    /// Whether `message` reports this setting at this value (acknowledgment or answer).
    func isReported(by message: VibeKeyMessage) -> Bool {
        switch (self, message) {
        case let (.standbyTimeout(expected), .standbyTimeout(seconds)): expected == seconds
        case let (.sleepTimeout(expected), .sleepTimeout(seconds)): expected == seconds
        case let (.ledMode(expected), .ledMode(mode)): expected == mode
        default: false
        }
    }
}

public enum VibeKeySettingError: Error, Equatable, Sendable {
    /// The VibeKey is off: nothing was sent.
    case deviceOff
    /// The device didn't acknowledge the change or read back another value
    /// (it may be asleep, or just turned on).
    case notConfirmed
}

/// Timings for ``VibeKeySession``. Defaults follow spec 0002 and plan 0002.
public struct VibeKeySessionConfiguration: Sendable {
    /// Gap between consecutive queries.
    public var queryGap: Duration = .milliseconds(25)
    /// With no answer this long after the first queries, the device is considered off.
    public var answerTimeout: Duration = .seconds(3)
    /// With no message this long, the status is marked stale and polling stops.
    public var staleAfter: Duration = .seconds(60)
    /// Battery query interval while the device is active.
    public var batteryPollInterval: Duration = .seconds(180)
    /// How long a setting change waits for each acknowledgment or read-back.
    public var settingTimeout: Duration = .seconds(1)
    /// How often timers are evaluated. Local only: ticking sends nothing.
    public var tick: Duration = .seconds(1)

    public init() {}
}

/// A connection to one VibeKey.
///
/// Never switches the device to online mode (plan 0002, step 5): it only sends
/// status queries, at start, on host wake, when the device comes back, and as
/// a battery poll while the device is active. Nothing is sent while the device
/// is silent or the Mac is asleep, so the device can sleep normally. Settings
/// are only written by ``change(_:)``, on the user's request (spec 0007).
public actor VibeKeySession<C: Clock> where C.Duration == Duration {
    public nonisolated let statusUpdates: AsyncStream<VibeKeyStatus>
    public private(set) var status = VibeKeyStatus()

    private let connection: any HIDConnection
    private let clock: C
    private let configuration: VibeKeySessionConfiguration
    private let continuation: AsyncStream<VibeKeyStatus>.Continuation
    private var tasks: [Task<Void, Never>] = []
    private var serialChunks: [Int: String] = [:]
    private var lastMessageAt: C.Instant?
    private var lastQueriesAt: C.Instant?
    private var lastBatteryQueryAt: C.Instant?
    private var isHostAsleep = false
    private var refreshTask: Task<Void, Never>?
    private var isClosed = false
    private var waiters: [Int: Waiter] = [:]
    private var nextWaiterID = 0

    private struct Waiter {
        let isMatch: (VibeKeyMessage) -> Bool
        let continuation: CheckedContinuation<Bool, Never>
    }

    public init(connection: any HIDConnection, clock: C, configuration: VibeKeySessionConfiguration = .init()) {
        self.connection = connection
        self.clock = clock
        self.configuration = configuration
        (statusUpdates, continuation) = AsyncStream.makeStream(of: VibeKeyStatus.self, bufferingPolicy: .bufferingNewest(1))
        continuation.yield(status)
    }

    public func start() {
        guard tasks.isEmpty, !isClosed else { return }
        let reports = connection.inputReports
        tasks.append(Task { [weak self] in
            for await report in reports {
                await self?.handle(report)
            }
        })
        tasks.append(Task { [weak self, clock, configuration] in
            while !Task.isCancelled {
                do { try await clock.sleep(for: configuration.tick) } catch { return }
                await self?.tick()
            }
        })
        scheduleRefresh()
    }

    /// The Mac is about to sleep: stop all traffic.
    public func hostWillSleep() {
        isHostAsleep = true
    }

    /// The Mac woke up: read the status again.
    public func hostDidWake() {
        isHostAsleep = false
        scheduleRefresh()
    }

    /// Stops the session and closes the connection. Nothing needs to be sent:
    /// the device was never taken out of its factory mode.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        refreshTask?.cancel()
        refreshTask = nil
        for waiter in waiters.values {
            waiter.continuation.resume(returning: false)
        }
        waiters.removeAll()
        connection.close()
        continuation.finish()
    }

    // MARK: - Incoming

    private func handle(_ report: HIDInputReport) {
        let hasReportID = report.reportID == UInt32(VibeKeyFrame.reportID) && report.bytes.first == VibeKeyFrame.reportID
        guard let plaintext = try? VibeKeyFrame.plaintext(fromInputReport: report.bytes, hasReportID: hasReportID),
              let message = VibeKeyMessage(plaintext: plaintext) else { return }

        lastMessageAt = clock.now
        var updated = status
        let wasActive = status.power == .on && !status.isStale
        updated.isStale = false
        updated.power = .on
        apply(message, to: &updated)
        publish(updated)
        for (id, waiter) in waiters where waiter.isMatch(message) {
            waiters[id] = nil
            waiter.continuation.resume(returning: true)
        }

        // The device just came back (switched on, woke up): read everything again.
        if !wasActive, updated.power == .on {
            scheduleRefresh()
        }
    }

    private func apply(_ message: VibeKeyMessage, to status: inout VibeKeyStatus) {
        switch message {
        case let .battery(battery):
            status.battery = battery
        case let .batteryReport(percent, millivolts):
            var battery = status.battery ?? VibeKeyBattery(
                percent: percent,
                millivolts: millivolts,
                isCharging: false,
                isFullyCharged: false
            )
            battery.percent = percent
            battery.millivolts = millivolts
            status.battery = battery
        case let .firmware(version):
            status.firmware = version
        case let .serialChunk(segment, text):
            serialChunks[segment] = text
            status.serialNumber = serialChunks.keys.sorted().compactMap { serialChunks[$0] }.joined()
        case let .standbyTimeout(seconds):
            status.standbyTimeoutSeconds = seconds
        case let .power(isOn):
            status.power = isOn ? .on : .off
        case let .sleepTimeout(seconds):
            status.sleepTimeoutSeconds = seconds
        case let .ledMode(mode):
            status.ledMode = mode
        case .poweredOn, .input, .standby, .micEnabled, .noiseReduction:
            break
        }
    }

    // MARK: - Timers

    private func tick() {
        let now = clock.now
        var updated = status

        // No answer at all after the first queries: the device is off.
        if updated.power == .unknown, lastMessageAt == nil,
           let queried = lastQueriesAt, queried.duration(to: now) >= configuration.answerTimeout
        {
            updated.power = .off
        }

        // Silent for a while: asleep or switched off. Keep the last values, stop polling.
        if updated.power == .on, !updated.isStale,
           let last = lastMessageAt, last.duration(to: now) >= configuration.staleAfter
        {
            updated.isStale = true
            logger.info("VibeKey silent; pausing queries")
        }
        publish(updated)

        if status.power == .on, !status.isStale, !isHostAsleep, refreshTask == nil,
           let lastPoll = lastBatteryQueryAt, lastPoll.duration(to: now) >= configuration.batteryPollInterval
        {
            lastBatteryQueryAt = now
            send(.queryBattery)
        }
    }

    // MARK: - Outgoing

    /// Reads the status again, unless a refresh is already running.
    private func scheduleRefresh() {
        guard refreshTask == nil, !isHostAsleep, !isClosed else { return }
        refreshTask = Task { [weak self] in
            await self?.refresh()
            await self?.refreshFinished()
        }
    }

    private func refreshFinished() {
        refreshTask = nil
    }

    private func refresh() async {
        guard !isHostAsleep, !isClosed else { return }

        var commands: [VibeKeyCommand] = [.queryBattery]
        if status.firmware == nil {
            commands.append(.queryFirmware)
        }
        if status.serialNumber == nil {
            commands.append(.querySerial)
        }
        // Settings can change elsewhere (another computer): read them each time.
        commands += [.queryStandbyTimeout, .querySleepTimeout]

        lastQueriesAt = clock.now
        lastBatteryQueryAt = clock.now
        for (index, command) in commands.enumerated() {
            guard !isHostAsleep, !isClosed else { return }
            if index > 0 {
                do { try await clock.sleep(for: configuration.queryGap) } catch { return }
            }
            send(command)
        }
    }

    // MARK: - Settings

    /// Writes one setting, then waits for the device to acknowledge it and,
    /// where it can be queried, to read it back at the new value. The status
    /// follows what the device reports, so on failure it keeps the device's value.
    public func change(_ setting: VibeKeySetting) async throws(VibeKeySettingError) {
        guard !isClosed, status.power != .off else { throw .deviceOff }
        logger.notice("Changing setting \(String(describing: setting), privacy: .public)")
        guard await sendAndConfirm(setting.command, setting.isReported) else { throw .notConfirmed }
        if let readBack = setting.readBack {
            guard await sendAndConfirm(readBack, setting.isReported) else { throw .notConfirmed }
        }
    }

    /// Sends `command` and waits up to `settingTimeout` for a message matching `isMatch`.
    private func sendAndConfirm(_ command: VibeKeyCommand, _ isMatch: @escaping (VibeKeyMessage) -> Bool) async -> Bool {
        let id = nextWaiterID
        nextWaiterID += 1
        var timeout: Task<Void, Never>?
        defer { timeout?.cancel() }
        return await withCheckedContinuation { continuation in
            waiters[id] = Waiter(isMatch: isMatch, continuation: continuation)
            timeout = Task { [weak self, clock, configuration] in
                try? await clock.sleep(for: configuration.settingTimeout)
                await self?.expire(id)
            }
            send(command)
        }
    }

    private func expire(_ id: Int) {
        waiters.removeValue(forKey: id)?.continuation.resume(returning: false)
    }

    private func send(_ command: VibeKeyCommand) {
        do {
            try connection.send(command.outputReport(), reportID: VibeKeyFrame.reportID)
            logger.debug("Sent \(command.description, privacy: .public)")
        } catch {
            logger.error("Failed to send \(command.description, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    private func publish(_ updated: VibeKeyStatus) {
        guard updated != status else { return }
        status = updated
        continuation.yield(updated)
    }
}
