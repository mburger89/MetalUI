import MetalUICore
import MetalUILayout

// The iOS picker looks (`UC-K`, spec §3.9). A touch window draws a segmented `Picker` as UIKit's segmented control and a menu
// `Picker` as the accent-coloured value with a double chevron; neither shows its title (it stays the accessibility label).
// Numbers are from `docs/probes/swiftui-ios-controls.swift` `IOS-P1` to `P6`.

/// A segmented picker's measures (`UC-K` item 1). The desktop's are the numbers `Picker` always had; a touch window's are
/// SwiftUI's on iOS: 31 tall (48 at `.large`), the track radius 16, the selected segment inset 2 with radius 14.
struct SegmentMetrics {
    /// The control's height: the segment row's, track padding included.
    var height: Float
    /// The gap between the track's edge and the selected segment.
    var inset: Float
    var trackRadius: Float
    var thumbRadius: Float
    var touch: Bool

    static let desktop = SegmentMetrics(height: 24, inset: 0, trackRadius: 6, thumbRadius: 5, touch: false)

    static func touch(_ size: ControlSize) -> SegmentMetrics {
        let height: Float = size == .large || size == .extraLarge ? 48 : 31
        return SegmentMetrics(height: height, inset: 2, trackRadius: 16, thumbRadius: 14, touch: true)
    }

    /// A segment's height: the row less the track's padding on both sides.
    var cellHeight: Float { height - 2 * inset }

    /// The track's fill.
    var trackFill: Color { touch ? TouchPalette.trackFill : Color(.surfaceSecondary) }
}

/// The label font of one touch segment (`IOS-P2`: 13-point labels, the selected one medium).
enum TouchSegmentLabel {
    case regular, selected

    var font: Font { self == .selected ? Font.footnote.weight(.medium) : Font.footnote }
}

extension Frame {
    /// Runs `body` with `label`'s font written into the environment.
    func withSegmentLabel<R>(_ label: TouchSegmentLabel, _ body: () -> R) -> R {
        var values = environmentTop
        values.font = label.font
        return withEnvironment(values, body)
    }
}

/// What a menu picker's label looks like on a touch window (`UC-K` item 3): the title in the accent (a `.tint` recolours it,
/// a `.foregroundStyle` does not), or the plain label colour under `.bordered`, white under `.borderedProminent`, the
/// disabled grey when disabled; padded 12 by 7 unless the button's own bordered look adds that padding.
struct TouchPickerLook {
    let color: Color
    let padded: Bool

    init(_ environment: EnvironmentValues) {
        var bordered = false, prominent = false
        if case .look(let look) = environment.buttonStyle.storage {
            bordered = look == .bordered || look == .borderedProminent
            prominent = look == .borderedProminent
        }
        padded = !bordered
        if !environment.isEnabled {
            color = TouchPalette.disabledLabel
        } else if prominent {
            color = .white
        } else if bordered {
            color = Color(.textPrimary)
        } else {
            color = environment.tint ?? Color(.accent)
        }
    }
}

/// A touch menu picker's erased label, held by the picker's scope between the layout and paint phases.
@MainActor
final class TouchLabelHolder {
    var element: AnyElement
    init(_ element: AnyElement) { self.element = element }
}

extension PickerMenuLabel {
    /// The touch label: the selected title in a box as wide as the widest option's, 4.5 points, then the 12 by 15 double
    /// chevron (`IOS-P1`). The title's width is the desktop's measurement; the pair is one erased element, so the desktop's
    /// layout state carries no touch type.
    mutating func requestTouchLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, LayoutState) {
        let frame = pass.frame
        let environment = frame.environmentTop
        let font = frame.textSystem.resolveFont(resolveTextStyle(TextStyleRequest(), in: environment).descriptor)
        let titles = scope.options.map(\.title)
        let width = frame.pickerTitleWidths.width(for: pickerID, titles: titles, font: font, scale: frame.scaleFactor) {
            Float(frame.textSystem.measure($0, font: font, wrappingAt: nil).widestLine)
        }
        let look = TouchPickerLook(environment)
        let ideal = Pixels(width.rounded(.up))
        var row = Style()
        row.flexDirection = .row
        row.alignItems = .center
        row.gap = Axes(both: .pixels(Pixels(4.5)))
        if look.padded {
            row.padding = Edges(top: .pixels(Pixels(7)), right: .pixels(Pixels(12)),
                                bottom: .pixels(Pixels(7)), left: .pixels(Pixels(12)))
        }
        var element = AnyElement(Box(style: row, content: Pair(
            Text(scope.selectedTitle).foregroundStyle(look.color).lineLimit(1)
                .frame(minWidth: Pixels(min(24, ideal.value)), idealWidth: ideal, maxWidth: ideal, alignment: .leading),
            TouchDoubleChevron.path.stroke(look.color, style: TouchDoubleChevron.stroke).accessibilityHidden(true)
                .frame(width: Pixels(12), height: Pixels(15)))))
        let node = element.requestLayout(id, pass: &pass)
        frame.pickerTitleWidths.hold(touchLabel: TouchLabelHolder(element), for: pickerID)
        return (node, .touch)
    }
}

/// The menu picker's double chevron (`IOS-P1`: 12 by 15), **drawn as a stroked path** and not as the symbol
/// `chevron.up.chevron.down`: the bundled icon set (`BundledSymbols`, record 232) has no such icon, so on iOS the symbol drew
/// nothing (the screenshot finding of record 519). Two chevrons, 6 wide and 3 tall, a semibold round stroke.
enum TouchDoubleChevron {
    static let stroke = StrokeStyle(lineWidth: Pixels(1.6), lineCap: .round, lineJoin: .round)

    static var path: Path {
        var path = Path()
        func chevron(top: Float, up: Bool) {
            let tip = up ? top : top + 3.5, base = up ? top + 3.5 : top
            path.move(to: Point(x: Pixels(3), y: Pixels(base)))
            path.addLine(to: Point(x: Pixels(6), y: Pixels(tip)))
            path.addLine(to: Point(x: Pixels(9), y: Pixels(base)))
        }
        chevron(top: 2.5, up: true)
        chevron(top: 9, up: false)
        return path
    }
}
