import MetalUICore
import MetalUILayout

// Lazy containers, the shared core (item L1, rulings `LZ-C`, `LZ-E`, `LZ-G`, `LZ-O`; spec 3.2).
//
// **Lines.** A lazy stack's line is one unit; a lazy grid's line is a row (lane 2). The planner
// mirrors `List.variableWindow`, `rebuildKeepingAnchor` and `prepaintVariableRows` step for step
// (`VL-E` to `VL-H`, `VL-O`, `VL-P`) over the SAME `RowExtentIndex` (a class, unchanged; the id of
// a line is its first unit's key) and does not edit `List.swift` (`LZ-C`: List windowing, `TB-AH`
// and the `VL-` pins must not move in this item). Two copies of the anchor arithmetic is the
// named cost; a fix to one must be made in the other. `LZ-AB` (a container inside a lazy unit windows against the viewport,
// not against its own top) is made here only: `List.variableWindow` and `prepaintVariableRows` still clamp as before (carried).

/// The window's constants.
enum LazyWindow {
    /// `List.overscan`'s value: lines realised beyond the viewport on each side (divergence 637).
    static let overscan = 2
    /// Lines a cold frame (a scroller whose viewport is not yet known) realises (`LZ-E`).
    static let coldLines = 32
}

/// What a frame's lazy containers did (`LZ-I`): counted per build, never timed.
/// A build's `CodeView` work (`CV-Q`), counted so the pins state work and never a clock.
struct CodeWork: Equatable {
    /// Lines shaped: a cache miss in both frames of the line-layout cache.
    var linesShaped = 0
    /// Rows painted: those intersecting the viewport.
    var linesPainted = 0
    /// Glyph sprites emitted for the rows' text.
    var glyphsEmitted = 0
    /// Highlight runs the line styling visited.
    var highlightRunsVisited = 0
    /// Find matches the paint looked at: those in the shown rows, never all of them (`CV-AE`).
    var findMatchesVisited = 0
    /// Selections the paint looked at: those touching the shown rows plus a binary search's probes, never all of them (`CV-BG`).
    var selectionsVisited = 0
}

/// What a build's tables did (`TBL-M`): counted per build, never timed. All 0 in a window with no table.
struct TableWork: Equatable {
    /// Rows realised.
    var rowsRealized = 0
    /// Body cells realised, frozen ones included, header cells excluded.
    var cellsRealized = 0
    /// Column specs resolved (one per column per build).
    var columnsResolved = 0
    /// Calls the table made to `data[i]`.
    var dataReads = 0
    /// Builds that planned cold (the viewport not yet known).
    var coldFrames = 0
}

struct LazyWork: Equatable {
    /// Units realised.
    var unitsRealized = 0
    /// Lines realised (a stack's units, a grid's rows).
    var linesRealized = 0
    /// Containers that realised everything: no scroller, the other axis, a `Deferred`, an eager member.
    var unbounded = 0
    /// `OutlineGroup`'s `children` key path reads (`OG-K`): the rows' own at a rebuild, an expanded group's and a window row's
    /// at a validation. Never a collapsed group's contents.
    var childrenReads = 0
    /// Outline indexes rebuilt (`OG-K`): once on the frame after an expansion changes or a validation fails, never on a scroll.
    var indexRebuilds = 0
    /// Outline index validations (`OG-K`): the root, each expanded group and each row of the last window.
    var indexValidations = 0
    /// A content list's flatten (`OG-O`): row bodies, `ForEach` closures and group contents the walk evaluated.
    var contentEvaluations = 0
    /// Walks run (a cache miss, or a list the cache refuses) and walks a cache stood in for.
    var contentRebuilds = 0
    var contentHits = 0
    /// `ForEach` closures called at the top level to compare the list's own content with the cache's.
    var contentChecks = 0
}

/// A lazy container's origin within its scroller's content, in points along the scrolling axis,
/// last frame's measurement, stored at the container's own id (`DD-F` item 1's twin: a separate
/// type so `ListOrigin` does not move).
struct LazyOrigin: @unchecked Sendable {
    var offset: Double = 0
    /// The container's extent across the scrolling axis last frame (lane 2's column count input).
    var crossExtent: Double = 0
    /// The `RowExtentIndex<AnyHashable>`, held as `AnyObject` because this type is not generic.
    var extents: AnyObject?

