import MetalUICore
import MetalUILayout

// `scrollPosition(id:anchor:)` and `scrollTargetLayout()` (item R3-4, rulings `SP-A`...`SP-E`; probe
// `docs/probes/swiftui-scroll-position.swift`).
//
// **Reading.** Content marked by `scrollTargetLayout()` inside a scroller that carries a position binding notes
// its targets during layout (a `ForEach` element, a lazy stack's `ForEach` unit); each target reports its extent
// along the scroller's axis from PREPAINT (`Frame.noteScrollTarget`), and the scroller stores the list in the
// window's `ScrollPositionRegistry`. The binding follows the offset the scroller COMMITTED (`SP-P`): prepaint
// hands the registry the offset it presented, and a scroller whose presented offset differs from the one before
// is reported once after that frame (`Frame.applyScrollResolutions`), whoever moved it - the wheel and its
// momentum, a `scrollTo`, an animated glide, a content anchor, a clamp, a keyboard or drag handler that writes the
// scroller's state. No input path calls the registry. It is never written from layout, prepaint or paint.
//
// **Writing.** A binding value the registry did not put there is an external write: the scroller's layout
// injects a `scrollTo` for it into the CURRENT frame (`Frame.injectScrollRequest`), so it resolves like any
// `scrollTo` and a redone frame injects it again.

/// Test seam (`SP-S`): off, an anchor's own move is reported as before, the control the cost test compares with.
@MainActor package var anchorMovesAreSilentEnabled = true

/// A scroller's position binding with the `Binding<ID?>` erased.
struct ScrollPositionBinding {
    var read: @MainActor () -> AnyHashable?
    var write: @MainActor (AnyHashable?) -> Void
    /// Whether a target's id is a value of the binding's type (`SP-Q`): a target of another type is skipped.
    var accepts: @MainActor (AnyHashable) -> Bool
    var anchor: UnitPoint?

    @MainActor
    init<ID: Hashable>(_ binding: Binding<ID?>, anchor: UnitPoint?) {
        read = { binding.wrappedValue.map { AnyHashable($0) } }
        write = { value in binding.wrappedValue = value.flatMap { $0.base as? ID } }
        accepts = { $0.base is ID }
        self.anchor = anchor
    }
}

/// One target's extent along the scroll axis, in the scroller's content coordinates.
struct ScrollTargetNote {
    var scroller: GlobalElementID
    var key: AnyHashable
    var start: Double
    var end: Double
}

/// What the window remembers of each position-tracking scroller between frames.
@MainActor
final class ScrollPositionRegistry {
    struct Entry {
        var targets: [ScrollTargetNote]
        var axis: ScrollAxis
        var offset: Double
        var viewport: Double
        var content: Double
        var anchor: UnitPoint?
        /// The offset the scroller held before this prepaint resolved it, when the scroller has a default anchor
        /// (`SP-S`); `nil` otherwise. A glide needs no exception: the `scrollTo` that starts one already asked for
        /// the report its landing makes.
        var unscrolled: Double?
        /// The scroll-content margins along the axis (`CMG-D`): the visible region is the viewport minus them.
        var inset: (start: Double, end: Double) = (0, 0)
        var write: @MainActor (AnyHashable?) -> Void
        var read: @MainActor () -> AnyHashable?
        /// Whether a target's id is of the binding's type (`SP-Q`); the report skips the others.
        var accepts: @MainActor (AnyHashable) -> Bool = { _ in true }
        /// A wheel or a `scrollTo` moved the scroller to somewhere this frame's targets may not cover: the frame
        /// that realises the new window reports it once, after paint (`SP-C`).
        var needsReport = false
        /// An animated `scrollTo` is still running: it reports where it lands, not on the way.
        var gliding = false
        /// The scroller is moving, or about to settle, because the app wrote its binding (`SP-P`): SwiftUI keeps the id
        /// the app wrote (probe `SC4`), so nothing is reported until it has landed.
        var landing = false
    }

    private(set) var entries: [GlobalElementID: Entry] = [:]
    /// The value each scroller's binding last held as far as the scroller knows: what it wrote, or what it
    /// scrolled to. A binding that differs is an external write.
    private var known: [GlobalElementID: AnyHashable?] = [:]
    private var touched: Set<GlobalElementID> = []

    /// Counts for the tests: bindings written by this registry.
    private(set) var writes = 0

    func knownValue(of scroller: GlobalElementID) -> AnyHashable?? { known[scroller] }

