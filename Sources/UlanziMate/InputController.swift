import Foundation
import Observation
import os
import UlanziActions
import UlanziDevices
import UlanziProtocol
import UlanziTransport

private let logger = Logger(subsystem: "app.ulanzimate", category: "input")

/// Owns the VibeKey mappings and, when they override something, takes the
/// VibeKey's keyboard / mouse interface exclusively and runs the input
/// pipeline (ADR 0002). With no override, it never touches the device.
@MainActor
@Observable
final class InputController {
    /// Device key in the mappings file.
    static let vibeKeyFileKey = "vibeKey"

    private(set) var vibeKeyMappings: MappingSet
    private(set) var accessibilityGranted: Bool
    /// Whether the VibeKey's own keystrokes are currently suppressed.
    private(set) var isOverriding = false

    /// Opens the composite interface exclusively.
    typealias InputOpener = @Sendable (DiscoveredDevice.ID) throws -> any HIDConnection

    private let store: MappingStore?
    private let accessibility: any AccessibilityPermission
    private let openInput: InputOpener
    private let pollInterval: Duration
    private let pipeline: InputPipeline<ContinuousClock>
    @ObservationIgnored private var file: MappingsFile
    @ObservationIgnored private var inputID: DiscoveredDevice.ID?
    @ObservationIgnored private var connection: (any HIDConnection)?
    @ObservationIgnored private var readTask: Task<Void, Never>?
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    init(
        store: MappingStore?,
        accessibility: any AccessibilityPermission,
        poster: any EventPoster,
        pollInterval: Duration = .seconds(2),
        openInput: @escaping InputOpener
    ) {
        self.store = store
        self.accessibility = accessibility
        self.openInput = openInput
        self.pollInterval = pollInterval
        file = store?.load() ?? MappingsFile()
        let mappings = file.devices[Self.vibeKeyFileKey] ?? MappingSet()
        vibeKeyMappings = mappings
        accessibilityGranted = accessibility.isGranted
        pipeline = InputPipeline(mappings: mappings, factory: VibeKeyFactory.actions, poster: poster, clock: ContinuousClock())
        watchAccessibilityIfNeeded()
    }

    /// Accessibility is missing while something is mapped: shortcuts can't fire.
    var needsAccessibility: Bool {
        vibeKeyMappings.hasOverrides && !accessibilityGranted
    }

    // MARK: - Inputs from the app

    /// The VibeKey composite interface appeared (`id`) or went away (`nil`).
    func setVibeKeyInput(_ id: DiscoveredDevice.ID?) {
        guard id != inputID else { return }
        release()
        inputID = id
        reconcile()
    }

    func setFrontmost(_ bundleID: String?) {
        pipeline.setFrontmost(bundleID)
    }

    func updateVibeKey(_ mappings: MappingSet) {
        guard mappings != vibeKeyMappings else { return }
        vibeKeyMappings = mappings
        file.devices[Self.vibeKeyFileKey] = mappings
        do {
            try store?.save(file)
        } catch {
            logger.error("Could not save mappings: \(error, privacy: .public)")
        }
        pipeline.setMappings(mappings)
        if mappings.hasOverrides, !accessibilityGranted {
            accessibility.request()
        }
        watchAccessibilityIfNeeded()
        reconcile()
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
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        release()
        Task { await pipeline.stop() }
    }

    // MARK: - Seizing

    /// Seizes only when there's an override, a device, and permission to post
    /// events; otherwise the device keeps its factory behavior.
    private func reconcile() {
        let shouldOverride = inputID != nil && vibeKeyMappings.hasOverrides && accessibilityGranted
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

    // MARK: - Decoding

    nonisolated static func inputEvent(_ event: VibeKeyCompositeEvent) -> InputEvent? {
        switch event {
        case let .key(control, isDown):
            return mappedKey(control).map { .key($0, isDown: isDown) }
        case .knobStep(.knobLeft):
            return .step(.knobLeft)
        case .knobStep:
            return .step(.knobRight)
        case let .otherKey(usage, modifiers, isDown):
            guard let keyCode = HIDKeyboard.virtualKeyCode(usage: usage) else { return nil }
            return .otherKey(keyCode: keyCode, modifiers: HIDKeyboard.modifiers(hidBits: modifiers), isDown: isDown)
        case let .unhandled(bytes):
            logger.debug("Unhandled VibeKey report \(bytes.map { String(format: "%02X", $0) }.joined(separator: " "), privacy: .public)")
            return nil
        }
    }

    nonisolated static func mappedKey(_ control: VibeKeyControl) -> MappedKey? {
        switch control {
        case .key1: .key1
        case .key2: .key2
        case .key3: .key3
        case .knobPress: .knob
        case .knobLeft, .knobRight: nil
        }
    }
}
