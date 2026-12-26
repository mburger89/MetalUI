import MetalUICore
import MetalUILayout

// Presentation extras, lane 1 (`BG-A`...`BG-F`, record 144; spec
// `docs/superpowers/specs/2026-10-22-presentation-extras-design.md`): SwiftUI's
// `presentationBackground(_:)` for MetalUI's one presentation that has a panel, the
// `.popover`. Like `navigationTitle` it is an `EnvironmentScope` that changes no value and
// reports to the frame after its content builds (`BG-B`); unlike it, the report is kept in a
// slot the presentation's own bracket opens and `AnchoredPresentation` reads, so a use
// outside a popover's content (the declarer, an in-flow tree) reports nothing (probe `B4`).

/// What a popover's content reports about its panel: the fill of a `.presentationBackground` (`BG-C`), content drawn over
/// it (`BG-E`), and the panel's shape (`MN-AZ`).
struct PresentationBackgroundSpec {
    enum Kind {
        /// A colour or a colour token (resolved at paint, so a token follows the scheme).
        case color(Color)
        /// A material, drawn through `Frame.fillMaterial` (`MT-`).
        case material(Material)
        /// A linear or radial gradient, drawn through the gradient image path (`LK-J`).
        case gradient(GradientFill)
        /// Content proposed the panel's size and placed by `alignment`, as the content
        /// spelling of SwiftUI's `presentationBackground(alignment:content:)` (probe `B3`, `B8`).
        case content(alignment: ProposalAlignment, make: @MainActor () -> AnyElement)
        /// The panel's shape alone (`MN-AZ`).
        case shape(PresentationShape)
        /// A background and the panel's shape beside it; the one report that allocates.
        indirect case shaped(PresentationShape, Kind)
    }
    var kind: Kind

    /// The fill or content reported, or `nil` when only a shape was.
    var fill: Kind? {
        switch kind {
        case .shape: nil
        case .shaped(_, let fill): fill
        default: kind
        }
    }

    /// The shape reported, empty when none was.
    var shape: PresentationShape {
        switch kind {
        case .shape(let shape), .shaped(let shape, _): shape
        default: PresentationShape()
        }
    }

    /// This report with a later (outer) one: what is already there wins (`BG-B`, innermost).
    func adding(outer: PresentationBackgroundSpec) -> PresentationBackgroundSpec {
        var merged = shape
        merged.cornerRadius = merged.cornerRadius ?? outer.shape.cornerRadius
        merged.padding = merged.padding ?? outer.shape.padding
        let fill = fill ?? outer.fill
        if merged.cornerRadius == nil, merged.padding == nil { return fill.map { .init(kind: $0) } ?? self }
        return .init(kind: fill.map { .shaped(merged, $0) } ?? .shape(merged))
    }
}

/// What `presentationCornerRadius(_:)` and `popoverContentPadding(_:)` wrote (`MN-AZ`): `nil` is not written,
/// ``standard`` is a written `nil`, the default.
struct PresentationShape {
    static let standard: Float = -1
    var cornerRadius: Float?
    var padding: Float?

    /// A written value, or `nil` to use the default. A negative length is 0.
    static func written(_ length: Pixels?) -> Float { length.map { max($0.value, 0) } ?? standard }
    /// The value to use for a report, or `nil` for the default.
    static func value(_ report: Float?) -> Float? { report.flatMap { $0 == standard ? nil : $0 } }
}

extension PresentationBackgroundSpec {
    /// The id of the content spelling's node under a presentation's own id (`BG-E`): a name, never
    /// `-1` (`MC-P`) and never a `StateTable` slot.
    static let contentName = ElementID("$presentationbackground")
}