    func setKnown(_ value: AnyHashable?, for scroller: GlobalElementID) { known[scroller] = .some(value) }

    /// Prepaint's commit (`SP-P`): the offset `scroller` presented this frame. One that differs from the last
    /// frame's flags the scroller for the report after the frame, whichever path moved it; a frame that did not
    /// move it changes nothing and costs no write. On a scroller with a default anchor a move no scroll made - the
    /// stored offset was still last frame's, and prepaint's anchor or clamp moved it - is not a report (`SP-S`,
    /// probe `AP`: SwiftUI writes nothing on appearance, an append, a removal or a resize). The frame that made
    /// such a move built its lazy window around the offset before it, so its targets would not cover it either.
    func update(_ scroller: GlobalElementID, _ entry: Entry) {
        var entry = entry
        if let existing = entries[scroller] {
            if existing.needsReport { entry.needsReport = true }
            entry.landing = existing.landing
            let anchored = entry.unscrolled.map { abs($0 - existing.offset) <= 0.01 } ?? false   // `SP-S`
            if abs(existing.offset - entry.offset) > 0.01, !existing.landing, !anchored { entry.needsReport = true }
        }
        if !entry.gliding { entry.landing = false }
        entries[scroller] = entry
        touched.insert(scroller)
    }

    /// The target a scroller at `offset` reports (`SP-P`, probe `SC2`, `SC3`): the one whose anchor point -
    /// `start + fraction * length`, `fraction` being the anchor's - is nearest the viewport's anchor point (the
    /// first on a tie, an outer target before an inner one). That is the target that would need the least scroll
    /// to sit at the anchor, which is what SwiftUI reports: a row leads from the middle of its extent, not from
    /// the first point of it that is on screen, and at the end of the content a last target too short to reach the
    /// leading edge is not the position of a leading anchor (but is of a trailing one). `nil` when the anchor
    /// point is outside what the targets cover (a lazy container's unrealised range) or there are none.
    static func target(in targets: [ScrollTargetNote], offset: Double, viewport: Double, content: Double,
                       anchor: UnitPoint?, axis: ScrollAxis, fresh: Bool = false,
                       inset: (start: Double, end: Double) = (0, 0),
                       accepts: (AnyHashable) -> Bool = { _ in true }) -> AnyHashable? {
        guard let first = targets.min(by: { $0.start < $1.start }),
              let last = targets.max(by: { $0.end < $1.end }) else { return nil }
        let fraction = min(max((axis == .vertical ? anchor?.y : anchor?.x) ?? 0, 0), 1)
        let reference = offset + inset.start + fraction * (viewport - inset.start - inset.end)   // `CMG-D`
        // The ends of the content are always covered (a header above the first target, a footer below the last).
        // `fresh`: the targets are those the frame built around this very offset (a lazy window starts above the
        // leading edge), so whatever lies before the first one is a static prelude and the first one leads.
        let low = offset <= 0.5 || fresh ? -Double.infinity : first.start - 0.5
        let high = offset >= content - viewport - 0.5 ? Double.infinity : last.end + 0.5
        guard reference >= low, reference <= high else { return nil }
        let ordered = targets.sorted { ($0.start, $1.end) < ($1.start, $0.end) }   // earlier first, outer before inner
        var best: ScrollTargetNote?
        var bestDistance = Double.infinity
        for note in ordered where accepts(note.key) {   // `SP-Q`: an id of another type is not the binding's value
            let distance = abs(note.start + fraction * (note.end - note.start) - reference)
            if distance < bestDistance { best = note; bestDistance = distance }
        }
        return best?.key
    }

