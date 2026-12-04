import Foundation
import Observation
import os
import UlanziActions
import UlanziDevices
import UlanziProtocol
import UlanziTransport

private let logger = Logger(subsystem: "app.ulanzimate", category: "input")

/// Owns the mappings of every device and, while they override something,
/// silences the device's own actions and runs its input pipeline: the VibeKey
/// by seizing its composite interface (ADR 0002), the D100H by filtering its
/// events (ADR 0003). With no override, it never touches a device.
@MainActor
@Observable
final class InputController {
    /// VibeKey key in the mappings file (each device's key is its `MappedDevice` raw value).
    static let vibeKeyFileKey = MappedDevice.vibeKey.rawValue

    private(set) var mappings: [MappedDevice: MappingSet]
    private(set) var accessibilityGranted: Bool
    /// Whether the VibeKey's own keystrokes are currently suppressed.
    private(set) var isOverriding = false
    /// Whether the D100H's own events are currently filtered out.
    private(set) var isOverridingD100H = false

    /// Opens a device's input interface (exclusively for the VibeKey).
    typealias InputOpener = @Sendable (DiscoveredDevice.ID) throws -> any HIDConnection

    /// What the D100H needs: a non-exclusive opener, the event filter, and the
    /// lookup of its event services (the senders to drop).
    struct D100HInput {
        let open: InputOpener
        let filter: any EventSenderFilter
        let senders: @Sendable () -> Set<UInt64>
    }

    private let store: MappingStore?
    private let accessibility: any AccessibilityPermission
    private let openInput: InputOpener
    private let d100h: D100HInput?
    private let pollInterval: Duration
    private let pipeline: InputPipeline<ContinuousClock>
    private let d100hPipeline: InputPipeline<ContinuousClock>
    @ObservationIgnored private var file: MappingsFile
    @ObservationIgnored private var inputID: DiscoveredDevice.ID?
    @ObservationIgnored private var connection: (any HIDConnection)?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var d100hID: DiscoveredDevice.ID?
    @ObservationIgnored private var d100hConnection: (any HIDConnection)?
    @ObservationIgnored private var d100hReadTask: Task<Void, Never>?
    @ObservationIgnored private var d100hRetry: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    init(
        store: MappingStore?,
        accessibility: any AccessibilityPermission,
        poster: any EventPoster,
        pollInterval: Duration = .seconds(2),
        d100h: D100HInput? = nil,
        openInput: @escaping InputOpener
    ) {
        self.store = store
        self.accessibility = accessibility
        self.openInput = openInput
        self.d100h = d100h
        self.pollInterval = pollInterval
        let file = store?.load() ?? MappingsFile()
        self.file = file
        let mappings = Dictionary(uniqueKeysWithValues: MappedDevice.allCases.map { ($0, file.devices[$0.rawValue] ?? MappingSet()) })
        self.mappings = mappings
        accessibilityGranted = accessibility.isGranted
        let clock = ContinuousClock()
        pipeline = InputPipeline(
            mappings: mappings[.vibeKey] ?? MappingSet(),
            factory: VibeKeyFactory.actions,
            poster: poster,
            clock: clock
        )
        d100hPipeline = InputPipeline(
            mappings: mappings[.d100h] ?? MappingSet(),
            factory: D100HFactory.actions,
            poster: poster,
            clock: clock
        )
        watchAccessibilityIfNeeded()
    }

    var vibeKeyMappings: MappingSet {
        mappings(for: .vibeKey)
    }

    func mappings(for device: MappedDevice) -> MappingSet {
        mappings[device] ?? MappingSet()
    }

    /// Accessibility is missing while something is mapped: shortcuts can't fire.
    var needsAccessibility: Bool {
        mappings.values.contains(where: \.hasOverrides) && !accessibilityGranted
    }

    // MARK: - Inputs from the app

    /// The VibeKey composite interface appeared (`id`) or went away (`nil`).
    func setVibeKeyInput(_ id: DiscoveredDevice.ID?) {
        guard id != inputID else { return }
        release()
        inputID = id
        reconcile()
    }

    /// The D100H appeared (`id`) or went away (`nil`).
    func setD100HInput(_ id: DiscoveredDevice.ID?) {
        guard id != d100hID else { return }
        releaseD100H()
        d100hID = id
        reconcileD100H()
    }

    func setFrontmost(_ bundleID: String?) {
        pipeline.setFrontmost(bundleID)
        d100hPipeline.setFrontmost(bundleID)
    }

    func updateVibeKey(_ mappings: MappingSet) {
        update(.vibeKey, mappings)
    }

