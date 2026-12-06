import MetalUIPlatform

/// The hardware keyboard's keys as the framework's `KeyEvent`s (ruling `UK-G`): one table that spells every
/// special key the way `AppKitPlatform`'s key path does, so a shortcut, a text field's editing keys and the
/// terminal's encoder read the same characters on a Mac and an iPad. AppKit gives the function keys
/// `NSEvent` characters in the private-use area (`U+F700` up, `U+F701` down, `U+F702` left, `U+F703` right,
/// `U+F704`...`U+F717` F1-F20, `U+F728` forward delete, `U+F729` Home, `U+F72B` End, `U+F72C` Page Up,
/// `U+F72D` Page Down), Return `"\r"`, the keypad's Enter `"\u{3}"`, Tab `"\t"` (`"\u{19}"` with Shift),
/// Escape `"\u{1B}"` and Backspace `"\u{7F}"`; the pure function here is `UIKey`'s values in, a `KeyEvent` out.
///
/// Pure Swift, no UIKit, so the table is tested without a keyboard.
enum UIKitKeyMapping {
    /// `UIKeyModifierFlags` raw values.
    static let shiftFlag: UInt = 0x20000
    static let controlFlag: UInt = 0x40000
    static let optionFlag: UInt = 0x80000
    static let commandFlag: UInt = 0x100000
    static let keypadFlag: UInt = 0x200000

    /// `UIKeyModifierFlags` as the framework's `Modifiers` (Caps Lock and the keypad flag are not modifiers).
    static func modifiers(flags: UInt) -> Modifiers {
        var m: Modifiers = []
        if flags & shiftFlag != 0 { m.insert(.shift) }
        if flags & controlFlag != 0 { m.insert(.control) }
        if flags & optionFlag != 0 { m.insert(.option) }
        if flags & commandFlag != 0 { m.insert(.command) }
        return m
    }

    /// The modifier a HID usage is (the eight modifier keys, 224...231), or nil.
    static func modifier(forHIDUsage usage: Int) -> Modifiers? {
        switch usage {
        case 225, 229: return .shift
        case 224, 228: return .control
        case 226, 230: return .option
        case 227, 231: return .command
        default: return nil
        }
    }

    private static func scalar(_ value: UInt32) -> String {
        Unicode.Scalar(value).map { String(Character($0)) } ?? ""
    }

    /// The characters AppKit produces for a key that is not text, by HID usage: arrows, Home, End, the page
    /// keys, forward delete, Insert, the function keys, Return, keypad Enter, Escape, Backspace and Tab.
    static func specialCharacters(hidUsage usage: Int, shift: Bool) -> String? {
        switch usage {
        case 82: return scalar(0xF700)   // up
        case 81: return scalar(0xF701)   // down
        case 80: return scalar(0xF702)   // left
        case 79: return scalar(0xF703)   // right
        case 74: return scalar(0xF729)   // Home
        case 77: return scalar(0xF72B)   // End
        case 75: return scalar(0xF72C)   // Page Up
        case 78: return scalar(0xF72D)   // Page Down
        case 76: return scalar(0xF728)   // forward delete
        case 73: return scalar(0xF727)   // Insert
        case 58...69: return scalar(0xF704 + UInt32(usage - 58))     // F1-F12
        case 104...111: return scalar(0xF710 + UInt32(usage - 104))  // F13-F20
        case 40: return "\r"
        case 88: return "\u{3}"
        case 41: return "\u{1B}"
        case 42: return "\u{7F}"
        case 43: return shift ? "\u{19}" : "\t"
        default: return nil
        }
    }

    /// Whether a HID usage is on the numeric keypad: Num Lock through keypad `.`, keypad `=`.
    static func isKeypad(hidUsage usage: Int) -> Bool { (83...99).contains(usage) || usage == 103 }

    /// The US layout's unshifted character for a punctuation or digit usage and the character Shift makes of
    /// it there, to recover `unshiftedKey` (UIKit has no unshifted lookup): used only when the key's own
    /// characters are the US shifted ones, so another layout leaves `unshiftedKey` empty.
    private static let usShifted: [Int: (plain: String, shifted: String)] = [
        30: ("1", "!"), 31: ("2", "@"), 32: ("3", "#"), 33: ("4", "$"), 34: ("5", "%"),
        35: ("6", "^"), 36: ("7", "&"), 37: ("8", "*"), 38: ("9", "("), 39: ("0", ")"),
        45: ("-", "_"), 46: ("=", "+"), 47: ("[", "{"), 48: ("]", "}"), 49: ("\\", "|"),
        51: (";", ":"), 52: ("'", "\""), 53: ("`", "~"), 54: (",", "<"), 55: (".", ">"), 56: ("/", "?")
    ]

    /// The `KeyEvent` for a key press. `characters` and `charactersIgnoringModifiers` are `UIKey`'s, used for
    /// text keys; a special key's come from the table, whatever `UIKey` spelled them.
    static func keyEvent(hidUsage: Int, characters: String, charactersIgnoringModifiers: String,
                         modifierFlags: UInt, isRepeat: Bool, timestamp: Double) -> KeyEvent {
        let mods = modifiers(flags: modifierFlags)
        let shift = mods.contains(.shift)
        let special = specialCharacters(hidUsage: hidUsage, shift: shift)
        var event = KeyEvent(charactersIgnoringModifiers: special ?? charactersIgnoringModifiers,
                             characters: special ?? characters,
                             modifiers: mods, isRepeat: isRepeat, timestamp: timestamp)
        event.isKeypad = isKeypad(hidUsage: hidUsage)
        if shift, special == nil {
            if let pair = usShifted[hidUsage], pair.shifted == charactersIgnoringModifiers {
                event.unshiftedKey = pair.plain
            } else if (4...29).contains(hidUsage) {
                event.unshiftedKey = charactersIgnoringModifiers.lowercased()
            }
        }
        return event
    }

    /// Whether `text` is typed text: every scalar printable and none in the private-use area of the function
    /// keys. The same rule as `AppKitPlatform.isPrintable`.
    static func isPrintable(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { s in
            s.value >= 0x20 && s.value != 0x7f && !(0xF700...0xF8FF).contains(s.value)
        }
    }
}