    /// Whether two entries are the same value (`RW-I`): offsets by value, the index by identity.
    static func sameEntry(_ a: LazyOrigin, _ b: LazyOrigin) -> Bool {
        a.offset == b.offset && a.crossExtent == b.crossExtent && a.extents === b.extents
    }
}

/// How a container's window was decided.
enum LazyPlanMode {
    /// A scroller on the container's axis with a known viewport: viewport plus overscan.
    case bounded
    /// A scroller on the container's axis whose viewport is not yet known: the first `coldLines`.
    case cold
    /// No scroller, the other axis, a `Deferred`: every line.
    case unbounded
}

/// `scrollTo`'s refinement key, carried to the next frame by the container that resolved a request
/// against an estimate (`VL-P`'s `ListLeadReveal`, for a lazy container).
struct LazyReveal: Hashable {
    let container: GlobalElementID
    let key: AnyHashable
}

/// A window decision.
struct LazyLinePlan {
    var mode: LazyPlanMode
    /// The lines to realise.
    var window: Range<Int>
    /// The line the window is anchored to and its offset from the content's top, as the index stood.
    var anchorLine: Int
    var anchorOffset: Double
    /// The extent after the window (lines not realised), `VL-` `trailingExtent`.
    var trailing: Double
    /// The index (stored, or fresh for prepaint to store); `nil` when unbounded with none.
    var index: RowExtentIndex<AnyHashable>?
    /// The anchor `(line, y)` prepaint corrects against; `nil` when unbounded or empty.
    var anchor: (index: Int, y: Double)?
    /// Whether the container sits inside a lazy unit (`LZ-AB`).
    var nested = false
    /// What this container tells the containers inside its units (`ScrollNest.value`): the viewport's top in the scroller's content,
    /// or, for an end-pinned scroller, the gap past the container's own end (the engine adds each unit's own gap after it).
    var nestValue = 0.0
    /// Whether the scroller is end-pinned, so each unit's `ScrollNest.value` is the gap after the unit (`nestValue` plus the units after it).
    var endPinned = false
}

