import Foundation

/// The work one frame did, as counters (ruling `FP-W`, record 489): what ``FrameTimingSample/work`` carries, so a frame's
/// phase times can be read beside what the frame did without `MetalUITesting`. The same counters, under the same names
/// and with the same meanings, as `MetalUITesting`'s `FrameWork` (the harness's per-frame record) reads from the same
/// package counters; the renderer's scene counts (rects, glyphs, images, atlas and texture uploads), the surface-only
/// flag and the two reason dictionaries stay `FrameWork`'s, because a sample is a flat, allocation-free value.
///
/// A frame may build more than once (a lifecycle write's settle build, a scheme change, a toolbar strip appearing); the
/// counters sum every build of the frame, as `FrameWork` does. Filled only while a ``FrameTiming`` is installed.
///
/// MetalUI-only (`FP-W`).
public struct FrameTimingWork: Sendable, Equatable {
    /// How many times the frame was built.
    public var builds = 0
    /// Leaf and custom-layout `sizeThatFits` calls in the root's layout runs
    /// (user code; where text shapes).
    public var layoutMeasureCalls = 0
    /// Layout measurements answered from the run's cache.
    public var layoutCacheHits = 0
    /// Layout measurement bodies run, every node kind.
    public var layoutCacheMisses = 0
    /// Keyed layout-memo lookups answered without measuring (`IV-E`); not in
    /// ``layoutCacheMisses``.
    public var layoutMemoHits = 0
    /// Keyed layout-memo lookups that missed.
    public var layoutMemoMisses = 0
    /// Root layout runs whose whole placement the memo restored.
    public var layoutMemoRootHits = 0
    /// Marked subtrees (retained `.equatable()` occurrences) whose placement the
    /// memo restored where they stood (`SB-AD`).
    public var layoutSubtreeHits = 0
    /// Nodes the layout runs' signature passes hashed (`IV-M`).
    public var layoutSignatureNodes = 0
    /// Device pixels rasterized on the CPU (paths, shadow and blur coverage,
    /// gradients) — cache misses only.
    public var rasterizedPixels = 0
    /// Device pixels blurred on the CPU (shadow and blur misses).
    public var blurredPixels = 0
    /// `content` getters evaluated by `.equatable()` components (`IV-B`).
    public var contentEvaluations = 0
    /// Getters an `.equatable()` component skipped (value, `@State` and
    /// observed reads unchanged).
    public var contentSkips = 0
    /// `.equatable()` components refused for an `@Environment` reading that cannot be compared
    /// and evaluated anyway (divergence 346; a `@FocusState` is memoized by its slot since `RZ-I`).
    public var contentRefusals = 0
    /// Group members the build entered (`SB-`): the build recursion's work, which a retained
    /// subtree still pays in full (lane 1).
    public var elementRequests = 0
    /// Elements prepainted: one per element and per modifier layer (a retained subtree prepaints in
    /// full, lane 1).
    public var elementPrepaints = 0
    /// Elements painted: one per element and per modifier layer, replayed ones excluded.
    public var elementPaints = 0
    /// `.equatable()` occurrences whose paint was replayed from a record (`SB-B`).
    public var retainedHits = 0
    /// Occurrences that painted and left a record, or painted because the pointer, a press or focus is
    /// inside them.
    public var retainedMisses = 0
    /// Occurrences that painted and could not be recorded (a paint wrote state, raised an animation,
    /// drew a surface or sat in a context the key cannot hold).
    public var retainedIneligible = 0
    /// Element prepaints a retained hit stood for: always 0 while prepaint runs in full (lane 1).
    public var retainedSkippedPrepaints = 0
    /// Element paints a retained hit stood for: `elementPaints + retainedSkippedPaints` is what the
    /// same frame costs with no retained subtree.
    public var retainedSkippedPaints = 0
    /// Ledger snapshots taken to record occurrences (two per recorded occurrence: before and after its
    /// paint).
    public var retainedLedgerSnapshots = 0
    /// Recorded scene operations replayed.
    public var retainedReplayedOps = 0
    /// `.equatable()` occurrences whose prepaint (hitboxes, focus stops, accessibility records) was
    /// replayed from a record (`RK-E`); each stands for the element prepaints counted in
    /// ``retainedSkippedPrepaints``.
    public var retainedPrepaintHits = 0
    /// Occurrences that prepainted and could not leave a prepaint record (`RK-E`).
    public var retainedPrepaintIneligible = 0
    /// Frames redone because a replayed prepaint met a paint-time ambient that differed (`RK-D`).
    public var retainedRedos = 0
    /// Redos that asked for a redo again and were built a third time with every replay off (`RK-AM`); 0 across the suite.
    public var retainedRedoEscalations = 0
    /// Builds that ran with prepaint replay suspended after a redo (`RK-D`).
    public var retainedBackoffFrames = 0
    /// Occurrences replayed at a translated position (`RK-G`).
    public var retainedTranslated = 0
    /// Occurrences that moved by a translation the gate refused, and missed (`RK-G`).
    public var retainedTranslationRefused = 0
    /// `.equatable()` occurrences whose build recursion did not run: their layout rows were copied and the build's calls
    /// on the state table applied again (`RK-B`, `RK-F`).
    public var retainedGrafts = 0
    /// Occurrences that built and could leave no graft record (`RK-F`).
    public var retainedGraftIneligible = 0
    /// The element requests the grafts stood for: ``elementRequests`` plus this is what a frame with no grafts counts
    /// (`RK-K`).
    public var retainedSkippedRequests = 0
    /// The layout nodes the grafts appended instead of registering.
    public var retainedGraftedNodes = 0
    /// The graft records the end of the frame copied rows for (`RK-AG`): an occurrence whose paint or prepaint left no record
    /// a later frame could graft with is not copied.
    public var retainedGraftCaptures = 0
    /// The occurrences that built and whose graft record was not made for that reason (`RK-AG`).
    public var retainedGraftCapturesSkipped = 0
    /// Units (children) the build's lazy containers realised: a `LazyVStack` or `LazyHStack` in a scroller
    /// along its axis realises the viewport and two on each side, every child otherwise (`LZ-I`).
    public var lazyUnitsRealized = 0
    /// Lines the lazy containers realised: a stack's children, a grid's rows (`LZ-I`).
    public var lazyLinesRealized = 0
    /// Lazy containers that realised everything: outside a scroller, in one of the other axis, under a `Deferred`,
    /// or holding an `if`, `switch` or `for` member (`LZ-I`).
    public var lazyUnbounded = 0
    /// Reads of an `OutlineGroup`'s `children` key path (`OG-K`): the rows' own (leaf or group) at a rebuild, an expanded
    /// group's and each row of the last window's at a validation. A collapsed group's contents are never read.
    public var outlineChildrenReads = 0
    /// Outline indexes rebuilt: once on the frame after an expansion or the data changes, never on a scroll (`OG-K`).
    public var outlineIndexRebuilds = 0
    /// Outline index validations: the root, each expanded group and each row of the last window (`OG-K`).
    public var outlineIndexValidations = 0
    /// A content `List`'s flatten (`OG-O`): row bodies, `ForEach` closures and group contents it evaluated.
    public var outlineContentEvaluations = 0
    /// Content flattens run (a cache miss, or a list the cache refuses).
    public var outlineContentRebuilds = 0
    /// Content flattens the cache stood in for: no row body, no `ForEach` closure below the top level (`OG-O`).
    public var outlineContentHits = 0
    /// Top-level `ForEach` closures called to compare the list's own content with the cache's.
    public var outlineContentChecks = 0
    /// Lines the `CodeView`s shaped: a miss in the two-frame line-layout cache (`CV-M`). A scroll shapes the
    /// rows that entered; a warm frame shapes none.
    public var codeLinesShaped = 0
    /// Rows the `CodeView`s painted: those intersecting the viewport.
    public var codeLinesPainted = 0
    /// Glyph sprites the `CodeView`s emitted for their text.
    public var codeGlyphsEmitted = 0
    /// Highlight runs the `CodeView`s' line styling visited.
    public var codeHighlightRunsVisited = 0
    /// Find matches the `CodeView`s' paint looked at: those in the shown rows, so a view of 10 000 matches visits
    /// the handful in the viewport (`CV-AE`).
    public var codeFindMatchesVisited = 0
    /// Selections the `CodeView`s' paint looked at: those touching the shown rows and a binary search's probes, so a
    /// view of 10 000 selections visits the handful in the viewport (`CV-BG`).
    public var codeSelectionsVisited = 0
    /// Rows the `Table`s realised: the window, never the data's count (`TBL-M`).
    public var tableRowsRealized = 0
    /// Body cells the `Table`s realised, frozen ones included and header cells excluded (`TBL-M`).
    public var tableCellsRealized = 0
    /// Column specs the `Table`s resolved: one per column per build (`TBL-M`).
    public var tableColumnsResolved = 0
    /// Calls the `Table`s made to `data[i]`: one per realised row per build (`TBL-M`).
    public var tableDataReads = 0
    /// Builds in which a `Table` planned cold, its viewport not yet known (`TBL-M`).
    public var tableColdFrames = 0
    /// Mask scopes the frame pushed, prepaint and paint together (`CM-A`, `CM-B`): one per clip that is drawn as an offscreen
    /// group multiplied by its shape instead of as the square box of its bounds. 0 for a tree with no crossing rounded clip and
    /// no shape-clipped group (an ellipse or path clip), so a nonzero value is a full masked group a guard can refuse.
    public var maskScopesPushed = 0
    /// Offscreen groups the frame multiplied by a shape clip (`CM-A`, `CM-B`): the groups a mask scope's leaves became, none for
    /// a scope that held a backdrop or exceeded the target limit. 0 for a tree with no crossing rounded clip and no
    /// shape-clipped group.
    public var groupsMasked = 0
    /// Group members the abandoned attempts of a redone frame entered (record 441): ``elementRequests`` is the adopted attempt's alone, so ``elementRequests`` + this is what the frame's builds did. 0 for a frame that was not redone.
    public var redoneElementRequests = 0
    /// Elements the abandoned attempts of a redone frame prepainted (record 441): ``elementPrepaints`` counts the adopted attempt alone, which on a redo that replays the rest of the frame is far below a neighbouring frame's, so compare ``elementPrepaints`` + this. 0 for a frame that was not redone.
    public var redoneElementPrepaints = 0
    /// Elements the abandoned attempts of a redone frame painted (record 441): ``elementPaints`` + this is the paint work of every attempt. 0 for a frame that was not redone.
    public var redoneElementPaints = 0
    /// `sizeThatFits` calls in the root layout runs of the abandoned attempts of a redone frame (record 441), beside ``layoutMeasureCalls``, which is the adopted attempt's. 0 for a frame that was not redone.
    public var redoneLayoutMeasureCalls = 0
    /// Layout cache hits of the abandoned attempts (record 441), beside ``layoutCacheHits``. 0 for a frame that was not redone.
    public var redoneLayoutCacheHits = 0
    /// Layout measurement bodies the abandoned attempts ran (record 441), beside ``layoutCacheMisses``. 0 for a frame that was not redone.
    public var redoneLayoutCacheMisses = 0

