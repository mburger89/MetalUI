// swiftlint:disable file_length - the layout tree and its passes are one unit
import MetalUICore

/// A handle to one node in one `LayoutTree`.
///
/// **The `generation` is what makes it a handle rather than a bare index**
/// (m1a ruling C-3). An index alone is silently valid in *any* tree: a
/// `LayoutNodeID` that outlives the tree that issued it addresses whatever node
/// happens to sit at the same index in the next one, with no error and no
/// diagnostic — a wrong rect, not a crash. Every `LayoutTree` accessor compares
/// this field against its own generation first, so a handle from another tree
/// traps at the point of use instead.
///
/// The check costs one `UInt64` comparison per access and is what lets
/// `MetalUI` allocate a fresh `LayoutTree` per frame while elements are free to
/// stash a node id anywhere — including the cross-frame state table, which is
/// the carrier that made C-3 reachable in the first place.
public struct LayoutNodeID: Hashable, Sendable {
    /// The generation of the tree that issued this id.
    public let generation: UInt64
    /// The node's slot in the tree that issued it.
    public let index: Int
}

/// Structure-of-arrays node storage, reset per layout pass.
///
/// Parallel arrays rather than a class per node: the engine walks these in tight
/// loops, and `reset(generation:)` keeps capacity so a per-frame rebuild does not
/// re-allocate. Nothing here knows what a leaf actually contains — text, images
/// and app content all arrive as a `ProposalMeasureFunction` (spec §3.1).
///
/// **Every node is native since stage 9** (plan task 7, `LR-FC`): the CSS
/// engine, its `newNode`/`newLeaf`/`style`/`setStyle`/`measure` API and the
/// placeholder `Style.default` rows native nodes carried are deleted.
///
/// ## Generations (ruling C-3)
///
/// A tree stamps every id it issues with its `generation`, and refuses any id
/// stamped with another. **The generation is supplied by the caller and has no
/// default**, because the only invariant that matters is one this type cannot
/// enforce alone: *two trees whose ids could ever meet must not share a
/// generation.* A default would hide that obligation at every call site.
///
/// In `Sources/`, `MetalUI.Frame` is the only constructor and draws from a
/// `@MainActor` monotonic counter, so no two live trees share a generation —
/// verify with `grep -rn "LayoutTree(" Sources/`. Tests that never exchange ids
/// between trees pass `0` and lose nothing by it.
public final class LayoutTree { // swiftlint:disable:this type_body_length - structure-of-arrays storage plus every layout pass over it
    private var childLists: [[LayoutNodeID]] = []
    private var layouts: [LayoutRect] = []
    private var measuredWidths: [Double] = []
    private var nativeNodes: [Int: NativeNode] = [:]

    /// Each keyed leaf's memo key, by node index (`IV-E`): everything its measure
    /// closure reads besides the proposal. An unkeyed leaf has no entry. Cleared by
    /// `reset(generation:)`. A stored property on a public class read across a
    /// module boundary: `swift package clean` after changing it (CN-R).
    private var leafKeys: [Int: LeafKey] = [:]

    /// The window's layout memo, attached by `Frame` only (a tree built by a
    /// `LayoutTree`-level test has none and lays out exactly as before, `IV-F`).
    /// **`package`**: unreachable from a plain import (guard 1.13).
    package var memo: LayoutMemo?

    /// The candidate each placed first-fitting node chose, by node index (`VF-B`): written by `placeNative` and by a
    /// memo restore, cleared at the start of every run. A stored property on a public class read across a module
    /// boundary: `swift package clean` after changing it (CN-R).
    private var fitChoices: [Int: Int] = [:]

    /// Nodes whose subtree placement the memo may restore in place (`SB-AD`): the roots of
    /// retained `.equatable()` occurrences. Indices of this tree; a fresh tree starts empty.
    private var placementRoots: Set<Int> = []

    /// Marks `id` as a subtree-placement root (`SB-AD`). Harmless without a memo.
    package func markPlacementRoot(_ id: LayoutNodeID) {
        placementRoots.insert(slot(id))
    }

    /// The nodes that place their children mirrored (`LD-A`, `LD-B`): those registered while
    /// `registersRightToLeft` was set. A node placing a child under this mark reflects the child's rect
    /// about the middle of the node's own bounds (`mirroredChildRect`). Written by `appendNode`, cleared
    /// by `reset(generation:)`, carried by a segment and its graft, read once per placed node. A stored
    /// property on a public class read across a module boundary: `swift package clean` after changing
    /// it (CN-R).
    private var rightToLeftNodes: Set<Int> = []

    /// Set by `Frame` while the environment in effect reads right-to-left (`LD-B`): every node
    /// registered while it is set places its children mirrored. Never part of a graft (a graft copies
    /// the segment's own marks, not the current flag). **`package`**: not API.
    package var registersRightToLeft = false

    /// The axis of the linear stack that marked each spacer, by node index
    /// (ruling CN-C). A marked spacer answers 0 on that stack's CROSS axis.
    /// Written at registration by `newNativeLinearStack`'s walk
    /// (`markSpacers`), cleared by `reset(generation:)`, never written during
    /// layout. A stored property on a public class read across a module
    /// boundary: `swift package clean` after changing it (CN-R).
    private var spacerAxes: [Int: ProposalStackAxis] = [:]

    /// The default-spacing edge a node presents to its parent's stack, by node index (rulings `DS-E`,
    /// `DS-G`, `DS-H`): a text leaf's own metrics, `.zero` for an empty text, or `.standard` for a control
    /// that is opaque to the walk (a bordered `Button`, a `Toggle`, ...). A marked node answers its mark on
    /// the vertical axis and `.standard` on the horizontal one, whatever its children; an unmarked node is
    /// walked. Written at registration (`markTextSpacing`, `markControlSpacing`), cleared by
    /// `reset(generation:)`, carried by a segment and its graft, mixed into `nodeSignature` for marked
    /// nodes only, never written during layout. A stored property on a public class read across a module
    /// boundary: `swift package clean` after changing it (CN-R).
    private var spacingMarks: [Int: SpacingEdge] = [:]

    /// Marks a text leaf's vertical default-spacing edge (`DS-E`): its metrics, or `.zero` for an empty
    /// text. A `.standard` edge records nothing (an unmarked leaf is standard).
    package func markTextSpacing(_ id: LayoutNodeID, _ edge: SpacingEdge) {
        guard edge != .standard else { return }
        spacingMarks[slot(id)] = edge
    }

    /// Marks `id` standard on both axes whatever it contains (`DS-H`, probe `DS7`): a control the walk
    /// must not see into. What is inside keeps its own gaps.
    package func markControlSpacing(_ id: LayoutNodeID) {
        spacingMarks[slot(id)] = .standard
    }

    /// Each native child's parent, by node index (ruling CN-L, closing `MC-G`
    /// hole 4). Written by every native registrar that takes children
    /// (`recordParent`), which traps on a child that already has one — a node
    /// under two parents, or listed twice in one. Cleared by
    /// `reset(generation:)`. A stored property
    /// on a public class read across a module boundary: `swift package clean`
    /// after changing it (CN-R).
    var nativeParents: [Int: Int] = [:]

    /// The safe-area lines the safe-area layouts recorded at placement (ruling `UK-H`, `SafeAreaLayout.swift`): `nil` on
    /// every tree that places none of them, which is every desktop frame, so a reader costs one nil test. **Held on the
    /// window's layout memo, not on the tree**: a stored property here grew every frame's tree allocation by 8 bytes
    /// (`theRedoneWorkFieldsAddNothingToAnIdleFrame` 19,378 to 19,386). A tree with no memo (a kernel-level test) has none.
    /// **Cleared by `Frame.computeRootLayout`** at the start of every layout (`reset(generation:)` has no production
    /// caller), and by `reset` for a kernel-level tree.
    package var safeAreaTable: SafeAreaTable? {
        get { memo?.safeAreaTable }
        set { memo?.safeAreaTable = newValue }
    }

    /// Grid marks, by node index (ruling GR-A; `markNativeGridRow`,
    /// `markNativeGridCell`): the row token and row alignment of the last row
    /// mark over each node (an enclosing `GridRow` marks after the one it
    /// contains, so it wins, nil alignment included; GR-T), each node's
    /// `gridCellColumns` **sum** of the marks above 1, its FIRST
    /// `gridCellAnchor` and `gridColumnAlignment` (the inner modifier marks
    /// first, so the inner declaration wins; GL15, GL16) and the union of its
    /// `gridCellUnsizedAxes`. Written before a grid registers and read once,
    /// by `newNativeGrid`; cleared by `reset(generation:)`. `nextGridRowToken`
    /// makes each row mark's token fresh; it is never reset, which keeps tokens
    /// unique. Stored properties on a public class read across a module
    /// boundary: `swift package clean` after changing them (CN-R).
    private var gridRowTokens: [Int: Int] = [:]
    private var gridRowAlignments: [Int: ProposalAlignment] = [:]
    private var gridCellColumns: [Int: Int] = [:]
    private var gridCellAnchors: [Int: ProposalAnchor] = [:]
    private var gridCellColumnAlignments: [Int: ProposalAlignment] = [:]
    private var gridCellUnsizedAxes: [Int: ProposalAxes] = [:]
    private var nextGridRowToken = 0

    /// The native run in progress, `nil` outside a native layout call.
    ///
    /// Held only so `setLayout` can read `measureDepth` (ruling SA-H clause 4:
    /// measurement never writes a rect). It is set and cleared by the two
    /// native entry points; **the cache is never reachable from here once the
    /// call returns**, so nothing survives a call (clause 1, ruling C-3's
    /// footing).
    private var activeNativeRun: NativeLayoutRun?

    /// The work the most recent `computeNativeLayout` or `measureNativeLayout`
    /// call did: leaf-closure and custom `sizeThatFits` calls, cache hits and
    /// cache misses (ruling SA-M). **Assigned, never accumulated**, when the
    /// call returns.
    ///
    /// **The counts live on the tree; the cache never does.** The record holds
    /// no `LayoutNodeID` and answers no layout question, so it is outside ruling
    /// C-3's objection to state outliving a run. It is here because only the
    /// tree is reachable after `Frame.render`. A test observable with no
    /// production reader, pinned by
    /// `aBranchingNativeTreeMeasuresEachLeafOncePerDistinctProposal` and
    /// `nativeLayoutWorkIsPerCall`. Its getter is **`package`** since the
    /// test harness (`HT-C` item 2): `TestingHooks.swift` reads it.
    package private(set) var lastNativeLayoutWork = NativeLayoutWork()
    /// How many measurements the last `computeNativeLayout` and the last `measureNativeLayout` cached (`G51`): the next run of
    /// the same entry point reserves that many, so its cache is not regrown from empty. A count, not a buffer.
    private var computeCacheHint = 0
    private var measureCacheHint = 0

    /// The deepest native recursion level the last native layout call reached —
    /// `NativeLayoutRun`'s own `depth` at its maximum, the quantity its `maxDepth`
    /// guard bounds (plan task 7, stage 6b, ruling `LR-DK`). Copied where
    /// `lastNativeLayoutWork` is, so it is per call too: a frame that lays out
    /// presentations first leaves the ROOT run's figure. A test observable, read by
    /// the depth boundary tests and by the per-production-root readings.
    /// **`package`**, not internal, since stage 6b lane 3: `Window` copies it into
    /// `Window.lastNativeLayoutDeepestLevel` after each frame (test 3.3), and
    /// `Window` is in another module of this package; no external module sees it.
    package private(set) var lastNativeLayoutDeepestLevel = 0

    /// The stamp carried by every id this tree issues. Changed only by
    /// `reset(generation:)`, which is what makes the ids from before a reset
    /// detectably stale.
    public private(set) var generation: UInt64

    /// An empty tree whose ids carry `generation`; trees that could exchange
    /// ids need distinct generations (C-3).
    public init(generation: UInt64) { self.generation = generation }

    /// What a built tree held, for seeding the next frame's tree (`HP-K`, G33 (b)).
    package struct CapacityHint: Equatable {
        package var nodes = 0
        package var nativeNodes = 0
        package var leafKeys = 0
        package var spacingMarks = 0
        package var nativeParents = 0
        package init() {}
    }

    /// An empty tree whose per-node storage is reserved from `hint`: a frame's tree is
    /// rebuilt from nothing, so without this its arrays and dictionaries regrow
    /// (`_copyOrMoveAndResize`) to about the size the last frame's reached. Reserves only;
    /// nothing is carried (`HP-K`).
    package init(generation: UInt64, reserving hint: CapacityHint) {
        self.generation = generation
        // Guarded: `reserveCapacity(0)` on an empty store can still allocate (the allocation-count pins read it).
        if hint.nodes > 0 {
            childLists.reserveCapacity(hint.nodes)
            layouts.reserveCapacity(hint.nodes)
            measuredWidths.reserveCapacity(hint.nodes)
        }
        if hint.nativeNodes > 0 { nativeNodes.reserveCapacity(hint.nativeNodes) }
        if hint.leafKeys > 0 { leafKeys.reserveCapacity(hint.leafKeys) }
        if hint.spacingMarks > 0 { spacingMarks.reserveCapacity(hint.spacingMarks) }
        if hint.nativeParents > 0 { nativeParents.reserveCapacity(hint.nativeParents) }
    }

    /// The counts a finished tree holds: the next tree's ``CapacityHint``.
    package var capacityHint: CapacityHint {
        var hint = CapacityHint()
        hint.nodes = childLists.count
        hint.nativeNodes = nativeNodes.count
        hint.leafKeys = leafKeys.count
        hint.spacingMarks = spacingMarks.count
        hint.nativeParents = nativeParents.count
        return hint
    }

    /// The smallest capacity among the reserved stores, as a hint: what this tree
    /// started with, for the test that pins the seeding.
    package var capacities: CapacityHint {
        var hint = CapacityHint()
        hint.nodes = min(childLists.capacity, layouts.capacity, measuredWidths.capacity)
        hint.nativeNodes = nativeNodes.capacity
        hint.leafKeys = leafKeys.capacity
        hint.spacingMarks = spacingMarks.capacity
        hint.nativeParents = nativeParents.capacity
        return hint
    }

    /// The number of nodes registered since the last reset.
    public var nodeCount: Int { childLists.count }

    /// True while the kernel is laying this tree out — `computeNativeLayout` or
    /// `measureNativeLayout` (ruling SA-I).
    ///
    /// A run memoizes measurements and indexes the storage arrays, so while it
    /// is set these trap: every registration (`appendNode`, which every native
    /// registrar reaches), `reset(generation:)`, and a re-entrant layout call.
    /// **One engine since stage 9** (`LR-FC`): until then the same flag guarded
    /// the CSS engine's `computeLayout` and `setStyle` too, and was not split
    /// because both engines wrote the same `layouts` through the same
    /// `setLayout`.
    private(set) var isLayingOut = false

    func beginLayout() {
        precondition(!isLayingOut, "native layout re-entered on the same tree")
        isLayingOut = true
    }

    func endLayout() { isLayingOut = false }

    /// Whether `id` was issued by this tree in its current generation.
    ///
    /// The same expression every accessor's precondition uses, exposed so the
    /// staleness rule can be asserted without provoking a trap.
    public func isCurrent(_ id: LayoutNodeID) -> Bool { id.generation == generation }

    /// The storage append every native registrar reaches.
    ///
    /// **It holds the registration check.** A registration while the kernel is
    /// laying the tree out grows the arrays the run is indexing (ruling SA-I),
    /// so it traps here, once, for every path.
    private func appendNode(children: [LayoutNodeID]) -> LayoutNodeID {
        precondition(!isLayingOut, "layout node registered while layout is running (SA-I)")
        for child in children { _ = slot(child) }
        childLists.append(children)
        layouts.append(LayoutRect(x: 0, y: 0, width: 0, height: 0))
        measuredWidths.append(0)
        if registersRightToLeft { rightToLeftNodes.insert(childLists.count - 1) }
        return LayoutNodeID(generation: generation, index: childLists.count - 1)
    }

    /// Registers a native leaf for the SwiftUI-style layout migration.
    ///
    /// Native nodes reuse this tree's generation-stamped ids and resolved-rect
    /// storage.
    public func newNativeLeaf(measure: @escaping ProposalMeasureFunction) -> LayoutNodeID {
        let id = appendNode(children: [])
        nativeNodes[id.index] = .leaf(measure)
        return id
    }

    /// A native leaf whose answer is a pure function of `key` and the proposal
    /// (`IV-E`): the layout memo may reuse it across frames. **`key` must cover
    /// every input the closure reads**; a leaf that cannot promise that uses
    /// `newNativeLeaf(measure:)` and makes its ancestors unmatchable instead.
    package func newNativeLeaf(key: AnyHashable?, measure: @escaping ProposalMeasureFunction) -> LayoutNodeID {
        let id = newNativeLeaf(measure: measure)
        if let key { leafKeys[id.index] = LeafKey(key) }
        return id
    }

    /// Registers a native overlay, equivalent to a SwiftUI `ZStack`.
    ///
    /// Every child is measured at the overlay's proposal,
    /// which answers the union of those answers (probe A4). Placement proposes
    /// each child the overlay's own placed size and aligns its answer within the
    /// union of those answers, at the overlay's origin (ruling CN-E; `placeNative`).
    public func newNativeOverlay(children: [LayoutNodeID],
                                 alignment: ProposalAlignment = .center) -> LayoutNodeID {
        for child in children { _ = nativeNode(child) }
        let id = appendNode(children: children)
        recordParent(id, of: children)
        nativeNodes[id.index] = .overlay(alignment: alignment)
        return id
    }

    /// Registers a SwiftUI-style overlay attachment around one primary child.
    ///
    /// Unlike a `ZStack`, the attachment is measured using the primary child's
    /// resolved size and never contributes to the wrapper's own measurement.
    public func newNativeOverlayAttachment(child: LayoutNodeID, overlay: LayoutNodeID,
                                           alignment: ProposalAlignment = .center) -> LayoutNodeID {
        _ = nativeNode(child)
        _ = nativeNode(overlay)
        let id = appendNode(children: [child, overlay])
        recordParent(id, of: [child, overlay])
        nativeNodes[id.index] = .overlayAttachment(alignment: alignment)
        return id
    }

    /// Registers a native frame around exactly one native child.
    ///
    /// **The rule, per axis** (rulings FR-A, FR-B, FR-L, FR-M), from 71 arms of
    /// two committed SwiftUI probes — `docs/probes/swiftui-frame-semantics.swift`
    /// and `docs/probes/swiftui-frame-negative-sizes.swift`, whose arm names the
    /// comments below cite:
    ///
    /// ```
    /// lo = max(0, min)   hi = max(0, max)      // DECLARED bounds only (H2, H4)
    ///
    /// childProposal = fixed ?? clamp(parentProposal ?? ideal,
    ///                                min == nil ? -inf : lo, hi)
    ///                 — nil when the proposal and the ideal are both nil
    ///
    /// response      = fixed ?? clamp(base, lo, hi)
    ///   base = parentProposal          a maximum, a concrete proposal, and a
    ///                                  DECLARED minimum (D control, D1, D2,
    ///                                  D13, C5, H11, H13)
    ///        = max(parentProposal, child)
    ///                                  a maximum, a concrete proposal, NO
    ///                                  minimum (D4, D5, D10, H2, H7, H8, H15,
    ///                                  H16)
    ///        = ideal                   no proposal on this axis (C1, C3, C4)
    ///        = the child's answer      otherwise (C control, D6-D9, D14, D15)
    /// ```
    ///
    /// So a frame with a maximum is **greedy**: it takes the space it is
    /// offered, clamped, rather than reporting what its child asked for. A
    /// minimum on its own is not greedy. A child bigger than the frame keeps its
    /// own size and overflows (A5, B9); a fixed frame never shrinks, because
    /// there is no shrinking in SwiftUI. Chained frames: the outer size wins and
    /// the inner keeps its own (E1, E2).
    ///
    /// **At an INFINITE proposal a frame with a maximum answers `inf`** (probe
    /// `D12`; ruling CN-F, which reverses `FR-B`'s old divergence of answering
    /// the child). A stack's flexibility probe asks every child at main ∞, so
    /// answering the child would report a greedy frame over a fixed child as
    /// rigid (`swiftui-stack-algorithms.swift` G4r, G4f). Built-in placement
    /// never proposes ∞ at a finite root; a caller that places such a frame at
    /// ∞ traps at checkpoint 3, where SwiftUI crashes in its own placement.
    ///
    /// Placement puts the child at `alignment` inside the bounds the frame was
    /// given — not inside its own measurement — defaulting to SwiftUI's centre.
    ///
    /// **Validation (ruling SA-J)**, per axis, each a trap naming the
    /// parameter:
    /// - a fixed dimension must be finite and non-negative (SwiftUI logs
    ///   "Invalid frame dimension", P3); zero is accepted;
    /// - a minimum must not be NaN or +∞ (P4, P4b); a negative one, −∞
    ///   included, is accepted and answers the child's size (P9);
    /// - a maximum must be non-negative (P4, P9); +∞ is accepted (P4c);
    /// - an ideal must be finite and non-negative. +∞ gets no SwiftUI
    ///   diagnostic, but answers ∞ at the unspecified proposal every stack child
    ///   receives (P4b), so it is rejected here, where the message can name it;
    /// - min ≤ ideal ≤ max where both are given ("Contradictory frame
    ///   constraints", P4, P4c);
    /// - a fixed dimension with a flexible one on the SAME axis traps. SwiftUI
    ///   has no spelling for it, and neither does MetalUI's element API, which
    ///   splits `frame` into SwiftUI's two overloads (SA-K item 6); this one
    ///   signature keeps the check as a backstop for kernel callers. A fixed
    ///   dimension on one axis and a flexible one on the other is accepted.
    public func newNativeFrame(child: LayoutNodeID, width: Double? = nil,
                               height: Double? = nil,
                               minWidth: Double? = nil, idealWidth: Double? = nil,
                               maxWidth: Double? = nil,
                               minHeight: Double? = nil, idealHeight: Double? = nil,
                               maxHeight: Double? = nil,
                               alignment: ProposalAlignment = .center) -> LayoutNodeID {
        _ = nativeNode(child)
        Self.validateFrameAxis("width", "Width", fixed: width, min: minWidth, ideal: idealWidth, max: maxWidth)
        Self.validateFrameAxis("height", "Height", fixed: height, min: minHeight, ideal: idealHeight, max: maxHeight)
        let id = appendNode(children: [child])
        recordParent(id, of: [child])
        nativeNodes[id.index] = .frame(width: width, height: height,
                                       minWidth: minWidth, idealWidth: idealWidth,
                                       maxWidth: maxWidth,
                                       minHeight: minHeight, idealHeight: idealHeight,
                                       maxHeight: maxHeight,
                                       alignment: alignment)
        return id
    }

