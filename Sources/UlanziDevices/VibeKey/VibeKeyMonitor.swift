/// The app-facing surface of a VibeKey connection, so the app can be tested
/// with a fake.
public protocol VibeKeyMonitor: Sendable {
    var statusUpdates: AsyncStream<VibeKeyStatus> { get }
    func start() async
    func hostWillSleep() async
    func hostDidWake() async
    func close() async
}

extension VibeKeySession: VibeKeyMonitor {}