    /// A record with every count 0.
    public init() {}

    /// Adds one build's counters.
    package mutating func add(_ work: BuildWork) {
        builds += 1
        layoutMeasureCalls += work.measureCalls
        layoutCacheHits += work.cacheHits
        layoutCacheMisses += work.cacheMisses
        layoutMemoHits += work.memoHits
        layoutMemoMisses += work.memoMisses
        layoutMemoRootHits += work.memoRootHits
        layoutSubtreeHits += work.memoSubtreeHits
        layoutSignatureNodes += work.signatureNodesHashed
        rasterizedPixels += work.rasterizedPixels
        blurredPixels += work.blurredPixels
        contentEvaluations += work.contentEvaluations
        contentSkips += work.contentSkips
        contentRefusals += work.contentRefusals
        elementRequests += work.elementRequests
        elementPrepaints += work.elementPrepaints
        elementPaints += work.elementPaints
        retainedHits += work.retained.hits
        retainedMisses += work.retained.misses
        retainedIneligible += work.retained.ineligible
        retainedSkippedPrepaints += work.retained.skippedPrepaints
        retainedSkippedPaints += work.retained.skippedPaints
        retainedLedgerSnapshots += work.retained.ledgerSnapshots
        retainedReplayedOps += work.retained.replayedOps
        retainedPrepaintHits += work.retained.prepaintHits
        retainedPrepaintIneligible += work.retained.prepaintIneligible
        retainedRedos += work.retained.redos
        retainedRedoEscalations += work.retained.redoEscalations
        retainedBackoffFrames += work.retained.backoffFrames
        retainedTranslated += work.retained.translated
        retainedTranslationRefused += work.retained.translationRefused
        retainedGrafts += work.retained.grafts
        retainedGraftIneligible += work.retained.graftIneligible
        retainedSkippedRequests += work.retained.skippedRequests
        retainedGraftedNodes += work.retained.graftedNodes
        retainedGraftCaptures += work.retained.graftCaptures
        retainedGraftCapturesSkipped += work.retained.graftCapturesSkipped
        lazyUnitsRealized += work.lazyUnitsRealized
        lazyLinesRealized += work.lazyLinesRealized
        lazyUnbounded += work.lazyUnbounded
        outlineChildrenReads += work.outlineChildrenReads
        outlineIndexRebuilds += work.outlineIndexRebuilds
        outlineIndexValidations += work.outlineIndexValidations
        outlineContentEvaluations += work.outlineContentEvaluations
        outlineContentRebuilds += work.outlineContentRebuilds
        outlineContentHits += work.outlineContentHits
        outlineContentChecks += work.outlineContentChecks
        codeLinesShaped += work.codeLinesShaped
        codeLinesPainted += work.codeLinesPainted
        codeGlyphsEmitted += work.codeGlyphsEmitted
        codeHighlightRunsVisited += work.codeHighlightRunsVisited
        codeFindMatchesVisited += work.codeFindMatchesVisited
        codeSelectionsVisited += work.codeSelectionsVisited
        tableRowsRealized += work.tableRowsRealized
        tableCellsRealized += work.tableCellsRealized
        tableColumnsResolved += work.tableColumnsResolved
        tableDataReads += work.tableDataReads
        tableColdFrames += work.tableColdFrames
        maskScopesPushed += work.maskScopesPushed
        groupsMasked += work.groupsMasked
        redoneElementRequests += work.redoneElementRequests
        redoneElementPrepaints += work.redoneElementPrepaints
        redoneElementPaints += work.redoneElementPaints
        redoneLayoutMeasureCalls += work.redoneLayoutMeasureCalls
        redoneLayoutCacheHits += work.redoneLayoutCacheHits
        redoneLayoutCacheMisses += work.redoneLayoutCacheMisses
    }