    /// Registers native outer padding around exactly one native child.
    ///
    /// Padding reduces each concrete proposal before measuring the child, then
    /// adds those insets back to the measured response and placement. An
    /// unspecified axis remains unspecified, so padding never invents a
    /// constraint that the parent did not offer.
    ///
    /// **Every inset must be finite** (ruling SA-J): SwiftUI answers inf×inf
    /// for +∞ (P2), traps placing the child for NaN, and places it at −∞ for
    /// −∞ (P2c). **A negative inset is accepted**, and the measured response is
    /// clamped at 0 per axis, as SwiftUI's is (P2, P2b; ruling SA-K item 3).
    public func newNativePadding(child: LayoutNodeID,
                                 insets: Edges<Double>) -> LayoutNodeID {
        _ = nativeNode(child)
        precondition(insets.top.isFinite && insets.right.isFinite
                        && insets.bottom.isFinite && insets.left.isFinite,
                     "padding insets must be finite (SA-J), got \(insets)")
        let id = appendNode(children: [child])
        recordParent(id, of: [child])
        nativeNodes[id.index] = .padding(insets: insets)
        return id
    }

    /// Registers native fixed-size behavior around exactly one native child.
    ///
    /// A fixed axis is deliberately left unspecified when measuring the child,
    /// preserving that axis's intrinsic response instead of accepting the
    /// parent's offered size. The wrapper reports that response unchanged.
    public func newNativeFixedSize(child: LayoutNodeID,
                                   horizontal: Bool = true,
                                   vertical: Bool = true) -> LayoutNodeID {
        _ = nativeNode(child)
        let id = appendNode(children: [child])
        recordParent(id, of: [child])
        nativeNodes[id.index] = .fixedSize(horizontal: horizontal, vertical: vertical)
        return id
    }

    /// Registers an aspect-ratio proposal wrapper around exactly one child.
    ///
    /// **The wrapper proposes a ratio-shaped size and answers its child's
    /// answer to it** (probes AR1–AR4, K4–K4j; ruling CN-G), placing the child
    /// at that answer. `.fit` inscribes the shape inside a two-axis proposal
    /// (`width / ratio <= height` takes the width), `.fill` circumscribes it;
    /// one concrete axis derives the other; nil×nil proposes nil×nil. **∞ is a
    /// concrete axis, not nil** (K4d–K4h): ∞×∞ proposes ∞×∞ and 500×∞ proposes
    /// 500×281.25 at 16:9. A fixed child keeps its own size (AR1: 168×95 at
    /// 500×300); only a child that takes the offer takes the ratio's shape
    /// (AR3).
    ///
    /// **The ratio must be finite and non-zero** (ruling SA-J): SwiftUI answers
    /// nan for NaN and ±∞, and 0 answers 0×inf on a one-axis proposal (P8, P9).
    /// **A negative ratio is accepted**, as SwiftUI accepts it (P8, P8b; ruling
    /// SA-K item 2): −2 `.fit` at 100×80 proposes 100×−50, which a child that
    /// takes the offer answers.
    ///
    /// **A nil ratio is the child's ideal ratio** (plan task 11, part 2, ruling
    /// `TE-AM`): its answer at nil×nil, `width / height`, measured each time the
    /// node proposes — so SwiftUI's `aspectRatio(contentMode:)`, `scaledToFit()`
    /// and `scaledToFill()` (A1: a `Color`, ideal 10×10, fits 100×60 as 60×60;
    /// A3: an ideal 40×20 fits it as 100×50). A zero or non-finite ideal ratio
    /// passes the proposal through unchanged.
    public func newNativeAspectRatio(child: LayoutNodeID, ratio: Double?,
                                     contentMode: AspectRatioContentMode = .fit) -> LayoutNodeID {
        _ = nativeNode(child)
        if let ratio {
            precondition(ratio.isFinite && ratio != 0,
                         "aspect ratio must be finite and non-zero (SA-J), got \(ratio)")
        }
        let id = appendNode(children: [child])
        recordParent(id, of: [child])
        nativeNodes[id.index] = .aspectRatio(ratio: ratio, contentMode: contentMode)
        return id
    }

    /// Registers a layout-priority wrapper around one proposal-layout child.
    ///
    /// Priority is consumed by a native linear stack when it divides a
    /// constrained main-axis proposal. Outside such a stack it is layout
    /// transparent, matching SwiftUI's modifier role.
    ///
    /// **NaN traps** (ruling SA-J): SwiftUI hangs on it (P7). **±∞ is
    /// accepted** and orders like any finite priority, +∞ first and −∞ last
    /// (P7, P7b; ruling SA-K item 1): the stack's `Set(...).sorted(by: >)`
    /// already sorts them correctly.
    public func newNativeLayoutPriority(child: LayoutNodeID, priority: Double) -> LayoutNodeID {
        _ = nativeNode(child)
        precondition(!priority.isNaN, "layout priority must not be NaN (SA-J)")
        let id = appendNode(children: [child])
        recordParent(id, of: [child])
        nativeNodes[id.index] = .layoutPriority(priority)
        return id
    }

    /// Registers a first-fitting selector over its children (`ViewThatFits`, `VF-B`).
    ///
    /// **A kernel case, not a `ProposalLayout`**: a `ProposalLayout` must place every subview, and this node
    /// places exactly one. The children are the candidates in order. `horizontal` and `vertical` name the
    /// axes the fit is tested along; with neither, nothing is tested and the first child is always chosen
    /// (SwiftUI's `ViewThatFits(in: [])` is unmeasured).
    ///
    /// **Measurement.** Each candidate in turn is asked its **ideal** along the named axes: the proposal with
    /// those axes made `nil` (`fixedSizeProposal`; the other axis keeps its proposal, probe `H1`). It fits
    /// when, on every named axis, the proposal is `nil` or the ideal is `<=` it (probe `H1`: `<`, not `<=`,
    /// is refuted at W = 100 and W = 60). The first that fits is chosen, **the last child is the fallback**,
    /// and later candidates are never asked. The node's answer is the chosen child's answer to the **whole**
    /// proposal (`H1`, `I1`), so the fit test is the ideal alone (`W1`, `W2`). With no children it answers zero.
    ///
    /// **Placement** recomputes the choice at the placement proposal (the run cache answers) and places only
    /// the chosen child, in the node's own bounds at the whole proposal; the other candidates' subtrees keep
    /// their zero rects and are never visited. The choice is recorded (`firstFittingChoice(_:)`) and a memo
    /// restore carries it (`LayoutMemo.Placed.choices`).
    ///
    /// **Transparent to its parent's priority** (`PR2`: a child's `layoutPriority` is not passed through) and
    /// presenting its **first** child's spacing edges (`SP1`, `SP2`). Spacers below it are not marked by an
    /// enclosing stack.
    package func newNativeFirstFitting(children: [LayoutNodeID], horizontal: Bool,
                                       vertical: Bool) -> LayoutNodeID {
        for child in children { _ = nativeNode(child) }
        let id = appendNode(children: children)
        recordParent(id, of: children)
        nativeNodes[id.index] = .firstFitting(horizontal: horizontal, vertical: vertical)
        return id
    }

    /// The offset in ``children(_:)`` of the candidate a first-fitting node placed in the last layout run, or
    /// `nil` for a node that was not placed (an unchosen candidate's descendant, a node never reached) and for
    /// every other kind of node. **`package`**: read by `Frame.applyFitChoices` (`VF-C`).
    package func firstFittingChoice(_ id: LayoutNodeID) -> Int? { fitChoices[slot(id)] }

    /// Registers a native flexible spacer with an optional minimum length.
    ///
    /// **A nil minimum is `ProposalSpacing.platformDefault`, 8** (probe SP1,
    /// SP6, K1; ruling CN-C). A spacer answers its minimum on an unspecified
    /// axis and `max(minimum, proposal)` on a concrete one, ∞ at ∞ (contract
    /// probe E; ruling CN-F) — **except on the cross axis of the linear stack
    /// that marks it, where it answers 0** (SPB1, SPB2, SPB5, SP13). A stack
    /// marks the spacers it reaches through `layoutPriority`, `padding`,
    /// `frame`, `fixedSize`, `aspectRatio` and both children of an overlay
    /// attachment, when the stack registers (`markSpacers`); an unmarked
    /// spacer, alone or in a `ZStack`, is flexible on both axes (SPB3, SPB4,
    /// K2a). A linear stack gives it no other special case: its priority is
    /// −∞ unless a `layoutPriority` node wraps it (ruling CN-C), so it is
    /// served after every other child and takes what they leave (SP8, SP9,
    /// SP10, X6).
    ///
    /// **A given minimum must be finite** (ruling SA-J): SwiftUI answers −inf
    /// for NaN and ±inf for ±∞ (P5, P9). A negative minimum is accepted:
    /// `Spacer(minLength: −30)` between two 20s answers 10 (P5).
    public func newNativeSpacer(minLength: Double? = nil) -> LayoutNodeID {
        if let minLength {
            precondition(minLength.isFinite, "spacer minLength must be finite (SA-J), got \(minLength)")
        }
        let id = appendNode(children: [])
        nativeNodes[id.index] = .spacer(minLength: minLength ?? ProposalSpacing.platformDefault)
        return id
    }

    /// Registers a native linear stack.
    ///
    /// A linear stack uses the supplied alignment only on its cross axis:
    /// horizontal stacks read its vertical component and vertical stacks read
    /// its horizontal component. The default is SwiftUI's centred stack
    /// alignment.
    ///
    /// **`spacing`** (ruling CN-H): a number is used verbatim for every gap,
    /// beside a spacer included (probe S control, SP4). **`nil` is SwiftUI's
    /// platform default**, decided per adjacent pair: 0 when the earlier
    /// child's trailing edge or the later child's leading edge is a
    /// zero-spacing edge (`spacingEdges`: a spacer's, seen through its
    /// wrappers and containers; SP2, SP3, K3a–K3q, V1–V8), else
    /// `ProposalSpacing.defaultGap(after:before:axis:)`: `platformDefault` (S), or at
    /// a vertical text edge the font's own gap (`DS-E`, `DS-F`). The default stays 0
    /// for kernel callers; `HStack`/`VStack` pass nil unless given a spacing.
    ///
    /// **A given spacing must be finite** (ruling SA-J): SwiftUI answers nan
    /// and ±inf (P1, P9). **Negative spacing is accepted, unclamped**: `{20;
    /// 20}` at −10 answers 30, and at −100 answers −60, as SwiftUI does (P1).
    ///
    /// **Marks its spacers** with `axis` (ruling CN-C; `markSpacers`), so each
    /// answers 0 on this stack's cross axis.
    ///
    /// **`baseline`** (ruling TE-K item 3): a horizontal stack given one aligns
    /// its children by it instead of by `alignment`'s vertical factor — each
    /// child's first (or last) text baseline, or its height when it reports
    /// none, on the largest such guide; the stack is that guide plus the
    /// largest remainder below one tall (probe B2). **A vertical stack traps**:
    /// its cross axis is horizontal, where a baseline means nothing, and no
    /// public spelling reaches it (`VStack` takes a `HorizontalAlignment`).
    public func newNativeLinearStack(children: [LayoutNodeID], axis: ProposalStackAxis,
                                     spacing: Double? = 0,
                                     alignment: ProposalAlignment = .center,
                                     baseline: ProposalTextBaseline? = nil) -> LayoutNodeID {
        for child in children { _ = nativeNode(child) }
        if let spacing {
            precondition(spacing.isFinite, "linear stack spacing must be finite (SA-J), got \(spacing)")
        }
        precondition(axis == .horizontal || baseline == nil,
                     "a vertical linear stack cannot align by a text baseline (TE-K item 3): its cross axis is horizontal")
        let id = appendNode(children: children)
        recordParent(id, of: children)
        for child in children { markSpacers(child, axis: axis) }
        nativeNodes[id.index] = .linearStack(axis: axis, spacing: spacing,
                                             alignment: alignment, baseline: baseline)
        return id
    }

    /// Registers a proposal-layout scrolling viewport around one native child.
    ///
    /// The content receives an unspecified proposal along the scrolling axis and
    /// the parent's proposal on the other. The viewport answers its parent's
    /// proposal on the scrolling axis when there is one — ∞ included, so it
    /// answers ∞ at ∞ (probe SC1; ruling CN-F) — else the content's answer, and
    /// the CONTENT's answer on the non-scrolling axis (SC2, SC4; ruling CN-M).
    /// The content is placed at the viewport's origin at its own answer, so
    /// small content sits at the leading edge of the scrolling axis (SCG2).
    /// Geometry stays untransformed here; the owning element applies its stored
    /// scroll offset during prepaint and paint.
    public func newNativeScrollViewport(child: LayoutNodeID,
                                        axis: ProposalStackAxis) -> LayoutNodeID {
        newNativeScrollViewport(child: child, axes: axis == .horizontal ? .horizontal : .vertical)
    }

    /// The viewport of a scroller that scrolls on `horizontal` and `vertical` (`XS-B`). One axis registers exactly the
    /// node `newNativeScrollViewport(child:axis:)` does (its signature and measurements do not move); BOTH propose the
    /// content `nil x nil`, answer the proposal on both axes (a nil proposal: the content's answer) and place the content at
    /// the viewport's origin at its own answer: small content sits at the leading corner, probe `L1b`, `L1e`-`L1g`. Neither
    /// axis is a one-axis viewport with nothing to scroll: it proposes the viewport's proposal on both (`ScrollView([])`).
    package func newNativeScrollViewport(child: LayoutNodeID, horizontal: Bool, vertical: Bool) -> LayoutNodeID {
        newNativeScrollViewport(child: child, axes: horizontal && vertical ? .both : horizontal ? .horizontal
                                : vertical ? .vertical : .neither)
    }

    private func newNativeScrollViewport(child: LayoutNodeID, axes: ScrollViewportAxes) -> LayoutNodeID {
        _ = nativeNode(child)
        let id = appendNode(children: [child])
        recordParent(id, of: [child])
        nativeNodes[id.index] = .scrollViewport(axis: axes)
        return id
    }

    /// Registers a custom proposal-layout algorithm over native children.
    ///
    /// The one protocol-backed node kind; the twelve built-ins (the grid
    /// included, GR-A) stay enum cases (ruling SA-B). Every child must already
    /// be native, as for every other native container.
    public func newNativeLayout(_ layout: some ProposalLayout,
                                children: [LayoutNodeID]) -> LayoutNodeID {
        for child in children { _ = nativeNode(child) }
        let id = appendNode(children: children)
        recordParent(id, of: children)
        nativeNodes[id.index] = .custom(layout)
        return id
    }

    /// Measures and places one all-native subtree into the existing rect store.
    ///
    /// `bounds` is root-absolute, matching the contract `Frame.bounds(of:)`
    /// already exposes to prepaint and paint.
    ///
    /// **The invalidation contract (ruling SA-H).** Measurements are cached for
    /// this call only, keyed by node and proposal, in a `NativeLayoutRun` that
    /// is created here and marked inactive on return. Nothing survives into
    /// another call, another frame or a `reset(generation:)`, so invalidation
    /// is by construction and there are no dirty flags. That deliberately
    /// diverges from SwiftUI, whose memo survives passes (probes F and G).
    /// Within the call each `(node, proposal)` body runs at most once.
    ///
    /// **Holds `isLayingOut` for its whole body** (ruling SA-I), so a measure
    /// closure or custom layout that restyles, registers into, resets or
    /// re-lays-out this tree traps, and so does a rect written from inside
    /// measurement. A rect written from a custom `placeSubviews` is NOT checked.
    ///
    /// **Validated at three checkpoints** (ruling SA-J): a NaN proposal traps
    /// at every measurement's entry, a NaN measurement at its exit, and a
    /// non-finite rect before it is stored, `bounds` included. A measurement
    /// may be infinite; a stored rect may not; nothing may be NaN. Recursion
    /// deeper than `NativeLayoutRun.maxDepth` native levels traps with the node
    /// named (ruling SA-L). The work done is left in `lastNativeLayoutWork`.
    @discardableResult
    public func computeNativeLayout(root: LayoutNodeID, proposal: ProposedSize,
                                    in bounds: LayoutRect) -> LayoutMeasurement {
        runNativeLayout(root: root, proposal: proposal) { _ in bounds }
    }

    /// Measures `root` at `proposal` and places it CENTRED in `container` at its
    /// own answer, in one native run (ruling CN-J, probe R1/R2: a hosting view
    /// proposes its bounds and centres the root's answer; a greedy root fills,
    /// R control). `Frame.computeRootLayout` calls this for a native window
    /// root; `computeNativeLayout(root:proposal:in:)` keeps placing at the
    /// caller's bounds.
    ///
    /// The same run, bracket, checkpoints and work record as
    /// `computeNativeLayout(root:proposal:in:)`, because both entries are one
    /// implementation, `runNativeLayout`, differing only in the bounds they
    /// place at (so the tests of either entry's bracket pin both). An infinite
    /// answer traps at checkpoint 3, as a rect built from it would anywhere
    /// else.
    @discardableResult
    public func computeNativeLayout(root: LayoutNodeID, proposal: ProposedSize,
                                    centredIn container: LayoutRect) -> LayoutMeasurement {
        runNativeLayout(root: root, proposal: proposal) { answer in
            LayoutRect(x: container.x + (container.width - answer.size.width) / 2,
                       y: container.y + (container.height - answer.size.height) / 2,
                       width: answer.size.width, height: answer.size.height)
        }
    }

    /// The one implementation of both `computeNativeLayout` entries: the
    /// `isLayingOut` bracket (SA-I), one `NativeLayoutRun` marked inactive on
    /// return (SA-H), measurement of `root` at `proposal`, placement at the
    /// bounds `placement` derives from that answer with `proposal` as the
    /// root's placement proposal (probe R1: the root's child is proposed only
    /// the host's size), rounding, and the work record (SA-M).
    private func runNativeLayout(root: LayoutNodeID, proposal: ProposedSize,
                                 placement: (LayoutMeasurement) -> LayoutRect) -> LayoutMeasurement {
        beginLayout()
        defer { endLayout() }
        let run = NativeLayoutRun(tree: self, cacheHint: computeCacheHint)
        activeNativeRun = run
        defer {
            run.isActive = false
            activeNativeRun = nil
            lastNativeLayoutWork = run.work
            lastNativeLayoutDeepestLevel = run.deepestLevel
            computeCacheHint = run.cache.count
        }
        prepareMemo(run: run, root: root)
        // `VF-B`: a run owns the choices of its own subtree (a frame runs several roots over one tree).
        if !fitChoices.isEmpty { for index in preorder(root) { fitChoices[index] = nil } }
        let result = measureNative(root, proposal: proposal, run: run)
        let bounds = placement(result)
        if placeFromMemo(root, proposal: proposal, bounds: bounds, run: run) {
            roundNativeStoredRects(root)
            return result
        }
        placeNative(root, in: bounds, proposal: proposal, run: run)
        recordPlacement(root, proposal: proposal, bounds: bounds, run: run)
        roundNativeStoredRects(root)
        return result
    }