@MainActor
enum LazyLinePlanner {
    /// `variableWindow` over lines (spec 3.2).
    ///
    /// **Unbounded**: every line, no anchor; a stored index whose count differs is rebuilt by key
    /// first so prepaint's records land at the right indices. **Cold**: the first `coldLines`, from
    /// a fresh or stored index so the extent after them is known. **Bounded**: the anchor is the
    /// line holding `top` (the scroller's offset minus the container's origin, clamped), the window
    /// anchor - overscan ..< the line holding the viewport's bottom + 1 + overscan; a data change
    /// rebuilds the index by key (once, the window recomputed) and the anchor follows its key,
    /// placed at its OLD offset (`VL-G` item 3, `VL-O`).
    static func plan(lineCount count: Int, key: (Int) -> AnyHashable, stored: LazyOrigin?, origin: Double,
                     context: ScrollContext?, axis: ScrollAxis, stateTable: StateTable) -> LazyLinePlan {
        let storedIndex = stored?.extents as? RowExtentIndex<AnyHashable>
        if let storedIndex { stateTable.restorable(storedIndex) }   // `RK-AJ`: this plan may rebuild it, and an attempt may be abandoned
        guard let context = context?.along(axis) else {   // `XS-H`: a two-axis scroller's horizontal slot for a horizontal container
            if let storedIndex, storedIndex.count != count { storedIndex.rebuild(ids: (0..<count).lazy.map(key)) }
            return LazyLinePlan(mode: .unbounded, window: 0..<count, anchorLine: 0, anchorOffset: 0,
                                trailing: 0, index: storedIndex, anchor: nil)
        }
        let nest = context.nest   // `LZ-AB`: set while an enclosing lazy container builds the unit this one is in
        let nested = nest != nil
        let index = storedIndex ?? RowExtentIndex(count: count, declaredEstimate: nil)
        // `LZ-AB`: a nested container realizes nothing before its place is known: on a cold frame (the viewport is known at prepaint)
        // and on its first build (no stored origin, which prepaint writes). Both ask for the next frame, which windows it exactly.
        // The enclosing container's own estimates are not good enough to window by: they put the first lines of a grid in the last
        // row of an end-pinned transcript on the screen for a frame.
        if nested && (context.viewportExtent <= 0 || stored == nil) {
            if index.count != count { index.rebuild(ids: (0..<count).lazy.map(key)) }
            return LazyLinePlan(mode: .cold, window: 0..<0, anchorLine: 0, anchorOffset: 0,
                                trailing: index.totalExtent, index: index, anchor: nil, nested: true)
        }
        guard context.viewportExtent > 0 else {
            if index.count != count { index.rebuild(ids: (0..<count).lazy.map(key)) }
            // `DSA-C`: a scroller that will pin to its end realises the LAST lines of its first frame.
            let first = context.followsEnd ? Swift.max(0, count - LazyWindow.coldLines) : 0
            let window = first..<Swift.min(first + LazyWindow.coldLines, count)
            let firstOffset = index.offset(of: first)
            return LazyLinePlan(mode: .cold, window: window, anchorLine: first, anchorOffset: firstOffset,
                                trailing: index.totalExtent - index.offset(of: window.upperBound), index: index,
                                anchor: count > 0 ? (first, firstOffset) : nil)
        }
        let viewport = context.viewportExtent
        var total = index.totalExtent
        // A nested container windows against the viewport's real top (`LZ-AB`); the end-pinned "past every extent" stands for a
        // container that is the scroller's content.
        let rawTop: Double
        let nestValue: Double
        if let nest {
            // The viewport's bottom is `value` past this container's end when end-pinned, else its top is `value` in the content.
            rawTop = context.followsEnd ? total + nest.value - viewport : nest.value - origin
            nestValue = nest.value
        } else {
            rawTop = context.windowOffset - origin
            nestValue = context.followsEnd ? 0 : context.offset
        }
        // `LZ-AB`: a container with a stored origin wholly outside the viewport (and its overscan) realizes no line.
        if stored != nil && (nested || !context.followsEnd),
           let side = outside(rawTop: rawTop, total: total, viewport: viewport, count: count) {
            if index.count != count { index.rebuild(ids: (0..<count).lazy.map(key)) }
            total = index.totalExtent
            let at = side == .below ? 0 : count
            let atOffset = index.offset(of: at)
            return LazyLinePlan(mode: .bounded, window: at..<at, anchorLine: at, anchorOffset: atOffset,
                                trailing: total - atOffset, index: index, anchor: nil,   // nothing here is the viewport's top line
                                nested: nested, nestValue: nestValue, endPinned: context.followsEnd)
        }
        // `LZ-AB`: a nested container none of whose lines has been measured has only the fallback estimate to window by, and it is
        // smaller than a real line (24 against a grid's 40: a 192-point grid held a 200-point viewport whole). It realizes the
        // one line the viewport's bottom edge falls in, measures it, and the next frame windows by the real mean.
        if nested && count > 0 && index.count == count && index.measuredRowCount == 0 {
            let probe = Swift.min(count - 1, index.index(containing: Swift.min(Swift.max(0, rawTop + viewport), total)))
            let probeOffset = index.offset(of: probe)
            return LazyLinePlan(mode: .bounded, window: probe..<(probe + 1), anchorLine: probe, anchorOffset: probeOffset,
                                trailing: total - index.offset(of: probe + 1), index: index, anchor: nil,
                                nested: true, nestValue: nestValue, endPinned: context.followsEnd)
        }
        let (top, lead) = windowTop(rawTop: rawTop, total: total, viewport: viewport, nested: nested)
        var anchorIndex = index.index(containing: top)
        let anchorY = index.offset(of: anchorIndex)
        // After a rebuild the anchor sits at `anchorY` while the index puts it at
        // `offset(of: anchorIndex)`; the window is found `shift` further on.
        var shift = 0.0
        var rebuilt = false
        func rebuild() {
            anchorIndex = rebuildKeepingAnchor(index, oldAnchor: anchorIndex, count: count, key: key)
            shift = index.offset(of: anchorIndex) - anchorY
            total = index.totalExtent
            rebuilt = true
        }
        func window() -> Range<Int> {
            let first = Swift.min(Swift.max(0, anchorIndex - LazyWindow.overscan), count)
            let last = Swift.min(Swift.max(first, index.index(containing: top + shift + viewport + lead) + 1
                                           + LazyWindow.overscan), count)
            return first..<last
        }
        if index.count != count { rebuild() }
        var built = window()
        if !rebuilt && realisedKeysDiffer(index, in: built, key: key) {
            rebuild()
            built = window()
        }
        let trailing = total - index.offset(of: built.upperBound)
        // `LZ-AB`: a nested container's anchor corrects the scroller only while the viewport's top is inside it. The line it
        // clamped to otherwise (the end of a container above, the start of one below) is not what the user is looking at,
        // and the enclosing container's own anchor already answers for this unit's extent changing.
        let holdsTop = !nested || (rawTop >= 0 && rawTop <= total)
        return LazyLinePlan(mode: .bounded, window: built, anchorLine: anchorIndex, anchorOffset: anchorY,
                            trailing: trailing, index: index, anchor: count > 0 && holdsTop ? (anchorIndex, anchorY) : nil,
                            nested: nested, nestValue: nestValue, endPinned: context.followsEnd)
    }

