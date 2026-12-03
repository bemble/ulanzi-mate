/// A system action that can't be recorded as a keyboard shortcut (spec 0005).
/// Device-agnostic: any trigger of any device can use any function.
public enum SystemFunction: String, CaseIterable, Codable, Sendable {
    case playPause, nextTrack, previousTrack
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case scrollUp, scrollDown, scrollLeft, scrollRight
    case dictation, dictationLanguage, missionControl, showDesktop, spotlight, lockScreen

    public enum Category: String, CaseIterable, Sendable {
        case media = "Media"
        case sound = "Sound"
        case display = "Display"
        case scroll = "Scroll"
        case system = "System"
    }

    public var category: Category {
        switch self {
        case .playPause, .nextTrack, .previousTrack: .media
        case .volumeUp, .volumeDown, .mute: .sound
        case .brightnessUp, .brightnessDown: .display
        case .scrollUp, .scrollDown, .scrollLeft, .scrollRight: .scroll
        case .dictation, .dictationLanguage, .missionControl, .showDesktop, .spotlight, .lockScreen: .system
        }
    }

    public var title: String {
        switch self {
        case .playPause: "Play/Pause"
        case .nextTrack: "Next track"
        case .previousTrack: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .brightnessUp: "Brightness up"
        case .brightnessDown: "Brightness down"
        case .scrollUp: "Scroll up"
        case .scrollDown: "Scroll down"
        case .scrollLeft: "Scroll left"
        case .scrollRight: "Scroll right"
        case .dictation: "Start/stop dictation"
        case .dictationLanguage: "Switch dictation language"
        case .missionControl: "Mission Control"
        case .showDesktop: "Show desktop"
        case .spotlight: "Spotlight"
        case .lockScreen: "Lock screen"
        }
    }

    /// The catalog grouped by category, in menu order.
    public static var catalog: [(category: Category, functions: [SystemFunction])] {
        Category.allCases.map { category in (category, allCases.filter { $0.category == category }) }
    }

    /// The synthetic events performing this function.
    var events: [SyntheticEvent] {
        switch self {
        // Mouse-wheel sign: positive is "away from the user", like the knob's right.
        case .scrollUp: [.scroll(lines: 1)]
        case .scrollDown: [.scroll(lines: -1)]
        case .scrollLeft: [.scrollHorizontally(lines: 1)]
        case .scrollRight: [.scrollHorizontally(lines: -1)]
        default: [.function(self)]
        }
    }
}
