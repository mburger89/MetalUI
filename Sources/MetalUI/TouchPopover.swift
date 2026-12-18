import MetalUICore
import MetalUILayout
import MetalUIPlatform

// iOS popovers (ruling `UC-I`, spec §3.7; probes `swiftui-ios-list-popover.swift` `IOS-P1`..`P6`, `swiftui-ios-popover-compact.swift`
// `IOS-C1`..`C8`). On a touch window a `.popover` is MetalUI's own drawing of iOS's: at regular width a bubble with an arrow
// (radius 34, no padding, at least 68 square, shortened to the room beside its anchor); at compact width a page sheet from the
// top safe inset to the bottom of the window, which a downward drag closes. A desktop window reads none of this: the one
// environment lookup in `PopoverModifier.layOutPopover` answers `.desktop` and `PopoverLook.desktop` is the old constants.

/// A popover's look and room rules (ruling `UC-I`): the desktop's constants, or the iPad's.
struct PopoverLook: Equatable {
    /// The panel's corner radius.
    var radius: Float
    /// The padding round the content inside the panel.
    var padding: Float
    /// The least the panel is, per side; `0` for none.
    var minimum: Float
    /// The distance between the anchor and the panel: the arrow's height on touch.
    var gap: Float
    /// The distance the panel keeps from the window's edges (and, at the bottom, from the safe area).
    var margin: Float
    /// The arrow's height, `0` for none.
    var arrow: Float

    /// A desktop popover: radius 10, padded 12, 8 from the anchor and the edges, no arrow (`MN-M` item 5).
    static let desktop = PopoverLook(radius: PopoverChrome.cornerRadius, padding: PopoverChrome.padding, minimum: 0,
                                     gap: 8, margin: 8, arrow: 0)
    /// An iPad popover (`IOS-P1`..`P6`): radius 34, no padding, at least 68, the 13-point arrow touching the anchor, 8 points
    /// clear of the window's bottom (`IOS-P5`: 1172 in a 1180-tall window; the other edges' margin was not measured and is the same 8).
    static let touch = PopoverLook(radius: 34, padding: 0, minimum: 68, gap: 13, margin: 8, arrow: 13)

    /// Whether this is the iPad's.
    var isTouch: Bool { arrow > 0 }
}

/// The compact page sheet's constants (`IOS-C1`..`C8`) and the drag that closes it (MetalUI's choice, human check).
enum CompactSheetChrome {
    /// The two top corners' radius (`IOS-C7`, `C8`).
    static let cornerRadius: Float = 38
    /// How far a finger must pull the sheet down, as a fraction of its height, for letting go to close it.
    static let closeFraction: Float = 0.25
    /// How fast a finger must move down, in points a second, for letting go to close it whatever the distance.
    static let closeVelocity: Float = 800
    /// How long the sheet takes to spring back when a drag is let go short of closing, in seconds.
    static let springBack = 0.25
}

/// The sheet's offset while a finger drags it, in points, stamped into the root environment only while one does (so a window
/// with no drag reads an empty entry and a retained subtree is rebuilt only by a drag).
struct CompactSheetOffsetKey: EnvironmentKey { static let defaultValue: Float = 0 }

extension EnvironmentValues {
    /// How far a drag has pulled the compact sheet down; `0` with no drag.
    var compactSheetOffset: Float {
        get { self[CompactSheetOffsetKey.self] }
        set { self[CompactSheetOffsetKey.self] = newValue }
    }
}

// MARK: - The iPad bubble

/// The bubble's box (ruling `UC-I`): its content's size at the proposal, at least `minimum` each way, the content centred in it
/// (`IOS-P1`: a 39.5 by 20.5 text sits in the middle of the 68 by 68 panel).
struct TouchPopoverFrame: ProposalLayout {
    let minimum: Double

    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        guard let child = subviews.first else { return LayoutMeasurement(size: SizeD(width: minimum, height: minimum)) }
        let size = child.sizeThatFits(proposal).size
        // A fixed-size content is cut to the room it is offered (`IOS-P5`: 900 asked, 553.5 given): the panel takes the
        // proposal on an axis it was given one, whatever the content's own size.
        var width = max(size.width, minimum), height = max(size.height, minimum)
        if let offered = proposal.width { width = min(width, max(offered, minimum)) }
        if let offered = proposal.height { height = min(height, max(offered, minimum)) }
        return LayoutMeasurement(size: SizeD(width: width, height: height))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        child.place(at: Point(x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2), anchor: .center,
                    proposal: ProposedSize(width: bounds.width, height: bounds.height))
    }
}