    /// Measures one all-native subtree and writes nothing: no rect, no measured
    /// width (ruling SA-H clause 4).
    ///
    /// The contract's "measurement never writes a rect" needs an entry point
    /// that does nothing else, and this is it. Same run lifetime, the same
    /// `isLayingOut` bracket, the same checkpoints 1 and 2 and depth guard as
    /// `computeNativeLayout`, and it too leaves its work in
    /// `lastNativeLayoutWork`.
    ///
    /// `package` so `MetalUI`'s window sizing can ask the root its limits
    /// (ruling `SV-L` item 2: the answer at a zero proposal is
    /// `.contentMinSize`'s minimum, at an infinite one `.contentSize`'s
    /// maximum), **before** the frame's real layout so `lastNativeLayoutWork`
    /// still reads the real run's work.
    package func measureNativeLayout(root: LayoutNodeID, proposal: ProposedSize) -> LayoutMeasurement {
        beginLayout()
        defer { endLayout() }
        let run = NativeLayoutRun(tree: self, cacheHint: measureCacheHint)
        activeNativeRun = run
        defer {
            run.isActive = false
            activeNativeRun = nil
            lastNativeLayoutWork = run.work
            lastNativeLayoutDeepestLevel = run.deepestLevel
            measureCacheHint = run.cache.count
        }
        prepareMemo(run: run, root: root)
        return measureNative(root, proposal: proposal, run: run)
    }

    /// The node's children, in registration order.
    public func children(_ id: LayoutNodeID) -> [LayoutNodeID] { childLists[slot(id)] }
    /// The node's root-absolute rect from the last layout run.
    public func layout(_ id: LayoutNodeID) -> LayoutRect { layouts[slot(id)] }

    /// A hash of the root-absolute rect and the unrounded measured width of every node at or
    /// under `roots`, and how many nodes that is (retained subtrees, `SB-F`): what a replayed
    /// prepaint and paint read of the tree besides the roots' own rects. **`package`**: not API.
    package func subtreeSignature(of roots: [LayoutNodeID]) -> (hash: Int, count: Int) {
        var hasher = Hasher()
        var stack = roots.map { slot($0) }
        var count = 0
        while let index = stack.popLast() {
            let rect = layouts[index]
            hasher.combine(rect.x); hasher.combine(rect.y)
            hasher.combine(rect.width); hasher.combine(rect.height)
            hasher.combine(measuredWidths[index])
            count += 1
            if !fitChoices.isEmpty, case .firstFitting? = nativeNodes[index] {   // `VF-H`: the choice, and only its subtree
                guard let choice = fitChoices[index] else { continue }
                hasher.combine(choice)
                stack.append(childLists[index][choice].index)
                continue
            }
            for child in childLists[index] { stack.append(child.index) }
        }
        return (hasher.finalize(), count)
    }
    /// ``subtreeSignature(of:)`` with every node's origin taken relative to `origin` (the first top node's, `FS-D`): the
    /// hash of the subtree's **shape**, equal for the same subtree laid out anywhere, so a retained occurrence that only
    /// moved can be told from one that changed. Widths, heights and the unrounded measured widths are as before.
    /// **`package`**: not API.
    package func subtreeSignature(of roots: [LayoutNodeID], relativeTo origin: (x: Double, y: Double)) -> (hash: Int, count: Int) {
        let both = subtreeSignatures(of: roots, relativeTo: origin)
        return (both.relative, both.count)
    }

    /// Both signatures in one walk: the absolute one ``subtreeSignature(of:)`` returns and the relative one
    /// ``subtreeSignature(of:relativeTo:)`` returns (the retained key reads both every frame). **`package`**.
    package func subtreeSignatures(of roots: [LayoutNodeID], relativeTo origin: (x: Double, y: Double))
        -> (absolute: Int, relative: Int, count: Int) {
        var absolute = Hasher(), relative = Hasher()
        var stack = roots.map { slot($0) }
        var count = 0
        while let index = stack.popLast() {
            let rect = layouts[index]
            absolute.combine(rect.x); absolute.combine(rect.y)
            absolute.combine(rect.width); absolute.combine(rect.height)
            absolute.combine(measuredWidths[index])
            relative.combine(rect.x - origin.x); relative.combine(rect.y - origin.y)
            relative.combine(rect.width); relative.combine(rect.height)
            relative.combine(measuredWidths[index])
            count += 1
            if !fitChoices.isEmpty, case .firstFitting? = nativeNodes[index] {   // `VF-H`: the choice, and only its subtree
                guard let choice = fitChoices[index] else { continue }
                absolute.combine(choice); relative.combine(choice)
                stack.append(childLists[index][choice].index)
                continue
            }
            for child in childLists[index] { stack.append(child.index) }
        }
        return (absolute.finalize(), relative.finalize(), count)
    }

    /// Stores a node's root-absolute rect.
    ///
    /// Traps while a native measurement body is running (ruling SA-H clause 4):
    /// measurement never writes a rect. Placement, including a custom layout's
    /// `placeSubviews`, is not checked, because the kernel's own placement
    /// writes through here.
    public func setLayout(_ id: LayoutNodeID, _ r: LayoutRect) {
        precondition((activeNativeRun?.measureDepth ?? 0) == 0,
                     "setLayout called during native measurement — measurement never writes a rect (SA-H)")
        layouts[slot(id)] = r
    }

    /// The node's width **before `roundStoredRects` rounded it**, and the only
    /// number a phase after layout can use to ask the question layout asked.
    ///
    /// **This is the fix for what CLAUDE.md carried as divergence 8**, and the
    /// distinction it turns on is narrow enough to lose. `roundLayout` stores
    /// `round(x + w) - round(x)`, which keeps every boundary closed on its
    /// parent — that is the property the corpus depends on and it is not in
    /// question. But the number it stores lands *below* `w` about half the
    /// time, and a measured leaf that re-derives its own content from the
    /// stored width is then answering a **different** question from the one its
    /// measure function was given. Measured on `"Count N"` at 22pt: at the
    /// unrounded width every count typesets to one line, and at `floor` of it
    /// every count typesets to two.
    ///
    /// **Written for every node and read by exactly one**, `Text.paint`. It is
    /// not `private` to the text path because `roundStoredRects` is the only
    /// place the pre-rounding value still exists, and that is a tree-wide walk;
    /// a leaf-only store would have to be special-cased there for no gain.
    ///
    /// **Do not paint at this width's ORIGIN.** Only the width is recorded, and
    /// deliberately: a fractional origin is what `roundLayout` exists to
    /// eliminate, and reintroducing one would put glyphs on half-pixels. What
    /// this buys back is the sub-point the *width* lost, which is the whole
    /// defect.
    public func measuredWidth(_ id: LayoutNodeID) -> Double { measuredWidths[slot(id)] }

    func setMeasuredWidth(_ id: LayoutNodeID, _ w: Double) { measuredWidths[slot(id)] = w }

    /// Drop every node but keep the allocated capacity, under a **new**
    /// generation.
    ///
    /// **No production code calls this** — `grep -rn "\.reset(" Sources/` finds
    /// only the precondition's own message string. The element pipeline was
    /// expected to reset the tree each frame; `Frame` allocates a fresh
    /// `LayoutTree` per frame instead, which is spec §4.1's model and needs no
    /// reuse. The capacity-reuse path is therefore exercised by
    /// `LayoutTreeTests` alone. Those four guards are kept deliberately: they
    /// pin the contract for whoever does call it, and the contract is ruling
    /// C-3's, which is the one this repo has already been bitten by. Carried in
    /// CLAUDE.md's inert-API table.
    ///
    /// The parameter is not a convenience: reuse without it is exactly ruling
    /// C-3's hazard. Ids minted before the reset stay in whatever the caller
    /// kept them in, and after a reset the array they index has been refilled
    /// with unrelated nodes — smaller and the read traps, larger or equal and it
    /// silently returns a different node's rect. Requiring a strictly greater
    /// generation makes every such id detectably stale.
    ///
    /// **Traps while either engine is laying the tree out** (ruling SA-I): it
    /// would empty the arrays the run is indexing, and the run would then die
    /// on the next stale-id read with a message about neither.
    public func reset(generation: UInt64) {
        precondition(!isLayingOut, "reset(generation:) called while layout is running (SA-I)")
        precondition(generation > self.generation,
                     """
                     LayoutTree.reset(generation: \(generation)) does not advance past \
                     \(self.generation): ids minted before the reset would stay valid and \
                     silently address different nodes (ruling C-3)
                     """)
        self.generation = generation
        childLists.removeAll(keepingCapacity: true)
        layouts.removeAll(keepingCapacity: true)
        measuredWidths.removeAll(keepingCapacity: true)
        nativeNodes.removeAll(keepingCapacity: true)
        leafKeys.removeAll(keepingCapacity: true)
        spacerAxes.removeAll(keepingCapacity: true)
        spacingMarks.removeAll(keepingCapacity: true)
        nativeParents.removeAll(keepingCapacity: true)
        safeAreaTable = nil
        fitChoices.removeAll(keepingCapacity: true)
        gridRowTokens.removeAll(keepingCapacity: true)
        gridRowAlignments.removeAll(keepingCapacity: true)
        gridCellColumns.removeAll(keepingCapacity: true)
        gridCellAnchors.removeAll(keepingCapacity: true)
        gridCellColumnAlignments.removeAll(keepingCapacity: true)
        gridCellUnsizedAxes.removeAll(keepingCapacity: true)
        placementRoots.removeAll(keepingCapacity: true)
        rightToLeftNodes.removeAll(keepingCapacity: true)
    }

    /// The storage index for `id`, after checking it belongs to this tree.
    ///
    /// Every accessor above goes through here, so there is one place the rule
    /// lives and one place to mutate when testing that it fires.
    private func slot(_ id: LayoutNodeID) -> Int {
        precondition(isCurrent(id),
                     """
                     LayoutNodeID from generation \(id.generation) used against a LayoutTree \
                     at generation \(generation) — the id outlived the tree that issued it \
                     (ruling C-3)
                     """)
        return id.index
    }

    /// The storage index of `id` in this tree (a graft's bookkeeping, `RK-B`): checked like every accessor.
    package func nodeIndex(of id: LayoutNodeID) -> Int { slot(id) }

    /// The id of the node at storage index `index` of this tree (a graft's bookkeeping, `RK-B`).
    package func nodeID(atIndex index: Int) -> LayoutNodeID {
        precondition(index >= 0 && index < childLists.count, "node index out of range")
        return LayoutNodeID(generation: generation, index: index)
    }

    /// Records `parent` as each child's parent, trapping on a child that
    /// already has one (ruling CN-L, `MC-G` hole 4): the same node registered
    /// under two native parents, or listed twice in one. SwiftUI has no
    /// spelling for either (a view value has no node id); the kernel would lay
    /// the node out once, where its LAST placement puts it, leaving the other
    /// slot empty. Called by every native registrar with children, after
    /// `appendNode`, so a trap here leaves a placeholder row behind in a
    /// process that is ending.
    private func recordParent(_ parent: LayoutNodeID, of children: [LayoutNodeID]) {
        for child in children {
            precondition(nativeParents[child.index] == nil,
                         "native layout node \(child.index) registered under a second parent (node \(parent.index)) — one node, one slot (MC-G hole 4, ruling CN-L)")
            nativeParents[child.index] = parent.index
        }
    }

    private func nativeNode(_ id: LayoutNodeID) -> NativeNode {
        let index = slot(id)
        guard let node = nativeNodes[index] else {
            // Unreachable since stage 9 (`LR-FC` item 3): every registrar that
            // appends a node records its kernel case.
            preconditionFailure("layout node \(index) has no kernel case")
        }
        return node
    }

    /// One node's answer to one proposal, memoized in `run` (ruling SA-H).
    ///
    /// Internal rather than private so subview proxies (`ProposalLayout.swift`)
    /// measure through the same cache. `run.measureDepth` is raised around
    /// every body, built-in or custom, so a `PlacementSubview` used from inside
    /// any measurement traps (ruling SA-C), and so does `setLayout` (ruling
    /// SA-H clause 4).
    ///
    /// **Entered in the depth guard before anything else** (ruling SA-L), a
    /// cache hit included, and left on return. **Checkpoint 1** traps on a NaN
    /// proposal axis before the lookup, so the key never holds a NaN (SA-H
    /// clause 3). **Checkpoint 2** traps on a NaN size or baseline after the
    /// body, before the answer is cached; an infinite answer passes (ruling
    /// SA-J). Every lookup counts a hit or a miss, and every leaf closure or
    /// custom `sizeThatFits` counts a call (ruling SA-M).
    func measureNative(_ id: LayoutNodeID, proposal: ProposedSize,
                       run: NativeLayoutRun)
        -> LayoutMeasurement {
        run.enter(id)
        defer { run.leave() }
        precondition(!(proposal.width?.isNaN ?? false) && !(proposal.height?.isNaN ?? false),
                     "native layout received a NaN proposal \(proposal) at node \(id) (SA-J)")
        let key = NativeMeasurementKey(id: id, proposal: proposal)
        if let cached = run.cache[key] {
            run.work.cacheHits += 1
            if run.footprintDepth > 0, let memo = run.memo, run.memoSuspended == 0, let signature = memo.signatures[id.index] {
                run.footprintLog.measures.append(LayoutMemo.MeasureKey(signature: signature, proposal: proposal))
            }
            return cached
        }
        // The layout memo (`IV-E` (M)): a keyed subtree equal to one measured
        // before answers without descending. A hit is not a cache miss.
        var memoSignature: LayoutSignature?
        if let memo = run.memo, run.memoSuspended == 0, let signature = memo.signatures[id.index] {
            if run.footprintDepth > 0 { run.footprintLog.measures.append(LayoutMemo.MeasureKey(signature: signature, proposal: proposal)) }
            if let hit = memo.lookup(signature, proposal) {
                run.work.memoHits += 1
                if memo.verifies { verifyMemoHit(id, proposal: proposal, expected: hit, run: run) }
                run.cache[key] = hit
                return hit
            }
            run.work.memoMisses += 1
            memoSignature = signature
        }
        run.work.cacheMisses += 1

        let result = measureBody(id, proposal: proposal, run: run)
        precondition(!result.size.width.isNaN && !result.size.height.isNaN
                        && !(result.firstBaseline?.isNaN ?? false)
                        && !(result.lastBaseline?.isNaN ?? false),
                     "native layout produced a NaN measurement \(result) at node \(id) (SA-J)")
        run.cache[key] = result
        if let memoSignature { run.memo?.store(memoSignature, proposal, result) }
        return result
    }

    /// Runs one node's measurement body (every node kind), with `measureDepth`
    /// raised around it. The run cache and the memo are the caller's.
    private func measureBody(_ id: LayoutNodeID, proposal: ProposedSize,
                             run: NativeLayoutRun) -> LayoutMeasurement {
        run.measureDepth += 1
        let result: LayoutMeasurement
        switch nativeNode(id) {
        case .leaf(let measure):
            run.work.measureCalls += 1
            result = measure(proposal)
        case .spacer(let minLength):
            // CN-C: 0 on the cross axis of the stack that marked it.
            let mark = spacerAxes[id.index]
            result = LayoutMeasurement(size: SizeD(
                width: mark == .vertical ? 0 : spacerLength(for: proposal.width, minimum: minLength),
                height: mark == .horizontal ? 0 : spacerLength(for: proposal.height, minimum: minLength)
            ))
        case .overlay(let alignment):
            result = measureOverlay(id, alignment: alignment, proposal: proposal, run: run)
        case .overlayAttachment:
            let child = measureNative(children(id)[0], proposal: proposal, run: run)
            _ = measureNative(children(id)[1],
                              proposal: ProposedSize(width: child.size.width, height: child.size.height),
                              run: run)
            result = child
        case .frame(let width, let height, let minWidth, let idealWidth, let maxWidth, let minHeight, let idealHeight, let maxHeight, let alignment):
            let childProposal = ProposedSize(width: framedProposal(proposal.width, fixed: width, ideal: idealWidth, min: minWidth, max: maxWidth),
                                             height: framedProposal(proposal.height, fixed: height, ideal: idealHeight, min: minHeight, max: maxHeight))
            let child = measureNative(children(id)[0], proposal: childProposal, run: run)
            let frameWidth = framedSize(child.size.width, proposal: proposal.width,
                                        fixed: width, ideal: idealWidth, min: minWidth, max: maxWidth)
            let frameHeight = framedSize(child.size.height, proposal: proposal.height,
                                         fixed: height, ideal: idealHeight, min: minHeight, max: maxHeight)
            // A baseline the shift would make NaN — `(∞ − ∞) × factor`, a greedy
            // frame over an infinite answer — is dropped rather than trapped at
            // checkpoint 2 (ruling TE-X item 6).
            let shift = (frameHeight - child.size.height) * alignment.verticalFactor
            result = LayoutMeasurement(
                size: SizeD(width: frameWidth, height: frameHeight),
                firstBaseline: child.firstBaseline.map { $0 + shift }.flatMap { $0.isNaN ? nil : $0 },
                lastBaseline: child.lastBaseline.map { $0 + shift }.flatMap { $0.isNaN ? nil : $0 }
            )
        case .padding(let insets):
            let childProposal = paddingProposal(proposal, insets: insets)
            let child = measureNative(children(id)[0], proposal: childProposal, run: run)
            // Clamped at 0 per axis, as SwiftUI's response is: −15 on 20 answers
            // 0, and leading −30 / trailing 5 on 20 answers 0×20 (P2, P2b;
            // ruling SA-K item 3). Unchanged for non-negative insets over a
            // non-negative child.
            result = LayoutMeasurement(
                size: SizeD(width: Swift.max(0, child.size.width + insets.left + insets.right),
                            height: Swift.max(0, child.size.height + insets.top + insets.bottom)),
                firstBaseline: child.firstBaseline.map { $0 + insets.top },
                lastBaseline: child.lastBaseline.map { $0 + insets.top }
            )
        case .fixedSize(let horizontal, let vertical):
            result = measureNative(children(id)[0],
                                   proposal: fixedSizeProposal(proposal,
                                                               horizontal: horizontal,
                                                               vertical: vertical),
                                   run: run)
        case .aspectRatio(let ratio, let contentMode):
            // CN-G: the child's answer to the ratio-shaped proposal.
            let child = children(id)[0]
            result = measureNative(child,
                                   proposal: aspectRatioProposal(proposal, ratio: ratio, child: child,
                                                                 contentMode: contentMode, run: run),
                                   run: run)
        case .layoutPriority:
            result = measureNative(children(id)[0], proposal: proposal, run: run)
        case .firstFitting(let horizontal, let vertical):
            if let chosen = firstFittingCandidate(id, proposal: proposal, horizontal: horizontal,
                                                  vertical: vertical, run: run) {
                result = measureNative(chosen, proposal: proposal, run: run)
            } else {
                result = LayoutMeasurement(size: SizeD(width: 0, height: 0))
            }
        case .scrollViewport(let axis):
            let content = measureNative(children(id)[0],
                                        proposal: scrollContentProposal(for: axis, parent: proposal),
                                        run: run)
            result = LayoutMeasurement(size: scrollViewportSize(axis: axis, proposal: proposal,
                                                                content: content.size))
        case .custom(let layout):
            run.work.measureCalls += 1
            // TE-K item 2 (amended by TE-X item 1): a custom layout reports the
            // baselines its `sizeThatFits` returns — none unless it says so, the
            // nearest `ProposalLayout` has to SwiftUI's `explicitAlignment` — and
            // checkpoint 2 still traps a NaN one (`aNaNCustomMeasurementTraps`).
            result = layout.sizeThatFits(proposal: proposal,
                                         subviews: MeasurementSubviews(run: run, nodes: children(id)))
        case .linearStack(let axis, let spacing, let alignment, let baseline):
            result = measureLinearStack(id, axis: axis, spacing: spacing, alignment: alignment,
                                        baseline: baseline, proposal: proposal, run: run)
        case .grid:
            result = measureGrid(id, proposal: proposal, run: run)
        }
        run.measureDepth -= 1
        return result
    }

