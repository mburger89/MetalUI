/// The greys and fills of iOS's controls (ruling `UC-B`, spec §2.5): translucent, so they work over any background.
/// The accent is not here: it stays `.tint`, else the theme's accent.
enum TouchPalette {
    private static func grey(_ hex: UInt32, light: Double, dark: Double, darkHex: UInt32? = nil) -> Color {
        Color(light: Color(hex: hex).opacity(light), dark: Color(hex: darkHex ?? hex).opacity(dark))
    }

    /// A bordered button's fill (`IOS-K4`).
    static let controlFill = grey(0x787880, light: 0.16, dark: 0.32)
    /// A segmented control's track and a stepper's (`IOS-K10`, `K12`).
    static let trackFill = grey(0x767680, light: 0.12, dark: 0.24)
    /// A slider's track (`IOS-K11`).
    static let sliderTrack = Color(light: Color.black.opacity(0.10), dark: Color.white.opacity(0.10))
    /// A switch that is off (`IOS-K2`).
    static let switchOff = grey(0x3C3C43, light: 0.30, dark: 0.30, darkHex: 0xEBEBF5)
    /// A switch that is on, with no tint written (`IOS-K1`).
    static let switchOn = Color(light: Color(hex: 0x34C759), dark: Color(hex: 0x30D158))
    /// A disabled control's label (`IOS-K2`).
    static let disabledLabel = switchOff
    /// The selected segment (`IOS-K10`).
    static let selectedSegment = Color(light: Color(hex: 0xFFFFFF), dark: Color(hex: 0x5A5A5F))
    /// A bordered text field's edge (`IOS-K13`, the iPad's reading).
    static let fieldEdge = Color(light: Color(hex: 0xCCCCCC), dark: Color(hex: 0x333333))
    /// A destructive button's label.
    static let destructive = Color(light: Color(hex: 0xFF383C), dark: Color(hex: 0xFF4245))

    /// A tinted bordered button's fill (`IOS-K8`).
    static func tintedFill(_ tint: Color) -> Color { tint.opacity(0.18) }

    /// A bordered control's padding and whether its label is the small one (spec §3.4); buttons and toggles share it.
    static func borderedMetrics(_ size: ControlSize) -> (horizontal: Float, vertical: Float, smallLabel: Bool) {
        switch size {
        case .mini, .small: return (10, 5, true)
        case .regular: return (12, 7, false)
        case .large, .extraLarge: return (20, 15, false)
        }
    }
}
