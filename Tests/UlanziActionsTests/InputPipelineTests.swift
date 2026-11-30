import Testing
import UlanziActions
import UlanziTestSupport

private let save = Shortcut(keyCode: 1, modifiers: .command)

struct InputPipelineTests {
    @Test func longPressFiresWhenTheClockReachesTheDelay() async {
        let clock = TestClock()
        let poster = RecordingEventPoster()
        let mappings = MappingSet(global: Profile(behaviors: [.key2LongPress: .shortcut(save)]))
        let pipeline = InputPipeline(mappings: mappings, factory: VibeKeyFactory.actions, poster: poster, clock: clock)

        await pipeline.handle(.key(.key2, isDown: true))
        await waitUntil { clock.sleeperCount == 1 }
        clock.advance(by: .milliseconds(499))
        #expect(poster.posted.isEmpty)
        clock.advance(by: .milliseconds(1))
        await waitUntil { poster.posted.count == 2 }
        #expect(poster.posted == [
            .key(keyCode: 1, modifiers: .command, isDown: true), .key(keyCode: 1, modifiers: .command, isDown: false)
        ])
        await pipeline.handle(.key(.key2, isDown: false))
        #expect(poster.posted.count == 2)
    }

    @Test func frontmostAppSelectsTheProfile() async {
        let poster = RecordingEventPoster()
        let mappings = MappingSet(apps: ["com.example": AppProfile(name: "Example", profile: Profile(behaviors: [.knobLeft: .disabled]))])
        let pipeline = InputPipeline(mappings: mappings, factory: VibeKeyFactory.actions, poster: poster, clock: TestClock())

        await pipeline.handle(.step(.knobLeft))
        await pipeline.setFrontmost("com.example")
        await pipeline.handle(.step(.knobLeft))
        #expect(poster.posted == [.scroll(lines: -1)])
    }
}