    /// Stores `id` at `bounds` and places its subtree.
    ///
    /// **Entered in the depth guard** like `measureNative`, on the same counter,
    /// so the guard tracks the real stack across placement and the measurement
    /// it calls (ruling SA-L). **Checkpoint 3** traps on any non-finite field
    /// of `bounds` before it is stored: root bounds, a proxy's position and a
    /// child's infinite answer all arrive here (ruling SA-J). Negative widths
    /// and heights pass.
    private func placeNative(_ id: LayoutNodeID, in bounds: LayoutRect,
                             proposal: ProposedSize,
                             run: NativeLayoutRun) {
        run.enter(id)
        defer { run.leave() }
        precondition(bounds.x.isFinite && bounds.y.isFinite
                        && bounds.width.isFinite && bounds.height.isFinite,
                     "native layout would store a non-finite rect \(bounds) at node \(id) (SA-J)")
        setLayout(id, bounds)
        // `SB-AD`: a marked root in the place and at the proposal of an earlier placement is
        // restored from it; otherwise it is placed below and stored on the way out.
        var recording: LayoutMemo.PlacementKey?
        var footprintMark = (measures: 0, placements: 0)
        // `UK-H`: with a safe-area table no placement is restored from the memo, which would skip the table entries the
        // layouts below write (a nil test, inside the guard a desktop frame already takes).
        if !placementRoots.isEmpty, placementRoots.contains(id.index), safeAreaTable == nil {
            switch subtreePlacement(id, proposal: proposal, bounds: bounds, run: run) {
            case .restored: return
            case .record(let key):
                recording = key
                footprintMark = (run.footprintLog.measures.count, run.footprintLog.placements.count)
                run.footprintDepth += 1
            case .none: break
            }
        }
        defer {
            if let recording, let memo = run.memo {
                run.footprintDepth -= 1
                let footprint = run.takeFootprint(since: footprintMark)
                let order = preorder(id)
                let placed = order.map { layouts[$0] }
                let choices = fitChoicesRecord(order)
                memo.storePlacement(recording, placed, footprint: footprint, choices: choices)
                if !holdsCustomLayout(order) {
                    memo.storePlacementTranslated(recording, bounds: bounds, placed, footprint: footprint, choices: choices)
                }
                if run.footprintDepth > 0 { run.footprintLog.placements.append(recording) }
            }
        }
        // `LD-A`: a node registered under a right-to-left environment reflects each child's rect about the
        // middle of its own bounds. One `isEmpty` per placed node in a left-to-right tree.
        let flip = !rightToLeftNodes.isEmpty && rightToLeftNodes.contains(id.index)
        func place(_ child: LayoutNodeID, _ rect: LayoutRect, _ childProposal: ProposedSize) {
            placeNative(child, in: flip ? Self.mirroredChildRect(rect, within: bounds) : rect,
                        proposal: childProposal, run: run)
        }
        switch nativeNode(id) {
        case .leaf, .spacer:
            return
        case .custom(let layout):
            placeCustom(id, layout: layout, in: bounds, proposal: proposal, flip: flip, run: run)
        case .overlay(let alignment):
            // CN-E (amended, critic round 1): every child is placed at a
            // proposal equal to the ZStack's OWN size B — its stored bounds,
            // which its parent placed at its answer — re-measured there, and
            // aligned within the UNION U of those answers, U at the ZStack's
            // origin (probe Z1: at 60×40 the ZStack answers 30×20 and a
            // half-width child placed at 30×20 sits at (2.5, 5) inside a 20×20
            // union; Z4, Q2, A5, A5n, X12). A kernel caller placing a ZStack in
            // bounds larger than its answer therefore puts U at the bounds'
            // origin, not centred in them.
            let own = ProposedSize(width: bounds.width, height: bounds.height)
            let nodes = children(id)
            let answers = nodes.map { measureNative($0, proposal: own, run: run).size }
            let union = answers.reduce(SizeD.zero) {
                SizeD(width: max($0.width, $1.width), height: max($0.height, $1.height))
            }
            for (child, answer) in zip(nodes, answers) {
                place(child,
                      LayoutRect(x: bounds.x + (union.width - answer.width) * alignment.horizontalFactor,
                                 y: bounds.y + (union.height - answer.height) * alignment.verticalFactor,
                                 width: answer.width, height: answer.height),
                      own)
            }
        case .overlayAttachment(let alignment):
            let primary = children(id)[0]
            let overlay = children(id)[1]
            let primaryMeasurement = measureNative(primary, proposal: proposal, run: run)
            place(primary, bounds, proposal)
            let overlayProposal = ProposedSize(width: primaryMeasurement.size.width,
                                               height: primaryMeasurement.size.height)
            let overlayMeasurement = measureNative(overlay, proposal: overlayProposal, run: run)
            place(overlay,
                  LayoutRect(x: bounds.x + (bounds.width - overlayMeasurement.size.width) * alignment.horizontalFactor,
                             y: bounds.y + (bounds.height - overlayMeasurement.size.height) * alignment.verticalFactor,
                             width: overlayMeasurement.size.width, height: overlayMeasurement.size.height),
                  overlayProposal)
        case .frame(let width, let height, let minWidth, let idealWidth, let maxWidth, let minHeight, let idealHeight, let maxHeight, let alignment):
            let childProposal = ProposedSize(width: framedProposal(proposal.width, fixed: width, ideal: idealWidth, min: minWidth, max: maxWidth),
                                             height: framedProposal(proposal.height, fixed: height, ideal: idealHeight, min: minHeight, max: maxHeight))
            let child = children(id)[0]
            var placedProposal = childProposal
            var measurement = measureNative(child, proposal: childProposal, run: run)
            // `SA-V`: an axis that was measured at no proposal, under a maximum, whose child answered more than the frame was
            // placed in (the maximum clamped it) is re-measured at the placed extent and the child placed at that answer,
            // so the content is capped, not centred at its own size. Nothing else re-measures: a child that fits, a minimum
            // alone and a fixed size keep the one measure.
            let overflowsWidth = proposal.width == nil && width == nil && maxWidth != nil
                && measurement.size.width > bounds.width
            let overflowsHeight = proposal.height == nil && height == nil && maxHeight != nil
                && measurement.size.height > bounds.height
            if overflowsWidth || overflowsHeight {
                if overflowsWidth { placedProposal.width = bounds.width }
                if overflowsHeight { placedProposal.height = bounds.height }
                measurement = measureNative(child, proposal: placedProposal, run: run)
            }
            place(child,
                  LayoutRect(x: bounds.x + (bounds.width - measurement.size.width) * alignment.horizontalFactor,
                             y: bounds.y + (bounds.height - measurement.size.height) * alignment.verticalFactor,
                             width: measurement.size.width, height: measurement.size.height),
                  placedProposal)
        case .padding(let insets):
            // `SA-N` item 4 (ruling `LR-AU`; stage-2 probe revision 4, group N):
            // SwiftUI places a padded child at the padding's origin plus the
            // leading and top insets, at the CHILD's own answer — never at the
            // padding's rect minus its insets. The two rules agree whenever the
            // padding's rect is its own answer and nothing clamps (N2); they part
            // when the response clamps (N1: a −15 pad answers 0×0 and the child
            // is still 20×20, not 30×30) or when a caller places the padding in
            // bounds of its own choosing.
            let childProposal = paddingProposal(proposal, insets: insets)
            let child = children(id)[0]
            let measurement = measureNative(child, proposal: childProposal, run: run)
            place(child,
                  LayoutRect(x: bounds.x + insets.left,
                             y: bounds.y + insets.top,
                             width: measurement.size.width,
                             height: measurement.size.height),
                  childProposal)
        case .fixedSize(let horizontal, let vertical):
            let childProposal = fixedSizeProposal(proposal, horizontal: horizontal,
                                                  vertical: vertical)
            let child = children(id)[0]
            let measurement = measureNative(child, proposal: childProposal, run: run)
            place(child,
                  LayoutRect(x: bounds.x, y: bounds.y,
                             width: measurement.size.width, height: measurement.size.height),
                  childProposal)
        case .aspectRatio(let ratio, let contentMode):
            let child = children(id)[0]
            let childProposal = aspectRatioProposal(proposal, ratio: ratio, child: child,
                                                    contentMode: contentMode, run: run)
            let measurement = measureNative(child, proposal: childProposal, run: run)
            place(child,
                  LayoutRect(x: bounds.x, y: bounds.y,
                             width: measurement.size.width, height: measurement.size.height),
                  childProposal)
        case .layoutPriority:
            let child = children(id)[0]
            _ = measureNative(child, proposal: proposal, run: run)
            place(child, bounds, proposal)
        case .firstFitting(let horizontal, let vertical):
            // `VF-B`: only the chosen candidate is placed, in the node's own bounds at the whole proposal; the
            // others keep their zero rects. The choice is recorded for `applyFitChoices` and for a memo record.
            guard let chosen = firstFittingCandidate(id, proposal: proposal, horizontal: horizontal,
                                                     vertical: vertical, run: run) else { return }
            fitChoices[id.index] = children(id).firstIndex(of: chosen)
            _ = measureNative(chosen, proposal: proposal, run: run)
            place(chosen, bounds, proposal)
        case .scrollViewport(let axis):
            let child = children(id)[0]
            let childProposal = scrollContentProposal(for: axis, parent: proposal)
            let measurement = measureNative(child, proposal: childProposal, run: run)
            // `ScrollView([])` (probe `L3`): nothing scrolls, so the content is the viewport's size, not its own.
            let size = axis == .neither ? SizeD(width: bounds.width, height: bounds.height) : measurement.size
            if let table = safeAreaTable, var lines = safeAreaLines(for: id) {   // `UK-H`, probe `IOS-A10`
                // The scroller turns its scroll-axis safe area into its own content inset: its content touches no safe line
                // on that axis (a row's background does not grow, a proxy reports 0), and the cross axis is passed on.
                switch axis {
                case .vertical: lines.top = -.infinity; lines.bottom = -.infinity
                case .horizontal: lines.left = -.infinity; lines.right = -.infinity
                case .both: lines = SafeAreaLines(top: -.infinity, left: -.infinity, bottom: -.infinity, right: -.infinity)
                case .neither: break
                }
                table.lines[child.index] = lines
            }
            place(child,
                  LayoutRect(x: bounds.x, y: bounds.y, width: size.width, height: size.height),
                  childProposal)
        case .linearStack(let axis, let spacing, let alignment, let baseline):
            // CN-E: at a nil cross proposal the stack reports its first-pass
            // answers (measurement) but places after re-running the
            // distribution at its own measured cross size (probe Q1, X10,
            // X11, G17, G21).
            var solveProposal = proposal
            switch axis {
            case .horizontal where proposal.height == nil:
                solveProposal = ProposedSize(width: proposal.width,
                                             height: measureNative(id, proposal: proposal, run: run).size.height)
            case .vertical where proposal.width == nil:
                solveProposal = ProposedSize(width: measureNative(id, proposal: proposal, run: run).size.width,
                                             height: proposal.height)
            default:
                break
            }
            let solution = solveLinearStack(id, axis: axis, spacing: spacing, baseline: baseline,
                                            proposal: solveProposal, run: run)
            let gaps = stackGaps(id, axis: axis, spacing: spacing)
            // TE-K item 3: by a baseline, each child's guide on the largest one,
            // from the stack's top edge — the offsets `measureLinearStack` read.
            let crossOffsets = baseline.map { baselineOffsets(solution.answers, $0) }
            var cursor = axis == .horizontal ? bounds.x : bounds.y
            for (index, child) in children(id).enumerated() {
                let answer = solution.answers[index].size
                let childBounds: LayoutRect
                switch axis {
                case .horizontal:
                    childBounds = LayoutRect(x: cursor,
                                             y: bounds.y + (crossOffsets?[index]
                                                ?? (bounds.height - answer.height) * alignment.verticalFactor),
                                             width: answer.width, height: answer.height)
                    cursor += answer.width + (index < gaps.count ? gaps[index] : 0)
                case .vertical:
                    childBounds = LayoutRect(x: bounds.x + (bounds.width - answer.width) * alignment.horizontalFactor,
                                             y: cursor,
                                             width: answer.width, height: answer.height)
                    cursor += answer.height + (index < gaps.count ? gaps[index] : 0)
                }
                place(child, childBounds, solution.proposals[index])
            }
        case .grid:
            placeGrid(id, in: bounds, proposal: proposal, flip: flip, run: run)
        }
    }

    /// `rect` reflected about the vertical axis through the middle of `bounds` (`LD-A`): the one
    /// mapping every mirrored placement goes through. `x' = 2·b.x + b.width − x − width`.
    private static func mirroredChildRect(_ rect: LayoutRect, within bounds: LayoutRect) -> LayoutRect {
        LayoutRect(x: 2 * bounds.x + bounds.width - rect.x - rect.width, y: rect.y,
                   width: rect.width, height: rect.height)
    }

    /// Places a `ProposalLayout` node's children (ruling SA-E).
    ///
    /// `placeSubviews` only records placements; each child's subtree is placed
    /// here, once, after it returns, in index order. A recorded child is stored
    /// at its answer to the record's proposal, offset from the record's
    /// position by the anchor's factors times that answer; an unrecorded child
    /// is measured at the parent's proposal and centred in `bounds` (probe I2).
    private func placeCustom(_ id: LayoutNodeID, layout: any ProposalLayout,
                             in bounds: LayoutRect, proposal: ProposedSize, flip: Bool,
                             run: NativeLayoutRun) {
        let nodes = children(id)
        let records = NativePlacementRecords(count: nodes.count)
        let token = run.nextPlacementToken
        run.nextPlacementToken += 1
        let enclosing = run.activePlacement
        run.activePlacement = token
        layout.placeSubviews(in: bounds, proposal: proposal,
                             subviews: PlacementSubviews(run: run, nodes: nodes, token: token,
                                                         records: records))
        run.activePlacement = enclosing

        for (index, child) in nodes.enumerated() {
            if let record = records.records[index] {
                let size = measureNative(child, proposal: record.proposal, run: run).size
                let rect = LayoutRect(x: record.position.x - record.anchor.horizontalFactor * size.width,
                                      y: record.position.y - record.anchor.verticalFactor * size.height,
                                      width: size.width, height: size.height)
                placeNative(child, in: flip ? Self.mirroredChildRect(rect, within: bounds) : rect,
                            proposal: record.proposal, run: run)
            } else {
                let size = measureNative(child, proposal: proposal, run: run).size
                let rect = LayoutRect(x: bounds.x + (bounds.width - size.width) * 0.5,
                                      y: bounds.y + (bounds.height - size.height) * 0.5,
                                      width: size.width, height: size.height)
                placeNative(child, in: flip ? Self.mirroredChildRect(rect, within: bounds) : rect,
                            proposal: proposal, run: run)
            }
        }
    }

    private func scrollContentProposal(for axis: ScrollViewportAxes, parent: ProposedSize) -> ProposedSize {
        switch axis {
        case .horizontal: ProposedSize(width: nil, height: parent.height)
        case .vertical: ProposedSize(width: parent.width, height: nil)
        case .both: ProposedSize(width: nil, height: nil)
        case .neither: parent
        }
    }

    /// The viewport's answer (ruling CN-M, probe SC1/SC2/SC4): its proposal on
    /// the scrolling axis (`resolvedViewportDimension`), and the CONTENT's
    /// answer on the other — SC2 `.vertical` over 50×30 at 100×100 answers
    /// 50×100, SC4 over 500×500 answers 500×100.
    private func scrollViewportSize(axis: ScrollViewportAxes, proposal: ProposedSize, content: SizeD) -> SizeD {
        switch axis {
        case .vertical:
            SizeD(width: content.width,
                  height: resolvedViewportDimension(proposal.height, content: content.height))
        case .horizontal:
            SizeD(width: resolvedViewportDimension(proposal.width, content: content.width),
                  height: content.height)
        case .both, .neither:   // `XS-B`: the proposal on both axes, the content's answer where there is none (probe `L1a`, `L2a`, `L2b`, `L3`)
            SizeD(width: resolvedViewportDimension(proposal.width, content: content.width),
                  height: resolvedViewportDimension(proposal.height, content: content.height))
        }
    }

    /// One viewport axis: the proposal when there is one — ∞ included (probe
    /// SC1 at ∞×∞; ruling CN-F) — else the content's answer.
    private func resolvedViewportDimension(_ proposal: Double?, content: Double) -> Double {
        guard let proposal else { return content }
        return proposal
    }

    /// Marks every spacer `id` reaches with `axis` (ruling CN-C), called by
    /// `newNativeLinearStack` for each child at registration. The walk goes
    /// through `layoutPriority`, `padding`, `frame`, `fixedSize`,
    /// `aspectRatio` (K2b, K2g/K2i, K2d, SP19, SP20) and BOTH children of an
    /// overlay attachment (X8's primary, K2e's overlay content), and stops at
    /// anything else: a `ZStack` (`overlay`, K2a), a nested linear stack
    /// (SP18b, whose own marks stand), a scroll viewport, a custom layout, a
    /// grid (GR-R, probe GE29 vs GE30) or a leaf. A spacer keeps the first mark
    /// it gets, which is its nearest stack's: an inner stack registers before
    /// the stack that contains it.
    private func markSpacers(_ id: LayoutNodeID, axis: ProposalStackAxis) {
        switch nativeNode(id) {
        case .spacer:
            if spacerAxes[id.index] == nil { spacerAxes[id.index] = axis }
        case .layoutPriority, .padding, .frame, .fixedSize, .aspectRatio, .overlayAttachment:
            for child in children(id) { markSpacers(child, axis: axis) }
        case .leaf, .overlay, .linearStack, .scrollViewport, .custom, .firstFitting:
            return
        case .grid:
            // GR-R (GE29 vs GE30): a stack does not mark a Spacer inside a grid.
            return
        }
    }

    /// The gap after each of a linear stack's children but the last (ruling
    /// CN-H): `spacing` for every pair when one is given; otherwise, per pair,
    /// `ProposalSpacing.defaultGap(after:before:axis:)` of the earlier child's
    /// trailing edge and the later child's leading edge: 0 beside a zero-spacing
    /// edge, a text's own gap at a vertical text edge (rulings `DS-E`, `DS-F`),
    /// else `ProposalSpacing.platformDefault`.
    private func stackGaps(_ id: LayoutNodeID, axis: ProposalStackAxis, spacing: Double?) -> [Double] {
        let nodes = children(id)
        guard nodes.count > 1 else { return [] }
        if let spacing { return Array(repeating: spacing, count: nodes.count - 1) }
        let edges = nodes.map { spacingEdges($0, axis: axis) }
        return (1..<nodes.count).map { index in
            ProposalSpacing.defaultGap(after: edges[index - 1].trailing, before: edges[index].leading, axis: axis)
        }
    }

