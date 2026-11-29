import MetalUICore
import MetalUILayout

// Fill, stroke and strokeBorder (plan task 11, part 2; ruling `TE-AI`), and
// since paths, shadows and transforms their `FillStyle`/`StrokeStyle` forms
// (`GX-E`). Colours are `Color`s (`CR-E`; a `ColorToken` twin kept on every
// method); there is no `ShapeStyle`: since controls and looks a gradient or a
// material is one more overload beside the colour's (`LK-R`).

extension Shape {
    /// Fills the shape with the foreground style (`foregroundStyle ??
    /// .textPrimary`, `TE-AH`) — SwiftUI's `fill()`.
    public func fill() -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.fill(nil, nil)])
    }

    /// Fills the shape with `token`; it wins over the foreground style
    /// (probe F3).
    /// A `Color` since the colour work (`CR-E`).
    public func fill(_ color: Color) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.fill(color, nil)])
    }

    /// Fills the shape with `token`; it wins over the foreground style
    /// (probe F3).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func fill(_ token: ColorToken) -> ShapeView<Self> {
        fill(Color(token))
    }

    /// Fills the shape with the foreground style under `style` — SwiftUI's
    /// `fill(style:)` (`GX-E`; even-odd, probe PA2).
    public func fill(style: FillStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.fill(nil, style)])
    }

    /// Fills the shape with `token` under `style` (`GX-E`).
    /// A `Color` since the colour work (`CR-E`).
    public func fill(_ color: Color, style: FillStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.fill(color, style)])
    }

    /// Fills the shape with `token` under `style` (`GX-E`).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func fill(_ token: ColorToken, style: FillStyle) -> ShapeView<Self> {
        fill(Color(token), style: style)
    }

    /// Strokes the shape's outline with `style`, centred on its edge — SwiftUI's
    /// `stroke(_:style:)` (`GX-E`; probe ST1–ST10). A built-in shape stroked
    /// with only a width (a miter join, no dash) keeps the renderer's exact
    /// band; anything else is stroked on the CPU and drawn as an image.
    /// A `Color` since the colour work (`CR-E`).
    public func stroke(_ color: Color, style: StrokeStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.stroke(color, style)])
    }

    /// Strokes the shape's outline with `style`, centred on its edge — SwiftUI's
    /// `stroke(_:style:)` (`GX-E`; probe ST1–ST10). A built-in shape stroked
    /// with only a width (a miter join, no dash) keeps the renderer's exact
    /// band; anything else is stroked on the CPU and drawn as an image.
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func stroke(_ token: ColorToken, style: StrokeStyle) -> ShapeView<Self> {
        stroke(Color(token), style: style)
    }

    /// Strokes inside the shape's edge with `style` — the shape inset by half
    /// the width, stroked (`GX-E`, `TE-AE`'s rule).
    /// A `Color` since the colour work (`CR-E`).
    public func strokeBorder(_ color: Color, style: StrokeStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.strokeBorder(color, style)])
    }

    /// Strokes inside the shape's edge with `style` — the shape inset by half
    /// the width, stroked (`GX-E`, `TE-AE`'s rule).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func strokeBorder(_ token: ColorToken, style: StrokeStyle) -> ShapeView<Self> {
        strokeBorder(Color(token), style: style)
    }

    /// Strokes the shape's outline, centred on its edge (probe K1): the
    /// ``strokeBorder(_:lineWidth:)`` of the shape outset by half the width,
    /// its radii grown by half the width where they are not zero (K6, K7,
    /// K12). Changes no layout (K5); a width ≤ 0 draws nothing (K9).
    /// A `Color` since the colour work (`CR-E`).
    public func stroke(_ color: Color, lineWidth: Pixels = Pixels(1)) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.stroke(color, StrokeStyle(lineWidth: lineWidth))])
    }

    /// Strokes the shape's outline, centred on its edge (probe K1): the
    /// ``strokeBorder(_:lineWidth:)`` of the shape outset by half the width,
    /// its radii grown by half the width where they are not zero (K6, K7,
    /// K12). Changes no layout (K5); a width ≤ 0 draws nothing (K9).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func stroke(_ token: ColorToken, lineWidth: Pixels = Pixels(1)) -> ShapeView<Self> {
        stroke(Color(token), lineWidth: lineWidth)
    }

    /// Strokes inside the shape's edge (probe K2). A corner whose radius is
    /// under half the width draws square outside (K11); a width over half the
    /// shorter side fills (K10). Offered on every `Shape` — every geometry
    /// MetalUI draws is insettable (`TE-AG` item 3).
    /// A `Color` since the colour work (`CR-E`).
    public func strokeBorder(_ color: Color, lineWidth: Pixels = Pixels(1)) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.strokeBorder(color, StrokeStyle(lineWidth: lineWidth))])
    }

    /// Strokes inside the shape's edge (probe K2). A corner whose radius is
    /// under half the width draws square outside (K11); a width over half the
    /// shorter side fills (K10). Offered on every `Shape` — every geometry
    /// MetalUI draws is insettable (`TE-AG` item 3).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func strokeBorder(_ token: ColorToken, lineWidth: Pixels = Pixels(1)) -> ShapeView<Self> {
        strokeBorder(Color(token), lineWidth: lineWidth)
    }

    // MARK: Gradients and materials (C10 lane 3, `LK-J`, `LK-L`, `LK-R`)

    /// Fills the shape with `gradient` — SwiftUI's `fill(_:)` with a
    /// `LinearGradient` (`LK-J`): the unit points map to the shape's
    /// bounding rectangle, and the shape cuts the gradient (probe G8).
    public func fill(_ gradient: LinearGradient) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientFill(.linear(gradient), nil)])
    }

    /// Fills the shape with `gradient` (`LK-J`).
    public func fill(_ gradient: RadialGradient) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientFill(.radial(gradient), nil)])
    }

    /// Fills the shape with `gradient` under `style` (`LK-R` item 2).
    public func fill(_ gradient: LinearGradient, style: FillStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientFill(.linear(gradient), style)])
    }

    /// Fills the shape with `gradient` under `style` (`LK-R` item 2).
    public func fill(_ gradient: RadialGradient, style: FillStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientFill(.radial(gradient), style)])
    }

    /// Fills the shape with `material`: the backdrop already drawn beneath it,
    /// blurred, with the material's tint over it (`BB-A`; a flat tint where the
    /// shape is a path or sits inside a shadow, blur or compositing group,
    /// divergence 248).
    public func fill(_ material: Material) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.materialFill(material, nil)])
    }

    /// Fills the shape with `material` under `style` (`LK-R`).
    public func fill(_ material: Material, style: FillStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.materialFill(material, style)])
    }

    /// Strokes the shape's outline with `gradient`, centred on its edge
    /// (`LK-J`): the outline stroked on the CPU, coloured by the gradient over
    /// the shape's bounding rectangle.
    public func stroke(_ gradient: LinearGradient, lineWidth: Pixels = Pixels(1)) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientStroke(.linear(gradient), StrokeStyle(lineWidth: lineWidth))])
    }

    /// Strokes the shape's outline with `gradient` (`LK-J`).
    public func stroke(_ gradient: RadialGradient, lineWidth: Pixels = Pixels(1)) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientStroke(.radial(gradient), StrokeStyle(lineWidth: lineWidth))])
    }

    /// Strokes the shape's outline with `gradient` under `style` (`LK-J`).
    public func stroke(_ gradient: LinearGradient, style: StrokeStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientStroke(.linear(gradient), style)])
    }

    /// Strokes the shape's outline with `gradient` under `style` (`LK-J`).
    public func stroke(_ gradient: RadialGradient, style: StrokeStyle) -> ShapeView<Self> {
        ShapeView(shape: self, layers: [.gradientStroke(.radial(gradient), style)])
    }
}