    /// After a frame (`Frame.applyScrollResolutions`): reports the scrollers whose committed offset moved (`SP-P`),
    /// now that a frame has been built around their offsets, and flags the ones this frame's `scrollTo` moved for the
    /// next. A scroll the app's own binding write caused is not reported back (`SP-P`). Scrollers this frame did
    /// not prepaint are kept (`SP-C`).
    func finishFrame(moved: [GlobalElementID: Double], written: [GlobalElementID: AnyHashable?]) {
        for scroller in Array(entries.keys) {
            guard var entry = entries[scroller] else { continue }
            guard touched.contains(scroller) else {   // replayed, so not moving: nothing is landing
                if entry.landing { entry.landing = false; entries[scroller] = entry }
                continue
            }
            guard entry.needsReport, !entry.gliding else { continue }
            if let id = Self.target(in: entry.targets, offset: entry.offset, viewport: entry.viewport,
                                    content: entry.content, anchor: entry.anchor, axis: entry.axis, fresh: true,
                                    inset: entry.inset, accepts: entry.accepts) {
                entry.needsReport = false
                entries[scroller] = entry
                report(id, for: scroller, entry)
            }
        }
        for (scroller, offset) in moved {
            guard var entry = entries[scroller] else { continue }
            entry.offset = min(max(0, offset), max(0, entry.content - entry.viewport))
            if let value = written[scroller], value != nil { entry.landing = true } else { entry.needsReport = true }
            entries[scroller] = entry
        }
        // A scroller replayed by a retained subtree is not prepainted, so an untouched one is not proof it is
        // gone: forget them only when the table has grown past any real window.
        if entries.count > 256 {
            for scroller in Array(entries.keys) where !touched.contains(scroller) {
                entries[scroller] = nil
                known[scroller] = nil
            }
        }
        touched = []
    }

    private func report(_ id: AnyHashable, for scroller: GlobalElementID, _ entry: Entry) {
        guard entry.read() != id else { known[scroller] = .some(id); return }
        known[scroller] = .some(id)
        writes += 1
        entry.write(id)
    }
}

/// A transparent wrapper that marks its content's `ForEach` elements as scroll targets for an enclosing
/// scroller's `scrollPosition(id:)` (`SP-B`). It consumes no cursor index and adds no node and no identity.
public struct ScrollTargetLayout<Content: ElementGroup>: ElementGroup {
    var content: Content
    var isEnabled: Bool

    /// The layout phase's result: the wrapped content's.
    public struct Layout {
        var content: Content.GroupLayout
    }

    /// The prepaint phase's result: the wrapped content's.
    public struct Prepaint {
        var content: Content.GroupPrepaint
    }

    init(content: Content, isEnabled: Bool) {
        self.content = content
        self.isEnabled = isEnabled
    }

    public mutating func requestGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                            pass: inout LayoutPass) -> ([LayoutNodeID], Layout) {
        let enabled = isEnabled
        let opened = enabled && pass.frame.enterScrollTargetLayout()   // `SP-Q`
        defer { if opened { pass.frame.scrollTargetLimit = -1 } }
        let (nodes, inner) = content.requestGroupLayout(under: parent, at: &cursor, pass: &pass)
        return (nodes, Layout(content: inner))
    }

    public mutating func prepaintGroup(layout: inout Layout, pass: inout PrepaintPass) -> Prepaint {
        Prepaint(content: content.prepaintGroup(layout: &layout.content, pass: &pass))
    }

    public mutating func paintGroup(layout: inout Layout, prepaint: inout Prepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint.content, pass: &pass)
    }
}

extension ScrollTargetLayout: ProposalElementGroup where Content: ProposalElementGroup {
    public mutating func requestProposalGroupLayout(under parent: GlobalElementID?, at cursor: inout Int,
                                                    pass: inout LayoutPass) -> ([ProposalNodeID], Layout) {
        let enabled = isEnabled
        let opened = enabled && pass.frame.enterScrollTargetLayout()   // `SP-Q`
        defer { if opened { pass.frame.scrollTargetLimit = -1 } }
        let (nodes, inner) = content.requestProposalGroupLayout(under: parent, at: &cursor, pass: &pass)
        return (nodes, Layout(content: inner))
    }
}

extension ElementGroup {
    /// SwiftUI's `scrollTargetLayout(isEnabled:)`: marks this container's `ForEach` elements as the targets
    /// of the enclosing scroll view's ``ScrollView/scrollPosition(id:anchor:)`` (`SP-B`).
    ///
    /// ```swift
    /// ScrollView {
    ///     LazyVStack { ForEach(rows) { RowView($0) } }.scrollTargetLayout()
    /// }
    /// .scrollPosition(id: $topRow)
    /// ```
    ///
    /// The wrapper is layout- and identity-transparent. The `ForEach` elements that are direct children of the
    /// container it wraps are the targets (`SP-Q`): through an `if`, a component or another `ForEach`, but not
    /// through a nested stack, whose rows are targets only under a `scrollTargetLayout()` of its own that is not
    /// inside this one (SwiftUI configures the outermost layout). A target whose id is not the binding's type is
    /// skipped when the position is read. Without it (or without a `scrollPosition(id:)` above) nothing is noted and
    /// the binding is never written.
    public func scrollTargetLayout(isEnabled: Bool = true) -> ScrollTargetLayout<Self> {
        ScrollTargetLayout(content: self, isEnabled: isEnabled)
    }
}

