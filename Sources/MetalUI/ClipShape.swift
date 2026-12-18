import MetalUICore
import MetalUILayout

// Clipping to a shape and backgrounds in a shape (plan task 11, part 2;
// rulings `TE-AJ`, `TE-AK`, `TE-AQ` items 3–5).

extension ProposalElementGroup {
    /// Clips this subtree to `shape`'s geometry in its bounds — SwiftUI's
    /// `clipShape(_:)` (probes C2, C7). One paint-only layer, like
    /// ``clip(cornerRadius:)``: it changes no layout (C8), and a hitbox inside
    /// is clipped to the geometry's **bounding rect** (MetalUI's existing rule,
    /// `TE-AQ` item 4). A rounded rectangle, circle or capsule is the per-primitive
    /// mask it always was; an **ellipse, a path, an even-odd or a non-antialiased
    /// `style`** paints its content into an offscreen group multiplied by the
    /// shape's coverage (`CM-A`, probe `CM0`, divergence 91 retired). An opacity
    /// outside the clip fades each leaf (`CM6`); a shadow of the clipped view is the
    /// shape's (`CM3`); a material inside keeps the bounding box (divergence 224).
    public func clipShape<S: Shape>(_ shape: S, style: FillStyle = FillStyle())
        -> ModifiedContent<ProposalBase, LayoutModifier> {
        _wrapLayout(.clipShape(shape, style: style))
    }

    /// Clips this subtree to its bounds — SwiftUI's `clipped()` (probe C3);
    /// ``clip(cornerRadius:)`` with no radius.
    public func clipped() -> ModifiedContent<ProposalBase, LayoutModifier> {
        clip()
    }

    /// Clips this subtree to a rounded rectangle — SwiftUI's
    /// `cornerRadius(_:)`, which is `clipShape(RoundedRectangle(cornerRadius:))`
    /// (probes C1, C4). The legacy `StyledElement.cornerRadius(_:)` stays
    /// paint-only (divergence 47, `TE-AJ` item 3).
    public func cornerRadius(_ radius: Pixels) -> ModifiedContent<ProposalBase, LayoutModifier> {
        clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

extension StyledElement {
    /// Clips this element's children to `shape`'s geometry in its own box —
    /// the legacy `clipShape(_:)` (`TE-AJ` item 2). A `Decoration` field,
    /// returning `Self`: no layer and no identity level. `& Hashable` because
    /// `Decoration` is `Hashable` (`TE-AQ` item 3); every built-in shape is.
    /// It clips hitboxes as ``clipped()`` does (to the bounding rect), snaps under
    /// animation, and draws an ellipse, path or non-default `style` as a masked
    /// group (`CM-A`).
    public func clipShape<S: Shape & Hashable>(_ shape: S, style: FillStyle = FillStyle()) -> Self {
        decorating { $0.clipShape = ClipShapeBox(shape, style: style) }
    }
}

/// A `Hashable` box over a legacy `clipShape`'s shape, so `Decoration` stays
/// `Sendable, Hashable` (`TE-AQ` item 3).
struct ClipShapeBox: Sendable, Hashable {
    let shape: any Shape & Hashable
    let style: FillStyle

    init(_ shape: some Shape & Hashable, style: FillStyle = FillStyle()) {
        self.shape = shape
        self.style = style
    }

    static func == (lhs: ClipShapeBox, rhs: ClipShapeBox) -> Bool {
        lhs.style == rhs.style && sameShape(lhs.shape, rhs.shape)
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(type(of: shape)))
        shape.hash(into: &hasher)
        hasher.combine(style)
    }
}

private func sameShape<A: Shape & Hashable>(_ lhs: A, _ rhs: any Shape & Hashable) -> Bool {
    guard let rhs = rhs as? A else { return false }
    return lhs == rhs
}

extension ElementGroup {
    /// Places `shape`, filled with `color`, behind this view — SwiftUI's
    /// `background(_:in:)`, the same as `background { shape.fill(color) }`
    /// (probe O2, 0 px). A `Color` since the colour work (`CR-E`).
    public func background<S: Shape>(_ color: Color, in shape: S)
        -> BackgroundModifier<Self, ShapeView<S>> {
        BackgroundModifier(content: self) { shape.fill(color) }
    }