extension ElementGroup {
    /// The corner radius of the panel of the popover this content is in -- SwiftUI's `presentationCornerRadius(_:)`
    /// spelling (ruling `MN-AZ`), written inside the popover's content. `nil` is the default, 10, and a negative value
    /// is 0. The fill, border, shadow and a background's clip take it; **the content itself is not clipped to the
    /// panel's corners**, so a padding smaller than about 0.3 of the radius lets square content show past the arc.
    ///
    /// **SwiftUI on macOS ignores it** on popovers and sheets (probe `swiftui-popover-chrome.swift`), and clips a
    /// popover's content to its own corners: divergence 272. **The innermost write wins**; written outside a popover's
    /// content, or in a sheet's or an `anchoredOverlay`'s, it does nothing.
    public func presentationCornerRadius(_ cornerRadius: Pixels?) -> EnvironmentScope<Self> {
        let shape = PresentationShape(cornerRadius: PresentationShape.written(cornerRadius))
        return EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .shape(shape))))
    }

    /// The space between the panel of the popover this content is in and the content -- MetalUI only (ruling `MN-AZ`):
    /// SwiftUI adds no padding to a popover and has no such modifier. `nil` is the default, 12, and a negative value is 0.
    /// The content is not clipped to the panel's corners (see ``presentationCornerRadius(_:)``).
    ///
    /// **The innermost write wins**; written outside a popover's content, or in a sheet's or an `anchoredOverlay`'s,
    /// it does nothing.
    public func popoverContentPadding(_ length: Pixels?) -> EnvironmentScope<Self> {
        let shape = PresentationShape(padding: PresentationShape.written(length))
        return EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .shape(shape))))
    }

    /// Fills the panel of the popover this content is in with `color` -- SwiftUI's
    /// `presentationBackground(_:)` (ruling `BG-A`...`BG-D`, probe `swiftui-presentation-extras.swift`
    /// `B2`). The panel keeps its 1-pt border, its corner radius and its shadow (`B1`).
    ///
    /// **The innermost report wins** (`B7`), and a modifier written outside the popover's content
    /// -- on the declarer, or anywhere in the main tree -- does nothing (`B4`). An
    /// `anchoredOverlay` has no panel and ignores
    /// it; the drawn alert and menu panels are not views and never see it (`BG-A`).
    /// There is no `ShapeStyle` generic (carried, `SS-G`): each style is its own overload, and a leading-dot `.secondary` here is `Color.secondary`, not a hierarchical level.
    public func presentationBackground(_ color: Color) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .color(color))))
    }

    /// The `ColorToken` spelling of the `Color` overload: the token resolves at paint,
    /// so it follows the colour scheme.
    @_disfavoredOverload
    public func presentationBackground(_ token: ColorToken) -> EnvironmentScope<Self> {
        presentationBackground(Color(token))
    }

    /// Fills the popover's panel with `material`: a backdrop blur and tint through `Frame.fillMaterial`
    /// (`MT-`), the border drawn over it as its own stroke. A material panel has **no drop shadow**
    /// (`BG-P`): a shadow scope would degrade the backdrop to its flat tint (`BB-H`, divergence 248).
    /// Under Reduce Transparency it is the opaque grey of the material, with the shadow.
    public func presentationBackground(_ material: Material) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .material(material))))
    }

    /// Fills the popover's panel with a linear gradient over the panel's rectangle.
    public func presentationBackground(_ gradient: LinearGradient) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .gradient(.linear(gradient)))))
    }

    /// Fills the popover's panel with a radial gradient over the panel's rectangle.
    public func presentationBackground(_ gradient: RadialGradient) -> EnvironmentScope<Self> {
        EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .gradient(.radial(gradient)))))
    }

    /// Draws `content` over the popover's panel fill and under its content -- SwiftUI's
    /// `presentationBackground(alignment:content:)` (probes `B3`, `B8`). The content is proposed the
    /// panel's size and placed by `alignment`; it never changes the panel's size, and is cut to the
    /// panel's rounded rectangle. Its node is the named child `$presentationbackground` of the
    /// presentation (`BG-E`), so its `@State` resets when the popover closes.
    public func presentationBackground<Background: ElementGroup>(
        alignment: ProposalAlignment = .center,
        @ProposalContentBuilder content: () -> Background
    ) -> EnvironmentScope<Self> {
        let background = content()
        return EnvironmentScope(content: self, write: .presentationBackground(.init(kind: .content(
            alignment: alignment, make: { AnyElement(Box(content: background)) }))))
    }
}

/// What `AnchoredPresentation` keeps of a content background between phases (`BG-E`).
struct PanelBackgroundContent {
    var element: AnyElement
    let id: GlobalElementID
    let node: LayoutNodeID
}
