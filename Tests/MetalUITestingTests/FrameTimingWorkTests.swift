import Foundation
@testable import MetalUI
import MetalUIPlatform
import MetalUIScene
import MetalUITesting
#if canImport(Darwin)
import MetalUITestSupport
#endif
import Testing

// Work counters on the frame instrumentation (ruling `FP-W`, record 489): `FrameTimingSample.work`, the latency trace's
// trailing `name=value` fields and the `frame=<index>` prefix of the retained trace.

/// Every counter `FrameTimingWork` has, beside the `FrameWork` field it must equal.
private var workPairs: [(String, KeyPath<FrameTimingWork, Int>, KeyPath<FrameWork, Int>)] { [
    ("builds", \FrameTimingWork.builds, \FrameWork.builds),
    ("layoutMeasureCalls", \FrameTimingWork.layoutMeasureCalls, \FrameWork.layoutMeasureCalls),
    ("layoutCacheHits", \FrameTimingWork.layoutCacheHits, \FrameWork.layoutCacheHits),
    ("layoutCacheMisses", \FrameTimingWork.layoutCacheMisses, \FrameWork.layoutCacheMisses),
    ("layoutMemoHits", \FrameTimingWork.layoutMemoHits, \FrameWork.layoutMemoHits),
    ("layoutMemoMisses", \FrameTimingWork.layoutMemoMisses, \FrameWork.layoutMemoMisses),
    ("layoutMemoRootHits", \FrameTimingWork.layoutMemoRootHits, \FrameWork.layoutMemoRootHits),
    ("layoutSubtreeHits", \FrameTimingWork.layoutSubtreeHits, \FrameWork.layoutSubtreeHits),
    ("layoutSignatureNodes", \FrameTimingWork.layoutSignatureNodes, \FrameWork.layoutSignatureNodes),
    ("rasterizedPixels", \FrameTimingWork.rasterizedPixels, \FrameWork.rasterizedPixels),
    ("blurredPixels", \FrameTimingWork.blurredPixels, \FrameWork.blurredPixels),
    ("contentEvaluations", \FrameTimingWork.contentEvaluations, \FrameWork.contentEvaluations),
    ("contentSkips", \FrameTimingWork.contentSkips, \FrameWork.contentSkips),
    ("contentRefusals", \FrameTimingWork.contentRefusals, \FrameWork.contentRefusals),
    ("elementRequests", \FrameTimingWork.elementRequests, \FrameWork.elementRequests),
    ("elementPrepaints", \FrameTimingWork.elementPrepaints, \FrameWork.elementPrepaints),
    ("elementPaints", \FrameTimingWork.elementPaints, \FrameWork.elementPaints),
    ("retainedHits", \FrameTimingWork.retainedHits, \FrameWork.retainedHits),
    ("retainedMisses", \FrameTimingWork.retainedMisses, \FrameWork.retainedMisses),
    ("retainedIneligible", \FrameTimingWork.retainedIneligible, \FrameWork.retainedIneligible),
    ("retainedSkippedPrepaints", \FrameTimingWork.retainedSkippedPrepaints, \FrameWork.retainedSkippedPrepaints),
    ("retainedSkippedPaints", \FrameTimingWork.retainedSkippedPaints, \FrameWork.retainedSkippedPaints),
    ("retainedLedgerSnapshots", \FrameTimingWork.retainedLedgerSnapshots, \FrameWork.retainedLedgerSnapshots),
    ("retainedReplayedOps", \FrameTimingWork.retainedReplayedOps, \FrameWork.retainedReplayedOps),
    ("retainedPrepaintHits", \FrameTimingWork.retainedPrepaintHits, \FrameWork.retainedPrepaintHits),
    ("retainedPrepaintIneligible", \FrameTimingWork.retainedPrepaintIneligible, \FrameWork.retainedPrepaintIneligible),
    ("retainedRedos", \FrameTimingWork.retainedRedos, \FrameWork.retainedRedos),
    ("retainedRedoEscalations", \FrameTimingWork.retainedRedoEscalations, \FrameWork.retainedRedoEscalations),
    ("retainedBackoffFrames", \FrameTimingWork.retainedBackoffFrames, \FrameWork.retainedBackoffFrames),
    ("retainedTranslated", \FrameTimingWork.retainedTranslated, \FrameWork.retainedTranslated),
    ("retainedTranslationRefused", \FrameTimingWork.retainedTranslationRefused, \FrameWork.retainedTranslationRefused),
    ("retainedGrafts", \FrameTimingWork.retainedGrafts, \FrameWork.retainedGrafts),
    ("retainedGraftIneligible", \FrameTimingWork.retainedGraftIneligible, \FrameWork.retainedGraftIneligible),
    ("retainedSkippedRequests", \FrameTimingWork.retainedSkippedRequests, \FrameWork.retainedSkippedRequests),
    ("retainedGraftedNodes", \FrameTimingWork.retainedGraftedNodes, \FrameWork.retainedGraftedNodes),
    ("retainedGraftCaptures", \FrameTimingWork.retainedGraftCaptures, \FrameWork.retainedGraftCaptures),
    ("retainedGraftCapturesSkipped", \FrameTimingWork.retainedGraftCapturesSkipped, \FrameWork.retainedGraftCapturesSkipped),
    ("lazyUnitsRealized", \FrameTimingWork.lazyUnitsRealized, \FrameWork.lazyUnitsRealized),
    ("lazyLinesRealized", \FrameTimingWork.lazyLinesRealized, \FrameWork.lazyLinesRealized),
    ("lazyUnbounded", \FrameTimingWork.lazyUnbounded, \FrameWork.lazyUnbounded),
    ("outlineChildrenReads", \FrameTimingWork.outlineChildrenReads, \FrameWork.outlineChildrenReads),
    ("outlineIndexRebuilds", \FrameTimingWork.outlineIndexRebuilds, \FrameWork.outlineIndexRebuilds),
    ("outlineIndexValidations", \FrameTimingWork.outlineIndexValidations, \FrameWork.outlineIndexValidations),
    ("outlineContentEvaluations", \FrameTimingWork.outlineContentEvaluations, \FrameWork.outlineContentEvaluations),
    ("outlineContentRebuilds", \FrameTimingWork.outlineContentRebuilds, \FrameWork.outlineContentRebuilds),
    ("outlineContentHits", \FrameTimingWork.outlineContentHits, \FrameWork.outlineContentHits),
    ("outlineContentChecks", \FrameTimingWork.outlineContentChecks, \FrameWork.outlineContentChecks),
    ("codeLinesShaped", \FrameTimingWork.codeLinesShaped, \FrameWork.codeLinesShaped),
    ("codeLinesPainted", \FrameTimingWork.codeLinesPainted, \FrameWork.codeLinesPainted),
    ("codeGlyphsEmitted", \FrameTimingWork.codeGlyphsEmitted, \FrameWork.codeGlyphsEmitted),
    ("codeHighlightRunsVisited", \FrameTimingWork.codeHighlightRunsVisited, \FrameWork.codeHighlightRunsVisited),
    ("codeFindMatchesVisited", \FrameTimingWork.codeFindMatchesVisited, \FrameWork.codeFindMatchesVisited),
    ("codeSelectionsVisited", \FrameTimingWork.codeSelectionsVisited, \FrameWork.codeSelectionsVisited),
    ("tableRowsRealized", \FrameTimingWork.tableRowsRealized, \FrameWork.tableRowsRealized),
    ("tableCellsRealized", \FrameTimingWork.tableCellsRealized, \FrameWork.tableCellsRealized),
    ("tableColumnsResolved", \FrameTimingWork.tableColumnsResolved, \FrameWork.tableColumnsResolved),
    ("tableDataReads", \FrameTimingWork.tableDataReads, \FrameWork.tableDataReads),
    ("tableColdFrames", \FrameTimingWork.tableColdFrames, \FrameWork.tableColdFrames),
    ("maskScopesPushed", \FrameTimingWork.maskScopesPushed, \FrameWork.maskScopesPushed),
    ("groupsMasked", \FrameTimingWork.groupsMasked, \FrameWork.groupsMasked),
    ("redoneElementRequests", \FrameTimingWork.redoneElementRequests, \FrameWork.redoneElementRequests),
    ("redoneElementPrepaints", \FrameTimingWork.redoneElementPrepaints, \FrameWork.redoneElementPrepaints),
    ("redoneElementPaints", \FrameTimingWork.redoneElementPaints, \FrameWork.redoneElementPaints),
    ("redoneLayoutMeasureCalls", \FrameTimingWork.redoneLayoutMeasureCalls, \FrameWork.redoneLayoutMeasureCalls),
    ("redoneLayoutCacheHits", \FrameTimingWork.redoneLayoutCacheHits, \FrameWork.redoneLayoutCacheHits),
    ("redoneLayoutCacheMisses", \FrameTimingWork.redoneLayoutCacheMisses, \FrameWork.redoneLayoutCacheMisses)
] }

