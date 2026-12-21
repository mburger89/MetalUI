// swiftlint:disable file_length - the frame builder and its paint primitives are one unit
import Foundation
import MetalUICore
import MetalUILayout
import MetalUIPrimitives
#if canImport(MetalUIText)
import MetalUIText
#else
/// Off Apple platforms there is no CoreText shaping cache. This empty type
/// keeps `Frame`'s and `Window`'s initialisers to one spelling on every
/// platform; nothing reads it there (ruling XP-B).
struct ShapingCache { init() {} }
#endif
import MetalUITextSystem
import MetalUIPlatform

/// The single owner of one frame's mutable state (spec §4.1).
///
/// `LayoutPass`, `PrepaintPass` and `PaintPass` are thin structs over this
/// class; the state lives here exactly once, and each pass exposes the slice of
/// it that its phase may touch. Making the *passes* own state instead would
/// force it to be copied or shared between phases, which is the bug the split
/// exists to prevent.
///
/// **`init` and every phase operation are `internal` on purpose.** The
/// compile-time guarantee that an element cannot paint during layout rests
/// entirely on an element being unable to obtain a pass it was not handed: from
/// outside `MetalUI` there is no way to construct a `Frame` and no way to
/// construct a `PaintPass`. Inside the module the compiler does not stop you —
/// that half is a convention, and `codeOutsideTheFrameworkCannotFabricateAPaintPass`
/// pins the half that is enforced.
@MainActor
public final class Frame { // swiftlint:disable:this type_body_length - the frame builder: every paint primitive shares one buffer set
    /// The space offered to the root element, in logical points.
    public let contentSize: Size<Pixels>

    /// Logical points to device pixels for this frame's target. Applied once,
    /// in `fill`, so element code never has to think about it.
    public let scaleFactor: Float

    /// This frame's display-link timestamp, in seconds — identical for every
    /// element in this frame, because it is read once here rather than by each
    /// element calling a wall clock.
    ///
    /// **A borrowed M4 primitive** (spec §8 of the clipping/scroll design): the
    /// input to a time-based animation, not an animation system. Defaulted to
    /// `0` so every existing `Frame(...)` call site in the corpus and the test
    /// suite keeps compiling unchanged; `Window` is the only production caller
    /// that passes a real one.
    public let timestamp: Double

    /// The last known mouse position, or `nil` before any mouse event has ever
    /// reached the window. `Window` is the only owner of "last known" — it
    /// survives across frames the way `timestamp`'s underlying clock does not —
    /// and hands the current value in here on construction, the same way it
    /// hands in `theme` and `timestamp`.
    ///
    /// This is the input `resolveHover(at:)` reads at the prepaint/paint
    /// boundary (design spec §3.3). Defaulted to `nil` for the same reason
    /// `timestamp` defaults to `0`: every existing `Frame(...)` call site keeps
    /// compiling, and a frame built with no position registers no hover at all
    /// — there is nothing to resolve against.
    let mousePosition: Point<Pixels>?

    /// The element holding "active" state this frame — the hitbox that
    /// received `mouseDown` and has not yet seen `mouseUp` (design spec §3.4).
    ///
    /// **Handed in from `Window`, not computed here**, because active state
    /// must survive the frames between `mouseDown` and `mouseUp` and a `Frame`
    /// does not: it is discarded at the end of `drawFrameIfNeeded`
    /// (`Window.swift`). Keyed by `GlobalElementID` rather than `HitboxID` for
    /// `HitboxID`'s own reason — a per-frame index cannot key anything that
    /// outlives the frame that issued it.
    let activeElement: GlobalElementID?

    /// The element whose opaque hitbox was topmost under the pointer in the **previous** frame's list, or `nil`
    /// (`BY-D`). Hover is resolved only after prepaint, so a build-time reader cannot ask `isHovered`; a custom
    /// button style's body is built at layout and reads `activeElement == id && pointerOwner == id` as its
    /// `isPressed`. `Window` stamps it from its captured hitboxes at the current pointer position (exact while
    /// the layout under the pointer did not move); the style's paint corrects a stale answer with one more frame.
    /// Default `nil`: a bare `Frame` has no pointer.
    var pointerOwner: GlobalElementID?

    /// Set by an element that needs another frame — an in-progress animation.
    ///
    /// **A borrowed M4 primitive** (spec §8 of the clipping/scroll design): the
    /// input to animation, not an animation system. `Window` reads it after
    /// render and marks itself dirty, which unpauses the display link.
    private(set) var wantsAnotherFrame = false

    /// Ask for another frame after this one — for an animation in progress.
    func requestAnotherFrame() {
        wantsAnotherFrame = true
        timeVaryingNotes &+= 1
        stateTable.contentMemos.transientTaintThisFrame = true
        retainLog?.taint("requestAnotherFrame", transient: true)
    }

    /// Times this frame's build or paint noted a live animation or another-frame request
    /// (`SB-S`): a retained subtree whose build moved it is time-varying and never replays.
    var timeVaryingNotes = 0

    /// The open recorders' shared log (`RetainedSubtree.swift`): `nil` unless a retained
    /// subtree's paint is being recorded, so every hook below costs one nil check.
    var retainLog: RetainLog? {
        didSet {
            stateTable.retainLog = retainLog
            animationStore.retainLog = retainLog
        }
    }

    /// The open prepaint recorders' shared journal (`RK-E`, `RetainedPrepaint.swift`): `nil` unless an
    /// `.equatable()` occurrence's prepaint is being recorded, so every hook below is one nil check.
    var prepaintLog: PrepaintLog? {
        didSet { stateTable.prepaintLog = prepaintLog }
    }

    /// The occurrences whose replayed prepaint met a paint-time ambient that differed and so could not paint
    /// (`RK-C`, `RK-D`): non-empty at the end of paint means the frame is abandoned and built again.
    var redoEntries: [ContentMemoStore.Entry] = []
    /// Channels the attempt wrote that no rollback undoes (`Frame.noteUnrestorable`, `RK-AM`): a redo of such a frame is window-wide.
    var unrestorableChannels: [String] = []

    /// Verify mode (`RK-N`, `METALUI_VERIFY_RETAINED=1`): what this frame held after the root's paint, taken only
    /// when a prepaint was replayed, and whether the frame was abandoned there so the window builds it again with
    /// every replay off and compares the two.
    var verifySnapshot: RetainedVerifySnapshot? {
        get { verifySnapshotBox?.value }
        set { verifySnapshotBox = newValue.map(VerifySnapshotBox.init) }
    }
    /// The snapshot boxed (`FS-Z`): a frame is made every draw and the snapshot, a struct of many words, is set only in verify mode.
    var verifySnapshotBox: VerifySnapshotBox?
    var verifyAbandoned = false

    /// Where a ``ScrollViewProxy`` built in this frame enqueues its
    /// `scrollTo` requests (ruling `DD-G` item 3). `Window` replaces this with
    /// its own queue before rendering, so a request outlives the frame whose
    /// proxy made it; a bare `Frame`'s own queue dies with it.
    var scrollRequestQueue = ScrollRequestQueue()

    // MARK: - `scrollTo` resolution (plan task 10, part 1, rulings `DD-G`, `DD-K`)

    /// The requests this frame resolves, taken from `scrollRequestQueue` when
    /// the frame starts rendering. Anything still unresolved after prepaint is
    /// dropped (T8): a request never outlives the frame that looked for it.
    private var scrollRequests: [ScrollRequest] = []
    private var scrollRequestResolved: [Bool] = []
    private var unresolvedScrollRequestCount = 0

    /// Whether any request is still looking for its target — the one flag
    /// `recordElementBounds` and `List.prepaint` read before doing any work.
    var hasUnresolvedScrollRequests: Bool { unresolvedScrollRequestCount > 0 }

    /// Whether this frame notes typed keys (`DD-K`): true only while a request
    /// is pending, so a steady frame pays one flag read per `ForEach` and per
    /// `List` and notes nothing (`scrollKeyCount` reads 0).
    private(set) var notesScrollKeys = false

    /// The typed keys noted this frame (`DD-K`): each `ForEach` element scope's
    /// key and each realised `List` row's `datum.id`, by the scope's or row's
    /// id. `recordElementBounds`' match reads an id's key here first and falls
    /// back to its `String` name, so `scrollTo(10)` does not reach a `ForEach`
    /// element keyed `"10"` or an `.id("10")`.
    private(set) var scrollKeys: [GlobalElementID: AnyHashable] = [:]

    /// `ForEach` identity work this frame (`FI-B`, a work counter, never time):
    /// elements produced, and how many of them minted an `IdentityKey`.
    var forEachIdentityWork: (elements: Int, keyed: Int) = (0, 0)

    /// `List` row identity work this frame (`LH-E`, a work counter, never time):
    /// rows realised, and how many of them minted an `IdentityKey`.
    var listIdentityWork: (rows: Int, keyed: Int) = (0, 0)

    /// What this frame's lazy containers realised (`LZ-I`, a work counter, never time).
    var lazyWork = LazyWork()
    /// What this build's tables realised and read (`TBL-M`, a work counter, never time).
    var tableWork = TableWork()
    /// What this build's `CodeView`s shaped, painted and emitted (`CV-Q`).
    var codeWork = CodeWork()

    /// Element work of this frame's phases (`SB-`, work counters, never time): group
    /// members entered in the build (`GlobalElementID.enteringGroupMember`), elements
    /// prepainted (each `recordElementBounds` site, one per element and per modifier
    /// layer) and painted (`Element`/`AnyElement` `paintGroup` and each modifier
    /// layer's paint). A replayed subtree paints none of its elements: the conservation
    /// law of the retained-subtree tests is `elementPaints + skipped == the unretained figure`.
    var elementRequests = 0
    var elementPrepaints = 0
    var elementPaints = 0
    /// The work of this frame's abandoned attempts (record 441): set only on a redone frame, by `Window.redoAbandonedFrame`, from the attempts it drops.
    /// Plain `Int`s, so a frame that is never redone allocates and writes nothing for it.
    var abandonedWork = AbandonedWork()

    /// Whether this frame's `afterLayout` made a removal ghost whose container is not yet known (`XF-F`): while true
    /// `recordElementBounds` also notes each id into `ghostAnchorSeen`, so the walk after prepaint finds the nearest
    /// ancestor of the ghost's position that was prepainted. False in every frame that starts no ghost (the steady
    /// frame pays this one flag read per element prepaint).
    var pendingGhostAnchors = false
    /// The ids `recordElementBounds` saw while `pendingGhostAnchors` was true.
    var ghostAnchorSeen: Set<GlobalElementID> = []
    /// Whether any live ghost has an anchor (`XF-F`): the one flag each element's paint reads before asking the
    /// transition store for ghosts drawn at its position. False at rest.
    var hasGhostAnchors = false

    /// How many typed keys this frame noted — a work counter.
    var scrollKeyCount: Int { scrollKeys.count }

    /// Each resolved request's scroller and the offset it moves to, in
    /// resolution order — applied after paint (`applyScrollResolutions`).
    private var scrollResolutions: [(scroller: GlobalElementID, offset: Double, cross: Double?, animation: Animation?)] = []

    /// Notes `id`'s typed key. Callers check `notesScrollKeys` first.
    func noteScrollKey(_ id: GlobalElementID, _ key: AnyHashable) {
        scrollKeys[id] = key
    }

    /// Takes the window's pending requests at the start of a render.
    private func beginScrollRequests() {
        scrollRequests = scrollRequestQueue.take()
        scrollRequestResolved = Array(repeating: false, count: scrollRequests.count)
        unresolvedScrollRequestCount = scrollRequests.count
        notesScrollKeys = !scrollRequests.isEmpty
    }

    /// The unresolved requests whose reader encloses `id`, as (index, key) —
    /// `unresolvedScrollRequestsWithScope(enclosing:)`, narrowed (`VL-T`).
    func unresolvedScrollRequests(enclosing id: GlobalElementID) -> [(index: Int, key: AnyHashable)] {
        unresolvedScrollRequestsWithScope(enclosing: id).map { ($0.index, $0.key) }
    }

    /// The unresolved requests whose reader encloses `id`, each with its
    /// reader's scope and its anchor (ruling `VL-P`): what a variable-height
    /// `List` needs to carry a refinement of a request onto the next frame
    /// with the request's own scope and anchor. The two-member
    /// `unresolvedScrollRequests(enclosing:)` above is this, narrowed (`VL-T`).
    func unresolvedScrollRequestsWithScope(enclosing id: GlobalElementID)
        -> [(index: Int, key: AnyHashable, scope: GlobalElementID, anchor: UnitPoint?)] {
        guard hasUnresolvedScrollRequests else { return [] }
        return scrollRequests.indices.compactMap { index in
            let request = scrollRequests[index]
            guard !scrollRequestResolved[index],
                  Self.isStrictDescendant(id, of: request.scope) else { return nil }
            return (index, request.key, request.scope, request.anchor)
        }
    }

    /// Each anchor adjustment noted this frame, by scroller (ruling `VL-G`
    /// item 2) — applied after paint, after the absolute resolutions.
    private var scrollAnchorAdjustments: [(scroller: GlobalElementID, delta: Double, cross: Bool)] = []

    /// Notes that `scroller`'s stored offset must move by `delta` after this
    /// frame so that what is on screen stays put (ruling `VL-G` item 2): a
    /// variable-height `List` calls it from `prepaint` when re-measured rows
    /// above its anchor row moved that row by `delta` in content coordinates.
    ///
    /// Adjustments for one scroller are summed, and **added after** that
    /// scroller's `scrollTo` resolution in `applyScrollResolutions` (or to the
    /// stored offset when there is none) — so a resolution computed in this
    /// frame's coordinates lands in the next frame's. A zero or non-finite
    /// delta is never recorded, so a steady list asks for no frame.
    func noteScrollAnchorAdjustment(scroller: GlobalElementID, delta: Double, cross: Bool = false) {
        guard delta != 0, delta.isFinite else { return }
        scrollAnchorAdjustments.append((scroller, delta, cross))
    }

    // MARK: - `scrollPosition(id:)` (item R3-4, `SP-A`...`SP-E`)

    /// Position-tracking scrollers open around the layout being built, and `scrollTargetLayout()` wrappers.
    var positionTrackingDepth = 0
    /// The deepest stack nesting at which a `ForEach` is still a direct child of the innermost
    /// `scrollTargetLayout()` being built (`SP-Q`): that layout's entry depth of `stackAxes` plus one, its
    /// container's own level. `-1` outside every layout, so no depth passes.
    var scrollTargetLimit: Int32 = -1

    /// (Both are `Int32`, adjacent: the frame object stays the size it was, which `theRedoneWorkFieldsAddNothingToAnIdleFrame` pins in bytes.)
    /// How many `ForEach`es have made targets of their elements this frame (`SP-Q`): an element is not itself a target if
    /// the count moved while its content was built, its content being a `ForEach` that flattens into the layout.
    var scrollTargetForEachs: Int32 = 0

    /// Whether a `ForEach` built now is a scroll target (`SP-B`, `SP-Q`): positions tracked, and no stack opened
    /// between it and the layout's container (a nested container's rows are not targets; an `if`, a
    /// scroll view or a component adds no stack). Two integer compares, so a tree with no position binding pays nothing.
    var notesScrollTargets: Bool { positionTrackingDepth > 0 && stackAxes.count <= Int(scrollTargetLimit) }

    /// The same for a lazy stack's units, asked before the stack pushes its own level: they sit one level below
    /// the stack's request, so the stack must be the layout's own container.
    var notesLazyScrollTargets: Bool { positionTrackingDepth > 0 && stackAxes.count < Int(scrollTargetLimit) }

    /// Opens a `scrollTargetLayout()`: its container is the next stack level. SwiftUI configures the OUTERMOST layout
    /// (probe `TD3`: a layout on a nested stack inside another reads none of its rows), so a layout inside an open one
    /// opens nothing. `true` when this call opened the layout and so must close it (`scrollTargetLimit = -1`).
    func enterScrollTargetLayout() -> Bool {
        guard scrollTargetLimit < 0 else { return false }
        scrollTargetLimit = Int32(truncatingIfNeeded: stackAxes.count + 1)
        return true
    }

    /// The targets prepaint noted this frame, in prepaint order; each scroller slices out its own.
    private(set) var scrollTargetNotes: [ScrollTargetNote] = []

    /// The values this frame's position scrollers read from their bindings and did not already know, applied
    /// to the registry once the frame ends (so an abandoned frame leaves the registry as it was).
    var pendingPositionKnown: [GlobalElementID: AnyHashable?] = [:]

    /// Notes one target's extent in the innermost scroller (`SP-B`). Layout-space bounds; the scroller's
    /// content origin is taken off, so the figures are content coordinates along its axis.
    func noteScrollTarget(_ key: AnyHashable, bounds: Bounds<Pixels>) {
        guard let scroller = activeScrollerFrame, scroller.tracksPosition else { return }
        let vertical = scroller.axis == .vertical
        let start = scroller.logicalStart(of: bounds)   // `LD-E`: from the leading edge
        let extent = Double(vertical ? bounds.size.height.value : bounds.size.width.value)
        scrollTargetNotes.append(ScrollTargetNote(scroller: scroller.scrollerID, key: key, start: start,
                                                  end: start + extent))
    }

    /// The number of notes so far: a scroller's mark before its content prepaints.
    var scrollTargetNoteCount: Int { scrollTargetNotes.count }

    /// Adds a request to THIS frame's set, resolved by this frame's prepaint like a `scrollTo` taken from the
    /// queue (`SP-A`): a position scroller's layout injects the `scrollTo` its binding's new value means.
    /// Frame-local, so a frame abandoned for a redo injects it again.
    func injectScrollRequest(_ request: ScrollRequest) {
        scrollRequests.append(request)
        scrollRequestResolved.append(false)
        unresolvedScrollRequestCount += 1
        notesScrollKeys = true
    }

    /// The `withAnimation` the request was made under (`SP-F`), so a refinement carried onto the next frame
    /// keeps it.
    func scrollRequestAnimation(_ index: Int) -> Animation? { scrollRequests[index].animation }

    /// Whether request `index` has already found its target (first match wins).
    func isScrollRequestResolved(_ index: Int) -> Bool { scrollRequestResolved[index] }

    /// Resolves request `index` against `target` (layout space) and the
    /// innermost scroller frame in effect — the target's nearest scroller
    /// (T14). A target in no scroller resolves to nothing, and the request is
    /// spent either way.
    func resolveScrollRequest(_ index: Int, target: Bounds<Pixels>) {
        guard !scrollRequestResolved[index] else { return }
        scrollRequestResolved[index] = true
        unresolvedScrollRequestCount -= 1
        guard let scroller = activeScrollerFrame else { return }
        let offset = Self.scrollOffset(bringing: target, into: scroller,
                                       anchor: scrollRequests[index].anchor)
        // `XS-I`: a two-axis scroller resolves the horizontal axis by the same rule over its cross slot (probe `T1`-`T5`).
        var cross: Double?
        if scroller.cross != nil, let horizontal = scroller.along(.horizontal) {
            cross = Self.scrollOffset(bringing: target, into: horizontal, anchor: scrollRequests[index].anchor)
        }
        scrollResolutions.append((scroller.scrollerID, offset, cross, scrollRequests[index].animation))
    }

    /// Matches every unresolved request against `id` and its ancestors — the
    /// first element recorded at or under a key equal to the request's, inside
    /// the request's reader (`DD-G` item 2, `DD-K`). Called by
    /// `recordElementBounds`, which the four element-bounds sites already call
    /// in document order, so the first match is the first such element.
    private func matchScrollRequests(_ id: GlobalElementID, _ bounds: Bounds<Pixels>) {
        var ancestor: GlobalElementID? = id
        while let candidate = ancestor, hasUnresolvedScrollRequests {
            if let key = scrollKey(of: candidate) {
                for index in scrollRequests.indices
                where !scrollRequestResolved[index] && scrollRequests[index].key == key
                    && Self.isStrictDescendant(candidate, of: scrollRequests[index].scope) {
                    resolveScrollRequest(index, target: bounds)
                }
            }
            ancestor = candidate.parent
        }
    }

    /// `id`'s key: its typed key when one was noted, else its `String` name
    /// (an `.id(_:)`, `ID-G`), else none.
    private func scrollKey(of id: GlobalElementID) -> AnyHashable? {
        if let typed = scrollKeys[id] { return typed }
        if case .named(let name) = id.component { return AnyHashable(name.name) }
        return nil
    }

    /// Whether `scope` is a proper ancestor of `id` — a proxy's reach (S0–S2).
    private static func isStrictDescendant(_ id: GlobalElementID, of scope: GlobalElementID) -> Bool {
        var ancestor = id.parent
        while let candidate = ancestor {
            if candidate == scope { return true }
            ancestor = candidate.parent
        }
        return false
    }

    /// The offset that brings `target` into `scroller` (`DD-G` item 2):
    /// with an anchor, `minY − anchor.y × (viewport − height)` (T1–T3, T9;
    /// `x`/`width` horizontally, T11); with none, the least distance — above
    /// → top-aligned, below → bottom-aligned, visible → unmoved (T4–T6).
    /// Clamped to the content (T7).
    static func scrollOffset(bringing target: Bounds<Pixels>, into scroller: ScrollerFrame,
                             anchor: UnitPoint?) -> Double {
        let vertical = scroller.axis == .vertical
        let start = scroller.logicalStart(of: target)   // `LD-E`: from the leading edge
        let length = Double(vertical ? target.size.height.value : target.size.width.value)
        let viewport = scroller.viewportExtent
        let offset: Double
        // `CMG-D`: the visible region is the viewport minus the scroll-content margins; zero margins are the old arithmetic.
        let (head, tail) = scroller.inset
        if let anchor {
            offset = start - head - (vertical ? anchor.y : anchor.x) * (viewport - head - tail - length)
        } else if start < scroller.offset + head {
            offset = start - head
        } else if start + length > scroller.offset + viewport - tail {
            offset = start + length - viewport + tail
        } else {
            offset = scroller.offset
        }
        return ScrollChrome.clamp(offset: offset, content: scroller.contentExtent, viewport: viewport)
    }

    /// One slot's landing of a `scrollTo` (`XS-I`): a glide from where the slot is when it ran under `withAnimation` (`SP-F`), else
    /// the offset itself. The one body for the primary slot and the cross slot.
    private static func land(_ target: Double, animation: Animation?, at now: Double,
                             offset: inout Double, residue: inout Double, glide: inout ScrollGlide?) {
        if let animation, target != offset {
            // `SP-F`: glide from where the scroller is to the target; the next frame's clock starts it.
            // A refinement of the same target (a lazy container's second resolution, `VL-P`) leaves the
            // glide running instead of restarting its clock.
            if let running = glide, running.to == target, running.animation == animation {
                // keep it
            } else {
                glide = ScrollGlide(from: offset, to: target, start: now, animation: animation)
            }
        } else {
            glide = nil
        }
        if glide == nil { offset = target; residue = 0 }   // `DSA-J`: a program's position owes input's residue nothing
    }

    /// Writes each resolved scroller's offset, then adds each anchor
    /// adjustment (`VL-G` item 2) — after paint, so the frame that
    /// resolved a request paints the old offset consistently with its
    /// hitboxes, and the next frame shows the new one — through `withState`
    /// (as `ScrollChrome.resolvedOffset`'s write-back does: no `onWrite`), and
    /// asks for that next frame. Then drops every request, resolved or not.
    private func applyScrollResolutions() {
        for resolution in scrollResolutions {
            stateTable.yieldTouchScroll(to: resolution.scroller)   // `UK-E`: a `scrollTo` or a binding write ends a touch coast
            stateTable.withState(resolution.scroller, initial: ScrollState()) {
                Self.land(resolution.offset, animation: resolution.animation, at: timestamp,
                          offset: &$0.offset, residue: &$0.residue, glide: &$0.glide)
                if let cross = resolution.cross {   // `XS-I`: the same landing for the horizontal slot
                    Self.land(cross, animation: resolution.animation, at: timestamp,
                              offset: &$0.cross.offset, residue: &$0.cross.residue, glide: &$0.cross.glide)
                }
            }
        }
        // `VL-G` item 2: after the absolute writes, so a resolution and an
        // adjustment for one scroller compose additively; several adjustments
        // for one scroller sum.
        for adjustment in scrollAnchorAdjustments {
            var applied = false
            stateTable.withState(adjustment.scroller, initial: ScrollState()) {
                // `DSA-E`: a scroller following its end is re-placed at the end by the next prepaint; an
                // adjustment would only read as the user leaving it.
                if adjustment.cross {
                    if !$0.cross.anchor.following { $0.cross.offset += adjustment.delta; applied = true }
                } else if !$0.anchor.following { $0.offset += adjustment.delta; applied = true }
            }
            // `UK-E`: a touch drag or coast of that scroller goes on from the shifted position, it is not ended.
            if applied { stateTable.shiftTouchScroll(adjustment.scroller, by: adjustment.delta, cross: adjustment.cross) }
        }
        // `SP-C`: the registry learns what the position bindings now hold, and reports scrollers a `scrollTo`
        // moved (a scroll no wheel made) - after the passes, never inside one.
        let positions = scrollRequestQueue.positions
        for (scroller, value) in pendingPositionKnown { positions.setKnown(value, for: scroller) }
        let written = pendingPositionKnown   // the bindings the app wrote this frame: their scrolls are not reported back (`SP-P`)
        pendingPositionKnown = [:]
        var moved: [GlobalElementID: Double] = [:]
        for resolution in scrollResolutions { moved[resolution.scroller] = ScrollChrome.snap(resolution.offset, scale: scaleFactor) }
        positions.finishFrame(moved: moved, written: written)
        if !scrollResolutions.isEmpty || !scrollAnchorAdjustments.isEmpty { requestAnotherFrame() }
        scrollResolutions = []
        scrollAnchorAdjustments = []
        scrollRequests = []
        scrollRequestResolved = []
        unresolvedScrollRequestCount = 0
    }

    /// True once anything in this frame has reported an `Animation` that is
    /// still interpolating **after this frame's own update** — the property
    /// M4 spec 1 refused to declare without a writer (ruling `RX-O`), and the
    /// one the binding design spec §4.4's idle guard is written in terms of.
    ///
    /// **It must see BOTH animation subsystems, and computing it from layout
    /// alone is the way to get this wrong.** `animated(_:_:for:pass:)`
    /// (`AnimatedStyle.swift`) animates `Style`/`Decoration` from `LayoutPass`
    /// through the `$anim` slot; `animatedColor(_:for:pass:)`
    /// (`AnimatedColor.swift`) animates the resolved background colour from
    /// `PaintPass` through `$anim-color`, because only `PaintPass` carries a
    /// theme. A colour fade on an element whose `Style` never changes raises
    /// nothing during layout, so a layout-only criterion would be a fade that
    /// stops the instant input stops arriving. Both helpers call
    /// `noteActiveAnimation()`; `Window` reads this AFTER the whole of
    /// `render` — layout, prepaint and paint — so the paint-phase contribution
    /// arrives in time with no ordering change.
    ///
    /// **A per-frame answer, not a latch.** It is `false` on the frame a
    /// duration curve lands on its target (termination is exact, so nothing is
    /// left in flight), which is precisely what lets the display link pause on
    /// the frame *after* the last animation ends rather than one frame later.
    ///
    /// **Distinct from `wantsAnotherFrame` above, and nothing raises both.**
    /// `wantsAnotherFrame` means "mark the window DIRTY next frame" and its
    /// callers are one-shot corrections — a `List` or lazy stack whose window
    /// went stale (`DD-F`), a scroll resolution — never a time-driven effect.
    /// `ScrollView`'s scroll-indicator fade dirtied through it until ruling
    /// `HT-Z` item 1 moved it here: a fade is clock-driven. This means
    /// "an `Animation` is interpolating", and it keeps the loop running
    /// *without* dirtying the window — so a window mid-fade reports
    /// `needsRedraw == false`, which is true: nobody changed anything.
    private(set) var hasActiveAnimations = false

    /// Report that an `Animation` in this frame is still interpolating.
    func noteActiveAnimation() {
        hasActiveAnimations = true
        timeVaryingNotes &+= 1
        stateTable.contentMemos.transientTaintThisFrame = true
        retainLog?.taint("activeAnimation", transient: true)
    }

    /// The transaction this build inherited from a `withAnimation` that ran
    /// since the last one — spec §3's "the **next frame build** carries that
    /// animation as ambient context on the passes, the way
    /// `LayoutPass.scrollContext` already is".
    ///
    /// A `let`, for `theme`'s reason: the two halves of one frame must not
    /// resolve the same transition under different animations. `Window` takes
    /// it from `Animation.parkedTransaction` once per drawn frame and hands it
    /// in here; a `Frame` built by a test defaults to `nil` and its callers
    /// fall back to the lexical `Animation.pendingTransaction`.
    let transaction: Animation?

    // MARK: - The transaction stack (plan task 13, ruling `AN-Y`)

    /// The transaction in effect at the element being visited: the root —
    /// `transaction` above, with the parked `disablesAnimations` — until a
    /// `TransactionScope` (`.animation(_:value:)`, `.transaction(_:)`) pushes
    /// its own around its content, in layout and paint (`withTransactionScope`).
    /// `LayoutPass.transaction` and `PaintPass.transaction` read its
    /// `animation`. The call stack is the stack, as for `environmentTop`.
    private(set) var transactionTop: Transaction

    /// Whether every change in this build snaps (ruling `CR-Q` item 3): the
    /// root transaction and every scope's carry no animation, whatever a
    /// `withAnimation`, `.animation(_:value:)` or `.transaction(_:)` says.
    /// Set only on the first frame's second build, which re-runs the tree in
    /// the scheme its preference chose: diffing it against the adopted first
    /// build is not a change anyone made, so nothing may animate or
    /// transition from it — the presented frame equals one build in the
    /// target scheme.
    let snapsEveryChange: Bool
    /// One byte for two `AS-V` reports, declared right after `snapsEveryChange` so it sits in that Bool's padding and `Frame` grows by nothing (`theRedoneWorkFieldsAddNothingToAnIdleFrame`):
    /// bit 1 a `.navigationDocument` was reported (a reported `nil` wins and clears the window's own
    /// `representedURL`), bit 2 a `.documentEdited` was reported, bit 4 its value. Post-order, the first wins.
    var collectedDocumentFlags: UInt8 = 0
    /// How many scrollers' content the build is inside (`CMG-H`): a plain counter, bumped around a scroller's content in all three
    /// passes by `inScrollerContent`; declared here, in the same Bool's padding, so `Frame` grows by nothing. `scopedValues` stamps a
    /// content margin with it when a scope writes the margin, and a scroller reads (`contentMarginsInEffect`) only the edges stamped
    /// with its own level.
    private(set) var scrollerNesting: UInt8 = 0

    /// How many `TransactionScope`s are open around the element being
    /// visited — part of `.animation(_:value:)`'s store key, so two scopes
    /// nested at one position keep separate values (spec test 1.11).
    private(set) var transactionDepth = 0

    /// Runs `body` with `transaction` as the top, restoring the previous top
    /// when it returns.
    func withTransactionScope<R>(_ transaction: Transaction, _ body: () -> R) -> R {
        let saved = transactionTop
        transactionTop = transaction
        if snapsEveryChange { transactionTop.animation = nil }
        transactionDepth += 1
        defer {
            transactionTop = saved
            transactionDepth -= 1
        }
        return body()
    }

    /// How many `LifecycleScope`s are open around the element being visited —
    /// part of a lifecycle entry's store key, so two lifecycle modifiers
    /// stacked at one position keep two entries (ruling `LC-C` item 2).
    private(set) var lifecycleDepth = 0

    /// The hover regions this frame registered (ruling `SV-N` item 2) — read
    /// by `Window`, which skips every hover recompute for a frame with none
    /// (`SV-U`).
    private(set) var hoverRegionCount = 0

    /// The pointer-style regions this frame registered (ruling `CI-H` item 7)
    /// — read by `Window`, which does no per-hitbox style work for a frame
    /// with none (`SV-U`'s shape).
    private(set) var pointerStyleRegionCount = 0

    /// How many key regions (`hoverKeyRegion`) and click-focusable press
    /// regions (`focusable(_:interactions:)` with `.edit`) this frame
    /// registered (rulings `KF-E` item 4, `KF-F` item 3): with neither, a key
    /// event and a press do no lookup.
    private(set) var keyRegionCount = 0
    private(set) var focusOnPressCount = 0
    /// The resign-only regions (`resignsFocusOnPress`, ruling `RF-C` item 2)
    /// this frame registered: not key regions, so `keyRegionCount` and the
    /// hover lookup never see them; a press does a lookup for them.
    private(set) var resignRegionCount = 0

    /// How a `PasteButton` reads the clipboard's types and its click reaches the items; stamped by
    /// `Window` (`CP-D`, `CP-M`).
    var clipboardAccess: ClipboardAccess?
    /// `PasteButton`s whose prepaint ran this frame; `Window` redraws for a clipboard change only while
    /// the last build held one (`CP-G`).
    private(set) var pasteButtonCount = 0

    /// A `PasteButton` was prepainted: counts it and taints the open prepaint recorders (`CP-H`, `CP-L`).
    func notePasteButton() {
        pasteButtonCount += 1
        prepaintLog?.taint("pasteButton")
    }

    /// Taints the paint recorders and the graft journal with `reason`: a `PasteButton` reads an ambient
    /// (the clipboard) that no retained record keys, so nothing holding one is replayed (`CP-H`, `CP-L`).
    func taintRetention(_ reason: String) {
        retainLog?.taint(reason)
        stateTable.contentMemos.journal.taint(reason)
    }

    /// The presentation scopes enclosing the one being laid out — the depth in
    /// its registry key (`SV-K` item 2, `LC-U`'s reason).
    private(set) var presentationDepth = 0

    /// The presentation records this build noted, in registration order
    /// (`SV-K` item 2), adopted by `Window` after the build.
    var presentationRecords: [PresentationRecord] = []
    /// Records noted per key this build — the occurrence rule (`MV-M` item 5).
    var presentationOccurrences: [GlobalElementID: Int] = [:]
    /// The records of ``presentationRecords`` a graft window journals (`RW-V`): `buildAudit` leaves them out of the
    /// `presentation` channel.
    var journaledPresentationNotes = 0

    /// The toolbar scopes this build noted, in build pre-order (ruling `MD-I`
    /// item 5) — the main tree's only: a presentation root's are dropped when
    /// it closes (`endPresentationPreferences`). Adopted by `Window` after the
    /// build.
    var toolbarRecords: [ToolbarRecord] = []

    /// Whether this build draws the window's toolbar as a strip (`MD-K`): the
    /// window's last `setToolbar` answered `false`. Set by `Window` before
    /// the build; `false` — today's path — everywhere else.
    var drawsToolbarStrip = false
    /// Whether this build laid a strip out (`drawsToolbarStrip` and at least
    /// one item) — read back by `Window`, whose one extra build runs when the
    /// strip's presence must change (`MD-K` item 5).
    private(set) var drewToolbarStrip = false

    /// The drawn menu bar's titles for this build (ruling `SG-A`), or `nil` —
    /// today's path — when the window draws no bar. Set by `Window` before the
    /// build.
    var menuBarTitles: [String]?
    /// The bar menu open in the window, highlighted on its title.
    var menuBarOpenIndex: Int?
    /// What a title's click runs: the window's open (`SG-A` item 8), holding
    /// the window weakly.
    var menuBarOpen: (@MainActor (Int) -> Void)?
    /// Whether this build laid the bar out, read back by `Window`
    /// (`drawnChromeHeight`).
    private(set) var drewMenuBar = false
    /// The drawn window buttons for this build (`CW-C`), or `nil` — today's path — when the window draws
    /// none. Set by `Window` before the build.
    var windowControls: WindowControlsSpec?
    /// Whether this build laid the window buttons out, read back by `Window`.
    private(set) var drewWindowControls = false

    /// Each title's rect in window points, as this build laid the bar out —
    /// the window's anchor and hover-switching table (`SG-A` item 8).
    var menuBarTitleFrames: [Bounds<Pixels>] = []

    func withPresentationScope<R>(_ body: () -> R) -> R {
        presentationDepth += 1
        defer { presentationDepth -= 1 }
        return body()
    }

    /// Runs `body` one lifecycle scope deeper.
    func withLifecycleScope<R>(_ body: () -> R) -> R {
        lifecycleDepth += 1
        defer { lifecycleDepth -= 1 }
        return body()
    }

    /// The window's `AnimationStore` (ruling `AN-AB`): animation state kept
    /// out of `StateTable`. A `Frame` built without a window gets a fresh one.
    let animationStore: AnimationStore

    /// CSS's `rem` basis for `Length.rem`. One value per frame.
    ///
    /// **M2 came and went without making this settable, and that was a
    /// decision rather than an oversight.** This comment used to predict that
    /// "the text system may make it settable in M2". It did not: `Text` carries
    /// its own `fontSize` in points and never consults this value, and `Frame`
    /// is only ever constructed with the 16 default from `Window` — so a `rem`
    /// still resolves against 16 whatever font a `Text` is using. The two are
    /// unrelated quantities that share a word: this one is the *document* root
    /// font size CSS resolves `rem` against, and M2 supplies a *per-element*
    /// size. Wiring one to the other needs a root-level text style, which no
    /// element has. Measured rather than assumed: `grep -rn "rootFontSize:"
    /// Sources/ Tests/` finds no caller that passes it to a `Frame` at all, so
    /// the default below is the only value the engine has ever seen.
    let rootFontSize: Double

    /// The theme in effect at the element being visited (spec §7.9): the
    /// nearest `.theme(_:)` scope's, else the root's (ruling EV-G).
    ///
    /// **Scoped now, and still fixed per scope for the whole frame.** It used
    /// to be a `let`, so the two halves of one frame could not resolve the same
    /// token differently. That property survives scoping: the root theme is a
    /// `let` (`rootTheme`), and a scope computes its values once, in layout,
    /// and re-pushes the stored result in prepaint and paint (ruling EV-V), so
    /// one element reads one theme in every phase. `Window` still swaps the
    /// root theme *between* frames and marks §4.4's dirty flag.
    ///
    /// Read **in place** from `environmentTop`, not through
    /// `environmentSnapshot()`, so it costs no copy and is not counted
    /// (ruling EV-O).
    ///
    /// Reachable from `PaintPass` only. Nothing in layout or prepaint consumes a
    /// colour — `LayoutPass` contributes `Style`, which has no colour field at
    /// all, and `PrepaintPass` reads resolved rects — so exposing it there would
    /// be an API with no reader. `EnvironmentValues.theme` is internal for the
    /// same reason.
    var theme: Theme { environmentTop.theme }

