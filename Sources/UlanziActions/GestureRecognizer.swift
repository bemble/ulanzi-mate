/// A key of a mapped device: a press, and a long press when the device reports holds.
public enum MappedKey: CaseIterable, Sendable {
    case key1, key2, key3, knob
    case d100hTopLeft, d100hTopMiddle, d100hTopRight
    case d100hLeftTop, d100hLeftBottom, d100hRightTop, d100hRightBottom
    case d100hDial

    public var press: Trigger {
        switch self {
        case .key1: .key1Press
        case .key2: .key2Press
        case .key3: .key3Press
        case .knob: .knobPress
        case .d100hTopLeft: .d100hTopLeftPress
        case .d100hTopMiddle: .d100hTopMiddlePress
        case .d100hTopRight: .d100hTopRightPress
        case .d100hLeftTop: .d100hLeftTopPress
        case .d100hLeftBottom: .d100hLeftBottomPress
        case .d100hRightTop: .d100hRightTopPress
        case .d100hRightBottom: .d100hRightBottomPress
        case .d100hDial: .d100hDialPress
        }
    }

    /// Nil for the D100H dial press, which arrives without hold information.
    public var longPress: Trigger? {
        switch self {
        case .key1: .key1LongPress
        case .key2: .key2LongPress
        case .key3: .key3LongPress
        case .knob: .knobLongPress
        case .d100hTopLeft: .d100hTopLeftLongPress
        case .d100hTopMiddle: .d100hTopMiddleLongPress
        case .d100hTopRight: .d100hTopRightLongPress
        case .d100hLeftTop: .d100hLeftTopLongPress
        case .d100hLeftBottom: .d100hLeftBottomLongPress
        case .d100hRightTop: .d100hRightTopLongPress
        case .d100hRightBottom: .d100hRightBottomLongPress
        case .d100hDial: nil
        }
    }
}

/// What the recognizer reports. `began`/`ended` follow the physical key, so a
/// Factory press can be held (auto-repeat); `tap` is instantaneous.
public enum GestureOutput: Equatable, Sendable {
    case began(Trigger)
    case ended(Trigger)
    case tap(Trigger)
}

/// Turns key down/up into press and long-press triggers (spec 0004 › Triggers).
///
/// Pure state machine: the caller passes the time of each event, and calls
/// ``advance(to:)`` at ``nextDeadline`` to fire long presses.
///
/// - Without a custom long press, the press begins on key-down and ends on key-up.
/// - With one, nothing happens on key-down. Releasing before ``longPressDelay``
///   taps the press; reaching it taps the long press once, and the release is ignored.
public struct GestureRecognizer<Instant: InstantProtocol & Sendable>: Sendable where Instant.Duration == Duration {
    public static var longPressDelay: Duration {
        .seconds(1)
    }

    private enum State {
        case holding // press began
        case pending(deadline: Instant)
        case longPressed
    }

    private var states: [MappedKey: State] = [:]

    public init() {}

    public var nextDeadline: Instant? {
        states.values.compactMap {
            if case let .pending(deadline) = $0 {
                return deadline
            }
            return nil
        }.min()
    }

    public mutating func keyDown(_ key: MappedKey, at now: Instant, hasCustomLongPress: Bool) -> [GestureOutput] {
        guard states[key] == nil else { return [] } // already down
        if hasCustomLongPress {
            states[key] = .pending(deadline: now.advanced(by: Self.longPressDelay))
            return []
        }
        states[key] = .holding
        return [.began(key.press)]
    }

    public mutating func keyUp(_ key: MappedKey, at now: Instant) -> [GestureOutput] {
        switch states.removeValue(forKey: key) {
        case .holding:
            [.ended(key.press)]
        case let .pending(deadline):
            // A late timer still counts: what matters is how long the key was held.
            [.tap(now >= deadline ? key.longPress ?? key.press : key.press)]
        case .longPressed, nil:
            []
        }
    }

    public mutating func advance(to now: Instant) -> [GestureOutput] {
        var outputs: [GestureOutput] = []
        for key in MappedKey.allCases {
            if case let .pending(deadline) = states[key], now >= deadline, let longPress = key.longPress {
                states[key] = .longPressed
                outputs.append(.tap(longPress))
            }
        }
        return outputs
    }
}
