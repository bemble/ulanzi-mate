/// The app-facing surface of a VibeKey connection, so the app can be tested
/// with a fake.
public protocol VibeKeyMonitor: Sendable {
    var statusUpdates: AsyncStream<VibeKeyStatus> { get }
    func start() async
    func hostWillSleep() async
    func hostDidWake() async
    func close() async
    /// Writes one device setting and waits for the device to confirm it.
    func change(_ setting: VibeKeySetting) async throws(VibeKeySettingError)
}

extension VibeKeySession: VibeKeyMonitor {}
