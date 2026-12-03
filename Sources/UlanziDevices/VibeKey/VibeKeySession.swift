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
    /// The device was on but has been silent for a while (asleep or switched
    /// off); `battery` is the last known value.
    public var isStale = false

    public init() {}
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
    /// How often timers are evaluated. Local only: ticking sends nothing.
    public var tick: Duration = .seconds(1)

    public init() {}
}

/// A connection to one VibeKey.
///
/// Never switches the device to online mode (plan 0002, step 5): it only sends
/// status queries, at start, on host wake, when the device comes back, and as
/// a battery poll while the device is active. Nothing is sent while the device
/// is silent or the Mac is asleep, so the device can sleep normally.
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
        case .poweredOn, .input, .standby, .sleepTimeout, .micEnabled, .noiseReduction, .ledMode: // settings: plan 0007 step 2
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
        if status.standbyTimeoutSeconds == nil {
            commands.append(.queryStandbyTimeout)
        }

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