extension PopoverPlacement {
    /// The panel's origin and size on a touch window (`IOS-P1`..`P5`): on `edge`'s side of the anchor with room for the arrow
    /// between them, centred along the other axis and kept `margin` from the window (at the bottom, from the safe area too);
    /// flipped to the other side when it does not fit on its own and does there; and when it fits on neither, put on the side
    /// with more room and shortened to it, never over the anchor.
    static func touchPlacement(anchor: Bounds<Pixels>, size: Size<Pixels>, edge: Edge, window: Size<Pixels>,
                               look: PopoverLook, bottomInset: Float) -> (origin: Point<Pixels>, size: Size<Pixels>) {
        let minX = anchor.origin.x.value, minY = anchor.origin.y.value
        let maxX = minX + anchor.size.width.value, maxY = minY + anchor.size.height.value
        var w = size.width.value, h = size.height.value
        let W = window.width.value, H = window.height.value
        let margin = look.margin, gap = look.gap
        let bottomLimit = H - max(margin, bottomInset)
        var x = minX + (anchor.size.width.value - w) / 2
        var y = minY + (anchor.size.height.value - h) / 2
        switch edge {
        case .top, .bottom:
            let roomAbove = minY - gap - margin, roomBelow = bottomLimit - (maxY + gap)
            let preferAbove = edge == .top
            var above = preferAbove
            if preferAbove ? (roomAbove < h && roomBelow >= h) : (roomBelow < h && roomAbove >= h) { above = !above }
            else if roomAbove < h && roomBelow < h { above = roomAbove > roomBelow }
            let room = max(above ? roomAbove : roomBelow, look.minimum)
            h = min(h, room)
            y = above ? minY - gap - h : maxY + gap
        case .leading, .trailing:
            let roomLeft = minX - gap - margin, roomRight = W - margin - (maxX + gap)
            let preferLeft = edge == .leading
            var left = preferLeft
            if preferLeft ? (roomLeft < w && roomRight >= w) : (roomRight < w && roomLeft >= w) { left = !left }
            else if roomLeft < w && roomRight < w { left = roomLeft > roomRight }
            let room = max(left ? roomLeft : roomRight, look.minimum)
            w = min(w, room)
            x = left ? minX - gap - w : maxX + gap
        }
        x = max(margin, min(x, W - margin - w))
        y = max(margin, min(y, bottomLimit - h))
        return (Point(x: Pixels(x), y: Pixels(y)), Size(width: Pixels(w), height: Pixels(h)))
    }
}

extension AnchoredPresentation {
    /// The arrow of an iPad bubble (`IOS-P1`..`P6`): a triangle `look.arrow` tall and twice as wide, on the panel's edge facing
    /// the anchor, its tip on the anchor's edge at the anchor's centre, kept clear of the panel's corners: its two base points
    /// (a point inside the panel) and its tip. `nil` when the panel is on no side of the anchor (a degenerate clamp).
    static func arrowPoints(panel: Bounds<Pixels>, anchor: Bounds<Pixels>,
                            look: PopoverLook) -> (base0: Point<Pixels>, base1: Point<Pixels>, tip: Point<Pixels>)? {
        let height = look.arrow
        let tolerance: Float = 0.5
        let pMinX = panel.origin.x.value, pMinY = panel.origin.y.value
        let pMaxX = pMinX + panel.size.width.value, pMaxY = pMinY + panel.size.height.value
        let aMinX = anchor.origin.x.value, aMinY = anchor.origin.y.value
        let aMaxX = aMinX + anchor.size.width.value, aMaxY = aMinY + anchor.size.height.value
        let half = height   // the base is twice the height
        let inset = look.radius   // the tip stays where the straight edge begins, so it can reach an anchor near a corner
        let points: (base0: Point<Pixels>, base1: Point<Pixels>, tip: Point<Pixels>)
        func along(_ centre: Float, _ low: Float, _ high: Float) -> Float {
            low + inset > high - inset ? (low + high) / 2 : min(max(centre, low + inset), high - inset)
        }
        if pMaxY <= aMinY + tolerance {          // the panel above: the arrow points down from its bottom edge
            let t = along((aMinX + aMaxX) / 2, pMinX, pMaxX)
            points = (Point(x: Pixels(t - half), y: Pixels(pMaxY - 1)), Point(x: Pixels(t + half), y: Pixels(pMaxY - 1)),
                      Point(x: Pixels(t), y: Pixels(pMaxY + height)))
        } else if pMinY >= aMaxY - tolerance {   // below: it points up from the top edge
            let t = along((aMinX + aMaxX) / 2, pMinX, pMaxX)
            points = (Point(x: Pixels(t - half), y: Pixels(pMinY + 1)), Point(x: Pixels(t + half), y: Pixels(pMinY + 1)),
                      Point(x: Pixels(t), y: Pixels(pMinY - height)))
        } else if pMaxX <= aMinX + tolerance {   // left of the anchor: it points right from the right edge
            let t = along((aMinY + aMaxY) / 2, pMinY, pMaxY)
            points = (Point(x: Pixels(pMaxX - 1), y: Pixels(t - half)), Point(x: Pixels(pMaxX - 1), y: Pixels(t + half)),
                      Point(x: Pixels(pMaxX + height), y: Pixels(t)))
        } else if pMinX >= aMaxX - tolerance {   // right of it: it points left from the left edge
            let t = along((aMinY + aMaxY) / 2, pMinY, pMaxY)
            points = (Point(x: Pixels(pMinX + 1), y: Pixels(t - half)), Point(x: Pixels(pMinX + 1), y: Pixels(t + half)),
                      Point(x: Pixels(pMinX - height), y: Pixels(t)))
        } else {
            return nil
        }
        return points
    }

