import Synchronization

/// Runs an ``InputMapperCore`` in real time: feeds it events, fires long
/// presses at their deadline and posts the result.
///
/// Mappings and the frontmost app are set synchronously and read when an
/// event arrives, so quick successive updates can't be applied out of order.
public actor InputPipeline<C: Clock> where C.Duration == Duration, C.Instant: Sendable {
    private var core: InputMapperCore<C.Instant>
    private let settings: Mutex<(mappings: MappingSet, frontmost: String?)>
    private let poster: any EventPoster
    private let clock: C
    private var timer: Task<Void, Never>?

    public init(mappings: MappingSet, factory: [Trigger: FactoryAction], poster: any EventPoster, clock: C) {
        core = InputMapperCore(mappings: mappings, factory: factory)
        settings = Mutex((mappings, nil))
        self.poster = poster
        self.clock = clock
    }

    public func handle(_ event: InputEvent) {
        let frontmost = applySettings()
        post(core.handle(event, at: clock.now, frontmostBundleID: frontmost))
        scheduleTimer()
    }

    public nonisolated func setMappings(_ mappings: MappingSet) {
        settings.withLock { $0.mappings = mappings }
    }

    public nonisolated func setFrontmost(_ bundleID: String?) {
        settings.withLock { $0.frontmost = bundleID }
    }

    /// Copies the latest mappings into the core; returns the frontmost app.
    private func applySettings() -> String? {
        let (mappings, frontmost) = settings.withLock { $0 }
        core.mappings = mappings
        return frontmost
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    private func fireDeadlines() {
        let frontmost = applySettings()
        post(core.advance(to: clock.now, frontmostBundleID: frontmost))
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.cancel()
        timer = nil
        guard let deadline = core.nextDeadline else { return }
        timer = Task { [clock] in
            do { try await clock.sleep(until: deadline, tolerance: nil) } catch { return }
            self.fireDeadlines()
        }
    }

    private func post(_ events: [SyntheticEvent]) {
        events.forEach(poster.post)
    }
}
