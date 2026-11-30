/// Runs an ``InputMapperCore`` in real time: feeds it events, fires long
/// presses at their deadline and posts the result.
public actor InputPipeline<C: Clock> where C.Duration == Duration, C.Instant: Sendable {
    private var core: InputMapperCore<C.Instant>
    private var frontmostBundleID: String?
    private let poster: any EventPoster
    private let clock: C
    private var timer: Task<Void, Never>?

    public init(mappings: MappingSet, factory: [Trigger: FactoryAction], poster: any EventPoster, clock: C) {
        core = InputMapperCore(mappings: mappings, factory: factory)
        self.poster = poster
        self.clock = clock
    }

    public func handle(_ event: InputEvent) {
        post(core.handle(event, at: clock.now, frontmostBundleID: frontmostBundleID))
        scheduleTimer()
    }

    public func setMappings(_ mappings: MappingSet) {
        core.mappings = mappings
    }

    public func setFrontmost(_ bundleID: String?) {
        frontmostBundleID = bundleID
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    private func fireDeadlines() {
        post(core.advance(to: clock.now, frontmostBundleID: frontmostBundleID))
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
