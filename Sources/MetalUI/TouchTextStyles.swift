// The iOS text styles (`UC-C`, spec §3.1): on a touch window the eleven text styles take iOS's point sizes, one column per
// Dynamic Type size, measured by `docs/probes/swiftui-ios-text-styles.swift` (`IOS-F1`, two identical runs on iPad, iOS 27.3).

extension Font.TextStyle {
    /// The style's position in a row of ``TouchTextStyles/sizes``.
    fileprivate var touchColumn: Int {
        switch self {
        case .largeTitle: 0
        case .title: 1
        case .title2: 2
        case .title3: 3
        case .headline: 4
        case .subheadline: 5
        case .body: 6
        case .callout: 7
        case .footnote: 8
        case .caption: 9
        case .caption2: 10
        }
    }
}

enum TouchTextStyles {
    /// `IOS-F1`: twelve rows (`DynamicTypeSize` from `.xSmall` to `.accessibility5`) of eleven point sizes (`largeTitle`, `title`,
    /// `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `footnote`, `caption`, `caption2`), flat so that a
    /// lookup allocates nothing.
    static let sizes: [Double] = [
        31, 25, 19, 17, 14, 12, 14, 13, 12, 11, 11,   // xSmall
        32, 26, 20, 18, 15, 13, 15, 14, 12, 11, 11,   // small
        33, 27, 21, 19, 16, 14, 16, 15, 12, 11, 11,   // medium
        34, 28, 22, 20, 17, 15, 17, 16, 13, 12, 11,   // large
        36, 30, 24, 22, 19, 17, 19, 18, 15, 14, 13,   // xLarge
        38, 32, 26, 24, 21, 19, 21, 20, 17, 16, 15,   // xxLarge
        40, 34, 28, 26, 23, 21, 23, 22, 19, 18, 17,   // xxxLarge
        44, 38, 34, 31, 28, 25, 28, 26, 23, 22, 20,   // accessibility1
        48, 43, 39, 37, 33, 30, 33, 32, 27, 26, 24,   // accessibility2
        52, 48, 44, 43, 40, 36, 40, 38, 33, 32, 29,   // accessibility3
        56, 53, 50, 49, 47, 42, 47, 44, 38, 37, 34,   // accessibility4
        60, 58, 56, 55, 53, 49, 53, 51, 44, 43, 40    // accessibility5
    ]

    /// The point size of `style` at `size`.
    static func pointSize(_ style: Font.TextStyle, at size: DynamicTypeSize) -> Double {
        let row: Int
        switch size {
        case .xSmall: row = 0
        case .small: row = 1
        case .medium: row = 2
        case .large: row = 3
        case .xLarge: row = 4
        case .xxLarge: row = 5
        case .xxxLarge: row = 6
        case .accessibility1: row = 7
        case .accessibility2: row = 8
        case .accessibility3: row = 9
        case .accessibility4: row = 10
        case .accessibility5: row = 11
        }
        return sizes[row * 11 + style.touchColumn]
    }
}

/// `font` as a touch window draws it: a text style becomes the system face at iOS's size for the environment's
/// `dynamicTypeSize`, keeping its design, its weight override and its italic; `.headline` is semibold where the font names no
/// weight (`IOS-F5`), the other styles regular. Every other base comes back unchanged: `.system(size:)` does not scale, and
/// `.custom(_:size:)` stays fixed (divergence 1176).
func touchFont(_ font: Font, in environment: EnvironmentValues) -> Font {
    guard case .textStyle(let style) = font.base else { return font }
    let size = TouchTextStyles.pointSize(style, at: environment.dynamicTypeSize)
    let weight: Font.Weight? = font.weightOverride ?? (style == .headline ? .semibold : nil)
    return Font(base: .system(size: size), design: font.design, weight: weight, italic: font.isItalic)
}