/// A shape with fills and strokes — SwiftUI's `_ShapeView`. Its layers paint
/// in declaration order, so `.fill(a).stroke(b)` strokes over the fill
/// (probe F4); each paints its own colour, never the shape's stored one
/// (`TE-AQ` item 2). Lays out exactly as its shape does.
public struct ShapeView<S: Shape>: Element {
    /// The shape laid out and painted.
    public var shape: S

    enum Layer: Sendable, Equatable {
        /// A fill; `nil` style means the geometry's own (a path's) or nonzero.
        case fill(Color?, FillStyle?)
        /// A material fill (`BB-A`): the blurred backdrop and the tint.
        case materialFill(Material, FillStyle?)
        case stroke(Color, StrokeStyle)
        case strokeBorder(Color, StrokeStyle)
        /// A gradient fill (`LK-J`); `nil` style as `.fill`'s.
        case gradientFill(GradientFill, FillStyle?)
        /// A centred gradient stroke (`LK-J`).
        case gradientStroke(GradientFill, StrokeStyle)
        /// A fill by a `some ShapeStyle`, resolved against the environment at paint (`SS-C`).
        case styleFill(AnyShapeStyle, FillStyle?)
        /// A centred stroke by a `some ShapeStyle` (`SS-C`).
        case styleStroke(AnyShapeStyle, StrokeStyle)
        /// An inside stroke by a `some ShapeStyle` (`SS-C`).
        case styleStrokeBorder(AnyShapeStyle, StrokeStyle)
    }