private func differences(_ work: FrameTimingWork, _ frame: FrameWork) -> [String] {
    workPairs.compactMap { work[keyPath: $0.1] == frame[keyPath: $0.2] ? nil : "\($0.0): \(work[keyPath: $0.1]) vs \(frame[keyPath: $0.2])" }
}

/// 1 — each sample's counters equal the harness's `FrameWork` for the same frame, every field, over the double-miss fixture's
/// change, settle and idle frames (so retained, graft and element counters are nonzero somewhere). **Mutations:** `noteBuild` not
/// called; `add` skipping the retained counters; `add` taking `measureCalls` for `cacheHits`.
@Test @MainActor func aSamplesCountersEqualTheHarnessWorkFrameForFrame() throws {
    let (window, model) = try doubleMissWindow(.value)
    let timing = FrameTiming()
    window.window.frameTiming = timing
    _ = doubleMissStep(window, model, arm: .value, changed: [1, 4], to: 3)
    _ = doubleMissStep(window, model, arm: .value, changed: [2], to: 5)
    window.window.setNeedsRedraw(); window.tick()
    let samples = timing.samples
    // `doubleMissStep` resets the harness's history between its steps: the frames it kept are the last samples' frames.
    let frames = window.frameWork
    try #require(frames.count >= 3 && frames.count <= samples.count)
    for (sample, frame) in zip(samples.suffix(frames.count), frames) {
        #expect(differences(sample.work, frame).isEmpty, "frame \(sample.frameIndex): \(differences(sample.work, frame))")
    }
    #expect(samples.contains { $0.work.elementRequests > 0 && $0.work.retainedMisses > 0 }, "the fixture exercised the counters")
    #expect(samples.allSatisfy { $0.work.builds >= 1 })
}