    /// Which side of the viewport a container lies wholly on.
    enum Side { case below, above }

    /// `LZ-AB`: whether a container whose top is at `-rawTop` from the viewport's (`rawTop` is the viewport's top in the container's
    /// own coordinates) lies wholly beyond the viewport and the container's own overscan in points (its lines' mean extent times
    /// `overscan`). `.below` is a container wholly under the viewport, `.above` wholly over it.
    static func outside(rawTop: Double, total: Double, viewport: Double, count: Int) -> Side? {
        let margin = Double(LazyWindow.overscan) * total / Double(Swift.max(1, count))
        if rawTop + viewport < -margin { return .below }
        if rawTop > total + margin { return .above }
        return nil
    }

    /// The window's top, and for a nested container how far its bottom sits from `top + viewport` (`LZ-AB`: a container the viewport
    /// only reaches into is windowed to that overlap, not to a whole viewport from its own top). A container that is the scroller's
    /// content clamps the top into its own extent as `List` does and has no lead, exactly as before.
    static func windowTop(rawTop: Double, total: Double, viewport: Double, nested: Bool) -> (top: Double, lead: Double) {
        if nested {
            let top = Swift.min(Swift.max(0, rawTop), total)
            let bottom = Swift.min(Swift.max(0, rawTop + viewport), total)
            return (top, bottom - top - viewport)
        }
        return (Swift.min(Swift.max(0, rawTop), Swift.max(0, total - viewport)), 0)
    }

    /// Whether a line about to be realised carries a key other than the one recorded at its index
    /// (`VL-E` item 3's second detection), `O(window)`.
    private static func realisedKeysDiffer(_ index: RowExtentIndex<AnyHashable>, in window: Range<Int>,
                                           key: (Int) -> AnyHashable) -> Bool {
        for position in window {
            if let recorded = index.id(at: position), recorded != key(position) { return true }
        }
        return false
    }

    /// Rebuilds `index` for the current keys and returns where the anchor went (`VL-G` item 3,
    /// `VL-O` item 1): the old anchor's key at its new index; if gone, the first key recorded after
    /// the old anchor that is still present, else the last one before it that is, else
    /// `min(oldAnchor, count - 1)`. `O(n)`, as the rebuild is.
    private static func rebuildKeepingAnchor(_ index: RowExtentIndex<AnyHashable>, oldAnchor: Int, count: Int,
                                             key: (Int) -> AnyHashable) -> Int {
        let oldIDs = (0..<index.count).map { index.id(at: $0) }
        let lookup = index.rebuild(ids: (0..<count).lazy.map(key))
        func present(_ position: Int) -> Int? {
            guard let id = oldIDs[position] else { return nil }
            return lookup[id]
        }
        if oldIDs.indices.contains(oldAnchor), let found = present(oldAnchor) { return found }
        if oldAnchor + 1 < oldIDs.count {
            for position in (oldAnchor + 1)..<oldIDs.count {
                if let found = present(position) { return found }
            }
        }
        var position = Swift.min(oldAnchor - 1, oldIDs.count - 1)
        while position >= 0 {
            if let found = present(position) { return found }
            position -= 1
        }
        return Swift.max(0, Swift.min(oldAnchor, index.count - 1))
    }

