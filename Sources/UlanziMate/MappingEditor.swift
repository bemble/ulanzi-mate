import UlanziActions

/// Which profile the Settings page edits.
enum ProfileSelection: Hashable {
    case global
    case app(bundleID: String)
}

/// The behavior menu of a trigger row.
enum BehaviorChoice: Hashable, CaseIterable {
    case useGlobal, factory, shortcut, function, disabled

    var title: String {
        switch self {
        case .useGlobal: "Use global"
        case .factory: "Factory"
        case .shortcut: "Shortcut"
        case .function: "Function"
        case .disabled: "Disabled"
        }
    }
}

/// Pure editing operations on a ``MappingSet``, for the Settings window.
enum MappingEditor {
    static func choices(for profile: ProfileSelection) -> [BehaviorChoice] {
        profile == .global ? [.factory, .shortcut, .function, .disabled] : BehaviorChoice.allCases
    }

    /// The behavior stored in `profile` (not resolved): `nil` means Factory
    /// in the global profile and "use global" in an app profile.
    static func stored(_ set: MappingSet, _ profile: ProfileSelection, _ trigger: Trigger) -> Behavior? {
        switch profile {
        case .global: set.global.behaviors[trigger]
        case let .app(bundleID): set.apps[bundleID]?.profile.behaviors[trigger]
        }
    }

    static func choice(_ set: MappingSet, _ profile: ProfileSelection, _ trigger: Trigger) -> BehaviorChoice {
        switch stored(set, profile, trigger) {
        case nil: profile == .global ? .factory : .useGlobal
        case .factory: .factory
        case .shortcut: .shortcut
        case .function: .function
        case .disabled: .disabled
        }
    }

    static func function(_ set: MappingSet, _ profile: ProfileSelection, _ trigger: Trigger) -> SystemFunction? {
        if case let .function(function) = stored(set, profile, trigger) {
            return function
        }
        return nil
    }

    static func shortcut(_ set: MappingSet, _ profile: ProfileSelection, _ trigger: Trigger) -> Shortcut? {
        if case let .shortcut(shortcut) = stored(set, profile, trigger) {
            return shortcut
        }
        return nil
    }

    /// Stores `behavior` (`nil` = remove the entry). Factory is stored as
    /// "no entry" in the global profile, to keep the file minimal.
    static func setting(_ set: MappingSet, _ profile: ProfileSelection, _ trigger: Trigger, to behavior: Behavior?) -> MappingSet {
        var set = set
        switch profile {
        case .global:
            set.global.behaviors[trigger] = behavior == .factory ? nil : behavior
        case let .app(bundleID):
            set.apps[bundleID]?.profile.behaviors[trigger] = behavior
        }
        return set
    }

    /// Applies a menu choice. `.shortcut` and `.function` keep an existing
    /// value; without one, nothing changes until one is recorded or picked.
    static func choosing(_ set: MappingSet, _ profile: ProfileSelection, _ trigger: Trigger, _ choice: BehaviorChoice) -> MappingSet {
        switch choice {
        case .useGlobal: setting(set, profile, trigger, to: nil)
        case .factory: setting(set, profile, trigger, to: .factory)
        case .disabled: setting(set, profile, trigger, to: .disabled)
        case .shortcut, .function: set
        }
    }

    /// What Factory does for `trigger`, as captured on the device (vibekey.md, d100h.md).
    static func factorySummary(_ trigger: Trigger) -> String {
        trigger.isLongPress ? "Same as press" : factorySummaries[trigger] ?? ""
    }

    private static let factorySummaries: [Trigger: String] = [
        .key1Press: "⌘H, hides the front app",
        .key2Press: "↩ Return",
        .key3Press: "⎋ Escape",
        .knobPress: "⌫ Delete",
        .knobLeft: "Scroll",
        .knobRight: "Scroll",
        .d100hTopLeftPress: "Previous track",
        .d100hTopMiddlePress: "Play/Pause",
        .d100hTopRightPress: "Next track",
        .d100hLeftTopPress: "⌘V, paste",
        .d100hLeftBottomPress: "⌘C, copy",
        .d100hRightTopPress: "⌘⇧Z, redo",
        .d100hRightBottomPress: "⌘Z, undo",
        .d100hDialPress: "Mute",
        .d100hDialLeft: "Volume down",
        .d100hDialRight: "Volume up"
    ]

    /// What an app row inherits, shown next to "Use global".
    static func globalSummary(_ set: MappingSet, _ trigger: Trigger) -> String {
        switch set.global.behaviors[trigger] ?? .factory {
        case .factory: "Factory: \(factorySummary(trigger))"
        case .disabled: "Disabled"
        case let .shortcut(shortcut): KeyNames.display(shortcut)
        case let .function(function): function.title
        }
    }

    static func addingApp(_ set: MappingSet, bundleID: String, name: String) -> MappingSet {
        var set = set
        if set.apps[bundleID] == nil {
            set.apps[bundleID] = AppProfile(name: name)
        }
        return set
    }

    static func removingApp(_ set: MappingSet, bundleID: String) -> MappingSet {
        var set = set
        set.apps[bundleID] = nil
        return set
    }

    /// App profiles sorted by name, for the picker.
    static func apps(_ set: MappingSet) -> [(bundleID: String, name: String)] {
        set.apps.map { ($0.key, $0.value.name) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
