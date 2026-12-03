/// Converts HID keyboard usages (page 0x07) to macOS virtual key codes.
///
/// Both identify a physical key position, so the keyboard layout applies to
/// a re-posted key exactly as it does to the device's own (ADR 0002).
public enum HIDKeyboard {
    public static func virtualKeyCode(usage: UInt8) -> UInt16? {
        table[usage]
    }

    /// HID modifier bits (left and right Ctrl, Shift, Alt, GUI) to ``Modifiers``.
    public static func modifiers(hidBits bits: UInt8) -> Modifiers {
        var modifiers: Modifiers = []
        if bits & 0x11 != 0 {
            modifiers.insert(.control)
        }
        if bits & 0x22 != 0 {
            modifiers.insert(.shift)
        }
        if bits & 0x44 != 0 {
            modifiers.insert(.option)
        }
        if bits & 0x88 != 0 {
            modifiers.insert(.command)
        }
        return modifiers
    }

    private static let letters: [UInt16] = [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]
    private static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29] // 1…9, 0
    private static let row: [UInt16] = [36, 53, 51, 48, 49, 27, 24, 33, 30, 42, 42, 41, 39, 50, 43, 47, 44, 57] // 0x28…0x39
    private static let functionKeys: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111] // F1…F12
    private static let navigation: [UInt16] = [114, 115, 116, 117, 119, 121, 124, 123, 125, 126] // 0x49…0x52
    private static let highFunctionKeys: [UInt16] = [105, 107, 113, 106, 64, 79, 80, 90] // F13…F20

    private static let table: [UInt8: UInt16] = {
        var table: [UInt8: UInt16] = [:]
        func add(_ codes: [UInt16], from first: UInt8) {
            for (offset, code) in codes.enumerated() {
                table[first + UInt8(offset)] = code
            }
        }
        add(letters, from: 0x04)
        add(digits, from: 0x1E)
        add(row, from: 0x28)
        add(functionKeys, from: 0x3A)
        add(navigation, from: 0x49)
        add(highFunctionKeys, from: 0x68)
        table[0x64] = 10 // non-US \ (ISO section key)
        return table
    }()
}
