import AppKit
import ApplicationServices
import CoreGraphics
import os

private let logger = Logger(subsystem: "app.ulanzimate", category: "functions")

/// Dictation functions, driven through Accessibility in the frontmost app:
/// macOS has no public API to start dictation or change its language there.
enum Dictation {
    // MARK: - Start/stop

    /// Starts or stops dictation through the frontmost app's Edit menu. AppKit
    /// adds "Start Dictation" (`startDictation:`) there, renamed "Stop Dictation"
    /// (`stopDictation:`) while dictation runs; identifiers are language-independent.
    /// After Escape the item can stay on Stop for a while although dictation
    /// ended: pressing it resyncs, then Start is pressed (plan 0005 › Notes).
    /// A synthetic dictation key does nothing.
    static func toggle() async {
        guard let pid = focusedApplicationPID() else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        let isRunning = dictationIndicator(app) != nil
        let item = dictationMenuItem(app)
        logger.notice("Dictation: running \(isRunning), menu item \(item?.identifier ?? "none", privacy: .public)")
        guard let item else { return }
        if isRunning || item.identifier == startDictation {
            AXUIElementPerformAction(item.element, kAXPressAction as CFString)
            return
        }
        // Stale Stop item: dictation already ended (Escape).
        AXUIElementPerformAction(item.element, kAXPressAction as CFString)
        for _ in 0 ..< 20 {
            try? await Task.sleep(for: .milliseconds(50))
            if let start = dictationMenuItem(app), start.identifier == startDictation {
                AXUIElementPerformAction(start.element, kAXPressAction as CFString)
                return
            }
        }
        logger.notice("Dictation: Start item didn't come back")
    }

    /// The app with keyboard focus. Usually the frontmost app, but a floating
    /// panel (like Claude's Quick Entry) can have focus without its app being
    /// frontmost.
    static func focusedApplicationPID() -> pid_t? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 1)
        var pid: pid_t = 0
        if let focused = element(systemWide, kAXFocusedApplicationAttribute), AXUIElementGetPid(focused, &pid) == .success {
            let frontmost = NSWorkspace.shared.frontmostApplication
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?"
            logger.notice("Focused app \(name, privacy: .public) (\(pid)); frontmost \(frontmost?.localizedName ?? "?", privacy: .public)")
            return pid
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    private static let startDictation = "startDictation:"
    private static let stopDictation = "stopDictation:"

    /// The Start or Stop Dictation item, in any top-level menu.
    private static func dictationMenuItem(_ app: AXUIElement) -> (element: AXUIElement, identifier: String)? {
        guard let menuBar = element(app, kAXMenuBarAttribute) else { return nil }
        for barItem in children(menuBar) {
            for menu in children(barItem) {
                for item in children(menu) {
                    if let identifier = string(item, kAXIdentifierAttribute), identifier == startDictation || identifier == stopDictation {
                        return (item, identifier)
                    }
                }
            }
        }
        return nil
    }

    /// The dictation popup's mic button, present while dictation runs.
    private static func dictationIndicator(_ app: AXUIElement) -> AXUIElement? {
        windows(app).lazy.compactMap { findIdentifier("DictationIndicator", in: $0, depth: 0) }.first
    }

    private static func findIdentifier(_ identifier: String, in element: AXUIElement, depth: Int) -> AXUIElement? {
        if string(element, kAXIdentifierAttribute) == identifier {
            return element
        }
        guard depth < 4 else { return nil }
        return children(element).lazy.compactMap { findIdentifier(identifier, in: $0, depth: depth + 1) }.first
    }

    // MARK: - Dictation language

    /// Picks the next dictation language in the dictation popup, as a click on
    /// its language label then on a language would. The popup is a dialog of
    /// the frontmost app with `DictationLanguage` buttons, described by locale
    /// (`en_US`): one while collapsed (the current language), one per language
    /// once expanded. Does nothing while dictation is off (plan 0005 › Notes).
    static func switchLanguage() async {
        guard let pid = focusedApplicationPID() else { return }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        var buttons = dictationLanguageButtons(app)
        if buttons.isEmpty, let indicator = dictationIndicator(app) {
            // The popup may hide its label once the user speaks; hovering may bring it back.
            hover(indicator)
            buttons = await waitFor(app) { !$0.isEmpty }
        }
        if buttons.isEmpty, dictationMenuItem(app)?.identifier == stopDictation {
            // After speaking the popup is gone: restart dictation to get the label back.
            buttons = await restartForLabel(app)
        }
        guard let current = buttons.first.flatMap({ string($0, kAXDescriptionAttribute) }) else {
            logger.notice("Dictation language: no label in pid \(pid); windows \(windowSummary(app), privacy: .public)")
            return
        }
        if buttons.count == 1 {
            // A real click, as AXPress opens the list but leaves it unreadable.
            click(buttons[0])
            buttons = await waitFor(app) { $0.count > 1 }
        }
        guard buttons.count > 1 else {
            logger.notice("Dictation language: list didn't open; windows \(windowSummary(app), privacy: .public)")
            return
        }
        for attempt in 1 ... 2 {
            // Let the list finish appearing, so the buttons are where their frames say.
            try? await Task.sleep(for: .milliseconds(200))
            let languages = dictationLanguageButtons(app).compactMap { button in
                string(button, kAXDescriptionAttribute).map { (button, $0) }
            }
            guard languages.count > 1 else { return } // closed: done
            // The expanded list includes the current language; take the one after it.
            let index = languages.firstIndex { $0.1 == current } ?? 0
            let (target, name) = languages[(index + 1) % languages.count]
            click(target)
            let after = await waitFor(app) { $0.count <= 1 }
            logger.notice("Dictation language: attempt \(attempt) clicked \(name, privacy: .public), buttons after \(after.count)")
            if after.count <= 1 {
                return
            }
        }
    }

    /// Stops and starts dictation, then waits up to 2 s for the language label.
    private static func restartForLabel(_ app: AXUIElement) async -> [AXUIElement] {
        guard let stop = dictationMenuItem(app), stop.identifier == stopDictation else { return [] }
        AXUIElementPerformAction(stop.element, kAXPressAction as CFString)
        for _ in 0 ..< 20 {
            try? await Task.sleep(for: .milliseconds(50))
            if let start = dictationMenuItem(app), start.identifier == startDictation {
                AXUIElementPerformAction(start.element, kAXPressAction as CFString)
                break
            }
        }
        var buttons: [AXUIElement] = []
        for _ in 0 ..< 40 where buttons.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
            buttons = dictationLanguageButtons(app)
        }
        logger.notice("Dictation language: restarted dictation, label found \(!buttons.isEmpty)")
        return buttons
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

    /// Moves the pointer over the element (it stays there until the next click).
    private static func hover(_ element: AXUIElement) {
        guard let frame = frame(element) else { return }
        CGEvent(
            mouseEventSource: CGEventSource(stateID: .hidSystemState),
            mouseType: .mouseMoved,
            mouseCursorPosition: CGPoint(x: frame.midX, y: frame.midY),
            mouseButton: .left
        )?.post(tap: .cghidEventTap)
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
}
