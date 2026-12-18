import MetalUICore
import MetalUILayout

// Menus, popovers and tooltips, lane 3 — the anchored presentation a popover
// is drawn through (rulings `MN-M`, `MN-N` item 4, `MN-Z`; spec §3.7).
// `Deferred`'s three halves — the scroll context withheld in layout, the
// layer, clip and offset reset in prepaint and paint — with its own lowering:
// a presentation root laid out against the window, placed against an anchor.
// `Deferred` itself is unchanged (`MN-M` item 1).

/// An open popover or overlay as a frame registered it (spec §3.7): the
/// declaring wrapper's id, the chrome's bounds and the declarer's, in window
/// points, how to dismiss it from input, and whether a press on the declarer
/// is consumed (`MN-Y` item 2 for a popover; never for an overlay, `OV-A`
/// item 3). Frame-scoped, never `StateTable`.
struct OpenPopover {
    /// Whether `point` is on the popover: its panel, or an iPad bubble's arrow (`UC-I`).
    func holds(_ point: Point<Pixels>) -> Bool { bounds.contains(point) || arrow?.contains(point) == true }

    let id: GlobalElementID
    let bounds: Bounds<Pixels>
    let anchor: Bounds<Pixels>
    let consumesAnchorPress: Bool
    let dismiss: @MainActor () -> Void
    /// A sheet (`SV-AU`): it takes every press outside it, and the keys and focus of the window are its own while it is
    /// the topmost one. `false` for a popover and an overlay.
    var isModal = false
    /// A popover drawn as a compact-width page sheet (`UC-I`): a downward drag on it closes it.
    var isCompactSheet = false
    /// An iPad bubble's arrow, as a rectangle: a press on it is the popover's own (`UC-I`); `nil` for every other presentation.
    var arrow: Bounds<Pixels>?
    /// The presentation's content root: a modal sheet's focusables, shortcuts and key handlers are the ones at or under
    /// it (`FocusRegistry.restrict(toDescendantsOf:)`). Meaningful for a modal entry only.
    var contentRoot: GlobalElementID?
    /// Run once, outside every phase, after the sheet this entry stood for was dismissed (`SV-AW`).
    var onDismiss: (@MainActor () -> Void)?
}

/// Where an anchored presentation goes (`OV-A` item 2, `OV-B`), in window
/// points.
enum PresentationPlacement {
    /// A popover against a resolved attachment rect, on `edge`'s side
    /// (`PopoverPlacement`).
    case popover(anchor: Bounds<Pixels>, edge: Edge)
    /// An overlay with its `anchor` unit point at `point` (`OverlayPlacement`).
    case overlay(point: Point<Pixels>, anchor: UnitPoint)
    /// A suggestion list against the declarer's frame (`SuggestionPlacement`, `SOC-A`).
    case suggestion(anchor: Bounds<Pixels>, edge: VerticalEdge, alignment: HorizontalAlignment, spacing: Float)
    /// A sheet (`SV-AV`): centred in the window at its content's size, over a dimmed window that takes every press.
    case sheet
    /// A popover at compact width on a touch window (`UC-I`): a page sheet from the top safe inset to the window's bottom.
    case compactSheet
}