/// 2 — a latency line carries the nonzero counters after every earlier field, which are unchanged: the line with the counters cut
/// off equals the line of a sample with no work. **Mutations:** the fields written before `dirty=`; every counter written, zeros
/// included.
@Test @MainActor func aTraceLineCarriesTheCountersAfterTheOldFields() throws {
    let (window, model) = try doubleMissWindow(.value)
    let timing = FrameTiming()
    window.window.frameTiming = timing
    _ = doubleMissStep(window, model, arm: .value, changed: [1], to: 3)
    let sample = try #require(timing.samples.last { $0.work.retainedMisses > 0 })
    let line = FrameTiming.traceLine(for: sample, interval: nil)
    var bare = sample
    bare.work = FrameTimingWork()
    let old = FrameTiming.traceLine(for: bare, interval: nil)
    #expect(line.hasPrefix(old), "\(line)")
    let tail = String(line.dropFirst(old.count))
    #expect(tail.contains(" builds=\(sample.work.builds)") && tail.contains(" elementRequests=\(sample.work.elementRequests)"), "\(tail)")
    #expect(tail.contains(" retainedMisses=\(sample.work.retainedMisses)"))
    #expect(!tail.contains("=0"), "zeros are left out: \(tail)")
    #expect(old == FrameTiming.traceLine(for: bare, interval: nil) && !old.contains("builds="))
}