    /// The nonzero counters as ` name=value` pairs, in declaration order, for the latency trace's trailer (`FP-W`):
    /// names never change and new ones are appended. Empty for a frame that built nothing.
    package var traceFields: String {
        var text = ""
        func put(_ name: String, _ value: Int) { if value != 0 { text += " \(name)=\(value)" } }
        put("builds", builds)
        put("layoutMeasureCalls", layoutMeasureCalls)
        put("layoutCacheHits", layoutCacheHits)
        put("layoutCacheMisses", layoutCacheMisses)
        put("layoutMemoHits", layoutMemoHits)
        put("layoutMemoMisses", layoutMemoMisses)
        put("layoutMemoRootHits", layoutMemoRootHits)
        put("layoutSubtreeHits", layoutSubtreeHits)
        put("layoutSignatureNodes", layoutSignatureNodes)
        put("rasterizedPixels", rasterizedPixels)
        put("blurredPixels", blurredPixels)
        put("contentEvaluations", contentEvaluations)
        put("contentSkips", contentSkips)
        put("contentRefusals", contentRefusals)
        put("elementRequests", elementRequests)
        put("elementPrepaints", elementPrepaints)
        put("elementPaints", elementPaints)
        put("retainedHits", retainedHits)
        put("retainedMisses", retainedMisses)
        put("retainedIneligible", retainedIneligible)
        put("retainedSkippedPrepaints", retainedSkippedPrepaints)
        put("retainedSkippedPaints", retainedSkippedPaints)
        put("retainedLedgerSnapshots", retainedLedgerSnapshots)
        put("retainedReplayedOps", retainedReplayedOps)
        put("retainedPrepaintHits", retainedPrepaintHits)
        put("retainedPrepaintIneligible", retainedPrepaintIneligible)
        put("retainedRedos", retainedRedos)
        put("retainedRedoEscalations", retainedRedoEscalations)
        put("retainedBackoffFrames", retainedBackoffFrames)
        put("retainedTranslated", retainedTranslated)
        put("retainedTranslationRefused", retainedTranslationRefused)
        put("retainedGrafts", retainedGrafts)
        put("retainedGraftIneligible", retainedGraftIneligible)
        put("retainedSkippedRequests", retainedSkippedRequests)
        put("retainedGraftedNodes", retainedGraftedNodes)
        put("retainedGraftCaptures", retainedGraftCaptures)
        put("retainedGraftCapturesSkipped", retainedGraftCapturesSkipped)
        put("lazyUnitsRealized", lazyUnitsRealized)
        put("lazyLinesRealized", lazyLinesRealized)
        put("lazyUnbounded", lazyUnbounded)
        put("outlineChildrenReads", outlineChildrenReads)
        put("outlineIndexRebuilds", outlineIndexRebuilds)
        put("outlineIndexValidations", outlineIndexValidations)
        put("outlineContentEvaluations", outlineContentEvaluations)
        put("outlineContentRebuilds", outlineContentRebuilds)
        put("outlineContentHits", outlineContentHits)
        put("outlineContentChecks", outlineContentChecks)
        put("codeLinesShaped", codeLinesShaped)
        put("codeLinesPainted", codeLinesPainted)
        put("codeGlyphsEmitted", codeGlyphsEmitted)
        put("codeHighlightRunsVisited", codeHighlightRunsVisited)
        put("codeFindMatchesVisited", codeFindMatchesVisited)
        put("codeSelectionsVisited", codeSelectionsVisited)
        put("tableRowsRealized", tableRowsRealized)
        put("tableCellsRealized", tableCellsRealized)
        put("tableColumnsResolved", tableColumnsResolved)
        put("tableDataReads", tableDataReads)
        put("tableColdFrames", tableColdFrames)
        put("maskScopesPushed", maskScopesPushed)
        put("groupsMasked", groupsMasked)
        put("redoneElementRequests", redoneElementRequests)
        put("redoneElementPrepaints", redoneElementPrepaints)
        put("redoneElementPaints", redoneElementPaints)
        put("redoneLayoutMeasureCalls", redoneLayoutMeasureCalls)
        put("redoneLayoutCacheHits", redoneLayoutCacheHits)
        put("redoneLayoutCacheMisses", redoneLayoutCacheMisses)
        return text
    }
}