/// A popover's chrome hoisted above everything and placed against `anchor`
/// (`MN-M`): what a `PopoverModifier`'s slot holds while presented. It paints
/// the chrome's panel under its content (`MN-M` item 5).
///
/// **Its layout meaning.** The chrome is lowered into its own presentation
/// root — a `PopoverPlacement` custom layout, window-sized — queued in
/// `LoweringState.presentations` like a `Deferred` presentation's, so it is
/// laid out in its own native run before the frame's root against the window
/// (`LR-CM`). The chrome's `LoweredItem` is consumed here: its item fields have
/// no parent to act on (`LR-CK`'s footing). This element hands back a 0 × 0
/// placeholder aliased to the chrome's rect, which no container receives.
///
/// **Its prepaint** (`MN-Z`, `MN-N` item 4): inside `PrepaintPass.deferred`
/// (the root layer, the root clip, no scroller), a **raw opaque hitbox** at
/// the chrome's bounds — no handler, not focusable, publishing nothing — is
/// inserted **before** the content registers, so a press, wheel or drop on the
/// chrome's padding never reaches what lies beneath, and the content ranks
/// above it. Then the open-popover entry the window's dismissal stage reads.
struct AnchoredPresentation<Content: Element>: Element {
    var content: Content
    /// The declaring `PopoverModifier`'s id.
    let owner: GlobalElementID
    /// The declarer's bounds from the last completed frame, in window points.
    let anchor: Bounds<Pixels>
    /// Where the chrome goes (`OV-A`, `OV-B`).
    let placement: PresentationPlacement
    /// Whether the panel, border and shadow are painted (`false` for an
    /// overlay, `OV-A` item 1).
    let chrome: Bool
    /// Whether a press on the declarer is consumed (`MN-Y` item 2; `OV-A`
    /// item 3).
    let consumesAnchorPress: Bool
    let dismiss: @MainActor () -> Void
    /// A sheet's modality and what runs after it closes (`SV-AU`, `SV-AW`).
    var isModal = false
    var onDismiss: (@MainActor () -> Void)?
    /// The popover's look (`UC-I`): the desktop's unless the window is a touch window's.
    var look = PopoverLook.desktop

    struct LayoutState {
        var content: Content.GroupLayout
        /// The panel's fill, reported by a `.presentationBackground` in the content (`BG-B`); `nil`
        /// for an overlay and for a popover that reported none.
        var background: PresentationBackgroundSpec?
        /// The content spelling's element, laid out beside the chrome (`BG-E`).
        var backgroundContent: PanelBackgroundContent?
    }

    mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, LayoutState) {
        var cursor = 0
        let savedPreference = pass.frame.beginPresentationPreferences()   // `CR-T`
        let (nodes, contentLayout) = pass.withoutScrollContext {
            content.requestGroupLayout(under: id, at: &cursor, pass: &pass)
        }
        let reported = chrome ? pass.frame.presentationBackgroundSlot : nil   // `BG-B`; an overlay has no panel (`BG-A`)
        pass.frame.endPresentationPreferences(saved: savedPreference, isPresentation: true)
        let node = nodes[0]
        let frame = pass.frame
        _ = frame.lowering.consume(node)
        // The content spelling (`BG-E`): a sibling node under a named id, proposed the chrome's size and
        // placed by its alignment, never part of the panel's size (an overlay attachment around the chrome).
        var backgroundContent: PanelBackgroundContent?
        var placed = node
        if let reported, case .content(let alignment, let make) = reported.kind {
            var element = make()
            let backgroundID = GlobalElementID.child(of: id, at: 0, name: PresentationBackgroundSpec.contentName)
            frame.stateTable.noteNamed(backgroundID, at: 0)   // `ID-R`
            let inner = frame.beginPresentationPreferences()   // its own preferences stay out of the main tree
            let backgroundNode = pass.withoutScrollContext { element.requestLayout(backgroundID, pass: &pass) }
            frame.endPresentationPreferences(saved: inner, isPresentation: true)
            _ = frame.lowering.consume(backgroundNode)
            placed = frame.requestNativeOverlayAttachment(child: node, overlay: backgroundNode, alignment: alignment)
            backgroundContent = PanelBackgroundContent(element: element, id: backgroundID, node: backgroundNode)
        }
        var panel = node   // the node whose rect the panel, the modal hitbox and the open entry are
        if case .sheet = placement {   // the sheet's own box: at least 100 x 80, its content centred in it (`SV-AV`)
            placed = frame.requestNativeLayout(SheetFrame(), children: [placed])
            panel = placed
        }
        switch placement {   // a touch window's popover (`UC-I`); a desktop one's placement takes neither branch
        case .popover where look.isTouch:
            placed = frame.requestNativeLayout(TouchPopoverFrame(minimum: Double(look.minimum)), children: [placed])
            panel = placed
        case .compactSheet:
            let bottom = frame.rootEnvironment.safeAreaWindowInsets?.bottom.value ?? 0
            placed = frame.requestNativeLayout(CompactSheetFrame(bottomInset: Double(bottom)), children: [placed])
            panel = placed
        default:
            break
        }
        let root = pass.lowerAnchoredPresentation(placed, placement: placement, look: look)
        let placeholder = frame.requestNativeLeaf { _ in LayoutMeasurement(size: SizeD(width: 0, height: 0)) }
        frame.lowering.alias(placeholder, to: frame.lowering.alias(panel))
        frame.lowering.presentations.append((placeholder: placeholder, root: root))
        return (placeholder, LayoutState(content: contentLayout, background: reported,
                                         backgroundContent: backgroundContent))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutState,
                           pass: inout PrepaintPass) -> Content.GroupPrepaint {
        var result: Content.GroupPrepaint?
        pass.deferred {
            let frame = pass.frame
            if isModal {
                // The sheet's modal layer (`SV-AU`): an opaque hitbox over the whole window, below the panel's, so a press,
                // wheel or drop outside the sheet reaches nothing beneath it.
                _ = frame.insertHitbox(Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: frame.contentSize),
                                       id: SheetChrome.scrimID(owner), opaque: true)
            }
            _ = frame.insertHitbox(bounds, id: id, opaque: true)   // `MN-Z`
            var arrow: Bounds<Pixels>?
            if look.isTouch, case .popover(let attached, _) = placement,
               let rect = Self.arrowBounds(panel: bounds, anchor: attached, look: look) {   // `UC-I`: the arrow is the popover's too
                arrow = rect
                _ = frame.insertHitbox(rect, id: GlobalElementID.child(of: owner, at: 0, name: ElementID("$popover-arrow")), opaque: true)
            }
            // A suggestion overlay is not in the dismissal stack: nothing dismisses it from input
            // (`SOC-B`); its opaque hitbox above is all it needs to be a layer.
            if case .suggestion = placement {} else {
                frame.registerOpenPopover(OpenPopover(id: owner, bounds: bounds,
                                                      anchor: frame.presentationAnchors[owner] ?? anchor,
                                                      consumesAnchorPress: consumesAnchorPress, dismiss: dismiss,
                                                      isModal: isModal, isCompactSheet: isCompactSheet, arrow: arrow,
                                                      contentRoot: isModal ? id : nil, onDismiss: onDismiss))
            }
            if var background = layout.backgroundContent {
                let backgroundBounds = frame.bounds(of: background.node)
                frame.recordElementBounds(background.id, backgroundBounds)   // as the group default does
                background.element.prepaint(background.id, bounds: backgroundBounds, pass: &pass)
                layout.backgroundContent = background
            }
            result = content.prepaintGroup(layout: &layout.content, pass: &pass)
        }
        return scopeResult(result)
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout LayoutState,
                        prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        pass.deferred {
            // The panel (`MN-M` item 5): one bordered rounded rect under the
            // default shadow, then the content on it. An overlay has none
            // (`OV-A` item 1).
            let frame = pass.frame
            if isModal || isCompactSheet {   // the dimmed window behind a sheet (`SV-AU`), a compact popover's too (`UC-I`)
                frame.fill(Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: frame.contentSize),
                           color: SheetChrome.scrim)
            }
            if chrome {
                paintPanel(bounds, background: layout.background, pass: pass)
                if look.isTouch, case .popover(let anchor, _) = placement,
                   let arrow = Self.arrowPath(panel: bounds, anchor: anchor, look: look) {   // `UC-I`: one fill with the panel
                    var color = frame.theme[.surface]
                    if case .color(let reported)? = layout.background?.kind { color = frame.resolve(reported) }
                    pass.drawPath(arrow, fill: FillStyle(), color: color)
                }
                if var background = layout.backgroundContent {
                    let radii = Corners(all: Pixels(panelRadius))
                    frame.pushClip(bounds, offset: Point(x: Pixels(0), y: Pixels(0)), radii: radii)
                    background.element.paint(background.id, bounds: frame.bounds(of: background.node), pass: &pass)
                    frame.popClip()
                    layout.backgroundContent = background
                }
            }
            if isCompactSheet {   // the sheet clips what overflows it, as UIKit's does (`IOS-C1`: its clipping view)
                frame.pushClip(bounds, offset: Point(x: Pixels(0), y: Pixels(0)), radii: Self.compactSheetRadii)
                content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
                frame.popClip()
            } else {
                content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
            }
        }
    }
}

