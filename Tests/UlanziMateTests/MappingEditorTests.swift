import Testing
import UlanziActions
@testable import UlanziMate

private let save = Shortcut(keyCode: 1, modifiers: .command)
private let figma = ProfileSelection.app(bundleID: "com.figma.Desktop")

struct MappingEditorTests {
    private let withFigma = MappingEditor.addingApp(MappingSet(), bundleID: "com.figma.Desktop", name: "Figma")

    @Test func choicesDependOnTheProfile() {
        #expect(MappingEditor.choices(for: .global) == [.factory, .shortcut, .function, .disabled])
        #expect(MappingEditor.choices(for: figma) == [.useGlobal, .factory, .shortcut, .function, .disabled])
    }

    @Test func defaultsAreFactoryAndUseGlobal() {
        #expect(MappingEditor.choice(withFigma, .global, .key1Press) == .factory)
        #expect(MappingEditor.choice(withFigma, figma, .key1Press) == .useGlobal)
    }

    @Test func factoryInGlobalIsStoredAsNoEntry() {
        let set = MappingEditor.choosing(withFigma, .global, .key2Press, .factory)
        #expect(set.global.behaviors.isEmpty)
        #expect(!set.hasOverrides)
    }

    @Test func explicitFactoryInAppIsKept() {
        let set = MappingEditor.choosing(withFigma, figma, .key2Press, .factory)
        #expect(MappingEditor.choice(set, figma, .key2Press) == .factory)
        let back = MappingEditor.choosing(set, figma, .key2Press, .useGlobal)
        #expect(MappingEditor.choice(back, figma, .key2Press) == .useGlobal)
    }

    @Test func choosingShortcutWaitsForARecording() {
        #expect(MappingEditor.choosing(withFigma, .global, .key2Press, .shortcut) == withFigma)
        let set = MappingEditor.setting(withFigma, .global, .key2Press, to: .shortcut(save))
        #expect(MappingEditor.choice(set, .global, .key2Press) == .shortcut)
        #expect(MappingEditor.shortcut(set, .global, .key2Press) == save)
        #expect(MappingEditor.globalSummary(set, .key3Press) == "Factory: ⎋ Escape")
        #expect(MappingEditor.globalSummary(set, .key2Press) == "⌘S")
    }

    @Test func choosingFunctionWaitsForAPick() {
        #expect(MappingEditor.choosing(withFigma, figma, .knobRight, .function) == withFigma)
        let set = MappingEditor.setting(withFigma, figma, .knobRight, to: .function(.volumeUp))
        #expect(MappingEditor.choice(set, figma, .knobRight) == .function)
        #expect(MappingEditor.function(set, figma, .knobRight) == .volumeUp)
        #expect(MappingEditor.shortcut(set, figma, .knobRight) == nil)
        let global = MappingEditor.setting(set, .global, .key1Press, to: .function(.dictation))
        #expect(MappingEditor.globalSummary(global, .key1Press) == "Start/stop dictation")
    }

    @Test func disabled() {
        let set = MappingEditor.choosing(withFigma, figma, .knobLeft, .disabled)
        #expect(set.resolve(.knobLeft, frontmostBundleID: "com.figma.Desktop") == .disabled)
        #expect(set.resolve(.knobLeft, frontmostBundleID: nil) == .factory)
    }

    @Test func addingAnExistingAppKeepsItsMapping() {
        let set = MappingEditor.choosing(withFigma, figma, .knobLeft, .disabled)
        #expect(MappingEditor.addingApp(set, bundleID: "com.figma.Desktop", name: "Figma") == set)
    }

    @Test func appsAreSortedByNameAndRemovable() {
        var set = MappingEditor.addingApp(withFigma, bundleID: "com.apple.Safari", name: "Safari")
        set = MappingEditor.addingApp(set, bundleID: "com.apple.dt.Xcode", name: "xcode")
        #expect(MappingEditor.apps(set).map(\.name) == ["Figma", "Safari", "xcode"])
        #expect(MappingEditor.apps(MappingEditor.removingApp(set, bundleID: "com.apple.Safari")).map(\.name) == ["Figma", "xcode"])
    }

    @Test func specialKeyNames() {
        #expect(KeyNames.display(Shortcut(keyCode: 36, modifiers: [.command, .shift])) == "⇧⌘↩")
        #expect(KeyNames.display(Shortcut(keyCode: 122)) == "F1")
    }

    @Test func everyPressHasAFactorySummary() {
        for trigger in Trigger.allCases where !trigger.isLongPress {
            #expect(!MappingEditor.factorySummary(trigger).isEmpty, "\(trigger)")
        }
        #expect(MappingEditor.factorySummary(.d100hTopLeftLongPress) == "Same as press")
    }
}
