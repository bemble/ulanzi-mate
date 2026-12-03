/// A ``DeviceDiscovery`` driven by hand, for tests and previews.
///
/// Supports a single consumer: call ``events(for:)`` once, then ``send(_:)``.
public final class FakeDeviceDiscovery: DeviceDiscovery {
    private let stream: AsyncStream<DiscoveryEvent>
    private let continuation: AsyncStream<DiscoveryEvent>.Continuation

    public init(initial: [DiscoveryEvent] = []) {
        (stream, continuation) = AsyncStream.makeStream(of: DiscoveryEvent.self)
        initial.forEach { continuation.yield($0) }
    }

    public func events(for _: Set<HIDMatch>) -> AsyncStream<DiscoveryEvent> {
        stream
    }

    public func send(_ event: DiscoveryEvent) {
        continuation.yield(event)
    }

    public func finish() {
        continuation.finish()
    }
}