    /// The theme this frame was built with — `Window.theme`, handed in through
    /// `init`. The root environment's `theme` is stamped from this and from
    /// nothing else (ruling EV-H), so an in-module write to
    /// `rootEnvironment.theme` is silently re-stamped.
    private let rootTheme: Theme

    // MARK: - Environment (rulings EV-A, EV-H, EV-O, EV-U, EV-V)

    /// The environment in effect at the element being visited.
    ///
    /// Starts as `rootEnvironment` and is replaced only inside
    /// `withEnvironment`, which restores it when its body returns — so the
    /// call stack is the stack, and an unbalanced push is not expressible
    /// (the discipline `clipStack` and `scrollContextStack` use). Read in place
    /// by `theme`; handed out as a copy only by `environmentSnapshot()`.
    ///
    /// **The kernel's registration mark follows it** (`LD-B`): a node registered while the top reads
    /// right-to-left places its children mirrored, so `didSet` keeps
    /// `tree.registersRightToLeft` equal to the top's direction across the root setter, every
    /// `withEnvironment` push and its restoring pop. (`init` does not fire it: the root starts
    /// left-to-right and a `Frame` has not yet registered anything.)
    private(set) var environmentTop: EnvironmentValues {
        didSet {
            topFingerprint = nil
            let rightToLeft = environmentTop.layoutDirection == .rightToLeft
            if tree.registersRightToLeft != rightToLeft { tree.registersRightToLeft = rightToLeft }
        }
    }

    /// The fingerprint of `environmentTop`, once per top (`G47`): `nil` after any write to the top, put back by the scope that
    /// restores a top it saved. Never read outside `sharedEnvironmentFingerprint()`.
    private var topFingerprint: SharedFingerprint?

    /// The retained fingerprint of the current environment top, shared: the same box for every occurrence under one top, and,
    /// through the memo store's bounded slots, for the equal tops of the frames that follow.
    func sharedEnvironmentFingerprint() -> SharedFingerprint {
        if let cached = topFingerprint { return cached }
        let shared = stateTable.contentMemos.canonicalFingerprint(environmentTop.retainedFingerprint)
        topFingerprint = shared
        return shared
    }

    /// The readings of the `@Environment` properties a component binds, collected by `StateBinder.bind`
    /// while a memoized component is entering (`EE-A`); `nil` outside that window.
    var environmentReadings: [EnvironmentReading]?

    private var storedRootEnvironment: EnvironmentValues

    /// True from `render`'s first line to its last, and nowhere else (ruling
    /// EV-Z). Not cleared in a `defer`, for the reason `render`'s atlas bracket
    /// gives: the only way out of `render` early is a trap, which aborts.
    ///
    /// `private(set)`, not `private`: a lifecycle test reads it from inside an
    /// action to prove the action runs outside the build (ruling `LC-E`).
    private(set) var isRendering = false
    /// The window's frame instrumentation, stamped at the end of layout, prepaint and paint (`FP-B`); `nil` off.
    var timing: FrameTiming?

    /// The values every scope starts from: `Window.environment`, set by
    /// `Window.drawFrameIfNeeded` on the line after it builds this frame. A
    /// `Frame` built without a window (every test) keeps `EnvironmentValues()`,
    /// whose locale is the root locale `Locale(identifier: "")` (ruling EV-Y).
    ///
    /// **The setter re-stamps two fields** (rulings EV-H, EV-U, EV-AA):
    /// `theme` from the `theme:` this frame was built with, and `displayScale`
    /// from its scale factor. `Window.theme` stays the root theme's only
    /// source, and the root's scale is the drawable's, so
    /// `window.environment.theme = .dark` and
    /// `window.environment.displayScale = 3` — which compile — change nothing
    /// at the root. A scope below the root may write `displayScale` (EV-AA).
    ///
    /// **It also resets the top, so it traps while `render` runs** (ruling
    /// EV-Z). From inside a phase it would replace every open scope's values
    /// for the rest of that scope's content, and a scope's restoring `defer`
    /// would then put the enclosing values back — silently. Set it before a
    /// render or between two renders. Pinned by
    /// `aRootEnvironmentWriteDuringARenderTraps` (one arm per phase) and
    /// `aRootEnvironmentWriteBeforeAndBetweenRendersDoesNotTrap`.
    var rootEnvironment: EnvironmentValues {
        get { storedRootEnvironment }
        set {
            precondition(!isRendering,
                         "Frame.rootEnvironment set during render: it would replace every open scope's values (ruling EV-Z)")
            var values = newValue
            values.theme = rootTheme
            values.textSystemBox = storedRootEnvironment.textSystemBox
            values.displayScale = Self.displayScale(forScaleFactor: scaleFactor)
            storedRootEnvironment = values
            environmentTop = values
        }
    }

    /// The root's `displayScale`: the surface's scale factor, or 1 when it has
    /// not reported a usable one — a 0 or NaN from a backend still configuring
    /// itself would otherwise hand every reader a nonsense scale (ruling EV-AA;
    /// the guard that protected `pixelLength` before it was derived).
    private static func displayScale(forScaleFactor scale: Float) -> Double {
        guard scale.isFinite, scale > 0 else { return 1 }
        return Double(scale)
    }

    /// A writer's values: `write` applied to a copy of the **current top**, so
    /// a transform composes with what it inherits and a nearer writer wins
    /// (ruling EV-A). Called once per scope per frame, by
    /// `EnvironmentScope.requestGroupLayout` only (ruling EV-V).
    ///
    /// **A `.transform` cannot change `theme`**: it is put back from the top
    /// it copied, after the transform runs, because
    /// `.environment(\.self, EnvironmentValues())` compiles outside the module
    /// and would otherwise reset it (ruling EV-U). `.theme` is the one write
    /// that sets a theme. **`displayScale` is not re-stamped** (ruling EV-AA,
    /// which withdrew `EV-U`'s `pixelLength` half): a scope may write it, and a
    /// `\.self` reset reads 1, as in SwiftUI.
    func scopedValues(applying write: EnvironmentWrite) -> EnvironmentValues {
        environmentTransformCount += 1
        var values = environmentTop
        switch write {
        case .transform(let transform):
            transform(&values)
            if values.contentMargins.hasPendingStamp { values.contentMargins.settleStamps(at: scrollerNesting) }   // `CMG-H`
            values.theme = environmentTop.theme
            values.textSystemBox = environmentTop.textSystemBox   // GT-D: a reset keeps the measurer's system
            // A scope that changes the scheme gets the window's variant for
            // it (rulings `CR-K` item 2, `CR-S`): SwiftUI's subtree flips with
            // the write (probe `V1`), so the tokens flip too. Pinned by
            // `aColorSchemeScopeSelectsTheWindowsVariantForItsSubtree` and
            // `aSelfResetBelowADarkScopeReadsLightAndTheLightVariant`.
            if values.colorScheme != environmentTop.colorScheme {
                values.theme = values.colorScheme == .dark ? darkTheme : lightTheme
            }
        case .theme(let theme):
            values.theme = theme   // tokens only; `colorScheme` untouched (`CR-K` item 3)
        case .preferredColorScheme:
            break   // values unchanged: a preference is reported, not written (`CR-L` item 1)
        case .navigationTitle, .navigationDocument, .onOpenURL, .navigationSubtitle, .windowDismissBehavior,
             .windowTitleBarMetrics, .windowBackdrop, .documentEdited:
            break   // values unchanged: window preferences are reported (`AS-D` item 6, `AS-G` item 1)
        case .presentationBackground:
            break   // values unchanged: reported into the presentation's slot (`BG-B`)
        }
        return values
    }

    // MARK: - Colour scheme preference (rulings `CR-L`, `CR-T`)

    /// The window's light and dark themes (rulings `CR-K`, `CR-S`):
    /// `Window.lightTheme`/`darkTheme`, handed in through `init`. A scope that
    /// changes `colorScheme` sets its subtree's theme to the new scheme's
    /// variant. Frame fields, not environment fields — no scope writes them.
    let lightTheme: Theme
    let darkTheme: Theme

    /// How many `.preferredColorScheme` scopes enclose the element being
    /// built. Only a scope at depth 0 reports (`CR-L` item 3): an outer
    /// modifier replaces its content's value, `nil` included (probes `P5`,
    /// `P6`).
    private var colorSchemePreferenceDepth = 0
    /// The first non-nil top-level preference in the main tree, in build
    /// order (probes `P3`, `P4`, `P7`).
    private(set) var mainColorSchemePreference: ColorScheme?
    /// The first non-nil top-level preference inside a presentation root —
    /// a popover's chrome or an absolute `Deferred` — counted only when the
    /// main tree has none (`CR-T`).
    private(set) var presentationColorSchemePreference: ColorScheme?

    /// This frame's preference, read by `Window` after the build: the main
    /// tree's, else a presentation root's (`CR-T`).
    var collectedColorSchemePreference: ColorScheme? {
        mainColorSchemePreference ?? presentationColorSchemePreference
    }

    // MARK: Window preferences (rulings `AS-D`, `AS-G`)

    /// The first `.navigationTitle` reported in post-order this build, read
    /// by `Window` after it (`AS-D` item 2).
    var collectedNavigationTitle: String?
    /// The first `.navigationSubtitle` reported in **pre-order** (`AE-C`, probe `N9`, `N12`, `N13`: an outer
    /// subtitle beats an inner one, the first sibling beats the second).
    var collectedNavigationSubtitle: String?
    /// The first `.windowDismissBehavior` reported in post-order (`AE-C`, probe `D2`…`D4`).
    var collectedDismissBehavior: WindowInteractionBehavior?
    /// The first `.windowTitleBarMetrics` reported in post-order (`AS-R`).
    var collectedTitleBarMetrics: TitleBarMetrics?
    /// The first `.containerBackground(_:for: .window)` reported in post-order (`WB-D`).
    var collectedWindowBackdrop: WindowBackdropSpec?
    /// The opaque or translucent fill `Window` asks this frame to paint under the root because the platform
    /// cannot show the window backdrop itself (`WB-C`); `nil` for every window that did not set one.
    var windowBackdropFallback: Color?
    /// The first `.navigationDocument` reported in post-order (`AS-D` item 3).
    var collectedNavigationDocument: URL?
    // `collectedDocumentFlags` (`AS-V`) is declared next to `snapsEveryChange`, in that Bool's padding.
    var collectedDocumentEdited: Bool? {
        collectedDocumentFlags & 2 == 0 ? nil : collectedDocumentFlags & 4 != 0
    }
    /// The reported document, `.some(nil)` for a reported `nil`.
    var reportedNavigationDocument: URL?? {
        collectedDocumentFlags & 1 == 0 ? nil : .some(collectedNavigationDocument)
    }
    /// Every `.onOpenURL` present this build, in post-order (`AS-G` item 2).
    var openURLHandlers: [OpenURLHandler] = []

    // MARK: Content size limits (ruling `SV-L` item 2)

    /// Which of the root's limits `computeRootLayout` measures — the window's
    /// `windowResizability`, set by `Window` before the build. `.automatic`,
    /// the default, measures nothing.
    var contentSizeLimitsMode: WindowResizability = .automatic
    /// The root's answer at a zero proposal, under `.contentMinSize` or
    /// `.contentSize`; `nil` otherwise. Read by `Window` after the build.
    private(set) var contentMinimum: Size<Pixels>?
    /// The root's answer at an infinite proposal, under `.contentSize`; `nil`
    /// otherwise. An axis may be infinite (a greedy root): no maximum there.
    private(set) var contentMaximum: Size<Pixels>?

    private static func size(of measurement: LayoutMeasurement, plus top: Double = 0) -> Size<Pixels> {
        Size(width: Pixels(Float(measurement.size.width)), height: Pixels(Float(measurement.size.height + top)))
    }

    /// Runs `body` — a `.preferredColorScheme(value)` scope's content — after
    /// recording `value` if this scope is top-level and no earlier top-level
    /// scope decided (`CR-L` item 3). Called from both of `EnvironmentScope`'s
    /// layout entries (`OM-AI`'s two halves).
    func withColorSchemePreference<R>(_ value: ColorScheme?, _ body: () -> R) -> R {
        if colorSchemePreferenceDepth == 0 && mainColorSchemePreference == nil {
            mainColorSchemePreference = value
        }
        colorSchemePreferenceDepth += 1
        defer { colorSchemePreferenceDepth -= 1 }
        return body()
    }

    /// Opens a presentation candidate's content build (`CR-T`): preferences
    /// recorded inside it are kept apart from the main tree's, and its toolbar
    /// records can be dropped (`MD-I` item 5). Returns the main tree's value
    /// so far and the toolbar record count, for `endPresentationPreferences`.
    func beginPresentationPreferences() -> PresentationCollectionMark {
        let saved = mainColorSchemePreference
        mainColorSchemePreference = nil
        let background = presentationBackgroundSlot
        presentationBackgroundSlot = nil
        presentationBracketDepth += 1
        return PresentationCollectionMark(colorScheme: saved, toolbarCount: toolbarRecords.count,
                                          background: background)
    }

    /// The first `.presentationBackground` reported inside the presentation bracket being built
    /// (`BG-B`): the innermost wins. Read by `AnchoredPresentation` between its content's build and
    /// `endPresentationPreferences`, which restores the enclosing bracket's value. Never written
    /// outside a bracket, so the main tree has none.
    private(set) var presentationBackgroundSlot: PresentationBackgroundSpec?
    /// How many presentation brackets are open (a scope outside every one reports nothing).
    private var presentationBracketDepth = 0

    /// A `.presentationBackground` scope's report, after its content built (`BG-B`).
    func reportPresentationBackground(_ spec: PresentationBackgroundSpec) {
        guard presentationBracketDepth > 0, presentationBackgroundSlot == nil else { return }
        presentationBackgroundSlot = spec
    }

    /// What `beginPresentationPreferences` saved: the main tree's colour-scheme
    /// preference so far (`CR-T`) and how many toolbar records preceded the
    /// candidate's content (`MD-I` item 5).
    struct PresentationCollectionMark {
        let colorScheme: ColorScheme?
        let toolbarCount: Int
        /// The enclosing bracket's background slot (`BG-B`).
        let background: PresentationBackgroundSpec?
    }

    /// Closes what `beginPresentationPreferences` opened. A presentation
    /// root's first preference goes to the presentation slot; content that
    /// turned out not to be one (an in-flow `Deferred`) is the main tree, in
    /// build order.
    func endPresentationPreferences(saved mark: PresentationCollectionMark, isPresentation: Bool) {
        presentationBackgroundSlot = mark.background
        presentationBracketDepth -= 1
        let saved = mark.colorScheme
        let inner = mainColorSchemePreference
        // A presentation root's toolbars are ignored (`MD-I` item 5, probe
        // `PO`): only the records its content appended are dropped.
        if isPresentation, toolbarRecords.count > mark.toolbarCount {
            toolbarRecords.removeSubrange(mark.toolbarCount...)
        }
        if isPresentation {
            if presentationColorSchemePreference == nil { presentationColorSchemePreference = inner }
            mainColorSchemePreference = saved
        } else {
            mainColorSchemePreference = saved ?? inner
        }
    }

    /// Runs `body` with `values` as the top, restoring the previous top when it
    /// returns. The saved top lives in this call's own local, so nesting is the
    /// call stack.
    func withEnvironment<R>(_ values: EnvironmentValues, _ body: () -> R) -> R {
        environmentPushCount += 1
        let saved = environmentTop
        let savedFingerprint = topFingerprint
        environmentTop = values
        defer { environmentTop = saved; topFingerprint = savedFingerprint }
        return body()
    }

    /// Runs `body` with `backgroundProminence` `.increased` in the top environment, **in place**: no copy of the whole
    /// values (the cost of `withEnvironment`), and the one field restored on the way out. The three phases of a selected
    /// row each run inside it, so a component's `@Environment` read at build, and the retained fingerprint at prepaint
    /// and paint, see the same value (`OG-Q`). Rows not selected never come through here.
    func withIncreasedProminence<R>(_ body: () -> R) -> R {
        let saved = environmentTop.backgroundProminence
        environmentTop.backgroundProminence = .increased
        defer { environmentTop.backgroundProminence = saved }
        return body()
    }

    /// Runs `body`, a scroller's content, one scroller level deeper (`CMG-H`). Nothing is written to the environment.
    func inScrollerContent<R>(_ body: () -> R) -> R {
        scrollerNesting &+= 1
        defer { scrollerNesting &-= 1 }
        return body()
    }

    /// The content margins the scroller being built, painted or laid out reads (`CMG-H`): the edges written at its own
    /// scroller level, never one written above an enclosing scroller (SwiftUI's nested scroller keeps its content where it
    /// sits whatever the outer scroller's margins, probe `swiftui-nested-content-margins.swift` `C1`..`C4`; a margin written
    /// on the nested scroller or between the two applies, `C6`). No margin set, or none inside a scroller: `environmentTop`'s.
    var contentMarginsInEffect: ContentMargins {
        environmentTop.contentMargins.visible(at: scrollerNesting)
    }

    /// A copy of the top, for a public reader: `pass.environment`, or a bind of
    /// a type that declares an `@Environment`. The framework's own reads
    /// (`theme`) read the top in place and do not come through here.
    func environmentSnapshot() -> EnvironmentValues {
        environmentSnapshotCount += 1
        return environmentTop
    }

    /// Test observables for ruling EV-O. A tree with no writer pushes 0 and
    /// transforms 0; W writers push 3W and transform W per frame; a tree with
    /// no reader snapshots 0, however large. No production reader.
    private(set) var environmentPushCount = 0
    private(set) var environmentSnapshotCount = 0
    private(set) var environmentTransformCount = 0

    /// Layout nodes for this frame.
    ///
    /// **A `LayoutNodeID` *can* outlive the frame that minted it, which is why
    /// the tree is stamped.** It was tempting to argue the opposite — a `Frame`
    /// is built per frame, its tree is never `reset`, so id and storage die
    /// together — but that is a claim about the tree, not about the id, and the
    /// id is a `Sendable` value an element may copy anywhere. The carrier that
    /// makes m1a's ruling C-3 reachable here is `pass.withState`: its `S` is
    /// unconstrained, so an element may stash a `LayoutNodeID` in the
    /// cross-frame state table and read it back next frame, against a tree that
    /// no longer knows it. Nothing in the type system prevents that, and a
    /// stored property on a reused element value is a second, narrower route.
    ///
    /// So the hazard is closed rather than argued away: every `Frame` draws a
    /// fresh generation from `nextTreeGeneration`, and `LayoutTree` rejects an
    /// id from any other. A stale id now traps at the accessor instead of
    /// silently returning whatever node shares its index.
    let tree: LayoutTree

    /// Source of `LayoutTree` generations, one per `Frame`, never reused.
    ///
    /// A plain `static var` and not an atomic: it is isolated to the main actor
    /// by `Frame`'s own `@MainActor`, so the compiler — not a comment — is what
    /// rules out a concurrent increment. `UInt64` at one per frame overflows
    /// after about 10^11 years at 120 Hz.
    private static var nextTreeGeneration: UInt64 = 1

    /// Primitives emitted during paint. Written only through `fill`.
    private(set) var scene = Scene()

    /// Clip and translation, innermost last. Both are in **logical points**;
    /// `fill` and `draw` scale on the way to the scene as they already do.
    ///
    /// **This is emission state, not geometry.** `bounds(of:)` keeps returning
    /// what the engine computed, untranslated — a child that fills its own
    /// resolved bounds is translated automatically and needs to know nothing
    /// about scrolling. It is the same division `fill` already makes for the
    /// scale factor, and for the same reason: a caller who could see the value
    /// would apply it a second time.
    private var clipStack: [(clip: Bounds<Pixels>, offset: Point<Pixels>, radii: Corners<Pixels>)] = []