/// 3 — the retained trace's lines carry the frame index of the latency trace's line for that frame, and `-` with no timing.
/// **Mutations:** `beginFrame` not setting the index; the prefix dropped; the index set to `framesRecorded + 1`.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 paints a hit as a miss")) @MainActor
func theRetainedTraceCarriesTheLatencyTracesFrameIndex() throws {
    let (window, model) = try doubleMissWindow(.value)
    let untimed = collectTrace { _ = doubleMissStep(window, model, arm: .value, changed: [1, 4], to: 3) }
    try #require(!untimed.isEmpty)
    #expect(untimed.allSatisfy { $0.hasPrefix("frame=- retained ") }, "\(untimed.prefix(3))")
    let timing = FrameTiming()
    window.window.frameTiming = timing
    var lines: [String] = []
    RetainedTrace.sink = { lines.append($0) }
    defer { RetainedTrace.sink = nil }
    window.window.setNeedsRedraw(); window.tick()
    _ = doubleMissStep(window, model, arm: .value, changed: [2], to: 5)
    RetainedTrace.sink = nil
    try #require(!lines.isEmpty)
    let indexes = Set(lines.compactMap { line -> UInt64? in
        guard line.hasPrefix("frame="), let word = line.split(separator: " ").first else { return nil }
        return UInt64(word.dropFirst("frame=".count))
    })
    try #require(!indexes.isEmpty && lines.allSatisfy { $0.hasPrefix("frame=") && $0.contains(" retained ") }, "\(lines.prefix(3))")
    let recorded = Set(timing.samples.map(\.frameIndex))
    #expect(indexes.isSubset(of: recorded), "trace \(indexes) vs samples \(recorded)")
    // The frame whose sample has the misses is the frame whose lines name its index.
    let missing = Set(lines.filter { $0.contains(" retained paint miss") }.compactMap { $0.split(separator: " ").first.flatMap { UInt64($0.dropFirst(6)) } })
    let missed = Set(timing.samples.filter { $0.work.retainedMisses > 0 }.map(\.frameIndex))
    #expect(!missing.isEmpty && missing.isSubset(of: missed), "lines \(missing) vs samples \(missed)")
}

/// 4 — the off path: a window with no timing builds no counters and a retained trace line names no frame; the sample ring is the one
/// allocation. The size of a sample is pinned. **Mutations:** the counters collected with no timing (the allocation test below
/// goes red); a field added to `FrameTimingWork`.
@Test @MainActor func aWindowWithNoTimingRecordsNoWork() throws {
    let (window, model) = try doubleMissWindow(.value)
    #expect(window.window.frameTiming == nil)
    _ = doubleMissStep(window, model, arm: .value, changed: [1], to: 3)
    #expect(RetainedTrace.frameIndex == nil)
    #expect(MemoryLayout<FrameTimingWork>.stride == 528, "FrameTimingWork grew: the ring holds 512 samples")
}

