import Testing
import UlanziActions

private typealias Core = InputMapperCore<ContinuousClock.Instant>
private let start = ContinuousClock.now
private func time(_ milliseconds: Int) -> ContinuousClock.Instant {
    start.advanced(by: .milliseconds(milliseconds))
}

private let save = Shortcut(keyCode: 1, modifiers: .command)
private let zoomIn = Shortcut(keyCode: 24, modifiers: .command)
private let figma = "com.figma.Desktop"

private func down(_ shortcut: Shortcut) -> SyntheticEvent {
    .key(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, isDown: true)
}

private func up(_ shortcut: Shortcut) -> SyntheticEvent {
    .key(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, isDown: false)
}

private func tap(_ shortcut: Shortcut) -> [SyntheticEvent] {
    [down(shortcut), up(shortcut)]
}

private let returnKey = Shortcut(keyCode: 36)
private let commandH = Shortcut(keyCode: 4, modifiers: .command)

struct InputMapperTests {
    private func core(_ mappings: MappingSet = MappingSet()) -> Core {
        Core(mappings: mappings, factory: VibeKeyFactory.actions)
    }

    @Test func factoryKeyFollowsThePhysicalKey() {
        var mapper = core()
        #expect(mapper.handle(.key(.key2, isDown: true), at: time(0), frontmostBundleID: nil) == [down(returnKey)])
        #expect(mapper.advance(to: time(1000), frontmostBundleID: nil).isEmpty)
        #expect(mapper.handle(.key(.key2, isDown: false), at: time(3700), frontmostBundleID: nil) == [up(returnKey)])
    }

    @Test func factoryKnobScrolls() {
        var mapper = core()
        #expect(mapper.handle(.step(.knobLeft), at: time(0), frontmostBundleID: nil) == [.scroll(lines: -1)])
        #expect(mapper.handle(.step(.knobRight), at: time(0), frontmostBundleID: nil) == [.scroll(lines: 1)])
    }

    @Test func globalShortcutReplacesOnlyItsTrigger() {
        var mapper = core(MappingSet(global: Profile(behaviors: [.key2Press: .shortcut(save)])))
        #expect(mapper.handle(.key(.key2, isDown: true), at: time(0), frontmostBundleID: nil) == tap(save))
        #expect(mapper.handle(.key(.key2, isDown: false), at: time(100), frontmostBundleID: nil).isEmpty)
        #expect(mapper.handle(.key(.key1, isDown: true), at: time(200), frontmostBundleID: nil) == [down(commandH)])
    }

    @Test func appMappingOnlyInThatApp() {
        var mapper = core(MappingSet(apps: [figma: AppProfile(
            name: "Figma",
            profile: Profile(behaviors: [.knobRight: .shortcut(zoomIn)])
        )]))
        #expect(mapper.handle(.step(.knobRight), at: time(0), frontmostBundleID: figma) == tap(zoomIn))
        #expect(mapper.handle(.step(.knobRight), at: time(0), frontmostBundleID: "com.apple.Safari") == [.scroll(lines: 1)])
    }

    @Test func disabledDoesNothing() {
        var mapper = core(MappingSet(global: Profile(behaviors: [.key3Press: .disabled])))
        #expect(mapper.handle(.key(.key3, isDown: true), at: time(0), frontmostBundleID: nil).isEmpty)
        #expect(mapper.handle(.key(.key3, isDown: false), at: time(50), frontmostBundleID: nil).isEmpty)
    }

    @Test func customLongPress() {
        var mapper = core(MappingSet(global: Profile(behaviors: [.key1LongPress: .shortcut(save)])))
        // Short press: factory ⌘H tapped on release.
        #expect(mapper.handle(.key(.key1, isDown: true), at: time(0), frontmostBundleID: nil).isEmpty)
        #expect(mapper.handle(.key(.key1, isDown: false), at: time(200), frontmostBundleID: nil) == tap(commandH))
        // Long press: only the long-press shortcut.
        _ = mapper.handle(.key(.key1, isDown: true), at: time(1000), frontmostBundleID: nil)
        #expect(mapper.nextDeadline == time(2000))
        #expect(mapper.advance(to: time(2000), frontmostBundleID: nil) == tap(save))
        #expect(mapper.handle(.key(.key1, isDown: false), at: time(2500), frontmostBundleID: nil).isEmpty)
    }

    @Test func heldFactoryKeyIsReleasedEvenIfMappingChanges() {
        var mapper = core()
        _ = mapper.handle(.key(.knob, isDown: true), at: time(0), frontmostBundleID: nil)
        mapper.mappings = MappingSet(global: Profile(behaviors: [.knobPress: .disabled]))
        #expect(mapper.handle(.key(.knob, isDown: false), at: time(800), frontmostBundleID: figma) == [up(Shortcut(keyCode: 51))])
    }

    @Test func otherKeysPassThrough() {
        var mapper = core(MappingSet(global: Profile(behaviors: [.key2Press: .disabled])))
        let event = InputEvent.otherKey(keyCode: 0, modifiers: .shift, isDown: true)
        #expect(mapper.handle(event, at: time(0), frontmostBundleID: nil) == [.key(keyCode: 0, modifiers: .shift, isDown: true)])
    }
}

struct HIDKeyboardTests {
    @Test(arguments: [
        (UInt8(0x04), UInt16(0)), (0x0B, 4), (0x16, 1), (0x1D, 6), (0x1E, 18), (0x27, 29),
        (0x28, 36), (0x29, 53), (0x2A, 51), (0x2C, 49), (0x3A, 122), (0x45, 111), (0x50, 123), (0x52, 126)
    ])
    func usages(usage: UInt8, keyCode: UInt16) {
        #expect(HIDKeyboard.virtualKeyCode(usage: usage) == keyCode)
    }

    @Test func unknownUsage() {
        #expect(HIDKeyboard.virtualKeyCode(usage: 0x00) == nil)
        #expect(HIDKeyboard.virtualKeyCode(usage: 0xE0) == nil)
    }

    @Test func modifiers() {
        #expect(HIDKeyboard.modifiers(hidBits: 0x08) == .command)
        #expect(HIDKeyboard.modifiers(hidBits: 0x80) == .command)
        #expect(HIDKeyboard.modifiers(hidBits: 0x27) == [.control, .shift, .option])
    }

    @Test func d100hKeyHasALongPress() {
        var mapper = Core(mappings: MappingSet(global: Profile(behaviors: [
            .d100hLeftTopPress: .shortcut(save),
            .d100hLeftTopLongPress: .shortcut(zoomIn)
        ])), factory: [:])
        #expect(mapper.handle(.key(.d100hLeftTop, isDown: true), at: time(0), frontmostBundleID: nil).isEmpty)
        #expect(mapper.advance(to: time(1000), frontmostBundleID: nil) == tap(zoomIn))
        #expect(mapper.handle(.key(.d100hLeftTop, isDown: false), at: time(1500), frontmostBundleID: nil).isEmpty)
    }

    @Test func d100hDialPressFiresAtOnceWithoutLongPress() {
        var mapper = Core(mappings: MappingSet(global: Profile(behaviors: [.d100hDialPress: .shortcut(save)])), factory: [:])
        #expect(mapper.handle(.key(.d100hDial, isDown: true), at: time(0), frontmostBundleID: nil) == tap(save))
        #expect(mapper.nextDeadline == nil)
        #expect(mapper.handle(.key(.d100hDial, isDown: false), at: time(0), frontmostBundleID: nil).isEmpty)
    }
}