    /// The clip currently in effect, in logical points. The whole surface when
    /// no `clipped(to:offsetBy:)` block is active — the same "no clip" answer
    /// `fill`/`draw` always passed before this stack existed.
    var activeClip: Bounds<Pixels> {
        guard clipBase > 0 else {
            // Indexed, not `.last`: the generic accessor allocates a coroutine frame per call in a debug
            // build, and this runs once per glyph (`CV-R`).
            if !clipStack.isEmpty { return clipStack[clipStack.count - 1].clip }
            return Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: contentSize)
        }
        return clipStack.count > clipBase ? clipStack[clipStack.count - 1].clip : Self.unboundedLocalClip
    }

    /// The first `clipStack` entry `activeClip` reads (ruling `GX-G`): 0 —
    /// every entry — outside every render effect. A non-flattening effect scope
    /// (always, in prepaint) sets it to the stack's depth at its entry, so the
    /// clips pushed inside it intersect among themselves in its LOCAL space and
    /// the clip outside becomes the scope's outer mask; a `Deferred` sets it
    /// below its root clip. `activeOffset` ignores it: the scroll translation
    /// stays in force inside an effect. Restored by whoever moved it.
    var clipBase = 0

    /// The clip depth at the entry of the innermost open **flattening** paint
    /// effect (ruling `GX-X`, the LF-a fix), `nil` outside every one (`GX-Y`:
    /// an `Int` with 0 for "none" could not tell a scope opened at depth 0, the
    /// window root, from no scope). A `Deferred` needs no reset: it raises
    /// `clipBase` to its entry depth and pushes its root clip at once, so
    /// `atFlatteningEntry` is false inside it. The first clip pushed inside such a scope
    /// (`clipStack.count` equal to it, with no non-flattening split above it)
    /// does **not** intersect the clip in force at the scope's entry — that
    /// clip is in the space the effect maps INTO, the pushed one in the
    /// content's — so clips pushed inside intersect among themselves in local
    /// space, are mapped by the scope, and only then are cut by the entry clip
    /// (`insertThroughScopes`). Unlike `clipBase` it leaves `activeClip` alone:
    /// a primitive with no clip pushed inside still reads the entry clip, as
    /// before. Restored by whoever moved it.
    var flatteningClipBase: Int? = nil

    /// Whether the clip in force now was read at or outside the entry of the
    /// innermost open flattening effect, with no non-flattening split nearer
    /// (`GX-Y`): no clip has been pushed since that scope opened, so
    /// `activeClip` is its entry clip, in the space it maps INTO — not the
    /// content's. A clip pushed now intersects nothing (`pushClip`), and a
    /// flattening scope opened now has no entry clip of its own to cut by: the
    /// enclosing one's cut, after its map, covers it.
    var atFlatteningEntry: Bool {
        guard let base = flatteningClipBase else { return false }
        return base >= clipBase && clipStack.count == base
    }

    /// The clip a render effect's content sees before any clip is pushed inside
    /// it: unbounded, in local points (`GX-G`).
    static let unboundedLocalClip = Bounds(origin: Point(x: Pixels(-1_000_000), y: Pixels(-1_000_000)),
                                           size: Size(width: Pixels(2_000_000), height: Pixels(2_000_000)))

    /// The corner radii of the clip currently in effect, in logical points.
    /// All zero — a square clip — when no `clipped(to:offsetBy:)` block is
    /// active, or when one is active but was pushed with no radii (every call
    /// site written before this existed).
    var activeClipRadii: Corners<Pixels> {
        guard clipBase > 0 else {
            if !clipStack.isEmpty { return clipStack[clipStack.count - 1].radii }   // indexed: see `activeClip`
            return Corners(all: Pixels(0))
        }
        return clipStack.count > clipBase ? clipStack[clipStack.count - 1].radii : Corners(all: Pixels(0))
    }

    /// The translation currently in effect, in logical points. Zero when no
    /// `clipped(to:offsetBy:)` block is active.
    var activeOffset: Point<Pixels> {
        if !clipStack.isEmpty { return clipStack[clipStack.count - 1].offset }   // indexed: see `activeClip`
        return Point(x: Pixels(0), y: Pixels(0))
    }

    /// Layers, shaped exactly like `clipStack` above and for the same reason:
    /// `deferred` pushes one, `fill`/`draw` stamp whichever is active, and the
    /// closure form that pushes it keeps the stack balanced.
    private var layerStack: [Int] = []

    /// Multiplicative opacity scopes used by native paint modifiers.
    private var opacityStack: [Float] = []
    var activeOpacity: Float {
        // The same left-to-right product as `reduce(1, *)`, without its per-element generic call in a debug build.
        var product: Float = 1
        var i = 0
        while i < opacityStack.count {
            product *= opacityStack[i]
            i += 1
        }
        return product
    }
    func pushOpacity(_ opacity: Float) { opacityStack.append(opacity) }
    func popOpacity() { opacityStack.removeLast() }

    /// Runs `body` with the opacity stack empty and restores it after (`GO-A`): the content of an opacity group is
    /// drawn unfaded, and the group composites at the entry opacity instead.
    func withOpacityBase(_ body: () -> Void) {
        let saved = opacityStack
        opacityStack = []
        body()
        opacityStack = saved
    }

    /// The layer currently in effect. `0` — ordinary paint order — when no
    /// `deferred` block is active, the same "nothing special" answer
    /// `activeClip` gives an empty `clipStack`.
    var activeLayer: Int { layerStack.last ?? 0 }

    /// `deferred`'s hoist target. One constant, not a counter: design spec §1
    /// rules out an arbitrary stacking-context system, so `Deferred` is a
    /// single hoist and every instance — nested or not — lands on the same
    /// layer.
    static let rootLayer = 1

    /// Pushes the root layer. Balanced by `popLayer`, reached only through
    /// `deferred`'s `defer`.
    ///
    /// **While collecting accessibility it also opens a portal** (ruling AB-V):
    /// each `Deferred` scope gets a fresh per-frame ordinal, nested ones
    /// included, and every record made inside carries the innermost. The layer
    /// itself cannot serve: every portal shares `rootLayer`, so a portal nested
    /// in a portal would look like its parent's content.
    func pushLayer() {
        retainLog?.taint("portal")
        layerStack.append(Self.rootLayer)
        if collectsAccessibility {
            portalCount += 1
            portalStack.append(portalCount)
        }
    }

    /// Pops one level pushed by `pushLayer`.
    func popLayer() {
        layerStack.removeLast()
        if collectsAccessibility { portalStack.removeLast() }
    }

    /// Portal ordinals issued this frame, and the ones open now, innermost last
    /// (AB-V). Untouched while not collecting.
    private var portalCount = 0
    private var portalStack: [Int] = []

    /// Pushes an **intersected** clip (radii included, see `intersect(_:radii:_:radii:)`)
    /// and an **accumulated** offset.
    ///
    /// Intersection rather than replacement is what makes nesting correct: an
    /// inner clip wider than its outer must not widen it, or a nested scroller
    /// paints over its parent's chrome. Pinned by
    /// `nestedClipsIntersectRatherThanReplace`.
    ///
    /// **`bounds` is translated by `activeOffset` before the intersection, and
    /// it was not until plan task 5** (ruling `OM-U`; CLAUDE.md's divergence 15,
    /// now retired). `activeClip` is in surface space — `fill` and
    /// `insertHitbox` both translate on the way in — so intersecting an
    /// untranslated rect into it compared two different coordinate spaces.
    /// Inside a scrolled ancestor the inner clip came out at the engine's stored
    /// y rather than the painted one, and once the ancestor had scrolled far
    /// enough the intersection was **empty**: the subtree laid out correctly,
    /// routed wheel events correctly, and drew nothing.
    ///
    /// It was deferred while `ScrollView` was the only caller. Lane 2 of that
    /// task put `pass.clipped(to: bounds, …)` behind a public `.clipped()` on
    /// every `Box`/`Stack`/`Text`/`ModifierLayer`, which changes the defect's
    /// reach from "a `ScrollView` inside a scrolled `ScrollView`" to "any
    /// element inside one" — a `.clipped()` row in the demo's 500-row list would
    /// blank itself on the first scroll. The added term is a **no-op wherever
    /// `activeOffset == 0`**, which is every non-nested scroller in existence,
    /// so it moves no existing pixel. Pinned by
    /// `aNestedScrollViewInsideAScrolledOneGetsAnEmptyContentMask` (inverted in
    /// the same commit) and
    /// `aClippedBoxInsideAScrolledScrollViewClipsWhereItPaints`.
    func pushClip(_ bounds: Bounds<Pixels>, offset: Point<Pixels>,
                  radii: Corners<Pixels> = Corners(all: Pixels(0)), painted: Bool = false, seenThrough: Bool = false) {
        let atEntry = atFlatteningEntry
        let pushed = Self.pushedClip(bounds, offset: offset, radii: radii, activeClip: activeClip,
                                     activeRadii: activeClipRadii, activeOffset: activeOffset, atFlatteningEntry: atEntry)
        clipStack.append((pushed.clip, pushed.offset, pushed.radii))
        prepaintLog?.notePush(bounds: bounds, offset: offset, radii: radii, atFlatteningEntry: atEntry, depth: clipStack.count,
                              hitboxes: hitboxes.count, emissions: axEmissions.count)
        retainLog?.notePush(bounds: bounds, offset: offset, radii: radii, crosses: pushed.crosses, atFlatteningEntry: atEntry,
                            depth: clipStack.count, painted: painted, seenThrough: seenThrough,
                            rangeCount: animationStore.transitions.ranges.count)
    }

    /// The level `pushClip` pushes onto the clip in force (`FS-V`): **the one copy of its arithmetic**, which a moved paint
    /// record folds again from the clips it recorded (`RetainedTranslation`), so the fold and a fresh frame cannot differ by an
    /// expression. `crosses` is the intersection's own report (`intersectReportingCrossing`): the pair took the square-box fallback.
    static func pushedClip(_ bounds: Bounds<Pixels>, offset: Point<Pixels>, radii: Corners<Pixels>,
                           activeClip: Bounds<Pixels>, activeRadii: Corners<Pixels>, activeOffset: Point<Pixels>,
                           atFlatteningEntry: Bool)
        -> (clip: Bounds<Pixels>, radii: Corners<Pixels>, offset: Point<Pixels>, crosses: Bool) {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        // The first push inside a flattening effect intersects nothing outside
        // it (`GX-X`): `activeClip` there is the entry clip, in another space.
        let result = atFlatteningEntry
            ? (bounds: translated, radii: radii, crosses: false)
            : intersectReportingCrossing(activeClip, radii: activeRadii, translated, radii: radii)
        let composed = Point(x: Pixels(activeOffset.x.value + offset.x.value),
                             y: Pixels(activeOffset.y.value + offset.y.value))
        return (result.bounds, result.radii, composed, result.crosses)
    }

    /// Pops one level pushed by `pushClip` (or `pushRootClip` below —
    /// `clipStack` does not distinguish how a level was pushed, only how it is
    /// popped). Callers reach this only through `clipped(to:offsetBy:)`'s or
    /// `deferred`'s `defer`, which is what keeps the stack balanced — see
    /// those methods' doc comments.
    func popClip() {
        clipStack.removeLast()
        prepaintLog?.notePop(hitboxes: hitboxes.count, emissions: axEmissions.count)
        retainLog?.notePop(rangeCount: animationStore.transitions.ranges.count)
    }

    /// Pushes a clip covering the whole surface with **no accumulated
    /// offset** — `Deferred`'s escape, as opposed to `pushClip`'s intersect-
    /// and-accumulate. `Deferred` is a portal (spec §4.2): a modal painted
    /// from inside a scrolled `ScrollView` must not inherit that scroll's
    /// translation any more than it inherits the viewport's clip, or it would
    /// slide with the content it is meant to cover. Popped exactly like an
    /// ordinary level, by `popClip`.
    func pushRootClip() {
        clipStack.append((Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: contentSize),
                          Point(x: Pixels(0), y: Pixels(0)),
                          Corners(all: Pixels(0))))
        prepaintLog?.notePush(bounds: Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: contentSize),
                              offset: Point(x: Pixels(0), y: Pixels(0)), radii: Corners(all: Pixels(0)), atFlatteningEntry: false,
                              depth: clipStack.count, root: true, hitboxes: hitboxes.count, emissions: axEmissions.count)
        retainLog?.notePush(bounds: Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: contentSize),
                            offset: Point(x: Pixels(0), y: Pixels(0)), radii: Corners(all: Pixels(0)), crosses: false,
                            atFlatteningEntry: false, depth: clipStack.count, root: true)
    }

    /// The innermost active `ScrollView`'s ambient context.
    ///
    /// **What it shares with `clipStack` above is the nesting discipline, and
    /// nothing else.** Both are pushed before descending into a subtree and
    /// popped after via `defer` — through `LayoutPass.withScrollContext` here,
    /// `PrepaintPass`/`PaintPass.clipped(to:offsetBy:)` there — so nesting and
    /// an unbalanced push behave the same way in both. They do **not** share a
    /// phase, a payload or an escape rule: this one exists only during
    /// `requestLayout`, carries a scroll offset rather than a rectangle, and
    /// `Deferred`'s portal reaches it by `pushAbsentScrollContext` below rather
    /// than by `pushRootClip`. An earlier version of this comment said the two
    /// were shaped "exactly alike and for the same reason", which read as
    /// "`Deferred` resets this too" at a time when nothing reset it at all.
    ///
    /// **The element is `ScrollContext?`, not `ScrollContext`, because
    /// `Deferred` must be able to push the ABSENCE of one.** A subtree that has
    /// escaped a scroller's clip and translation has escaped its windowing too,
    /// so it needs the answer a subtree outside every `ScrollView` gets — and
    /// popping the enclosing entry instead would expose the *next* scroller
    /// out, which is a different wrong answer.
    private var scrollContextStack: [ScrollContext?] = []

    /// The scroll context currently in effect, or `nil` outside every
    /// `ScrollView`'s subtree — the same "nothing special" answer `activeClip`
    /// gives an empty `clipStack`. A `nil` pushed by
    /// `pushAbsentScrollContext` reads back identically, by design.
    var activeScrollContext: ScrollContext? {
        scrollContextStack.last ?? nil
    }

    /// How many scroll contexts (or absences) are pushed: a graft window's depth, to tell a read of a scroller outside the occurrence from one inside it.
    var scrollContextDepth: Int { scrollContextStack.count }

    /// A layout read the published scroll context: journalled with the depth it was read at, so a graft of the occurrence is refused when that
    /// scroller's offset, viewport or end-pinning is no longer what the build windowed against (`graftDependenciesHold`). A lazy container,
    /// a `List` and a table body windowed against an offset the key did not hold: a scroll step grafted the stale window.
    @inline(never)
    func noteScrollContextRead() {
        let journal = stateTable.contentMemos.journal
        if journal.isRecording { journal.record(.scrollContextRead(activeScrollContext, scrollContextStack.count)) }
    }

    /// Pushes a scroll context. Balanced by `popScrollContext`, reached only
    /// through `LayoutPass.withScrollContext`'s `defer`.
    func pushScrollContext(_ context: ScrollContext) {
        scrollContextStack.append(context)
    }

    /// Pushes the ABSENCE of a scroll context — `Deferred`'s layout-phase
    /// escape, the counterpart to `pushRootClip` on the clip stack.
    ///
    /// A `Deferred` subtree paints against the whole surface at zero offset
    /// (ruling AP-I: escaping the clip without the offset is half a portal),
    /// so a `List` inside one is not being scrolled by the `ScrollView` it was
    /// declared in and must not window against that scroller's offset. Popped
    /// exactly like an ordinary level, by `popScrollContext`.
    func pushAbsentScrollContext() {
        scrollContextStack.append(nil)
    }

    /// Sets the innermost scroll context's `nest` in place and returns the one it held (`LZ-AB`): a lazy container tells the
    /// containers inside its units where the unit is. No push, so no allocation; nothing happens outside every scroller.
    func exchangeScrollNest(_ nest: ScrollNest?) -> ScrollNest? {
        let depth = scrollContextStack.count
        guard depth > 0, var context = scrollContextStack[depth - 1] else { return nil }
        let old = context.nest
        context.nest = nest
        scrollContextStack[depth - 1] = context
        return old
    }

    /// The window's content extent along `axis`, the bound a container nested in a lazy unit windows by on a cold frame, when the
    /// scroller's own viewport is not yet known (`LZ-AB`): no viewport is larger.
    func windowExtent(along axis: ScrollAxis) -> Double {
        Double(axis == .vertical ? contentSize.height.value : contentSize.width.value)
    }

    /// Pops one level pushed by `pushScrollContext` or
    /// `pushAbsentScrollContext`.
    func popScrollContext() {
        scrollContextStack.removeLast()
    }

    /// The innermost scroller whose content is being prepainted — ruling
    /// `DD-F` item 2's prepaint frame. `ScrollView` and `ProposalScrollView`
    /// push one around their content's prepaint (`PrepaintPass.inScroller`);
    /// `List` reads it to measure its own origin within the scroller's content
    /// and to see whether the window it built is stale.
    ///
    /// **`ScrollerFrame?`, for `scrollContextStack`'s reason**: `Deferred`
    /// pushes the ABSENCE of one (`PrepaintPass.deferred`), since a portal has
    /// escaped its scroller — popping the entry instead would expose the next
    /// scroller out, a different wrong answer. Prepaint-only; empty between
    /// phases.
    private var scrollerFrameStack: [ScrollerFrame?] = []

    /// The scroller frame in effect, or `nil` outside every scroller (or
    /// inside a `Deferred`).
    var activeScrollerFrame: ScrollerFrame? { scrollerFrameStack.last ?? nil }

    /// Balanced by `popScrollerFrame`, reached only through a `defer`.
    func pushScrollerFrame(_ frame: ScrollerFrame?) { scrollerFrameStack.append(frame) }

    func popScrollerFrame() { scrollerFrameStack.removeLast() }

    /// The axis-aligned intersection of two bounds. Either dimension can go to
    /// zero (or below, clamped to zero) when the two do not overlap; it never
    /// goes negative.
    static func intersect(_ a: Bounds<Pixels>, _ b: Bounds<Pixels>) -> Bounds<Pixels> {
        let x0 = max(a.origin.x.value, b.origin.x.value)
        let y0 = max(a.origin.y.value, b.origin.y.value)
        let x1 = min(a.origin.x.value + a.size.width.value,
                     b.origin.x.value + b.size.width.value)
        let y1 = min(a.origin.y.value + a.size.height.value,
                     b.origin.y.value + b.size.height.value)
        return Bounds(origin: Point(x: Pixels(x0), y: Pixels(y0)),
                      size: Size(width: Pixels(max(0, x1 - x0)),
                                 height: Pixels(max(0, y1 - y0))))
    }

    /// The axis-aligned intersection of two clips, **carrying radii** — the
    /// half of ruling CL-A's follow-on this milestone closes.
    ///
    /// **Two rounded rects do not intersect into a rounded rect in general**:
    /// the true shape can need a distinct curve at each corner where the two
    /// rounded regions overlap. This function does not attempt that shape. It
    /// uses two cases where a rounded intersection collapses exactly, and
    /// falls back to a square-cornered box otherwise:
    ///
    /// 1. **`outer` has NO rounding at all**, and `inner`'s bounding box sits
    ///    inside `outer`'s (touching an edge is fine — a straight edge has no
    ///    curve to interact with). `outer` then contributes nothing to the
    ///    shape at all, so the intersection is exactly `inner`, radii and all.
    ///    This is the common case: a single top-level `ScrollView` pushes its
    ///    first clip against the frame's whole-surface (zero-radius) default,
    ///    and its own bounds are routinely FLUSH with that default — a
    ///    full-bleed list has no padding to keep it "strictly" inside.
    /// 2. **`inner`'s bounding box sits STRICTLY inside `outer`'s** — not
    ///    touching or crossing any of its four edges — regardless of
    ///    `outer`'s own rounding. The intersection of the two REGIONS still
    ///    reduces to `inner` alone here: `outer`'s curve only removes area
    ///    outside its own bounding box, which `inner` never reaches. This is
    ///    what a NESTED `ScrollView` gets — one rounded clip strictly inside
    ///    another — once ordinary padding is in play.
    ///
    /// **What this gets wrong, on purpose, and why nothing in this corpus
    /// notices.** Case 2's containment check is against `outer`'s bounding
    /// BOX, not its rounded shape: an `inner` clip that sits inside `outer`'s
    /// box but reaches into the disk `outer`'s OWN corner rounds away — a
    /// small `inner` clip tucked into `outer`'s corner — is still accepted as
    /// "strictly inside" and keeps `inner`'s radii un-clipped by `outer`'s
    /// curve there, so a corner of `inner` can paint past where the true
    /// intersection would stop. Not reachable today: `ScrollView` is the only
    /// production caller and nests at most one clip inside another, so no
    /// fixture or test in this corpus nests two DIFFERENTLY-rounded clips
    /// close enough to a shared corner to see it. Whenever neither case
    /// applies — `outer` is itself rounded AND `inner` merely touches or
    /// crosses its bounding box, or is larger than it — this falls back to
    /// the plain intersected box (`intersect(_:_:)` above) with SQUARE
    /// corners: the tighter box, rounding dropped rather than guessed at —
    /// **unless** (since plan task 11 part 2, `TE-AJ` item 5) one rounded
    /// rect lies exactly inside the other (case 3 below), when the contained
    /// one's radii are the exact answer. Two that cross still get the square
    /// box here; the painter masks the difference away (divergence 92 retired, `CM-B`).
    static func intersect(_ outer: Bounds<Pixels>, radii outerRadii: Corners<Pixels>,
                          _ inner: Bounds<Pixels>, radii innerRadii: Corners<Pixels>)
        -> (bounds: Bounds<Pixels>, radii: Corners<Pixels>) {
        let result = intersectReportingCrossing(outer, radii: outerRadii, inner, radii: innerRadii)
        return (result.bounds, result.radii)
    }

    /// Whether two clips take ``intersect(_:radii:_:radii:)``'s last square fallback with some rounding in play: the one case
    /// whose answer is not exact (divergence 92), which a mask of the second clip makes exact (`CM-B`).
    ///
    /// **Only where the square box is wrong.** The box draws a point the exact pair would not only inside a rounded corner's cut
    /// (the square beyond its disc), so a pair whose box never reaches one of the four-times-two corner cuts is exact as it is
    /// and needs no mask: a rounded card flush with a rounded panel's side but clear of its corners costs nothing.
    static func clipsCross(_ outer: Bounds<Pixels>, radii outerRadii: Corners<Pixels>,
                           _ inner: Bounds<Pixels>, radii innerRadii: Corners<Pixels>) -> Bool {
        let result = intersectReportingCrossing(outer, radii: outerRadii, inner, radii: innerRadii)
        guard result.crosses else { return false }
        return boxReachesACornerCut(result.bounds, outer, outerRadii) || boxReachesACornerCut(result.bounds, inner, innerRadii)
    }

    /// Whether `box` (inside `rect`) holds a point in one of `rect`'s rounded corner cuts: the square of side `radius` at the
    /// corner, outside the disc inscribed in it. The overlap of the box and the square reaches outside the disc exactly when its
    /// farthest corner from the disc's centre is past the radius.
    private static func boxReachesACornerCut(_ box: Bounds<Pixels>, _ rect: Bounds<Pixels>, _ radii: Corners<Pixels>) -> Bool {
        let x0 = rect.origin.x.value, y0 = rect.origin.y.value
        let x1 = x0 + rect.size.width.value, y1 = y0 + rect.size.height.value
        let limit = max(0, min(rect.size.width.value, rect.size.height.value) / 2)
        let bx0 = box.origin.x.value, by0 = box.origin.y.value
        let bx1 = bx0 + box.size.width.value, by1 = by0 + box.size.height.value
        // (corner x, corner y, direction x, direction y, radius): the square runs from the corner inward.
        let corners: [(Float, Float, Float, Float, Float)] = [
            (x0, y0, 1, 1, radii.topLeft.value), (x1, y0, -1, 1, radii.topRight.value),
            (x1, y1, -1, -1, radii.bottomRight.value), (x0, y1, 1, -1, radii.bottomLeft.value),
        ]
        for (cx, cy, dx, dy, requested) in corners {
            let r = min(max(requested, 0), limit)
            guard r > 0 else { continue }
            // The square [cx, cx + dx r] x [cy, cy + dy r], as an ordered rect, cut by the box.
            let sx0 = min(cx, cx + dx * r), sx1 = max(cx, cx + dx * r)
            let sy0 = min(cy, cy + dy * r), sy1 = max(cy, cy + dy * r)
            let ox0 = max(sx0, bx0), ox1 = min(sx1, bx1), oy0 = max(sy0, by0), oy1 = min(sy1, by1)
            guard ox1 > ox0, oy1 > oy0 else { continue }
            let centreX = cx + dx * r, centreY = cy + dy * r
            let farX = max(abs(ox0 - centreX), abs(ox1 - centreX)), farY = max(abs(oy0 - centreY), abs(oy1 - centreY))
            if farX * farX + farY * farY > r * r + 1e-3 { return true }
        }
        return false
    }

    /// ``intersect(_:radii:_:radii:)`` and whether it fell to the square box between two clips of which one is rounded.
    static func intersectReportingCrossing(_ outer: Bounds<Pixels>, radii outerRadii: Corners<Pixels>,
                                           _ inner: Bounds<Pixels>, radii innerRadii: Corners<Pixels>)
        -> (bounds: Bounds<Pixels>, radii: Corners<Pixels>, crosses: Bool) {
        let bounds = intersect(outer, inner)

        let containedNonStrict =
            inner.origin.x.value >= outer.origin.x.value &&
            inner.origin.y.value >= outer.origin.y.value &&
            inner.origin.x.value + inner.size.width.value
                <= outer.origin.x.value + outer.size.width.value &&
            inner.origin.y.value + inner.size.height.value
                <= outer.origin.y.value + outer.size.height.value
        let outerIsSquare = outerRadii.topLeft == Pixels(0) && outerRadii.topRight == Pixels(0) &&
            outerRadii.bottomRight == Pixels(0) && outerRadii.bottomLeft == Pixels(0)
        if outerIsSquare && containedNonStrict {
            return (bounds, innerRadii, false)
        }

        let strictlyInside =
            inner.origin.x.value > outer.origin.x.value &&
            inner.origin.y.value > outer.origin.y.value &&
            inner.origin.x.value + inner.size.width.value
                < outer.origin.x.value + outer.size.width.value &&
            inner.origin.y.value + inner.size.height.value
                < outer.origin.y.value + outer.size.height.value
        if strictlyInside { return (bounds, innerRadii, false) }

        // 3. (plan task 11 part 2, `TE-AJ` item 5, run AFTER the two cases
        //    above so every answer they gave stands — `TE-AQ` item 12) An
        //    inner rounded rect CONTAINED in the outer rounded rect keeps its
        //    radii, and the mirror keeps the outer's. Exact: a rounded rect
        //    with circular corners is the convex hull of its four corner discs,
        //    so it lies inside a convex shape iff each disc does —
        //    `sdf(other, cᵢ) ≤ −rᵢ` at each corner centre. Probe C6 (a capsule
        //    clip then a circle clip equals the circle alone) is the case the
        //    square fallback drew wrong.
        if Self.roundedRect(inner, radii: innerRadii, liesInside: outer, radii: outerRadii) {
            return (bounds, innerRadii, false)
        }
        if Self.roundedRect(outer, radii: outerRadii, liesInside: inner, radii: innerRadii) {
            return (bounds, outerRadii, false)
        }
        // Two rounded clips that CROSS: the square box, unless a mask makes it exact (divergence 92, `CM-B`).
        func square(_ c: Corners<Pixels>) -> Bool {
            c.topLeft == Pixels(0) && c.topRight == Pixels(0) && c.bottomRight == Pixels(0) && c.bottomLeft == Pixels(0)
        }
        if square(outerRadii) && square(innerRadii) { return (bounds, Corners(all: Pixels(0)), false) }
        // A square clip against a rounded one whose cut misses every corner zone, or meets only whole ones at a corner of the
        // box, is one rounded rect with per-corner radii (`CM-J`): no mask. (Two rounded clips keep `CM-B`'s mask.)
        if square(outerRadii) || square(innerRadii),
           let radii = Self.boxCornerRadii(bounds, outer, outerRadii, inner, innerRadii) { return (bounds, radii, false) }
        return (bounds, Corners(all: Pixels(0)), true)
    }

    /// The per-corner radii of the box `box` = `outer` ∩ `inner` when that box is exactly the intersection of the two
    /// rounded rects (`CM-J`), else `nil`. Each corner zone (the `r`-square of a rounded corner) the box overlaps must lie in
    /// the box whole, at one of its corners and with room for `r` (`min(side) / 2 >= r`): the box then takes that corner's
    /// radius. A corner zone the box overlaps without containing (the cut passes through the arc) is not expressible.
    private static func boxCornerRadii(_ box: Bounds<Pixels>, _ outer: Bounds<Pixels>, _ outerRadii: Corners<Pixels>,
                                       _ inner: Bounds<Pixels>, _ innerRadii: Corners<Pixels>) -> Corners<Pixels>? {
        let bx0 = box.origin.x.value, by0 = box.origin.y.value
        let bx1 = bx0 + box.size.width.value, by1 = by0 + box.size.height.value
        let room = min(box.size.width.value, box.size.height.value) / 2
        let eps: Float = 1e-3
        var tl: Float = 0, tr: Float = 0, br: Float = 0, bl: Float = 0
        var ok = true
        func assign(_ slot: inout Float, _ r: Float) {
            if slot != 0, abs(slot - r) > eps { ok = false }
            slot = max(slot, r)
        }
        for (rect, radii) in [(outer, outerRadii), (inner, innerRadii)] {
            let x0 = rect.origin.x.value, y0 = rect.origin.y.value
            let x1 = x0 + rect.size.width.value, y1 = y0 + rect.size.height.value
            let limit = max(0, min(rect.size.width.value, rect.size.height.value) / 2)
            // (corner x, corner y, direction x, direction y, radius, slot index)
            let corners: [(Float, Float, Float, Float, Float, Int)] = [
                (x0, y0, 1, 1, radii.topLeft.value, 0), (x1, y0, -1, 1, radii.topRight.value, 1),
                (x1, y1, -1, -1, radii.bottomRight.value, 2), (x0, y1, 1, -1, radii.bottomLeft.value, 3),
            ]
            for (cx, cy, dx, dy, requested, index) in corners {
                let r = min(max(requested, 0), limit)
                guard r > 0 else { continue }
                let sx0 = min(cx, cx + dx * r), sx1 = max(cx, cx + dx * r)
                let sy0 = min(cy, cy + dy * r), sy1 = max(cy, cy + dy * r)
                let ox0 = max(sx0, bx0), ox1 = min(sx1, bx1), oy0 = max(sy0, by0), oy1 = min(sy1, by1)
                guard ox1 > ox0, oy1 > oy0 else { continue }
                // Whether the overlap reaches outside the disc at all: if not, it is exact as it is.
                let centreX = cx + dx * r, centreY = cy + dy * r
                let farX = max(abs(ox0 - centreX), abs(ox1 - centreX)), farY = max(abs(oy0 - centreY), abs(oy1 - centreY))
                guard farX * farX + farY * farY > r * r + 1e-3 else { continue }
                // The whole zone in the box, at the box's own corner of the same name.
                let whole = bx0 <= sx0 + eps && bx1 >= sx1 - eps && by0 <= sy0 + eps && by1 >= sy1 - eps
                let atCorner = abs((dx > 0 ? bx0 : bx1) - cx) <= eps && abs((dy > 0 ? by0 : by1) - cy) <= eps
                guard whole, atCorner, room >= r - eps else { return nil }
                switch index {
                case 0: assign(&tl, r)
                case 1: assign(&tr, r)
                case 2: assign(&br, r)
                default: assign(&bl, r)
                }
            }
        }
        guard ok else { return nil }
        return Corners(topLeft: Pixels(tl), topRight: Pixels(tr), bottomRight: Pixels(br), bottomLeft: Pixels(bl))
    }

    /// Whether `rect`'s rounded region lies inside `container`'s: each of
    /// `rect`'s four corner discs (radius clamped to half its shorter side, as
    /// the shader clamps) has its centre at least its radius inside
    /// `container`'s signed distance field — the rounded-rect SDF the shaders
    /// evaluate, radius chosen by quadrant. The 1e-4 pt tolerance is
    /// **defensive and unpinned** (`TE-AT` item 2): C6's tangency — the circle
    /// touching the capsule — is exact in integers, and removing the tolerance
    /// reddens nothing (mutation X2); it is kept against a non-integer
    /// tangency rounding a hair outside, a sub-pixel cost if it is too loose.
    static func roundedRect(_ rect: Bounds<Pixels>, radii: Corners<Pixels>,
                            liesInside container: Bounds<Pixels>,
                            radii containerRadii: Corners<Pixels>) -> Bool {
        func clamp(_ r: Pixels, _ b: Bounds<Pixels>) -> Float {
            min(max(r.value, 0), max(0, min(b.size.width.value, b.size.height.value) / 2))
        }
        let x0 = rect.origin.x.value, y0 = rect.origin.y.value
        let x1 = x0 + rect.size.width.value, y1 = y0 + rect.size.height.value
        let tl = clamp(radii.topLeft, rect), tr = clamp(radii.topRight, rect)
        let br = clamp(radii.bottomRight, rect), bl = clamp(radii.bottomLeft, rect)
        let discs: [(x: Float, y: Float, r: Float)] = [
            (x0 + tl, y0 + tl, tl), (x1 - tr, y0 + tr, tr),
            (x1 - br, y1 - br, br), (x0 + bl, y1 - bl, bl),
        ]
        let halfW = container.size.width.value / 2, halfH = container.size.height.value / 2
        let cx = container.origin.x.value + halfW, cy = container.origin.y.value + halfH
        for disc in discs {
            let px = disc.x - cx, py = disc.y - cy
            let corner = px >= 0 ? (py >= 0 ? containerRadii.bottomRight : containerRadii.topRight)
                                 : (py >= 0 ? containerRadii.bottomLeft : containerRadii.topLeft)
            let r = clamp(corner, container)
            let qx = abs(px) - halfW + r, qy = abs(py) - halfH + r
            let outside = (max(qx, 0) * max(qx, 0) + max(qy, 0) * max(qy, 0)).squareRoot()
            let distance = outside + min(max(qx, qy), 0) - r
            if distance > -disc.r + 1e-4 { return false }
        }
        return true
    }

    /// Scroll regions registered this frame, in prepaint order — a **derived
    /// view** of `hitboxes` below, not a list of its own.
    ///
    /// **This used to be a second registry and is not one any more** (design
    /// spec §3.1). It was a hitbox list in miniature — bounds intersected with
    /// the active clip, carrying a layer, registered in prepaint, picked by
    /// `(layer, registration order)` — and it differed from the general list in
    /// exactly two ways, both of which were defects rather than features: it
    /// tracked no opacity, so nothing could swallow a wheel event, and it
    /// recorded its bounds **untranslated** while `insertHitbox` translated
    /// them, so a `ScrollView` nested inside an already-scrolled `ScrollView`
    /// registered in the wrong space and lost **part of its hit area** — the
    /// part the untranslated rect misses — to whatever is underneath (ruling
    /// IN-F, pinned by
    /// `aNestedScrollViewInsideAScrolledOneReceivesTheWheelWhereItPaints`).
    /// **Not all of it**, and the difference matters to anyone diagnosing this:
    /// measured on that test's own fixture with the fix reverted, a wheel at
    /// `(100, 120)` went to the OUTER scroller while one at `(100, 170)` still
    /// reached the inner one. "No events at all" was true only of Task 5's
    /// degenerate probe, whose ancestor clip happened to cut the misplaced rect
    /// to zero height; generalising from it would send someone who tests the
    /// lower half of a nested scroller away satisfied.
    ///
    /// Kept as an accessor because a scroller is the one kind of hitbox with a
    /// payload, and "the scrolling ones" is a question several tests ask. The
    /// tuple shape is preserved so every assertion written against the old
    /// registry keeps reading the same fields.
    ///
    /// **Test observability, and it has ZERO production readers** — the same
    /// status `Window.lastScrollRegions` states in its own first line, and the
    /// reason this sentence exists is that the two used to disagree about
    /// saying so. `Window.applyScroll` ranks against `lastHitboxes` directly,
    /// `Window.lastScrollRegions` derives its own view from that same array
    /// rather than calling this one, and every other consumer went with them
    /// when the two lists folded into one.
    ///
    /// **Check with `grep -rn "scrollRegions" Sources/`, which returns five
    /// lines and no call site at all**: this declaration; the line you are
    /// reading and one in `Window.swift`, both doc comments; and two references
    /// in `Hitbox.swift`'s prose. **The pattern is case-sensitive, so it does
    /// NOT match `Window.lastScrollRegions`' own declaration** — it finds one
    /// declaration, not two, and a case-INSENSITIVE sweep
    /// (`grep -rni "scrollregions" Sources/`) is what sees both. No count is
    /// quoted for that one on purpose: it also matches every prose mention,
    /// including this paragraph, so it moves whenever the comments move — the
    /// trap the `evictUnusedSince` row in CLAUDE.md has now been caught by
    /// twice. The load-bearing half is "no call site", which
    /// holds under either pattern; the counting half did not survive being run,
    /// and this paragraph is its second draft. It reads
    /// like a live API and is not one — `LayoutTree.reset(generation:)`'s exact
    /// shape, and CLAUDE.md's declared-but-inert table carries the row.
    ///
    /// **`axis` rides along because routing, not `ScrollState`, is what needs
    /// it.** A `ScrollView` already knows its own axis and maps the stored
    /// scalar offset through it (`ScrollView.delta(_:)`), so `ScrollState`
    /// stays a bare `Double`. `Window.applyScroll` is the reader: it has no
    /// other way to know whether a region wants `delta.x` or `delta.y`.
    ///
    /// **`layer` rides along for the same reason `axis` does: routing is what
    /// needs it, and nothing else can recover it.** A `Deferred` subtree paints
    /// above everything through `Frame.pushLayer`, and a scroller inside one
    /// has to *receive* wheel events above everything too — a tooltip that
    /// paints over its siblings while they take its events is worse than one
    /// that does neither (`PrepaintPass.deferred`). Registration order alone
    /// cannot express that: a hoisted subtree is emitted wherever it was
    /// declared, so it can register before a sibling it paints on top of.
    var scrollRegions:
        [(bounds: Bounds<Pixels>, id: GlobalElementID, axis: ScrollAxis, layer: Int)] {
        hitboxes.compactMap { box in
            box.scroll.map { (box.bounds, box.id, $0, box.layer) }
        }
    }

    /// Records a scroll region — an **opaque hitbox carrying a scroll axis**.
    ///
    /// `opaque: true` because a scroller consumes the point it is under: a
    /// non-opaque record is skipped by `topmostOpaqueHitbox(in:at:)` and could
    /// never receive a wheel event at all.
    ///
    /// Everything about *where* the record lands is `insertHitbox`'s, and that
    /// is the whole point of routing through it — the translating convention
    /// used to be `insertHitbox`'s alone and this function's omission of it was
    /// a live routing defect. See `insertHitbox`.
    func registerScrollRegion(_ bounds: Bounds<Pixels>, id: GlobalElementID, axis: ScrollAxis) {
        registerScrollRegion(bounds, id: id, axis: axis, takes: true, room: .both(on: axis))   // `XS-E`: a custom scroller passes nothing on
    }

    /// The scroll region with what the wheel chain needs (`XS-E`): whether the content exceeds the viewport on the axis
    /// (`takes`) and which way the offset can still move (`room`). The built-in scrollers call this after resolving their offset.
    func registerScrollRegion(_ bounds: Bounds<Pixels>, id: GlobalElementID, axis: ScrollAxis,
                              takes: Bool, room: ScrollRoom, content: Size<Pixels> = Size(width: Pixels(0), height: Pixels(0))) {
        let set = Axis.Set(axis == .horizontal ? .horizontal : .vertical)
        registerScrollRegion(bounds, id: id, axis: axis, axes: set, takes: takes ? set : [], room: takes ? room : [], content: content)
    }

    /// The same for a scroller on `axes` (`XS-E`): `takes` is the subset whose content exceeds the viewport and `room` the
    /// directions open on those axes. `axis` stays the primary axis (`Hitbox.scroll`), vertical for a two-axis scroller.
    func registerScrollRegion(_ bounds: Bounds<Pixels>, id: GlobalElementID, axis: ScrollAxis, axes: Axis.Set,
                              takes: Axis.Set, room: ScrollRoom, content: Size<Pixels> = Size(width: Pixels(0), height: Pixels(0))) {
        let mirrored = axes.contains(.horizontal) && environmentTop.layoutDirection == .rightToLeft   // `LD-E`
        let box = insertHitbox(bounds, id: id, opaque: true, scroll: axis)
        if mirrored { hitboxes[box.index].scrollMirrored = true }
        hitboxes[box.index].scrollAxes = axes
        hitboxes[box.index].scrollTakes = takes
        hitboxes[box.index].scrollRoom = takes.isEmpty ? [] : room
        hitboxes[box.index].scrollContent = content   // `XS-Z`: the built-in scrollers only; zero is "no thumb"
    }

    /// Hitboxes registered this frame, in prepaint order — **the one list**.
    ///
    /// Rebuilt from scratch every frame, exactly like the `LayoutTree` — which
    /// is why a `HitboxID` is a per-frame handle and every record carries a
    /// `GlobalElementID` for anything that must outlive one.
    private(set) var hitboxes: [Hitbox] = []

    /// Window-space rects of **disabled** controls that would have registered a blocking hitbox (`AS-S`):
    /// chrome-only, never hit-tested, so `EV-E` stands. `ChromeRegions` carves them out of the drag regions
    /// and `answerUnclaimedTitleBarPress` does nothing over one, as a disabled native control does not move
    /// the window. Recorded beside the hitboxes and replayed with the prepaint ledger.
    private(set) var inertChromeBlockers: [Bounds<Pixels>] = []

    /// Pointer-disable scopes are inherited by descendants during prepaint.
    /// Keyboard registration stays outside this gate: disabling hit testing is
    /// a pointer decision, not an instruction to discard a focused control's
    /// key handler.
    private var hitTestingDisabledDepth = 0

    func withHitTestingDisabled<R>(_ body: () -> R) -> R {
        hitTestingDisabledDepth += 1
        defer { hitTestingDisabledDepth -= 1 }
        return body()
    }

    /// Runs `body` — a prepaint — under the pointer-disable scope when `node` is in
    /// `hiddenNodes`, and plainly otherwise (plan task 7, stage 6b, ruling `LR-DH`
    /// item 2): a lowered `hidden()` registers no pointer hitbox, and neither does
    /// anything inside it (stage-2 probe V3: a hidden view passes the tap to the view
    /// under it). Focus, keys and scroll regions are
    /// outside this gate, as they are outside `allowsHitTesting(false)`'s (`OM-AK`).
    ///
    /// **It is also the hidden scope for the keyboard's focus half** (plan task
    /// 12 part 1, ruling `IX-K` item 3; probe arm F9): inside it
    /// `registerHandlers` registers no focusability, `onKey`, actions or key
    /// context — the same gate as `isEnabled`, keyboard half only — so a focused
    /// element that becomes hidden loses focus at the next boundary. **A
    /// keyboard shortcut is NOT gated by it** (arm X1: a hidden button's
    /// shortcut fires), and scroll regions stay outside every gate. One helper,
    /// so each of its callers — `Element.prepaintGroup`,
    /// `ModifiedContent.prepaintLayer` (each inner layer, `MC-B`) and
    /// `Frame.render`'s root — carries both scopes; `AnyElement`'s entry reaches
    /// the first through its box's group default.
    func disablingHitTestingIfHidden<R>(_ node: LayoutNodeID, _ body: () -> R) -> R {
        guard hiddenNodes.contains(node) else { return body() }
        keyboardHiddenDepth += 1
        defer { keyboardHiddenDepth -= 1 }
        return withHitTestingDisabled(body)
    }

    /// How many `List` prepaints are open (`FC-F`): a focusable inside a list's rows is not a first-draw seat
    /// candidate. Prepaint-only state like `keyboardHiddenDepth`; never journalled, never in a fingerprint.
    private var listRowDepth = 0

    /// Runs `body` as a `List`'s prepaint: notes the list as a holder of the first responder (a candidate after it in
    /// tree order is not seated, probes `I13`, `I13s`..`I13v`) behind the same disabled and hidden gates as a
    /// candidate, and keeps the list's rows out of the candidates (`G6`).
    func insideListRows<R>(_ body: () -> R) -> R {
        if environmentTop.isEnabled, keyboardHiddenDepth == 0 { focusRegistry.noteSeatHolder() }
        listRowDepth += 1
        defer { listRowDepth -= 1 }
        return body()
    }

    /// Inside a hidden node's prepaint (`disablingHitTestingIfHidden`) — the
    /// keyboard focus half's hidden condition (`IX-K` item 3).
    private var keyboardHiddenDepth = 0

    /// Records a hitbox at the rect it actually **paints** at: translated by
    /// the active offset, then intersected with the active clip, carrying the
    /// active layer.
    ///
    /// **The translation is what makes a hit land on the pixels the user is
    /// pointing at.** `PaintPass.fill` adds `activeOffset` before emitting, so
    /// a row inside a `ScrollView` scrolled by 30 draws thirty points above
    /// where `bounds(of:)` reports it; a hitbox recorded at the untranslated
    /// rect would sit thirty points below what is on screen, and the error
    /// would grow with the scroll.
    ///
    /// **`registerScrollRegion` used to omit it, and that was a live routing
    /// defect** — ruling IN-F, fixed by folding it through here. `ScrollView.prepaint`
    /// registers *outside* its OWN `clipped(to:offsetBy:)` block, which zeroes
    /// only its own contribution; an **ancestor** scroller's is still in
    /// effect, because the inner element's whole `prepaint` runs inside the
    /// outer's block. Measured through a real `Frame.render` with the outer
    /// scrolled by 50: the inner scroller registered `(0, 150) 200x50` — 50pt
    /// low and cut in half by the ancestor clip — while painting at
    /// `(0, 100) 200x100`, so a wheel over its visible top half went to the
    /// OUTER scroller instead.
    ///
    /// The **clipped** bounds, not the raw ones: a nested scroller positioned
    /// outside its ancestor's viewport window must not receive events for the
    /// area it cannot actually show. Storing the raw, un-intersected bounds
    /// instead would let an event land on a region the user cannot see.
    ///
    /// `id` is a parameter rather than something derived here because the
    /// returned `HitboxID` is a per-frame index and cannot key anything that
    /// survives a frame — hover, active state and a scroller's offset all need
    /// the element's own id. Every prepaint site has one in hand already.
    ///
    /// `scroll` and `handlers` both default to empty — an ordinary hitbox is
    /// neither a scroller nor a click target — so the public
    /// `PrepaintPass.insertHitbox` needs no payload parameter, and
    /// `registerScrollRegion` and `registerHandlers` stay the two spellings
    /// that supply one each.
    ///
    /// `origin` is the owning element's own origin when the region differs from
    /// its box (a content shape's inset); it is translated like `bounds` and
    /// never clipped, so a gesture's values are local to the element (plan task
    /// 12 part 1, `IX-C` item 5). It defaults to `bounds`' origin.
    func insertHitbox(_ bounds: Bounds<Pixels>, id: GlobalElementID,
                      opaque: Bool, scroll: ScrollAxis? = nil,
                      handlers: Handlers = Handlers(),
                      origin: Point<Pixels>? = nil,
                      shape: ShapeGeometry? = nil) -> HitboxID {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        let elementOrigin = origin ?? bounds.origin
        hitboxes.append(Hitbox(bounds: Self.intersect(activeClip, translated),
                               id: id, layer: activeLayer, opaque: opaque, scroll: scroll,
                               handlers: handlers,
                               origin: Point(x: Pixels(elementOrigin.x.value + activeOffset.x.value),
                                             y: Pixels(elementOrigin.y.value + activeOffset.y.value)),
                               shape: shape?.offsetBy(dx: activeOffset.x.value, dy: activeOffset.y.value),
                               // Inside render effects: the local rect above, the inverse
                               // composed map and the outer clip (`GX-I`).
                               transform: prepaintEffects.last.map {
                                   HitboxTransform(inverse: $0.inverse, outerClip: $0.outerClip)
                               },
                               unclipped: translated, clipDepth: Int32(clipDepth)))
        snapshotNamedSpaces(forHitbox: hitboxes.count - 1)   // OV-E item 3
        // The effects a hitbox was registered under, for a translated replay that re-derives its transform (`RL-I`, `AT-G`).
        if prepaintLog != nil, !prepaintEffects.isEmpty { hitboxChains[hitboxes.count - 1] = currentEffectChain() }
        // A proposal wrapper's own registration, noted for an effect at the same
        // rect to transform (`GX-P` item 1).
        if !shareCollecting.isEmpty {
            shareCollecting[shareCollecting.count - 1].hitboxes.append(
                (index: hitboxes.count - 1, raw: translated, clip: activeClip))
        }
        return HitboxID(index: hitboxes.count - 1)
    }

    /// Notes the window rect of a disabled control for the chrome (`AS-S`): clipped like a hitbox, and under a
    /// render effect the clip at the effect's entry (`ChromeRegions.blockerRect`'s rule: one pixel too many).
    func noteInertChromeBlocker(_ bounds: Bounds<Pixels>) {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        let rect = prepaintEffects.last?.outerClip ?? Self.intersect(activeClip, translated)
        inertChromeBlockers.append(rect)
        prepaintLog?.inertBlockers.append(rect)
    }

    /// The `$focus` retention write of a produced, enabled, visible focused element (`RK-AQ`). The write stays plain (write counts match a fresh
    /// frame); only the open recorders are told it is the framework's own (the accessibility slot's precedent, `emitAXNode`), since a ledger
    /// replays it.
    func writeFocusRetention(_ id: GlobalElementID) {
        prepaintLog?.allowedStateWrites += 1
        stateTable.withState(Self.focusRetentionSlot(for: id), initial: true) { _ in }
        prepaintLog?.allowedStateWrites -= 1
    }

    /// Records a click target — an **opaque hitbox carrying a handler set** —
    /// and does nothing at all when `handlers` is empty.
    ///
    /// **The empty case is the interesting one**, and it is why this exists
    /// rather than every element calling `insertHitbox` behind its own `guard`.
    /// A hitbox registered for an element that asked for nothing would be
    /// opaque, would shadow whatever it covers, and — since Task 7 folded
    /// scroll regions into this list — would swallow the wheel of any
    /// `ScrollView` it sits inside. Every `Box` in this framework is a
    /// potential caller, so that gate has to be in one place and not in six.
    ///
    /// `opaque: true` for the same reason a scroller is: a click target
    /// consumes the point. Non-opaque would mean a modal scrim could not
    /// swallow clicks aimed at what it covers, which is the sibling property of
    /// the wheel swallow this milestone's exit criterion 4 is about.
    ///
    /// **The disabled gate is here too, and only here** (rulings EV-E, EV-F,
    /// EV-T). `environmentTop.isEnabled` is read once, in place, and when it is
    /// false:
    ///
    /// - **no hitbox is registered**, whatever `handlers` holds. A click over
    ///   the disabled target therefore reaches whatever enabled hitbox lies
    ///   under it — an enabled ancestor with an `onClick` (aligned with SwiftUI,
    ///   probe `swiftui-disabled-ancestor-and-order.swift` N1/N2) or an enabled
    ///   sibling drawn under it (a divergence, SwiftUI's shape blocks, P2f; the
    ///   same difference every non-clickable MetalUI overlay already has). With
    ///   no hitbox the target is neither hovered nor `isActive`, and a press or
    ///   a release made while it was disabled fails `Window.dispatchClick`'s
    ///   `hit.id == pressed` (probe R), with no `Window` edit.
    /// - **no focus registration**: not `isFocusable`, `actions`, `onKey` or
    ///   `keyContext`. A focus request on it is cleared at the prepaint/paint
    ///   boundary, a focused element that becomes disabled loses focus, and a
    ///   disabled ancestor's raw `onKey` does not see a key (the last two are
    ///   divergences from probe K2/K6, ruling EV-F).
    /// - **no `$focus` retention write** — while `focusedElementProducedThisFrame`
    ///   stays ungated (see that write's own paragraph below).
    /// - **the declared AX node gains `.disabled`**.
    ///
    /// Every caller reaches it: `Box` (and so `Column`/`Row`), `Stack`, `Text`
    /// and `ModifiedElement` (each layer) through `PrepaintPass.registerAndScope`
    /// (`DecorationScope.swift`, since plan task 5's lane 2 — one call site for
    /// the four), `OnTapModifier` through `PrepaintPass`'s internal overload
    /// directly, `List` rows through their elements and `Component` through
    /// its members.
    /// A raw `PrepaintPass.insertHitbox` is NOT gated: an element using the
    /// primitive reads `pass.environment.isEnabled` itself.
    func registerHandlers(_ handlers: Handlers, at bounds: Bounds<Pixels>,
                          id: GlobalElementID) {
        registerHandlers(handlers, at: bounds, id: id, accessibleText: nil,
                         synthesizesAccessibility: true)
    }

    /// The implementation, and **the one place the disabled gate lives**
    /// (ruling EV-W item 4): the 3-argument overload above is a bare forward,
    /// because `Text` and `OnTapModifier` reach this method directly through
    /// `PrepaintPass`'s internal overload, so a gate in the 3-argument method
    /// would leave them ungated (measured: D2's "text" and "proposal" arms and
    /// D3 redden).
    func registerHandlers(_ handlers: Handlers, at bounds: Bounds<Pixels>,
                          id: GlobalElementID, accessibleText: String?,
                          synthesizesAccessibility: Bool) {
        // Read in place, not through `environmentSnapshot()`, so the gate costs
        // no counted snapshot (ruling EV-O).
        let enabled = environmentTop.isEnabled
        // A hidden element is out of the keyboard's focus half (plan task 12
        // part 1, ruling `IX-K` item 3): the second condition of this one gate.
        let keyboardVisible = keyboardHiddenDepth == 0
        // A `.focused` binding is recorded whatever the gates say (`IX-J`): it
        // is not a keyboard ask, and a `@FocusState` write naming it is refused
        // by the focusability it would need (`Window.applyPendingFocusStateWrites`).
        if let binding = handlers.focusBinding {
            focusRegistry.registerFocusBinding(binding, id: id)
            prepaintLog?.focus.append(.binding(binding, id))
        }
        // The keyboard side first: focus registration is not gated on the
        // pointer gate below, and an element can ask for one without the
        // other. `register` gates itself on `isKeyTarget`; a disabled element
        // does not reach it at all (ruling EV-F), and a hidden one registers
        // its keyboard shortcut alone (`IX-K` item 3, arm X1 — the shortcut
        // table is gated by `isEnabled` only).
        if enabled {
            if keyboardVisible {
                focusRegistry.register(handlers, id: id)
                if !restoreScopeStack.isEmpty, handlers.isFocusable { focusRegistry.noteScopes(restoreScopeStack, for: id) }
                if handlers.isKeyTarget { prepaintLog?.focus.append(.register(handlers, id)) }
                // A first-draw seat candidate (`FC-E`): a click-focusable element behind the disabled and
                // hidden gate, outside a `List`'s rows. Deliberately NOT behind `allowsHitTesting(false)`
                // (probe `I26`) and not journalled: only the first frame reads it.
                if handlers.focusesOnPress, listRowDepth == 0 {
                    // The FINAL position (probe `G1`): the rect's top after any render effect open here
                    // (`.offset`, a scale), as the hitbox's own transform sees it.
                    let placed = Bounds(origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                                                      y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
                                        size: bounds.size)
                    let top = prepaintEffects.last.map { $0.composed.boundingBox(of: placed).origin.y.value }
                        ?? placed.origin.y.value
                    focusRegistry.noteSeatCandidate(id: id, top: top)
                }
            } else {
                focusRegistry.registerShortcut(handlers, id: id)
                if handlers.keyboardShortcut != nil { prepaintLog?.focus.append(.shortcut(handlers, id)) }
            }
        }
        // **Independent of `isKeyTarget`/`isFocusable` — this is "was the
        // currently-focused id produced this frame at all", not "did it ask
        // to stay focused".** `Box.prepaint`, `Stack.prepaint` and
        // `Text.prepaint` call this unconditionally for every produced element
        // of their type (see this method's own doc), so it is the one
        // per-frame signal that fires for `focusedElement` whether or not
        // `handlers` asks for anything. `resolveFocus()` needs exactly that
        // to tell "still produced, gave up `.focusable()`" (clear at once)
        // apart from "not produced this frame" (fall back to the state
        // table's retention window) — `focusRegistry.isFocusable(_:)` alone
        // cannot make that distinction, since a produced-but-uninterested
        // element and an unproduced one both read `false` there.
        if let focused = focusedElement, id == focused {
            focusedElementProducedThisFrame = true
            // Rides `StateTable`'s own tombstone mechanism rather than a
            // focus-specific grace period (design spec §5) — a distinct
            // slot, `$focus`, so this can never collide with a `@State`
            // slot (always a CHILD of the element's own id, named
            // `"$state\(n)"`) or with a `ScrollView`'s own
            // `withState(id, ...)` entry (keyed directly on its own id,
            // typed `ScrollState` — writing `Bool` there would silently
            // clobber it, per `StateTable.write`'s own doc on mismatched
            // types). `resolveFocus()` reads this back with `peek`, which
            // returns non-nil for a live OR a tombstoned entry and nil only
            // once it is actually reaped.
            //
            // **KNOWN, and ruled "record, do not fix" at the whole-branch
            // review: this write is not gated on `handlers.isKeyTarget`, so a
            // `$focus` slot can be written for an element that was never
            // legitimately focusable.** `Window.focus(x)` on a produced but
            // non-focusable `x` reaches here and writes the slot *before*
            // `resolveFocus()` clears the focus later in the same frame. Below
            // `StateTable.sweepThreshold` that slot is never reaped, so a later
            // `Window.focus(x)` made while `x` is NOT produced then **sticks**:
            // `resolveFocus`'s fallback tests only `peek(...) != nil` and never
            // asks whether the slot was written by a frame that also found `x`
            // focusable. The consequence is a wrongly-sticky focus on an
            // element that has never been a key target — not a clobber, not a
            // crash, and not reachable without an explicit `Window.focus` call
            // on an ENABLED, produced, non-focusable element.
            //
            // **Since plan task 12 part 1 (`IX-I`) only an UNEVALUATED subtree
            // reaches it.** `$focus` is no longer exempt from the evaluated
            // resets (`ID-C`'s removed conditional, `DD-C`'s dropped loop tail,
            // `ID-R`'s departed name), so an `x` removed by an `if` loses the
            // stray slot with the rest of its entries in that frame's `sweep()`
            // and the second request is cleared. What still keeps the slot is
            // a subtree nothing evaluates — a `List` row out of its window
            // (`TB-AH`) — so the hazard survives on exactly that route (`IX-T`).
            //
            // **`.disabled` does not reach it** (ruling EV-F, critic finding 7):
            // every `.focusable()` element under `.disabled` is non-focusable,
            // so without the `if enabled` below a focus request on one would
            // write the slot, and windowing the row out and focusing its id
            // again would stick. The write is gated on `enabled` alone — not on
            // `isKeyTarget`, which is the general fix below and a focus-contract
            // change — and `focusedElementProducedThisFrame` above stays
            // ungated, so the pre-existing hazard is exactly as reachable as it
            // was. Pinned both ways by
            // `aFocusRequestWhileDisabledLeavesNoRetentionSlot`, over a `List`
            // row windowed out of its scroller (re-derived at `IX-T` from the
            // `if` route `IX-I` closed): its disabled arm leaves no slot, its
            // instrument arm (enabled, not focusable) sticks.
            //
            // **Deliberately not fixed, and the reason is the SHAPE of the fix
            // rather than its size.** The obvious patch — gate this write on
            // `isKeyTarget` — cannot be applied on its own, because the
            // *produced* signal set immediately above must stay ungated: it is
            // the only per-frame evidence distinguishing "gave up
            // `.focusable()`" (clear at once) from "not produced" (fall back to
            // retention), and `anElementThatStopsBeingFocusableLosesFocus`
            // depends on exactly that. A correct fix must therefore SEPARATE
            // two things that today share one conditional — keep
            // `focusedElementProducedThisFrame` ungated, gate the slot write on
            // `isKeyTarget`, and clear the slot in `resolveFocus`'s
            // produced-but-not-focusable branch so a stale one cannot outlive
            // the frame that invalidated it. That is a change to the focus
            // contract rather than a patch, and it does not go in unreviewed in
            // the last commit before a merge — the same judgement
            // `Window.applyScroll` was given during the input milestone.
            let retains = enabled && keyboardVisible
            // `RK-AQ`: the leaf's frame effects are ledger entries, replayed by `replayPrepaintLedger`.
            prepaintLog?.focus.append(.focused(focused, retains: retains))
            if retains { writeFocusRetention(focused) }
        }
        // Disabled: NO hitbox — not a blocker with empty handlers, and no
        // derived id (ruling EV-E, third pass). A blocker would eat an enabled
        // ancestor's click (against probe N1/N2), and one under this id would
        // let a press made while disabled click on a release after
        // re-enabling (against probe R, ruling EV-T).
        //
        // **The content shape is applied HERE and nowhere else** (ruling OM-J,
        // plan task 5's lane 3): to the bounds handed to `insertHitbox`, below
        // the focus registration, the `$focus` write and the
        // `focusedElementProducedThisFrame` signal above, and above the declared
        // `AXNode` and the accessibility record below — all five of which keep
        // the element's own `bounds`. One site rather than four, for this
        // method's own reason: a conformer insetting its own bounds before
        // calling here would have to get it right in `Box`, `Stack`, `Text` and
        // `ModifiedElement`, and a conformer that forgot would be silently
        // wrong.
        // The press the gate below withholds from the pointer, kept for an
        // accessibility client only (`IX-Z` item 1): enabled, and only while
        // collecting, so a window with no client pays one `Bool` read. A
        // suppressed subtree records no node, so it advertises no press.
        if collectsAccessibility, enabled, hitTestingDisabledDepth > 0, let onClick = handlers.onClick,
           !isAccessibilitySuppressed(for: id) {
            accessibilityPressOnly[id] = onClick
            prepaintLog?.pressOnly.append((id, onClick))
        }
        // The pointer target's and the draggable region's handlers carry no
        // hover attachment: the hover region below is the one hitbox that
        // does, so the hovered set counts each element once (`SV-N` item 2).
        var pointerHandlers = handlers
        pointerHandlers.hover = nil
        // Nor the wheel handler and pointer style (`CI-I` item 3, `CI-H` item
        // 3): the pointer region below carries them, once per element.
        pointerHandlers.pointer = nil
        // Nor the keyboard box (`KF-I`): the key/press region below carries it.
        pointerHandlers.keyboard = nil
        // A disabled element that would have blocked: a chrome-only record, no hitbox (`AS-S`, `EV-E` kept).
        if !enabled, hitTestingDisabledDepth == 0,
           handlers.isPointerTarget || handlers.hasDraggable || handlers.dropDestination != nil
            || handlers.contextual != nil {
            noteInertChromeBlocker(Self.hitRegion(bounds, inset: handlers.contentShapeInset))
        }
        if enabled, hitTestingDisabledDepth == 0, handlers.isPointerTarget {
            // A declared `.contentShape(_:)` (plan task 12 part 1, `IX-L`) is
            // the shape's geometry in the same (inset) region, here and nowhere
            // else, for the inset's reason above.
            let region = Self.hitRegion(bounds, inset: handlers.contentShapeInset)
            _ = insertHitbox(region, id: id, opaque: true, handlers: pointerHandlers, origin: bounds.origin,
                             shape: handlers.contentShape?.geometry(in: region))
        }
        // Drag and drop (rulings `DN-E`, `DN-F`, `DN-G`): two NON-opaque
        // regions, each inside the one disabled gate. A draggable on a pointer
        // target already rides the opaque hitbox above; one whose element asks
        // for nothing else gets its own region, carrying its handlers so the
        // arena finds it by identity — gated by `allowsHitTesting(false)` like
        // any pointer ask (`DN-E` item 3). A destination's region carries only
        // the drop handler, at the element's own bounds (no content shape), and
        // sits OUTSIDE the `allowsHitTesting` gate, as a scroll region does
        // (`DN-F` item 3, `P15e`) — but not outside `hidden()`
        // (`keyboardHiddenDepth`, `R5d`). Neither is registered by a frame with
        // no draggable or destination, so every other tree's hitbox list is
        // unchanged (pinned by `aFrameWithoutADragOrDestinationAddsNoHitbox`).
        if enabled, hitTestingDisabledDepth == 0, !handlers.isPointerTarget, handlers.hasDraggable {
            let region = Self.hitRegion(bounds, inset: handlers.contentShapeInset)
            _ = insertHitbox(region, id: id, opaque: false, handlers: pointerHandlers, origin: bounds.origin,
                             shape: handlers.contentShape?.geometry(in: region))
        }
        if enabled, keyboardHiddenDepth == 0, let destination = handlers.dropDestination {
            var only = Handlers()
            only.dropDestination = destination
            _ = insertHitbox(bounds, id: id, opaque: false, handlers: only, origin: bounds.origin)
        }
        // A context menu and help (menus, rulings `MN-Q`, `MN-U`, `MN-V`): a
        // NON-opaque contextual region at the element's own bounds (clipped as
        // every hitbox is), carrying only the attachment and whether the element
        // is enabled. **Inside the `allowsHitTesting` gate** (C13: a right press
        // under `.allowsHitTesting(false)` opens no menu) — unlike a drop
        // destination's — and **before the disabled gate** (C9: a disabled
        // element's menu opens, every item disabled). `hidden()` withholds it
        // through the same gate. Registered after the element's own opaque
        // hitbox, so the region ranks above it, and before its content's.
        if let contextual = handlers.contextual {
            if hitTestingDisabledDepth == 0 {
                var only = Handlers()
                only.contextual = contextual
                let index = insertHitbox(bounds, id: id, opaque: false, handlers: only, origin: bounds.origin).index
                hitboxes[index].contextualEnabled = enabled
            }
            // The keyboard and accessibility openers' record (`MN-G`): not a
            // hitbox query, so outside the `allowsHitTesting` gate (`MN-U`), but
            // not inside a hidden subtree.
            if contextual.menu != nil, keyboardHiddenDepth == 0 {
                let record = ContextMenuRecord(
                    attachment: contextual, isEnabled: enabled,
                    bounds: presentationWindowBounds(bounds))
                contextMenuRecords[id] = record
                prepaintLog?.contextMenus.append((id, record))
            }
        }
        // Hover (ruling `SV-N` item 2): a NON-opaque region carrying only the
        // attachment, at the element's hit region (its content shape, as a
        // draggable region's), registered after the element's own opaque
        // hitbox so it ranks above it — inside the disabled gate, the
        // `allowsHitTesting` gate and `hidden()`. A frame with no hover
        // attachment registers nothing here, so every other tree's hitbox list
        // is unchanged (spec test 2.55). The `keyboardHiddenDepth` clause is
        // belt-and-braces: `disablingHitTestingIfHidden` also opens a
        // hit-testing-disabled scope, so the `hitTestingDisabledDepth` clause
        // already withdraws a hidden region (mutation `V1`, equivalent).
        if let hover = handlers.hover, enabled, hitTestingDisabledDepth == 0, keyboardHiddenDepth == 0 {
            var only = Handlers()
            only.hover = hover
            let region = Self.hitRegion(bounds, inset: handlers.contentShapeInset)
            _ = insertHitbox(region, id: id, opaque: false, handlers: only, origin: bounds.origin,
                             shape: handlers.contentShape?.geometry(in: region))
            hoverRegionCount += 1
        }
        // The wheel handler and the pointer style (rulings `CI-I` item 3,
        // `CI-H` item 3): ONE non-opaque region carrying only the attachment,
        // at the element's hit region, inside the disabled, `allowsHitTesting`
        // and `hidden()` gates exactly as the hover region — unlike a scroll
        // region, which stays outside them. A frame with neither registers
        // nothing here (test 3.14).
        if let pointer = handlers.pointer, enabled, hitTestingDisabledDepth == 0, keyboardHiddenDepth == 0 {
            var only = Handlers()
            only.pointer = pointer
            let region = Self.hitRegion(bounds, inset: handlers.contentShapeInset)
            _ = insertHitbox(region, id: id, opaque: false, handlers: only, origin: bounds.origin,
                             shape: handlers.contentShape?.geometry(in: region))
            if pointer.style != nil || pointer.visibility != nil || pointer.styleProvider != nil { pointerStyleRegionCount += 1 }
        }
        // A key region and a click-focusable press region (rulings `KF-E` item
        // 2, `KF-F` item 3): ONE non-opaque region carrying only the keyboard
        // box (and focusability, which `focusesOnPress` reads), at the
        // element's hit region, inside the disabled, `allowsHitTesting` and
        // `hidden()` gates exactly as the hover region. No other stage reads
        // these fields, so every existing ranking is unchanged (spec test
        // A32). A frame with neither registers nothing here.
        if let keyboard = handlers.keyboard,
           keyboard.isKeyRegion || keyboard.resignsOnPress || handlers.focusesOnPress,
           enabled, hitTestingDisabledDepth == 0, keyboardHiddenDepth == 0 {
            var only = Handlers()
            only.keyboard = keyboard
            only.isFocusable = handlers.isFocusable
            let region = Self.hitRegion(bounds, inset: handlers.contentShapeInset)
            _ = insertHitbox(region, id: id, opaque: false, handlers: only, origin: bounds.origin,
                             shape: handlers.contentShape?.geometry(in: region))
            if keyboard.isKeyRegion { keyRegionCount += 1 }
            if keyboard.resignsOnPress && !keyboard.isKeyRegion { resignRegionCount += 1 }
            if handlers.focusesOnPress { focusOnPressCount += 1 }
        }
        // **Accessibility rides here too, and it was not always here.** The
        // gate used to live in `Box.prepaint` alone, so `Stack.prepaint` and
        // `Text.prepaint` — which call this and nothing else — dropped a
        // declared `handlers.axNode` silently.
        // `aDeclaredAXNodeIsEmittedByEveryConformerThatRegistersHandlers`
        // (`AXEmitSiteTests.swift`) is the per-conformer pin. No-op unless
        // something set `handlers.axNode` to something other than `AXNode()`
        // — `AXNode.isEmpty`'s own doc names this as `Handlers`' "empty means
        // not a hit target" rule, one type over.
        //
        // **Kept AFTER the `$focus` write above** (and before only the
        // accessibility record below, which writes no slot), so the `$ax` write
        // follows the `$focus` write — `Box.prepaint`'s order before this moved, and
        // the order `theSevenRetentionSlotsAreMutuallyDistinct`
        // (`AXNodeTests.swift`) calls the two in by hand. **That test does not
        // pin this ordering, and it is not what keeps it red:** it calls
        // `registerHandlers` with an empty `axNode` and then `emitAXNode`
        // itself. Measured when this moved: its `"$ax"` → `"$focus"` collision
        // mutation reddens it (its `$focus` assertion) with this call last,
        // and ALSO with this call moved above `focusRegistry.register`.
        //
        // **`children` is always `[]` from here**: a generic
        // `Content: ElementGroup` hands `requestGroupLayout` a flat
        // `[LayoutNodeID]`, not a `GlobalElementID` per child
        // (`ElementGroup.swift`), so no container can name its own children's
        // ids without a change to that protocol's associated types (ruling
        // `TB-M`). **The accessibility bridge assembles its tree elsewhere and
        // leaves this `[]`** (ruling AB-C): `AccessibilityTreeBuilder` walks
        // `GlobalElementID.parent` over this frame's `axEmissions`, whose
        // record order — which `axNodes`' keys cannot carry — is declaration
        // order.
        //
        // **A row hint is not a declaration** (ruling AB-L): `logicalIndex` is
        // stripped before the test, so a `List` row that carries only its index
        // emits nothing here and writes no `$ax` slot (AB-U). **A selection
        // hint is stripped the same way** (ruling `DD-U` item 4): a selected
        // `List(selection:)` row records `isSelected` for a client and writes
        // neither `axNodes` nor a `$ax` slot, so retention does not move.
        //
        // **A disabled element's declared node gains `.disabled`** (ruling
        // EV-E). Presence and role still come from the ungated `handlers`: a
        // disabled button is still a button. The client's record below carries
        // `isEnabled: enabled` (ruling EV-W item 4).
        var declaration = handlers.axNode
        declaration.logicalIndex = nil
        declaration.selectionHint = false
        declaration.menuButtonHint = false   // MN-H item 2, stripped as the selection hint is
        declaration.popUpButtonHint = false  // SV-S, the same
        declaration.popoverHint = false      // MN-O, the same
        declaration.isSelectableRow = false  // DD-AJ, the same
        declaration.colorWellHint = false    // LK-G, the same
        declaration.roleHint = nil       // LK-G, LK-V item 6, the same
        declaration.outlineHint = nil    // OG-F, the same
        if !declaration.isEmpty {
            var node = handlers.axNode
            if !enabled { node.traits.insert(.disabled) }
            emitAXNode(node, at: bounds, id: id, children: [])
        }
        // **A client's record, separate from the emission above and never a
        // substitute for it** (ruling AB-U). With no client this is one `Bool`
        // read. While collecting, anything with something to say appends a
        // record — a declared node, and (when this conformer synthesizes) a
        // click target, a focusable or adjustable element, or a text leaf —
        // and nothing here writes `axNodes` or `StateTable`, so a synthesized
        // node cannot change retention and `noConformerEmitsAnAXNodeItDidNotDeclare`
        // stays true whether or not a client is active.
        if collectsAccessibility, !isAccessibilitySuppressed(for: id) {
            let adjustable = handlers.actions[ObjectIdentifier(AccessibilityAdjustment.self)] != nil
            let declaresAction = handlers.actions[ObjectIdentifier(AccessibilityDefaultAction.self)] != nil
            // A declared action is a declaration, not a synthesis (plan task 12
            // part 2, `IX-AF` item 3): recorded OUTSIDE the synthesize gate, so
            // a non-synthesizing conformer (a proposal wrapper, G6's action over
            // a gesture) still publishes it.
            let declaresNamedAction = handlers.actions[ObjectIdentifier(AccessibilityNamedAction.self)] != nil
            // A context menu is a declaration too (`MN-G` item 2): its node
            // carries the show-menu action, so a client can open it.
            let hasSomethingToSay = !declaration.isEmpty || handlers.axNode.logicalIndex != nil
                || handlers.axNode.selectionHint || handlers.axNode.popoverHint
                || handlers.axNode.roleHint != nil || handlers.axNode.outlineHint != nil
                || declaresAction || declaresNamedAction
                || handlers.contextual?.menu != nil
                || (synthesizesAccessibility
                    && (handlers.onClick != nil || handlers.isFocusable || adjustable
                        || accessibleText != nil))
            if hasSomethingToSay {
                axEmissions.append(AXEmission(id: id, declared: handlers.axNode,
                                              text: accessibleText,
                                              isClickable: handlers.onClick != nil,
                                              isEnabled: enabled,
                                              synthesizes: synthesizesAccessibility,
                                              portal: portalStack.last ?? 0,
                                              geometry: accessibilityGeometry(for: bounds),
                                              declaresAction: declaresAction,
                                              local: accessibilityLocalRects(for: bounds),
                                              clipDepth: clipDepth, adopter: accessibilityAdopter))
            }
        }
    }

    /// A record for an element that registers nothing else — a `ProposalText`'s
    /// string, a labelled `Image` (plan task 12 part 2, `IX-AB` items 1 and 3).
    /// **Gated on `collectsAccessibility` alone**: no hitbox, no focus entry, no
    /// `StateTable` slot (so no `$ax` write, AB-U), reading `isEnabled` and the
    /// suppression exactly as `registerHandlers`' record does.
    func recordAccessibility(text: String?, declared: AXNode, at bounds: Bounds<Pixels>,
                             id: GlobalElementID, table: AXTableInfo? = nil) {
        guard collectsAccessibility, !isAccessibilitySuppressed(for: id) else { return }
        axEmissions.append(AXEmission(id: id, declared: declared, text: text, isClickable: false,
                                      isEnabled: environmentTop.isEnabled, synthesizes: true,
                                      portal: portalStack.last ?? 0,
                                      geometry: accessibilityGeometry(for: bounds),
                                      local: accessibilityLocalRects(for: bounds),
                                      clipDepth: clipDepth, adopter: accessibilityAdopter, table: table))
    }

    /// `bounds` inset by a declared content shape, or `bounds` itself — the
    /// whole of `Handlers.contentShapeInset`'s effect (ruling OM-J).
    ///
    /// **A negative inset GROWS the region and is not clamped**, which SwiftUI
    /// does too (probe `swiftui-content-shape-hit-region`, arm H5: a point 40pt
    /// outside an 80x80 leaf hits it at `inset(by: -60)`). What bounds the grown
    /// region is the active clip, applied by `insertHitbox` to every hitbox
    /// alike — where SwiftUI's `.clipped()` bounds nothing (H6, ruling OM-AJ).
    ///
    /// **An inset larger than the box is left inside-out here and is empty by
    /// the time it lands.** `insertHitbox` intersects with the active clip and
    /// `Self.intersect` clamps a negative extent to zero, so an over-inset
    /// region is stored with a zero extent and `Bounds.contains`, being
    /// half-open on the max edges, can never answer true for it. Clamping here
    /// as well would say the same thing twice and hide which of the two rules
    /// is load-bearing.
    static func hitRegion(_ bounds: Bounds<Pixels>, inset: Edges<Pixels>?) -> Bounds<Pixels> {
        guard let inset else { return bounds }
        return Bounds(origin: Point(x: Pixels(bounds.origin.x.value + inset.left.value),
                                    y: Pixels(bounds.origin.y.value + inset.top.value)),
                      size: Size(width: Pixels(bounds.size.width.value
                                                   - inset.left.value - inset.right.value),
                                 height: Pixels(bounds.size.height.value
                                                    - inset.top.value - inset.bottom.value)))
    }

    /// The state-table key that backs a focused id's retention window — see
    /// `registerHandlers`'s own doc for why it must be a distinct slot rather
    /// than `id` itself. `at: 0` is inert: `GlobalElementID.child(of:at:name:)`
    /// always prefers `name` when one is supplied.
    static func focusRetentionSlot(for id: GlobalElementID) -> GlobalElementID {
        .child(of: id, at: 0, name: ElementID("$focus"))
    }

    // MARK: - Accessibility (design spec §9)

    /// Every accessibility node emitted this frame, keyed by the element that
    /// emitted it.
    ///
    /// **A dictionary rather than a list**, unlike `hitboxes` — nothing here
    /// ranks records against each other (there is no "topmost" question for an
    /// AX node), so the only operation any caller performs is "look up `id`",
    /// which `hitboxes` would need a linear scan for. `Hitbox`'s per-frame
    /// `HitboxID` handle exists to keep a dense array cheap to index; an
    /// `AXNode` has no equivalent because nothing needs one.
    ///
    /// **Rebuilt from scratch every frame**, on `hitboxes` and `focusRegistry`'s
    /// own footing: an element not produced this frame emits nothing here, so
    /// this dictionary alone answers only "was `id` produced THIS frame", not
    /// "does `id` still exist". **That is deliberately not this property's
    /// job any more** — `axNode(for:)` below is the durable, tombstone-aware
    /// query (design spec §9); this one stays exactly what Task 5 shipped, a
    /// per-frame view, because Task 7 and any future tree walk still want
    /// "what was produced this frame" as a distinct question from "is this id
    /// still valid".
    private(set) var axNodes: [GlobalElementID: AXNode] = [:]

    /// Whether an accessibility client is active for this frame's window
    /// (ruling AB-B). `Window` passes `WindowAccessibility.isActive`; a `Frame`
    /// built anywhere else defaults to `false`.
    ///
    /// **A `let`, for `theme`'s reason**: half a frame collecting would publish
    /// half a tree. **What it turns on is records, not emissions**: `axNodes`,
    /// the `$ax` slot and everything else this frame does are identical either
    /// way (AB-U), which is what keeps a screen reader from changing app state.
    let collectsAccessibility: Bool

    /// This frame's accessibility records, in prepaint order — **empty unless
    /// `collectsAccessibility`**. Read by `AccessibilityTreeBuilder` once per
    /// frame. See `AXEmission`.
    private(set) var axEmissions: [AXEmission] = []

    /// Marks the newest accessibility record, when it is `id`'s, selectable (`TXS-G`): the `Text` made its record in
    /// `registerHandlers` just before. A record that was not made (an empty string, a hidden subtree) is left alone.
    func attachAccessibilityTextSelection(_ selection: AccessibilityTextSelection, to id: GlobalElementID) {
        // The newest record, tested in place: no search, no closure (a `Text`'s own record is the last when it is made).
        let last = axEmissions.count - 1
        guard last >= 0, axEmissions[last].id == id else { return }
        axEmissions[last].textSelection = selection
    }

    /// Whether a pointer hitbox registers here: not under `allowsHitTesting(false)` and not hidden (`TXS-C`'s gate).
    var registersPointerHitboxes: Bool { hitTestingDisabledDepth == 0 && keyboardHiddenDepth == 0 }

    /// The selectable `Text`s this frame registered, in registration order (`TXS-C`): reserved from the last frame's
    /// count, read by `Window` as `lastSelectableRegions`.
    var selectableTextRegions: [SelectableTextRegion] = []

    /// The window's selection session, handed in before the build (`TXS-B`): the selected `Text`'s prepaint and paint
    /// read it; nothing else does.
    var textSelection: TextSelectionSession?

    /// The `onClick` of each **enabled** element whose hitbox the
    /// `allowsHitTesting(false)` gate withheld — **empty unless
    /// `collectsAccessibility`** (plan task 12 part 2, ruling `IX-Z` item 1).
    /// SwiftUI still presses a `Button` under `allowsHitTesting(false)` (arm
    /// B6): an accessibility press is not a pointer query. The builder
    /// advertises `.press` for these ids and `Window` runs the handler when no
    /// hitbox answers; a mouse click still finds nothing. Last registration
    /// wins, as click dispatch ranks a later hitbox above an earlier one.
    private(set) var accessibilityPressOnly: [GlobalElementID: @MainActor () -> Void] = [:]

    /// The context menus this frame's elements declared, by element (menus,
    /// spec §3.1): `Window`'s keyboard and accessibility openers' table
    /// (`MN-G`). Frame-scoped, never `StateTable`.
    private(set) var contextMenuRecords: [GlobalElementID: ContextMenuRecord] = [:]

    /// The presentation anchors this frame's elements recorded, by element, in
    /// window points (spec §3.4): `Window.lastPresentationAnchors` after the
    /// frame. Frame-scoped, never `StateTable`.
    private(set) var presentationAnchors: [GlobalElementID: Bounds<Pixels>] = [:]

    /// The anchors the LAST frame recorded, handed in by `Window` (spec §3.7,
    /// `MN-M` item 2): a popover is placed against its anchor's last completed
    /// bounds, since presentations are laid out before the root. Empty for a
    /// frame rendered without a window.
    var previousPresentationAnchors: [GlobalElementID: Bounds<Pixels>] = [:]

    // MARK: Named coordinate spaces (`OV-E`, `OV-N`, `OV-P`)

    /// The named spaces open in prepaint, innermost last (`OV-E` item 2):
    /// pushed by a `CoordinateSpaceScope` around its content's prepaint. A
    /// `Deferred` presentation keeps the stack (`OV-M` item 2).
    var namedSpaces: [NamedSpace] = []

    // MARK: Liquid Glass (`LG-I`)

    /// The containers open in prepaint, innermost last: a `GlassEffectContainer` pushes one around its content's
    /// prepaint, and a glass layer inside registers into the last (`LG-I`). Per-frame scratch, cleared at `render`.
    var glassGroups: [GlassGroup] = []

    /// The `glassEffectID`/`glassEffectUnion` tags open in prepaint, innermost last (`LG-H`, `LG-K`).
    var glassTags: [GlassTag] = []

    /// How many `GlassEffectContainer`s are painting their content: a glass layer inside one emits nothing (the
    /// container emitted the merged blobs before its content, `LG-I`).
    var glassContainerPaintDepth = 0

    /// The named-space stack in force at each hitbox's registration, by
    /// hitbox index (`OV-E` item 3) — filled only while `namedSpaces` is
    /// non-empty, so a tree with no scope stores nothing. `Window` keeps it as
    /// `lastHitboxNamedSpaces`; hit testing never reads it.
    private(set) var hitboxNamedSpaces: [Int: [NamedSpace]] = [:]

    /// How many snapshots `hitboxNamedSpaces` took this frame (`OV-E` item 3's
    /// work counter, test A7).
    private(set) var namedSpaceSnapshots = 0

    /// The spaces presentation declarers recorded this frame, by declarer
    /// (`OV-N`, `OV-P`): `Window.lastPresentationSpaces` after the frame.
    /// Frame-scoped, never `StateTable`.
    private(set) var presentationSpaces: [GlobalElementID: NamedSpace] = [:]

    /// The spaces the LAST frame recorded, handed in by `Window` (`OV-K`,
    /// `OV-N`): an overlay maps its point through its declarer's space of the
    /// last completed frame. Empty for a frame rendered without a window.
    var previousPresentationSpaces: [GlobalElementID: NamedSpace] = [:]

    /// Records `space` as `id`'s presentation space (`OV-N`, `OV-P`).
    func recordPresentationSpace(_ space: NamedSpace, for id: GlobalElementID) {
        presentationSpaces[id] = space
    }

    /// Notes the named-space stack for the hitbox at `index` (`insertHitbox`).
    private func snapshotNamedSpaces(forHitbox index: Int) {
        guard !namedSpaces.isEmpty else { return }
        hitboxNamedSpaces[index] = namedSpaces
        namedSpaceSnapshots += 1
    }

    /// The popovers this frame presented, in registration order — so the
    /// topmost last (spec §3.7): `Window.lastOpenPopovers` after the frame.
    /// Frame-scoped, never `StateTable`.
    private(set) var openPopovers: [OpenPopover] = []

    /// Registers an open popover (`AnchoredPresentation.prepaint`).
    func registerOpenPopover(_ popover: OpenPopover) {
        openPopovers.append(popover)
    }

    /// The tooltip on screen, handed in by `Window` before it renders
    /// (`MN-P` item 2); `nil` with none, so a frame without one paints
    /// nothing more.
    var tooltip: VisibleTooltip?

    /// The window's handle a pull-down presents through (spec §3.4); `nil` for
    /// a frame rendered without a window.
    var menuPresenter: MenuPresenter?

    /// `bounds` (an element's, in the current scroll offset) as drawn, in window
    /// points: the scroll translation, then the open render effects' composed
    /// map as a bounding box, as an accessibility frame is made (`MA-B`,
    /// divergence 107). With no effect open it is `scrolled(bounds)` bit for
    /// bit. The one function every presentation anchor and context-menu record
    /// goes through.
    /// `ownEffects` is a legacy element's own `Decoration.renderEffects` when it records before its
    /// registration opens them (`MA-G`).
    func presentationWindowBounds(_ bounds: Bounds<Pixels>, ownEffects: [RenderEffectSpec] = []) -> Bounds<Pixels> {
        effectBoundingBox(of: scrolled(bounds), ownEffects: ownEffects, bounds: bounds)
    }

    /// Records `bounds` (this element's, in the current offset) as `id`'s
    /// presentation anchor, in window points as drawn: render effects included
    /// (`MA-A`, `MA-B`).
    func recordPresentationAnchor(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  ownEffects: [RenderEffectSpec] = []) {
        let windowBounds = presentationWindowBounds(bounds, ownEffects: ownEffects)
        presentationAnchors[id] = windowBounds
        prepaintLog?.anchors.append((id, windowBounds))
    }

    /// A ledger's anchor again (`RW-K`): the bounds are already window-space, so the offset is not added twice.
    func replayPresentationAnchor(_ id: GlobalElementID, windowBounds: Bounds<Pixels>) {
        presentationAnchors[id] = windowBounds
        prepaintLog?.anchors.append((id, windowBounds))
    }

    /// Set by a collecting `List` whose window is unbounded only because its
    /// scroller has not measured a viewport yet (ruling AB-X rule 3). `Window`
    /// hands it to `WindowAccessibility.frameDidRender`, which dirties the window
    /// only when the previous drawn frame did not ask too.
    private(set) var wantsAccessibilityRetry = false

    /// Ask for one more frame so an accessibility client sees what this frame
    /// could not publish. A no-op unless collecting.
    ///
    /// **Not `requestAnotherFrame()`**: `wantsAnotherFrame` is honoured on every
    /// frame, so a scroller that never measures a viewport (zero height) would
    /// keep the display link awake forever. This one is capped by its reader.
    func requestAccessibilityRetry() {
        guard collectsAccessibility else { return }
        wantsAccessibilityRetry = true
    }

    /// The row whose content is being recorded (`OG-F`): a record made inside it is adopted by that row's record when
    /// no nearer ancestor of the same row recorded, so a content list's row is the parent of its content's text
    /// although the content's ids do not hang under the row's.
    private(set) var accessibilityAdopter: GlobalElementID?

    /// Runs `body` with `row` as the accessibility adopter of every record it makes. A no-op while not collecting.
    func withAccessibilityAdopter<R>(_ row: GlobalElementID, _ body: () -> R) -> R {
        guard collectsAccessibility else { return body() }
        let outer = accessibilityAdopter
        accessibilityAdopter = row
        defer { accessibilityAdopter = outer }
        return body()
    }

    /// The exceptions of the open suppression scopes, outermost first.
    private var accessibilitySuppressionExceptions: [GlobalElementID?] = []

    /// Runs `body` with accessibility records suppressed for everything except
    /// `exception` — for a subtree a client must not see even though it runs
    /// `prepaint` (`display: none`, ruling AB-O; a `List`'s unbounded window,
    /// which excepts the list's own node, AB-X). Closure form for `clipped(to:offsetBy:)`'s
    /// reason: an unbalanced scope is not expressible. A no-op while not
    /// collecting.
    func withAccessibilitySuppressed<R>(except exception: GlobalElementID?, _ body: () -> R) -> R {
        guard collectsAccessibility else { return body() }
        accessibilitySuppressionExceptions.append(exception)
        defer { accessibilitySuppressionExceptions.removeLast() }
        return body()
    }

    /// Runs `body` inside an accessibility suppression scope when `node` is
    /// hidden (`isHidden`), and plainly otherwise — the one hidden check (ruling
    /// AB-O), shared by `Element.prepaintGroup` (a whole element) and
    /// `ModifiedElement`'s per-layer prepaint (each inner layer, which receives
    /// no group default of its own — ruling MC-B's "any hook in those defaults
    /// is mirrored per layer"). Read only while collecting. Pinned per layer by
    /// `aHiddenInnerModifierLayerSuppressesEverythingInsideIt`.
    ///
    /// **Reads `isHidden` since stage 6b** (`LR-DH` item 3), which reads
    /// `hiddenNodes` alone since stage 9 (`LR-FC`).
    func suppressingAccessibilityIfHidden<R>(_ node: LayoutNodeID, _ body: () -> R) -> R {
        guard collectsAccessibility, isHidden(node) else { return body() }
        return withAccessibilitySuppressed(except: nil, body)
    }

    /// True inside a suppression scope, unless `id` is the **outermost** scope's
    /// exception: a `List` suppressing its rows keeps its own node, and a
    /// hidden ancestor (`except: nil`, outermost) still silences that `List`.
    func isAccessibilitySuppressed(for id: GlobalElementID) -> Bool {
        guard let outermost = accessibilitySuppressionExceptions.first else { return false }
        return outermost != id
    }

    /// A record's geometry: `bounds` translated exactly as `insertHitbox`
    /// translates it, that rect intersected with the active clip — the rect a
    /// hitbox would register at — and the hitbox's layer (AB-E, AB-W). The
    /// record's `order` is not known here: `AccessibilityTreeBuilder` fills it
    /// from the record's first position.
    private func accessibilityGeometry(for bounds: Bounds<Pixels>) -> AccessibilityGeometry {
        let translated = translatedByActiveOffset(bounds)
        guard let effect = prepaintEffects.last else {
            return AccessibilityGeometry(frame: translated,
                                         visibleFrame: Self.intersect(activeClip, translated),
                                         layer: activeLayer)
        }
        // Inside render effects: the transformed frame's bounding box, its
        // visible part cut by the outer clip (`GX-I`; X1, X2, X4, X5).
        return AccessibilityGeometry(
            frame: effect.composed.boundingBox(of: translated),
            visibleFrame: Self.intersect(effect.outerClip,
                                         effect.composed.boundingBox(of: Self.intersect(activeClip, translated))),
            layer: activeLayer)
    }

    /// The operands `accessibilityGeometry` evaluates under a render effect, or `nil` outside one (`AT-A`).
    private func accessibilityLocalRects(for bounds: Bounds<Pixels>) -> AXLocalRects? {
        guard !prepaintEffects.isEmpty else { return nil }
        let translated = translatedByActiveOffset(bounds)
        return AXLocalRects(frame: translated, clipped: Self.intersect(activeClip, translated), chain: currentEffectChain())
    }

    /// The open effects as an `AXEffectChain`, built once per stack (`AT-G`).
    func currentEffectChain() -> AXEffectChain {
        if let axEffectChain { return axEffectChain }
        let chain = AXEffectChain(steps: prepaintEffects.map { AXEffectStep(map: $0.map, clipLocal: $0.clipLocal) })
        axEffectChain = chain
        return chain
    }

    /// `bounds` moved by the active scroll translation — what `insertHitbox`,
    /// `fill` and `emitAXNode` each apply before storing or emitting.
    private func translatedByActiveOffset(_ bounds: Bounds<Pixels>) -> Bounds<Pixels> {
        Bounds(origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                             y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
               size: bounds.size)
    }

    /// Records `node` as `id`'s accessibility node, resolving its `frame` and
    /// `children` from the parameters rather than from whatever `node` itself
    /// carried — see `AXNode`'s own doc on why a declared value's `frame` and
    /// `children` are not meaningful on the way in.
    ///
    /// **Also persists a durable copy, under a dedicated retention slot —
    /// this is what makes `axNode(for:)` below possible at all.** `axNodes`
    /// itself is rebuilt from scratch every frame (see its own doc), so an id
    /// not produced THIS frame is simply absent from it — a dictionary miss a
    /// caller cannot tell apart from "never existed". Design spec §9 needs
    /// more than that: a handle an AX client still holds must survive and
    /// report itself invalid, not vanish. `StateTable` already has exactly
    /// that mechanism (Tasks 1-2 of this milestone: an entry's `value`
    /// outlives the frame that stopped producing it, and `isLive` says
    /// whether it was actually produced). Riding it here is Task 4's rule
    /// applied a second time — "validity is `StateTable.isLive`, not a second
    /// liveness notion" — so this writes to a distinct child slot of `id`,
    /// never `id` itself, on `focusRetentionSlot`'s exact footing: `id` is
    /// already `ScrollView`'s own `withState(id, …)` key, typed `ScrollState`,
    /// and writing an `AXNode` there would silently clobber it (mismatched
    /// types are `StateTable.write`'s own documented clobber hazard).
    @discardableResult
    func emitAXNode(_ node: AXNode, at bounds: Bounds<Pixels>, id: GlobalElementID,
                    children: [GlobalElementID]) -> AXNode {
        var resolved = node
        // Translated by the active scroll offset, exactly as `insertHitbox`
        // translates a hitbox (ruling AB-E). **It was not, until the
        // accessibility bridge's lane 1**: a node inside a `ScrollView`
        // scrolled by 40 reported its content-space y of 100 where it was on
        // screen at 60, measured by
        // `aNodeInsideAScrolledScrollViewReportsItsOnScreenFrame` before the
        // fix. Unclipped, unlike the hitbox: a frame is where the node IS, and a
        // client reads what is scrolled out of view too (arm R17).
        resolved.frame = translatedByActiveOffset(bounds)
        if let effect = prepaintEffects.last { resolved.frame = effect.composed.boundingBox(of: resolved.frame) }
        resolved.children = children
        resolved.isValid = true
        axNodes[id] = resolved
        if let log = prepaintLog {
            log.axNodes.append((id, resolved))
            log.axNodeLocals.append(prepaintEffects.isEmpty ? nil : AXLocalRects(
                frame: translatedByActiveOffset(bounds), clipped: translatedByActiveOffset(bounds),
                chain: currentEffectChain()))
            log.allowedStateWrites += 1
        }
        stateTable.withState(Self.axRetentionSlot(for: id), initial: resolved) { $0 = resolved }
        prepaintLog?.allowedStateWrites -= 1
        return resolved
    }

    /// The state-table key that backs an AX handle's retention window — see
    /// `emitAXNode`'s own doc for why it must be a distinct slot rather than
    /// `id` itself. `at: 0` is inert, on `focusRetentionSlot`'s footing:
    /// `GlobalElementID.child(of:at:name:)` always prefers `name` when one is
    /// supplied.
    static func axRetentionSlot(for id: GlobalElementID) -> GlobalElementID {
        .child(of: id, at: 0, name: ElementID("$ax"))
    }

    /// The durable accessibility record for `id` — design spec §9's actual
    /// requirement, and the reason `emitAXNode` above writes a second copy.
    /// `Frame.axNodes[id]` only ever answers "was this produced THIS frame";
    /// this answers "was `id` produced by the last COMPLETED frame" — exactly
    /// the query an AX client holding `id` across frames needs, and see the
    /// next paragraph for why that is not quite "is it current right now".
    ///
    /// **`.isValid` is `StateTable.isLive` at the retention slot, read fresh
    /// on every call — not a value snapshotted at emission.** A node stored
    /// while its element was being produced would read `isValid == true`
    /// forever if that flag were captured once; deriving it here, from the
    /// same table Task 4's focus retention and every `@State` slot already
    /// use, is what keeps this one liveness notion rather than a second one
    /// that could disagree with it.
    ///
    /// **That derivation has a one-frame read lag, and it is documented here
    /// rather than closed.** `StateTable.isLive` reflects the sweep at the
    /// END of the last COMPLETED frame (`Frame.render`'s `stateTable.sweep()`
    /// call); an element that stops being produced mid-frame is not noticed
    /// until that frame's own sweep runs, so a query made DURING the frame it
    /// vanished in still reads `isValid == true` — even though
    /// `Frame.axNodes[id]` for that very frame is already `nil`. Measured on
    /// this exact shape: emit, sweep (confirms — still `true`), construct the
    /// next frame with nothing re-emitting — `axNode(for:).isValid` is still
    /// `true` while `axNodes[id]` is already `nil` — sweep that frame, and
    /// only then does `isValid` become `false`. **The lag is one-directional
    /// and self-correcting**: it can only report valid one frame too long,
    /// never invalid too early, and it always resolves by the next sweep. A
    /// lag-free answer needs a per-frame production signal alongside
    /// `StateTable.isLive` — the shape `Frame.focusedElementProducedThisFrame`
    /// gives focus — which is a second signal on top of the one liveness
    /// notion this task's brief forbids adding; not built here for that
    /// reason.
    ///
    /// `nil` only once the slot is actually reaped by `sweep()`'s existing
    /// bound (`StateTable.staleAfterGenerations`/`sweepThreshold`) — the same
    /// bound divergence 12 and 17 already ride, not a new one invented here.
    /// Until then, an id that was never emitted at all is indistinguishable
    /// from one reaped long ago (`nil` either way); an id whose element
    /// merely stopped being produced is not — it comes back with
    /// `.isValid == false`, the tombstone spec §9 asks for, rather than
    /// vanishing or dangling. **This reaped→`nil` transition is unpinned by
    /// any test** — the obvious fixture (a fixed set of filler keys) falls
    /// back under `sweepThreshold` before reaching it and the slot then
    /// survives forever reporting `isValid == false`, never `nil`; reaching
    /// the reap needs fresh keys every frame holding the table above
    /// `sweepThreshold`, which no test here does. Left unmeasured rather than
    /// given a test that cannot express the defect (MP-J's shape) — see this
    /// task's fix-round report.
    func axNode(for id: GlobalElementID) -> AXNode? {
        let slot = Self.axRetentionSlot(for: id)
        guard var node = stateTable.peek(slot, as: AXNode.self) else { return nil }
        node.isValid = stateTable.isLive(slot)
        return node
    }

    // MARK: - Focus (design spec §4.2)

    /// What each element asked for on the keyboard side this frame, built
    /// during `prepaint` by `registerHandlers` above.
    ///
    /// **Registered in prepaint, alongside hitboxes and for the same reason**
    /// (§4.2, and §8.1 before it): it is the one phase where positions have
    /// resolved and nothing has been emitted yet. Focus itself needs no
    /// geometry — nothing here reads `bounds` — but the registration rides on
    /// the call that does, so a conformer that registers its click target
    /// registers its focusability in the same line and cannot forget one.
    ///
    /// `Window` captures this after the frame the way it captures `hitboxes`,
    /// because the frame is gone by the time a key event arrives.
    private(set) var focusRegistry = FocusRegistry()

    /// The focused element for this frame — handed in from `Window`, then
    /// possibly **cleared here** by `resolveFocus()` — see that method's own
    /// doc for the actual rule, which is no longer just "if this frame did
    /// not produce it": an id the state table still retains, live or
    /// tombstoned, survives a frame that did not produce it (divergence 17).
    ///
    /// A `var` rather than a `let`, unlike `activeElement`, and that difference
    /// is the whole of §4.2's dangling rule: `Window` reads this back after
    /// `render` returns, so the clearing decision is made against the registry
    /// the frame actually built rather than against the previous frame's.
    private(set) var focusedElement: GlobalElementID?

    /// Whether `registerHandlers` saw `focusedElement` produced this frame —
    /// **independent of what it asked for**, unlike `focusRegistry.isFocusable`.
    /// See `registerHandlers`'s own doc. Defaults `false`; nothing has to reset
    /// it between frames because `Frame` itself is rebuilt fresh every frame
    /// (`Window.drawFrameIfNeeded`).
    private var focusedElementProducedThisFrame = false

    /// The restoring scopes open around the prepaint in progress, outermost last (`KF-AM`); empty without a scope.
    var restoreScopeStack: [RestoreScopeKey] = []
    /// How many restoring scopes are open in layout (the depth half of a scope's key).
    var restoreLayoutDepth = 0
    /// What the window handed in to restore focus from (`KF-AM`); `nil` when it has no scope record.
    var restoreInput: RestoreInput?
    /// Whether `dropFocus` moved focus to a recorded element this frame.
    var restoredFocus = false

    /// Drops focus when the focused element was not produced this frame AND
    /// is no longer retained by the state table (design spec §4.2, closing
    /// CLAUDE.md's divergence 17).
    ///
    /// **Called once per frame, from `render`, at the prepaint/paint boundary
    /// — beside `resolveHover(at:)` and for its reason.** "Was it produced" is
    /// not knowable until every element's `prepaint` has run, so asking earlier
    /// would answer from a half-built registry; asking later, after `paint`,
    /// would let this frame paint a focus ring for an element it has already
    /// decided is not focused.
    ///
    /// **Two separate questions, and conflating them is the trap.** "Is
    /// `focused` still `.focusable()` right now" is `focusRegistry.isFocusable`;
    /// an element that answers no to that but WAS produced this frame (it
    /// simply stopped asking to be focusable) loses focus on the spot — the
    /// existing contract, pinned by `anElementThatStopsBeingFocusableLosesFocus`,
    /// and nothing here weakens it. "Was `focused` produced at all this frame"
    /// is `focusedElementProducedThisFrame`, and only when that is ALSO false —
    /// nothing at `focused`'s position in the tree ran `prepaint` — does this
    /// fall back to the state table. **One notion of "still exists", not two**
    /// (design spec §5): rather than a focus-specific grace period, an id that
    /// stops being produced keeps focus for exactly as long as
    /// `StateTable` retains its `$focus` slot — live or tombstoned, the same
    /// `staleAfterGenerations` bound divergence 12's `@State` entries get,
    /// because it rides the identical `sweep()`/reap. Once that slot is
    /// actually reaped, `peek` returns `nil` and focus clears here, one frame
    /// after the reap happened.
    ///
    /// **"The same `staleAfterGenerations` bound" above is the CEILING, not the
    /// behaviour an ordinary tree gets — and three consequences follow that
    /// nobody designed in.** The reap runs only on a sweep where
    /// `storage.count` exceeds `StateTable.sweepThreshold` (**256**), so below
    /// that a retained `$focus` slot is never reaped. All three were measured
    /// through a real `Window` on 2026-09-02, when an `if` was the route; **since
    /// plan task 12 part 1 (`IX-I`) they hold only for a subtree nothing
    /// evaluates** — a `List` row out of its window (`TB-AH`). An element an
    /// evaluated reset removes (an `if`, a loop's dropped tail, a departed
    /// `.id`) loses its `$focus` slot in that frame's `sweep()` — `$focus` is
    /// no longer exempt — and `render` clears focus in the same frame, right
    /// after the sweep (`StateTable.resetFocusSlots`; probe arm F2: SwiftUI
    /// drops focus and does not restore it). Pinned by
    /// `focusDropsWhenAnIfRemovesItsElement` (renamed from
    /// `focusOnAnElementThatStopsBeingProducedIsRetainedWithinTheWindow`).
    ///
    /// 1. **Retained indefinitely, while unevaluated.** A focused `List` row
    ///    windowed out keeps focus for as long as its slot survives — below
    ///    the threshold, indefinitely.
    /// 2. **The unevaluated subtree's still-produced ANCESTORS keep claiming
    ///    its keystrokes.** `focusChain(from:)` walks the retained id's parent
    ///    chain; those ancestors are produced and registered, so an ancestor's
    ///    `onKey` and `keyContext` stay live while the row is out of its
    ///    window. (Through an `if` this no longer happens: focus is `nil` by
    ///    the end of the frame that removed the element, so a keystroke
    ///    reaches `Window.onInput`.)
    /// 3. **Focus is RESTORED on return** from the window —
    ///    `aFocusedListRowSurvivesABoundedExcursionButNotALongerOne`. Through
    ///    an `if` it is not (`IX-I`).
    ///
    /// **All three require a CONFIRMING FRAME, which is easy to trip over.**
    /// `registerHandlers` writes the `$focus` slot only while the focused id is
    /// actually being produced, so `Window.focus(x)` followed by removal with
    /// no frame rendered in between retains nothing — measured by getting it
    /// wrong first, in a probe that skipped the frame and looked like a
    /// refutation of all three. `focusSetWithNoConfirmingFrameHasNothingToRetain`
    /// is that boundary's pin.
    ///
    /// A free method rather than a step inlined into `render`, so a test can
    /// drive `PrepaintPass` directly and resolve focus explicitly, exactly as
    /// `resolveHover(at:)` allows.
    func resolveFocus() {
        guard let focused = focusedElement else { return }
        if focusRegistry.isFocusable(focused) { return }
        // `VF-F` (probes `FO1`, `FO2`): an element inside a `ViewThatFits` candidate that was not chosen loses focus and
        // does not regain it: the candidate registered nothing this frame, but its `$focus` slot is still live.
        if !elidedIDs.isEmpty, elidedIDs.contains(where: { elided in
            var cursor: GlobalElementID? = focused
            while let id = cursor {
                if id == elided { return true }
                cursor = id.parent
            }
            return false
        }) {
            focusedElement = nil
            return
        }
        if focusedElementProducedThisFrame {
            focusedElement = nil
            return
        }
        if stateTable.peek(Self.focusRetentionSlot(for: focused), as: Bool.self) == nil {
            dropFocus()
        }
    }

    /// The topmost **opaque** hitbox containing `point`, or `nil` when nothing
    /// opaque is under it.
    ///
    /// A thin wrapper over `topmostOpaqueHitbox(in:at:)`, which is the single
    /// copy of the ranking and carries its reasoning. `Window` calls the same
    /// function against its own captured copy of the last frame's list, because
    /// the frame that built it is gone by the time an input event arrives.
    func topmostHitbox(at point: Point<Pixels>) -> HitboxID? {
        topmostOpaqueHitbox(in: hitboxes, at: point).map { HitboxID(index: $0) }
    }

    /// This frame's answer to "what is the pointer over", written once by
    /// `resolveHover(at:)` and read by `PaintPass.isHovered(_:)`. `nil` until
    /// `resolveHover` runs, and `nil` again if it runs with nothing under the
    /// pointer.
    private(set) var hoveredHitbox: HitboxID?

    /// The topmost hitbox under the pointer, resolved **once**, against every
    /// hitbox registered so far — design spec §3.3.
    ///
    /// **Called exactly once per frame, from `render`, at the prepaint/paint
    /// boundary — after `prepaint` has returned and before `glyphAtlas.beginFrame()`.**
    /// "Topmost wins" is not knowable until every hitbox has registered, so
    /// resolving during registration (or before it) would give an answer that
    /// depends on declaration order rather than on the finished list. Resolving
    /// here, rather than lazily on first query during `paint`, is what makes
    /// `PaintPass.isHovered(_:)` a plain equality check with no one-frame lag:
    /// every element's `paint` sees the same answer regardless of which of them
    /// asks first.
    ///
    /// A free function rather than folded into `render` itself so a test can
    /// drive `PrepaintPass` directly — the idiom the rest of `HitboxTests.swift`
    /// already uses — and resolve hover explicitly, with no element and no
    /// `Frame.render` call in the way.
    func resolveHover(at point: Point<Pixels>?) {
        hoveredHitbox = point.flatMap { topmostHitbox(at: $0) }
    }

    /// Which **element** owns `hoveredHitbox`, or `nil` when nothing is
    /// hovered.
    ///
    /// **A derived view of `hoveredHitbox`, not a second piece of state** —
    /// there is one resolution per frame and this reads its answer, so the two
    /// cannot disagree. It exists because an element in `paint` has its own
    /// `GlobalElementID` and *not* its `HitboxID`:
    /// `PrepaintPass.registerHandlers(_:at:id:)` returns nothing, so a
    /// conformer has nowhere to keep the index even if it wanted one. See
    /// `PaintPass.isHovered(_ id: GlobalElementID)`.
    ///
    /// **The two keys coincide today and the reason is worth stating**, since
    /// it is what makes this lookup exact rather than approximate: an element
    /// registers at most one hitbox — `registerHandlers` is the only production
    /// path into the list for a handler set and it is called once per element
    /// per frame — so "this element's hitbox is hovered" and "the hovered
    /// hitbox belongs to this element" are the same question. An element that
    /// registered two would make this answer `true` for both, where the
    /// `HitboxID`-keyed query would still separate them.
    var hoveredElement: GlobalElementID? {
        hoveredHitbox.map { hitboxes[$0.index].id }
    }

    /// The cross-frame state table (§4.3).
    ///
    /// **Not owned here — `Frame` is per-frame and this outlives it.** The
    /// window owns it and hands the same instance to every frame; that is the
    /// whole point, and a `Frame` that constructed its own would give every
    /// element fresh state each frame while every test still passed.
    let stateTable: StateTable

    /// The shaping cache (spec §3.2), owned **by the window** exactly as
    /// `stateTable` is, and handed to every frame.
    ///
    /// **A per-frame cache would be a cache that never hits.** It would re-shape
    /// every string on every frame — through CoreText, three times per text item
    /// per layout, since §4.5's automatic minimum probes every item — while
    /// leaving the entire suite green, because a single-frame test cannot tell
    /// a warm cache from a cold one. That is the `StateTable` hazard in a second
    /// place, and `twoFramesShareOneShapingCacheRatherThanReShapingEachFrame`
    /// is the test that can see it: it renders two frames and asserts the miss
    /// count did not double.
    ///
    /// It is keyed on content — `(string, FontKey, width)` — not on element
    /// identity, so two `Text`s showing the same string share one entry and a
    /// `Text` that moves keeps its shape.
    let shapingCache: ShapingCache

    /// The text engine every `Text` and `ProposalText` measures and draws
    /// through (ruling TS-A) — the window's, chosen once per app. By default
    /// the CoreText system over ``shapingCache``, so a test that builds a
    /// frame with its own cache and inspects it sees exactly the entries it
    /// did before the seam.
    let textSystem: any TextSystem

    /// The glyph atlas (spec §3.5), owned **by the window** for exactly the
    /// reasons `stateTable` and `shapingCache` are, and with a sharper
    /// consequence than either.
    ///
    /// **A per-frame atlas would re-rasterize every glyph on every frame** —
    /// `CTFontDrawGlyphs` per glyph per variant, the single most expensive step
    /// in drawing text — *and* would upload a whole fresh texture to the GPU
    /// each time, while every test in the repo stayed green: a single-frame
    /// test cannot tell a warm atlas from a cold one, and the pixels are
    /// identical either way. `theAtlasSurvivesTheFrameThatFilledIt` is what can
    /// see it.
    ///
    /// It is keyed on ``MetalUIText/GlyphKey`` — face, glyph id, size, subpixel
    /// variant and scale factor — so two `Text`s in one font share every glyph
    /// they have in common, and a window dragged onto a display with a
    /// different backing scale re-rasterizes rather than serving a 1x bitmap
    /// into a 2x frame.
    let glyphAtlas: GlyphAtlas

    init(contentSize: Size<Pixels>, scaleFactor: Float, rootFontSize: Double = 16,
         stateTable: StateTable = StateTable(),
         shapingCache: ShapingCache = ShapingCache(),
         textSystem: (any TextSystem)? = nil,
         glyphAtlas: GlyphAtlas = Window.makeGlyphAtlas(),
         theme: Theme = .light,
         lightTheme: Theme = .light,
         darkTheme: Theme = .dark,
         timestamp: Double = 0,
         mousePosition: Point<Pixels>? = nil,
         activeElement: GlobalElementID? = nil,
         focusedElement: GlobalElementID? = nil,
         transaction: Animation? = nil,
         disablesAnimations: Bool = false,
         snapsEveryChange: Bool = false,
         animationStore: AnimationStore = AnimationStore(),
         surfaceRegistry: SurfaceRegistry = SurfaceRegistry(),
         collectsAccessibility: Bool = false,
         reportsUnlowerableFields: Bool = false,
         recordsElementBounds: Bool = false,
         capacityHints: FrameCapacityHints = FrameCapacityHints()) {
        self.tree = LayoutTree(generation: Frame.nextTreeGeneration, reserving: capacityHints.tree)
        self.focusRegistry = FocusRegistry(reserving: capacityHints.focus)
        Frame.nextTreeGeneration += 1
        self.contentSize = contentSize
        self.scaleFactor = scaleFactor
        self.rootFontSize = rootFontSize
        self.stateTable = stateTable
        self.shapingCache = shapingCache
        _ = shapingTraceFromEnvironment
        #if canImport(MetalUIText)
        self.textSystem = textSystem ?? CoreTextTextSystem(cache: shapingCache)
        #else
        guard let textSystem else {
            preconditionFailure("a Frame needs a TextSystem off Apple platforms: there is no CoreText (ruling XP-B)")
        }
        self.textSystem = textSystem
        #endif
        self.glyphAtlas = glyphAtlas
        self.rootTheme = theme
        self.lightTheme = lightTheme
        self.darkTheme = darkTheme
        var root = EnvironmentValues()
        root.theme = theme
        root.textSystemBox = TextSystemBox(self.textSystem)
        root.displayScale = Self.displayScale(forScaleFactor: scaleFactor)
        self.storedRootEnvironment = root
        self.environmentTop = root
        self.timestamp = timestamp
        self.mousePosition = mousePosition
        self.activeElement = activeElement
        self.focusedElement = focusedElement
        self.transaction = transaction
        var rootTransaction = Transaction(animation: snapsEveryChange ? nil : transaction)
        rootTransaction.disablesAnimations = disablesAnimations || snapsEveryChange
        self.snapsEveryChange = snapsEveryChange
        self.transactionTop = rootTransaction
        self.animationStore = animationStore
        self.tree.memo = animationStore.layoutMemo   // the window's layout memo (IV-E)
        self.surfaceRegistry = surfaceRegistry
        self.collectsAccessibility = collectsAccessibility
        self.reportsUnlowerableFields = reportsUnlowerableFields
        self.recordsElementBounds = recordsElementBounds
        // `HP-K` (G33 (b)): reserve only. Every store below is still empty and still rebuilt from nothing.
        if capacityHints.hitboxes > 0 { hitboxes.reserveCapacity(capacityHints.hitboxes) }
        if capacityHints.selectableRegions > 0 { selectableTextRegions.reserveCapacity(capacityHints.selectableRegions) }   // `TXS-H`
        if capacityHints.loweringItems > 0 {
            lowering.items.reserveCapacity(capacityHints.loweringItems)
            lowering.order.reserveCapacity(capacityHints.loweringItems)
        }
        if recordsElementBounds, capacityHints.elementBounds > 0 { elementBounds.reserveCapacity(capacityHints.elementBounds) }
        if collectsAccessibility, capacityHints.axNodes > 0 { axNodes.reserveCapacity(capacityHints.axNodes) }
        // `HP-L`: the scene's rect and glyph arrays, an eighth over for a frame that draws a little more.
        scene.reserveCapacity(rects: capacityHints.sceneRects + capacityHints.sceneRects / 8,
                              glyphs: capacityHints.sceneGlyphs + capacityHints.sceneGlyphs / 8)
        self.scopeCaptureHints = capacityHints.scopeCaptures   // `G51`
        self.startCapacities = currentCapacities()
        // `HT-AG`: only while a test's text sink is installed, the latest frame answers where a run lands in the window.
        if TextPlacementTap.sink != nil { TextPlacementTap.locate = { [weak self] x, y in self?.windowPosition(x: x, y: y) } }
    }

    /// The previous frame's collected counts of its first composite and mask scopes (`G51`), and this frame's, by opening order.
    private var scopeCaptureHints: [Int] = []
    private(set) var scopeCaptureCounts: [Int] = []

    /// Opens `scope`'s capture array with the room the same-numbered scope of the last frame filled (`G51`), and answers its number.
    func reserveCaptures(of scope: PaintScope) -> Int {
        let ordinal = scopeCaptureCounts.count
        guard ordinal < FrameCapacityHints.maxScopeHints else { return -1 }
        scopeCaptureCounts.append(0)
        if ordinal < scopeCaptureHints.count, scopeCaptureHints[ordinal] > 0 { scope.captures.reserveCapacity(scopeCaptureHints[ordinal]) }
        return ordinal
    }

    /// Notes what `scope` collected under the number `reserveCaptures(of:)` gave it.
    func noteCaptured(_ count: Int, ordinal: Int) {
        if ordinal >= 0 { scopeCaptureCounts[ordinal] = count }
    }

    /// The capacities this frame's hot stores started with (`HP-K`); read by the test that pins the seeding.
    private(set) var startCapacities = FrameCapacityHints()

    /// How many entries each hot per-frame store holds now: what the window hands the next frame to reserve.
    func capacityHints() -> FrameCapacityHints {
        FrameCapacityHints(tree: tree.capacityHint, focus: focusRegistry.countHint, hitboxes: hitboxes.count,
                           selectableRegions: selectableTextRegions.count, loweringItems: lowering.items.count, elementBounds: elementBounds.count,
                           axNodes: axNodes.count, sceneRects: scene.rects.count, sceneGlyphs: scene.glyphs.count,
                           scopeCaptures: scopeCaptureCounts)
    }

    /// The capacities the hot stores have now (not their counts).
    private func currentCapacities() -> FrameCapacityHints {
        FrameCapacityHints(tree: tree.capacities, focus: focusRegistry.capacityHint, hitboxes: hitboxes.capacity,
                           selectableRegions: selectableTextRegions.capacity, loweringItems: min(lowering.items.capacity, lowering.order.capacity),
                           elementBounds: elementBounds.capacity, axNodes: axNodes.capacity,
                           sceneRects: scene.rects.capacity, sceneGlyphs: scene.glyphs.capacity,
                           scopeCaptures: scopeCaptureHints)
    }

    // MARK: - Lowering diagnostics (plan task 7, rulings LR-C, LR-D)
    //
    // Stage 9 (`LR-FC`) deleted the layout authority — `layoutAuthority`, its
    // `init` parameter and `defaultLayoutAuthority` — with the legacy engine:
    // every frame lowers its legacy elements onto the proposal kernel.

    /// Whether a site with no proposal lowering records an `UnlowerableField` and
    /// carries on instead of trapping. **Set only by tests** (the differential
    /// harness): a diagnostic is what lets a lowering test read red without
    /// truncating the suite (ruling LR-C). Production frames never set it, and the
    /// exit tests that pin each trap run with it off.
    let reportsUnlowerableFields: Bool

    /// What the sites reported, in registration order — **empty unless
    /// `reportsUnlowerableFields`**.
    private(set) var unlowerableFields: [UnlowerableField] = []

    /// The proposal lowering's item records and bounds aliases (plan task 7, stage
    /// 2; rulings LR-AB, LR-AT).
    var lowering = LoweringState()

    /// The element nodes a lowered `hidden()` produced this frame (plan task 7,
    /// stage 6b, ruling `LR-DH`): a `display: .none` node is laid out as if shown
    /// and its element node is inserted here by `LegacyLowering.swift`, and the
    /// three gates read it — paint skipped (`Element.paintGroup`), hitboxes under
    /// the pointer-disable scope (`disablingHitTestingIfHidden`), accessibility
    /// suppressed (`isHidden`) — per inner `ModifiedElement` layer, in
    /// `AnyElement`'s group entry and at the root. The one source of "hidden"
    /// since stage 9 (`LR-FC`).
    var hiddenNodes: Set<LayoutNodeID> = []

    // MARK: ViewThatFits (`VF-`, record 217)

    /// One `ViewThatFits` of this frame's build: its node, its candidates' roots in order, and the tree's node count
    /// when its content began, so that candidate `i` owns the node range `(candidates[i-1], candidates[i]]` (a post-order
    /// allocation: a candidate's subtree is contiguous and ends at its root). `VF-C`, `VF-D`.
    struct FitSpan {
        let node: LayoutNodeID
        let candidates: [LayoutNodeID]
        let start: Int
    }

    /// What a build-time note under a `ViewThatFits` registered, and the node-index interval it covers (`VF-D`).
    struct FitNote {
        enum Kind {
            case lifecycle(LifecycleStore.Key)
            case presentation(PresentationRecord.Key)
        }
        let kind: Kind
        let low: Int
        let high: Int
    }

    /// The `ViewThatFits` of this build, in registration order (inner before outer).
    var fitSpans: [FitSpan] = []
    /// How many `ViewThatFits` contents enclose the node being built; a note is journaled only while this is positive,
    /// and a graft window opened while it is positive is refused (`VF-H`).
    var fitDepth = 0
    /// The notes made while `fitDepth > 0`.
    var fitNotes: [FitNote] = []
    /// The roots of the candidates a layout did not choose (`VF-C`), set by `applyFitChoices()` after layout. An element
    /// whose node is here prepaints and paints nothing (`Element.prepaintGroup`).
    var elidedNodes: Set<LayoutNodeID> = []
    /// The ids of the elements elided this prepaint, so a focused element inside an unchosen candidate is cleared (`VF-F`).
    var elidedIDs: [GlobalElementID] = []

    /// Whether `node` is the root of an unchosen `ViewThatFits` candidate: one `isEmpty` per prepainted element in a
    /// tree with none.
    @inline(__always)
    func isElided(_ node: LayoutNodeID) -> Bool {
        !elidedNodes.isEmpty && elidedNodes.contains(node)
    }

    /// Whether `nodes` is non-empty and every node is elided: a group-level hook (a geometry, modifier-keys or identified
    /// scope, a scroll target) registers nothing for content an unchosen candidate elided.
    func allElided(_ nodes: [LayoutNodeID]) -> Bool {
        !elidedNodes.isEmpty && !nodes.isEmpty && nodes.allSatisfy { elidedNodes.contains($0) }
    }

    /// Whether `node` is hidden for accessibility: a lowered `hidden()` put it in
    /// `hiddenNodes` (`LR-DH` item 3). Until stage 9 it also read the node's
    /// registered style for the legacy path's `display: .none` (ruling AB-O); no
    /// node carries a style since (`LR-FC`).
    func isHidden(_ node: LayoutNodeID) -> Bool {
        hiddenNodes.contains(node)
    }

    /// Whether `elementBounds` is filled. Set only by tests (the differential
    /// harness, ruling LR-D).
    let recordsElementBounds: Bool

    /// Each element's resolved bounds this frame, by id — **empty unless
    /// `recordsElementBounds`**. Written at the four places an element's bounds
    /// are handed to its `prepaint`: the root (`render`), every group member
    /// (`Element.prepaintGroup`, and `AnyElement`'s own group entry, a copy of it —
    /// lane 5), and every inner `ModifiedElement` layer (`prepaintLayer`). An id
    /// placed twice keeps its last rect.
    private(set) var elementBounds: [GlobalElementID: Bounds<Pixels>] = [:]

    /// Records `bounds` for `id` when this frame records element bounds.
    ///
    /// **Also where a pending `scrollTo` finds its target** (ruling `DD-G`
    /// item 3), whether or not the frame records bounds: one flag read per
    /// element while no request is pending.
    func recordElementBounds(_ id: GlobalElementID, _ bounds: Bounds<Pixels>) {
        elementPrepaints += 1
        if pendingGhostAnchors { ghostAnchorSeen.insert(id) }
        if hasUnresolvedScrollRequests { matchScrollRequests(id, bounds) }
        guard recordsElementBounds else { return }
        elementBounds[id] = bounds
        prepaintLog?.elementBounds.append((id, bounds))
    }

    /// Records an `IdentifiedGroup`'s row: the union of the rects of the nodes its content
    /// handed its parent (`TW-A`, `TW-B`). Writes `elementBounds` **only** and never
    /// matches a `scrollTo` request (`TW-C`, `DD-G`): the content's own rows still do.
    func recordIdentifiedBounds(_ id: GlobalElementID, nodes: [LayoutNodeID]) {
        guard recordsElementBounds, !nodes.isEmpty else { return }
        let union = union(of: nodes)
        elementBounds[id] = union
        prepaintLog?.elementBounds.append((id, union))
    }

    /// A legacy site met a field (or is a site) with no proposal lowering.
    /// **Traps** with `field.trapMessage` unless this frame reports; reporting,
    /// records the entry and returns. The site is always the caller's own
    /// argument (ruling LR-C). For a site that registers nothing in place of the
    /// field — `StyledComponent`'s amend — this is the whole check.
    func noteUnlowerable(_ field: UnlowerableField) {
        guard reportsUnlowerableFields else { preconditionFailure(field.trapMessage) }
        unlowerableFields.append(field)
    }

    /// `noteUnlowerable(_:)`, then — reporting — a 0×0 native leaf in place of
    /// the node the site would have registered, so the frame completes. Whatever
    /// the site had already registered below it is orphaned: its rects are unset
    /// and the harness reports them, which is noise, not silence (ruling LR-C's
    /// cost).
    func unlowerable(_ field: UnlowerableField) -> LayoutNodeID {
        noteUnlowerable(field)
        return requestNativeLeaf { _ in LayoutMeasurement(size: SizeD(width: 0, height: 0)) }
    }

    // MARK: - The stack-axis stack (platform services, `SV-O` item 2)

    /// The axes of the linear stacks enclosing the element being laid out,
    /// innermost last: `HStack`/`Row` push `.horizontal`, `VStack`/`Column`
    /// `.vertical`, and `ZStack`/`Grid` `nil` ("no stack"). A `Divider` reads
    /// the top at its layout request. Every other container pushes nothing, so
    /// it is transparent. Layout-only: the phases after layout never read it.
    private var stackAxes: [ProposalStackAxis?] = []

    /// The innermost enclosing stack's axis, or `nil` outside any stack or
    /// inside a `ZStack` or `Grid` (`SV-O` item 2, `V3`, `V4`).
    var stackAxis: ProposalStackAxis? { stackAxes.last ?? nil }

    /// Runs `body` — a container's request of its children's layout — with
    /// `axis` on top of the stack-axis stack, popped by `defer` on every exit,
    /// so the axis never reaches a later sibling (`SV-O` item 2).
    func withStackAxis<T>(_ axis: ProposalStackAxis?, _ body: () -> T) -> T {
        stackAxes.append(axis)
        defer { stackAxes.removeLast() }
        return body()
    }

    // MARK: - Layout phase

    // Stage 9 (`LR-FC`): the legacy registrars `requestNode(style:children:)`
    // and `requestLeaf(style:measure:)`, and their proposal-authority backstop
    // (`LR-C`), went with the legacy engine. Every registrar below is native.

    func requestNativeLeaf(measure: @escaping ProposalMeasureFunction) -> LayoutNodeID {
        StackMeter.sample()   // a tree's deepest layout point (`PE-L` item 2)
        return tree.newNativeLeaf(measure: measure)
    }

    /// A keyed leaf (`IV-E`); see ``LayoutPass/requestNativeLeaf(key:measure:)``.
    func requestNativeLeaf(key: AnyHashable, measure: @escaping ProposalMeasureFunction) -> LayoutNodeID {
        StackMeter.sample()
        return tree.newNativeLeaf(key: key, measure: measure)
    }

    func requestNativeOverlay(children: [LayoutNodeID],
                              alignment: ProposalAlignment = .center) -> LayoutNodeID {
        tree.newNativeOverlay(children: children, alignment: alignment)
    }

    func requestNativeOverlayAttachment(child: LayoutNodeID, overlay: LayoutNodeID,
                                        alignment: ProposalAlignment = .center) -> LayoutNodeID {
        tree.newNativeOverlayAttachment(child: child, overlay: overlay, alignment: alignment)
    }

    func requestNativeFrame(child: LayoutNodeID, width: Double? = nil,
                            height: Double? = nil,
                            minWidth: Double? = nil, idealWidth: Double? = nil,
                            maxWidth: Double? = nil,
                            minHeight: Double? = nil, idealHeight: Double? = nil,
                            maxHeight: Double? = nil,
                            alignment: ProposalAlignment = .center) -> LayoutNodeID {
        tree.newNativeFrame(child: child, width: width, height: height,
                            minWidth: minWidth, idealWidth: idealWidth,
                            maxWidth: maxWidth,
                            minHeight: minHeight, idealHeight: idealHeight,
                            maxHeight: maxHeight,
                            alignment: alignment)
    }

    func requestNativePadding(child: LayoutNodeID,
                              insets: Edges<Double>) -> LayoutNodeID {
        tree.newNativePadding(child: child, insets: insets)
    }

    func requestNativeFixedSize(child: LayoutNodeID,
                                horizontal: Bool = true,
                                vertical: Bool = true) -> LayoutNodeID {
        tree.newNativeFixedSize(child: child, horizontal: horizontal, vertical: vertical)
    }

    func requestNativeAspectRatio(child: LayoutNodeID, ratio: Double?,
                                  contentMode: AspectRatioContentMode = .fit) -> LayoutNodeID {
        tree.newNativeAspectRatio(child: child, ratio: ratio, contentMode: contentMode)
    }

    func requestNativeLayoutPriority(child: LayoutNodeID, priority: Double) -> LayoutNodeID {
        tree.newNativeLayoutPriority(child: child, priority: priority)
    }

    func requestNativeSpacer(minLength: Double? = nil) -> LayoutNodeID {
        tree.newNativeSpacer(minLength: minLength)
    }

    func requestNativeFirstFitting(children: [LayoutNodeID], horizontal: Bool, vertical: Bool) -> LayoutNodeID {
        tree.newNativeFirstFitting(children: children, horizontal: horizontal, vertical: vertical)
    }

    func requestNativeScrollViewport(child: LayoutNodeID,
                                     axis: ProposalStackAxis) -> LayoutNodeID {
        tree.newNativeScrollViewport(child: child, axis: axis)
    }

    func requestNativeScrollViewport(child: LayoutNodeID, horizontal: Bool, vertical: Bool) -> LayoutNodeID {
        tree.newNativeScrollViewport(child: child, horizontal: horizontal, vertical: vertical)   // `XS-B`
    }

    func requestNativeLinearStack(children: [LayoutNodeID], axis: ProposalStackAxis,
                                  spacing: Double? = 0,
                                  alignment: ProposalAlignment = .center,
                                  baseline: ProposalTextBaseline? = nil) -> LayoutNodeID {
        tree.newNativeLinearStack(children: children, axis: axis, spacing: spacing,
                                  alignment: alignment, baseline: baseline)
    }

    func requestNativeLayout(_ layout: some ProposalLayout,
                             children: [LayoutNodeID]) -> LayoutNodeID {
        tree.newNativeLayout(layout, children: children)
    }

    /// Lays the finished tree out, between `requestLayout` and `prepaint`. Not
    /// reachable from any pass: elements contribute nodes, the frame runs the
    /// engine on the finished root.
    ///
    /// **One engine since stage 9** (`LR-FC`). The root is measured at the
    /// content size and placed CENTRED at its own answer
    /// (`computeNativeLayout(root:proposal:centredIn:)`, ruling CN-J, probe
    /// R1/R2); a root that takes the whole offer fills the window. Until stage 9
    /// a legacy root ran the CSS flex engine here instead.
    ///
    /// **Presentations first** (plan task 7, stage 5, ruling `LR-CM`). With any
    /// presentation registered: each presentation root in registration order in
    /// its own native run, with the window as proposal and bounds, then the root
    /// exactly as before.
    /// **Before** the root, so `LayoutTree.lastNativeLayoutWork` still reads the
    /// root's own run (`SA-M`); separate runs, so a presentation's depth counts
    /// from its own root (`SA-L`) and the root's placement (`CN-J`) is untouched.
    ///
    /// **Content size limits first** (ruling `SV-L` item 2): under
    /// `.contentMinSize` the root is measured at a zero proposal, under
    /// `.contentSize` also at an infinite one — measure-only runs, before every
    /// real run, so `lastNativeLayoutWork` still reads the root's own. Under
    /// `.automatic` nothing is measured.
    func computeRootLayout(root: LayoutNodeID, toolbarStrip strip: LayoutNodeID? = nil,
                           menuBar bar: LayoutNodeID? = nil, windowControls controls: LayoutNodeID? = nil) {
        // `UK-H`: the safe-area table belongs to one layout. `LayoutTree.reset` has no production caller, so the table
        // (held on the window's memo) is cleared here, before this frame places anything.
        if tree.safeAreaTable != nil { tree.safeAreaTable = nil }
        let width = Double(contentSize.width.value), height = Double(contentSize.height.value)
        // A drawn toolbar strip takes the window's top (`MD-K` item 2), and a
        // drawn menu bar the top above it (`SG-A` item 5): the root is offered,
        // and centred in, the rect below both, and the window's content limits
        // include them. Without either, `top` is 0 — today's values.
        let barHeight = bar == nil ? 0 : Double(MenuBarStrip.height)
        let stripHeight = strip == nil ? 0 : Double(ToolbarStrip.height)
        let top = barHeight + stripHeight
        let rootHeight = max(0, height - top)
        if contentSizeLimitsMode != .automatic {
            contentMinimum = Self.size(of: tree.measureNativeLayout(root: root, proposal: .zero), plus: top)
            if contentSizeLimitsMode == .contentSize {
                contentMaximum = Self.size(of: tree.measureNativeLayout(root: root, proposal: .infinity), plus: top)
            }
        }
        for presentation in lowering.presentations {
            tree.computeNativeLayout(root: presentation.root,
                                     proposal: ProposedSize(width: width, height: height),
                                     in: LayoutRect(x: 0, y: 0, width: width, height: height))
        }
        // The bar's and the strip's own runs (`MD-K` item 4, `SG-A` item 5),
        // before the root's so the root's run stays the tree's last
        // (`lastNativeLayoutWork`, the deepest level) — the runs are
        // independent (`MD-Z` item 2). The bar on top, the strip below it.
        if let bar {
            _ = tree.computeNativeLayout(root: bar,
                                         proposal: ProposedSize(width: width, height: barHeight),
                                         centredIn: LayoutRect(x: 0, y: 0, width: width, height: barHeight))
        }
        if let strip {
            _ = tree.computeNativeLayout(root: strip,
                                         proposal: ProposedSize(width: width, height: stripHeight),
                                         centredIn: LayoutRect(x: 0, y: barHeight, width: width,
                                                               height: stripHeight))
        }
        // The window buttons' own run (`CW-C`): over the root's rect, taking none of it (the root is laid
        // out at its full size), also before the root's run.
        if let controls, let spec = windowControls {
            let rect = WindowControlsStrip.rect(for: spec, windowWidth: contentSize.width.value)
            _ = tree.computeNativeLayout(root: controls,
                                         proposal: ProposedSize(width: rect.width, height: rect.height),
                                         centredIn: rect)
        }
        var laidOut = root
        if rootEnvironment.hasSafeArea {   // `UK-H`, `UT-H`: the root inside the window's insets and the keyboard, only when there are any
            let insets = rootEnvironment.safeAreaWindowInsets ?? Edges(all: Pixels(0))
            laidOut = tree.newNativeLayout(SafeAreaRootLayout(insets: Edges(
                top: Double(insets.top.value), right: Double(insets.right.value),
                bottom: Double(insets.bottom.value), left: Double(insets.left.value)),
                keyboard: Double(rootEnvironment.keyboardOverlap?.value ?? 0),
                rightToLeft: tree.registersRightToLeft), children: [root])
        }
        _ = tree.computeNativeLayout(root: laidOut,
                                     proposal: ProposedSize(width: width, height: rootHeight),
                                     centredIn: LayoutRect(x: 0, y: top, width: width, height: rootHeight))
    }

    // MARK: - Post-layout phases

    /// A node's resolved bounds, **absolute to the root** — the engine stores
    /// absolute rects, so no parent offset is added here.
    ///
    /// **Through the lowering's bounds alias** (plan task 7, stage 2, ruling LR-AB):
    /// an element its parent grew or stretched is the
    /// item frame the parent registered around it, so every reader of an element's
    /// rect — decoration, hitbox, accessibility, glyph origin — sees the CSS box. A
    /// reader of `tree.layout` for an element would bypass it.
    func bounds(of node: LayoutNodeID) -> Bounds<Pixels> {
        let rect = tree.layout(lowering.alias(node))
        return Bounds(
            origin: Point(x: Pixels(Float(rect.x)), y: Pixels(Float(rect.y))),
            size: Size(width: Pixels(Float(rect.width)), height: Pixels(Float(rect.height))))
    }

    // MARK: - Paint phase

    /// Emits one filled rect, optionally with rounded corners.
    ///
    /// Explicit z-order is still ahead (§7.3): every rect here is
    /// emitted at `order: 0`, and `Scene.finalize()` sorts stably, so equal
    /// orders keep emission sequence — which is why a container's own
    /// background paints under its children provided it emits first.
    /// `bounds` is translated by `activeOffset` and `contentMask` is
    /// `activeClip`, both scaled to match — the whole surface and zero offset
    /// when no `clipped(to:offsetBy:)` block is active, which is why no
    /// existing call site's output moves.
    ///
    /// **`borderColor` and `borderWidths` are parameters, and both paths reach
    /// them.** This doc said "`borderColor` is `.transparent` and there is no
    /// way to set it": that was true of a width derived from `Style.border`, an
    /// `Edges<Length>` whose percentage case resolves against the **containing
    /// block's width**, which the engine computes inside `contentBox` and
    /// discards rather than storing on the node. Re-resolving one here against
    /// the box's own width is the exact mistake CLAUDE.md's percentage-inset
    /// constraint records, and storing the resolved edges on `LayoutTree` is
    /// still what would unblock *that*.
    ///
    /// What unblocked a border was declaring one that needs no resolution.
    /// `NativeModifiedContent`'s `.border` (proposal path) and
    /// `Decoration.border`/`hoverBorder`/`focusBorder` (legacy path, rulings
    /// `OM-B`/`OM-L`) both carry `Pixels`, which paint can pair with a colour
    /// directly. `Style.border` was deleted by stage 10 (`LR-FM` item 1).
    func fill(_ bounds: Bounds<Pixels>, color: Hsla,
              cornerRadii: Corners<Pixels> = Corners(all: Pixels(0)),
              borderColor: Hsla = .transparent,
              borderWidths: Edges<Pixels> = Edges(all: Pixels(0)),
              shape: PrimitiveShape = .roundedRectangle) {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        let rect = MUIRect(
            bounds: translated.scaled(by: scaleFactor),
            contentMask: activeClip.scaled(by: scaleFactor),
            maskCornerRadii: activeClipRadii.scaled(by: scaleFactor),
            background: Hsla(h: color.h, s: color.s, l: color.l, a: color.a * activeOpacity),
            borderColor: Hsla(h: borderColor.h, s: borderColor.s, l: borderColor.l,
                              a: borderColor.a * activeOpacity),
            cornerRadii: cornerRadii.scaled(by: scaleFactor),
            borderWidths: Edges(top: borderWidths.top.scaled(by: scaleFactor),
                                right: borderWidths.right.scaled(by: scaleFactor),
                                bottom: borderWidths.bottom.scaled(by: scaleFactor),
                                left: borderWidths.left.scaled(by: scaleFactor)),
            order: 0, shape: shape)
        if paintScopes.isEmpty {
            retainLog?.noteDirect(CapturedPrimitive(kind: .rect(rect), layer: activeLayer, innerMask: false), depth: clipDepth)
            scene.insert(rect, layer: activeLayer)
        } else {
            insertThroughScopes(.rect(rect, layer: activeLayer, innerMask: false))
        }
    }

    /// Emits one material's backdrop record (rulings `BB-A`, `BB-B`): `fill`'s
    /// arithmetic line for line, with `tint` (a straight-alpha colour the
    /// material table resolved) in place of the background and the blur's
    /// sigma (`MUIBackdropSigmaPoints` points, in device pixels) and
    /// `activeOpacity` in the record -- **the tint's alpha is never multiplied
    /// by the opacity** (`BB-A`): a renderer composites `c·o·(T + (1 − T.a)·B)`.
    /// It goes through the paint scopes like a rect, and inside a shadow, blur
    /// or compositing scope it is drawn as its flat tint rect instead
    /// (`BB-H`, divergence 248).
    func fillBackdrop(_ bounds: Bounds<Pixels>, tint: Hsla,
                      cornerRadii: Corners<Pixels> = Corners(all: Pixels(0)),
                      shape: PrimitiveShape = .roundedRectangle,
                      glassTail: ((inout MUIBackdrop) -> Void)? = nil) {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        var record = MUIBackdrop(
            bounds: MUIBounds(translated.scaled(by: scaleFactor)),
            contentMask: MUIBounds(activeClip.scaled(by: scaleFactor)),
            maskCornerRadii: MUICorners(activeClipRadii.scaled(by: scaleFactor)),
            cornerRadii: MUICorners(cornerRadii.scaled(by: scaleFactor)),
            tint: MUIHsla(tint),
            order: 0, shape: shape.rawValue,
            sigma: Float(MUIBackdropSigmaPoints) * scaleFactor,
            opacity: activeOpacity)
        // A glass's tail (`LG-B`): the look lanes and the members, written by `fillGlass` alone.
        glassTail?(&record)
        if paintScopes.isEmpty {
            retainLog?.noteDirect(CapturedPrimitive(kind: .backdrop(record), layer: activeLayer, innerMask: false), depth: clipDepth)
            scene.insert(record, layer: activeLayer)
        } else {
            insertThroughScopes(.backdrop(record, layer: activeLayer, innerMask: false))
        }
    }

    /// Emits one image quad sampling the whole of `texture` over `bounds`
    /// (ruling TE-AF) — `fill`'s arithmetic exactly: `bounds` in points,
    /// translated by `activeOffset` then scaled, the mask `activeClip` with
    /// its radii, scaled, the opacity `activeOpacity`, on `activeLayer`. The
    /// scene carries `texture` once however often it is drawn.
    func drawImage(_ texture: ImageTexture, in bounds: Bounds<Pixels>, filter: ImageFilter) {
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        let image = MUIImage(bounds: translated.scaled(by: scaleFactor),
                             contentMask: activeClip.scaled(by: scaleFactor),
                             maskCornerRadii: activeClipRadii.scaled(by: scaleFactor),
                             opacity: activeOpacity, filter: filter, order: 0)
        if paintScopes.isEmpty {
            retainLog?.noteDirect(CapturedPrimitive(kind: .image(image, texture: texture), layer: activeLayer, innerMask: false), depth: clipDepth)
            scene.insert(image, texture: texture, layer: activeLayer)
        } else {
            insertThroughScopes(.image(image, texture: texture, layer: activeLayer, innerMask: false))
        }
    }

    /// The largest side of a surface's render target, in device pixels
    /// (MetalView, `MV-E` item 2): the SDL bridge's texture limit
    /// (`mui_renderer_create_texture`); Metal's is 16384 — one limit for both.
    /// A larger element samples its target stretched.
    static let maxSurfaceTargetSide = 8192

    /// The window's map from an element to its surface's `SurfaceID`
    /// (MetalView, `MV-E` item 6) — **not** a `StateTable` entry. A `Frame`
    /// built without a window gets a fresh one.
    let surfaceRegistry: SurfaceRegistry

    /// This frame's app-owned surfaces' draw requests, in paint order —
    /// handed by `Window` to `WindowRenderer.finishFrame(scene:atlas:surfaces:)`
    /// (`MV-F`). A headless `renderFrame` drops them.
    private(set) var surfaceRequests: [SurfaceDrawRequest] = []

    /// The ``SurfaceRedrawTrigger`` of each painted surface that has one, with its id (`TRM-P`): what `Window`
    /// binds after the frame is presented and unbinds when a later frame does not paint the surface.
    private(set) var surfaceTriggers: [(SurfaceID, SurfaceRedrawTrigger)] = []

    /// The accessibility values this frame's elements asked the window to re-read after a surface-only frame, which builds
    /// nothing (`TRM-BH`). Recorded only while collecting accessibility; the window merges them into its own table.
    /// Written in prepaint: logged to `PrepaintLog.liveValues` and re-applied by a prepaint replay, in lock-step with `axNodes`.
    var liveAccessibilityValues: [GlobalElementID: @MainActor () -> String] = [:]

    /// Emits one app-owned surface's quad and its draw request (MetalView,
    /// rulings `MV-D`, `MV-E` item 2, `MV-G`) — ``drawImage(_:in:filter:)``'s
    /// arithmetic line for line: `bounds` in points, translated by
    /// `activeOffset` then scaled, the mask `activeClip` with its radii,
    /// scaled, the opacity `activeOpacity`, on `activeLayer`, linear-filtered,
    /// through `insertThroughScopes` so a transition's ghost and a drag
    /// preview replay it as they replay an image.
    ///
    /// The target is `Int((pt × scale).rounded())` device pixels per axis,
    /// computed from the **laid-out** bounds (a transition never reallocates),
    /// clamped to ``maxSurfaceTargetSide``. **Nothing is emitted** — no quad, no
    /// request, so a renderer releases the target and does no GPU work — when a
    /// side rounds to 0, the translated bounds do not intersect `activeClip`,
    /// or `activeOpacity` is 0 (`MV-G` item 4). A `.continuous` surface notes an
    /// active animation, keeping the display link awake — never
    /// `requestAnotherFrame()` (CLAUDE.md "Animation": never raise both).
    func drawSurface(id: GlobalElementID, bounds: Bounds<Pixels>, policy: RedrawPolicy,
                     value: AnyHashable?, trigger: SurfaceRedrawTrigger? = nil,
                     draw: @escaping @MainActor (any GPUSurfaceContext) -> Void) {
        // Counted before the guards, so a skipped sibling sharing one `.id`
        // keeps its place (`MV-M` item 5).
        let occurrence = surfaceRegistry.occurrence(for: id)
        // `TRM-BB`: every call is noted for a retained record, the skipped ones too (they hold an occurrence), and
        // replayed by ``replaySurfaces(_:)``; the `"surface"` taint is gone.
        func note(_ request: SurfaceDrawRequest?) {
            retainLog?.surfaces.append(RetainLog.SurfaceNote(element: id, occurrence: occurrence, request: request, trigger: trigger))
        }
        let width = min(Self.maxSurfaceTargetSide, Int((bounds.size.width.value * scaleFactor).rounded()))
        let height = min(Self.maxSurfaceTargetSide, Int((bounds.size.height.value * scaleFactor).rounded()))
        guard width > 0, height > 0 else { note(nil); return }
        guard activeOpacity > 0 else { note(nil); return }
        let translated = Bounds(
            origin: Point(x: Pixels(bounds.origin.x.value + activeOffset.x.value),
                          y: Pixels(bounds.origin.y.value + activeOffset.y.value)),
            size: bounds.size)
        let clip = activeClip
        let overlapWidth = min(translated.origin.x.value + translated.size.width.value,
                               clip.origin.x.value + clip.size.width.value)
            - max(translated.origin.x.value, clip.origin.x.value)
        let overlapHeight = min(translated.origin.y.value + translated.size.height.value,
                                clip.origin.y.value + clip.size.height.value)
            - max(translated.origin.y.value, clip.origin.y.value)
        guard overlapWidth > 0, overlapHeight > 0 else { retainLog?.noteClipRead(); note(nil); return }   // `FS-AB`: culled by the clip

        let target = SurfaceTarget(id: surfaceRegistry.id(for: id, occurrence: occurrence), width: width, height: height)
        let quad = MUIImage(bounds: translated.scaled(by: scaleFactor),
                            contentMask: clip.scaled(by: scaleFactor),
                            maskCornerRadii: activeClipRadii.scaled(by: scaleFactor),
                            opacity: activeOpacity, filter: .linear, order: 0)
        insertThroughScopes(.surface(quad, target: target, layer: activeLayer, innerMask: false))
        let request = SurfaceDrawRequest(target: target, scaleFactor: scaleFactor, time: timestamp,
                                         policy: policy, value: value, draw: draw)
        surfaceRequests.append(request)
        note(request)
        if let trigger { surfaceTriggers.append((target.id, trigger)) }
        // A `.continuous` surface taints by `noteActiveAnimation` itself (`activeAnimation`): it is never retained.
        if policy == .continuous { noteActiveAnimation() }
    }

    /// Replays the surface calls a retained record made (`TRM-BB`): each one counts its occurrence, and a drawn one
    /// keeps its id, appends its draw request **at this frame's timestamp** (the one field a request reads from the
    /// frame; the scale, policy, value and closure are the record's, which its key and content serial hold) and its
    /// trigger, exactly as ``drawSurface(id:bounds:policy:value:trigger:draw:)`` would. The quad itself is a leaf of the
    /// record's scene. The caller has checked ``SurfaceRegistry/replays(_:)``.
    func replaySurfaces(_ notes: [RetainLog.SurfaceNote]) {
        for note in notes {
            let occurrence = surfaceRegistry.occurrence(for: note.element)
            guard let old = note.request else { retainLog?.surfaces.append(note); continue }
            let target = SurfaceTarget(id: surfaceRegistry.id(for: note.element, occurrence: occurrence),
                                       width: old.target.width, height: old.target.height)
            surfaceRequests.append(SurfaceDrawRequest(target: target, scaleFactor: old.scaleFactor, time: timestamp,
                                                      policy: old.policy, value: old.value, draw: old.draw))
            if let trigger = note.trigger { surfaceTriggers.append((target.id, trigger)) }
            retainLog?.surfaces.append(note)
        }
    }

    /// Emits one glyph sprite, taking its bitmap from the atlas and rasterizing
    /// it there on first sight.
    ///
    /// **Everything here is already in device pixels and nothing is scaled**,
    /// which is the opposite of `fill` above and is deliberate. A glyph bitmap
    /// is rasterized *on* the device grid — `GlyphKey` carries the scale factor
    /// and `GlyphImage`'s bearings are in device pixels — so the conversion has
    /// already happened, in `ShapedText.placedGlyphs`, once. Scaling again here
    /// would double-scale exactly the way `PaintPass.fill`'s doc warns about.
    ///
    /// **The bearings come from the atlas, not from a second look at the
    /// font.** `PackedGlyph.left`/`.top` are the values the rasterizer computed
    /// with the same `floor`/`ceil` that produced the bitmap's width and height;
    /// re-deriving them from `CTFontGetBoundingRectsForGlyphs` here is the
    /// percentage-inset mistake CLAUDE.md records — one quantity resolved twice,
    /// free to disagree with itself by a pixel.
    ///
    /// Two returns without an error, and they are different situations:
    ///
    /// - **The atlas is full and at its cap** (`nil`, `GL-E`). The atlas has
    ///   already grown as far as it may (a miss that fits after growth is not
    ///   `nil`), so there is no smaller correct answer than dropping the glyph;
    ///   `GlyphAtlas.droppedGlyphs` counts it. It is not a `throw` because that
    ///   would take down a frame that is otherwise entirely drawable.
    /// - **The glyph has no ink** (a zero-area slot — a space, and the
    ///   commonest glyph in a paragraph). Emitting it would add an instance
    ///   whose quad is degenerate and whose sampler reads nothing; the atlas
    ///   still records it so `rasterize` is not re-run for every space.
    ///
    /// `contentMask` is `activeClip`, scaled exactly as `fill` above scales
    /// it. **The offset is scaled here too, and that is the one place this
    /// method is not the mirror of `fill`.** `fill` receives points and scales
    /// the whole translated rect at the end; `draw`'s `bounds` are already in
    /// device pixels, so `activeOffset` — still in points, the space the clip
    /// stack is pushed in — has to be multiplied by `scaleFactor` before it is
    /// added, not after. Adding it unscaled would shift glyphs by the scale
    /// factor's worth of points on a Retina display and by nothing at 1x,
    /// which is exactly the kind of bug a 1x-only test cannot see.
    #if canImport(MetalUIText)
    func draw(_ placed: PlacedGlyph, color: Hsla) {
        drawSprite(key: placed.key, pixelX: placed.pixelX, baselineY: placed.baselineY, color: color) {
            GlyphRaster.rasterize(glyph: placed.key.glyph, font: placed.font,
                                  subpixelVariant: placed.key.subpixelVariant,
                                  scaleFactor: placed.key.scaleFactor)
        }
    }
    #endif

    /// Emits one glyph the frame's ``textSystem`` placed, rasterized by that
    /// system on an atlas miss (ruling TS-A).
    func draw(_ glyph: TextGlyph, color: Hsla) {
        drawSprite(key: glyph.key, pixelX: glyph.pixelX, baselineY: glyph.baselineY, color: color) {
            textSystem.rasterize(glyph.key)
        }
    }

    /// The sprite arithmetic both `draw`s share: atlas lookup, then the
    /// bitmap's bearings, the active offset (scaled), clip, radii, opacity and
    /// layer. One copy, so the two engines' glyphs cannot drift apart here.
    private func drawSprite(key: GlyphKey, pixelX: Int, baselineY: Int, color: Hsla,
                            rasterize: () -> GlyphImage) {
        guard let glyph = spriteGlyph(key: key, pixelX: pixelX, baselineY: baselineY, color: color, ink: false,
                                      rasterize: rasterize) else { return }
        if paintScopes.isEmpty {
            retainLog?.noteDirect(CapturedPrimitive(kind: .glyph(glyph), layer: activeLayer, innerMask: false), depth: clipDepth)
            scene.insert(glyph, layer: activeLayer)
        } else {
            insertThroughScopes(.glyph(glyph, layer: activeLayer, innerMask: false))
        }
    }

    /// The glyph record `drawSprite` emits, or `nil` for a glyph with no ink. **`ink`** (`TG-C`) builds the record as one
    /// element of a gradient text's mask: no clip of its own (the gradient content carries the clip, and the product is the
    /// same whichever side cuts first, as for a shape mask, `CM-A`) and no opacity (the content carries the fade), the
    /// colour's alpha as given.
    private func spriteGlyph(key: GlyphKey, pixelX: Int, baselineY: Int, color: Hsla, ink: Bool,
                             rasterize: () -> GlyphImage) -> MUIGlyph? {
        guard let packed = glyphAtlas.packed(for: key, rasterize: rasterize) else { return nil }
        guard packed.slot.width > 0, packed.slot.height > 0 else { return nil }

        let bounds = Bounds(
            origin: Point(x: ScaledPixels(Float(pixelX + packed.left)),
                          y: ScaledPixels(Float(baselineY - packed.top))),
            size: Size(width: ScaledPixels(Float(packed.slot.width)),
                       height: ScaledPixels(Float(packed.slot.height))))
        let offset = activeOffset
        let dx = offset.x.value * scaleFactor
        let dy = offset.y.value * scaleFactor
        let placedBounds = Bounds(
            origin: Point(x: ScaledPixels(bounds.origin.x.value + dx),
                          y: ScaledPixels(bounds.origin.y.value + dy)),
            size: bounds.size)
        if ink {
            let unbounded = Bounds(origin: Point(x: ScaledPixels(Self.unboundedMask.origin.x),
                                                 y: ScaledPixels(Self.unboundedMask.origin.y)),
                                   size: Size(width: ScaledPixels(Self.unboundedMask.size.width),
                                              height: ScaledPixels(Self.unboundedMask.size.height)))
            return MUIGlyph(bounds: placedBounds, slot: packed.slot, contentMask: unbounded,
                            maskCornerRadii: Corners(all: ScaledPixels(0)), color: color, order: 0)
        }
        return MUIGlyph(bounds: placedBounds, slot: packed.slot,
                        contentMask: activeClip.scaled(by: scaleFactor),
                        maskCornerRadii: activeClipRadii.scaled(by: scaleFactor),
                        color: Hsla(h: color.h, s: color.s, l: color.l,
                                    a: color.a * activeOpacity), order: 0)
    }

    /// One glyph as an element of a gradient text's ink mask (`TG-C`): `draw(_:color:)`'s sprite arithmetic, returned
    /// instead of emitted, at alpha 1. The mask pass reads only coverage; `color` (the gradient's first stop) is what the
    /// glyph draws in when the group is over the target limit and falls back to the first stop (`TG-E`).
    func inkGlyph(_ glyph: TextGlyph, color: Hsla) -> CapturedPrimitive? {
        guard let record = spriteGlyph(key: glyph.key, pixelX: glyph.pixelX, baselineY: glyph.baselineY,
                                       color: Hsla(h: color.h, s: color.s, l: color.l, a: 1),
                                       ink: true, rasterize: { textSystem.rasterize(glyph.key) }) else { return nil }
        return CapturedPrimitive(kind: .glyph(record), layer: activeLayer, innerMask: false)
    }

    // MARK: - Transitions (plan task 13, lane 3, ruling `AN-AE`/`AN-AK`)

    /// The paint scopes open now, innermost last (ruling `GX-G`, generalizing
    /// plan task 13's transition stack): a CLAIMED `TransitionGroup`'s, a
    /// render effect's, a drag source's capture, a `Deferred`'s barrier.
    /// **Empty in every frame of a tree without `.transition`, an effect or an
    /// open drag**, and the emitters above then insert exactly as they always
    /// did: nothing they compute passes through here.
    var paintScopes: [PaintScope] = []

    // MARK: - The drag preview (drag and drop, lane 2, ruling `DN-J`)

    /// The open drag session's source, set by `Window` before `render` —
    /// `nil` in every frame without a session, so nothing below runs.
    var dragSourceID: GlobalElementID?

    /// The open in-window menu's levels, root first, handed in by `Window`
    /// before it renders (menus, `MN-F` item 2); empty with none open, so a
    /// frame without a menu paints nothing more.
    var menuPanelLevels: [MenuSession.Level] = []
    /// The icons the open in-window menu drew this frame (`MN-AP`), for a test to read.
    var menuIconsPainted: [MenuIconPaint] = []

    /// How many menu rows this frame painted — O(visible) per level (`SV-Q`),
    /// read back through `Window.lastMenuRowsPainted`.
    var menuRowsPainted = 0

    /// Each menu picker's widest option title (`SV-AA`): the window's
    /// long-lived cache, handed in before the build; a fresh one otherwise.
    var pickerTitleWidths = PickerTitleWidths()

    /// The drawn alert, handed in by `Window` before it renders (platform
    /// services, `SV-J` item 2); `nil` with none up, so a frame without one
    /// paints nothing more.
    var alertPanel: DrawnAlertPanel?

    /// Runs `body` with `layer` as the active paint layer — the in-window
    /// menu's, above every layer the frame used (`MN-F` item 2). Opens no
    /// accessibility portal: the menu publishes through `Window`, not records.
    func withPaintLayer(_ layer: Int, _ body: () -> Void) {
        layerStack.append(layer)
        defer { layerStack.removeLast() }
        body()
    }

    /// `pointer − press point`, in points: how far the snapshot is replayed
    /// from where the source painted it (`DN-J` item 1).
    var dragPreviewTranslation = Point(x: Pixels(0), y: Pixels(0))

    /// Where a `draggable(_:preview:)` preview's top-left goes, in window
    /// points: the pointer less the press point's offset into the source.
    var dragPreviewOrigin = Point(x: Pixels(0), y: Pixels(0))

    /// The session's last snapshot, handed in by `Window`: replayed when the
    /// source paints nothing this frame (`DN-H` item 4).
    var previousDragSnapshot: [CapturedPrimitive] = []

    /// What the source painted this frame, captured — `nil` when it did not
    /// paint. `Window` keeps it on the session.
    var dragSnapshot: [CapturedPrimitive]?

    /// How many primitives this frame captured for a drag preview (2.14).
    var dragCapturedPrimitives = 0

    /// Render-effect scopes pushed this frame, prepaint and paint together — a
    /// work counter (ruling `GX-G`, test 2.21): 0 for a tree with no
    /// `rotationEffect`, `scaleEffect` or `offset`.
    var effectScopesPushed = 0

    /// Composite scopes pushed this frame (`PF-E`, test L2.5): 0 for a tree
    /// whose `compositingGroup()`s have no shadow or blur outside them.
    var compositeScopesPushed = 0

    /// Offscreen opacity groups this frame composited / baked into one primitive / flattened because their box
    /// exceeded the target limit (`GO-C`): work counters, 0 for a tree with no opacity `compositingGroup()`.
    var groupsComposited = 0
    var groupsBaked = 0
    var groupsFlattenedOversize = 0

    /// Mask scopes pushed, offscreen groups multiplied by a shape clip, lone rects drawn as the ellipse that clips them, and
    /// masked groups kept to the bounding clip because they held a backdrop or exceeded the target limit (`CM-A`): work
    /// counters, 0 for a tree with no ellipse or path clip and no crossing rounded clips.
    var maskScopesPushed = 0
    var groupsMasked = 0
    var masksBakedToEllipse = 0
    var masksFlattenedBackdrop = 0
    var masksFlattenedOversize = 0
    /// Clips between two non-flattening effects drawn as a masked group (`TZ-B`): work counter, 0 for a tree with none.
    var nestedClipMasks = 0

    /// Glyphs `insertIntoScene` drew from a raster at the scale they are drawn at (text under a `scaleEffect`), and those it
    /// drew from their device-scale raster because the atlas refused the new one or knew no key for the slot (`TZ-A`,
    /// `TZ-C`): work counters, 0 for a tree with no scaled text.
    var glyphsRekeyed = 0
    var glyphRekeyFallbacks = 0
    /// Reads of the atlas's slot-to-key map by a glyph that was drawn at another scale (0 for text at its device scale).
    var glyphRekeyLookups = 0

    /// Paths drawn from a raster at their zoom ladder's rung and resampled (`PZ-A`, `PZ-B`), and paths that consulted the
    /// ladder because a flattening scale other than 1 reached them (`PZ-D`): work counters, 0 for a tree with no zoom (the
    /// second is 0 for every path at its device scale). Held by the frame's `RasterCache` and reset by its `beginFrame`, not
    /// stored here: a stored field would grow every `Frame` by 16 bytes and the idle frame's pinned bytes with it.
    var pathsLaddered: Int { animationStore.rasters.pathsLaddered }
    var pathLadderLookups: Int { animationStore.rasters.pathLadderLookups }

    /// Shadows and blurs this frame rendered through a filtered offscreen group, and those whose box exceeded the target
    /// limit and took the CPU raster instead (`GF-B`, `GF-G`): work counters, 0 for a tree the CPU can read.
    var filterGroups = 0
    var filtersFlattenedOversize = 0

    /// `GX-P` item 1: every enclosing wrapper registered at exactly `rect` —
    /// innermost first, stopping at the first that is not — gets the
    /// innermost open effect's map: its hitboxes the inverse and their own
    /// clip as the outer clip, its accessibility records the bounding box.
    ///
    /// Only candidates at or above `floor` are reachable (`GX-U`): the share
    /// floor the effect's own element (the modifier chain carrying the effect
    /// layer, or the legacy element) entered at, so a candidate outside any
    /// element that is not a sharing wrapper — a `ZStack`, an overlay or
    /// background attachment, a stack, a grid, another chain's content — is
    /// not patched, whatever its rect.
    func shareWithEnclosingWrappers(at rect: Bounds<Pixels>, floor: Int) {
        guard let effect = prepaintEffects.last else { return }
        for k in shareCandidates.indices.reversed() {
            guard k >= floor else { break }
            let candidate = shareCandidates[k]
            guard candidate.rect == rect else { break }
            for entry in candidate.hitboxes {
                prepaintLog?.notePatch(hitbox: entry.index)
                var hitbox = hitboxes[entry.index]
                let outerClip = hitbox.transform?.outerClip ?? entry.clip
                hitbox.bounds = entry.raw
                hitbox.transform = HitboxTransform(inverse: effect.inverse, outerClip: outerClip)
                hitboxes[entry.index] = hitbox
            }
            for index in candidate.accessibility where index < axEmissions.count {
                prepaintLog?.notePatch(accessibility: index)
                var geometry = axEmissions[index].geometry
                // As `accessibilityGeometry` computes it inside an effect: the
                // bounding box of the pre-effect visible rect (the rect cut by
                // the clip in force at the wrapper's registration), cut by the
                // effect's outer clip (`GX-U` item 2).
                geometry.frame = effect.composed.boundingBox(of: candidate.rect)
                geometry.visibleFrame = Self.intersect(
                    effect.outerClip,
                    effect.composed.boundingBox(of: Self.intersect(candidate.clip, candidate.rect)))
                axEmissions[index].geometry = geometry
                axEmissions[index].local = AXLocalRects(
                    frame: candidate.rect, clipped: Self.intersect(candidate.clip, candidate.rect),
                    chain: currentEffectChain())
            }
        }
    }

    /// The ledger's accessibility records recomputed against the current effects (`AT-A`, `AT-G`): each record's pre-effect rects
    /// under the effect its own stack makes, the ambient effects as they are now followed by the recorded steps of the effects the
    /// occurrence opened (the arithmetic of `prepaintWithRenderEffect`, so bit-equal to a fresh prepaint), or the reason one cannot
    /// be (a record with no recorded rects).
    func translatedAccessibility(of ledger: PrepaintLedger) -> Result<AXTranslation, AXTranslationRefusal> {
        guard let ambient = prepaintEffects.last else { return .failure(.unrecorded) }
        let base = prepaintEffects.count
        var effects: [ObjectIdentifier: PrepaintEffect] = [:]
        func effect(for chain: AXEffectChain) -> PrepaintEffect? {
            if let known = effects[ObjectIdentifier(chain)] { return known }
            guard let current = Self.walkEffectSteps(from: ambient, chain: chain, base: base) else { return nil }
            effects[ObjectIdentifier(chain)] = current
            return current
        }
        var result = AXTranslation(emissions: ledger.axEmissions, nodes: ledger.axNodes)
        for index in result.emissions.indices {
            guard let local = result.emissions[index].local, let effect = effect(for: local.chain) else { return .failure(.unrecorded) }
            result.emissions[index].geometry.frame = effect.composed.boundingBox(of: local.frame)
            result.emissions[index].geometry.visibleFrame = Self.intersect(
                effect.outerClip, effect.composed.boundingBox(of: local.clipped))
        }
        guard ledger.axNodeLocals.count == ledger.axNodes.count else { return .failure(.unrecorded) }
        for index in result.nodes.indices {
            guard let local = ledger.axNodeLocals[index], let effect = effect(for: local.chain) else { return .failure(.unrecorded) }
            result.nodes[index].1.frame = effect.composed.boundingBox(of: local.frame)
        }
        return .success(result)
    }

    /// The effect a chain's steps beyond its first `base` make when they open under `ambient` (`AT-G`, `RL-I`): the arithmetic of
    /// `prepaintWithRenderEffect`, so bit-equal to a fresh prepaint. The one step walk the accessibility records and the hitboxes of
    /// a translated replay share. `nil` for a chain shorter than `base`.
    static func walkEffectSteps(from ambient: PrepaintEffect, chain: AXEffectChain, base: Int) -> PrepaintEffect? {
        guard chain.steps.count >= base else { return nil }
        var current = ambient
        for step in chain.steps[base...] {
            let outerClip = step.clipLocal.map { intersect(current.outerClip, current.composed.boundingBox(of: $0)) }
                ?? current.outerClip
            let composed = current.composed.concatenating(step.map)
            current = PrepaintEffect(composed: composed, inverse: composed.inverted, outerClip: outerClip,
                                     savedClipBase: 0, map: step.map, clipLocal: step.clipLocal)
        }
        return current
    }

    /// The render effects open in prepaint, innermost last (`GX-I`).
    var prepaintEffects: [PrepaintEffect] = []

    /// `prepaintEffects` as steps, built when a record needs it and dropped when the stack changes (`AT-G`).
    var axEffectChain: AXEffectChain?

    /// The effect chain each hitbox was registered under, by index into `hitboxes`, kept only while a prepaint log records and only
    /// for a hitbox under an effect (`RL-I`: a parallel table, so `Hitbox`'s layout is untouched).
    var hitboxChains: [Int: AXEffectChain] = [:]

    /// Proposal wrappers whose registrations an effect at their rect may still
    /// transform, innermost last (`GX-P` item 1), and the one collecting now.
    var shareCandidates: [ShareCandidate] = []
    var shareCollecting: [ShareCandidate] = []

    /// The lowest index of `shareCandidates` an effect may still patch
    /// (`GX-U`). Every element entry raises it to the stack's count for the
    /// element's prepaint (`enteringShareBarrier`); a sharing wrapper lowers it
    /// back to `shareFloorAtEntry` for its content.
    var shareFloor = 0

    /// `shareFloor` as it stood just before the element whose prepaint is
    /// running was entered — what a transparent element passes through.
    var shareFloorAtEntry = 0

    /// `body` — one element's prepaint — behind a share barrier (`GX-U`): no
    /// candidate open outside it is reachable unless the element passes the
    /// floor through (`passingShareFloorThrough`). Pure bookkeeping: two
    /// integers saved and restored, nothing registered.
    func enteringShareBarrier<R>(_ body: () -> R) -> R {
        let saved = shareFloor
        let savedAtEntry = shareFloorAtEntry
        shareFloorAtEntry = saved
        shareFloor = shareCandidates.count
        defer {
            shareFloor = saved
            shareFloorAtEntry = savedAtEntry
        }
        return body()
    }

    /// `body` with the floor the current element entered at (`GX-U`): what a
    /// sharing wrapper (`GX-P` item 1's list) does for its content, so a
    /// candidate outside it stays reachable through it.
    func passingShareFloorThrough<R>(_ body: () -> R) -> R {
        let saved = shareFloor
        shareFloor = shareFloorAtEntry
        defer { shareFloor = saved }
        return body()
    }

    /// How many clips are pushed — a transitioning group's entry depth, so a
    /// primitive can tell a clip set inside the group (which moves and scales
    /// with it) from the one in effect where the group starts (which stays).
    var clipDepth: Int { clipStack.count }

    /// One emitted primitive through every open transitioning group, innermost
    /// first: each captures it as it arrives (for a ghost), then applies its
    /// effect, and the result reaches the scene.
    func insertThroughScopes(_ primitive: CapturedPrimitive) {
        // Inside a text draw (`beginLeafGroup`), the glyphs wait for the
        // group's end, so a shadow scope sees the whole text as one leaf.
        if leafGroup != nil {
            leafGroup.required.append(primitive)
            return
        }
        if capturesAtCompositeTop([primitive]) { return }
        insertThroughScopes(leaf: [primitive])
    }

    /// One leaf — a primitive, or one text draw's glyphs — through every open
    /// paint scope, innermost first: each captures what arrives (for a ghost or
    /// a drag preview) and applies its map; a shadow scope puts the leaf's
    /// shadow before it, itself a leaf to every scope further out (`GX-J`;
    /// SH5, SH11). What survives reaches the scene in order.
    ///
    /// A composite scope (`PF-E`) collects what reaches it, with each
    /// primitive's emission clip depth, and stops it there; when it closes,
    /// `Frame.paintWithCompositingGroup` sends the collection through the scopes
    /// outside it as ONE leaf, passing those `depths` (one per primitive; `nil`
    /// means every primitive was emitted at the current depth).
    func insertThroughScopes(leaf originalLeaf: [CapturedPrimitive], depths: [Int]? = nil, emittedAt depth: Int? = nil, closing: Bool = false) {
        var leaf = originalLeaf
        // A shadow, blur or composite scope rasterizes its leaves on the CPU,
        // which cannot read a GPU backdrop: a backdrop leaf inside one is its
        // flat tint rect (`BB-H`, divergence 248; the surface-leaf precedent).
        if leaf.contains(where: { if case .backdrop = $0.kind { true } else { false } }),
           backdropDegrades {
            if depths == nil {
                // A glass blob is one flat rect per member (`LG-L`).
                leaf = leaf.flatMap { $0.degradingBackdrop() }
            } else {
                for i in leaf.indices { leaf[i].degradeBackdropToFlatTint() }
            }
        }
        processScopes([(leaf, depths)], from: paintScopes.count, depth: depth ?? clipStack.count, closing: closing)
    }

    /// `initial` leaves through the paint scopes below index `boundary` (innermost first), then
    /// into the scene: the loop of ``insertThroughScopes(leaf:depths:)``, split out so a retained
    /// subtree can note the leaves as they stand where its own scopes end (`SB-T`) and replay
    /// them from there. `depth` is the clip depth the leaves were emitted at. With no recorder
    /// open `retainLog` is `nil` and this is the old loop line for line. Each group carries its
    /// primitives' emission depths, `nil` for "all at `depth`" (no array on the ordinary path).
    func processScopes(_ initial: [([CapturedPrimitive], [Int]?)], from boundary: Int, depth: Int, closing: Bool = false) {
        var leaves = initial
        var pastBarrier = false
        var index = boundary
        while index > 0 {
            retainLog?.noteBoundary(index, leaves, depth)
            index -= 1
            let scope = paintScopes[index]
            // A default fade scope opened inside an occurrence cannot be replayed (`XF-H` item 7): its alpha is live.
            if retainLog != nil, scope.capturing || scope.kind == .barrier || scope.kind == .fade {
                retainLog?.taint("capturingScope", scopeIndex: index)
            }
            if scope.suspended { continue }   // a mixed unit's annotated member is not faded by the unit (`XF-H` item 4)
            switch scope.kind {
            case .barrier:
                pastBarrier = true
                continue
            case .effect where pastBarrier, .shadow where pastBarrier, .blur where pastBarrier,
                 .composite where pastBarrier:
                continue   // a `Deferred`'s content is not transformed, shadowed, blurred or composited (`GX-G`, `LK-K`, `PF-E`)
            case .composite:
                for (group, emitted) in leaves {
                    scope.captures.append(contentsOf: group)
                    scope.captureDepths.append(contentsOf: emitted ?? Array(repeating: depth, count: group.count))
                }
                return
            default:
                break
            }
            var next: [([CapturedPrimitive], [Int]?)] = []
            for (var group, var emitted) in leaves {
                for i in group.indices {
                    group[i].innerMask = group[i].maskDepth(emittedAt: emitted?[i] ?? depth) > scope.entryClipDepth
                    group[i].outerMaskInner = group[i].transform.map { $0.outerDepth > scope.entryClipDepth } ?? false
                    if !group[i].groups.isEmpty { Self.flagMarkMasks(&group[i], scope.entryClipDepth) }
                }
                if scope.capturing { scope.captures.append(contentsOf: group) }
                if let shadow = scope.shadow {
                    // The marks every primitive of the leaf shares are lifted (model F, `GF-A`): the shadow is cast by
                    // the unfaded leaf and joins the leaf's opacity group, with the same tokens.
                    var cast = group
                    let lifted = Self.liftSharedMarks(&cast)
                    var item = shadowItem(of: cast, shadow, entryDepth: scope.entryClipDepth)
                    item.groups = lifted
                    next.append(([item], nil))
                    next.append((group, emitted))
                    continue
                }
                if let blur = scope.blur {
                    // The blur replaces its leaf; a shared mark is lifted and fades the blurred image (`GF-A`).
                    var blurred = group
                    let lifted = Self.liftSharedMarks(&blurred)
                    var item = blurItem(of: blurred, blur, entryDepth: scope.entryClipDepth)
                    item.groups = lifted
                    next.append(([item], nil))
                    continue
                }
                if !scope.effect.isIdentity {
                    // A material or glass under a projective effect draws its flat tint (`PJ-G`, divergence 1067).
                    if !scope.effect.homography.isAffine {
                        if emitted == nil { group = group.flatMap { $0.degradingBackdrop() } }
                        else { for i in group.indices { group[i].degradeBackdropToFlatTint() } }
                    }
                    if let d = emitted {
                        var mapped: [CapturedPrimitive] = [], kept: [Int] = []
                        for i in group.indices {
                            guard let p = scope.effect.apply(to: group[i], flattens: scope.flattens, outer: scope.outer)
                            else { continue }
                            mapped.append(p)
                            kept.append(d[i])
                        }
                        group = mapped
                        emitted = kept
                    } else {
                        group = group.compactMap {
                            scope.effect.apply(to: $0, flattens: scope.flattens, outer: scope.outer)
                        }
                    }
                    if group.isEmpty { continue }
                }
                if scope.kind == .effect, scope.flattens, let entry = scope.outer {
                    for i in group.indices { group[i] = Self.cutToEntryClip(group[i], entry, in: scope) }
                }
                next.append((group, emitted))
            }
            leaves = next
        }
        retainLog?.noteBoundary(0, leaves, depth, closing: closing)
        stateTable.contentMemos.finalTap?.append(RetainLog.SceneOp(boundary: 0, leaves: leaves, depth: depth))
        // One group of leaves (the common case) goes straight in: no flattened copy.
        if leaves.count == 1 { insertLeaves(leaves[0].0) } else { insertLeaves(leaves.flatMap(\.0)) }
    }

    /// The largest side of an offscreen group's target, in device pixels (`GO-C`): the surface limit; a larger group is
    /// drawn per primitive.
    static let maxGroupTargetSide = 8192

    /// `primitives`, in order, into the scene (`GO-C`): **the one place leaves reach it from a paint path** (a new
    /// paint path that inserts leaves goes through here, not `insertIntoScene`). A primitive with no group is
    /// `insertIntoScene`'s. Each run of contiguous primitives whose outermost mark is one token drops that mark and
    /// then: draws inline at alpha 1, nothing at alpha 0, as one faded primitive when it is a single one with no deeper
    /// group, and otherwise renders into an offscreen group the scene holds as one quad.
    func insertLeaves(_ primitives: [CapturedPrimitive]) {
        var i = 0
        while i < primitives.count {
            guard let mark = primitives[i].groups.first else {
                insertIntoScene(primitives[i])
                i += 1
                continue
            }
            var j = i + 1
            while j < primitives.count, primitives[j].groups.first?.token === mark.token,
                  primitives[j].groups[0].alpha == mark.alpha { j += 1 }
            var children = Array(primitives[i..<j])
            for k in children.indices { children[k].groups.removeFirst() }
            i = j
            if mark.isMasked {
                insertMaskedGroup(children, mask: mark.mask, inkMask: mark.inkMask)
            } else if mark.alpha >= 1 {
                insertLeaves(children)
            } else if mark.alpha <= 0 {
                continue
            } else if children.count == 1, children[0].groups.isEmpty {
                groupsBaked += 1
                var only = children[0]
                only.multiplyAlpha(mark.alpha)
                insertIntoScene(only)
            } else {
                insertGroup(children, alpha: mark.alpha)
            }
        }
    }

    /// Inserts a finalized filtered group's quad into the frame's scene (`GF-B`).
    func insertGroupQuad(_ quad: MUIImage, group: Scene, layer: Int, transform: MUITransform?, filter: Scene.GroupFilter) {
        scene.insert(quad, group: group, layer: layer, transform: transform, filter: filter)
    }

    /// Inserts a finalized masked group's quad into the frame's scene (`CM-A`).
    func insertMaskedQuad(_ quad: MUIImage, group: Scene, mask: Scene, layer: Int) {
        scene.insert(quad, group: group, layer: layer, mask: mask)
    }

    /// `body`'s scene insertions collected into a fresh `Scene` instead of the frame's (`GF-B`); not finalized.
    func collectingIntoFreshScene(reserving primitives: [CapturedPrimitive] = [], _ body: () -> Void) -> Scene {
        var inner = Scene()
        // The group's rects and glyphs are known before they are inserted: one allocation each, not a doubling run (`G51`).
        if !primitives.isEmpty {
            var rects = 0, glyphs = 0
            // A `while`: a `for` over an array allocates once per element in a debug build (`CV-R`). A primitive in a deeper group
            // lands in that group's scene.
            var index = 0
            while index < primitives.count {
                if primitives[index].groups.isEmpty {
                    switch primitives[index].kind {
                    case .rect: rects += 1
                    case .glyph: glyphs += 1
                    default: break
                    }
                }
                index += 1
            }
            inner.reserveCapacity(rects: rects, glyphs: glyphs)
        }
        swap(&scene, &inner)
        body()
        swap(&scene, &inner)
        return inner
    }

    /// One offscreen group (`GO-C`): `children` rendered into a scene of their own, boxed, and that scene drawn back as
    /// one quad at `alpha`.
    private func insertGroup(_ children: [CapturedPrimitive], alpha: Float) {
        var inner = collectingIntoFreshScene(reserving: children) { insertLeaves(children) }
        guard let painted = inner.paintedBounds() else { return }
        let limitX = Float(contentSize.width.value * scaleFactor), limitY = Float(contentSize.height.value * scaleFactor)
        // One pixel of anti-aliasing around the painted box, floored and ceiled without libm, cut by the target.
        func floorInt(_ v: Float) -> Float { let t = Float(Int(v)); return t > v ? t - 1 : t }
        func ceilInt(_ v: Float) -> Float { let t = Float(Int(v)); return t < v ? t + 1 : t }
        let x0 = max(floorInt(painted.minX - 1), 0), y0 = max(floorInt(painted.minY - 1), 0)
        let x1 = min(ceilInt(painted.maxX + 1), ceilInt(limitX)), y1 = min(ceilInt(painted.maxY + 1), ceilInt(limitY))
        guard x1 > x0, y1 > y0 else { return }
        if x1 - x0 > Float(Self.maxGroupTargetSide) || y1 - y0 > Float(Self.maxGroupTargetSide) {
            // Too large for one target: drawn per primitive, faded by its colours, as before this existed.
            groupsFlattenedOversize += 1
            var flat = children
            for k in flat.indices { flat[k].bakeGroupAlpha(); flat[k].multiplyAlpha(alpha) }
            insertLeaves(flat)
            return
        }
        inner.finalize()
        let box = MUIBounds(origin: MUIPoint(x: x0, y: y0), size: MUISize(width: x1 - x0, height: y1 - y0))
        let quad = MUIImage(bounds: box, contentMask: box,
                            maskCornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0),
                            opacity: alpha, texture: 0, filter: ImageFilter.nearest.rawValue, order: 0)
        groupsComposited += 1
        scene.insert(quad, group: inner, layer: children.first?.layer ?? activeLayer)
    }

    /// `primitive` after a flattening effect mapped it (`GX-X`, the LF-a fix):
    /// a mask pushed inside the scope — its own (`innerMask`), or its
    /// transform's outer mask (`outerMaskInner`) — cut by `entry`, the clip in
    /// force at the scope's entry, in the space the scope maps into. Any other
    /// mask was read at or outside the entry and already is that clip.
    ///
    /// A mask pushed inside the scope that **crosses** the entry clip (both rounded, neither inside the other) is not cut
    /// to their square box: it stays as it is and the primitive joins the scope's crossing-mask group, whose mask is the
    /// entry clip, so the pair intersects exactly (`CM-B`, divergence 92 retired).
    private static func cutToEntryClip(_ primitive: CapturedPrimitive, _ entry: OuterMask,
                                       in scope: PaintScope) -> CapturedPrimitive {
        var crossed = false
        var p = cutContentToEntryClip(primitive, entry, crossed: &crossed)
        // The marks' masks go through the same cut; a crossing of theirs is the entry clip's too.
        for i in p.groups.indices where p.groups[i].isMasked {
            for m in p.groups[i].mask.indices {
                p.groups[i].mask[m] = cutContentToEntryClip(p.groups[i].mask[m], entry, crossed: &crossed)
            }
        }
        guard crossed else { return p }
        let none = MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0)
        // Not `unboundedMask`: a ±1e6 quad interpolates its pre-projection position with a float32 error of ~0.06 px on a
        // Vulkan or D3D12 rasterizer (Metal's interpolation hid it), so the mask's edge pixels differed from Metal's by up
        // to 20/255 (`CM-I`). The quad is the entry clip grown by its own size: the clip's coverage is the whole shape.
        let reach = max(Float(16), entry.bounds.size.width, entry.bounds.size.height)
        let outline = MUIBounds(origin: MUIPoint(x: entry.bounds.origin.x - reach, y: entry.bounds.origin.y - reach),
                                size: MUISize(width: entry.bounds.size.width + 2 * reach,
                                              height: entry.bounds.size.height + 2 * reach))
        let r = MUIRect(bounds: outline, contentMask: entry.bounds, maskCornerRadii: entry.radii,
                        background: MUIHsla(h: 0, s: 0, l: 1, a: 1), borderColor: MUIHsla(h: 0, s: 0, l: 0, a: 0),
                        cornerRadii: none, borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0), order: 0,
                        shape: PrimitiveShape.roundedRectangle.rawValue)
        let mask = CapturedPrimitive(kind: .rect(r), layer: p.layer, innerMask: false)
        p.groups.insert(GroupMark(token: scope.crossingMaskToken, alpha: 1, mask: [mask], maskDepth: scope.entryClipDepth),
                        at: 0)
        return p
    }

    private static func cutContentToEntryClip(_ primitive: CapturedPrimitive, _ entry: OuterMask,
                                              crossed: inout Bool) -> CapturedPrimitive {
        func cut(_ mask: MUIBounds, _ radii: MUICorners) -> (MUIBounds, MUICorners) {
            func bounds(_ b: MUIBounds) -> Bounds<Pixels> {
                Bounds(origin: Point(x: Pixels(b.origin.x), y: Pixels(b.origin.y)),
                       size: Size(width: Pixels(b.size.width), height: Pixels(b.size.height)))
            }
            func corners(_ c: MUICorners) -> Corners<Pixels> {
                Corners(topLeft: Pixels(c.topLeft), topRight: Pixels(c.topRight),
                        bottomRight: Pixels(c.bottomRight), bottomLeft: Pixels(c.bottomLeft))
            }
            if clipsCross(bounds(entry.bounds), radii: corners(entry.radii), bounds(mask), radii: corners(radii)) {
                crossed = true
                return (mask, radii)
            }
            let (b, r) = intersect(bounds(entry.bounds), radii: corners(entry.radii), bounds(mask), radii: corners(radii))
            return (MUIBounds(origin: MUIPoint(x: b.origin.x.value, y: b.origin.y.value),
                              size: MUISize(width: b.size.width.value, height: b.size.height.value)),
                    MUICorners(topLeft: r.topLeft.value, topRight: r.topRight.value,
                               bottomRight: r.bottomRight.value, bottomLeft: r.bottomLeft.value))
        }
        var p = primitive
        if var t = p.transform {
            guard p.outerMaskInner else { return p }
            (t.outerMask, t.outerMaskRadii) = cut(t.outerMask, t.outerMaskRadii)
            p.transform = t
            return p
        }
        guard p.innerMask else { return p }
        switch p.kind {
        case .rect(var r):
            (r.contentMask, r.maskCornerRadii) = cut(r.contentMask, r.maskCornerRadii)
            p.kind = .rect(r)
        case .glyph(var g):
            (g.contentMask, g.maskCornerRadii) = cut(g.contentMask, g.maskCornerRadii)
            p.kind = .glyph(g)
        case .image(var i, let texture):
            (i.contentMask, i.maskCornerRadii) = cut(i.contentMask, i.maskCornerRadii)
            p.kind = .image(i, texture: texture)
        case .surface(var q, let target):
            (q.contentMask, q.maskCornerRadii) = cut(q.contentMask, q.maskCornerRadii)
            p.kind = .surface(q, target: target)
        case .path(var path):
            (path.contentMask, path.maskCornerRadii) = cut(path.contentMask, path.maskCornerRadii)
            p.kind = .path(path)
        case .shadow(var shadow):
            (shadow.contentMask, shadow.maskCornerRadii) = cut(shadow.contentMask, shadow.maskCornerRadii)
            p.kind = .shadow(shadow)
        case .gradient(var gradient):
            (gradient.contentMask, gradient.maskCornerRadii) = cut(gradient.contentMask, gradient.maskCornerRadii)
            p.kind = .gradient(gradient)
        case .blur(var blur):
            (blur.contentMask, blur.maskCornerRadii) = cut(blur.contentMask, blur.maskCornerRadii)
            p.kind = .blur(blur)
        case .backdrop(var record):
            (record.contentMask, record.maskCornerRadii) = cut(record.contentMask, record.maskCornerRadii)
            p.kind = .backdrop(record)
        }
        return p
    }

    /// The shadow of `leaf` under a shadow scope (`GX-J`), in the space the
    /// leaf reached it in.
    private func shadowItem(of leaf: [CapturedPrimitive], _ shadow: PaintScope.Shadow,
                            entryDepth: Int) -> CapturedPrimitive {
        let paint = ShadowPaint(leaf: leaf, color: shadow.color, radius: shadow.radius, dx: shadow.dx,
                                dy: shadow.dy, local: .identity, contentMask: shadow.mask,
                                maskCornerRadii: shadow.radii, entryDepth: entryDepth)
        return CapturedPrimitive(kind: .shadow(paint), layer: leaf.first?.layer ?? activeLayer, innerMask: false)
    }

    /// Inserts a processed primitive, with its transform record when it has
    /// one (`GX-F`); `nil` writes index 0. A path or a shadow is rasterized
    /// here, in device pixels, into one untransformed image (`GX-B`, `GX-J`).
    func insertIntoScene(_ primitive: CapturedPrimitive) {
        // The belt (`GO-C`): a marked primitive that reaches here directly (a drag preview) draws faded by its colours.
        if !primitive.groups.isEmpty { return insertIntoScene(primitive.bakedGroupAlpha) }
        let transform = primitive.transform?.record
        switch primitive.kind {
        case .rect(let rect): scene.insert(rect, layer: primitive.layer, transform: transform)
        case .glyph(let glyph): scene.insert(rekeyedGlyph(glyph, transform: primitive.transform) ?? glyph, layer: primitive.layer, transform: transform)
        case .image(let image, let texture):
            scene.insert(image, texture: texture, layer: primitive.layer, transform: transform)
        case .surface(let quad, let target):
            scene.insert(quad, surface: target, layer: primitive.layer, transform: transform)
        case .path(let paint):
            guard let (quad, texture) = pathImage(paint, transform: primitive.transform) else { return }
            insertRaster(quad, texture: texture, primitive)
        case .shadow(let paint):
            if Self.needsGPU(paint.leaf) { return insertFilteredGroup(shadow: paint, blur: nil, primitive) }
            guard let (quad, texture) = shadowImage(paint, transform: primitive.transform) else { return }
            insertRaster(quad, texture: texture, primitive)
        case .gradient(let paint):
            guard let (quad, texture) = gradientImage(paint, transform: primitive.transform) else { return }
            insertRaster(quad, texture: texture, primitive)
        case .blur(let paint):
            if Self.needsGPU(paint.leaf) { return insertFilteredGroup(shadow: nil, blur: paint, primitive) }
            guard let (quad, texture) = blurImage(paint, transform: primitive.transform) else { return }
            insertRaster(quad, texture: texture, primitive)
        case .backdrop(let record):
            scene.insert(record, layer: primitive.layer, transform: transform)
        }
    }

    /// A CPU raster's image: under an affine map it was rasterized in final device pixels and is drawn plain; under a
    /// projective one it was rasterized in its creation space and is drawn with the projective record, filtered
    /// linearly, so an animating flip does no CPU raster after its first frame (`PJ-G`, divergence 1065).
    func insertRaster(_ quad: MUIImage, texture: ImageTexture, _ primitive: CapturedPrimitive) {
        guard let t = primitive.transform, !t.homography.isAffine else {
            scene.insert(quad, texture: texture, layer: primitive.layer)
            return
        }
        var projected = quad
        projected.filter = ImageFilter.linear.rawValue
        scene.insert(projected, texture: texture, layer: primitive.layer, transform: t.record)
    }

    /// Whether a backdrop leaf emitted now would reach a shadow, blur or
    /// composite scope (outside the nearest `Deferred` barrier, which stops
    /// them): it then draws its flat tint (`BB-H`).
    private var backdropDegrades: Bool {
        for scope in paintScopes.reversed() {
            switch scope.kind {
            case .barrier: return false
            case .shadow, .blur: return true
            case .composite where scope.leafEffect: return true
            default: continue
            }
        }
        return false
    }

    /// The glyphs of the text draw in progress, while a paint scope is open —
    /// `nil` otherwise (`GX-J`: a text draw is one leaf, SH4/SH5e).
    var leafGroup: [CapturedPrimitive]?

    /// Opens a text draw's leaf group; nothing when no paint scope is open
    /// (the emitters then insert directly, as they always did).
    /// `count` is how many primitives the draw will emit when it knows: the group then holds exactly that and is never
    /// regrown by appending, and a record that keeps the leaf keeps no spare capacity (`G51`).
    func beginLeafGroup(reserving count: Int = 0) {
        guard !paintScopes.isEmpty else { leafGroup = nil; return }
        var group: [CapturedPrimitive] = []
        if count > 0 { group.reserveCapacity(count) }
        leafGroup = group
    }

    /// Sends the group's glyphs through the scopes as one leaf.
    func endLeafGroup() {
        guard let group = leafGroup else { return }
        leafGroup = nil
        if !group.isEmpty, !capturesAtCompositeTop(group) { insertThroughScopes(leaf: group) }
    }

    /// Hands `leaf` to the innermost paint scope when it is a composite one and nothing watches the walk (no recorder, the scope
    /// not suspended, no backdrop among the leaf): the walk would append the primitives and their depth to the scope's captures
    /// and stop there, with an array made for each leaf (`CM-K`). `false` leaves the leaf for ``insertThroughScopes(leaf:depths:emittedAt:closing:)``.
    private func capturesAtCompositeTop(_ leaf: [CapturedPrimitive]) -> Bool {
        guard retainLog == nil, let top = paintScopes.last, top.kind == .composite, !top.suspended else { return false }
        var index = leaf.startIndex
        while index != leaf.endIndex {
            if case .backdrop = leaf[index].kind { return false }
            index = leaf.index(after: index)
        }
        let depth = clipStack.count
        index = leaf.startIndex
        while index != leaf.endIndex {
            top.captures.append(leaf[index])
            top.captureDepths.append(depth)
            index = leaf.index(after: index)
        }
        return true
    }

    /// Emits a path (`GX-B`): `path`'s points (window points, before the scroll
    /// translation) filled or stroked in `color`, under the active offset,
    /// clip, opacity and layer, as `fill` places a rect. It stays a vector
    /// through the paint scopes and is rasterized in the scene's device pixels
    /// at `insertIntoScene`.
    func drawPath(_ path: Path, mode: PathPaint.Mode, color: Hsla) {
        guard !path.isEmpty, color.a > 0 else { return }
        let s = Double(scaleFactor)
        let local = Affine2D(a: s, d: s, tx: Double(activeOffset.x.value) * s, ty: Double(activeOffset.y.value) * s)
        let paint = PathPaint(geometry: path.storage, mode: mode, local: local,
                              color: Hsla(h: color.h, s: color.s, l: color.l, a: color.a * activeOpacity),
                              contentMask: MUIBounds(activeClip.scaled(by: scaleFactor)),
                              maskCornerRadii: MUICorners(activeClipRadii.scaled(by: scaleFactor)))
        let primitive = CapturedPrimitive(kind: .path(paint), layer: activeLayer, innerMask: false)
        if paintScopes.isEmpty {
            retainLog?.noteDirect(primitive, depth: clipDepth)
            insertIntoScene(primitive)
        } else {
            insertThroughScopes(primitive)
        }
    }

    /// Paint inside a shadow scope (`GX-J`): every leaf emitted in `body` gets
    /// its own shadow just before it. `radius`, `x` and `y` in points; the clip
    /// in force cuts the shadow, clips pushed inside shape the silhouette.
    func paintWithShadow(color: Hsla, radius: Pixels, x: Pixels, y: Pixels, _ body: () -> Void) {
        let s = Double(scaleFactor)
        let shadow = PaintScope.Shadow(color: color, radius: max(0, Double(radius.value)) * s,
                                       dx: Double(x.value) * s, dy: Double(y.value) * s,
                                       mask: MUIBounds(activeClip.scaled(by: scaleFactor)),
                                       radii: MUICorners(activeClipRadii.scaled(by: scaleFactor)))
        paintScopes.append(PaintScope(kind: .shadow, effect: .identity, entryClipDepth: clipDepth, shadow: shadow))
        body()
        paintScopes.removeLast()
    }

    func finalizedScene() -> Scene {
        var finalized = scene
        finalized.finalize()
        return finalized
    }

    // MARK: - Driving the three phases

    /// Walks `element` through layout, prepaint and paint, running the flex
    /// engine in between.
    ///
    /// Builds the root's `GlobalElementID` from the element's own `elementID`
    /// and hands it down, then **sweeps after the frame** (§4.3).
    ///
    /// Only the root's path is built here. Every deeper path comes from a
    /// container calling `GlobalElementID.child(of:at:name:)` through
    /// `ElementGroup`'s conformances, so a deep tree is identified all the way
    /// down **whether or not any container on the path is named** — an unnamed
    /// one contributes its own positional component instead of stopping the
    /// path. See `ElementGroup.swift` for the cursor that supplies the index.
    func render<E: Element>(_ element: inout E) {
        // A build reads each phase's own bind, never a dispatching owner's
        // occurrence (ID-O item 2, `StateDispatch.outsideDispatch`).
        StateDispatch.outsideDispatch { renderOutsideDispatch(&element) }
    }

    private func renderOutsideDispatch<E: Element>(_ element: inout E) {
        isRendering = true
        glassGroups.removeAll(); glassTags.removeAll(); glassContainerPaintDepth = 0   // Liquid Glass scratch (`LG-I`)
        beginScrollRequests()  // `DD-G` item 3: before layout, where `ForEach` and `List` note keys
        // The root is the only id with no parent, and the only one this file
        // builds. `at: 0` is not inert: an unnamed root element takes
        // `.positional(0)`, which is what gives a `Row { … }` rendered straight
        // into a frame an identity for its children to hang from. A named root
        // takes `.named` instead — the constructor decides, here as everywhere.
        let rootID = GlobalElementID.child(of: nil, at: 0, name: element.elementID)
        stateTable.noteNamed(rootID, at: 0)  // `ID-R`: a renamed root departs its old name

        // `Frame.render` calls the root's `requestLayout` directly rather than
        // through `ElementGroup`'s default `requestGroupLayout` — that method
        // never runs for the root at all — so this is a second, independent
        // seeding site. A root element with `@State` would otherwise never be
        // bound to a table or an id.
        StateBinder.bind(element, in: self, id: rootID)

        // Unlike the atlas's bracket below, this one wraps layout as well as
        // paint: a `Text`'s measurement shapes during layout
        // and `Text.paint` shapes again at the box's final rounded width, and
        // `ShapingCache.endFrame()`'s sweep must see both touches as this
        // frame's before it can tell them from stale ones. See
        // `ShapingCache.beginFrame()`'s own doc comment.
        textSystem.beginFrame()
        animationStore.beginFrame()
        animationStore.rasters.beginFrame()

        var layoutPass = LayoutPass(frame: self)
        // Everything after the root's layout is in `renderAfterRootLayout` (`HP-O`): this frame is live under the whole tree's
        // layout recursion, and a debug build gives each of the phases' locals below a slot of it.
        let rooted = element.requestLayout(rootID, pass: &layoutPass)
        renderAfterRootLayout(&element, rootID: rootID, laidOut: rooted, layoutPass: &layoutPass)
    }

    @inline(never)
    private func renderAfterRootLayout<E: Element>(_ element: inout E, rootID: GlobalElementID,
                                                   laidOut: (LayoutNodeID, E.LayoutState),
                                                   layoutPass: inout LayoutPass) {
        let (root, layoutState) = laidOut
        var state = layoutState
        reportUnconsumedLoweredItems(root: root)
        // The drawn toolbar strip (`MD-K`): requested after the root, whose
        // layout collected the toolbar; `nil` — no node — without one.
        var strip = requestToolbarStrip(pass: &layoutPass)
        if let strip { reportUnconsumedLoweredItems(root: strip.node) }
        drewToolbarStrip = strip != nil
        // The drawn menu bar (`SG-A` items 5–6): after the strip; `nil` — no
        // node — without one.
        var bar = requestMenuBarStrip(pass: &layoutPass)
        if let bar { reportUnconsumedLoweredItems(root: bar.node) }
        drewMenuBar = bar != nil
        // The drawn window buttons (`CW-C`): last, so they prepaint after the root, the strip and the bar
        // (the last Tab stops, `CW-M` 4); `nil` — no node — without them.
        var controls = requestWindowControls(pass: &layoutPass)
        if let controls { reportUnconsumedLoweredItems(root: controls.node) }
        drewWindowControls = controls != nil

        computeRootLayout(root: root, toolbarStrip: strip?.node, menuBar: bar?.node, windowControls: controls?.node)
        applyFitChoices()  // `VF-C`, `VF-D`: elide the unchosen `ViewThatFits` candidates, retract their build-time notes
        animationStore.transitions.afterLayout(self)  // plan task 13's transition seam (AN-AE)
        animationStore.matched.afterLayout(self, transitions: animationStore.transitions)  // MG-A
        let rootBounds = bounds(of: root)
        recordElementBounds(rootID, rootBounds)
        let stripBounds = strip.map { bounds(of: $0.node) }
        if let stripBounds { recordElementBounds(ToolbarStrip.rootID, stripBounds) }
        let barBounds = bar.map { bounds(of: $0.node) }
        if let barBounds { recordElementBounds(MenuBarStrip.rootID, barBounds) }
        let controlsBounds = controls.map { bounds(of: $0.node) }
        if let controlsBounds { recordElementBounds(WindowControlsStrip.rootID, controlsBounds) }

        timing?.stampLayoutEnd()   // `FP-B`
        var prepaintPass = PrepaintPass(frame: self)
        // The root's `prepaint` is called here, not through `prepaintGroup`, so
        // `Element.prepaintGroup`'s `display: none` check cannot reach it: a
        // hidden root still prepaints (`hidden()` filters layout only), and
        // without this every record inside it would publish (ruling AB-AD,
        // `aHiddenRootPublishesNothing`). Accessibility only, as there.
        //
        // Since stage 6b (`LR-DH`) the check reads `isHidden` — a lowered hidden
        // root is native and carries no style — and a root in `hiddenNodes` also
        // prepaints under the pointer-disable scope and skips its paint below, the
        // two gates `Element`'s group defaults apply to every other element.
        var prepaintState = disablingHitTestingIfHidden(root) {
            collectsAccessibility && isHidden(root)
                ? withAccessibilitySuppressed(except: nil) {
                    element.prepaint(rootID, bounds: rootBounds, layout: &state, pass: &prepaintPass)
                }
                : element.prepaint(rootID, bounds: rootBounds, layout: &state, pass: &prepaintPass)
        }
        // The strip after the root (`MD-K` item 4): its hitboxes rank above
        // the root's on the base layer (presentation roots are hoisted above
        // both), its focus stops follow the root's, its records come after.
        if let stripBounds {
            strip?.element.prepaint(ToolbarStrip.rootID, bounds: stripBounds, pass: &prepaintPass)
        }
        // The bar after the strip (`SG-A` item 6, spec §3.4 item 3): its
        // hitboxes rank above both, below the hoisted presentation roots.
        if let barBounds {
            bar?.element.prepaint(MenuBarStrip.rootID, bounds: barBounds, pass: &prepaintPass)
        }
        // The window buttons after the bar (`CW-M` 4): their hitboxes rank above the root's, their focus
        // stops follow every other, below the hoisted presentation roots.
        if let controlsBounds {
            controls?.element.prepaint(WindowControlsStrip.rootID, bounds: controlsBounds, pass: &prepaintPass)
        }

        // Hover resolves HERE — after `prepaint` has returned, so every
        // hitbox the frame will ever have is already registered, and before
        // `paint` runs, so `PaintPass.isHovered(_:)` has no one-frame lag
        // (design spec §3.3). See `resolveHover(at:)`'s own doc for why this
        // must not move to either side of this call.
        resolveHover(at: mousePosition)

        // Focus resolves HERE too, and for the same reason one phase later
        // would be wrong: `paint` must not draw a focus ring for an element
        // this frame has already decided is not focused. See `resolveFocus()`.
        resolveFocus()

        // A removal ghost's container (`XF-F`): resolved once, here, after every element has been prepainted (the ids
        // it walks to were noted by `recordElementBounds`) and before any paint reaches a container's hook.
        if pendingGhostAnchors {
            animationStore.transitions.resolveAnchors(seen: ghostAnchorSeen)
            pendingGhostAnchors = false
            ghostAnchorSeen.removeAll()
        }
        hasGhostAnchors = animationStore.transitions.hasAnchoredGhosts

        // The atlas's frame brackets go around the paint phase and nothing
        // else, because scene construction is the whole of what they protect:
        // `GlyphAtlas.reclaim` traps while a frame is being built, so
        // that a glyph this scene still holds an `AtlasSlot` for cannot be
        // moved underneath it (spec §3.5, `GL-A`). They also stamp every slot handed
        // out here with this frame's generation, which is what the reclaim policy reads.
        //
        // **Not a `defer`, and the reason is a mechanism rather than taste.**
        // The only way `paint` fails to reach `endFrame` is a Swift trap, and a
        // trap aborts the process — there is no later frame to be left with
        // `isBuildingFrame` still true. A `defer` here would be insurance
        // against a case that cannot occur, and would additionally hold the
        // bracket open across `stateTable.sweep()` below, which is not scene
        // construction.
        timing?.stampPrepaintEnd()   // `FP-B`
        glyphAtlas.beginFrame()
        var paintPass = PaintPass(frame: self)
        if let fill = windowBackdropFallback {   // `WB-C`: the platform shows no backdrop; the window's whole content is filled first
            self.fill(Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: contentSize), color: resolve(fill))
        }
        if !hiddenNodes.contains(root) {
            // The root is its own container for a ghost that sits directly in it (`XF-F`): a styled root draws it
            // inside its decoration, as every `StyledElement` does.
            if hasGhostAnchors, !(element is any StyledElement) { paintAnchoredGhosts(at: rootID) }
            element.paint(rootID, bounds: rootBounds,
                          layout: &state, prepaint: &prepaintState, pass: &paintPass)
        }
        let memos = stateTable.contentMemos
        if retainedVerifiesFromEnvironment, redoEntries.isEmpty, memos.retained.prepaintHits > 0, !memos.redoInProgress {
            verifySnapshot = captureRetainedVerifySnapshot()
            verifyAbandoned = true
        } else if retainedVerifiesFromEnvironment, memos.redoInProgress {
            verifySnapshot = captureRetainedVerifySnapshot()
        }
        if redoEntries.isEmpty, !memos.redoScopes.isEmpty, let entry = memos.testingEscalationEntry { redoEntries = [entry] }
        if !redoEntries.isEmpty || verifyAbandoned {
            // A replayed prepaint met a paint-time ambient that differed (`RK-C`): this frame is abandoned
            // before anything after the root's paint runs (`RK-M`), and the window builds it again. Verify mode
            // abandons a frame that replayed a prepaint the same way, to compare it with the rebuild (`RK-N`).
            glyphAtlas.endFrame()
            textSystem.abandonFrame()   // `GL-K`: the redo is the frame's one aging step
            stateTable.contentMemos.pendingGrafts = []   // the frame is built again (`RK-AG`)
            isRendering = false
            return
        }
        animationStore.transitions.paintGhosts(&paintPass)
        if let stripBounds {   // above the root's content and its ghosts, below presentations (`MD-K` item 4)
            strip?.element.paint(ToolbarStrip.rootID, bounds: stripBounds, pass: &paintPass)
        }
        if let barBounds {   // above the strip, below presentations, the preview, the menu and the tooltip
            bar?.element.paint(MenuBarStrip.rootID, bounds: barBounds, pass: &paintPass)
        }
        if let controlsBounds {   // above the bar, below presentations, the preview, the menu and the tooltip
            controls?.element.paint(WindowControlsStrip.rootID, bounds: controlsBounds, pass: &paintPass)
        }
        paintDragPreview()  // drag and drop's preview, above everything (DN-J)
        paintMenuPanel()  // an open in-window menu, above the preview (MN-F item 2)
        paintTooltip()  // a tooltip, above everything (MN-P item 2)
        paintAlertPanel()  // the drawn alert, above the menu and the tooltip (SV-J item 2)
        timing?.stampPaintEnd()   // `FP-B`
        glyphAtlas.endFrame()
        textSystem.endFrame()
        applyScrollResolutions()
        animationStore.transitions.endFrame(scene: scene)
        animationStore.splices.endFrame(scene: scene, timestamp: timestamp)   // outline lane 7, `OG-P`
        animationStore.matched.endFrame()
        animationStore.endFrame()  // drops every entry this frame did not touch (AN-AB)
        animationStore.rasters.endFrame()  // drops every raster this frame did not draw (GX-K)
        animationStore.layoutMemo.endFrame()  // drops every layout answer unused for two frames (IV-E)
        surfaceRegistry.endFrame()  // drops every surface this frame did not paint (MV-E)

        // After the frame, not before — but **not for the reason it is tempting
        // to write down.** Sweeping first does *not* discard everything the
        // previous frame established: `marked` is cleared only inside `sweep()`,
        // so a sweep at frame start still sees the previous frame's marks. The
        // real cost of that ordering is a **one-frame LIVENESS lag** — an
        // element that stops being produced reports `isLive == true` for one
        // extra frame. (Before the tombstones milestone this was a one-frame
        // *eviction* lag — the entry's whole value stayed an extra frame — but
        // `sweep()` no longer evicts anything, so the wrong ordering now only
        // delays the `isLive` flag, not the value.) Witnessed by
        // `anElementThatStopsBeingProducedLosesLivenessButKeepsItsValue`
        // (`StateTableTests.swift`, formerly `…IsSweptByTheNextFrame`), which
        // is this ordering's own dedicated pin, through its `isLive`
        // assertions — `peek`/`count` no longer discriminate the mutation at
        // all, because nothing `sweep()` does is deletion any more.
        //
        // **Not the only test that reddens, and this was measured rather than
        // assumed after a review caught the stale claim.** Moving this call
        // to right after `StateBinder.bind` above reddens 3, not 1:
        // the pin above, plus `flippingAnEitherBranchResetsTheBranchesState`
        // and `anElementAfterAVanishingIfAdoptsTheVanishedElementsState` (renamed
        // `anElementAfterAVanishingIfKeepsItsOwnState` by plan task 8, whose
        // `ID-C` deletes the entries these `isLive` lines read — re-measure
        // before relying on this count)
        // (`IdentityTests.swift`). Both are two-frame `IdentityTests` cases
        // whose tombstones-milestone inversion added an `isLive` assertion on
        // an abandoned branch's entry — the same one-frame liveness lag this
        // ordering pin exists for, reached incidentally rather than by design.
        // They are not a second ordering guard: nothing about their own
        // purpose (branch state resets rather than carries; a vacated slot is
        // not "reserved") depends on sweep ordering, and a future edit should
        // not preserve their `isLive` lines *for* this reason.
        // The sweep keeps what it resets only when the last build held an
        // `onDisappear` that may read it (ruling `LC-I` item 1).
        stateTable.retainsDepartedValues = animationStore.lifecycle.hasDisappearActions
        flushPendingGrafts()   // `RK-AG`: after paint, which decides whether a record can be grafted from
        stateTable.sweep()
        // **Focus leaves with its identity** (plan task 12 part 1, ruling
        // `IX-I`; probe arms F1, F2): when this frame's sweep reset the focused
        // element's `$focus` slot — an `if` removed it, a `.id` departed, a loop
        // dropped it — focus clears in THIS frame, so `Window`'s read-back never
        // hands the next input event a dead id and the next frame's
        // `resolveFocus` finds nothing to retain. Not a reap (`resetFocusSlots`'s
        // own doc): a `List` row out of its window keeps `TB-J`'s retention.
        if let focused = focusedElement,
           stateTable.resetFocusSlots.contains(Self.focusRetentionSlot(for: focused)) {
            dropFocus()   // `KF-AM`: restores to a scope's record when the scope itself was not produced
        }
        // The lifecycle's build closes AFTER the sweep (ruling `LC-E` item 1):
        // its disappearances read the values the sweep reset (`LC-I`), and its
        // parked ones the ghosts `paintGhosts` left alive (`LC-H`). Nothing
        // runs here — the window runs the events after the build.
        animationStore.lifecycle.endFrame(liveGhosts: animationStore.transitions.liveGhosts,
                                          departed: stateTable.takeDepartedState())
        isRendering = false
    }
}

