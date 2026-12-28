// The colour of a segmented `Picker`'s trough (ruling `SD-G`, record 539).

struct SegmentedControlTroughKey: EnvironmentKey { static let defaultValue: Color? = nil }

extension EnvironmentValues {
    /// What `.segmentedControlTrough(_:)` wrote, or `nil` for the theme's `surfaceSecondary`.
    var segmentedControlTrough: Color? {
        get { self[SegmentedControlTroughKey.self] }
        set { self[SegmentedControlTroughKey.self] = newValue }
    }
}

extension ElementGroup {
    /// The colour of the trough behind the segments of the segmented `Picker`s below (`SD-G`). `nil`, the default, is
    /// the theme's `surfaceSecondary`. The selected segment, the labels and the shape are unchanged, and a toolbar's
    /// native segmented control ignores it. The nearest writer wins. Spell a colour for each scheme with
    /// `Color(light:dark:)`. MetalUI-only: SwiftUI has no such modifier.
    public func segmentedControlTrough(_ color: Color?) -> EnvironmentScope<Self> {
        environment(\.segmentedControlTrough, color)
    }
}
