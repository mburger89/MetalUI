import MetalUICore
import MetalUILayout

/// The environment key behind `.menuIndicator(_:)` (ruling `MN-AV`). An internal custom key: SwiftUI's is private too
/// (`View.menuIndicator(_:)` is the only public spelling). A `Visibility` compares, so a retained subtree's key sees a
/// change (`EE-F`).
struct MenuIndicatorKey: EnvironmentKey { static let defaultValue = Visibility.automatic }

extension EnvironmentValues {
    /// Whether the menus below draw their pull-down indicator, written by `.menuIndicator(_:)`. `.automatic` in a bare
    /// value.
    var menuIndicator: Visibility {
        get { self[MenuIndicatorKey.self] }
        set { self[MenuIndicatorKey.self] = newValue }
    }

    /// The text a menu's label is followed by: the indicator, or nothing under `.hidden` (`MN-AV` item 2) and on a touch window,
    /// where a `Menu`'s label has no chevron (`UC-F`, `IOS-M1`).
    var menuIndicatorText: String { menuIndicator == .hidden || usesTouchStyles ? "" : " \u{2304}" }
}

extension ElementGroup {
    /// Sets the visibility of the indicator the menus in this content draw after their label — SwiftUI's
    /// `menuIndicator(_:)` (ruling `MN-AV`; probe `swiftui-menu-indicator.swift`, arms `I0`..`P4`). `.hidden` removes the
    /// chevron (and its width) from a `Menu` and from a `.menu`-style `Picker`; `.automatic` and `.visible` draw it, for a
    /// text label, a `Label` and an image-only label alike, as SwiftUI does. An environment write: it reaches every menu
    /// below and the nearest writer wins. A submenu row's arrow is not an indicator and is not affected.
    public func menuIndicator(_ visibility: Visibility) -> EnvironmentScope<Self> {
        environment(\.menuIndicator, visibility)
    }
}