extension Size where Unit == Pixels {
    func scaled(by factor: Float) -> Size<ScaledPixels> {
        Size<ScaledPixels>(width: width.scaled(by: factor), height: height.scaled(by: factor))
    }
}

extension Corners where Unit == Pixels {
    func scaled(by factor: Float) -> Corners<ScaledPixels> {
        Corners<ScaledPixels>(
            topLeft: topLeft.scaled(by: factor), topRight: topRight.scaled(by: factor),
            bottomRight: bottomRight.scaled(by: factor), bottomLeft: bottomLeft.scaled(by: factor))
    }
}

extension Bounds where Unit == Pixels {
    /// Logical points to the render target's space. Every component is scaled,
    /// including the origin — scaling the size alone leaves everything but the
    /// top-left element in the wrong place on a Retina display.
    func scaled(by factor: Float) -> Bounds<ScaledPixels> {
        Bounds<ScaledPixels>(
            origin: Point(x: origin.x.scaled(by: factor), y: origin.y.scaled(by: factor)),
            size: size.scaled(by: factor))
    }
}

// MARK: - Prepaint replay support (C14b-2, `RK-C`, `RK-E`)

/// The prepaint-visible context an occurrence's registrations depend on beyond the clip, offset, layer, scale and
/// environment the paint key already holds (`RK-E`): the open render effects, the pointer and keyboard gates, the
/// share stack, the accessibility gates, the portal ordinal and the innermost scroller. Part of `PrepaintKey`.
struct PrepaintExtras: Equatable {
    /// One vector per open render effect, innermost last, in a fixed layout: the composed map's six numbers
    /// (`a b c d tx ty`), 1 or 0 for an inverse, the inverse's six, the outer clip's four, the saved clip base.
    var effects: [[Double]]
    var hitTestingDisabled: Int
    var keyboardHidden: Int
    var share: [Int]
    var collectsAccessibility: Bool
    var suppression: [GlobalElementID?]
    var portal: Int
    var scrollerID: GlobalElementID?
    var scroller: [Double]
    var hiddenNodes: Int
}