/// 6 — every counter takes the `BuildWork` field of its own name: each source field gets a distinct value and each counter must read
/// exactly its value, and a second build adds. **Mutations:** `layoutCacheHits` read from `measureCalls` (the fixture's frames
/// leave both 0, so only distinct values see it); any counter left out of `add`.
@Test @MainActor func everyCounterTakesItsOwnBuildWorkField() {
    var build = BuildWork(measureCalls: 0, cacheHits: 0, cacheMisses: 0, rasterizedPixels: 0, blurredPixels: 0)
    build.measureCalls = 2
    build.cacheHits = 3
    build.cacheMisses = 4
    build.memoHits = 5
    build.memoMisses = 6
    build.memoRootHits = 7
    build.memoSubtreeHits = 8
    build.signatureNodesHashed = 9
    build.rasterizedPixels = 10
    build.blurredPixels = 11
    build.contentEvaluations = 12
    build.contentSkips = 13
    build.contentRefusals = 14
    build.elementRequests = 15
    build.elementPrepaints = 16
    build.elementPaints = 17
    build.retained.hits = 18
    build.retained.misses = 19
    build.retained.ineligible = 20
    build.retained.skippedPrepaints = 21
    build.retained.skippedPaints = 22
    build.retained.ledgerSnapshots = 23
    build.retained.replayedOps = 24
    build.retained.prepaintHits = 25
    build.retained.prepaintIneligible = 26
    build.retained.redos = 27
    build.retained.redoEscalations = 28
    build.retained.backoffFrames = 29
    build.retained.translated = 30
    build.retained.translationRefused = 31
    build.retained.grafts = 32
    build.retained.graftIneligible = 33
    build.retained.skippedRequests = 34
    build.retained.graftedNodes = 35
    build.retained.graftCaptures = 36
    build.retained.graftCapturesSkipped = 37
    build.lazyUnitsRealized = 38
    build.lazyLinesRealized = 39
    build.lazyUnbounded = 40
    build.outlineChildrenReads = 41
    build.outlineIndexRebuilds = 42
    build.outlineIndexValidations = 43
    build.outlineContentEvaluations = 44
    build.outlineContentRebuilds = 45
    build.outlineContentHits = 46
    build.outlineContentChecks = 47
    build.codeLinesShaped = 48
    build.codeLinesPainted = 49
    build.codeGlyphsEmitted = 50
    build.codeHighlightRunsVisited = 51
    build.codeFindMatchesVisited = 52
    build.codeSelectionsVisited = 53
    build.tableRowsRealized = 54
    build.tableCellsRealized = 55
    build.tableColumnsResolved = 56
    build.tableDataReads = 57
    build.tableColdFrames = 58
    build.maskScopesPushed = 59
    build.groupsMasked = 60
    build.redoneElementRequests = 61
    build.redoneElementPrepaints = 62
    build.redoneElementPaints = 63
    build.redoneLayoutMeasureCalls = 64
    build.redoneLayoutCacheHits = 65
    build.redoneLayoutCacheMisses = 66
    var work = FrameTimingWork()
    work.add(build)
    let expected: [(String, Int, Int)] = [
    ("layoutMeasureCalls", work.layoutMeasureCalls, 2),
    ("layoutCacheHits", work.layoutCacheHits, 3),
    ("layoutCacheMisses", work.layoutCacheMisses, 4),
    ("layoutMemoHits", work.layoutMemoHits, 5),
    ("layoutMemoMisses", work.layoutMemoMisses, 6),
    ("layoutMemoRootHits", work.layoutMemoRootHits, 7),
    ("layoutSubtreeHits", work.layoutSubtreeHits, 8),
    ("layoutSignatureNodes", work.layoutSignatureNodes, 9),
    ("rasterizedPixels", work.rasterizedPixels, 10),
    ("blurredPixels", work.blurredPixels, 11),
    ("contentEvaluations", work.contentEvaluations, 12),
    ("contentSkips", work.contentSkips, 13),
    ("contentRefusals", work.contentRefusals, 14),
    ("elementRequests", work.elementRequests, 15),
    ("elementPrepaints", work.elementPrepaints, 16),
    ("elementPaints", work.elementPaints, 17),
    ("retainedHits", work.retainedHits, 18),
    ("retainedMisses", work.retainedMisses, 19),
    ("retainedIneligible", work.retainedIneligible, 20),
    ("retainedSkippedPrepaints", work.retainedSkippedPrepaints, 21),
    ("retainedSkippedPaints", work.retainedSkippedPaints, 22),
    ("retainedLedgerSnapshots", work.retainedLedgerSnapshots, 23),
    ("retainedReplayedOps", work.retainedReplayedOps, 24),
    ("retainedPrepaintHits", work.retainedPrepaintHits, 25),
    ("retainedPrepaintIneligible", work.retainedPrepaintIneligible, 26),
    ("retainedRedos", work.retainedRedos, 27),
    ("retainedRedoEscalations", work.retainedRedoEscalations, 28),
    ("retainedBackoffFrames", work.retainedBackoffFrames, 29),
    ("retainedTranslated", work.retainedTranslated, 30),
    ("retainedTranslationRefused", work.retainedTranslationRefused, 31),
    ("retainedGrafts", work.retainedGrafts, 32),
    ("retainedGraftIneligible", work.retainedGraftIneligible, 33),
    ("retainedSkippedRequests", work.retainedSkippedRequests, 34),
    ("retainedGraftedNodes", work.retainedGraftedNodes, 35),
    ("retainedGraftCaptures", work.retainedGraftCaptures, 36),
    ("retainedGraftCapturesSkipped", work.retainedGraftCapturesSkipped, 37),
    ("lazyUnitsRealized", work.lazyUnitsRealized, 38),
    ("lazyLinesRealized", work.lazyLinesRealized, 39),
    ("lazyUnbounded", work.lazyUnbounded, 40),
    ("outlineChildrenReads", work.outlineChildrenReads, 41),
    ("outlineIndexRebuilds", work.outlineIndexRebuilds, 42),
    ("outlineIndexValidations", work.outlineIndexValidations, 43),
    ("outlineContentEvaluations", work.outlineContentEvaluations, 44),
    ("outlineContentRebuilds", work.outlineContentRebuilds, 45),
    ("outlineContentHits", work.outlineContentHits, 46),
    ("outlineContentChecks", work.outlineContentChecks, 47),
    ("codeLinesShaped", work.codeLinesShaped, 48),
    ("codeLinesPainted", work.codeLinesPainted, 49),
    ("codeGlyphsEmitted", work.codeGlyphsEmitted, 50),
    ("codeHighlightRunsVisited", work.codeHighlightRunsVisited, 51),
    ("codeFindMatchesVisited", work.codeFindMatchesVisited, 52),
    ("codeSelectionsVisited", work.codeSelectionsVisited, 53),
    ("tableRowsRealized", work.tableRowsRealized, 54),
    ("tableCellsRealized", work.tableCellsRealized, 55),
    ("tableColumnsResolved", work.tableColumnsResolved, 56),
    ("tableDataReads", work.tableDataReads, 57),
    ("tableColdFrames", work.tableColdFrames, 58),
    ("maskScopesPushed", work.maskScopesPushed, 59),
    ("groupsMasked", work.groupsMasked, 60),
    ("redoneElementRequests", work.redoneElementRequests, 61),
    ("redoneElementPrepaints", work.redoneElementPrepaints, 62),
    ("redoneElementPaints", work.redoneElementPaints, 63),
    ("redoneLayoutMeasureCalls", work.redoneLayoutMeasureCalls, 64),
    ("redoneLayoutCacheHits", work.redoneLayoutCacheHits, 65),
    ("redoneLayoutCacheMisses", work.redoneLayoutCacheMisses, 66)
    ]
    for (name, got, want) in expected { #expect(got == want, "\(name): \(got) vs \(want)") }
    #expect(work.builds == 1)
    work.add(build)
    #expect(work.builds == 2 && work.elementRequests == 2 * build.elementRequests && work.layoutCacheHits == 2 * build.cacheHits)
    #expect(Set(expected.map(\.2)).count == expected.count, "the values are distinct")
}

#if canImport(Darwin)
/// 5 — cost: a steady frame with a timing installed allocates at most the pinned number more than the same frame with none, and the
/// element requests are equal. **Mutations:** `buildWork(of:)` called twice; a counter dictionary added to the sample.
@Test @MainActor func timingTheWorkCountersCostsABoundedNumberOfAllocations() throws {
    let off = try doubleMissWindow(.value), on = try doubleMissWindow(.value)
    on.0.window.frameTiming = FrameTiming()
    func work(_ pair: (TestWindow, DMModel)) { pair.0.window.setNeedsRedraw(); pair.0.tick() }
    for _ in 0..<4 { work(off); work(on) }
    var offCounts: [Int] = [], onCounts: [Int] = []
    for _ in 0..<5 {
        offCounts.append(try #require(countAllocations { work(off) }))
        onCounts.append(try #require(countAllocations { work(on) }))
    }
    #expect(off.0.lastFrameWork.elementRequests == on.0.lastFrameWork.elementRequests)
    let offLeast = try #require(offCounts.min()), onLeast = try #require(onCounts.min())
    let added = onLeast - offLeast
    #expect(added <= 0, "added \(added): off \(offCounts) on \(onCounts)")
    // Master's measured steady frame of this fixture (`SWIFT_DETERMINISTIC_HASHING` unset and set alike): 4496 allocations, 1 request.
    #expect(offLeast <= 4496 && onLeast <= 4496, "off \(offCounts) on \(onCounts)")
    #expect(off.0.lastFrameWork.elementRequests == 1)
}
#endif