extension ScrollView {
    /// SwiftUI's `scrollPosition(id:anchor:)`: binds the identity of the scroll target at the viewport's
    /// leading edge (`SP-A`, `SP-P`).
    ///
    /// - Reading: `id` follows the scroller whatever moves it - the wheel and its momentum, a `scrollTo`, an
    ///   animated glide, a clamp - and becomes the target whose anchor point (its leading edge; with `anchor`, that
    ///   fraction of its extent) is nearest the viewport's anchor point, as SwiftUI's does. It is written once
    ///   after the frame that moved the scroller, only when the id changes, never from layout, prepaint or paint.
    ///   With ``ScrollView/defaultScrollAnchor(_:)`` the anchor's own moves write nothing, as SwiftUI's write
    ///   nothing (`SP-S`): not at appearance, and not when content appended at a held end scrolls the view.
    ///   A target too short to reach the leading edge at the end of the content is not the position of a leading
    ///   anchor (it is of `.bottom`).
    /// - Writing: setting `id` scrolls to that target, its leading edge (or `anchor`'s point) at the viewport's,
    ///   the way `ScrollViewProxy.scrollTo` does, including under `withAnimation`. An initial non-nil value
    ///   scrolls on the first frame. The scroll an app's own write causes is not reported back: `id` stays the
    ///   value written, even when the content's end keeps that target from the edge.
    /// - Targets are the `ForEach` elements under ``ElementGroup/scrollTargetLayout(isEnabled:)``; a `List`
    ///   row is not a target (`SP-E`).
    public func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> Self {
        var copy = self
        copy.position = ScrollPositionBinding(id, anchor: anchor)
        return copy
    }
}

extension ProposalScrollView {
    /// ``ScrollView/scrollPosition(id:anchor:)`` for a scroller over proposal content.
    public func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> Self {
        var copy = self
        copy.position = ScrollPositionBinding(id, anchor: anchor)
        return copy
    }
}

extension ScrollPositionBinding {
    /// The scroller's layout half (before its content is built): injects the `scrollTo` for a binding value
    /// the scroller did not put there, and opens the tracking scope. Returns whether the binding holds an id, the
    /// app's or one the scroller reported: a lazy container then keeps the row on top across a data change (`LZ-AC`).
    @MainActor
    func beginLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> Bool {
        let registry = pass.frame.scrollRequestQueue.positions
        let current = read()
        let known = registry.knownValue(of: id)
        if known.map({ $0 != current }) ?? true {
            if let current {
                pass.frame.injectScrollRequest(
                    ScrollRequest(scope: id, key: current, anchor: anchor ?? .topLeading,
                                  animation: pass.transaction ?? Animation.pendingTransaction))
            }
            pass.frame.pendingPositionKnown[id] = current
        }
        pass.frame.positionTrackingDepth += 1
        return current != nil
    }

    /// Closes the scope `beginLayout` opened.
    @MainActor
    func endLayout(pass: inout LayoutPass) {
        pass.frame.positionTrackingDepth -= 1
    }

    /// Read before prepaint resolves the offset (`SP-S`, `Entry.unscrolled`). `stored`, not `readState`: the resolve
    /// that follows registers the scroller's read, and this one costs no allocation.
    @MainActor
    func unscrolledOffset(_ id: GlobalElementID, anchors: DefaultScrollAnchors, pass: PrepaintPass) -> Double? {
        guard anchorMovesAreSilentEnabled, !anchors.isEmpty else { return nil }
        return pass.frame.stateTable.stored(id, as: ScrollState.self)?.offset
    }

    /// The scroller's prepaint half: hands the window the targets this frame noted.
    @MainActor
    func finishPrepaint(_ id: GlobalElementID, scroller: ScrollerFrame, since mark: Int, unscrolled: Double?,
                        pass: PrepaintPass) {
        let notes = pass.frame.scrollTargetNotes[mark...].filter { $0.scroller == id }
        pass.frame.scrollRequestQueue.positions.update(id, ScrollPositionRegistry.Entry(
            targets: Array(notes), axis: scroller.axis, offset: scroller.offset,
            viewport: scroller.viewportExtent, content: scroller.contentExtent, anchor: anchor,
            unscrolled: unscrolled, inset: scroller.inset, write: write, read: read, accepts: accepts,
            needsReport: false,
            gliding: pass.readState(id, initial: ScrollState()).glide != nil))
    }
}
