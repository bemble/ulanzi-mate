import Synchronization

/// A ``BLEBatteryReader`` driven by hand, for tests and previews.
public final class FakeBLEBatteryReader: BLEBatteryReader {
    private let stream: AsyncStream<BLEReaderUpdate>
    private let continuation: AsyncStream<BLEReaderUpdate>.Continuation
    private let state = Mutex<(started: [UInt16], refreshes: Int)>(([], 0))

    public init() {
        (stream, continuation) = AsyncStream.makeStream(of: BLEReaderUpdate.self)
    }

    /// Product IDs ``updates(vendorID:productID:)`` was called with.
    public var startedProductIDs: [UInt16] {
        state.withLock { $0.started }
    }

    public var refreshCount: Int {
        state.withLock { $0.refreshes }
    }

    public func updates(vendorID _: UInt16, productID: UInt16) -> AsyncStream<BLEReaderUpdate> {
        state.withLock { $0.started.append(productID) }
        return stream
    }

    public func refresh() {
        state.withLock { $0.refreshes += 1 }
    }

    public func send(_ update: BLEReaderUpdate) {
        continuation.yield(update)
    }
}
