import MetalUIPlatform

/// The environment key behind ``EnvironmentValues/interfaceTraits`` (ruling `UC-A`). A custom key, so the retained
/// fingerprint gains no field and a frame no stored property; the window stamps it only when the traits are not `.desktop`.
struct InterfaceTraitsKey: EnvironmentKey { static let defaultValue = PlatformInterfaceTraits.desktop }

extension EnvironmentValues {
    /// What the window is shown on; `.desktop` in a bare value and in every desktop window.
    var interfaceTraits: PlatformInterfaceTraits {
        get { self[InterfaceTraitsKey.self] }
        set { self[InterfaceTraitsKey.self] = newValue }
    }

    /// Whether controls resolve their iOS looks: the one question a control asks (`UC-A`).
    var usesTouchStyles: Bool { interfaceTraits.idiom == .touch }

    /// Writes the window's traits and, when the app has not moved `dynamicTypeSize` off `.large`, the system text
    /// size as `dynamicTypeSize`.
    mutating func stampInterfaceTraits(_ traits: PlatformInterfaceTraits) {
        setCustom(InterfaceTraitsKey.self, traits, reading: .value(traits))   // the retained fingerprint sees a change
        if dynamicTypeSize == .large { dynamicTypeSize = DynamicTypeSize(traits.textSize) }
    }
}

extension DynamicTypeSize {
    /// The size the platform reports.
    init(_ size: PlatformInterfaceTraits.TextSize) {
        switch size {
        case .xSmall: self = .xSmall
        case .small: self = .small
        case .medium: self = .medium
        case .large: self = .large
        case .xLarge: self = .xLarge
        case .xxLarge: self = .xxLarge
        case .xxxLarge: self = .xxxLarge
        case .accessibility1: self = .accessibility1
        case .accessibility2: self = .accessibility2
        case .accessibility3: self = .accessibility3
        case .accessibility4: self = .accessibility4
        case .accessibility5: self = .accessibility5
        }
    }
}
