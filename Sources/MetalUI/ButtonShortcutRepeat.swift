import MetalUIPlatform

// `.keyboardShortcut(..., repeats:)` (ruling `KF-AV`, record 527): MetalUI-only, in a file of its own so the public-API
// census classes it apart from `Button`'s SwiftUI surface.

extension Button {
    /// `keyboardShortcut(_:modifiers:)` that says what a held key does (`KF-AV`, class M: SwiftUI has no such option and runs
    /// its action once per key repeat, probe `swiftui-command-repeat.swift`). With `repeats: true` it is exactly
    /// `keyboardShortcut(_:modifiers:)`. With `repeats: false` the press that goes down runs the action once, and the key's
    /// autorepeats run nothing and are consumed: no focused field, `onKeyPress`, Tab or `onInput` hears them, and nothing
    /// beeps. Releasing and pressing again runs it again. It holds for a button in a window and for a menu-bar command item.
    public func keyboardShortcut(_ key: KeyEquivalent, modifiers: EventModifiers = .primary, repeats: Bool) -> Self {
        keyboardShortcut(KeyboardShortcut(key, modifiers: modifiers), repeats: repeats)
    }

    /// `keyboardShortcut(_:modifiers:repeats:)` with a whole shortcut, such as `.defaultAction`; `nil` removes the shortcut.
    public func keyboardShortcut(_ shortcut: KeyboardShortcut?, repeats: Bool) -> Self {
        var copy = self
        copy.shortcut = shortcut
        copy.shortcutRepeats = repeats
        return copy
    }
}
