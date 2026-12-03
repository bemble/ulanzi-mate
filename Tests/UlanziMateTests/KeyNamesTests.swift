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

struct ModifierKeyTests {
    @Test func modifierKeysAloneHaveNames() {
        #expect(KeyNames.display(Shortcut(keyCode: 57)) == "⇪ Caps Lock")
        #expect(KeyNames.display(Shortcut(keyCode: 54)) == "Right ⌘")
        #expect(KeyNames.display(Shortcut(keyCode: 61)) == "Right ⌥")
    }

    @Test func sidesAreToldApart() {
        let rightCommandDown = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x10)
        #expect(ModifierKey.rightCommand.isDown(in: rightCommandDown))
        #expect(!ModifierKey.leftCommand.isDown(in: rightCommandDown))
        #expect(!ModifierKey.rightCommand.isDown(in: []))
        #expect(ModifierKey.capsLock.isDown(in: .maskAlphaShift))
    }

    @Test func syntheticFlagsCarryTheSide() {
        #expect(ModifierKey.rightCommand.flags(isDown: true, base: []).rawValue
            == CGEventFlags.maskCommand.rawValue | 0x10)
        #expect(ModifierKey.rightCommand.flags(isDown: false, base: .maskShift) == .maskShift)
        #expect(ModifierKey.capsLock.flags(isDown: true, base: []) == .maskAlphaShift)
        #expect(ModifierKey(keyCode: 0) == nil)
    }
}
