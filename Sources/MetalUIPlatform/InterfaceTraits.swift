/// What a window is shown on (ruling `UC-A`): a desktop or a touch device, whether its width is compact, and the
/// system's text size. A platform window reports it once and again on a change; `Window` stamps it into the root
/// environment only when it is not ``desktop``, so a desktop frame does no new work.
public struct PlatformInterfaceTraits: Equatable, Sendable {
    /// What the window is shown on.
    public enum Idiom: Sendable, Hashable {
        /// A pointer and keyboard device: macOS, Linux, Windows.
        case desktop
        /// A touch device: iOS and iPadOS.
        case touch
    }

    /// The system's text size, one case per Dynamic Type size.
    public enum TextSize: Sendable, Hashable, CaseIterable {
        case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge
        case accessibility1, accessibility2, accessibility3, accessibility4, accessibility5
    }

    /// What the window is shown on.
    public var idiom: Idiom
    /// Whether the window's width is compact (an iPhone in portrait, a narrow Slide Over).
    public var isHorizontallyCompact: Bool
    /// The system's text size.
    public var textSize: TextSize

    /// Traits with every field given, each defaulting to a desktop window's.
    public init(idiom: Idiom = .desktop, isHorizontallyCompact: Bool = false, textSize: TextSize = .large) {
        self.idiom = idiom
        self.isHorizontallyCompact = isHorizontallyCompact
        self.textSize = textSize
    }

    /// A desktop window: the default every platform window answers.
    public static let desktop = PlatformInterfaceTraits()

    /// An iPad at the default text size.
    public static let touch = PlatformInterfaceTraits(idiom: .touch)
}