/// Why `Frame.translatedAccessibility(of:)` refuses (`AT-B`).
enum AXTranslationRefusal: Error {
    case unrecorded
    var reason: String { "accessibilityUnrecorded" }
}

extension PrepaintExtras {
    // Indices into an `effects` vector.
    static let effectA = 0, effectB = 1, effectC = 2, effectD = 3, effectTx = 4, effectTy = 5
    static let effectHasInverse = 6, inverseTx = 11, inverseTy = 12, effectOuterClip = 13
    /// The saved clip base, and (`RZ-B`) whether the effect's own map flattens at paint.
    static let effectClipBase = 17, effectFlattens = 18
    /// The composed map's bottom row, then the inverse's (`PJ-K`): `(0, 0, 1)` for an affine map.
    static let composedBottom = 19, inverseBottom = 22

    /// Whether an `effects` vector holds a projective map (`PJ-K`).
    static func isProjective(_ v: [Double]) -> Bool {
        v.count > inverseBottom + 2 && (v[composedBottom] != 0 || v[composedBottom + 1] != 0 || v[composedBottom + 2] != 1)
    }

    /// The translation in points that turns `old`'s effects into these (`RK-G`, `RK-S`), or `nil` when the two differ in
    /// anything else. Only the innermost effect's composed map reaches a hitbox, so every effect's composed
    /// translation must have moved by that amount or not at all (an outer effect that did not move, an inner one
    /// that did, is a node moved inside a still canvas); linear parts, outer clips and clip bases are equal.
    func translation(from old: PrepaintExtras) -> (dx: Double, dy: Double)? {
        guard effects.count == old.effects.count, let last = effects.last, let lastOld = old.effects.last else { return nil }
        var rest = self, oldRest = old
        rest.effects = []; oldRest.effects = []
        guard rest == oldRest else { return nil }
        let dx = last[Self.effectTx] - lastOld[Self.effectTx], dy = last[Self.effectTy] - lastOld[Self.effectTy]
        guard dx != 0 || dy != 0 else { return nil }
        for (new, was) in zip(effects, old.effects) {
            guard new.count == was.count else { return nil }
            let ex = new[Self.effectTx] - was[Self.effectTx], ey = new[Self.effectTy] - was[Self.effectTy]
            guard (ex == 0 && ey == 0) || (ex == dx && ey == dy) else { return nil }
            // A pan composed onto a projective map is not a translation of its hitboxes (`PJ-K`).
            guard ex == 0 && ey == 0 || !Self.isProjective(new) else { return nil }
            var a = new, b = was
            for index in [Self.effectTx, Self.effectTy, Self.inverseTx, Self.inverseTy] { a[index] = 0; b[index] = 0 }
            guard a == b else { return nil }
            // The inverse moved by the opposite amount when the composed map did: true only of an identity linear part
            // (under a scale it moves by `-L⁻¹ Δ`), where a hitbox's inverse is recomputed from the current effect instead
            // (`AT-F`, `translatedHitboxes`).
            let identityLinear = new[Self.effectA] == 1 && new[Self.effectA + 1] == 0 && new[Self.effectA + 2] == 0
                && new[Self.effectA + 3] == 1
            if new[Self.effectHasInverse] == 1, identityLinear {
                guard new[Self.inverseTx] - was[Self.inverseTx] == -ex, new[Self.inverseTy] - was[Self.inverseTy] == -ey
                else { return nil }
            }
        }
        return (dx, dy)
    }
}