    var layers: [Layer]

    init(shape: S, layers: [Layer]) {
        self.shape = shape
        self.layers = layers
    }

    /// Adds a fill over the layers so far.
    /// A `Color` since the colour work (`CR-E`).
    public func fill(_ color: Color) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.fill(color, nil)])
    }

    /// Adds a fill over the layers so far.
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func fill(_ token: ColorToken) -> ShapeView<S> {
        fill(Color(token))
    }

    /// Adds a fill under `style` over the layers so far (`GX-E`).
    /// A `Color` since the colour work (`CR-E`).
    public func fill(_ color: Color, style: FillStyle) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.fill(color, style)])
    }

    /// Adds a fill under `style` over the layers so far (`GX-E`).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func fill(_ token: ColorToken, style: FillStyle) -> ShapeView<S> {
        fill(Color(token), style: style)
    }

    /// Adds a gradient fill over the layers so far (`LK-R` item 2).
    public func fill(_ gradient: LinearGradient) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.gradientFill(.linear(gradient), nil)])
    }

    /// Adds a gradient fill over the layers so far (`LK-R` item 2).
    public func fill(_ gradient: RadialGradient) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.gradientFill(.radial(gradient), nil)])
    }

    /// Adds a gradient fill under `style` over the layers so far (`LK-R`).
    public func fill(_ gradient: LinearGradient, style: FillStyle) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.gradientFill(.linear(gradient), style)])
    }

    /// Adds a gradient fill under `style` over the layers so far (`LK-R`).
    public func fill(_ gradient: RadialGradient, style: FillStyle) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.gradientFill(.radial(gradient), style)])
    }

    /// Adds a material's backdrop and tint over the layers so far (`BB-A`).
    public func fill(_ material: Material) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.materialFill(material, nil)])
    }

    /// Adds a material's backdrop and tint under `style` over the layers so far.
    public func fill(_ material: Material, style: FillStyle) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.materialFill(material, style)])
    }

    /// Adds a centred stroke over the layers so far.
    /// A `Color` since the colour work (`CR-E`).
    public func stroke(_ color: Color, lineWidth: Pixels = Pixels(1)) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.stroke(color, StrokeStyle(lineWidth: lineWidth))])
    }

    /// Adds a centred stroke over the layers so far.
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func stroke(_ token: ColorToken, lineWidth: Pixels = Pixels(1)) -> ShapeView<S> {
        stroke(Color(token), lineWidth: lineWidth)
    }

    /// Adds a centred stroke under `style` over the layers so far (`GX-E`).
    /// A `Color` since the colour work (`CR-E`).
    public func stroke(_ color: Color, style: StrokeStyle) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.stroke(color, style)])
    }

    /// Adds a centred stroke under `style` over the layers so far (`GX-E`).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func stroke(_ token: ColorToken, style: StrokeStyle) -> ShapeView<S> {
        stroke(Color(token), style: style)
    }

    /// Adds an inside stroke over the layers so far.
    /// A `Color` since the colour work (`CR-E`).
    public func strokeBorder(_ color: Color, lineWidth: Pixels = Pixels(1)) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.strokeBorder(color, StrokeStyle(lineWidth: lineWidth))])
    }

    /// Adds an inside stroke over the layers so far.
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func strokeBorder(_ token: ColorToken, lineWidth: Pixels = Pixels(1)) -> ShapeView<S> {
        strokeBorder(Color(token), lineWidth: lineWidth)
    }

    /// Adds an inside stroke under `style` over the layers so far (`GX-E`).
    /// A `Color` since the colour work (`CR-E`).
    public func strokeBorder(_ color: Color, style: StrokeStyle) -> ShapeView<S> {
        ShapeView(shape: shape, layers: layers + [.strokeBorder(color, style)])
    }

    /// Adds an inside stroke under `style` over the layers so far (`GX-E`).
    /// The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func strokeBorder(_ token: ColorToken, style: StrokeStyle) -> ShapeView<S> {
        strokeBorder(Color(token), style: style)
    }

    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, S.LayoutState) {
        shape.requestProposalLayout(id, pass: &pass)
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout S.LayoutState, pass: inout PrepaintPass) {}

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout S.LayoutState, prepaint: inout Void,
                               pass: inout PaintPass) {
        let shape = shapeForPaint(self.shape, id, pass: pass)
        let geometry = shape.geometry(in: bounds)
        for layer in layers {
            switch layer {
            case let .fill(color, style):
                paintShapeFill(geometry, color: color, style: style, pass: pass)
            case let .materialFill(material, style):
                paintShapeMaterial(geometry, material: material, style: style, pass: pass)
            case let .stroke(color, style):
                paintStyledStroke(shape, geometry, bounds: bounds, color: color, style: style, outset: true,
                                  pass: pass)
            case let .strokeBorder(color, style):
                paintStyledStroke(shape, geometry, bounds: bounds, color: color, style: style, outset: false,
                                  pass: pass)
            case let .gradientFill(fill, style):
                paintGradientFill(fill, geometry, style: style, pass: pass)
            case let .gradientStroke(fill, style):
                paintGradientStroke(fill, geometry, style: style, pass: pass)
            case let .styleFill(erased, style):
                paintStyleFill(erased, geometry, style: style, pass: pass)
            case let .styleStroke(erased, style):
                paintStyleStroke(erased, shape, geometry, bounds: bounds, style: style, outset: true, pass: pass)
            case let .styleStrokeBorder(erased, style):
                paintStyleStroke(erased, shape, geometry, bounds: bounds, style: style, outset: false, pass: pass)
            }
        }
    }
}