    /// The arrow's bounding rectangle: what a press on it belongs to (the popover's, not the window beneath).
    static func arrowBounds(panel: Bounds<Pixels>, anchor: Bounds<Pixels>, look: PopoverLook) -> Bounds<Pixels>? {
        guard let p = arrowPoints(panel: panel, anchor: anchor, look: look) else { return nil }
        let xs = [p.base0.x.value, p.base1.x.value, p.tip.x.value], ys = [p.base0.y.value, p.base1.y.value, p.tip.y.value]
        let minX = xs.min() ?? 0, minY = ys.min() ?? 0
        return Bounds(origin: Point(x: Pixels(minX), y: Pixels(minY)),
                      size: Size(width: Pixels((xs.max() ?? 0) - minX), height: Pixels((ys.max() ?? 0) - minY)))
    }

    /// The arrow as a path: a rounded tip, the two sides stopping short of it and a quadratic curve through the tip joining them.
    static func arrowPath(panel: Bounds<Pixels>, anchor: Bounds<Pixels>, look: PopoverLook) -> Path? {
        guard let points = arrowPoints(panel: panel, anchor: anchor, look: look) else { return nil }
        func toward(_ from: Point<Pixels>, _ to: Point<Pixels>, _ fraction: Float) -> Point<Pixels> {
            Point(x: Pixels(from.x.value + (to.x.value - from.x.value) * fraction),
                  y: Pixels(from.y.value + (to.y.value - from.y.value) * fraction))
        }
        let round: Float = 0.2
        var path = Path()
        path.move(to: points.base0)
        path.addLine(to: toward(points.tip, points.base0, round))
        path.addQuadCurve(to: toward(points.tip, points.base1, round), control: points.tip)
        path.addLine(to: points.base1)
        path.closeSubpath()
        return path
    }
}

// MARK: - The compact page sheet

/// The compact sheet's box (ruling `UC-I`): exactly the size it is proposed (the window's width, from the top safe inset to
/// the window's bottom), its content measured at the full width and no height and centred in the box's safe region, at its own
/// size, neither shortened nor clipped by the box (`IOS-C1`: a 120 by 60 content at (141, 421) in a 402 by 812 sheet whose
/// safe bottom inset is 34).
struct CompactSheetFrame: ProposalLayout {
    /// The window's bottom safe inset: the safe region ends this far above the sheet's bottom.
    let bottomInset: Double

    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        LayoutMeasurement(size: SizeD(width: proposal.width ?? 0, height: proposal.height ?? 0))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        let measured = child.sizeThatFits(ProposedSize(width: bounds.width, height: nil)).size
        child.place(at: Point(x: bounds.x + bounds.width / 2, y: bounds.y + (bounds.height - bottomInset) / 2), anchor: .center,
                    proposal: ProposedSize(width: measured.width, height: measured.height))
    }
}

/// Where the compact sheet goes: at the window's left edge, `top` points down (plus the drag's offset), as wide as the window
/// and as tall as what is left under `top`.
struct CompactSheetPlacement: ProposalLayout {
    let window: Size<Pixels>
    let top: Double
    let drag: Double

    func sizeThatFits(proposal: ProposedSize, subviews: MeasurementSubviews) -> LayoutMeasurement {
        LayoutMeasurement(size: SizeD(width: Double(window.width.value), height: Double(window.height.value)))
    }

    func placeSubviews(in bounds: LayoutRect, proposal: ProposedSize, subviews: PlacementSubviews) {
        guard let child = subviews.first else { return }
        let height = max(0, Double(window.height.value) - top)
        child.place(at: Point(x: bounds.x, y: bounds.y + top + drag), anchor: .topLeading,
                    proposal: ProposedSize(width: Double(window.width.value), height: height))
    }
}

extension AnchoredPresentation {
    /// The compact sheet's top corners (`IOS-C7`): rounded, the bottom square.
    static var compactSheetRadii: Corners<Pixels> {
        Corners(topLeft: Pixels(CompactSheetChrome.cornerRadius), topRight: Pixels(CompactSheetChrome.cornerRadius),
                bottomRight: Pixels(0), bottomLeft: Pixels(0))
    }
}