    /// `prepaintVariableRows` over lines (spec 3.2, in this order): inside a scroller on the
    /// container's axis, store the origin and the index (created now if the entry holds none, only
    /// here, through `withState`, never `write`: no `isDirty`), forget every extent when the cross
    /// extent changed, record each realised line's extent under its key; then the anchor
    /// correction (`VL-G` item 2); then staleness (one more frame when the window the updated
    /// index gives is not contained in the built one). Returns the index and the adjustment for
    /// `scrollTo`'s resolution.
    static func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, axis: ScrollAxis, lineCount count: Int,
                         made: RowExtentIndex<AnyHashable>?, key: (Int) -> AnyHashable,
                         realised: [(line: Int, extent: Double)], builtWindow: Range<Int>, builtCold: Bool,
                         anchor: (index: Int, y: Double)?, nested: Bool = false, pass: PrepaintPass)
        -> (index: RowExtentIndex<AnyHashable>?, adjustment: Double) {
        guard let scroller = pass.frame.activeScrollerFrame?.along(axis) else { return (nil, 0) }   // `XS-H`
        let vertical = axis == .vertical
        let origin = scroller.logicalStart(of: bounds)   // `LD-E`: from the leading edge
        let cross = Double(vertical ? bounds.size.width.value : bounds.size.height.value)
        var held: RowExtentIndex<AnyHashable>?
        pass.withState(id, initial: LazyOrigin(), unchanged: LazyOrigin.sameEntry) { entry in   // `RW-I`
            entry.offset = origin
            entry.crossExtent = cross
            if let existing = entry.extents as? RowExtentIndex<AnyHashable> {
                held = existing
            } else {
                let fresh = made ?? RowExtentIndex(count: count, declaredEstimate: nil)
                entry.extents = fresh
                held = fresh
            }
        }
        guard let extents = held else { return (nil, 0) }
        pass.frame.stateTable.restorable(extents)   // `RK-AJ`: the records below mutate it in place
        if extents.count != count { extents.rebuild(ids: (0..<count).lazy.map(key)) }
        if extents.width != cross { extents.forgetMeasurements(width: cross) }
        for line in realised { extents.record(line.extent, at: line.line, id: key(line.line)) }
        var adjustment = 0.0
        if let anchor {
            adjustment = extents.offset(of: anchor.index) - anchor.y
            pass.frame.noteScrollAnchorAdjustment(scroller: scroller.scrollerID, delta: adjustment, cross: scroller.isCross)
        }
        let fresh: Range<Int>
        if scroller.viewportExtent > 0 {
            let viewport = scroller.viewportExtent
            let rawTop = scroller.offset + adjustment - origin
            if let _ = outside(rawTop: rawTop, total: extents.totalExtent, viewport: viewport, count: count) {
                fresh = 0..<0   // `LZ-AB`: nothing of this container is near the viewport, as `plan` found for the build
            } else {
                let (top, lead) = windowTop(rawTop: rawTop, total: extents.totalExtent, viewport: viewport, nested: nested)
                let first = Swift.min(Swift.max(0, extents.index(containing: top) - LazyWindow.overscan), count)
                let last = Swift.min(Swift.max(first, extents.index(containing: top + viewport + lead) + 1
                                               + LazyWindow.overscan), count)
                fresh = first..<last
            }
        } else {
            fresh = nested ? 0..<0 : 0..<Swift.min(LazyWindow.coldLines, count)
        }
        let contained = fresh.isEmpty
            || (builtWindow.lowerBound <= fresh.lowerBound && fresh.upperBound <= builtWindow.upperBound)
        // A cold slice was a guess made before the viewport was known (`LZ-E`): once it is known, the next
        // frame realises exactly the window, so a settled container holds O(viewport) lines, not 32.
        if !contained || (builtCold && scroller.viewportExtent > 0) { pass.frame.requestAnotherFrame() }
        return (extents, adjustment)
    }

    /// `resolveVariableScrollRequests` over lines (`LZ-O`, `VL-H`, `VL-P`): a pending request whose
    /// key is a `ForEach` unit's id targets that unit's line at `offset(of:)` with the index's extent,
    /// in THIS frame's coordinates (`- adjustment`); when the line was unmeasured and the request is
    /// not already a refinement, a refinement for the same line, scope and anchor is carried into
    /// the next frame, so a target lands in at most two resolutions. Walks every unit's id, but only
    /// while a request is pending.
    static func resolveScrollRequests(_ id: GlobalElementID, bounds: Bounds<Pixels>, axis: ScrollAxis,
                                      unitCount: Int, line: (Int) -> Int, rawID: (Int) -> AnyHashable,
                                      index: RowExtentIndex<AnyHashable>?, adjustment: Double,
                                      realisedBounds: (Int) -> Bounds<Pixels>?, pass: PrepaintPass) {
        let pending = pass.frame.unresolvedScrollRequestsWithScope(enclosing: id)
        guard !pending.isEmpty else { return }
        typealias Match = (index: Int, refined: Bool, scope: GlobalElementID, anchor: UnitPoint?)
        let reveals = pending.compactMap { request -> (key: AnyHashable, match: Match)? in
            guard let reveal = request.key.base as? LazyReveal, reveal.container == id else { return nil }
            return (reveal.key, (request.index, true, request.scope, request.anchor))
        }
        let vertical = axis == .vertical
        for unit in 0..<unitCount {
            let key = rawID(unit)
            if key.base is LazyStaticUnitID { continue }   // a static unit is a target only while realised
            let matching: [Match] = pending.filter { $0.key == key }.map { ($0.index, false, $0.scope, $0.anchor) }
                + reveals.filter { $0.key == key }.map(\.match)
            for request in matching where !pass.frame.isScrollRequestResolved(request.index) {
                let target: Bounds<Pixels>
                let position = line(unit)
                if let index {
                    let logical = index.offset(of: position) - adjustment
                    let lineExtent = index.extent(at: position)
                    // `LD-E`: a right-to-left horizontal container counts its lines from its right edge.
                    let mirrored = !vertical && (pass.frame.activeScrollerFrame?.along(axis)?.mirrored ?? false)
                    let along = vertical ? Double(bounds.origin.y.value) + logical
                        : mirrored ? Double(bounds.origin.x.value + bounds.size.width.value) - logical - lineExtent
                        : Double(bounds.origin.x.value) + logical
                    let extent = Pixels(Float(lineExtent))
                    target = vertical
                        ? Bounds(origin: Point(x: bounds.origin.x, y: Pixels(Float(along))),
                                 size: Size(width: bounds.size.width, height: extent))
                        : Bounds(origin: Point(x: Pixels(Float(along)), y: bounds.origin.y),
                                 size: Size(width: extent, height: bounds.size.height))
                    if !request.refined && !index.isMeasured(position) {
                        pass.frame.scrollRequestQueue.carry(
                            ScrollRequest(scope: request.scope,
                                          key: AnyHashable(LazyReveal(container: id, key: key)),
                                          anchor: request.anchor,
                                          animation: pass.frame.scrollRequestAnimation(request.index)))
                    }
                } else if let realised = realisedBounds(unit) {
                    target = realised
                } else {
                    target = Bounds(origin: bounds.origin,
                                    size: vertical ? Size(width: bounds.size.width, height: Pixels(0))
                                                   : Size(width: Pixels(0), height: bounds.size.height))
                }
                pass.frame.resolveScrollRequest(request.index, target: target)
            }
        }
    }
}
