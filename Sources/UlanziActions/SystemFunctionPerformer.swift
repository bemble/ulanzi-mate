import AppKit
import ApplicationServices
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
        case .dictation: pressFrontmostMenuItem(identifier: "startDictation:")
        case .dictationLanguage: Task.detached { await switchDictationLanguage() }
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

    private static func tapShortcut(_ shortcut: Shortcut) {
        let source = CGEventSource(stateID: .hidSystemState)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: shortcut.keyCode, keyDown: isDown) else { continue }
            event.flags = CGEventPoster.flags(shortcut.modifiers)
            event.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Menu items

    /// Presses a menu item of the frontmost app, found by its AppKit identifier
    /// (language-independent), in any top-level menu. AppKit adds "Start
    /// Dictation" (`startDictation:`) to Edit menus; a synthetic dictation key
    /// does nothing (plan 0005 › Notes).
    private static func pressFrontmostMenuItem(identifier: String) {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        guard let menuBar = element(app, kAXMenuBarAttribute) else { return }
        for barItem in children(menuBar) {
            for menu in children(barItem) {
                for item in children(menu) where string(item, kAXIdentifierAttribute) == identifier {
                    AXUIElementPerformAction(item, kAXPressAction as CFString)
                    return
                }
            }
        }
    }

    // MARK: - Dictation language

    /// Picks the next dictation language in the dictation popup, as a click on
    /// its language label then on a language would. The popup is a dialog of
    /// the frontmost app with `DictationLanguage` buttons, described by locale
    /// (`en_US`): one while collapsed (the current language), one per language
    /// once expanded. Does nothing while dictation is off (plan 0005 › Notes).
    static func switchDictationLanguage() async {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var buttons = dictationLanguageButtons(app)
        guard let current = buttons.first.flatMap({ string($0, kAXDescriptionAttribute) }) else { return }
        if buttons.count == 1 {
            AXUIElementPerformAction(buttons[0], kAXPressAction as CFString)
            for _ in 0 ..< 20 {
                try? await Task.sleep(for: .milliseconds(50))
                buttons = dictationLanguageButtons(app)
                if buttons.count > 1 {
                    break
                }
            }
        }
        let languages = buttons.compactMap { button in string(button, kAXDescriptionAttribute).map { (button, $0) } }
        guard languages.count > 1 else { return }
        // The expanded list starts with the current language; take the one after it.
        let index = languages.firstIndex { $0.1 == current } ?? 0
        AXUIElementPerformAction(languages[(index + 1) % languages.count].0, kAXPressAction as CFString)
    }

    private static func dictationLanguageButtons(_ app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else { return [] }
        for window in windows where string(window, kAXSubroleAttribute) == kAXDialogSubrole {
            let buttons = children(window).filter { string($0, kAXIdentifierAttribute) == "DictationLanguage" }
            if !buttons.isEmpty {
                return buttons
            }
        }
        return []
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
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
