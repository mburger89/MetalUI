import MetalUICore
import MetalUILayout

// The keyboard-focus tooltip's opt-in (ruling `MN-AY`, record 530). SwiftUI shows no tooltip for keyboard focus
// (`docs/probes/swiftui-help-keyboard-focus.swift`), so this is MetalUI's own and off by default.

/// The environment key behind `.helpOnKeyboardFocus(_:)`. An internal custom key, as `MenuIndicatorKey` is: a `Bool`
/// compares, so a retained subtree's key sees a change.
struct HelpOnKeyboardFocusKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Whether the `help` below also shows for keyboard focus, written by `.helpOnKeyboardFocus(_:)`.
    var helpOnKeyboardFocus: Bool {
        get { self[HelpOnKeyboardFocusKey.self] }
        set { self[HelpOnKeyboardFocusKey.self] = newValue }
    }
}

extension ElementGroup {
    /// Also shows `help(_:)`'s tooltip for the control keyboard focus lands on — **MetalUI-only** (class M, `MN-AY`;
    /// SwiftUI shows `help` under the pointer only).
    ///
    /// An environment write, so it may sit at the app's root; the nearest writer wins. When Tab or Shift-Tab (or Tab
    /// leaving a hosted native view) moves focus, the tooltip of the focused element — or of its nearest ancestor on
    /// the same layer that has `help` — appears after the hover tooltip's 1.0 s, below the element's leading edge,
    /// flipped above it and kept inside the window as needed. Focus that arrives any other way (a click,
    /// `focus(_:)`, `@FocusState`, accessibility) shows none, and the model-driven `help { location in }` has no point
    /// to be asked about, so it shows none either.
    ///
    /// It is hidden by a key press, a press of any button, a wheel, pinch or rotation, focus moving by any path, the
    /// element going away, the window no longer being key, a menu or alert opening, and the pointer entering an element
    /// with `help` (whose tooltip takes over). Other pointer movement, a key release and a modifier key leave it.
    public func helpOnKeyboardFocus(_ enabled: Bool = true) -> EnvironmentScope<Self> {
        environment(\.helpOnKeyboardFocus, enabled)
    }
}