/// How the render effects around an occurrence changed between a ledger and now (`RZ-B`).
enum EffectChange: Equatable {
    /// A pure pan: every effect's composed translation moved by the same amount or not at all (`RK-G`, `RK-S`).
    case translation(dx: Double, dy: Double)
    /// The affine numbers of one or more effects changed (a zoom, a rotation, or both): hitboxes, accessibility records and
    /// geometry notes are re-derived from the current effect, never moved by a delta (`RZ-A`, `RZ-D`).
    case affine
    /// A change a re-entry of the live scopes cannot reproduce, named (`effectScopeChanged`, `effectCountChanged`,
    /// `effectFlatteningChanged`, `effectInverseChanged`, `effectClipChanged`).
    case refused(String)
}

extension PrepaintExtras {
    /// Whether two effect vectors differ in the outer clip's four numbers (`FS-AB`). A loop over the words: no array.
    static func outerClipDiffers(_ a: [Double], _ b: [Double]) -> Bool {
        var index = effectOuterClip
        while index < effectOuterClip + 4 {
            if a[index] != b[index] { return true }
            index += 1
        }
        return false
    }

    /// Whether any effect's outer clip differs from `old`'s, the effects being the same in number (`FS-AB`).
    func outerClipDiffers(from old: PrepaintExtras) -> Bool {
        guard effects.count == old.effects.count else { return false }
        for (new, was) in zip(effects, old.effects) where new.count > Self.effectOuterClip + 3 && was.count > Self.effectOuterClip + 3 {
            if Self.outerClipDiffers(new, was) { return true }
        }
        return false
    }

