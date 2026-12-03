import Foundation
import Testing
import UlanziActions

private let save = Behavior.shortcut(Shortcut(keyCode: 1, modifiers: .command))
private let zoomIn = Behavior.shortcut(Shortcut(keyCode: 24, modifiers: .command))
private let figma = "com.figma.Desktop"

struct ResolutionTests {
    @Test func emptyMappingIsFactoryEverywhere() {
        let set = MappingSet()
        for trigger in Trigger.allCases {
            #expect(set.resolve(trigger, frontmostBundleID: nil) == .factory)
            #expect(set.resolve(trigger, frontmostBundleID: figma) == .factory)
        }
        #expect(!set.hasOverrides)
    }

    @Test func globalAppliesInEveryApp() {
        let set = MappingSet(global: Profile(behaviors: [.key2Press: save]))
        #expect(set.resolve(.key2Press, frontmostBundleID: nil) == save)
        #expect(set.resolve(.key2Press, frontmostBundleID: figma) == save)
        #expect(set.resolve(.key1Press, frontmostBundleID: figma) == .factory)
    }

    @Test func appProfileWinsOnlyInThatApp() {
        let set = MappingSet(apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.knobRight: zoomIn]))])
        #expect(set.resolve(.knobRight, frontmostBundleID: figma) == zoomIn)
        #expect(set.resolve(.knobRight, frontmostBundleID: "com.apple.Safari") == .factory)
        #expect(set.resolve(.knobRight, frontmostBundleID: nil) == .factory)
    }

    @Test func missingInAppProfileFallsBackToGlobal() {
        let set = MappingSet(
            global: Profile(behaviors: [.key2Press: save]),
            apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.knobRight: zoomIn]))]
        )
        #expect(set.resolve(.key2Press, frontmostBundleID: figma) == save)
    }

    @Test(arguments: [Behavior.factory, .disabled])
    func appProfileCanUndoGlobal(_ explicit: Behavior) {
        let set = MappingSet(
            global: Profile(behaviors: [.key2Press: save]),
            apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.key2Press: explicit]))]
        )
        #expect(set.resolve(.key2Press, frontmostBundleID: figma) == explicit)
        #expect(set.resolve(.key2Press, frontmostBundleID: nil) == save)
    }

    @Test func explicitFactoryIsNotAnOverride() {
        let set = MappingSet(
            global: Profile(behaviors: [.key1Press: .factory]),
            apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.knobLeft: .factory]))]
        )
        #expect(!set.hasOverrides)
    }

    @Test func disabledOrShortcutAnywhereIsAnOverride() {
        #expect(MappingSet(global: Profile(behaviors: [.key3Press: .disabled])).hasOverrides)
        #expect(MappingSet(apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.knobLeft: zoomIn]))]).hasOverrides)
    }
}

struct MappingCodingTests {
    @Test func roundTrips() throws {
        let set = MappingSet(
            global: Profile(behaviors: [.key2Press: save, .key3Press: .disabled, .key1Press: .factory]),
            apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.knobRight: zoomIn]))]
        )
        let data = try JSONEncoder().encode(set)
        #expect(try JSONDecoder().decode(MappingSet.self, from: data) == set)
    }

    @Test func triggersAreReadableKeys() throws {
        let data = try JSONEncoder().encode(Profile(behaviors: [.key2Press: .disabled]))
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"key2Press\""))
        #expect(json.contains("\"disabled\""))
    }

    @Test func modifierSymbolsFollowMacOSOrder() {
        #expect(Modifiers([.command, .shift, .option, .control, .function]).symbols == "fn ⌃⌥⇧⌘")
    }

    @Test func tenTriggersFourLongPresses() {
        #expect(Trigger.allCases.count == 10)
        #expect(Trigger.allCases.filter(\.isLongPress).count == 4)
    }
}
