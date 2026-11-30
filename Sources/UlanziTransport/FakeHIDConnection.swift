import os

/// A ``HIDConnection`` for tests: records sent reports and lets the test
/// inject input reports.
public final class FakeHIDConnection: HIDConnection {
    public let inputReports: AsyncStream<HIDInputReport>
    private let continuation: AsyncStream<HIDInputReport>.Continuation
    private let state = OSAllocatedUnfairLock(initialState: State())

    private struct State {
        var sent: [[UInt8]] = []
        var isClosed = false
        var sendError: HIDConnectionError?
    }

    public init() {
        (inputReports, continuation) = AsyncStream.makeStream(of: HIDInputReport.self)
    }

    /// Every report sent so far, in order.
    public var sentReports: [[UInt8]] {
        state.withLock { $0.sent }
    }

    public var isClosed: Bool {
        state.withLock { $0.isClosed }
    }

    /// Makes the next sends fail with `error` (or succeed again with `nil`).
    public func failSends(with error: HIDConnectionError?) {
        state.withLock { $0.sendError = error }
    }

    public func receive(_ report: HIDInputReport) {
        continuation.yield(report)
    }

    public func send(_ report: [UInt8], reportID _: UInt8) throws(HIDConnectionError) {
        let error: HIDConnectionError? = state.withLock { state in
            if state.isClosed {
                return .closed
            }
            if let error = state.sendError {
                return error
            }
            state.sent.append(report)
            return nil
        }
        if let error {
            throw error
        }
    }

    public func close() {
        state.withLock { $0.isClosed = true }
        continuation.finish()
    }
}

/// A ``HIDConnector`` that hands out ``FakeHIDConnection``s.
public final class FakeHIDConnector: HIDConnector {
    private let connections = OSAllocatedUnfairLock<[DiscoveredDevice.ID: FakeHIDConnection]>(initialState: [:])

    public init() {}

    /// The connection opened for `id`, if any.
    public func connection(for id: DiscoveredDevice.ID) -> FakeHIDConnection? {
        connections.withLock { $0[id] }
    }

    public func open(_ id: DiscoveredDevice.ID) throws(HIDConnectionError) -> any HIDConnection {
        let connection = FakeHIDConnection()
        connections.withLock { $0[id] = connection }
        return connection
    }
}
