import Foundation
import MetalUICore
import MetalUILayout

// The small controls' iOS looks (rulings `UC-H` and `UC-L`'s stepper and colour well, spec §3.6 and §3.10; probe
// `swiftui-ios-controls.swift` `IOS-S2`, `IOS-W1`, iPad and iPhone). A control asks `environment.usesTouchStyles` where it lays
// out and hands over to what is here; a desktop window reads none of it.

enum TouchSmallControls {
    /// The split view divider's drag area on touch: 20 points, centred on the line (spec §3.6; MetalUI's choice, SwiftUI's
    /// iPad has no `HSplitView`). The desktop's is 6.
    static let dividerHitExtent: Float = 20

    /// The stepper's control: 94 by 32 beside its label (`IOS-S2`: 41.5 + 7 + 94 = 142.5 ideal), two halves.
    static let stepperWidth: Float = 94
    static let stepperHeight: Float = 32
    /// The stepper's marks (unmeasured: iOS draws glyphs; human check).
    static let stepperMarkLength: Float = 13
    static let stepperMarkThickness: Float = 2
    /// The hairline between the halves (`IOS-K12`: #B9B9BC light, #535356 dark).
    static let stepperDivider = Color(light: Color(hex: 0xB9B9BC), dark: Color(hex: 0x535356))

    /// The colour well's side (`IOS-W1`: 36 on an iPad, 28 on an iPhone) and its swatch's (26 and 18: five points in).
    static func wellSide(compact: Bool) -> Float { compact ? 28 : 36 }
    static let swatchInset: Float = 5
    /// The hue ring's width at the iPad's size (3 points of a 36-point well); smaller wells keep the proportion.
    static let ringFraction: Float = 3.0 / 36.0
}

// MARK: - Stepper

extension Stepper {
    /// The touch look (`IOS-S2`): the same boxes with other styles, so the public `Layout` type does not change. The row fills
    /// the offer with the title leading and the control at the trailing end, unless the title is hidden; the control is a
    /// 94 by 32 capsule on `trackFill` of a minus then a plus (`rowReverse`: the increment is the first child), a hairline
    /// between them; a direction with no action draws its mark in `disabledLabel`.
    mutating func applyTouchStyle(titleHidden: Bool) {
        // A greedy title is what makes the row as wide as the offer and the control trailing: the proposal lowering has no
        // percentage width, and a legacy box's `flexGrow` on an item is lowered as a greedy item.
        if !titleHidden { box.content.first = OptionalGroup(label.flexGrow(1)) }
        box.content.second = Self.touchControl(canIncrement: increment != nil, canDecrement: decrement != nil)
    }

    private static func touchControl(canIncrement: Bool, canDecrement: Bool) -> Control {
        var control = sized(TouchSmallControls.stepperWidth, TouchSmallControls.stepperHeight)
        control.flexDirection = .rowReverse
        let half = touchHalf()
        let long = TouchSmallControls.stepperMarkLength, thin = TouchSmallControls.stepperMarkThickness
        func ink(_ enabled: Bool) -> Color { enabled ? Color(.textPrimary) : TouchPalette.disabledLabel }
        func mark(_ width: Float, _ height: Float, _ enabled: Bool) -> Mark {
            Mark(style: sized(width, height), decoration: Decoration(background: ink(enabled)))
        }
        let up = Up(style: half, content: Plus(alignment: .center) {
            mark(long, thin, canIncrement)
            mark(thin, long, canIncrement)
        })
        let divider = BorderStyle(TouchSmallControls.stepperDivider, widths: Edges(top: Pixels(0), right: Pixels(0.5), bottom: Pixels(0), left: Pixels(0)))
        let down = Down(style: half, decoration: Decoration(border: divider), content: mark(long, thin, canDecrement))
        return Control(style: control,
                       decoration: Decoration(background: TouchPalette.trackFill, cornerRadius: Pixels(TouchSmallControls.stepperHeight / 2)),
                       content: Pair(up, down))
    }