extension ShapeView: ProposalElement {}

/// One stroke layer under `style` (`GX-E`). **Routing keeps every existing
/// stroke on its primitive**: a built-in geometry (a rounded rectangle or an
/// ellipse) whose style is plain apart from its width draws the SDF band
/// (`paintShapeStroke`, unchanged). Anything else — a round or bevel join, a
/// dash, any path — is stroked on the CPU: `stroke` strokes the outline
/// itself, `strokeBorder` the shape's outline in its rect inset by half the
/// width (`TE-AE`'s rule). A width ≤ 0 draws nothing (ST10).
@MainActor
func paintStyledStroke<S: Shape>(_ shape: S, _ geometry: ShapeGeometry, bounds: Bounds<Pixels>,
                                 color: Color, style: StrokeStyle, outset: Bool, pass: PaintPass) {
    guard style.lineWidth.value > 0 else { return }
    // `PZ-E`: a minimum on-screen width is a CPU stroke's (the SDF band has no floor).
    if geometry.pathAndStyle == nil && style.isPlainBand && pass.frame.environmentTop.minimumScreenLineWidth.value <= 0 {
        paintShapeStroke(geometry, color: color, width: style.lineWidth, outset: outset, pass: pass)
        return
    }
    let path: Path
    if outset {
        path = geometry.pathAndStyle?.path ?? Path(geometry)
    } else {
        let half = style.lineWidth.value / 2
        let inset = Bounds(origin: Point(x: Pixels(bounds.origin.x.value + half),
                                         y: Pixels(bounds.origin.y.value + half)),
                           size: Size(width: Pixels(max(0, bounds.size.width.value - 2 * half)),
                                      height: Pixels(max(0, bounds.size.height.value - 2 * half))))
        let g = shape.geometry(in: inset)
        path = g.pathAndStyle?.path ?? Path(g)
    }
    pass.drawPath(path, stroke: style, color: pass.resolve(color))
}