extension AnchoredPresentation {
    /// The panel's corner radius: a popover's 10, an iPad bubble's 34 (`UC-I`), a sheet's (`SV-AV`).
    var panelRadius: Float { isModal ? SheetChrome.cornerRadius : look.radius }

    /// Whether this is a popover drawn as a compact-width page sheet (`UC-I`).
    var isCompactSheet: Bool {
        if case .compactSheet = placement { return true }
        return false
    }

    /// The panel (`MN-M` item 5, `BG-C`): one bordered rounded rect under the default shadow, its fill
    /// `.surface` or what a `.presentationBackground` reported. The border, the radius and the shadow stay
    /// whatever the fill is. A material goes through `Frame.fillMaterial` with the border as its own
    /// stroke-only rect and no shadow (`BG-P`) unless Reduce Transparency made it an opaque rect; a gradient
    /// goes through the gradient path inside the shadow scope with the border stroked over it.
    func paintPanel(_ bounds: Bounds<Pixels>, background: PresentationBackgroundSpec?, pass: PaintPass) {
        let frame = pass.frame
        let radii = isCompactSheet ? Self.compactSheetRadii : Corners(all: Pixels(panelRadius))
        let border = Edges(all: Pixels(look.isTouch || isCompactSheet ? 0 : 1))   // iOS's panels have no outline (`UC-I`)
        func shadowed(_ draw: () -> Void) {
            if isCompactSheet { return draw() }   // a page sheet casts none (`IOS-C1`: its shadow view is 1 by 1)
            frame.paintWithShadow(color: frame.theme[.shadow], radius: Pixels(PopoverChrome.shadowRadius),
                                  x: Pixels(0), y: Pixels(PopoverChrome.shadowY), draw)
        }
        func strokeBorder() {
            frame.fill(bounds, color: .transparent, cornerRadii: radii,
                       borderColor: frame.theme[.separator], borderWidths: border)
        }
        switch background?.kind {
        case .color(let color):
            shadowed {
                frame.fill(bounds, color: frame.resolve(color), cornerRadii: radii,
                           borderColor: frame.theme[.separator], borderWidths: border)
            }
        case .material(let material):
            if frame.environmentTop.accessibilityReduceTransparency {
                shadowed { frame.fillMaterial(bounds, material: material, cornerRadii: radii) }
            } else {
                frame.fillMaterial(bounds, material: material, cornerRadii: radii)
            }
            strokeBorder()
        case .gradient(let fill):
            shadowed {
                paintGradientFill(fill, .roundedRectangle(bounds, cornerRadii: radii), style: nil, pass: pass)
            }
            strokeBorder()
        case .content, nil:
            shadowed {
                frame.fill(bounds, color: frame.theme[.surface], cornerRadii: radii,
                           borderColor: frame.theme[.separator], borderWidths: border)
            }
        }
    }
}

extension LayoutPass {
    /// A popover's presentation root (`MN-M` item 1), beside
    /// `lowerPresentation`: a window-sized `PopoverPlacement` over `node`, the
    /// chrome — measured at a nil proposal (each axis capped at the window
    /// less 16) and placed against `anchor` in the same pass — or, for an
    /// overlay, a window-sized `OverlayPlacement` (capped at the window,
    /// `OV-A` item 2).
    func lowerAnchoredPresentation(_ node: LayoutNodeID, placement: PresentationPlacement,
                                   look: PopoverLook = .desktop) -> LayoutNodeID {
        let window = frame.contentSize
        let keyboard = frame.rootEnvironment.keyboardOverlap?.value ?? 0   // `UT-H`: a presentation is placed above the keyboard
        switch placement {
        case .popover(let anchor, let edge):
            return frame.requestNativeLayout(PopoverPlacement(anchor: anchor, edge: edge, window: window, keyboard: keyboard, look: look,
                                                              bottomInset: look.isTouch
                                                              ? frame.rootEnvironment.safeAreaWindowInsets?.bottom.value ?? 0 : 0),
                                             children: [node])
        case .compactSheet:   // `UC-I`
            return frame.requestNativeLayout(
                CompactSheetPlacement(window: window, top: Double(frame.rootEnvironment.safeAreaWindowInsets?.top.value ?? 0),
                                      drag: Double(frame.rootEnvironment.compactSheetOffset)), children: [node])
        case .overlay(let point, let anchor):
            return frame.requestNativeLayout(OverlayPlacement(point: point, anchor: anchor, window: window, keyboard: keyboard),
                                             children: [node])
        case .sheet:
            return frame.requestNativeLayout(SheetPlacement(window: window, keyboard: keyboard), children: [node])
        case .suggestion(let anchor, let edge, let alignment, let spacing):
            return frame.requestNativeLayout(SuggestionPlacement(anchor: anchor, edge: edge, alignment: alignment,
                                                                 spacing: spacing, window: window, keyboard: keyboard),
                                             children: [node])
        }
    }
}