    /// What changed from `old`'s effects to these (`RZ-B`): the translation arm exactly as `translation(from:)` answers it, else an
    /// affine change when everything but the six affine numbers (and the inverse's six) of each effect is equal, else a named
    /// refusal. The paint-visible class of each effect (`flattens`) must be equal, so a prepaint replay never outlives its paint's.
    func change(from old: PrepaintExtras, allowingClip: Bool = false) -> EffectChange {
        if let delta = translation(from: old) { return .translation(dx: delta.dx, dy: delta.dy) }
        guard effects.count == old.effects.count else { return .refused("effectCountChanged") }
        var rest = self, oldRest = old
        rest.effects = []; oldRest.effects = []
        // Something other than the effects differs (a scroller, a gate, the share stack): not an effect change at all.
        guard rest == oldRest else { return .refused("prepaintContextChanged") }
        guard !effects.isEmpty else { return .refused("effectScopeChanged") }
        var changed = false
        for (new, was) in zip(effects, old.effects) {
            guard new.count == was.count, new.count > Self.effectFlattens else { return .refused("effectScopeChanged") }
            // Any change in a projective effect refuses by name, ahead of the clip and flattening words (`PJ-K`).
            if new != was, Self.isProjective(new) || Self.isProjective(was) { return .refused("effectProjective") }
            if new[Self.effectFlattens] != was[Self.effectFlattens] { return .refused("effectFlatteningChanged") }
            if new[Self.effectHasInverse] != was[Self.effectHasInverse] { return .refused("effectInverseChanged") }
            // The outer clip's four numbers may differ (`FS-AB`: the occurrence's records are re-derived against the clip now in force); the saved clip
            // base, the third change a re-entry cannot reproduce, may not.
            if new[Self.effectClipBase] != was[Self.effectClipBase] || (!allowingClip && Self.outerClipDiffers(new, was)) {
                return .refused("effectClipChanged")
            }
            if new != was { changed = true }
        }
        return changed ? .affine : .refused("effectScopeChanged")
    }
}

