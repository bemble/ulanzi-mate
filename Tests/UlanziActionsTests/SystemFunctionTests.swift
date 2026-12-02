import Foundation
import Testing
@testable import UlanziActions

private let figma = "com.figma.Desktop"

struct SystemFunctionTests {
    @Test func catalogListsEveryFunctionOnceInCategoryOrder() {
        let catalog = SystemFunction.catalog
        #expect(catalog.map(\.category) == SystemFunction.Category.allCases)
        #expect(catalog.flatMap(\.functions) == SystemFunction.allCases)
    }

    @Test func functionIsAnOverride() {
        #expect(MappingSet(global: Profile(behaviors: [.key1Press: .function(.dictation)])).hasOverrides)
    }

    @Test func functionRoundTrips() throws {
        let set = MappingSet(
            global: Profile(behaviors: [.key1Press: .function(.dictation)]),
            apps: [figma: AppProfile(name: "Figma", profile: Profile(behaviors: [.knobLeft: .function(.volumeDown)]))]
        )
        let data = try JSONEncoder().encode(set)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("\"function\""))
        #expect(json.contains("\"dictation\""))
        #expect(try JSONDecoder().decode(MappingSet.self, from: data) == set)
    }

    @Test func unknownFunctionFallsBackToFactoryAndKeepsTheRest() throws {
        let json = """
        {"global": {"behaviors": {
            "key1Press": {"type": "function", "function": "teleport"},
            "key2Press": {"type": "function", "function": "playPause"},
            "key3Press": {"type": "disabled"}
        }}, "apps": {}}
        """
        let set = try JSONDecoder().decode(MappingSet.self, from: Data(json.utf8))
        #expect(set.resolve(.key1Press, frontmostBundleID: nil) == .factory)
        #expect(set.resolve(.key2Press, frontmostBundleID: nil) == .function(.playPause))
        #expect(set.resolve(.key3Press, frontmostBundleID: nil) == .disabled)
    }

    @Test func scrollFunctionsAreScrollEvents() {
        #expect(SystemFunction.scrollUp.events == [.scroll(lines: 1)])
        #expect(SystemFunction.scrollDown.events == [.scroll(lines: -1)])
        #expect(SystemFunction.scrollLeft.events == [.scrollHorizontally(lines: 1)])
        #expect(SystemFunction.scrollRight.events == [.scrollHorizontally(lines: -1)])
        #expect(SystemFunction.volumeUp.events == [.function(.volumeUp)])
    }

    @Test func mapperFiresAFunctionOncePerTrigger() {
        var mapper = InputMapperCore<ContinuousClock.Instant>(
            mappings: MappingSet(global: Profile(behaviors: [
                .key1Press: .function(.dictation),
                .knobLeft: .function(.scrollUp)
            ])),
            factory: VibeKeyFactory.actions
        )
        let now = ContinuousClock.now
        #expect(mapper.handle(.key(.key1, isDown: true), at: now, frontmostBundleID: nil) == [.function(.dictation)])
        #expect(mapper.advance(to: now.advanced(by: .seconds(2)), frontmostBundleID: nil).isEmpty)
        #expect(mapper.handle(.key(.key1, isDown: false), at: now.advanced(by: .seconds(3)), frontmostBundleID: nil).isEmpty)
        #expect(mapper.handle(.step(.knobLeft), at: now, frontmostBundleID: nil) == [.scroll(lines: 1)])
    }

    @Test func spotlightShortcutDefaultsToCommandSpace() {
        let commandSpace = Shortcut(keyCode: 49, modifiers: .command)
        #expect(SystemFunctionPerformer.spotlightShortcut(from: nil) == commandSpace)
        #expect(SystemFunctionPerformer.spotlightShortcut(from: ["enabled": true, "value": ["parameters": [1]]]) == commandSpace)
    }

    @Test func spotlightShortcutFollowsTheUserSetting() {
        // ⌥Space: character 32, key 49, NSEvent option flag.
        let entry: [String: Any] = ["enabled": true, "value": ["parameters": [32, 49, 524_288], "type": "standard"]]
        #expect(SystemFunctionPerformer.spotlightShortcut(from: entry) == Shortcut(keyCode: 49, modifiers: .option))
    }
}