    /// Which of `id`'s edges along `axis` take no default spacing (ruling
    /// CN-H as amended; probe K3 and V groups, every figure at nil×nil between
    /// two 20pt views):
    ///
    /// - a spacer: both, when the stack that marked it (`spacerAxes`, CN-C) is
    ///   along `axis` or no stack marked it (SP2, SP3, K3g, V3); neither when
    ///   a stack across `axis` did (K3h, V1d, V1h, V3h, V7h);
    /// - `layoutPriority`, `frame`, `fixedSize`, `aspectRatio`: the child's
    ///   (K3d, K3b, K3e, K3f, K3q; a fixed-height frame turns a text edge standard, `DS8`);
    /// - an overlay attachment: its PRIMARY's (K3c); a spacer on the content
    ///   side is not seen (K3i);
    /// - `padding`: the child's, on an edge whose inset is exactly 0 (K3a,
    ///   K3o's cross-axis inset, K3q); a non-zero inset gives that edge the
    ///   default again (K3m, K3n, K3p, V6);
    /// - a linear stack along `axis`: its first child's leading edge and its
    ///   last child's trailing edge, whatever its own spacing (V1, V1b, V1c,
    ///   V1e, V1i, V1k);
    /// - a linear stack across `axis`, or a custom layout: an edge is zero if
    ///   it is zero on ANY child (V3b, V3e, V3f, V7, V7b, V7d, V7f, V7i);
    /// - a `ZStack` (`overlay`): an edge is zero only if it is zero on EVERY
    ///   child (K3g, K3l, V7g, V7j, V7k; K3j, K3k with a leaf child);
    /// - any of those three with no children: both (V1f, V1g, V3d, V4, V4b);
    /// - a leaf or a scroll viewport: neither (V8, whatever its content);
    /// - a grid: positional over its cells' stored edges
    ///   (`nativeGridSpacingEdges`; ruling GR-R, probe GE).
    ///
    /// Leading/trailing are left/right for a horizontal stack and top/bottom
    /// for a vertical one, in declaration order; measurement reads no layout direction (a right-to-left
    /// environment reflects the placed rects, `LD-A`).
    ///
    /// **Three kinds of edge** (`DS-G`, probe `DS7`..`DS9`): zero (above), standard, and a text's own
    /// (`SpacingEdge.text`, vertical only: a text beside anything horizontally is 8). A text edge beats a
    /// standard one in a union, the larger font's beats a smaller (`SpacingEdge.acrossUnion`,
    /// `overlayUnion`); a fixed-height frame and a non-zero inset turn the text edges they touch standard
    /// (`DS8`); every other wrapper passes the edge through; an empty text's vertical edge is zero (`DS6`).
    private func spacingEdges(_ id: LayoutNodeID,
                              axis: ProposalStackAxis) -> (leading: SpacingEdge, trailing: SpacingEdge) {
        // A marked node (a text leaf, an opaque control) answers its mark; text edges are vertical only
        // (`DS1`: the horizontal gap is 8 at every size).
        if !spacingMarks.isEmpty, let mark = spacingMarks[id.index] {
            return axis == .vertical ? (mark, mark) : (.standard, .standard)
        }
        switch nativeNode(id) {
        case .spacer:
            let edge: SpacingEdge = (spacerAxes[id.index].map { $0 == axis } ?? true) ? .zero : .standard
            return (edge, edge)
        case .frame(_, let height, _, _, _, _, _, _, _):
            let child = spacingEdges(children(id)[0], axis: axis)
            // A fixed height (`DS8` fixedFrame) gives the vertical edges standard; flexible frames pass.
            guard axis == .vertical, height != nil else { return child }
            return (child.leading.standardisingText, child.trailing.standardisingText)
        case .layoutPriority, .fixedSize, .aspectRatio, .overlayAttachment:
            return spacingEdges(children(id)[0], axis: axis)
        case .padding(let insets):
            let child = spacingEdges(children(id)[0], axis: axis)
            let (leading, trailing) = axis == .horizontal ? (insets.left, insets.right)
                                                          : (insets.top, insets.bottom)
            return (leading == 0 ? child.leading : .standard, trailing == 0 ? child.trailing : .standard)
        case .linearStack(let stackAxis, _, _, _) where stackAxis == axis:
            let nodes = children(id)
            guard let first = nodes.first, let last = nodes.last else { return (.zero, .zero) }
            return (spacingEdges(first, axis: axis).leading, spacingEdges(last, axis: axis).trailing)
        case .firstFitting:
            // `VF-G` (probes `SP1`, `SP2`): the FIRST candidate's edges, whichever is chosen.
            guard let first = children(id).first else { return (.zero, .zero) }
            return spacingEdges(first, axis: axis)
        case .linearStack, .custom:
            let nodes = children(id)
            guard !nodes.isEmpty else { return (.zero, .zero) }
            let edges = unionOperands(nodes, axis: axis).map { spacingEdges($0, axis: axis) }
            return (SpacingEdge.acrossUnion(edges.map(\.leading)), SpacingEdge.acrossUnion(edges.map(\.trailing)))
        case .overlay:
            let edges = unionOperands(children(id), axis: axis).map { spacingEdges($0, axis: axis) }
            return (SpacingEdge.overlayUnion(edges.map(\.leading)), SpacingEdge.overlayUnion(edges.map(\.trailing)))
        case .leaf:
            return (.standard, .standard)
        case .scrollViewport:
            return (.standard, .standard)
        case .grid(let plan):
            // GR-R: positional, over the plan's stored cell edges.
            return nativeGridSpacingEdges(plan, axis: axis)
        }
    }

    /// The children whose edges a union reads along `axis`: a spacer across its stack's axis
    /// (a standard edge alone, K3h), and a zero-by-zero fixed frame (a plain button's strut), add nothing beside another child (probe `DS9b`: `{text; Spacer()}`
    /// reads exactly as a text, `{rect; Spacer(); text}` as `{rect; text}`), so it is left out unless
    /// it is all there is.
    private func unionOperands(_ nodes: [LayoutNodeID], axis: ProposalStackAxis) -> [LayoutNodeID] {
        let others = nodes.filter { !isCrossAxisSpacer($0, axis: axis) }
        return others.isEmpty ? nodes : others
    }

    private func isCrossAxisSpacer(_ id: LayoutNodeID, axis: ProposalStackAxis) -> Bool {
        switch nativeNode(id) {
        case .spacer: return spacerAxes[id.index].map { $0 != axis } ?? false
        case .frame(let width, let height, _, _, _, _, _, _, _) where width == 0 && height == 0:
            // A zero-by-zero fixed frame is no view (a plain `Button`'s strut, `BT1`): it adds no edge beside its label.
            return true
        case .layoutPriority, .fixedSize, .aspectRatio, .frame, .overlayAttachment:
            return isCrossAxisSpacer(children(id)[0], axis: axis)
        default: return false
        }
    }

    /// Whether `id` is a spacer, directly or under any depth of `layoutPriority`
    /// nodes: the public proxies' `isSpacer`. **No built-in reads it** since
    /// ruling CN-B: a spacer takes surplus through its −∞ priority
    /// (`nativeLayoutPriority`), like any other child.
    func isNativeSpacer(_ id: LayoutNodeID) -> Bool {
        switch nativeNode(id) {
        case .spacer:
            return true
        case .layoutPriority:
            return isNativeSpacer(children(id)[0])
        default:
            return false
        }
    }

    /// A spacer's answer on one axis: its minimum at nil, else
    /// `max(minimum, proposal)` — ∞ at ∞, as SwiftUI's spacer answers
    /// (contract probe E; ruling CN-F, which drops the old `isFinite` gate).
    private func spacerLength(for proposal: Double?, minimum: Double) -> Double {
        guard let proposal else { return minimum }
        return Swift.max(minimum, proposal)
    }

    /// One linear stack's children's proposals and answers, and the size it
    /// answers, at `proposal` (ruling CN-B). The one function both
    /// `measureNative` and `placeNative` call, so what a stack reports and
    /// where it places cannot disagree at one proposal.
    ///
    /// - **Nil or infinite main proposal:** every child is offered that value
    ///   with the stack's cross proposal, and nothing is distributed (G7, G8).
    /// - **Finite main proposal:** the spacing comes off first (G12). Children
    ///   are grouped by `nativeLayoutPriority`, highest group first. A group is
    ///   offered what remains minus the minimum — the main-axis answer at main
    ///   0 — of every lower-priority child (G2, G14, X5). Inside a group,
    ///   children are served least flexible first, flexibility being the
    ///   answer at main ∞ minus the answer at main 0, ties in declaration order
    ///   (G1, G1r, X1, X3, X4); each is offered `max(0, remaining / children
    ///   left in the group)` (G13), and what remains shrinks by what it
    ///   ANSWERED.
    /// - **The answer** is the sum of the children's main answers plus the
    ///   spacing — overflow and shrink-wrap included (G9, G10, G13, X13) — and
    ///   the largest of their cross answers at those proposals (Q3).
    ///
    /// **Eager probing, a kernel choice** (CN-B): SwiftUI evaluates flexibility
    /// lazily; this probes every member of a group of two or more at main ∞
    /// and main 0, a group of one not at all, and a lower-priority child at
    /// main 0 only. Under the purity assumption (SA-H) the allocations equal
    /// SwiftUI's; the extra measurements are counted by
    /// `nestedStacksUnderAnUnspecifiedCrossProposalDoBoundedWork`.
    private func solveLinearStack(_ id: LayoutNodeID, axis: ProposalStackAxis, spacing: Double?,
                                  baseline: ProposalTextBaseline?,
                                  proposal: ProposedSize,
                                  run: NativeLayoutRun) -> (answers: [LayoutMeasurement],
                                                            proposals: [ProposedSize], size: SizeD) {
        let nodes = children(id)
        let cross = axis == .horizontal ? proposal.height : proposal.width
        let main = axis == .horizontal ? proposal.width : proposal.height
        func offer(_ length: Double?) -> ProposedSize {
            axis == .horizontal ? ProposedSize(width: length, height: cross)
                                : ProposedSize(width: cross, height: length)
        }
        func mainLength(_ measurement: LayoutMeasurement) -> Double {
            axis == .horizontal ? measurement.size.width : measurement.size.height
        }
        // `HS-M`: the probes below read only the main axis, so a frame whose main answer no child can change (a greedy
        // `frame(maxWidth: .infinity)` at ∞, a `frame(minWidth:maxWidth:)` at any proposal) answers without measuring
        // its subtree. The same number `measureNative` would give: `determinedExtent` and `framedSize` share one expression.
        func mainExtent(_ node: LayoutNodeID, _ proposal: ProposedSize) -> Double {
            determinedExtent(node, proposal: proposal, horizontal: axis == .horizontal)
                ?? mainLength(measureNative(node, proposal: proposal, run: run))
        }
        // PA-F: a given spacing sums `n - 1` copies from 0 in order, as the array's `reduce` did (bit-equal floats),
        // without the array.
        let gaps: Double
        if let spacing {
            var sum = 0.0
            if nodes.count > 1 { for _ in 1..<nodes.count { sum += spacing } }
            gaps = sum
        } else {
            gaps = stackGaps(id, axis: axis, spacing: spacing).reduce(0, +)
        }
        var proposals = Array(repeating: offer(main), count: nodes.count)
        var answers: [LayoutMeasurement]

        if let main, main.isFinite, !nodes.isEmpty {
            answers = Array(repeating: LayoutMeasurement(size: .zero), count: nodes.count)
            var priorities: [Double] = []
            priorities.reserveCapacity(nodes.count)
            for node in nodes { priorities.append(nativeLayoutPriority(node)) }
            var remaining = main - gaps
            // A single level (the common stack): every child is a member, nothing is reserved (no measurement),
            // and the levels need no Set or sort.
            let first = priorities[0]
            var singleLevel = true
            for priority in priorities where priority != first { singleLevel = false; break }
            let levels: [Double] = singleLevel ? [first] : Set(priorities).sorted(by: >)
            for priority in levels {
                var members: [Int] = []
                members.reserveCapacity(nodes.count)
                var lower: [Int] = []
                for index in nodes.indices {
                    if priorities[index] == priority { members.append(index) }
                    else if priorities[index] < priority { lower.append(index) }
                }
                var reservedTotal = 0.0
                for index in lower {
                    reservedTotal += mainExtent(nodes[index], offer(0))
                }
                let reserved = reservedTotal
                if members.count > 1 {
                    var flexibility = Array(repeating: 0.0, count: nodes.count)
                    for index in members {
                        flexibility[index] = mainExtent(nodes[index], offer(.infinity)) - mainExtent(nodes[index], offer(0))
                    }
                    members.sort { lhs, rhs in
                        let (l, r) = (flexibility[lhs], flexibility[rhs])
                        return l != r ? l < r : lhs < rhs
                    }
                }
                var groupRemaining = remaining - reserved
                for (served, index) in members.enumerated() {
                    proposals[index] = offer(Swift.max(0, groupRemaining / Double(members.count - served)))
                    answers[index] = measureNative(nodes[index], proposal: proposals[index], run: run)
                    groupRemaining -= mainLength(answers[index])
                    remaining -= mainLength(answers[index])
                }
            }
        } else {
            answers = nodes.indices.map { measureNative(nodes[$0], proposal: proposals[$0], run: run) }
        }

        let mainTotal = answers.reduce(gaps) { $0 + mainLength($1) }
        // TE-K item 3 (probe B2): by a baseline, the largest guide plus the
        // largest remainder below one, which can exceed the tallest child.
        let crossMax = baseline.map { baselineCrossExtent(answers, $0) }
            ?? answers.map { axis == .horizontal ? $0.size.height : $0.size.width }.max() ?? 0
        let size = axis == .horizontal ? SizeD(width: mainTotal, height: crossMax)
                                       : SizeD(width: crossMax, height: mainTotal)
        return (answers, proposals, size)
    }

    /// A child's alignment guide under `baseline` (ruling TE-K item 3): its
    /// first or last text baseline, or its height when it reports none (probe
    /// B2's colour; B1f) — or reports an infinite one (a greedy frame at an
    /// infinite proposal, TE-X item 6).
    private func baselineGuide(_ answer: LayoutMeasurement, _ baseline: ProposalTextBaseline) -> Double {
        let value = baseline == .first ? answer.firstBaseline : answer.lastBaseline
        return value.flatMap { $0.isFinite ? $0 : nil } ?? answer.size.height
    }

    /// A baseline-aligned horizontal stack's height: the largest guide plus the
    /// largest remainder below one (probe B2: 25 + 19 = 44 first, 29 + 5 = 34
    /// last). 0 with no children.
    private func baselineCrossExtent(_ answers: [LayoutMeasurement], _ baseline: ProposalTextBaseline) -> Double {
        let above = answers.map { baselineGuide($0, baseline) }.max()
        // An infinitely tall child whose guide is its height leaves ∞ − ∞: it
        // has no remainder below its guide (TE-X item 6).
        let below = answers.map { answer -> Double in
            let remainder = answer.size.height - baselineGuide(answer, baseline)
            return remainder.isNaN ? 0 : remainder
        }.max()
        guard let above, let below else { return 0 }   // both are nil exactly when there are no children
        return above + below
    }

    /// Each child's y offset from a baseline-aligned stack's top edge: its
    /// guide on the largest one (probe B2: 12, 0, 12, 15 first).
    private func baselineOffsets(_ answers: [LayoutMeasurement], _ baseline: ProposalTextBaseline) -> [Double] {
        let guides = answers.map { baselineGuide($0, baseline) }
        let top = guides.max() ?? 0
        return guides.map { top - $0 }.map { $0.isNaN ? 0 : $0 }
    }

    /// A container's baselines from its children's answers at their offsets
    /// from its top edge (ruling TE-K item 2; probe B1g, B1h, X3a–X3d, B1k):
    /// the smallest explicit first baseline and the largest explicit last one,
    /// `nil` when no child has one (B1p: a text-less child is skipped, not read
    /// as its height). A child whose placed baseline is not finite — an
    /// infinite answer's offset `(∞ − ∞) × factor` is NaN, and checkpoint 2
    /// traps a NaN baseline — is left out (TE-X item 6,
    /// `anInfiniteAnswerNeverMakesABaselineNaN`).
    private func combinedBaselines(_ answers: [LayoutMeasurement], offsets: [Double]) -> (Double?, Double?) {
        var first: Double?, last: Double?
        for (answer, offset) in zip(answers, offsets) {
            if let value = answer.firstBaseline, (offset + value).isFinite {
                first = Swift.min(first ?? .infinity, offset + value)
            }
            if let value = answer.lastBaseline, (offset + value).isFinite {
                last = Swift.max(last ?? -.infinity, offset + value)
            }
        }
        return (first, last)
    }

    /// A `ZStack`'s answer (ruling CN-E) with its baselines (TE-K item 2): the
    /// union of the children's answers, each child's offset its union remainder
    /// times the vertical factor, as `placeNative` places it at its own answer.
    /// Its own function so `measureNative`'s frame does not carry this loop's
    /// locals (the depth guard's 1 MB fraction, `SA-L`).
    @inline(never)
    private func measureOverlay(_ id: LayoutNodeID, alignment: ProposalAlignment, proposal: ProposedSize,
                                run: NativeLayoutRun) -> LayoutMeasurement {
        let answers = children(id).map { measureNative($0, proposal: proposal, run: run) }
        let union = answers.reduce(SizeD.zero) {
            SizeD(width: Swift.max($0.width, $1.size.width), height: Swift.max($0.height, $1.size.height))
        }
        let (first, last) = combinedBaselines(answers, offsets: answers.map {
            (union.height - $0.size.height) * alignment.verticalFactor
        })
        return LayoutMeasurement(size: union, firstBaseline: first, lastBaseline: last)
    }

    /// A linear stack's answer (`solveLinearStack`) with its baselines (TE-K
    /// item 2): each child's offset is where `placeNative` puts it in bounds of
    /// the stack's own answer — the cursor on a vertical stack, the factor's
    /// share of the remainder (or the baseline offset) on a horizontal one.
    /// Computed from the answers the solve already holds, so no measurement is
    /// added (`SA-M`, `baselineAlignmentAddsNoMeasurementWork`).
    @inline(never)
    private func measureLinearStack(_ id: LayoutNodeID, axis: ProposalStackAxis, spacing: Double?,
                                    alignment: ProposalAlignment, baseline: ProposalTextBaseline?,
                                    proposal: ProposedSize, run: NativeLayoutRun) -> LayoutMeasurement {
        let solution = solveLinearStack(id, axis: axis, spacing: spacing, baseline: baseline,
                                        proposal: proposal, run: run)
        let offsets: [Double]
        switch axis {
        case .horizontal:
            offsets = baseline.map { baselineOffsets(solution.answers, $0) }
                ?? solution.answers.map { (solution.size.height - $0.size.height) * alignment.verticalFactor }
        case .vertical:
            let gaps = stackGaps(id, axis: axis, spacing: spacing)
            var cursor = 0.0
            offsets = solution.answers.enumerated().map { index, answer in
                defer { cursor += answer.size.height + (index < gaps.count ? gaps[index] : 0) }
                return cursor
            }
        }
        let (first, last) = combinedBaselines(solution.answers, offsets: offsets)
        return LayoutMeasurement(size: solution.size, firstBaseline: first, lastBaseline: last)
    }

    /// The priority a native stack (and a `ProposalLayout` subview proxy) reads
    /// for `id` (rulings SA-D, CN-C, CN-D):
    ///
    /// - a spacer: **−∞** (SP8, X5; contract probe E, E2);
    /// - a `layoutPriority` node: its value, whatever it wraps (X6);
    /// - an overlay attachment: its primary's, at any depth (probe L2, X8);
    /// - a linear stack or overlay (`ZStack`) with **exactly one** child: that
    ///   child's (G11, K2a, L3); with any other count, 0 (G11c, L3);
    /// - a grid: 0, however many cells (ruling GR-R, grid probe GE8, GE11);
    /// - anything else, a custom layout included: 0 (L3). `frame`, `padding`,
    ///   `aspectRatio` and `fixedSize` hide a priority, as in SwiftUI (L2).
    ///
    /// MetalUI's paint-only proposal modifiers (`background`, `clip`, `border`,
    /// `opacity`, `allowsHitTesting`, `onTap`) register no node, so they need
    /// no case here. Pinned by `aLinearStackReadsPriorityThroughAnOverlayAttachment`,
    /// `aSingleChildStackPassesItsChildsPriorityThrough` and
    /// `aSpacerHasTheLowestPriorityAndAnswersInfinityAtInfinity`.
    func nativeLayoutPriority(_ id: LayoutNodeID) -> Double {
        switch nativeNode(id) {
        case .spacer:
            return -.infinity
        case .layoutPriority(let priority):
            return priority
        case .overlayAttachment:
            return nativeLayoutPriority(children(id)[0])
        case .linearStack, .overlay:
            let nodes = children(id)
            return nodes.count == 1 ? nativeLayoutPriority(nodes[0]) : 0
        case .grid:
            // GR-R (GE8 = GE9 vs GE27, GE11 vs GE28): a grid passes no priority,
            // one cell or many.
            return 0
        default:
            return 0
        }
    }

    /// One axis of the proposal a frame hands its child (rulings FR-A, FR-L).
    ///
    /// A **declared** bound is floored at 0 before use; an **absent** minimum
    /// forwards a negative proposal unchanged. Probe `H4` (`minWidth: −50`)
    /// proposes 0.0 to its child where `H2` (no minimum, the same −30 proposal)
    /// proposes −30.0, so the floor is on the declared bound and nowhere else.
    private func framedProposal(_ parent: Double?, fixed: Double?, ideal: Double?, min: Double?, max: Double?) -> Double? {
        guard fixed == nil else { return fixed }
        guard let proposal = parent ?? ideal else { return nil }
        let lo = min.map { Swift.max(0, $0) } ?? -.infinity
        let hi = max.map { Swift.max(0, $0) } ?? .infinity
        return Swift.max(lo, Swift.min(proposal, hi))
    }

