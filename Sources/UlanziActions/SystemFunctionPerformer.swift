import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import os

private let logger = Logger(subsystem: "app.ulanzimate", category: "functions")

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
        guard let current = buttons.first.flatMap({ string($0, kAXDescriptionAttribute) }) else {
            logger.notice("Dictation language: no dictation popup in pid \(pid)")
            return
        }
        if buttons.count == 1 {
            // A real click, as AXPress opens the list but leaves it unreadable.
            click(buttons[0])
            buttons = await waitFor(app) { $0.count > 1 }
        }
        let languages = buttons.compactMap { button in string(button, kAXDescriptionAttribute).map { (button, $0) } }
        logger.notice("Dictation language: current \(current, privacy: .public), list \(languages.map(\.1), privacy: .public)")
        guard languages.count > 1 else {
            logger.notice("Dictation language: windows \(windowSummary(app), privacy: .public)")
            return
        }
        // The expanded list includes the current language; take the one after it.
        let index = languages.firstIndex { $0.1 == current } ?? 0
        let target = languages[(index + 1) % languages.count].0
        click(target)
        let after = await waitFor(app) { $0.count <= 1 }
        logger
            .notice(
                "Dictation language: clicked \(languages[(index + 1) % languages.count].1, privacy: .public), buttons after \(after.count)"
            )
    }

    /// Polls the popup's language buttons for up to 1 s until `done`.
    private static func waitFor(_ app: AXUIElement, _ done: ([AXUIElement]) -> Bool) async -> [AXUIElement] {
        var buttons = dictationLanguageButtons(app)
        for _ in 0 ..< 20 where !done(buttons) {
            try? await Task.sleep(for: .milliseconds(50))
            buttons = dictationLanguageButtons(app)
        }
        return buttons
    }

    /// A real mouse click at the element's center; the pointer goes back where it was.
    private static func click(_ element: AXUIElement) {
        guard let frame = frame(element) else { return }
        let point = CGPoint(x: frame.midX, y: frame.midY)
        let source = CGEventSource(stateID: .hidSystemState)
        let previous = CGEvent(source: nil)?.location
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        if let previous {
            CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: previous, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
    }

    private static func frame(_ element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let positionValue, let sizeValue,
              CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        // swiftlint:disable:next force_cast
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }

    /// The `DictationLanguage` buttons of the window showing the most of them
    /// (the collapsed and expanded popups can coexist briefly), searched in
    /// every window of the app, a few levels deep.
    private static func dictationLanguageButtons(_ app: AXUIElement) -> [AXUIElement] {
        windows(app)
            .map { languageButtons(in: $0, depth: 0) }
            .max { $0.count < $1.count } ?? []
    }

    private static func windows(_ app: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func languageButtons(in element: AXUIElement, depth: Int) -> [AXUIElement] {
        if string(element, kAXIdentifierAttribute) == "DictationLanguage" {
            return [element]
        }
        guard depth < 4 else { return [] }
        return children(element).flatMap { languageButtons(in: $0, depth: depth + 1) }
    }

    /// Window roles, subroles and identifiers, for the log when nothing is found.
    private static func windowSummary(_ app: AXUIElement) -> String {
        windows(app).map { window in
            let kids = children(window).map { "\(string($0, kAXRoleAttribute) ?? "?"):\(string($0, kAXIdentifierAttribute) ?? "-")" }
            return "\(string(window, kAXSubroleAttribute) ?? "?")[\(kids.joined(separator: ","))]"
        }.joined(separator: " ")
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
