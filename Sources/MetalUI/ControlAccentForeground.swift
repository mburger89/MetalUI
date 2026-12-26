// The colour of what a control draws on its accent (rulings `SD-F` and `BY-R`, record 533): the label of a tinted
// selected segment and the checkbox's checkmark.

struct ControlAccentForegroundKey: EnvironmentKey { static let defaultValue: Color? = nil }

extension EnvironmentValues {
    /// What `.controlAccentForeground(_:)` wrote, or `nil` for the luminance rule (`prefersDarkMark(on:)`).
    var controlAccentForeground: Color? {
        get { self[ControlAccentForegroundKey.self] }
        set { self[ControlAccentForegroundKey.self] = newValue }
    }
}

extension ElementGroup {
    /// The colour of what the controls below draw **on** their accent: the checkmark of an on `.checkbox` `Toggle` and
    /// the label of a tinted segmented `Picker`'s selected segment (`BY-R`). `nil`, the default, chooses white or black
    /// by the accent's relative luminance (black above 0.49, as SwiftUI's). The nearest writer wins. It applies only
    /// while the window is key and the control enabled for the checkmark, and never replaces a colour the label sets
    /// itself. MetalUI-only: SwiftUI has no such modifier.
    public func controlAccentForeground(_ color: Color?) -> EnvironmentScope<Self> {
        environment(\.controlAccentForeground, color)
    }
}