    func update(_ device: MappedDevice, _ newMappings: MappingSet) {
        guard newMappings != mappings(for: device) else { return }
        mappings[device] = newMappings
        file.devices[device.rawValue] = newMappings
        do {
            try store?.save(file)
        } catch {
            logger.error("Could not save mappings: \(error, privacy: .public)")
        }
        switch device {
        case .vibeKey: pipeline.setMappings(newMappings)
        case .d100h: d100hPipeline.setMappings(newMappings)
        }
        if newMappings.hasOverrides, !accessibilityGranted {
            accessibility.request()
        }
        watchAccessibilityIfNeeded()
        reconcile()
        reconcileD100H()
    }

    func requestAccessibility() {
        accessibility.request()
        refreshAccessibility()
    }

    func refreshAccessibility() {
        let granted = accessibility.isGranted
        guard granted != accessibilityGranted else { return }
        accessibilityGranted = granted
        reconcile()
        reconcileD100H()
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        release()
        releaseD100H()
        Task {
            await pipeline.stop()
            await d100hPipeline.stop()
        }
    }

    // MARK: - Seizing

    /// Seizes only when there's an override, a device, and permission to post
    /// events; otherwise the device keeps its factory behavior.
    private func reconcile() {
        let shouldOverride = inputID != nil && mappings(for: .vibeKey).hasOverrides && accessibilityGranted
        if shouldOverride, connection == nil, let inputID {
            seize(inputID)
        } else if !shouldOverride {
            release()
        }
    }

    private func seize(_ id: DiscoveredDevice.ID) {
        let connection: any HIDConnection
        do {
            connection = try openInput(id)
        } catch {
            logger.error("Could not open the VibeKey input interface: \(String(describing: error), privacy: .public)")
            return
        }
        self.connection = connection
        isOverriding = true
        let pipeline = pipeline
        readTask = Task.detached {
            var decoder = VibeKeyCompositeDecoder()
            for await report in connection.inputReports {
                for event in decoder.decode(report.bytes) {
                    if let input = Self.inputEvent(event) {
                        await pipeline.handle(input)
                    }
                }
            }
        }
        logger.info("Overriding VibeKey controls")
    }

    private func release() {
        readTask?.cancel()
        readTask = nil
        connection?.close()
        if connection != nil {
            logger.info("Released the VibeKey input interface")
        }
        connection = nil
        isOverriding = false
    }

    // MARK: - D100H filtering

    /// Filters only when there's an override, a D100H, and Accessibility;
    /// otherwise the D100H keeps its factory behavior.
    private func reconcileD100H() {
        let shouldOverride = d100h != nil && d100hID != nil && mappings(for: .d100h).hasOverrides && accessibilityGranted
        if shouldOverride, d100hConnection == nil, d100hRetry == nil, let d100hID {
            overrideD100H(d100hID, attempt: 0)
        } else if !shouldOverride {
            releaseD100H()
        }
    }

    /// Starts filtering the D100H's events, then reads it: reports are only
    /// turned into actions once its own events no longer reach macOS. Its event
    /// service can appear a moment after the device, hence the retries.
    private func overrideD100H(_ id: DiscoveredDevice.ID, attempt: Int) {
        guard let d100h else { return }
        d100hRetry = nil
        let senders = d100h.senders()
        guard !senders.isEmpty else {
            guard attempt < 10 else {
                logger.error("The D100H's event service wasn't found; its controls keep their factory behavior")
                return
            }
            d100hRetry = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                self?.overrideD100H(id, attempt: attempt + 1)
            }
            return
        }
        guard d100h.filter.drop(senders: senders) else {
            logger.error("Could not filter the D100H's events")
            return
        }
        let connection: any HIDConnection
        do {
            connection = try d100h.open(id)
        } catch {
            d100h.filter.drop(senders: [])
            logger.error("Could not open the D100H: \(String(describing: error), privacy: .public)")
            return
        }
        d100hConnection = connection
        isOverridingD100H = true
        let pipeline = d100hPipeline
        d100hReadTask = Task.detached {
            var decoder = D100HDecoder()
            for await report in connection.inputReports {
                for event in decoder.decode(report.bytes) {
                    if let input = Self.inputEvent(event) {
                        await pipeline.handle(input)
                    }
                }
            }
        }
        logger.info("Overriding D100H controls")
    }

    private func releaseD100H() {
        d100hRetry?.cancel()
        d100hRetry = nil
        d100hReadTask?.cancel()
        d100hReadTask = nil
        d100hConnection?.close()
        if d100hConnection != nil {
            d100h?.filter.drop(senders: [])
            logger.info("Stopped overriding the D100H")
        }
        d100hConnection = nil
        isOverridingD100H = false
    }

    private func watchAccessibilityIfNeeded() {
        guard pollTask == nil, needsAccessibility else { return }
        pollTask = Task { [weak self, pollInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: pollInterval)
                guard let self else { return }
                refreshAccessibility()
                if !needsAccessibility {
                    pollTask = nil
                    return
                }
            }
        }
    }
}