    private static func touchHalf() -> Style {
        var half = sized(TouchSmallControls.stepperWidth / 2, TouchSmallControls.stepperHeight)
        half.flexDirection = .row
        half.alignItems = .center
        half.justifyContent = .center
        return half
    }
}

// MARK: - Colour well

extension ColorWell {
    /// The side of the well in `environment` (`IOS-W1`).
    static func touchSide(_ environment: EnvironmentValues) -> Float {
        TouchSmallControls.wellSide(compact: environment.interfaceTraits.isHorizontallyCompact)
    }

    /// The touch well: a ring of hues round a round swatch (`IOS-W1`: a 36-point `UIColorWell` with a 26-point swatch button
    /// five points in), the focus ring round.
    func paintTouchWell(_ decorated: Decoration, in bounds: Bounds<Pixels>, id: GlobalElementID, pass: inout PaintPass) {
        var decorated = decorated
        let side = min(bounds.size.width.value, bounds.size.height.value)
        decorated.cornerRadius = Pixels(side / 2)
        let color = color
        pass.paintDecoration(decorated, in: bounds, for: id) {
            let scale = pass.frame.scaleFactor
            pass.drawImage(TouchColorRing.bitmap(side: side, scale: scale).texture, in: bounds, filter: .linear)
            let inner = ColorPanelDrawing.inset(bounds, by: TouchSmallControls.swatchInset)
            let radius = inner.size.width.value / 2
            let fill = pass.resolve(color)
            if fill.a < 1 {   // a checkerboard behind the right half of a translucent colour, inside the swatch
                pass.frame.pushClip(inner, offset: Point(x: Pixels(0), y: Pixels(0)), radii: Corners(all: Pixels(radius)))
                let half = Bounds(origin: Point(x: Pixels(inner.origin.x.value + radius), y: inner.origin.y),
                                  size: Size(width: Pixels(radius), height: inner.size.height))
                pass.drawImage(ColorPanelImages.checker(columns: 5, rows: 4).texture, in: half, filter: .nearest)
                pass.frame.popClip()
            }
            pass.fill(inner, color: fill, cornerRadii: Corners(all: Pixels(radius)))
        }
    }
}

/// The hue ring of the touch colour well: every hue at full saturation and brightness round a circle, red at the top, a hole
/// in the middle. Rasterised once per side and scale, four times oversampled, so it costs a dictionary probe and one quad.
@MainActor enum TouchColorRing {
    private static var cache: [Int: ImageBitmap] = [:]

    static func bitmap(side: Float, scale: Float) -> ImageBitmap {
        let pixels = max(8, Int((side * scale * 2).rounded()))
        if let cached = cache[pixels] { return cached }
        var rgba = [UInt8]()
        rgba.reserveCapacity(pixels * pixels * 4)
        let outer = Double(pixels) / 2
        let inner = outer * (1 - Double(TouchSmallControls.ringFraction) * 2)   // the ring's width as a fraction of the diameter
        for row in 0..<pixels {
            for column in 0..<pixels {
                let dx = Double(column) + 0.5 - outer, dy = Double(row) + 0.5 - outer
                let radius = (dx * dx + dy * dy).squareRoot()
                let coverage = min(1, max(0, outer - radius + 0.5)) * min(1, max(0, radius - inner + 0.5))
                var hue = atan2(dx, -dy) / (2 * Double.pi)   // from the top, clockwise
                if hue < 0 { hue += 1 }
                let rgb = ColorMath.rgb(from: ColorMath.HSB(hue: hue, saturation: 1, brightness: 1))
                rgba += [UInt8(ColorMath.byte(rgb.red)), UInt8(ColorMath.byte(rgb.green)), UInt8(ColorMath.byte(rgb.blue)),
                         UInt8((coverage * 255).rounded())]
            }
        }
        let made = ImageBitmap(width: pixels, height: pixels, rgba: rgba)
        cache[pixels] = made
        return made
    }
}