/// One stroke layer (`TE-AI`). **strokeBorder(w)**: one `MUIRect` over the
/// geometry's rect, border `w`, a clear background, each outer radius kept
/// when at least `w/2` and else 0 (probe K11: a square outer corner), the
/// inner radius the shader's `max(r − w, 0)` (a continuous rectangle is its own
/// kind, whose band is the inset curve's, `CC-`). **stroke(w)**: the same over
/// the rect outset by `w/2`, each radius `r > 0 ? r + w/2 : 0` (K1, K6, K7,
/// K12) — which is at least `w/2`, so the strokeBorder rule keeps it. An
/// ellipse takes the ellipse kind, whose band is the inset ellipse's stroke
/// (K8, `TE-AE`). A width ≤ 0 emits nothing (K9).
@MainActor
func paintShapeStroke(_ geometry: ShapeGeometry, color: Color, width: Pixels, outset: Bool,
                      pass: PaintPass) {
    let w = width.value
    guard w > 0 else { return }
    var rect = geometry.rect
    var radii = geometry.cornerRadii
    if outset {
        rect = Bounds(origin: Point(x: Pixels(rect.origin.x.value - w / 2), y: Pixels(rect.origin.y.value - w / 2)),
                      size: Size(width: Pixels(rect.size.width.value + w),
                                 height: Pixels(rect.size.height.value + w)))
        func grown(_ r: Pixels) -> Pixels { r.value > 0 ? Pixels(r.value + w / 2) : Pixels(0) }
        radii = Corners(topLeft: grown(radii.topLeft), topRight: grown(radii.topRight),
                        bottomRight: grown(radii.bottomRight), bottomLeft: grown(radii.bottomLeft))
    }
    func kept(_ r: Pixels) -> Pixels { r.value >= w / 2 ? r : Pixels(0) }
    // A continuous rect keeps its radii whole: the shader's band is the inset curve's, and a
    // corner whose inset radius is not positive is left square there (probe CC5b).
    if geometry.primitiveShape != .continuousRoundedRectangle {
        radii = Corners(topLeft: kept(radii.topLeft), topRight: kept(radii.topRight),
                        bottomRight: kept(radii.bottomRight), bottomLeft: kept(radii.bottomLeft))
    }
    pass.fill(rect, color: .transparent, cornerRadii: radii, borderColor: pass.resolve(color),
              borderWidths: Edges(all: width), shape: geometry.primitiveShape)
}
