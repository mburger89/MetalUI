import MetalUICore

/// The uses a ``StyledElement/contentShape(_:_:)`` declaration is for — SwiftUI's `ContentShapeKinds` (ruling `IX-AK`).
public struct ContentShapeKinds: OptionSet, Sendable {
    /// The kinds' bits.
    public let rawValue: Int

    /// Makes the set with these bits.
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The hit region, which a button's focus ring follows too when no ``focusEffect`` shape is declared.
    public static let interaction = ContentShapeKinds(rawValue: 1 << 0)
    /// The shape a button's keyboard focus ring follows.
    public static let focusEffect = ContentShapeKinds(rawValue: 1 << 1)
}

/// The two halves of a button's shaped focus ring (`IX-AK`).
struct FocusRingSlot {
    /// The button whose prepaint is open, and the shape its label root has declared.
    var gathering: (owner: GlobalElementID, size: Size<Pixels>, shape: ContentShape?)?
    /// The button whose paint is open, and the shape its ring follows.
    var drawing: (owner: GlobalElementID, shape: ContentShape)?
}

extension Frame {
    /// Runs a button's prepaint and returns the ring shape declared by an element under it that fills it: the first
    /// one, which is the outermost. No allocation, and no element request.
    func gatheringRingShape<R>(for owner: GlobalElementID, size: Size<Pixels>,
                               _ body: () -> R) -> (result: R, shape: ContentShape?) {
        let outer = stateTable.focusRing.gathering
        stateTable.focusRing.gathering = (owner, size, nil)
        defer { stateTable.focusRing.gathering = outer }
        let result = body()
        return (result, stateTable.focusRing.gathering?.shape)
    }

    /// An element's `contentShape`, offered to the button gathering one. Journalled, so a retained replay offers it again.
    func offerRingShape(_ shape: ContentShape, id: GlobalElementID, size: Size<Pixels>) {
        guard shape.shapesRing, let gathering = stateTable.focusRing.gathering else { return }
        prepaintLog?.focus.append(.ringShape(shape, id, size))
        // Compared as floats: the generic `Size` comparison allocates in a debug build, once an offer.
        guard gathering.shape == nil, gathering.size.width.value == size.width.value,
              gathering.size.height.value == size.height.value, id != gathering.owner,
              id.isOrDescends(from: gathering.owner) else { return }
        stateTable.focusRing.gathering?.shape = shape
    }

    /// Names the shape `owner`'s ring follows while it paints; returns what to restore.
    func beginDrawingRingShape(_ shape: ContentShape?, for owner: GlobalElementID)
        -> (owner: GlobalElementID, shape: ContentShape)? {
        let outer = stateTable.focusRing.drawing
        if let shape { stateTable.focusRing.drawing = (owner, shape) }
        return outer
    }

    /// Restores what ``beginDrawingRingShape(_:for:)`` returned.
    func endDrawingRingShape(_ outer: (owner: GlobalElementID, shape: ContentShape)?) {
        stateTable.focusRing.drawing = outer
    }

    /// The shape `id`'s focus ring follows, or `nil` for its own rounded rectangle.
    func ringShape(drawnFor id: GlobalElementID) -> ContentShape? {
        guard let drawing = stateTable.focusRing.drawing, drawing.owner == id else { return nil }
        return drawing.shape
    }
}

extension PaintPass {
    /// The focus ring in `shape`'s geometry, inside `bounds` as the square ring is.
    func paintFocusRing(_ shape: ContentShape, in bounds: Bounds<Pixels>, color: Hsla, widths: Edges<Pixels>) {
        guard let geometry = shape.ringGeometry(in: bounds) else { return }
        let width = widths.top.value
        guard geometry.pathAndStyle == nil else {
            let inset = Bounds(origin: Point(x: Pixels(bounds.origin.x.value + width / 2),
                                             y: Pixels(bounds.origin.y.value + width / 2)),
                               size: Size(width: Pixels(max(0, bounds.size.width.value - width)),
                                          height: Pixels(max(0, bounds.size.height.value - width))))
            if let path = shape.ringGeometry(in: inset)?.pathAndStyle?.path {
                drawPath(path, stroke: StrokeStyle(lineWidth: widths.top), color: color)
            }
            return
        }
        fill(geometry.rect, color: .transparent, cornerRadii: geometry.cornerRadii,
             borderColor: color, borderWidths: widths, shape: geometry.primitiveShape)
    }
}

/// A proposal-layout element carrying a `contentShape` (ruling `IX-AK`): it adds no layout node and no hit region, and
/// names the shape of the focus ring of a `Button` it fills.
public struct ContentShapeModifier<Content: ProposalElementGroup>: Element {
    /// The shaped proposal content.
    public var content: Content
    var shape: ContentShape?

    /// The content's own layout state.
    public struct Layout { var content: Content.GroupLayout }

    public mutating func requestProposalLayout(_ id: GlobalElementID,
                                               pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let (children, contentLayout) = content.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        precondition(children.count == 1, "a content shape wrapper requires one native child")
        return (children[0], Layout(content: contentLayout))
    }

    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                                  pass: inout PrepaintPass) -> Content.GroupPrepaint {
        if let shape { pass.frame.offerRingShape(shape, id: id, size: bounds.size) }
        return content.prepaintGroup(layout: &layout.content, pass: &pass)
    }

    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                               prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
    }

    /// Declares `shape` as well — SwiftUI's `contentShape(_:)`.
    public func contentShape<S: Shape>(_ shape: S) -> Self {
        var copy = self
        copy.shape = ContentShape.declaring(shape, for: nil, over: copy.shape)
        return copy
    }

    /// Declares `shape` for the named kinds as well.
    public func contentShape<S: Shape>(_ kinds: ContentShapeKinds, _ shape: S) -> Self {
        var copy = self
        copy.shape = ContentShape.declaring(shape, for: kinds, over: copy.shape)
        return copy
    }
}

extension ContentShapeModifier: ProposalElement {}

extension ModifiedContent where Modifier == LayoutModifier {
    /// `shape` for the focus ring of a `Button` this view fills (ruling `IX-AK`). **It shapes no hit region here**: a
    /// tap's shape is written after the tap (`IX-L`).
    ///
    /// Disfavored: a chain that another `contentShape` can answer keeps that one, and its element count.
    @_disfavoredOverload
    public func contentShape<S: Shape>(_ shape: S) -> ContentShapeModifier<Self> {
        ContentShapeModifier(content: self, shape: ContentShape.declaring(shape, for: nil, over: nil))
    }

    /// ``contentShape(_:)`` for the named kinds.
    @_disfavoredOverload
    public func contentShape<S: Shape>(_ kinds: ContentShapeKinds, _ shape: S) -> ContentShapeModifier<Self> {
        ContentShapeModifier(content: self, shape: ContentShape.declaring(shape, for: kinds, over: nil))
    }
}