/// Where a popover goes (`MN-M` item 3): the placement rule as a pure
/// function, and the custom layout that applies it.
struct PopoverPlacement: ProposalLayout {
    /// The gap between the anchor and the popover (the arrow's room).
    static let gap: Float = 8
    /// The margin a popover keeps from the window's edges.
    static let margin: Float = 8

    let anchor: Bounds<Pixels>
    let edge: Edge
    let window: Size<Pixels>
    /// The keyboard's overlap: the placement rule runs in the window less it (`UT-H`).
    var keyboard: Float = 0
    /// The look: the desktop's, or an iPad bubble's whose room rules `touchPlacement` applies (`UC-I`).
    var look = PopoverLook.desktop
    /// The window's bottom safe inset, read only by a touch look.
    var bottomInset: Float = 0

    /// The window: a presentation root is window-sized.
    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        LayoutMeasurement(size: SizeD(width: Double(window.width.value), height: Double(window.height.value)))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        let usable = window.lessKeyboard(keyboard)
        if look.isTouch {
            let (ideal, _) = Self.measure(child, maxWidth: Double(usable.width.value - 2 * look.margin),
                                          maxHeight: Double(usable.height.value - 2 * look.margin))
            let placed = Self.touchPlacement(anchor: anchor, size: ideal, edge: edge, window: usable, look: look,
                                             bottomInset: bottomInset)
            let (size, capped) = Self.measure(child, maxWidth: Double(placed.size.width.value),
                                              maxHeight: Double(placed.size.height.value))
            // Measured again at the room it has, then placed: the panel keeps its (shortened) size, the content inside it.
            let origin = Self.touchPlacement(anchor: anchor, size: size, edge: edge, window: usable, look: look,
                                             bottomInset: bottomInset).origin
            child.place(at: Point(x: bounds.x + Double(origin.x.value), y: bounds.y + Double(origin.y.value)),
                        anchor: .topLeading, proposal: capped)
            return
        }
        let (size, capped) = Self.measure(child, maxWidth: Double(usable.width.value - 2 * Self.margin),
                                          maxHeight: Double(usable.height.value - 2 * Self.margin))
        let origin = Self.origin(anchor: anchor, size: size, edge: edge, window: usable)
        child.place(at: Point(x: bounds.x + Double(origin.x.value), y: bounds.y + Double(origin.y.value)),
                    anchor: .topLeading, proposal: capped)
    }

    /// The child's size at a nil proposal, each axis capped at `maxWidth` /
    /// `maxHeight` (re-measured at the cap when it exceeds it), and the
    /// proposal it is placed with.
    static func measure(_ child: PlacementSubviews.Element, maxWidth: Double,
                        maxHeight: Double) -> (Size<Pixels>, ProposedSize) {
        let ideal = child.sizeThatFits(ProposedSize()).size
        let capped = ProposedSize(width: ideal.width > maxWidth ? maxWidth : nil,
                                  height: ideal.height > maxHeight ? maxHeight : nil)
        let measured = capped == ProposedSize() ? ideal : child.sizeThatFits(capped).size
        return (Size(width: Pixels(Float(min(measured.width, maxWidth))),
                     height: Pixels(Float(min(measured.height, maxHeight)))), capped)
    }

    /// The popover's origin for a chrome of `size` on `edge`'s side of
    /// `anchor` in a `window`-sized window: `gap` from the anchor on that
    /// side, centred on it along the other axis; flipped to the opposite side
    /// when it does not fit on its own (inside `margin`) and does there; then
    /// clamped inside the window with `margin`. `.leading` is left and
    /// `.trailing` right (left-to-right only).
    static func origin(anchor: Bounds<Pixels>, size: Size<Pixels>, edge: Edge, window: Size<Pixels>) -> Point<Pixels> {
        let minX = anchor.origin.x.value, minY = anchor.origin.y.value
        let maxX = minX + anchor.size.width.value, maxY = minY + anchor.size.height.value
        let w = size.width.value, h = size.height.value
        let W = window.width.value, H = window.height.value
        func before(_ start: Float, _ extent: Float) -> Float { start - gap - extent }
        func after(_ end: Float) -> Float { end + gap }
        var x = minX + (anchor.size.width.value - w) / 2
        var y = minY + (anchor.size.height.value - h) / 2
        switch edge {
        case .top, .bottom:
            let above = before(minY, h), below = after(maxY)
            let fitsAbove = above >= margin, fitsBelow = below + h <= H - margin
            if edge == .top {
                y = !fitsAbove && fitsBelow ? below : above
            } else {
                y = !fitsBelow && fitsAbove ? above : below
            }
        case .leading, .trailing:
            let left = before(minX, w), right = after(maxX)
            let fitsLeft = left >= margin, fitsRight = right + w <= W - margin
            if edge == .leading {
                x = !fitsLeft && fitsRight ? right : left
            } else {
                x = !fitsRight && fitsLeft ? left : right
            }
        }
        func clamp(_ value: Float, _ extent: Float, _ limit: Float) -> Float {
            max(margin, min(value, limit - margin - extent))
        }
        return Point(x: Pixels(clamp(x, w, W)), y: Pixels(clamp(y, h, H)))
    }
}