    /// Places `shape`, filled with `token`, behind this view — SwiftUI's
    /// `background(_:in:)`, the same as `background { shape.fill(token) }`
    /// (probe O2, 0 px). The `ColorToken` spelling, kept (`CR-E` item 1).
    @_disfavoredOverload
    public func background<S: Shape>(_ token: ColorToken, in shape: S)
        -> BackgroundModifier<Self, ShapeView<S>> {
        background(Color(token), in: shape)
    }

    /// Places `shape`, filled with the window's canvas token `.background`,
    /// behind this view — SwiftUI's `background(in:)`, whose default style
    /// paints (probe O6, `TE-AQ` item 5).
    public func background<S: Shape>(in shape: S) -> BackgroundModifier<Self, ShapeView<S>> {
        BackgroundModifier(content: self) { shape.fill(.background) }
    }

    /// Places `shape`, filled with `gradient`, behind this view — SwiftUI's
    /// `background(_:in:)` with a gradient, the same as
    /// `background { shape.fill(gradient) }` (`LK-R` item 2), on both
    /// vocabularies beside the colour pair.
    public func background<S: Shape>(_ gradient: LinearGradient, in shape: S)
        -> BackgroundModifier<Self, ShapeView<S>> {
        BackgroundModifier(content: self) { shape.fill(gradient) }
    }

    /// Places `shape`, filled with `gradient`, behind this view (`LK-R`).
    public func background<S: Shape>(_ gradient: RadialGradient, in shape: S)
        -> BackgroundModifier<Self, ShapeView<S>> {
        BackgroundModifier(content: self) { shape.fill(gradient) }
    }

    /// Places `shape`, filled with `material`'s flat tint, behind this view
    /// (`LK-L`, divergence 166; `LK-R`).
    public func background<S: Shape>(_ material: Material, in shape: S)
        -> BackgroundModifier<Self, ShapeView<S>> {
        BackgroundModifier(content: self) { shape.fill(material) }
    }
}

// A shape background on a legacy element (ruling `BG-A`, record 506). `BackgroundModifier` over a legacy primary is an
// `Element` of neither vocabulary, so nothing could follow `.background(color, in: Capsule())` on a `Text` or a styled
// chain: no `.padding`, `.opacity`, `.accessibilityIdentifier`, `.onTapGesture`, `.clipShape`, `.onHover`. SwiftUI chains.
// A `StyledElement` receiver adopts itself as `LegacyContent` (`PE-C`, identity- and layout-transparent), so the result is
// a proposal element and every proposal modifier follows; a proposal receiver keeps the `ElementGroup` forms above.
extension StyledElement {
    /// Places `shape`, filled with `color`, behind this view and keeps the chain open: a proposal element.
    public func background<S: Shape>(_ color: Color, in shape: S)
        -> BackgroundModifier<LegacyContent<Self>, ShapeView<S>> {
        BackgroundModifier(content: LegacyContent(self)) { shape.fill(color) }
    }

    /// The `ColorToken` spelling of ``background(_:in:)-(Color,_)``, on a legacy element.
    @_disfavoredOverload
    public func background<S: Shape>(_ token: ColorToken, in shape: S)
        -> BackgroundModifier<LegacyContent<Self>, ShapeView<S>> {
        background(Color(token), in: shape)
    }

    /// The window's canvas `.background` token in `shape`, on a legacy element.
    public func background<S: Shape>(in shape: S) -> BackgroundModifier<LegacyContent<Self>, ShapeView<S>> {
        BackgroundModifier(content: LegacyContent(self)) { shape.fill(.background) }
    }

    /// `gradient` in `shape`, on a legacy element.
    public func background<S: Shape>(_ gradient: LinearGradient, in shape: S)
        -> BackgroundModifier<LegacyContent<Self>, ShapeView<S>> {
        BackgroundModifier(content: LegacyContent(self)) { shape.fill(gradient) }
    }

    /// `gradient` in `shape`, on a legacy element.
    public func background<S: Shape>(_ gradient: RadialGradient, in shape: S)
        -> BackgroundModifier<LegacyContent<Self>, ShapeView<S>> {
        BackgroundModifier(content: LegacyContent(self)) { shape.fill(gradient) }
    }

    /// `material`'s flat tint in `shape`, on a legacy element.
    public func background<S: Shape>(_ material: Material, in shape: S)
        -> BackgroundModifier<LegacyContent<Self>, ShapeView<S>> {
        BackgroundModifier(content: LegacyContent(self)) { shape.fill(material) }
    }
}