// MARK: - The drag that closes it

/// A finger pulling the compact sheet down, or the sheet springing back after one (ruling `UC-I`; the numbers are MetalUI's
/// choice, human check): held by `Window.compactSheetDrag` while it lasts.
struct CompactSheetDrag {
    /// The touch dragging it; `nil` once let go.
    var touchID: Int?
    /// Where the finger was, vertically, when the drag began: the sheet follows from there, so it does not jump.
    var startY: Float
    /// How far the sheet is pulled down.
    var offset: Float
    /// The sheet's height, for the close fraction.
    var height: Float
    /// The finger's last two vertical samples, for its velocity.
    var lastY: Float
    var lastTime: Double
    /// The finger's downward speed at the last move, points a second.
    var velocity: Float = 0
    /// The spring back after a release short of closing: when it began and from where.
    var release: (start: Double, from: Float)?

    /// Whether the clock must tick: only while it springs back.
    var needsTicks: Bool { release != nil }
}

extension Window {
    /// The compact sheet a drag at `point` would pull: the topmost open presentation, when it is a compact sheet and holds the
    /// point.
    private func compactSheet(at point: Point<Pixels>) -> OpenPopover? {
        guard let top = lastOpenPopovers.last, top.isCompactSheet, top.bounds.contains(point) else { return nil }
        return top
    }

    /// A touch that has just crossed the slop begins the sheet's drag when it started on a compact sheet, moves downward more
    /// than sideways, and nothing in the content takes it: no scroller (`beginTouchScroll` has been asked first and said no),
    /// no slider track, no drag gesture on the target's chain. The press it was is cancelled. Answers whether it began.
    func beginCompactSheetDrag(_ session: TouchSession, at time: Double) -> Bool {
        guard !lastOpenPopovers.isEmpty, let sheet = compactSheet(at: session.delivered(session.downPosition)) else { return false }
        guard !session.blocksScroll else { return false }
        let dx = session.position.x.value - session.downPosition.x.value
        let dy = session.position.y.value - session.downPosition.y.value
        guard dy > 0, dy >= abs(dx) else { return false }
        if let target = session.targetID,
           dragMinimum(onChainOf: target, layer: session.targetLayer, at: session.delivered(session.downPosition)) != nil {
            return false   // a `DragGesture` of the content's takes it
        }
        cancelPress()
        session.state = .spent
        session.longPressArmed = false
        compactSheetDrag = CompactSheetDrag(touchID: session.id, startY: session.position.y.value, offset: 0,
                                            height: sheet.bounds.size.height.value, lastY: session.position.y.value,
                                            lastTime: time)
        setNeedsRedraw()
        return true
    }

    /// Whether the touch `id` is the one dragging the sheet.
    func isDraggingCompactSheet(_ id: Int) -> Bool { compactSheetDrag?.touchID == id }

    /// The finger moved: the sheet follows it, never above its place.
    func moveCompactSheetDrag(to point: Point<Pixels>, at time: Double) {
        guard var drag = compactSheetDrag, drag.touchID != nil else { return }
        let y = point.y.value
        drag.offset = max(0, y - drag.startY)
        let elapsed = Float(time - drag.lastTime)
        if elapsed > 0.001 { drag.velocity = (y - drag.lastY) / elapsed }
        drag.lastY = y
        drag.lastTime = time
        compactSheetDrag = drag
        setNeedsRedraw()
    }

    /// The finger lifted (or the system took it): the sheet closes when pulled past a quarter of its height or moving down
    /// fast, else it springs back. A cancelled touch only springs back.
    func releaseCompactSheetDrag(at time: Double, cancelled: Bool = false) {
        guard var drag = compactSheetDrag, drag.touchID != nil else { return }
        drag.touchID = nil
        let closes = !cancelled && (drag.offset > drag.height * CompactSheetChrome.closeFraction
                                    || drag.velocity > CompactSheetChrome.closeVelocity)
        if closes, let sheet = lastOpenPopovers.last, sheet.isCompactSheet {
            compactSheetDrag = nil
            sheet.dismiss()
        } else if drag.offset > 0 {
            drag.release = (time, drag.offset)
            compactSheetDrag = drag
        } else {
            compactSheetDrag = nil
        }
        setNeedsRedraw()
    }

    /// The display link's turn: the sheet eases back to its place.
    func advanceCompactSheetDrag(to time: Double) {
        guard var drag = compactSheetDrag, let release = drag.release else { return }
        let progress = Float(min(1, max(0, (time - release.start) / CompactSheetChrome.springBack)))
        let eased = 1 - (1 - progress) * (1 - progress) * (1 - progress)
        if progress >= 1 {
            compactSheetDrag = nil
        } else {
            drag.offset = release.from * (1 - eased)
            compactSheetDrag = drag
        }
        setNeedsRedraw()
    }
}