/// Where an overlay goes (`OV-A` item 2): the placement rule as a pure
/// function, and the custom layout that applies it — gpui's `anchored()` with
/// `AnchoredFitMode::SwitchAnchor`.
struct OverlayPlacement: ProposalLayout {
    let point: Point<Pixels>
    let anchor: UnitPoint
    let window: Size<Pixels>
    /// The keyboard's overlap: the placement rule runs in the window less it (`UT-H`).
    var keyboard: Float = 0

    /// The window: a presentation root is window-sized.
    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        LayoutMeasurement(size: SizeD(width: Double(window.width.value), height: Double(window.height.value)))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        let usable = window.lessKeyboard(keyboard)
        let (size, capped) = PopoverPlacement.measure(child, maxWidth: Double(usable.width.value),
                                                      maxHeight: Double(usable.height.value))
        let origin = Self.origin(point: point, size: size, anchor: anchor, window: usable)
        child.place(at: Point(x: bounds.x + Double(origin.x.value), y: bounds.y + Double(origin.y.value)),
                    anchor: .topLeading, proposal: capped)
    }

    /// The overlay's origin for content of `size` with its `anchor` unit point
    /// at `point` in a `window`-sized window. Per axis: when the content would
    /// leave the window, the mirrored unit point (`1 − x`, `1 − y`) is used if
    /// the content then fits; then the origin is clamped inside the window,
    /// with no margin (the overlay has no chrome to keep off the edge).
    static func origin(point: Point<Pixels>, size: Size<Pixels>, anchor: UnitPoint,
                       window: Size<Pixels>) -> Point<Pixels> {
        func axis(_ p: Float, _ extent: Float, _ unit: Float, _ limit: Float) -> Float {
            let start = p - unit * extent
            if start < 0 || start + extent > limit {
                let mirrored = p - (1 - unit) * extent
                if mirrored >= 0 && mirrored + extent <= limit { return mirrored }
            }
            return max(0, min(start, limit - extent))
        }
        return Point(x: Pixels(axis(point.x.value, size.width.value, Float(anchor.x), window.width.value)),
                     y: Pixels(axis(point.y.value, size.height.value, Float(anchor.y), window.height.value)))
    }
}