/// Counts of the channels a prepaint can write that a record does not replay (`RK-E`): any that moves between a
/// recorder's open and close makes its occurrence ineligible for prepaint replay, by the channel's name.
struct PrepaintAudit: Equatable {
    var timeVarying = 0, popovers = 0, spaces = 0, scrollResolutions = 0, scrollAdjustments = 0
    var unresolvedRequests = 0, accessibilityRetry = 0, portals = 0, namedSnapshots = 0, surfaces = 0
    var hitboxNamedSpaces = 0
    /// Scroll targets noted by prepaint (`SP-B`): a retained window holding a `ForEach` under a position
    /// scroller's `scrollTargetLayout()` would not note them when replayed.
    var scrollTargets = 0

    /// The first channel that moved from `self` to `other`, or `nil`.
    func movedChannel(to other: PrepaintAudit) -> String? {
        if timeVarying != other.timeVarying { return "timeVarying" }
        if popovers != other.popovers { return "popover" }
        // Presentation anchors are no longer an audited channel: a ledger replays them (`RW-K`).
        if spaces != other.spaces { return "presentationSpace" }
        if scrollResolutions != other.scrollResolutions || scrollAdjustments != other.scrollAdjustments
            || unresolvedRequests != other.unresolvedRequests { return "scrollRequest" }
        if accessibilityRetry != other.accessibilityRetry { return "accessibilityRetry" }
        if portals != other.portals { return "portal" }
        if namedSnapshots != other.namedSnapshots || hitboxNamedSpaces != other.hitboxNamedSpaces { return "namedSpace" }
        if surfaces != other.surfaces { return "surface" }
        if scrollTargets != other.scrollTargets { return "scrollTarget" }
        return nil
    }
}

/// The five region tallies of `registerHandlers` (`RK-E`).
struct RegionTallies: Equatable {
    var hover = 0, pointerStyle = 0, key = 0, focusOnPress = 0, resign = 0
}

extension Frame {
    /// Why a prepaint window cannot be keyed or recorded here, or `nil` (`RK-E`): contexts the key does not hold.
    func prepaintRefusal() -> String? {
        if hasUnresolvedScrollRequests { return "scrollRequests" }
        if !shareCollecting.isEmpty { return "shareCollecting" }
        if !namedSpaces.isEmpty { return "namedSpaces" }
        return nil
    }

    private func flatAffine(_ a: Homography2D) -> [Double] { [a.a, a.b, a.c, a.d, a.tx, a.ty] }

    /// The prepaint-visible context at this point of prepaint.
    ///
    /// **A scroller's content extent is keyed only where something replayable reads it** (`G49-A`). It has three readers: `scrollTo`
    /// resolution and `scrollPosition` target notes, both refused before a ledger is recorded (`prepaintRefusal`, the
    /// `scrollRequest` and `scrollTarget` audit channels), and `ScrollerFrame.logicalStart(of:)`, which reads it only for a mirrored
    /// horizontal scroller (`LD-E`), where `LazyCore.prepaint` stores the result in `LazyOrigin` through a compared `withState`
    /// (a ledger replays that as a read, so a changed origin would be missed). Index 8 holds the extent when the scroller is
    /// mirrored and 0 otherwise, index 11 when the cross slot is mirrored. Unkeyed everywhere, a stream at the end of a
    /// bottom-anchored transcript grew the extent every frame and missed the ledger of every row above it.
    func prepaintExtras() -> PrepaintExtras {
        var effects: [[Double]] = []
        effects.reserveCapacity(prepaintEffects.count)
        for effect in prepaintEffects {
            // Fixed layout (`PrepaintExtras.effectTx`…): composed (6), has-inverse, inverse (6), outer clip (4), base.
            var v = flatAffine(effect.composed)
            if let inverse = effect.inverse { v += [1] + flatAffine(inverse) } else { v += [0, 0, 0, 0, 0, 0, 0] }
            let c = effect.outerClip
            v += [Double(c.origin.x.value), Double(c.origin.y.value), Double(c.size.width.value),
                  Double(c.size.height.value), Double(effect.savedClipBase)]
            // Whether the paint scope for this effect flattens (a uniform positive scale plus a translation, `GX-G`): an affine
            // change that crosses that class is a different paint scope kind and is refused by name (`RZ-B`).
            v.append(effect.map.isUniformPositiveScaleTranslation ? 1 : 0)
            // Appended, so the indices above stand (`RZ-M`, `PJ-K`): the bottom rows of the composed and the inverse map.
            v += [effect.composed.g, effect.composed.h, effect.composed.i]
            if let inverse = effect.inverse { v += [inverse.g, inverse.h, inverse.i] } else { v += [0, 0, 1] }
            effects.append(v)
        }
        let scroller = activeScrollerFrame
        var values: [Double] = []
        if let s = scroller {
            values = [s.axis == .vertical ? 1 : 0, Double(s.contentOrigin.x.value), Double(s.contentOrigin.y.value),
                      Double(s.viewport.origin.x.value), Double(s.viewport.origin.y.value),
                      Double(s.viewport.size.width.value), Double(s.viewport.size.height.value), s.offset,
                      s.mirrored ? s.contentExtent : 0, s.mirrored ? 1 : 0,   // index 8, the content extent: keyed only when mirrored (`G49-A`); `LD-E`: appended, so the indices above stand
                      s.cross?.offset ?? 0, s.cross?.mirrored == true ? s.cross?.contentExtent ?? 0 : 0]   // `XS-L`: indices 10 and 11, a two-axis scroller's horizontal slot; 11, its extent, keyed only when that slot is mirrored
        }
        return PrepaintExtras(effects: effects, hitTestingDisabled: hitTestingDisabledDepth,
                              keyboardHidden: keyboardHiddenDepth,
                              share: [shareCandidates.count, shareFloor, shareFloorAtEntry],
                              collectsAccessibility: collectsAccessibility,
                              suppression: accessibilitySuppressionExceptions, portal: portalStack.last ?? 0,
                              scrollerID: scroller?.scrollerID, scroller: values, hiddenNodes: hiddenNodes.count)
    }

    func prepaintAudit() -> PrepaintAudit {
        PrepaintAudit(timeVarying: timeVaryingNotes, popovers: openPopovers.count,
                      spaces: presentationSpaces.count, scrollResolutions: scrollResolutions.count,
                      scrollAdjustments: scrollAnchorAdjustments.count,
                      unresolvedRequests: unresolvedScrollRequestCount,
                      accessibilityRetry: wantsAccessibilityRetry ? 1 : 0, portals: portalCount,
                      namedSnapshots: namedSpaceSnapshots, surfaces: surfaceRequests.count,
                      hitboxNamedSpaces: hitboxNamedSpaces.count, scrollTargets: scrollTargetNotes.count)
    }

    var regionTallies: RegionTallies {
        RegionTallies(hover: hoverRegionCount, pointerStyle: pointerStyleRegionCount, key: keyRegionCount,
                      focusOnPress: focusOnPressCount, resign: resignRegionCount)
    }

    /// The hitboxes registered since `index`, as they stand now (`RK-E`).
    func hitboxes(from index: Int) -> [Hitbox] { Array(hitboxes[index...]) }

    /// The accessibility records emitted since `index`, as they stand now.
    func axEmissions(from index: Int) -> [AXEmission] { Array(axEmissions[index...]) }

    var hitboxCount: Int { hitboxes.count }
    var axEmissionCount: Int { axEmissions.count }

    /// Replays a prepaint ledger (`RK-E`): the occurrence's hitboxes appended in recorded order (the one ranking
    /// reads the same entries at the same relative positions), its focus registrations through the registry's own
    /// functions, accessibility records and nodes, press-only actions, context menus, element bounds and tallies.
    /// Each journal entry is appended to an open prepaint log too, so an enclosing recorder sees what a replay
    /// stands for exactly as it would see a run.
    func replayPrepaintLedger(_ l: PrepaintLedger, hitboxes moved: [Hitbox]? = nil,
                              elementBounds movedBounds: [(GlobalElementID, Bounds<Pixels>)]? = nil,
                              accessibility: AXTranslation? = nil,
                              geometry movedGeometry: [GeometryNoteRecord]? = nil,
                              windowShift: (dx: Float, dy: Float)? = nil,
                              layoutOrigin: (x: Float, y: Float)? = nil) {
        // A pure translation of the effects around the occurrence moves each drawn window rect by it (`MA-H`).
        func shifted(_ b: Bounds<Pixels>) -> Bounds<Pixels> {
            guard let windowShift else { return b }
            return Bounds(origin: Point(x: Pixels(b.origin.x.value + windowShift.dx), y: Pixels(b.origin.y.value + windowShift.dy)),
                          size: b.size)
        }
        let firstHitbox = hitboxes.count
        hitboxes.append(contentsOf: moved ?? l.hitboxes)
        if prepaintLog != nil {
            for (offset, chain) in l.hitboxChains.enumerated() { if let chain { hitboxChains[firstHitbox + offset] = chain } }
        }
        let firstEmission = axEmissions.count
        axEmissions.append(contentsOf: accessibility?.emissions ?? l.axEmissions)
        // The clips its hitboxes and emissions were cut by, noted again at the position it stands at now, so an enclosing recorder holds them (`FS-X`).
        if let log = prepaintLog, let clips = l.innerClips, l.key.rects.count >= 2 {
            log.noteReplayed(clips, origin: layoutOrigin ?? (l.key.rects[0], l.key.rects[1]), hitboxBase: firstHitbox, emissionBase: firstEmission)
        }
        for call in l.focus {
            switch call {
            case .register(let handlers, let id):
                focusRegistry.register(handlers, id: id)
                if !restoreScopeStack.isEmpty, handlers.isFocusable { focusRegistry.noteScopes(restoreScopeStack, for: id) }
            case .shortcut(let handlers, let id): focusRegistry.registerShortcut(handlers, id: id)
            case .binding(let binding, let id): focusRegistry.registerFocusBinding(binding, id: id)
            case .focused(let id, let retains):
                // `RK-AQ`: what the focused element's `registerHandlers` did, when it is still the focused one. A ledger replays only while the focus
                // under it is the one it was made with, so the guard holds on every replay that reaches here; it keeps a hand-built ledger honest.
                if focusedElement == id {
                    focusedElementProducedThisFrame = true
                    if retains { writeFocusRetention(id) }
                }
            }
            prepaintLog?.focus.append(call)
        }
        for (index, (id, node)) in (accessibility?.nodes ?? l.axNodes).enumerated() {
            axNodes[id] = node
            prepaintLog?.axNodes.append((id, node))
            let locals = accessibility?.nodeLocals ?? l.axNodeLocals   // a combined move carries the moved ones (`EL-G`)
            prepaintLog?.axNodeLocals.append(index < locals.count ? locals[index] : nil)
            prepaintLog?.allowedStateWrites += 1
            stateTable.withState(Self.axRetentionSlot(for: id), initial: node) { $0 = node }
            prepaintLog?.allowedStateWrites -= 1
        }
        for (id, value) in l.liveValues {   // `TRM-BH`
            // The record's value is what the rows held when the ledger was made; a replay hands the client what a fresh prepaint reads now (`TRM-BQ`).
            if let at = axEmissions[firstEmission...].lastIndex(where: { $0.id == id }) { axEmissions[at].declared.value = value() }
            liveAccessibilityValues[id] = value
            prepaintLog?.liveValues.append((id, value))
        }
        inertChromeBlockers.append(contentsOf: l.inertBlockers)
        prepaintLog?.inertBlockers.append(contentsOf: l.inertBlockers)
        for (id, action) in l.pressOnly {
            accessibilityPressOnly[id] = action
            prepaintLog?.pressOnly.append((id, action))
        }
        for stored in l.regions {   // `TXS-I` item 3: the region beside its hitbox, at the new base
            let region = SelectableTextRegion(id: stored.id, hitbox: firstHitbox + stored.hitbox, string: stored.string)
            selectableTextRegions.append(region)
            prepaintLog?.regions.append(region)
        }
        for (id, stored) in l.contextMenus {
            let record = windowShift == nil ? stored
                : ContextMenuRecord(attachment: stored.attachment, isEnabled: stored.isEnabled, bounds: shifted(stored.bounds))
            contextMenuRecords[id] = record
            prepaintLog?.contextMenus.append((id, record))
        }
        for (id, bounds) in movedBounds ?? l.elementBounds {
            elementBounds[id] = bounds
            prepaintLog?.elementBounds.append((id, bounds))
        }
        for (id, bounds) in l.anchors { replayPresentationAnchor(id, windowBounds: shifted(bounds)) }
        // Each geometry note is made again, in order, so the store numbers it as a build would (`RG-A`).
        for note in movedGeometry ?? l.geometry {
            animationStore.lifecycle.noteGeometry(note.value, watch: note.watch, key: note.key, owner: note.owner)
            prepaintLog?.geometry.append(note)
            stateTable.contentMemos.retained.replayedGeometryNotes += 1
        }
        // Each modifier note is made again against the modifiers held now (`RL-B`).
        for note in l.modifiers {
            animationStore.lifecycle.noteModifierKeys(watch: note.watch, key: note.key, owner: note.owner)
            prepaintLog?.modifiers.append(note)
        }
        for id in l.liveStates { stateTable.touchLive(id); prepaintLog?.lives.append(id); retainLog?.lives.append(id) }
        for id in l.reads { stateTable.noteRead(id) }
        hoverRegionCount += l.tallies.hover
        pointerStyleRegionCount += l.tallies.pointerStyle
        keyRegionCount += l.tallies.key
        focusOnPressCount += l.tallies.focusOnPress
        resignRegionCount += l.tallies.resign
    }
}

extension Frame {
    /// A ledger's hitboxes moved by the translation of the render effects around them (`RK-G`, `RK-S`): each one's
    /// local `bounds`, `origin` and `shape` stay (they are in the effect's local space); the inverse of the composed
    /// map that takes a window point there moves by the opposite amount. `nil` when any hitbox sits outside every
    /// effect, carries an outer clip other than the ambient one (its clip depended on the translation), or would
    /// round (the move must be exact in `Double`, checked by round trip).
    /// With no `delta` (an affine change, `RZ-D`) the last arm, which applies a delta to an inner effect's inverse and is exact only
    /// under an identity linear part, refuses.
    func translatedHitboxes(of ledger: PrepaintLedger, by delta: (dx: Double, dy: Double)?) -> [Hitbox]? {
        guard let rederivation = hitboxRederivation(of: ledger) else { return nil }
        var out = ledger.hitboxes
        for index in out.indices {
            guard let hitbox = rederived(out[index], at: index, of: ledger, by: delta, using: rederivation) else { return nil }
            out[index] = hitbox
        }
        return out
    }

    /// What `translatedHitboxes` reads once per ledger and `rederived(_:at:of:by:using:)` once per hitbox (`EL-B`: the combined
    /// arm shares it, so the two cannot drift): the ambient effect as the ledger recorded it and the transform now in force.
    struct HitboxRederivation {
        var outer: Bounds<Pixels>
        /// The innermost ambient effect's inverse as the ledger recorded it: a hitbox that carries it was registered at the ambient
        /// depth, so the fresh frame's hitbox carries the **current** effect's inverse, whatever the linear part (`AT-F`).
        var recorded: Homography2D
        var current: Homography2D?
        /// The ambient effect as the ledger saw it (composed, inverse, outer clip), the start of the step walk that re-derives a
        /// hitbox registered inside an effect the occurrence opened (`RL-I`).
        var recordedEffect: PrepaintEffect
        var base: Int
        /// The outer clip of the innermost ambient effect now (`FS-AB`): a hitbox registered at the ambient depth carries it, whatever the ledger recorded.
        var currentOuter: Bounds<Pixels>?
    }

    func hitboxRederivation(of ledger: PrepaintLedger) -> HitboxRederivation? {
        guard let ambient = ledger.key.extras.effects.last else { return nil }
        let outer = Bounds(origin: Point(x: Pixels(Float(ambient[PrepaintExtras.effectOuterClip])),
                                         y: Pixels(Float(ambient[PrepaintExtras.effectOuterClip + 1]))),
                           size: Size(width: Pixels(Float(ambient[PrepaintExtras.effectOuterClip + 2])),
                                      height: Pixels(Float(ambient[PrepaintExtras.effectOuterClip + 3]))))
        let flat = (0..<6).map { ambient[PrepaintExtras.effectHasInverse + 1 + $0] }
        let hasBottom = ambient.count > PrepaintExtras.inverseBottom + 2
        let recorded = Homography2D(a: flat[0], b: flat[1], c: flat[2], d: flat[3], tx: flat[4], ty: flat[5],
                                    g: hasBottom ? ambient[PrepaintExtras.inverseBottom] : 0,
                                    h: hasBottom ? ambient[PrepaintExtras.inverseBottom + 1] : 0,
                                    i: hasBottom ? ambient[PrepaintExtras.inverseBottom + 2] : 1)
        let composedFlat = (0..<6).map { ambient[$0] }
        let recordedComposed = Homography2D(a: composedFlat[0], b: composedFlat[1], c: composedFlat[2], d: composedFlat[3],
                                            tx: composedFlat[4], ty: composedFlat[5],
                                            g: hasBottom ? ambient[PrepaintExtras.composedBottom] : 0,
                                            h: hasBottom ? ambient[PrepaintExtras.composedBottom + 1] : 0,
                                            i: hasBottom ? ambient[PrepaintExtras.composedBottom + 2] : 1)
        let recordedEffect = PrepaintEffect(composed: recordedComposed,
                                            inverse: ambient[PrepaintExtras.effectHasInverse] == 1 ? recorded : nil,
                                            outerClip: outer, savedClipBase: 0)
        return HitboxRederivation(outer: outer, recorded: recorded, current: prepaintEffects.last?.inverse,
                                  recordedEffect: recordedEffect, base: ledger.key.extras.effects.count,
                                  currentOuter: prepaintEffects.last?.outerClip)
    }

    /// One hitbox of `ledger` (at `index`) with its transform rewritten against the effects now in force, or `nil` when it cannot be
    /// (`translatedHitboxes`' per-hitbox rule, unchanged).
    func rederived(_ hitbox: Hitbox, at index: Int, of ledger: PrepaintLedger, by delta: (dx: Double, dy: Double)?,
                   using r: HitboxRederivation) -> Hitbox? {
        var out = hitbox
        guard let transform = out.transform else { return nil }
        if index < ledger.hitboxChains.count, let chain = ledger.hitboxChains[index], chain.steps.count > r.base {
            // Registered inside an effect the occurrence opened: the walk of its recorded steps from the ambient as recorded must
            // give the transform the hitbox carries (else a share patch rewrote it: refused), and from the ambient now gives the
            // transform a fresh prepaint registers, at any scale (`RL-I`).
            guard let was = Self.walkEffectSteps(from: r.recordedEffect, chain: chain, base: r.base),
                  transform.inverse == was.inverse, transform.outerClip == was.outerClip,
                  let now = prepaintEffects.last.flatMap({ Self.walkEffectSteps(from: $0, chain: chain, base: r.base) })
            else { return nil }
            out.transform = HitboxTransform(inverse: now.inverse, outerClip: now.outerClip)
            return out
        }
        guard transform.outerClip == r.outer else { return nil }
        // A hitbox at the ambient depth takes the ambient effect's outer clip as it is now (`FS-AB`); one that carries another inverse, or none, is anchored to the
        // clip it recorded and refuses when that changed (`hitboxOuterClip`).
        let outerChanged = r.currentOuter != r.outer
        guard let inverse = transform.inverse else { return outerChanged ? nil : out }
        if inverse == r.recorded, let current = r.current {
            out.transform = HitboxTransform(inverse: current, outerClip: r.currentOuter ?? transform.outerClip)
            return out
        }
        if outerChanged { return nil }
        // Registered inside an effect opened within the occurrence, no chain recorded: moved by the delta, exact only under an
        // identity linear part.
        guard let delta, inverse.isAffine, inverse.a == 1, inverse.b == 0, inverse.c == 0, inverse.d == 1 else { return nil }
        let tx = inverse.tx - delta.dx, ty = inverse.ty - delta.dy
        guard tx + delta.dx == inverse.tx, ty + delta.dy == inverse.ty else { return nil }
        out.transform = HitboxTransform(
            inverse: Homography2D(a: inverse.a, b: inverse.b, c: inverse.c, d: inverse.d, tx: tx, ty: ty),
            outerClip: transform.outerClip)
        return out
    }
}

/// How large each hot per-frame store grew in the previous frame (`HP-K`, G33 (b)). The window captures it when it
/// adopts a frame and hands it to the next, which only **reserves** that much: a frame's maps are rebuilt from
/// nothing every frame, and regrowing them from empty (`_copyOrMoveAndResize`) was the cost. Nothing is carried.
struct FrameCapacityHints: Equatable {
    var tree = LayoutTree.CapacityHint()
    var focus = FocusRegistry.Hint()
    var hitboxes = 0
    var selectableRegions = 0
    var loweringItems = 0
    var elementBounds = 0
    var axNodes = 0
    var sceneRects = 0
    var sceneGlyphs = 0
    /// How many primitives each of the frame's first `FrameCapacityHints.maxScopeHints` composite and mask scopes collected, in the
    /// order they opened (`G51`): the next frame opens its n-th such scope with that room, so a scope that gathers a whole
    /// viewport of glyphs is not grown by doubling through four or five copies of its array.
    var scopeCaptures: [Int] = []
    static let maxScopeHints = 64
}

// MARK: - Restoring scopes (`KF-AM`, `MN-AS`)

extension Frame {
    /// Prepaint: `body` with `key` pushed on the scope stack, noting the scope produced. No-op for a `nil` key.
    func withRestoreScope<R>(_ key: RestoreScopeKey?, taints: Bool = true, _ body: () -> R) -> R {
        guard let key else { return body() }
        restoreScopeStack.append(key)
        focusRegistry.noteScopeProduced(key)
        // A ledger recorded around a scope would replay registrations without it (`RK`): not replayable.
        if taints { prepaintLog?.taint("restoresFocusScope") }   // a popover is already refused by name (`MN-AS`)
        defer { restoreScopeStack.removeLast() }
        return body()
    }

    /// Replaces the two sites that drop focus to `nil` (`IX-I`'s post-sweep clear and `resolveFocus`): clears focus,
    /// then restores it when `KF-AM` says so.
    func dropFocus() {
        focusedElement = nil
        guard let input = restoreInput, let innermost = input.chain.first,
              !focusRegistry.producedScopes.contains(innermost),
              let target = input.records[innermost], focusRegistry.isFocusable(target) else { return }
        focusedElement = target
        restoredFocus = true
        requestAnotherFrame()
    }
}

extension Frame {
    /// Seats focus on `id` from inside the frame (`TCM-F`): a `Table`'s cell editor takes it the frame it appears, and the table
    /// takes it back when an edit ends. `Window` keeps an in-frame decision (`focusingFromInsideAFrameSurvivesThatFrame`), and
    /// `resolveFocus` still validates it against this frame's registry.
    func seatFocus(on id: GlobalElementID) { focusedElement = id }
}

/// What the attempts a redo dropped had done (record 441): the element and layout counters `FrameWork` reads from the adopted frame, summed over every
/// abandoned attempt of one frame. Integers only; empty unless the frame was redone.
struct AbandonedWork: Equatable {
    var elementRequests = 0
    var elementPrepaints = 0
    var elementPaints = 0
    var layoutMeasureCalls = 0
    var layoutCacheHits = 0
    var layoutCacheMisses = 0

    /// Adds what `frame`, an attempt about to be dropped, did (including what it carries from attempts dropped before it).
    @MainActor mutating func add(_ frame: Frame) {
        let layout = frame.tree.lastNativeLayoutWork
        elementRequests += frame.elementRequests
        elementPrepaints += frame.elementPrepaints
        elementPaints += frame.elementPaints
        layoutMeasureCalls += layout.measureCalls
        layoutCacheHits += layout.cacheHits
        layoutCacheMisses += layout.cacheMisses
    }
}
