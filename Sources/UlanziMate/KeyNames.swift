import AppKit
import Carbon.HIToolbox
import UlanziActions

/// Human-readable names for ``Shortcut``s, following the current keyboard layout.
enum KeyNames {
    static func display(_ shortcut: Shortcut) -> String {
        shortcut.modifiers.symbols + name(keyCode: shortcut.keyCode)
    }

    static func name(keyCode: UInt16) -> String {
        if let modifierKey = ModifierKey(keyCode: keyCode) {
            return modifierNames[modifierKey] ?? "Key \(keyCode)"
        }
        if let special = special[Int(keyCode)] {
            return special
        }
        return layoutCharacter(keyCode)?.uppercased() ?? "Key \(keyCode)"
    }

    /// Converts a recorded `NSEvent` into a ``Shortcut``.
    static func shortcut(from event: NSEvent) -> Shortcut {
        let flags = event.modifierFlags
        return shortcut(
            keyCode: event.keyCode,
            control: flags.contains(.control),
            option: flags.contains(.option),
            shift: flags.contains(.shift),
            command: flags.contains(.command),
            function: flags.contains(.function)
        )
    }

    /// Converts a keystroke taken by an event tap into a ``Shortcut``.
    static func shortcut(keyCode: UInt16, flags: CGEventFlags) -> Shortcut {
        shortcut(
            keyCode: keyCode,
            control: flags.contains(.maskControl),
            option: flags.contains(.maskAlternate),
            shift: flags.contains(.maskShift),
            command: flags.contains(.maskCommand),
            function: flags.contains(.maskSecondaryFn)
        )
    }

    // swiftlint:disable:next function_parameter_count
    private static func shortcut(keyCode: UInt16, control: Bool, option: Bool, shift: Bool, command: Bool, function: Bool) -> Shortcut {
        var modifiers: Modifiers = []
        if control {
            modifiers.insert(.control)
        }
        if option {
            modifiers.insert(.option)
        }
        if shift {
            modifiers.insert(.shift)
        }
        if command {
            modifiers.insert(.command)
        }
        // Arrows and function keys always carry Fn; keep Fn only when it was meant.
        if function, special[Int(keyCode)] == nil {
            modifiers.insert(.function)
        }
        return Shortcut(keyCode: keyCode, modifiers: modifiers)
    }

    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Help: "Help",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19", kVK_F20: "F20"
    ]

    private static let modifierNames: [ModifierKey: String] = [
        .leftCommand: "Left ⌘", .rightCommand: "Right ⌘", .leftShift: "Left ⇧", .rightShift: "Right ⇧",
        .leftOption: "Left ⌥", .rightOption: "Right ⌥", .leftControl: "Left ⌃", .rightControl: "Right ⌃",
        .capsLock: "⇪ Caps Lock", .function: "fn"
    ]

    /// The character the key types in the current layout, without modifiers.
    private static func layoutCharacter(_ keyCode: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, characters.count, &length, &characters
            )
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}
