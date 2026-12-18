import MetalUICore
import MetalUILayout

// The iOS button looks (`UC-F`, spec §3.4). A touch window gives every `Button` the look of SwiftUI's iOS button; an automatic
// button is its label in the accent colour, `.bordered` a capsule of `controlFill`, `.borderedProminent` a capsule of the accent
// with a white label. The look is a `ButtonStyle` handed to `Button`'s custom-style path, which registers the same handlers, focus
// and shortcut as the built-in chrome does. Colours and metrics are measured by `docs/probes/swiftui-ios-controls.swift` (`IOS-B`,
// `IOS-K`) and `docs/probes/swiftui-ios-label-colours.swift`.

/// The style `Button` hands its label to on a touch window. Everything it needs from the environment is read once, at layout
/// (`init(look:environment:)`), so `makeBody` is pure.
struct TouchButtonStyle: ButtonStyle {
    /// `.borderless`, `.plain`, `.link`, `.bordered` or `.borderedProminent`; never `.automatic` or a glass look.
    let look: ButtonLook
    let isEnabled: Bool
    /// The tint, else the theme's accent.
    let accent: Color
    let isTinted: Bool
    /// The colour of a `.foregroundStyle` written above the button, if any: the nearest writer wins.
    let written: Color?
    let controlSize: ControlSize
    /// Whether a `.font` is written above the button; it beats the small label of `.mini` and `.small`.
    let hasFont: Bool
    let shape: ButtonBorderShape

    init(look: ButtonLook, environment: EnvironmentValues) {
        self.look = look
        isEnabled = environment.isEnabled
        accent = environment.tint ?? Color(.accent)
        isTinted = environment.tint != nil
        written = environment.foregroundStorage == nil ? nil : resolveForeground(nil, in: environment).0
        controlSize = environment.controlSize
        hasFont = environment.font != nil
        shape = environment.buttonBorderShape
    }

    /// The colour the label is drawn in, or `nil` to inherit the environment's.
    func labelColor(destructive: Bool) -> Color? {
        if let written {
            // An explicit colour beats the role, the tint and prominent's white. Disabled, automatic keeps it in full and a
            // bordered or prominent button draws it at 0.75 (`swiftui-ios-label-colours.swift`).
            return !isEnabled && look.isBordered ? written.opacity(0.75) : nil
        }
        if !isEnabled { return TouchPalette.disabledLabel }
        switch look {
        case .plain: return nil
        case .borderedProminent: return .white
        default: return destructive ? TouchPalette.destructive : accent
        }
    }

    /// The capsule's fill, or `nil` for a look with none.
    func fill(destructive: Bool) -> Color? {
        switch look {
        case .bordered:
            return isTinted ? TouchPalette.tintedFill(accent) : TouchPalette.controlFill
        case .borderedProminent:
            if !isEnabled { return TouchPalette.controlFill }
            return destructive ? TouchPalette.destructive : accent
        default:
            return nil
        }
    }

    @ElementBuilder func makeBody(configuration: Configuration) -> some ElementGroup {
        let destructive = configuration.role == .destructive
        let color = labelColor(destructive: destructive)
        let metrics = TouchPalette.borderedMetrics(controlSize)
        let small = metrics.smallLabel && !hasFont
        if let fill = fill(destructive: destructive) {
            let padded = configuration.label
                .padding(Edges(top: Pixels(metrics.vertical), right: Pixels(metrics.horizontal),
                               bottom: Pixels(metrics.vertical), left: Pixels(metrics.horizontal)))
                .transformEnvironment(\.foregroundStyle) { if let color { $0 = color } }
                .transformEnvironment(\.font) { if small { $0 = .subheadline } }
            if case .roundedRectangle(let radius) = shape.kind {
                if configuration.isPressed {
                    padded.background(fill, in: RoundedRectangle(cornerRadius: Pixels(radius ?? ButtonBorderShape.defaultRadius)))
                        .overlay { RoundedRectangle(cornerRadius: Pixels(radius ?? ButtonBorderShape.defaultRadius)).fill(Self.wash) }
                } else {
                    padded.background(fill, in: RoundedRectangle(cornerRadius: Pixels(radius ?? ButtonBorderShape.defaultRadius)))
                }
            } else if configuration.isPressed {
                padded.background(fill, in: Capsule()).overlay { Capsule().fill(Self.wash) }
            } else {
                padded.background(fill, in: Capsule())
            }
        } else if configuration.isPressed {
            configuration.label.opacity(0.6).transformEnvironment(\.foregroundStyle) { if let color { $0 = color } }
        } else {
            configuration.label.transformEnvironment(\.foregroundStyle) { if let color { $0 = color } }
        }
    }

    /// A pressed bordered button: MetalUI's own 12 % wash over the fill (divergence 1179; no program can hold SwiftUI's down).
    private static let wash = Color(.textPrimary).opacity(0.12)
}