    /// One axis of a frame's own answer (rulings FR-A, FR-B, FR-L, FR-M).
    ///
    /// Five things here are deliberate and must not be "simplified":
    ///
    /// - **`max != nil` is the greedy gate, not `max == .infinity`.** SwiftUI's
    ///   flexible frame grows at ANY maximum: probe `D4` answers 80 under a
    ///   *finite* 80pt cap at a 100pt proposal. Making it unconditional instead
    ///   — greedy whenever the proposal is concrete — breaks a minimum on its
    ///   own, which answers the child (`D7`: 40 at a 100pt proposal).
    /// - **`min == nil ? max(proposal, child) : proposal` tests the minimum's
    ///   PRESENCE, never its value** (`FR-M`). Probe `H8` (`maxWidth: 80`,
    ///   proposal 10, child 20) answers 20; `H14` (`minWidth: 0` added, the
    ///   same numbers) answers 10. Writing `(min ?? 0) == 0` reads 20 for both
    ///   and is wrong.
    /// - **An infinite proposal is greedy too** (ruling CN-F, reversing
    ///   `FR-B`): SwiftUI answers `inf` (`D12`), and a stack's flexibility
    ///   probe at main ∞ needs that answer to serve a greedy frame after its
    ///   rigid siblings (G4r, G4f). There is deliberately no `isFinite` gate;
    ///   a caller that PLACES the answer at ∞ traps at checkpoint 3.
    /// - **The declared bounds are floored at 0** (`FR-L`): SwiftUI never
    ///   answers a negative size. `hi`'s floor is unreachable through
    ///   `newNativeFrame` today, which rejects a negative maximum at
    ///   registration (`SA-J`, `aNegativeFrameMaximumTraps`); it is kept as a
    ///   backstop for kernel callers, exactly as `validateFrameAxis`'s
    ///   fixed-plus-flexible check is, and ruling `FR-R` records that no test
    ///   can currently see it.
    /// - **The ideal branch stays second.** It is unreachable from the first —
    ///   the greedy branch requires a non-nil proposal — so the order is
    ///   documentation rather than logic, but swapping the two is one of test
    ///   1.4's mutations. (Since `HS-M` both live in ``framedDetermined(proposal:fixed:ideal:min:max:)``, in
    ///   that order, with the answers no child can change.)
    private func framedSize(_ child: Double, proposal: Double?, fixed: Double?, ideal: Double?,
                            min: Double?, max: Double?) -> Double {
        if let known = framedDetermined(proposal: proposal, fixed: fixed, ideal: ideal, min: min, max: max) { return known }
        let lo = Swift.max(0, min ?? 0)
        let hi = max.map { Swift.max(0, $0) } ?? .infinity
        let base: Double
        if max != nil, let proposal {
            base = Swift.max(proposal, child)    // `min == nil` here: a minimum answers `framedDetermined`
        } else {
            base = child                         // probes C control, D6-D9, D14, D15
        }
        return Swift.max(lo, Swift.min(base, hi))
    }

    /// One axis of a frame's answer when **no child can change it** (ruling `HS-M`), else `nil`: the cases of
    /// ``framedSize(_:proposal:fixed:ideal:min:max:)`` that never read `child`. Probe
    /// `swiftui-flex-frame-determined.swift` records each as SwiftUI answers it over children of 10, 500 and 1500 points:
    ///
    /// - a **fixed** size answers itself;
    /// - a **maximum and a minimum** with a proposal answer `clamp(proposal, min, max)` (`H14`);
    /// - a **maximum alone** with a proposal at or above it answers it (`max(proposal, child) >= proposal >= max`,
    ///   `D4`, `D12`);
    /// - **no proposal and an ideal** answer `clamp(ideal, min, max)` (`C1`, `C3`, `C4`).
    ///
    /// `framedSize` takes these first, so the answer it gives and the one ``determinedExtent(_:proposal:horizontal:)``
    /// gives are one expression.
    private func framedDetermined(proposal: Double?, fixed: Double?, ideal: Double?,
                                  min: Double?, max: Double?) -> Double? {
        if let fixed { return fixed }
        let lo = Swift.max(0, min ?? 0)
        let hi = max.map { Swift.max(0, $0) } ?? .infinity
        if max != nil, let proposal {
            if min != nil { return Swift.max(lo, Swift.min(proposal, hi)) }
            if proposal >= hi { return Swift.max(lo, Swift.min(proposal, hi)) }
        } else if proposal == nil, let ideal {
            return Swift.max(lo, Swift.min(ideal, hi))
        }
        return nil
    }

    /// The extent along one axis that node `id` answers to `proposal` **without measuring anything**, or `nil` when the
    /// answer reads a child (ruling `HS-M`). Only a `frame` node can know: see ``framedDetermined(proposal:fixed:ideal:min:max:)``.
    /// For a caller that reads one axis of an answer (a stack's flexibility probe, a split view's pane limits); it is
    /// exactly that axis of ``measureNative(_:proposal:run:)``'s answer, and it costs no measurement, no cache entry and no
    /// work count.
    package func determinedExtent(_ id: LayoutNodeID, proposal: ProposedSize, horizontal: Bool) -> Double? {
        precondition(!(proposal.width?.isNaN ?? false) && !(proposal.height?.isNaN ?? false),
                     "native layout received a NaN proposal \(proposal) at node \(id) (SA-J)")
        guard case .frame(let width, let height, let minWidth, let idealWidth, let maxWidth,
                          let minHeight, let idealHeight, let maxHeight, _) = nativeNode(id) else { return nil }
        return horizontal
            ? framedDetermined(proposal: proposal.width, fixed: width, ideal: idealWidth, min: minWidth, max: maxWidth)
            : framedDetermined(proposal: proposal.height, fixed: height, ideal: idealHeight, min: minHeight, max: maxHeight)
    }

    /// One axis of `newNativeFrame`'s validation (ruling SA-J); `axis` and
    /// `Axis` spell the parameter names the messages carry.
    private static func validateFrameAxis(_ axis: String, _ Axis: String, fixed: Double?, // swiftlint:disable:this identifier_name
                                          min: Double?, ideal: Double?, max: Double?) {
        if let fixed {
            precondition(fixed >= 0 && fixed.isFinite,
                         "frame \(axis) must be finite and non-negative (SA-J), got \(fixed)")
            precondition(min == nil && ideal == nil && max == nil,
                         "frame \(axis) cannot be combined with min\(Axis), ideal\(Axis) or max\(Axis) (SA-J)")
        }
        if let min {
            precondition(!min.isNaN && min != .infinity,
                         "frame min\(Axis) must not be NaN or +infinity (SA-J), got \(min)")
        }
        if let max {
            precondition(max >= 0, "frame max\(Axis) must be non-negative (SA-J), got \(max)")
        }
        if let ideal {
            precondition(ideal >= 0 && ideal.isFinite,
                         "frame ideal\(Axis) must be finite and non-negative (SA-J), got \(ideal)")
        }
        if let min, let max {
            precondition(min <= max, "frame min\(Axis) must not exceed max\(Axis) (SA-J), got \(min) > \(max)")
        }
        if let min, let ideal {
            precondition(min <= ideal, "frame min\(Axis) must not exceed ideal\(Axis) (SA-J), got \(min) > \(ideal)")
        }
        if let ideal, let max {
            precondition(ideal <= max, "frame ideal\(Axis) must not exceed max\(Axis) (SA-J), got \(ideal) > \(max)")
        }
    }

    private func paddingProposal(_ parent: ProposedSize, insets: Edges<Double>) -> ProposedSize {
        ProposedSize(width: parent.width.map { Swift.max(0, $0 - insets.left - insets.right) },
                     height: parent.height.map { Swift.max(0, $0 - insets.top - insets.bottom) })
    }

    /// The candidate a first-fitting node chooses at `proposal` (`VF-B`), or `nil` with no children: the first whose
    /// **ideal along the named axes** (its answer to the proposal with those axes `nil`, the other axis keeping
    /// its value) is `<=` the proposal on each of them, else the last. Candidates after the chosen one are never
    /// measured. A `nil` proposal axis accepts any ideal.
    private func firstFittingCandidate(_ id: LayoutNodeID, proposal: ProposedSize, horizontal: Bool,
                                       vertical: Bool, run: NativeLayoutRun) -> LayoutNodeID? {
        let nodes = children(id)
        guard let last = nodes.last else { return nil }
        let idealProposal = fixedSizeProposal(proposal, horizontal: horizontal, vertical: vertical)
        for node in nodes {
            let ideal = measureNative(node, proposal: idealProposal, run: run).size
            let widthFits = !horizontal || proposal.width.map { ideal.width <= $0 } ?? true
            let heightFits = !vertical || proposal.height.map { ideal.height <= $0 } ?? true
            if widthFits && heightFits { return node }
        }
        return last
    }

    private func fixedSizeProposal(_ parent: ProposedSize, horizontal: Bool,
                                   vertical: Bool) -> ProposedSize {
        ProposedSize(width: horizontal ? nil : parent.width,
                     height: vertical ? nil : parent.height)
    }

    /// The proposal an `aspectRatio` node hands its child, a nil `ratio` read
    /// from the child (ruling `TE-AM`; probes A1–A3, I3–I5): the child's answer
    /// at nil×nil, `width / height`. An ideal ratio that is zero or not finite
    /// (a zero or infinite ideal axis) passes the proposal through — AR2's
    /// branch — rather than being divided by. One extra child measurement per
    /// nil-ratio node per layout, and only in trees that spell it (`SA-M`).
    private func aspectRatioProposal(_ proposal: ProposedSize, ratio: Double?, child: LayoutNodeID,
                                     contentMode: AspectRatioContentMode,
                                     run: NativeLayoutRun) -> ProposedSize {
        if let ratio { return aspectRatioProposal(proposal, ratio: ratio, contentMode: contentMode) }
        let ideal = measureNative(child, proposal: ProposedSize(width: nil, height: nil), run: run).size
        let idealRatio = ideal.width / ideal.height
        guard idealRatio.isFinite && idealRatio != 0 else { return proposal }
        return aspectRatioProposal(proposal, ratio: idealRatio, contentMode: contentMode)
    }

    /// The proposal `aspectRatio` hands its child (ruling CN-G). ∞ is a
    /// concrete axis here, never filtered to nil (K4d–K4h).
    private func aspectRatioProposal(_ proposal: ProposedSize, ratio: Double,
                                     contentMode: AspectRatioContentMode) -> ProposedSize {
        switch (proposal.width, proposal.height) {
        case let (.some(width), .some(height)):
            // `width / ratio` is the height the width branch would give. `.fit`
            // takes that branch when it fits the proposed height, `.fill` when it
            // covers it. For a positive ratio and positive axes this is the old
            // `width / height <= ratio`; unlike it, it picks SwiftUI's branch for
            // a negative ratio and at zero or negative axes, 24 of 24 P8c arms
            // against 12 (ruling SA-K item 2), and with ∞ in it (K4d, K4e, K4h).
            let usesWidth: Bool
            switch contentMode {
            case .fit: usesWidth = width / ratio <= height
            case .fill: usesWidth = width / ratio >= height
            }
            return usesWidth
                ? ProposedSize(width: width, height: width / ratio)
                : ProposedSize(width: height * ratio, height: height)
        case let (.some(width), .none):
            return ProposedSize(width: width, height: width / ratio)      // K4, K4c
        case let (.none, .some(height)):
            return ProposedSize(width: height * ratio, height: height)    // K4b
        case (.none, .none):
            return proposal                                               // AR2
        }
    }

    /// The root-absolute rounding contract (`roundLayout`; the CSS engine shared
    /// it until stage 9).
    /// Measurement stays fractional; only the stored rectangles seen by later
    /// phases are rounded from cumulative edges.
    private func roundNativeStoredRects(_ node: LayoutNodeID) {
        setMeasuredWidth(node, layout(node).width)
        setLayout(node, roundedRect(layout(node)))
        for child in children(node) {
            roundNativeStoredRects(child)
        }
    }
}

/// Measures a proposal-layout leaf's response.
public typealias ProposalMeasureFunction = @Sendable (ProposedSize) -> LayoutMeasurement

/// The main axis used by a proposal-layout stack.
public enum ProposalStackAxis: Sendable, Hashable {
    case horizontal
    case vertical
}

/// The two proposal strategies accepted by ``ElementGroup/aspectRatio(_:contentMode:)``.
public enum AspectRatioContentMode: Sendable, Hashable {
    /// Inscribe the requested ratio inside the proposed rectangle.
    case fit
    /// Circumscribe the proposed rectangle with the requested ratio.
    case fill
}

/// A frame-local equivalent of SwiftUI's nine-point alignment vocabulary.
public enum ProposalAlignment: Sendable, Hashable {
    case topLeading, top, topTrailing
    case leading, center, trailing
    case bottomLeading, bottom, bottomTrailing

    /// The fraction of the free width placed before a child: 0 leading,
    /// 0.5 centred, 1 trailing. Public so an outside `ProposalLayout` that
    /// takes an alignment can compute a cross-axis offset (ruling SA-F).
    public var horizontalFactor: Double {
        switch self {
        case .topLeading, .leading, .bottomLeading: 0
        case .top, .center, .bottom: 0.5
        case .topTrailing, .trailing, .bottomTrailing: 1
        }
    }

    /// The fraction of the free height placed above a child: 0 top,
    /// 0.5 centred, 1 bottom.
    public var verticalFactor: Double {
        switch self {
        case .topLeading, .top, .topTrailing: 0
        case .leading, .center, .trailing: 0.5
        case .bottomLeading, .bottom, .bottomTrailing: 1
        }
    }
}

/// A grid cell's anchor as SwiftUI's `UnitPoint` holds it — a factor pair,
/// `(0, 0)` top-leading and `(1, 1)` bottom-trailing (plan task 11, part 2,
/// ruling `TE-AN`; probe GL14: `(0.25, 1)` puts a 10×10 cell at (10, 20) in its
/// 50×30 slot). The cell is placed at `slot origin + (slot − answer) × factor`
/// on each axis, the rule every nine-point alignment already used, so the nine
/// ``ProposalAlignment`` cases are nine of its values (`init(_:)`) and no
/// nine-point placement moves. A factor outside `0…1` is accepted, as SwiftUI
/// accepts it; a non-finite one traps at `markNativeGridCell` (SA-J).
public struct ProposalAnchor: Sendable, Hashable {
    /// Where the child sits horizontally: 0 leading, 1 trailing.
    public var horizontalFactor: Double
    /// Where the child sits vertically: 0 top, 1 bottom.
    public var verticalFactor: Double

    /// An anchor at the two factors (`TE-AN`).
    public init(horizontalFactor: Double, verticalFactor: Double) {
        self.horizontalFactor = horizontalFactor
        self.verticalFactor = verticalFactor
    }

    /// The nine-point alignment's factors.
    public init(_ alignment: ProposalAlignment) {
        self.init(horizontalFactor: alignment.horizontalFactor,
                  verticalFactor: alignment.verticalFactor)
    }
}

/// The axes a scroll viewport node scrolls on (`XS-B`): the two one-axis cases are the node it always was.
private enum ScrollViewportAxes: Equatable { case horizontal, vertical, both, neither }

private enum NativeNode {
    case leaf(ProposalMeasureFunction)
    case overlay(alignment: ProposalAlignment)
    case overlayAttachment(alignment: ProposalAlignment)
    case frame(width: Double?, height: Double?, minWidth: Double?, idealWidth: Double?,
               maxWidth: Double?, minHeight: Double?, idealHeight: Double?,
               maxHeight: Double?, alignment: ProposalAlignment)
    case padding(insets: Edges<Double>)
    case fixedSize(horizontal: Bool, vertical: Bool)
    case aspectRatio(ratio: Double?, contentMode: AspectRatioContentMode)
    case layoutPriority(Double)
    case spacer(minLength: Double)
    case scrollViewport(axis: ScrollViewportAxes)
    /// `spacing` nil is the platform default, decided per pair (CN-H).
    case linearStack(axis: ProposalStackAxis, spacing: Double?, alignment: ProposalAlignment,
                     baseline: ProposalTextBaseline?)
    case custom(any ProposalLayout)
    /// A grid, its plan resolved at registration (ruling GR-A; `NativeGrid.swift`).
    case grid(NativeGridPlan)
    /// `ViewThatFits` (`VF-B`): the first child whose ideal fits along the named axes is placed; the rest never are.
    case firstFitting(horizontal: Bool, vertical: Bool)
}

/// Temporary source-compatible name for ``ProposalMeasureFunction``.
@available(*, deprecated, renamed: "ProposalMeasureFunction")
public typealias NativeMeasureFunction = ProposalMeasureFunction

/// Temporary source-compatible name for ``ProposalStackAxis``.
@available(*, deprecated, renamed: "ProposalStackAxis")
public typealias NativeStackAxis = ProposalStackAxis

/// Temporary source-compatible name for ``ProposalAlignment``.
@available(*, deprecated, renamed: "ProposalAlignment")
public typealias NativeAlignment = ProposalAlignment

// MARK: - Grids (plan task 7, stage G; ruling GR-A)

extension LayoutTree {
    /// Marks `cells` as one grid row: a fresh row token and `alignment` (its
    /// vertical factor is read), **overwriting** any earlier row mark on each
    /// node, a nil alignment included (rulings GR-A, GR-T; probe GG3,
    /// GG10–GG12). An enclosing `GridRow` registers after the one it contains,
    /// so its mark wins. `cells` may be empty. Marks on a node that never sits
    /// under a grid are inert.
    ///
    /// **Traps on a node that already has a native parent**: the grid that
    /// reads the mark registers after it, so a parented node's mark could never
    /// be read. (Until stage 9 it also trapped on a legacy node, `SA-G`, ruling
    /// GR-AD; no legacy node can be minted since, `LR-FC` item 3.)
    public func markNativeGridRow(_ cells: [LayoutNodeID], alignment: ProposalAlignment? = nil) {
        let token = nextGridRowToken
        nextGridRowToken += 1
        for cell in cells {
            let index = slot(cell)
            precondition(nativeParents[index] == nil,
                         "a grid row mark written after its node was parented (GR-A), node \(index)")
            gridRowTokens[index] = token
            gridRowAlignments[index] = alignment
        }
    }

    /// Marks `node` as a grid cell: `columns` is `gridCellColumns`, `anchor`
    /// `gridCellAnchor`, `columnAlignment` `gridColumnAlignment` and
    /// `unsizedAxes` `gridCellUnsizedAxes` (rulings GR-F, GR-G, GR-H, GR-S).
    /// `anchorPoint` is `gridCellAnchor(_: UnitPoint)`'s factor pair (plan task
    /// 11, part 2, ruling `TE-AN`); `anchor` is stored as its nine-point
    /// factors, so both are one mark, and a call passing both writes `anchor`
    /// first (the first mark on a node stands). A non-finite factor traps with
    /// `gridCellAnchor` named (SA-J: it would store a NaN or infinite cell rect
    /// at a finite proposal); one outside `0…1` is accepted.
    /// Every argument is optional and a call writes only what it is given, so
    /// one modifier is one call.
    ///
    /// **Several marks on one node combine as SwiftUI's modifiers do**
    /// (ruling GR-I), and the inner modifier marks FIRST:
    /// - `columns` **adds the marks above 1** (GX15: 3 and 2 span 5; GX16: 2 and
    ///   1 span 2), so a count of 0 or 1 contributes nothing and a cell with no
    ///   count above 1 spans one column. 0 lays out as 1 (GX14).
    /// - `anchor` and `columnAlignment` keep the FIRST value written, so the
    ///   inner declaration wins (GL15, GL16).
    /// - `unsizedAxes` forms a union (GU12, GU13).
    ///
    /// A negative count traps with the parameter named, where SwiftUI traps
    /// (GT1; SA-J), and so does a single count or a node's sum above
    /// `Int32.max` (ruling GR-S: SwiftUI reads a 40-bit count as its low 32
    /// bits, GX22, which the kernel will not reproduce silently). A row's sum
    /// is checked by `newNativeGrid`. Traps on a node that already has a native
    /// parent, as `markNativeGridRow` does.
    public func markNativeGridCell(_ node: LayoutNodeID, columns: Int? = nil,
                                   anchor: ProposalAlignment? = nil,
                                   anchorPoint: ProposalAnchor? = nil,
                                   columnAlignment: ProposalAlignment? = nil,
                                   unsizedAxes: ProposalAxes = []) {
        let index = slot(node)
        precondition(nativeParents[index] == nil,
                     "a grid cell mark written after its node was parented (GR-A), node \(index)")
        if let columns {
            precondition(columns >= 0, "grid cell columns must not be negative (GR-F, SA-J), got \(columns)")
            precondition(columns <= Int(Int32.max),
                         "grid cell columns must not exceed Int32.max (GR-S), got \(columns)")
            if columns > 1 {
                let sum = (gridCellColumns[index] ?? 0) + columns
                precondition(sum <= Int(Int32.max),
                             "grid cell columns must not exceed Int32.max (GR-S), summed to \(sum)")
                gridCellColumns[index] = sum
            }
        }
        if let anchor, gridCellAnchors[index] == nil { gridCellAnchors[index] = ProposalAnchor(anchor) }
        if let anchorPoint {
            precondition(anchorPoint.horizontalFactor.isFinite && anchorPoint.verticalFactor.isFinite,
                         "gridCellAnchor must be finite (SA-J), got (\(anchorPoint.horizontalFactor), "
                             + "\(anchorPoint.verticalFactor))")
            if gridCellAnchors[index] == nil { gridCellAnchors[index] = anchorPoint }
        }
        if let columnAlignment, gridCellColumnAlignments[index] == nil {
            gridCellColumnAlignments[index] = columnAlignment
        }
        if !unsizedAxes.isEmpty {
            gridCellUnsizedAxes[index, default: []].formUnion(unsizedAxes)
        }
    }

