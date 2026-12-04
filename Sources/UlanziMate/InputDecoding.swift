import os
import UlanziActions
import UlanziProtocol

private let logger = Logger(subsystem: "app.ulanzimate", category: "input")

/// Device reports → device-agnostic input events.
extension InputController {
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

    nonisolated static func inputEvent(_ event: D100HEvent) -> InputEvent? {
        switch event {
        case let .key(control, isDown):
            return mappedKey(control).map { .key($0, isDown: isDown) }
        case .dialStep(.dialLeft):
            return .step(.d100hDialLeft)
        case .dialStep:
            return .step(.d100hDialRight)
        case let .otherKey(usage, modifiers, isDown):
            guard let keyCode = HIDKeyboard.virtualKeyCode(usage: usage) else { return nil }
            return .otherKey(keyCode: keyCode, modifiers: HIDKeyboard.modifiers(hidBits: modifiers), isDown: isDown)
        case let .unhandled(bytes):
            logger.debug("Unhandled D100H report \(bytes.map { String(format: "%02X", $0) }.joined(separator: " "), privacy: .public)")
            return nil
        }
    }

    nonisolated static func mappedKey(_ control: D100HControl) -> MappedKey? {
        switch control {
        case .topLeft: .d100hTopLeft
        case .topMiddle: .d100hTopMiddle
        case .topRight: .d100hTopRight
        case .leftTop: .d100hLeftTop
        case .leftBottom: .d100hLeftBottom
        case .rightTop: .d100hRightTop
        case .rightBottom: .d100hRightBottom
        case .dialPress: .d100hDial
        case .dialLeft, .dialRight: nil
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
