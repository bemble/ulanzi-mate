import AppKit
import CoreGraphics
import Foundation

/// Performs the ``SystemFunction``s that aren't plain scrolling, with public
/// mechanisms only (spec 0005, plan 0005 › Notes for what was checked).
enum SystemFunctionPerformer {
    static func perform(_ function: SystemFunction) {
        if let key = auxKeys[function] {
            postAuxKey(key)
            return
        }
        switch function {
        case .dictation: tapKey(dictationKeyCode)
        case .missionControl: runMissionControl(arguments: [])
        case .showDesktop: runMissionControl(arguments: ["1"])
        case .spotlight: tapShortcut(spotlightShortcut)
        case .lockScreen: tapShortcut(Shortcut(keyCode: 12, modifiers: [.control, .command])) // ⌃⌘Q
        default: break // scrolling is posted as scroll events
        }
    }

    // MARK: - Media, sound and display keys

    /// `NX_KEYTYPE_*` from IOKit's `ev_keymap.h`, as sent by Apple keyboards.
    private enum NXKey {
        static let soundUp: Int32 = 0
        static let soundDown: Int32 = 1
        static let brightnessUp: Int32 = 2
        static let brightnessDown: Int32 = 3
        static let mute: Int32 = 7
        static let play: Int32 = 16
        static let fast: Int32 = 19
        static let rewind: Int32 = 20
    }

    private static let auxKeys: [SystemFunction: Int32] = [
        .playPause: NXKey.play, .nextTrack: NXKey.fast, .previousTrack: NXKey.rewind,
        .volumeUp: NXKey.soundUp, .volumeDown: NXKey.soundDown, .mute: NXKey.mute,
        .brightnessUp: NXKey.brightnessUp, .brightnessDown: NXKey.brightnessDown
    ]

    /// Posts an "auxiliary control button" system event, down then up, like
    /// the media keys of an Apple keyboard (volume shows the system indicator).
    private static func postAuxKey(_ key: Int32) {
        for isDown in [true, false] {
            let state: Int32 = isDown ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) << 8),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8, // NX_SUBTYPE_AUX_CONTROL_BUTTONS
                data1: Int((key << 16) | (state << 8)),
                data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Keys

    /// The dictation (microphone) key of recent Apple keyboards.
    private static let dictationKeyCode: UInt16 = 0xB0

    private static func tapKey(_ keyCode: UInt16) {
        tapShortcut(Shortcut(keyCode: keyCode))
    }

    private static func tapShortcut(_ shortcut: Shortcut) {
        let source = CGEventSource(stateID: .hidSystemState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: isDown) else { continue }
            event.flags = CGEventPoster.flags(shortcut.modifiers)
            event.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Mission Control

    /// Mission Control's own app: no argument opens it, "1" shows the desktop.
    private static func runMissionControl(arguments: [String]) {
        let url = URL(filePath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control")
        _ = try? Process.run(url, arguments: arguments)
    }

    // MARK: - Spotlight

    /// The user's Spotlight shortcut (symbolic hot key 64), ⌘Space by default.
    static var spotlightShortcut: Shortcut {
        let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        return spotlightShortcut(from: hotKeys?["64"] as? [String: Any])
    }

    /// Parses a symbolic hot key entry: `value.parameters` is
    /// `[character, virtual key code, NSEvent modifier flags]`.
    static func spotlightShortcut(from entry: [String: Any]?) -> Shortcut {
        let fallback = Shortcut(keyCode: 49, modifiers: .command) // ⌘Space
        guard let entry,
              entry["enabled"] as? Bool ?? true,
              let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [Int],
              parameters.count == 3,
              let keyCode = UInt16(exactly: parameters[1])
        else { return fallback }
        let flags = NSEvent.ModifierFlags(rawValue: UInt(parameters[2]))
        var modifiers: Modifiers = []
        if flags.contains(.control) {
            modifiers.insert(.control)
        }
        if flags.contains(.option) {
            modifiers.insert(.option)
        }
        if flags.contains(.shift) {
            modifiers.insert(.shift)
        }
        if flags.contains(.command) {
            modifiers.insert(.command)
        }
        return Shortcut(keyCode: keyCode, modifiers: modifiers)
    }
}
