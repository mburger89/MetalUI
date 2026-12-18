import MetalUICore
import MetalUILayout

// The iOS toggle (ruling `UC-J`, spec §3.8; probe `swiftui-ios-controls.swift` `IOS-T1`..`T6`, `IOS-K1`, `K2`, `K8`, `K9`). On a touch
// window `Toggle`'s automatic and `.switch` styles are `TouchSwitchStyle` and `.button` is `TouchButtonToggleStyle`, both handed to
// the path custom styles take (`Toggle.requestCustomLayout`), so a click, Space and the accessibility press are the toggle's own.
// `.checkbox` stays the checkbox, as SwiftUI's iOS has none. A desktop window never reaches this file.

enum TouchSwitchMetrics {
    /// The track's size (`IOS-T1`: 61 by 28, radius 14).
    static let trackWidth: Float = 61
    static let trackHeight: Float = 28
    /// The knob's size and its inset in the track (37 by 24, inset 2).
    static let knobWidth: Float = 37
    static let knobHeight: Float = 24
    static let knobInset: Float = 2
    /// The least between the label and the switch (`IOS-T1`: 110.5 = 41.5 + 8 + 61).
    static let gap: Float = 8
}

/// The switch of iOS: the label leading, the switch at the trailing end, the row as wide as the offer.
struct TouchSwitchStyle: ToggleStyle {
    @MainActor func makeBody(configuration: Configuration) -> some ElementGroup {
        TouchSwitchBody(label: configuration.label, isOn: configuration.isOn)
    }
}

private struct TouchSwitchBody: Component {
    let label: StyleLabel
    let isOn: Bool
    @Environment(\.labelsHidden) private var labelsHidden

    var content: some ElementGroup {
        HStack(spacing: Pixels(0)) {
            if !labelsHidden {
                label
                Spacer(minLength: Pixels(TouchSwitchMetrics.gap))
            }
            TouchSwitchLeaf(isOn: isOn)
        }
    }
}

/// The track and the knob (`IOS-K1`, `K2`): a 61 by 28 capsule, `switchOn` or the tint while on and `switchOff` while off, and a
/// white 37 by 24 knob inset 2 that slides on the spring macOS's switch uses. A leaf with no handlers: the toggle takes the
/// press. A disabled switch is drawn at half strength; its label is not.
struct TouchSwitchLeaf: Element {
    let isOn: Bool
    var elementID: ElementID?

    struct Layout {}

    mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        let node = pass.frame.requestNativeLeaf { _ in
            LayoutMeasurement(size: SizeD(width: Double(TouchSwitchMetrics.trackWidth), height: Double(TouchSwitchMetrics.trackHeight)))
        }
        return (node, Layout())
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout, pass: inout PrepaintPass) {}

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout, prepaint: inout Void,
                        pass: inout PaintPass) {
        let environment = pass.frame.environmentTop
        let on = isOn
        pass.paintControl(disabled: !environment.isEnabled) {
            let width = TouchSwitchMetrics.trackWidth, height = TouchSwitchMetrics.trackHeight
            let track = Bounds(origin: bounds.origin, size: Size(width: Pixels(width), height: Pixels(height)))
            let tint = environment.tint ?? TouchPalette.switchOn
            pass.fill(track, color: pass.resolve(on ? tint : TouchPalette.switchOff), cornerRadii: Corners(all: Pixels(height / 2)))
            let snaps = pass.frame.transactionTop.disablesAnimations
            let fraction = animatedNumbers([on ? 1 : 0], at: layerAnimationKey(id, "switch-knob"), frame: pass.frame,
                                           transaction: snaps ? nil : Toggle<EmptyGroup>.knobSpring, range: -1...2)[0] ?? (on ? 1 : 0)
            let inset = TouchSwitchMetrics.knobInset
            let travel = width - TouchSwitchMetrics.knobWidth - 2 * inset
            let rightToLeft = environment.layoutDirection == .rightToLeft
            let leading = inset + Float(fraction) * travel
            let x = rightToLeft ? track.origin.x.value + width - TouchSwitchMetrics.knobWidth - leading : track.origin.x.value + leading
            let knob = Bounds(origin: Point(x: Pixels(x), y: Pixels(track.origin.y.value + inset)),
                              size: Size(width: Pixels(TouchSwitchMetrics.knobWidth), height: Pixels(TouchSwitchMetrics.knobHeight)))
            pass.fill(knob, color: pass.resolve(Color.white), cornerRadii: Corners(all: Pixels(TouchSwitchMetrics.knobHeight / 2)))
        }
    }
}

/// `.toggleStyle(.button)` on iOS: a bordered button that is filled with `tintedFill` while on and has no fill while off
/// (`IOS-K8`, `K9`), its label in the accent colour, the padding and capsule of a bordered `Button`'s metrics
/// (`TouchPalette.borderedMetrics`: spec §3.4).
struct TouchButtonToggleStyle: ToggleStyle {
    @MainActor func makeBody(configuration: Configuration) -> some ElementGroup {
        TouchButtonToggleBody(label: configuration.label, isOn: configuration.isOn)
    }
}

private struct TouchButtonToggleBody: Component {
    let label: StyleLabel
    let isOn: Bool
    @Environment(\.controlSize) private var controlSize
    @Environment(\.tint) private var tint

    var content: some ElementGroup {
        let metrics = TouchPalette.borderedMetrics(controlSize)
        let accent = tint ?? Color(.accent)
        var style = Style()
        style.flexDirection = .row
        style.alignItems = .center
        style.justifyContent = .center
        style.padding = Edges(top: .pixels(Pixels(metrics.vertical)), right: .pixels(Pixels(metrics.horizontal)),
                              bottom: .pixels(Pixels(metrics.vertical)), left: .pixels(Pixels(metrics.horizontal)))
        let fill: Color? = isOn ? TouchPalette.tintedFill(accent) : nil
        return Box(style: style, decoration: Decoration(background: fill, cornerRadius: Pixels(1000)),
                   content: label.foregroundStyle(accent).font(metrics.smallLabel ? .system(size: 15) : nil))
    }
}
