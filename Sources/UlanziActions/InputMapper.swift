/// A device input, already decoded, in device-agnostic terms.
public enum InputEvent: Equatable, Sendable {
    case key(MappedKey, isDown: Bool)
    /// One knob or dial detent: a `…Left` or `…Right` trigger.
    case step(Trigger)
    /// A keystroke the device sent that isn't a known control: passed through.
    case otherKey(keyCode: UInt16, modifiers: Modifiers, isDown: Bool)
}

/// An event to post to macOS.
public enum SyntheticEvent: Equatable, Sendable {
    case key(keyCode: UInt16, modifiers: Modifiers, isDown: Bool)
    /// Mouse-wheel lines, with the device's sign: negative for knob left.
    case scroll(lines: Int)
    /// Horizontal wheel lines: positive scrolls left, as a vertical positive scrolls up.
    case scrollHorizontally(lines: Int)
    /// A system function performed at once (media key, dictation, …).
    case function(SystemFunction)
}

/// What a control does without the app.
public enum FactoryAction: Equatable, Sendable {
    case key(Shortcut)
    case scroll(lines: Int)
    /// A system action performed at once (media keys, volume).
    case function(SystemFunction)
}

public enum VibeKeyFactory {
    /// The VibeKey's factory behavior, from the captures (vibekey.md › Composite interface).
    /// Long presses have none: a key just acts as a plain press.
    public static let actions: [Trigger: FactoryAction] = [
        .key1Press: .key(Shortcut(keyCode: 4, modifiers: .command)), // ⌘H
        .key2Press: .key(Shortcut(keyCode: 36)), // Return
        .key3Press: .key(Shortcut(keyCode: 53)), // Escape
        .knobPress: .key(Shortcut(keyCode: 51)), // Backspace
        .knobLeft: .scroll(lines: -1),
        .knobRight: .scroll(lines: 1)
    ]
}

public enum D100HFactory {
    /// The D100H's factory behavior on macOS, from the captures (d100h.md › Input on macOS).
    /// The dial press has no long press; the other long presses have none either:
    /// a key just acts as a plain press.
    public static let actions: [Trigger: FactoryAction] = [
        .d100hTopLeftPress: .function(.previousTrack),
        .d100hTopMiddlePress: .function(.playPause),
        .d100hTopRightPress: .function(.nextTrack),
        .d100hLeftTopPress: .key(Shortcut(keyCode: 9, modifiers: .command)), // ⌘V
        .d100hLeftBottomPress: .key(Shortcut(keyCode: 8, modifiers: .command)), // ⌘C
        .d100hRightTopPress: .key(Shortcut(keyCode: 6, modifiers: [.command, .shift])), // ⌘⇧Z
        .d100hRightBottomPress: .key(Shortcut(keyCode: 6, modifiers: .command)), // ⌘Z
        .d100hDialPress: .function(.mute),
        .d100hDialLeft: .function(.volumeDown),
        .d100hDialRight: .function(.volumeUp)
    ]
}

/// Input events → synthetic events, for a device whose own output is
/// suppressed (ADR 0002). Pure: the caller supplies time and the frontmost app.
///
/// Behaviors are resolved when a trigger fires. A Factory key that went down
/// always gets its matching key-up, even if the mapping or the frontmost app
/// changed in between.
public struct InputMapperCore<Instant: InstantProtocol & Sendable>: Sendable where Instant.Duration == Duration {
    public var mappings: MappingSet
    private let factory: [Trigger: FactoryAction]
    private var recognizer = GestureRecognizer<Instant>()
    /// Factory keys currently held down, by the trigger that pressed them.
    private var heldFactoryKeys: [Trigger: Shortcut] = [:]

    public init(mappings: MappingSet, factory: [Trigger: FactoryAction]) {
        self.mappings = mappings
        self.factory = factory
    }

    public var nextDeadline: Instant? {
        recognizer.nextDeadline
    }

    public mutating func handle(_ event: InputEvent, at now: Instant, frontmostBundleID: String?) -> [SyntheticEvent] {
        switch event {
        case let .key(key, isDown: true):
            let hasCustomLongPress = key.longPress.map { mappings.resolve($0, frontmostBundleID: frontmostBundleID) != .factory } ?? false
            let outputs = recognizer.keyDown(key, at: now, hasCustomLongPress: hasCustomLongPress)
            return perform(outputs, frontmostBundleID: frontmostBundleID)
        case let .key(key, isDown: false):
            return perform(recognizer.keyUp(key, at: now), frontmostBundleID: frontmostBundleID)
        case let .step(trigger):
            return perform([.tap(trigger)], frontmostBundleID: frontmostBundleID)
        case let .otherKey(keyCode, modifiers, isDown):
            return [.key(keyCode: keyCode, modifiers: modifiers, isDown: isDown)]
        }
    }

    public mutating func advance(to now: Instant, frontmostBundleID: String?) -> [SyntheticEvent] {
        perform(recognizer.advance(to: now), frontmostBundleID: frontmostBundleID)
    }

    private mutating func perform(_ outputs: [GestureOutput], frontmostBundleID: String?) -> [SyntheticEvent] {
        outputs.flatMap { output -> [SyntheticEvent] in
            switch output {
            case let .began(trigger):
                fire(trigger, holding: true, frontmostBundleID: frontmostBundleID)
            case let .tap(trigger):
                fire(trigger, holding: false, frontmostBundleID: frontmostBundleID)
            case let .ended(trigger):
                heldFactoryKeys.removeValue(forKey: trigger).map {
                    [.key(keyCode: $0.keyCode, modifiers: $0.modifiers, isDown: false)]
                } ?? []
            }
        }
    }

    /// Fires `trigger`. With `holding`, a Factory key stays down until `.ended`.
    private mutating func fire(_ trigger: Trigger, holding: Bool, frontmostBundleID: String?) -> [SyntheticEvent] {
        switch mappings.resolve(trigger, frontmostBundleID: frontmostBundleID) {
        case .disabled:
            return []
        case let .shortcut(shortcut):
            return Self.tap(shortcut)
        case let .function(function):
            return function.events
        case .factory:
            switch factory[trigger] {
            case let .key(shortcut) where holding:
                heldFactoryKeys[trigger] = shortcut
                return [.key(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, isDown: true)]
            case let .key(shortcut):
                return Self.tap(shortcut)
            case let .scroll(lines):
                return [.scroll(lines: lines)]
            case let .function(function):
                return function.events
            case nil:
                return []
            }
        }
    }

    private static func tap(_ shortcut: Shortcut) -> [SyntheticEvent] {
        [
            .key(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, isDown: true),
            .key(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, isDown: false)
        ]
    }
}