    /// What a grid reads about one child, gathered by walking its modifier
    /// chain (ruling GR-I, probe group GW).
    ///
    /// The walk goes from the child node inwards through `frame`, `padding`,
    /// `fixedSize`, `aspectRatio`, `layoutPriority` and an overlay attachment's
    /// **primary** (child 0), and stops at anything else — a `linearStack`, an
    /// `overlay` (`ZStack`), an overlay attachment's content side, a
    /// `scrollViewport`, a `custom` layout, a nested grid, a `spacer` or a
    /// `leaf`. It is `markSpacers`' list **without** the overlay content side,
    /// which K2e reads for spacer marks and GW rejects for grid attributes.
    ///
    /// Combination along the chain: the row token (with its alignment) from the
    /// **outermost** mark, the anchor and column alignment from the
    /// **innermost**, the columns summed and the unsized axes unioned. A
    /// wrapper MetalUI adds later that registers a node needs an arm here, or
    /// attributes written inside it vanish silently; test 3.10
    /// (`cellAttributesAndRowTokensAreReadThroughModifierNodesAndNotContainers`)
    /// enumerates the node kinds and must gain an arm with it.
    private func gridChildMarks(_ id: LayoutNodeID)
        -> (rowToken: Int?, rowAlignment: ProposalAlignment?, columns: Int?,
            anchor: ProposalAnchor?, columnAlignment: ProposalAlignment?, unsizedAxes: ProposalAxes) {
        var rowToken: Int?
        var rowAlignment: ProposalAlignment?
        var columns = 0
        var anchor: ProposalAnchor?
        var columnAlignment: ProposalAlignment?
        var unsizedAxes: ProposalAxes = []
        var node = id
        while true {
            let index = node.index
            if rowToken == nil, let token = gridRowTokens[index] {
                rowToken = token
                rowAlignment = gridRowAlignments[index]
            }
            columns += gridCellColumns[index] ?? 0
            if let value = gridCellAnchors[index] { anchor = value }
            if let value = gridCellColumnAlignments[index] { columnAlignment = value }
            unsizedAxes.formUnion(gridCellUnsizedAxes[index] ?? [])
            switch nativeNode(node) {
            case .frame, .padding, .fixedSize, .aspectRatio, .layoutPriority, .overlayAttachment:
                node = children(node)[0]
            case .leaf, .spacer, .overlay, .linearStack, .scrollViewport, .custom, .grid, .firstFitting:
                precondition(columns <= Int(Int32.max),
                             "grid cell columns must not exceed Int32.max (GR-S), summed to \(columns)")
                return (rowToken, rowAlignment, columns == 0 ? nil : columns,
                        anchor, columnAlignment, unsizedAxes)
            }
        }
    }

    /// Registers a grid over native children (spec §4; rulings GR-A…GR-D).
    ///
    /// Consecutive children carrying one row token (`markNativeGridRow`) form a
    /// row; any other child is a non-row cell spanning every column. Columns
    /// are as wide as their widest single-column cell and rows as tall as their
    /// tallest cell; the grid answers the sums plus the gaps. A nil spacing is
    /// the platform default decided per boundary (0 beside a zero-spacing
    /// edge, GR-D); a given spacing is used verbatim, negative included.
    ///
    /// **Checks, in order:** each child's id is this tree's (C-3), before any
    /// other read of it (until stage 9 this loop also required each child to be
    /// native, SA-G; `LR-FC` item 3); each given spacing is
    /// finite, the message naming `horizontalSpacing` or `verticalSpacing`
    /// (SA-J; SwiftUI answers nan and inf, GS9, GS10); each child has no other
    /// parent (CN-L); and each row's sum of spans is at most `Int32.max`, the
    /// message naming `gridCellColumns` (GR-S). The plan — rows, spans, gaps,
    /// priorities, edges, anchors, column alignments and unsized axes — is
    /// resolved here, once, each child's marks read by walking its modifier
    /// chain (`gridChildMarks`, GR-I), and marks written later are not read.
    ///
    /// At a proposal with a non-nil axis the cells are served in
    /// flexibility-ordered, priority-grouped groups with shares and commits
    /// (`NativeGrid.swift`, rulings GR-E, GR-F, GR-U).
    public func newNativeGrid(children: [LayoutNodeID], alignment: ProposalAlignment = .center,
                              horizontalSpacing: Double? = nil,
                              verticalSpacing: Double? = nil) -> LayoutNodeID {
        for child in children { _ = slot(child) }
        if let horizontalSpacing {
            precondition(horizontalSpacing.isFinite,
                         "grid horizontalSpacing must be finite (SA-J), got \(horizontalSpacing)")
        }
        if let verticalSpacing {
            precondition(verticalSpacing.isFinite,
                         "grid verticalSpacing must be finite (SA-J), got \(verticalSpacing)")
        }
        let id = appendNode(children: children)
        recordParent(id, of: children)
        let inputs = children.map { child in
            let horizontal = spacingEdges(child, axis: .horizontal)
            let vertical = spacingEdges(child, axis: .vertical)
            let marks = gridChildMarks(child)
            return NativeGridChild(node: child, rowToken: marks.rowToken,
                                   rowAlignment: marks.rowAlignment,
                                   columns: marks.columns,
                                   anchor: marks.anchor,
                                   columnAlignment: marks.columnAlignment,
                                   unsizedAxes: marks.unsizedAxes,
                                   priority: nativeLayoutPriority(child),
                                   horizontalEdges: NativeGridEdges(leading: horizontal.leading,
                                                                    trailing: horizontal.trailing),
                                   verticalEdges: NativeGridEdges(leading: vertical.leading,
                                                                  trailing: vertical.trailing))
        }
        nativeNodes[id.index] = .grid(makeNativeGridPlan(inputs, alignment: alignment,
                                                         horizontalSpacing: horizontalSpacing,
                                                         verticalSpacing: verticalSpacing))
        return id
    }

    /// The plan of a grid node, nil for any other node: a test observable.
    func nativeGridPlan(_ id: LayoutNodeID) -> NativeGridPlan? {
        if case .grid(let plan) = nativeNode(id) { return plan }
        return nil
    }

    /// A grid's answer, measuring its cells through the run's cache. Its own
    /// function so `measureNative`'s frame gains no locals (spec §4.5). At
    /// nil×nil the cells are measured here and the solver gets their answers
    /// (ruling GR-W: the depth gate); at any other proposal each proposal
    /// depends on earlier answers, so this loop feeds `NativeGridSolver` one
    /// measurement at a time and the recursion into a cell starts here, not
    /// inside the solver (the same gate, record §22 lane 2).
    private func measureGrid(_ id: LayoutNodeID, proposal: ProposedSize, run: NativeLayoutRun) -> LayoutMeasurement {
        guard let plan = nativeGridPlan(id) else { preconditionFailure("measureGrid on a node that is not a grid") }
        guard proposal.width == nil, proposal.height == nil else {
            return measureGrid(plan, atAProposal: proposal, run: run)
        }
        var answers: [SizeD] = []
        answers.reserveCapacity(plan.cells.count)
        for cell in plan.cells {
            answers.append(measureNative(cell.node, proposal: proposal, run: run).size)
        }
        return gridMeasurement(plan, solution: solveNativeGrid(plan, proposal: proposal) { index, _ in answers[index] },
                               run: run)
    }

    /// A grid's answer with its baselines (ruling TE-K item 2): the min/max of
    /// its cells' explicit baselines at their offsets (`nativeGridCellOffsetsY`),
    /// each cell's measurement read back from the run's cache at the proposal
    /// the solve recorded — every one was just measured there — without a
    /// lookup that counts (`SA-M`: a grid's work literals are unchanged).
    @inline(never)
    private func gridMeasurement(_ plan: NativeGridPlan, solution: NativeGridSolution,
                                 run: NativeLayoutRun) -> LayoutMeasurement {
        let answers = plan.cells.indices.map { index -> LayoutMeasurement in
            run.cache[NativeMeasurementKey(id: plan.cells[index].node, proposal: solution.proposals[index])]
                ?? LayoutMeasurement(size: solution.answers[index])
        }
        let (first, last) = combinedBaselines(answers, offsets: nativeGridCellOffsetsY(plan, solution: solution))
        return LayoutMeasurement(size: solution.size, firstBaseline: first, lastBaseline: last)
    }

    /// A grid's answer at a proposal with a non-nil axis: feeds
    /// `NativeGridSolver` one measurement at a time. Its own function so the
    /// nil×nil path's frame does not carry this loop's locals: a chain of
    /// one-cell grids at nil×nil completed 159 levels on a 1 MB debug thread
    /// with the loop inline in `measureGrid` and 167 with it here (record §22,
    /// lane 2).
    private func measureGrid(_ plan: NativeGridPlan, atAProposal proposal: ProposedSize,
                             run: NativeLayoutRun) -> LayoutMeasurement {
        let solver = NativeGridSolver(plan, proposal: proposal)
        while let request = solver.request {
            solver.provide(measureNative(plan.cells[request.index].node, proposal: request.proposal, run: run).size)
        }
        return gridMeasurement(plan, solution: solver.solution, run: run)
    }

    /// Places a grid's cells (spec §4.3): the solve again at `proposal`, every
    /// measurement a cache hit, then each cell at its rect and placement
    /// proposal. The grid's cells start at `bounds`' origin whatever its size
    /// (as `ZStack`'s union does, CN-E).
    private func placeGrid(_ id: LayoutNodeID, in bounds: LayoutRect, proposal: ProposedSize,
                           flip: Bool, run: NativeLayoutRun) {
        guard let plan = nativeGridPlan(id) else { preconditionFailure("placeGrid on a node that is not a grid") }
        let measure = { (index: Int, cellProposal: ProposedSize) -> SizeD in
            self.measureNative(plan.cells[index].node, proposal: cellProposal, run: run).size
        }
        let solution = solveNativeGrid(plan, proposal: proposal, measure: measure)
        let placements = nativeGridCellRects(plan, solution: solution, x: bounds.x, y: bounds.y, measure: measure)
        for (cell, placement) in zip(plan.cells, placements) {
            placeNative(cell.node, in: flip ? Self.mirroredChildRect(placement.rect, within: bounds) : placement.rect,
                        proposal: placement.proposal, run: run)
        }
    }
}

// MARK: - The layout memo (C14 lane 1, rulings `IV-E`, `IV-N`)

extension LayoutTree {
    /// The nodes reachable from `root`, in pre-order by the stored child lists. An
    /// explicit stack, so a tree deeper than the depth guard still reaches the
    /// guard's own trap rather than overflowing here.
    fileprivate func preorder(_ root: LayoutNodeID) -> [Int] {
        var order: [Int] = []
        order.reserveCapacity(childLists.count)
        var stack = [slot(root)]
        while let index = stack.popLast() {
            order.append(index)
            for child in childLists[index].reversed() { stack.append(child.index) }
        }
        return order
    }

    /// Attaches the memo to `run` and hashes the run's subtree **at the start of
    /// the run**, because three kinds of context are written after a node
    /// registers: a stack's mark on its spacers (`spacerAxes`, CN-C), the grid
    /// plan's row membership (normalised to row indices, GR-A) and parents.
    fileprivate func prepareMemo(run: NativeLayoutRun, root: LayoutNodeID) {
        guard let memo, memo.isEnabled else { return }
        run.order = preorder(root)
        computeSignatures(order: run.order, into: memo)
        run.memo = memo
        run.work.signatureNodesHashed = run.order.count
    }

    private func computeSignatures(order: [Int], into memo: LayoutMemo) {
        if memo.signatures.count < childLists.count {
            memo.signatures.append(contentsOf: repeatElement(nil, count: childLists.count - memo.signatures.count))
        }
        // Reverse pre-order: every node after all of its descendants.
        for index in order.reversed() {
            memo.signatures[index] = nodeSignature(index, memo.signatures)
        }
    }

    /// `root`'s structural signature, `nil` when the subtree holds an unkeyed leaf.
    /// A test observable (`everyRegistrarParameterIsInItsSignature`).
    package func structuralSignature(of root: LayoutNodeID) -> LayoutSignature? {
        let scratch = memo ?? LayoutMemo()
        computeSignatures(order: preorder(root), into: scratch)
        return scratch.signatures[root.index]
    }

    private func mixChildren(_ builder: inout SignatureBuilder, _ children: [LayoutNodeID],
                             _ signatures: [LayoutSignature?]) -> Bool {
        builder.mix(children.count)
        for child in children {
            guard let signature = signatures[child.index] else { return false }
            builder.mix(signature)
        }
        return true
    }

    /// One node's signature: its case's tag and **every parameter**, its
    /// contextual marks and its children's signatures in order. `nil` (unmatchable)
    /// for an unkeyed leaf, a non-`Hashable` custom layout, or any node with such
    /// a child. A node id never enters.
    private func nodeSignature(_ index: Int, _ signatures: [LayoutSignature?]) -> LayoutSignature? { // swiftlint:disable:this cyclomatic_complexity - one switch over every layout kind
        var h = SignatureBuilder()
        let children = childLists[index]
        guard let node = nativeNodes[index] else { return nil }
        switch node {
        case .leaf:
            guard let leafKey = leafKeys[index] else { return nil }
            leafKey.mix(into: &h)
        case .overlay(let alignment):
            h.mix(2); h.mix(alignment.signatureTag)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .overlayAttachment(let alignment):
            h.mix(3); h.mix(alignment.signatureTag)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .frame(let width, let height, let minWidth, let idealWidth, let maxWidth,
                    let minHeight, let idealHeight, let maxHeight, let alignment):
            h.mix(4)
            h.mix(width); h.mix(height); h.mix(minWidth); h.mix(idealWidth); h.mix(maxWidth)
            h.mix(minHeight); h.mix(idealHeight); h.mix(maxHeight)
            h.mix(alignment.signatureTag)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .padding(let insets):
            h.mix(5)
            h.mix(insets.top); h.mix(insets.right); h.mix(insets.bottom); h.mix(insets.left)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .fixedSize(let horizontal, let vertical):
            h.mix(6); h.mix(horizontal); h.mix(vertical)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .aspectRatio(let ratio, let contentMode):
            h.mix(7); h.mix(ratio); h.mix(contentMode == .fit ? 0 : 1)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .layoutPriority(let priority):
            h.mix(8); h.mix(priority)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .spacer(let minLength):
            h.mix(9); h.mix(minLength)
            // CN-C: the axis of the stack that marked it.
            switch spacerAxes[index] {
            case nil: h.mix(0)
            case .horizontal?: h.mix(1)
            case .vertical?: h.mix(2)
            }
        case .scrollViewport(let axis):
            h.mix(10)
            switch axis {   // `XS-B`: the two one-axis tags are the ones the viewport has always mixed
            case .horizontal: h.mix(0)
            case .vertical: h.mix(1)
            case .both: h.mix(2)
            case .neither: h.mix(3)
            }
            guard mixChildren(&h, children, signatures) else { return nil }
        case .linearStack(let axis, let spacing, let alignment, let baseline):
            h.mix(11); h.mix(axis == .horizontal ? 0 : 1); h.mix(spacing); h.mix(alignment.signatureTag)
            switch baseline {
            case nil: h.mix(0)
            case .first?: h.mix(1)
            case .last?: h.mix(2)
            }
            guard mixChildren(&h, children, signatures) else { return nil }
        case .custom(let layout):
            guard let hashable = layout as? any Hashable else { return nil }
            h.mix(12)
            h.mix(UInt64(UInt(bitPattern: ObjectIdentifier(type(of: layout)))))
            h.mixHashable(hashable)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .grid(let plan):
            h.mix(13)
            mixGridPlan(&h, plan, children: children)
            guard mixChildren(&h, children, signatures) else { return nil }
        case .firstFitting(let horizontal, let vertical):
            h.mix(14); h.mix(horizontal); h.mix(vertical)
            guard mixChildren(&h, children, signatures) else { return nil }
        }
        // `LD-B`: a node that places mirrored is a different node. Only those mix a tag, so every
        // left-to-right signature is bit-identical to what it was before the mark existed.
        if !rightToLeftNodes.isEmpty, rightToLeftNodes.contains(index) { h.mix(0x4C44_5254) }
        // `DS-E`: a node marked with a spacing edge is a different node (its parent's gap reads the metrics). Only
        // marked nodes mix a tag, so every other signature is bit-identical to what it was before the mark.
        if !spacingMarks.isEmpty, let edge = spacingMarks[index] { h.mix(0x5453_5043); mixEdge(&h, edge) }
        return h.signature
    }

    /// One spacing edge's kind and metrics (`DS-E`).
    private func mixEdge(_ h: inout SignatureBuilder, _ edge: SpacingEdge) {
        switch edge {
        case .zero: h.mix(0)
        case .standard: h.mix(1)
        case .text(let metrics):
            h.mix(2); h.mix(metrics.ascent); h.mix(metrics.descent); h.mix(metrics.leading); h.mix(metrics.capHeight)
        case .mixed(let metrics):
            h.mix(3); h.mix(metrics.ascent); h.mix(metrics.descent); h.mix(metrics.leading); h.mix(metrics.capHeight)
        }
    }

    /// A grid's plan without a node id or a row token: cells by their position
    /// among the grid's children, rows by index (GR-A).
    private func mixGridPlan(_ h: inout SignatureBuilder, _ plan: NativeGridPlan, children: [LayoutNodeID]) {
        func optional<T: Hashable>(_ value: T?) {
            if let value { h.mix(1); h.mixHashable(value) } else { h.mix(0) }
        }
        var position: [Int: Int] = [:]
        for (offset, child) in children.enumerated() { position[child.index] = offset }
        h.mix(plan.alignment.signatureTag)
        h.mix(plan.columnCount); h.mix(plan.rowCount)
        h.mix(plan.rowAlignments.count)
        for alignment in plan.rowAlignments { optional(alignment) }
        h.mix(plan.columnAlignments.count)
        for alignment in plan.columnAlignments { optional(alignment) }
        h.mix(plan.rowCells.count)
        for row in plan.rowCells { h.mix(row.count); for cell in row { h.mix(cell) } }
        h.mix(plan.columnSingleCells.count)
        for column in plan.columnSingleCells { h.mix(column.count); for cell in column { h.mix(cell) } }
        h.mix(plan.hgap.count); for gap in plan.hgap { h.mix(gap) }
        h.mix(plan.vgap.count); for gap in plan.vgap { h.mix(gap) }
        h.mix(plan.cells.count)
        for cell in plan.cells {
            h.mix(position[cell.node.index] ?? -1)
            h.mix(cell.row); h.mix(cell.column); h.mix(cell.span); h.mix(cell.isRowCell)
            optional(cell.anchor)
            optional(cell.columnAlignment)
            h.mix(UInt64(cell.unsizedAxes.rawValue))
            h.mix(cell.priority)
            mixEdge(&h, cell.horizontalEdges.leading); mixEdge(&h, cell.horizontalEdges.trailing)
            mixEdge(&h, cell.verticalEdges.leading); mixEdge(&h, cell.verticalEdges.trailing)
        }
    }

    /// Recomputes a memo hit from nothing and traps on a difference
    /// (`LayoutMemo.verifies`, `IV-J`). The run's cache and work are set aside so
    /// the recomputation is fresh and the counters read the unverified run's.
    fileprivate func verifyMemoHit(_ id: LayoutNodeID, proposal: ProposedSize,
                                   expected: LayoutMeasurement, run: NativeLayoutRun) {
        let savedCache = run.cache, savedWork = run.work
        run.cache = [:]
        run.memoSuspended += 1
        let fresh = measureBody(id, proposal: proposal, run: run)
        run.memoSuspended -= 1
        run.cache = savedCache
        run.work = savedWork
        precondition(fresh == expected,
                     "layout memo hit differs from a fresh measurement at node \(id) at \(proposal): memo \(expected), fresh \(fresh) (IV-J)")
    }

    /// (P): restores a whole earlier placement of an equal tree at an equal proposal
    /// and bounds. The rounding walk that follows is the unchanged one, and it is
    /// also what records the measured widths (`IV-N`).
    fileprivate func placeFromMemo(_ root: LayoutNodeID, proposal: ProposedSize, bounds: LayoutRect,
                                   run: NativeLayoutRun) -> Bool {
        guard let memo = run.memo, run.memoSuspended == 0, let signature = memo.signatures[root.index] else {
            return false
        }
        let key = LayoutMemo.PlacementKey(signature: signature, proposal: proposal, bounds: bounds)
        guard let placed = memo.lookupPlacement(key), placed.rects.count == run.order.count else { return false }
        let rects = placed.rects
        run.work.memoRootHits += 1
        for (offset, index) in run.order.enumerated() { layouts[index] = rects[offset] }
        restoreFitChoices(placed.choices, order: run.order)
        if memo.verifies {
            let savedCache = run.cache, savedWork = run.work
            run.cache = [:]
            run.memoSuspended += 1
            placeNative(root, in: bounds, proposal: proposal, run: run)
            run.memoSuspended -= 1
            run.cache = savedCache
            run.work = savedWork
            for (offset, index) in run.order.enumerated() {
                precondition(layouts[index] == rects[offset],
                             "layout memo placement differs from a fresh placement at node \(index): memo \(rects[offset]), fresh \(layouts[index]) (IV-J)")
            }
            precondition(fitChoicesRecord(run.order) == placed.choices,
                         "layout memo first-fitting choices differ from a fresh placement: memo \(placed.choices), fresh \(fitChoicesRecord(run.order)) (IV-J, VF-H)")
        }
        return true
    }

