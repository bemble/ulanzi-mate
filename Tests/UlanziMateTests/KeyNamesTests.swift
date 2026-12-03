import CoreGraphics
import Testing
import UlanziActions
@testable import UlanziMate

struct KeyNamesTests {
    @Test func capturedKeystrokeKeepsItsModifiers() {
        let shortcut = KeyNames.shortcut(keyCode: 2, flags: [.maskCommand, .maskAlternate, .maskControl])
        #expect(shortcut == Shortcut(keyCode: 2, modifiers: [.command, .option, .control]))
    }

    @Test func arrowsAndFunctionKeysDropTheImplicitFn() {
        #expect(KeyNames.shortcut(keyCode: 123, flags: [.maskSecondaryFn, .maskShift]) == Shortcut(keyCode: 123, modifiers: .shift))
        #expect(KeyNames.shortcut(keyCode: 0, flags: .maskSecondaryFn) == Shortcut(keyCode: 0, modifiers: .function))
    }
}