    enum SubtreePlacement {
        case restored
        case record(LayoutMemo.PlacementKey)
        case none
    }

    /// (S), `SB-AD`: asks the memo for a marked root's whole subtree placement. A hit writes the
    /// subtree's rects, bit for bit the earlier placement's, and places nothing under `id`; a miss
    /// hands back the key to store under when the placement below is done. A subtree with no
    /// signature (an unkeyed leaf under it), a leaf, or a suspended memo does neither.
    fileprivate func subtreePlacement(_ id: LayoutNodeID, proposal: ProposedSize, bounds: LayoutRect,
                                      run: NativeLayoutRun) -> SubtreePlacement {
        guard let memo = run.memo, run.memoSuspended == 0, !childLists[id.index].isEmpty,
              let signature = memo.signatures[id.index] else { return .none }
        let key = LayoutMemo.PlacementKey(signature: signature, proposal: proposal, bounds: bounds)
        let order = preorder(id)
        guard let placed = memo.lookupPlacement(key) ?? memo.lookupPlacementTranslated(key, bounds: bounds),
              placed.rects.count == order.count else { return .record(key) }
        let rects = placed.rects
        run.work.memoSubtreeHits += 1
        // `CF-E`: the restore stands for the placement below `id`; keep what that placement used alive, and let an
        // enclosing recording count it too.
        memo.touch(placed.footprint)
        if run.footprintDepth > 0 {
            run.footprintLog.measures.append(contentsOf: placed.footprint.measures)
            run.footprintLog.placements.append(contentsOf: placed.footprint.placements)
            run.footprintLog.placements.append(key)
        }
        for (offset, index) in order.enumerated() { layouts[index] = rects[offset] }
        restoreFitChoices(placed.choices, order: order)
        if memo.verifies {
            // The rects as restored (the unvisited candidates' zero rects re-zeroed, `VF-H`), not the record's.
            let restored = order.map { layouts[$0] }
            let savedCache = run.cache, savedWork = run.work
            run.cache = [:]
            run.memoSuspended += 1
            for index in order { layouts[index] = LayoutRect(x: 0, y: 0, width: 0, height: 0) }
            placeNative(id, in: bounds, proposal: proposal, run: run)
            run.memoSuspended -= 1
            run.cache = savedCache
            run.work = savedWork
            for (offset, index) in order.enumerated() {
                precondition(layouts[index] == restored[offset],
                             "subtree placement memo differs from a fresh placement at node \(index): memo \(restored[offset]), fresh \(layouts[index]) (IV-J, SB-AD)")
            }
            precondition(fitChoicesRecord(order) == placed.choices,
                         "subtree placement memo first-fitting choices differ from a fresh placement: memo \(placed.choices), fresh \(fitChoicesRecord(order)) (IV-J, VF-H)")
        }
        return .restored
    }

    /// `RG-E`: true when a subtree holds a custom layout, whose placement may read the absolute origin: its placement is
    /// **never stored** origin-free, so it is never translated.
    private func holdsCustomLayout(_ order: [Int]) -> Bool {
        for index in order {
            if case .custom? = nativeNodes[index] { return true }
        }
        return false
    }

    /// Stores the just-placed, not yet rounded rects of a keyed root.
    fileprivate func recordPlacement(_ root: LayoutNodeID, proposal: ProposedSize, bounds: LayoutRect,
                                     run: NativeLayoutRun) {
        guard let memo = run.memo, run.memoSuspended == 0, let signature = memo.signatures[root.index] else {
            return
        }
        memo.storePlacement(LayoutMemo.PlacementKey(signature: signature, proposal: proposal, bounds: bounds),
                            run.order.map { layouts[$0] }, choices: fitChoicesRecord(run.order))
    }

    /// The first-fitting choices made inside `order` (a pre-order), by position (`VF-H`). Empty, and free, in a tree with none.
    fileprivate func fitChoicesRecord(_ order: [Int]) -> [LayoutMemo.FitChoice] {
        guard !fitChoices.isEmpty else { return [] }
        var out: [LayoutMemo.FitChoice] = []
        for (position, index) in order.enumerated() {
            if let choice = fitChoices[index] {
                out.append(LayoutMemo.FitChoice(offset: Int32(position), choice: Int32(choice)))
            }
        }
        return out
    }

    /// Writes a placement record's choices back over `order` (`VF-H`), first clearing the entries a fresh placement of
    /// that subtree could have left, so the table is exactly the record's.
    fileprivate func restoreFitChoices(_ choices: [LayoutMemo.FitChoice], order: [Int]) {
        if !fitChoices.isEmpty { for index in order { fitChoices[index] = nil } }
        for choice in choices { fitChoices[order[Int(choice.offset)]] = Int(choice.choice) }
        // A translated record (`RG-E`) shifted every rect by the origin's move, the zero rects of the candidates a
        // fresh placement never visits included; those stay at zero (`VF-H`, found by `METALUI_VERIFY_LAYOUT_MEMO`).
        for choice in choices {
            for (offset, child) in childLists[order[Int(choice.offset)]].enumerated() where offset != Int(choice.choice) {
                for index in preorder(child) { layouts[index] = LayoutRect(x: 0, y: 0, width: 0, height: 0) }
            }
        }
    }
}

extension ProposalAlignment {
    /// A stable small integer for the signature stream (cheaper than a `Hasher`).
    fileprivate var signatureTag: Int {
        switch self {
        case .topLeading: 0
        case .top: 1
        case .topTrailing: 2
        case .leading: 3
        case .center: 4
        case .trailing: 5
        case .bottomLeading: 6
        case .bottom: 7
        case .bottomTrailing: 8
        }
    }
}

// MARK: - Segments: the rows an occurrence's build registered, copied into a later tree (C14b-2, `RK-B`, `RK-A`)

/// The rows of the nodes one build window registered, as a value a later tree can append (`graft`): the
/// children, the kernel cases, the leaf keys, the spacer axes, the parents and the grid marks of a contiguous
/// range of nodes, with every index relative to the range's first node. **Rects and measured widths are not
/// stored**: a freshly registered node has zeros, and a graft appends zeros. A segment holds the measure
/// closures of its leaves (values only, by the leaves' own rule: none reads the frame that made them).
/// **`package`**: not API.
package struct LayoutSegment {
    /// The number of nodes the segment holds.
    package let nodeCount: Int
    /// The index of the range's first node in the tree it was captured from (a grid plan's cells hold absolute ids).
    fileprivate let rebaseOrigin: Int
    /// The top-level nodes (those with no parent inside the range), as indices relative to the range.
    fileprivate let tops: [Int]
    fileprivate let children: [[Int]]
    fileprivate let cases: [NativeNode]
    fileprivate let leafKeys: [(Int, LeafKey)]
    fileprivate let spacerAxes: [(Int, ProposalStackAxis)]
    /// The nodes' spacing marks, relative to the range (`DS-E`).
    fileprivate let spacingMarks: [(Int, SpacingEdge)]
    fileprivate let parents: [(Int, Int)]
    fileprivate let rowTokens: [(Int, Int)]
    fileprivate let rowAlignments: [(Int, ProposalAlignment?)]
    fileprivate let cellColumns: [(Int, Int)]
    fileprivate let cellAnchors: [(Int, ProposalAnchor)]
    fileprivate let cellColumnAlignments: [(Int, ProposalAlignment)]
    fileprivate let cellUnsizedAxes: [(Int, ProposalAxes)]
    /// The nodes registered under a right-to-left environment, relative to the range (`LD-B`).
    fileprivate let rightToLeft: [Int]
}

/// The marks half of a segment (`RK-AG`), captured when the occurrence's window closes. **`package`**: not API.
package struct SegmentMarks {
    fileprivate let lower: Int
    fileprivate let upper: Int
    fileprivate let tops: [Int]
    fileprivate let leafKeys: [(Int, LeafKey)]
    fileprivate let spacerAxes: [(Int, ProposalStackAxis)]
    fileprivate let spacingMarks: [(Int, SpacingEdge)]
    fileprivate let rowTokens: [(Int, Int)]
    fileprivate let rowAlignments: [(Int, ProposalAlignment?)]
    fileprivate let cellColumns: [(Int, Int)]
    fileprivate let cellAnchors: [(Int, ProposalAnchor)]
    fileprivate let cellColumnAlignments: [(Int, ProposalAlignment)]
    fileprivate let cellUnsizedAxes: [(Int, ProposalAxes)]
    fileprivate let rightToLeft: [Int]
}

extension LayoutSegment {
    /// The segment with its leaf keys dropped (`RK-N`'s exit tests damage a graft this way: the grafted tree then differs
    /// from a fresh build in the digest of every keyed leaf). **`package`**: a test hook, not API.
    package func testingDroppingLeafKeys() -> LayoutSegment {
        LayoutSegment(nodeCount: nodeCount, rebaseOrigin: rebaseOrigin, tops: tops, children: children, cases: cases,
                      leafKeys: [], spacerAxes: spacerAxes, spacingMarks: spacingMarks, parents: parents, rowTokens: rowTokens,
                      rowAlignments: rowAlignments, cellColumns: cellColumns, cellAnchors: cellAnchors,
                      cellColumnAlignments: cellColumnAlignments, cellUnsizedAxes: cellUnsizedAxes,
                      rightToLeft: rightToLeft)
    }
}

extension NativeGridPlan {
    /// The plan with every cell's node moved by `shift` (a graft appends the rows at a new base).
    fileprivate func shifted(by shift: (LayoutNodeID) -> LayoutNodeID) -> NativeGridPlan {
        let moved = cells.map {
            NativeGridCell(node: shift($0.node), row: $0.row, column: $0.column, span: $0.span,
                           isRowCell: $0.isRowCell, anchor: $0.anchor, columnAlignment: $0.columnAlignment,
                           unsizedAxes: $0.unsizedAxes, priority: $0.priority,
                           horizontalEdges: $0.horizontalEdges, verticalEdges: $0.verticalEdges)
        }
        return NativeGridPlan(alignment: alignment, cells: moved, columnCount: columnCount, rowCount: rowCount,
                              rowAlignments: rowAlignments, columnAlignments: columnAlignments,
                              rowCells: rowCells, columnSingleCells: columnSingleCells, hgap: hgap, vgap: vgap)
    }
}

extension LayoutTree {
    /// The segment of nodes `lower..<nodeCount` whose only parentless nodes are `tops`, or the reason there is
    /// none (`RK-F`): a child outside the range, a parentless node that is not a top, a top inside another's
    /// subtree, a node with no kernel case.
    package func captureSegment(from lower: Int, tops: [LayoutNodeID]) -> (segment: LayoutSegment?, refusal: String?) {
        let (marks, refusal) = captureSegmentMarks(from: lower, tops: tops)
        guard let marks else { return (nil, refusal) }
        return completeSegment(marks)
    }

    /// The first half of `captureSegment` (`RK-AG`): the range's marks, which a container built after the occurrence may still
    /// write (`markSpacers` walks down through a top's wrappers to the spacers, the grid marks its cells), and the checks of the
    /// tops. What it answers is a value; `completeSegment` copies the rest later, when the frame knows the segment is wanted.
    package func captureSegmentMarks(from lower: Int, tops: [LayoutNodeID]) -> (marks: SegmentMarks?, refusal: String?) {
        let upper = childLists.count
        guard lower >= 0, lower <= upper else { return (nil, "range") }
        var topIndices: [Int] = []
        topIndices.reserveCapacity(tops.count)
        for top in tops {
            let index = slot(top)
            guard index >= lower, index < upper, nativeParents[index] == nil else { return (nil, "top") }
            topIndices.append(index - lower)
        }
        guard Set(topIndices).count == topIndices.count else { return (nil, "strayRoots") }
        func rows<V>(_ table: [Int: V]) -> [(Int, V)] {
            var out: [(Int, V)] = []
            for index in lower..<upper { if let value = table[index] { out.append((index - lower, value)) } }
            return out
        }
        // Dictionaries are scanned by node, not by key, so a mark on a node outside the range is not read.
        let marks = SegmentMarks(
            lower: lower, upper: upper, tops: topIndices,
            leafKeys: rows(leafKeys), spacerAxes: rows(spacerAxes), spacingMarks: rows(spacingMarks),
            rowTokens: rows(gridRowTokens), rowAlignments: rows(gridRowAlignments), cellColumns: rows(gridCellColumns),
            cellAnchors: rows(gridCellAnchors), cellColumnAlignments: rows(gridCellColumnAlignments),
            cellUnsizedAxes: rows(gridCellUnsizedAxes),
            rightToLeft: rightToLeftNodes.isEmpty ? [] : (lower..<upper).filter { rightToLeftNodes.contains($0) }.map { $0 - lower })
        return (marks, nil)
    }

    /// The second half (`RK-AG`): the children, the kernel cases and the parents of the range `marks` names. Those rows are written
    /// once, at registration, and never after, except a top's parent, which the container built after the occurrence sets and a
    /// segment does not carry: a top is parentless in the segment whatever it has now.
    package func completeSegment(_ marks: SegmentMarks) -> (segment: LayoutSegment?, refusal: String?) {
        let lower = marks.lower, upper = marks.upper
        guard upper <= childLists.count else { return (nil, "range") }
        let topSet = Set(marks.tops.map { $0 + lower })
        var children: [[Int]] = []
        var cases: [NativeNode] = []
        var parents: [(Int, Int)] = []
        children.reserveCapacity(upper - lower)
        cases.reserveCapacity(upper - lower)
        var strays = 0
        for index in lower..<upper {
            var list: [Int] = []
            list.reserveCapacity(childLists[index].count)
            for child in childLists[index] {
                guard child.index >= lower, child.index < index else { return (nil, "childOutsideRange") }
                list.append(child.index - lower)
            }
            children.append(list)
            guard let node = nativeNodes[index] else { return (nil, "noKernelCase") }
            cases.append(node)
            if topSet.contains(index) { continue }
            guard let parent = nativeParents[index] else { strays += 1; continue }
            guard parent >= lower, parent < upper else { return (nil, "parentOutsideRange") }
            parents.append((index - lower, parent - lower))
        }
        guard strays == 0 else { return (nil, "strayRoots") }
        let segment = LayoutSegment(
            nodeCount: upper - lower, rebaseOrigin: lower, tops: marks.tops, children: children, cases: cases,
            leafKeys: marks.leafKeys, spacerAxes: marks.spacerAxes, spacingMarks: marks.spacingMarks, parents: parents,
            rowTokens: marks.rowTokens, rowAlignments: marks.rowAlignments, cellColumns: marks.cellColumns,
            cellAnchors: marks.cellAnchors, cellColumnAlignments: marks.cellColumnAlignments,
            cellUnsizedAxes: marks.cellUnsizedAxes, rightToLeft: marks.rightToLeft)
        return (segment, nil)
    }

    /// Appends `segment`'s rows to this tree under its generation and answers the top-level nodes' new ids, in
    /// the order they were captured (`RK-B`): the registration a fresh build of the same content makes, one pass,
    /// rects and measured widths zero, grid row marks given fresh tokens.
    package func graft(_ segment: LayoutSegment) -> [LayoutNodeID] {
        precondition(!isLayingOut, "layout nodes grafted while layout is running (SA-I)")
        let base = childLists.count
        let generation = self.generation
        func moved(_ relative: Int) -> LayoutNodeID { LayoutNodeID(generation: generation, index: base + relative) }
        // PA-C: `reserveCapacity` grows to exactly what is asked, so a reserve per graft reallocates per graft;
        // reserve only when short, and then geometrically.
        let need = base + segment.nodeCount
        if childLists.capacity < need { childLists.reserveCapacity(Swift.max(need, 2 * childLists.capacity)) }
        if layouts.capacity < need { layouts.reserveCapacity(Swift.max(need, 2 * layouts.capacity)) }
        if measuredWidths.capacity < need { measuredWidths.reserveCapacity(Swift.max(need, 2 * measuredWidths.capacity)) }
        let nodesNeeded = nativeNodes.count + segment.nodeCount
        if nativeNodes.capacity < nodesNeeded { nativeNodes.reserveCapacity(Swift.max(nodesNeeded, 2 * nativeNodes.capacity)) }
        let zero = LayoutRect(x: 0, y: 0, width: 0, height: 0)
        for relative in 0..<segment.nodeCount {
            childLists.append(segment.children[relative].map { moved($0) })
            layouts.append(zero)
            measuredWidths.append(0)
            var node = segment.cases[relative]
            if case .grid(let plan) = node { node = .grid(plan.shifted(by: { moved($0.index - segment.rebaseOrigin) })) }
            nativeNodes[base + relative] = node
        }
        for (relative, key) in segment.leafKeys { leafKeys[base + relative] = key }
        for (relative, axis) in segment.spacerAxes { spacerAxes[base + relative] = axis }
        for (relative, edge) in segment.spacingMarks { spacingMarks[base + relative] = edge }
        for (relative, parent) in segment.parents { nativeParents[base + relative] = base + parent }
        var tokens: [Int: Int] = [:]
        for (relative, token) in segment.rowTokens {
            let fresh: Int
            if let known = tokens[token] { fresh = known } else {
                fresh = nextGridRowToken
                nextGridRowToken += 1
                tokens[token] = fresh
            }
            gridRowTokens[base + relative] = fresh
        }
        for (relative, value) in segment.rowAlignments { gridRowAlignments[base + relative] = value }
        for (relative, value) in segment.cellColumns { gridCellColumns[base + relative] = value }
        for (relative, value) in segment.cellAnchors { gridCellAnchors[base + relative] = value }
        for (relative, value) in segment.cellColumnAlignments { gridCellColumnAlignments[base + relative] = value }
        for (relative, value) in segment.cellUnsizedAxes { gridCellUnsizedAxes[base + relative] = value }
        for relative in segment.rightToLeft { rightToLeftNodes.insert(base + relative) }
        return segment.tops.map { moved($0) }
    }
}

extension LayoutTree {
    /// One line per node of everything a build and a layout leave in this tree, for the comparison of a grafted
    /// frame with a fresh one (`RK-N`, verify mode and the kernel differential): children, kernel case, leaf key,
    /// spacer axis, parent, grid marks (row tokens by their equivalence, not their numbers) and the rect and
    /// measured width of the last layout. **`package`**: not API.
    package func structureDigest() -> [String] {
        var tokenRanks: [Int: Int] = [:]
        var lines: [String] = []
        lines.reserveCapacity(childLists.count)
        for index in childLists.indices {
            var line = "\(index)|\(childLists[index].map(\.index))|"
            switch nativeNodes[index] {
            case .none: line += "none"
            case .some(.leaf): line += "leaf"
            case .some(.grid(let plan)):
                line += "grid(" + plan.cells.map { "\($0.node.index),\($0.row),\($0.column),\($0.span),\($0.isRowCell)" }.joined(separator: ";")
                    + "|\(plan.columnCount)x\(plan.rowCount)|\(plan.hgap)|\(plan.vgap))"
            case .some(let other): line += "\(other)"
            }
            line += "|key:\(String(describing: leafKeys[index]?.key))|spacer:\(String(describing: spacerAxes[index]))|ts:\(String(describing: spacingMarks[index]))"
            line += "|parent:\(String(describing: nativeParents[index]))"
            if let token = gridRowTokens[index] {
                let rank = tokenRanks[token] ?? tokenRanks.count
                tokenRanks[token] = rank
                line += "|row:\(rank)"
            }
            line += "|\(String(describing: gridRowAlignments[index]))|\(String(describing: gridCellColumns[index]))"
            line += "|\(String(describing: gridCellAnchors[index]))|\(String(describing: gridCellColumnAlignments[index]))"
            line += "|\(String(describing: gridCellUnsizedAxes[index]))"
            if rightToLeftNodes.contains(index) { line += "|rtl" }
            line += "|rect:\(layouts[index])|mw:\(measuredWidths[index])"
            lines.append(line)
        }
        return lines
    }
}

extension LayoutTree {
    /// Test hook (`PA-J`): the rounding pass over `root`'s subtree, alone, so an allocation count can see it.
    func roundStoredRectsForTesting(_ root: LayoutNodeID) { roundNativeStoredRects(root) }

    /// Test hook (`PA-C`): the node table's current capacity, to count how often a graft reallocates it.
    var childListsCapacityForTesting: Int { childLists.capacity }
}
