import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Observation
import Testing

// Native view hosting, stage 3 (`NV-D`, record 492): content MetalUI paints over a hosted view is drawn into a second layer
// above it, only on a frame where something painted after the view overlaps a visible one. Read through the headless
// renderer's record of the cut and the base and overlay runs, over `FakeRep` (the stage 1 fixture). The Metal side (two
// drawables, the late acquire, the idle release) is `SplitFrameTests` in `MetalUIRenderTests`, the AppKit side
// `AppKitNativeViewHostingTests`. SwiftUI's side is the human check `NVH` (design §10).

private let nvView = SizeD(width: 200, height: 150)

/// A 400 x 300 window over `content`, settled.
@MainActor private func splitWindow(options: HeadlessPlatformWindow.Options = .init(),
                                    @ElementBuilder _ content: @escaping @MainActor () -> some ElementGroup) throws -> TestWindow {
    let w = try harnessWindow(size: sz(400, 300), options: options) {
        ZStack(alignment: .topLeading) { content() }.frame(width: Pixels(400), height: Pixels(300), alignment: .topLeading)
    }
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func redrawn(_ w: TestWindow, _ times: Int = 1) {
    for _ in 0..<times { w.window.setNeedsRedraw(); w.tick() }
}

/// A coloured block of `width` x `height` at (x, y) in the ZStack's top-left space.
@MainActor private func block(_ x: Float, _ y: Float, _ width: Float, _ height: Float) -> some Element {
    Color.red.frame(width: Pixels(width), height: Pixels(height)).offset(x: Pixels(x), y: Pixels(y))
}

/// A flag a tree reads, written by a test.
@Observable @MainActor private final class NVSplitFlag { var on = false }

private func total(_ runs: [DrawRun]) -> Int { runs.reduce(0) { $0 + $1.count } }

// MARK: The trigger

/// A ZStack sibling painted after the view and over it splits; the cut is where the view painted, the overlay is the sibling
/// and the base everything before. Mutation: the scan never answering true (no split), or the cut taken after the sibling
/// (the sibling stays in the base).
@Test @MainActor func aZStackSiblingOverTheViewSplitsTheFrame() throws {
    let log = NVLog()
    let w = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        block(50, 50, 40, 40)
    }
    let split = try #require(w.lastNativeSplit, "a sibling over the view splits")
    #expect(w.lastFrameDrawables == 2)
    #expect(split.cut.layer == 0)
    #expect(split.overlay.count == 1 && split.overlay[0].kind == .rect && split.overlay[0].count == 1, "\(split.overlay)")
    #expect(total(split.base) + total(split.overlay) == total(w.scene.drawList), "the halves are the whole draw list")
    // The recorder was told: a cut for the frame, and the overlay shown once.
    #expect(w.nativeOverlayCuts.last == .some(split.cut))
    #expect(w.nativeOverlayVisibility == [true])
}

/// Content that does not overlap a visible view does not split: a sibling beside it, and a divider that only touches its edge
/// (half-open). One point of overlap splits. Mutations: a closed test (the divider splits), an unclipped rect list.
@Test @MainActor func aSiblingBesideTheViewOrAbuttingItDoesNotSplit() throws {
    let log = NVLog()
    let beside = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        block(260, 200, 40, 40)
    }
    #expect(beside.lastNativeSplit == nil && beside.lastFrameDrawables == 1 && beside.splitFrames == 0)
    let divider = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        block(200, 0, 2, 150)   // the view is 0..200: x = 200 only touches
    }
    #expect(divider.lastNativeSplit == nil, "an abutting divider does not split")
    let overlapping = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        block(199, 0, 2, 150)
    }
    #expect(overlapping.lastNativeSplit != nil, "one point of overlap does")
    #expect(divider.nativeOverlayVisibility.isEmpty && beside.nativeOverlayVisibility.isEmpty, "never shown")
}

/// What is painted before the view, even over its rect, is under it and does not split. Mutation: a cut at the start of the
/// scene.
@Test @MainActor func contentPaintedBeforeTheViewDoesNotSplit() throws {
    let log = NVLog()
    let w = try splitWindow {
        block(50, 50, 40, 40)
        FakeRep(name: "v", log: log, fits: nvView)
    }
    #expect(w.lastNativeSplit == nil && w.lastFrameDrawables == 1)
}

/// A hidden or culled view splits nothing: `.hidden()` paints no placement, and a view scrolled out has no visible rect.
@Test @MainActor func aHiddenViewSplitsNothing() throws {
    let log = NVLog()
    let w = try splitWindow {
        Box { FakeRep(name: "v", log: log, fits: nvView) }.hidden()
        block(50, 50, 40, 40)
    }
    #expect(w.lastNativeSplit == nil && w.window.nativeOverlapScans == 0, "scans \(w.window.nativeOverlapScans)")
}

/// A popover whose panel lies over the view splits; one whose panel is elsewhere does not. The popover is a layer-1
/// presentation: the cut is in layer 0 where the view painted, so the whole of layer 1 is the overlay. Mutation: the layer left
/// out of the cut (the panel stays in the base).
@Test @MainActor func aPopoverOverTheViewSplitsAndOneElsewhereDoesNot() throws {
    let log = NVLog()
    func window(over: Bool) throws -> TestWindow {
        try splitWindow {
            if over {
                VStack(spacing: 0) {
                    Button("Open") {}
                        .popover(isPresented: .constant(true)) { Text("Panel").frame(width: Pixels(60), height: Pixels(20)) }
                    FakeRep(name: "v", log: log, fits: nvView)
                }
            } else {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        Button("Open") {}
                            .popover(isPresented: .constant(true)) { Text("Panel").frame(width: Pixels(60), height: Pixels(20)) }
                    }.frame(width: Pixels(100))
                    Color.clear.frame(width: Pixels(100))
                    FakeRep(name: "v", log: log, fits: nvView)
                }
            }
        }
    }
    let over = try window(over: true)
    let split = try #require(over.lastNativeSplit, "a panel over the view splits")
    #expect(split.cut.layer == 0)
    #expect(!split.overlay.isEmpty && over.lastFrameDrawables == 2)
    let layers = (0..<over.scene.rects.count).map { over.scene.layer(of: .rect, at: $0) }
    #expect(layers.contains(1), "the panel is on layer 1")
    let elsewhere = try window(over: false)
    #expect(elsewhere.lastNativeSplit == nil && elsewhere.lastFrameDrawables == 1, "a panel beside the view does not")
}

/// The drawn alert's scrim is a window-sized wash painted above everything: it overlaps the view and splits, and the overlay
/// holds it, so the premultiplied overlay dims the view (the sheet's wash is the same shape, `feat/sheet`). Mutation: the
/// scan skipping the highest layer.
@Test @MainActor func aWindowSizedWashOverTheViewSplits() throws {
    let log = NVLog()
    let shown = NVSplitFlag()
    let w = try splitWindow(options: .init(presentsAlertsNatively: false)) {
        FakeRep(name: "v", log: log, fits: nvView)
            .alert("Wash", isPresented: Binding(get: { shown.on }, set: { shown.on = $0 })) { Button("OK") {} }
    }
    #expect(w.lastNativeSplit == nil, "nothing over the view yet")
    shown.on = true
    redrawn(w, 2)
    let split = try #require(w.lastNativeSplit, "the scrim and the panel split")
    #expect(w.lastFrameDrawables == 2 && split.overlay.contains { $0.kind == .rect })
    // The window-sized scrim is in the overlay half.
    let scrimIndex = try #require((0..<w.scene.rects.count).first {
        w.scene.rects[$0].bounds.size.width >= 400 && w.scene.rects[$0].bounds.size.height >= 300
    })
    let inOverlay = split.overlay.contains { $0.kind == .rect && ($0.start..<($0.start + $0.count)).contains(scrimIndex) }
    #expect(inOverlay, "the wash draws in the overlay, above the view")
    shown.on = false
    redrawn(w, 2)
    #expect(w.lastNativeSplit == nil && w.nativeOverlayVisibility == [true, false])
}

// MARK: Where the cut falls

/// A hosted view inside a popover paints in layer 1: the cut is within layer 1, so layer 0 and the panel's own chrome stay in
/// the base and only what the popover paints after the view is the overlay. Mutation: the cut's layer taken as 0 (everything
/// of layer 1, the chrome included, in the overlay).
@Test @MainActor func aHostedViewInsideAPopoverCutsWithinLayerOne() throws {
    let log = NVLog()
    let w = try splitWindow {
        Button("Open") {}
            .popover(isPresented: .constant(true)) {
                ZStack(alignment: .topLeading) {
                    FakeRep(name: "p", log: log, fits: SizeD(width: 100, height: 60))
                    block(10, 10, 20, 20)
                }.frame(width: Pixels(100), height: Pixels(60), alignment: .topLeading)
            }
    }
    let split = try #require(w.lastNativeSplit)
    #expect(split.cut.layer == 1, "the cut is within the popover's layer")
    #expect(split.overlay.count == 1 && split.overlay[0].kind == .rect && split.overlay[0].count == 1, "\(split.overlay)")
    let chromeLayers = split.base.flatMap { run -> [Int] in
        guard run.kind == .rect else { return [] }
        return (run.start..<(run.start + run.count)).map { w.scene.layer(of: .rect, at: $0) }
    }
    #expect(chromeLayers.contains(0) && chromeLayers.contains(1), "layer 0 and the panel chrome are in the base: \(chromeLayers)")
}

/// A hosted view inside an opacity group has its cut after the group's quad: what the group painted after the view stays
/// beneath it (divergence 1144), and a sibling painted after the group is the overlay. Without that sibling there is no split
/// even though the group's own content overlaps. Mutation: the pending cut resolved where the view painted (the group's quad
/// falls in the overlay), or never resolved (no cut).
@Test @MainActor func aHostedViewInsideAGroupCutsAfterTheGroupsQuad() throws {
    let log = NVLog()
    let alone = try splitWindow {
        ZStack(alignment: .topLeading) {
            FakeRep(name: "g", log: log, fits: nvView)
            block(50, 50, 40, 40)
            block(80, 80, 40, 40)   // two leaves: one is only faded in place, never a group
        }.compositingGroup().opacity(0.5)
    }
    #expect(alone.scene.groups.count == 1, "the opacity is a group")
    #expect(alone.lastNativeSplit == nil, "what the group paints after the view stays beneath it: no split")
    let after = try splitWindow {
        ZStack(alignment: .topLeading) {
            FakeRep(name: "g", log: log, fits: nvView)
            block(50, 50, 40, 40)
            block(80, 80, 40, 40)   // two leaves: one is only faded in place, never a group
        }.compositingGroup().opacity(0.5)
        block(10, 10, 30, 30)
    }
    let split = try #require(after.lastNativeSplit, "a sibling after the group is over the view")
    #expect(split.overlay.count == 1 && split.overlay[0].kind == .rect, "only the sibling: \(split.overlay)")
    #expect(split.base.contains { $0.kind == .group }, "the group's quad is in the base")
}

/// Two hosted views: the cut is the lowest one's, so what paints between them is in the overlay and paints above both
/// (divergence 1142). Mutation: the highest view's cut (the between-content stays in the base).
@Test @MainActor func theCutIsTheLowestHostedViewsAndBetweenContentPaintsAboveBoth() throws {
    let log = NVLog()
    let w = try splitWindow {
        FakeRep(name: "a", log: log, fits: SizeD(width: 100, height: 100))
        block(300, 200, 20, 20)
        FakeRep(name: "b", log: log, fits: SizeD(width: 100, height: 100)).offset(x: Pixels(200), y: Pixels(0))
        block(210, 10, 20, 20)
    }
    let split = try #require(w.lastNativeSplit, "the last block is over the second view")
    #expect(split.overlay.first?.kind == .rect && total(split.overlay) == 2,
            "both blocks are the overlay, the one between the views included: \(split.overlay)")
}

// MARK: One drawable, and the cost of looking

/// A frame with nothing over the view takes one drawable and presents async; a window that never hosts a view never scans.
/// Mutations: the split decided without the overlap (every hosted frame takes two), the scan run for a registry-less window.
@Test @MainActor func withNoOverlapThereIsOneDrawableAndNoScanWithoutAView() throws {
    let log = NVLog()
    let w = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        block(260, 200, 40, 40)
    }
    redrawn(w, 3)
    #expect(w.lastFrameDrawables == 1 && w.splitFrames == 0)
    #expect(w.window.nativeOverlapScans > 0, "a hosted view's frame is scanned")
    let none = try splitWindow { block(50, 50, 40, 40) }
    redrawn(none, 3)
    #expect(none.window.nativeOverlapScans == 0 && none.window.surfaceRegistry.native == nil, "no hosted view, no scan")
}

// MARK: Toggling, resending, failing

/// The frame that toggles the split is synced (the layer is shown or hidden in the transaction the pixels arrive in); a
/// frame that keeps the split changes nothing and presents async; the overlay is shown once and hidden once. Mutations: the
/// toggle left out of the synced decision, the visibility sent every frame.
@Test @MainActor func theToggleIsSyncedAndASteadySplitIsNot() throws {
    let log = NVLog()
    let over = NVSplitFlag()
    let w = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        if over.on { block(50, 50, 40, 40) }
    }
    redrawn(w, 2)
    let flagsBefore = w.nativeFrameSyncFlags.count
    over.on = true
    redrawn(w, 1)
    #expect(w.nativeFrameSyncFlags.count == flagsBefore + 1 && w.nativeFrameSyncFlags.last == true, "the frame that splits is synced")
    redrawn(w, 3)
    #expect(Array(w.nativeFrameSyncFlags.suffix(3)) == [false, false, false], "a steady split presents async")
    #expect(w.nativeOverlayVisibility == [true], "shown once")
    over.on = false
    redrawn(w, 1)
    #expect(w.nativeFrameSyncFlags.last == true, "the frame that unsplits is synced")
    redrawn(w, 2)
    #expect(w.nativeOverlayVisibility == [true, false] && w.lastNativeSplit == nil)
}

/// A split frame that finds no overlay drawable is not presented and the window stays dirty (`finishFrame` answers `false`);
/// the next frame draws it split — never unsplit. The registry commits nothing for the dropped frame. Mutation: the failure
/// ignored (the frame presented unsplit).
@Test @MainActor func aSplitFrameWithNoOverlayDrawableIsDroppedNotDrawnUnsplit() throws {
    let log = NVLog()
    let over = NVSplitFlag()
    let w = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        if over.on { block(50, 50, 40, 40) }
    }
    over.on = true
    w.failNextOverlayDrawable()
    let presented = w.framesDrawn
    redrawn(w, 1)
    #expect(w.framesDrawn == presented, "the dropped frame is not counted as drawn")
    #expect(w.nativeOverlayVisibility.isEmpty, "the overlay was not shown for it")
    #expect(w.window.needsRedraw, "the window stays dirty")
    w.tick()
    #expect(w.lastNativeSplit != nil && w.nativeOverlayVisibility == [true])
}

/// A surface-only frame draws the last scene again and resends the last split: drawing it unsplit would put the popover
/// under the view. Mutation: the resend removed (the frame is one drawable).
@Test @MainActor func aSurfaceOnlyFrameResendsTheLastSplit() async throws {
    let log = NVLog()
    let trigger = SurfaceRedrawTrigger()
    let w = try splitWindow {
        FakeRep(name: "v", log: log, fits: nvView)
        block(50, 50, 40, 40)
        GPUSurface(trigger: trigger, draw: { _ in }).frame(width: Pixels(20), height: Pixels(20)).offset(x: Pixels(300), y: Pixels(200))
    }
    redrawn(w, 3)
    let cut = try #require(w.lastNativeSplit?.cut)
    let cuts = w.nativeOverlayCuts.count, frames = w.framesDrawn
    trigger.requestRedraw()
    for _ in 0..<1000 where w.window.testingHasUndrainedSurfaceRequest { await Task.yield() }
    w.advance(by: 0.05)
    #expect(w.lastFrameWork.surfaceOnlyFrames == 1 && w.framesDrawn == frames + 1, "\(w.lastFrameWork)")
    #expect(w.nativeOverlayCuts.count == cuts + 1 && w.nativeOverlayCuts.last == .some(cut), "the split is sent again")
    #expect(w.lastNativeSplit?.cut == cut && w.lastFrameDrawables == 2)
}

// MARK: Cost

private let splitVerifyingNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

/// The stage 1 and 2 cost fixture (`NativeViewHostingTests`): a column of ordinary content, then the hosted view.
private struct SplitCostFixture: Component {
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 4) {
            Text("title").frame(width: Pixels(120), height: Pixels(16))
            Button("go") {}.frame(width: Pixels(60), height: Pixels(20))
            ScrollView { VStack(spacing: 2) { ForEach(Array(0..<12), id: \.self) { i in Text("row \(i)").frame(height: Pixels(14)) } } }
                .frame(width: Pixels(160), height: Pixels(80))
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

/// What one steady frame cost: requests and allocations (0 off Darwin).
@MainActor private func steadyCost(_ w: TestWindow) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    #else
    w.window.setNeedsRedraw(); w.tick()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

/// A hosted view with nothing over it costs the stage 2 pin exactly in requests and at most in allocations: the overlap scan
/// is allocation-free and, with nothing painted after the view, walks no primitive. The scan ran on the measured frame.
/// Mutation: a scan that allocates (an array of rects made per frame, the scene copied).
@Test(.enabled(if: !rsVerifying, splitVerifyingNote)) @MainActor func aHostedFrameWithNoOverlapCostsStageTwosPin() throws {
    func window() throws -> (TestWindow, NVLog) {
        let log = NVLog()
        let w = try harnessWindow(size: sz(200, 200), options: .init(accessibilityClientActive: false)) {
            VStack(spacing: 0) { SplitCostFixture(); EqFakeRep(name: "c", log: log, fits: SizeD(width: 100, height: 50)) }
        }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return (w, log)
    }
    _ = try window()
    let (w, _) = try window()
    let scans = w.window.nativeOverlapScans
    let cost = try steadyCost(w)
    #expect(w.window.nativeOverlapScans == scans + 1, "the frame was scanned")
    #expect(w.lastNativeSplit == nil && w.lastFrameDrawables == 1)
    #expect(cost.requests == NVHosted.requests, "requests \(cost.requests)")
    #if canImport(Darwin)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(cost.allocations <= NVHosted.allocations, "allocations \(cost.allocations)")
        print("NV3 no-overlap hosted frame: requests \(cost.requests) allocations \(cost.allocations)")
    }
    #endif
}

/// A steady **split** frame: the fixture with the hosted view over its top-left and a block over the view. The scan walks the
/// suffix to its first hit, the split is two arrays, and the platform is told nothing new (the placements and the cut are
/// unchanged), so it costs the same frame without the block, plus the block's own elements and a few allocations for the
/// halves. Pinned at this branch's measured numbers under `SWIFT_DETERMINISTIC_HASHING=1`. Mutation: the visibility sent every
/// frame, or the split computed twice.
@Test(.enabled(if: !rsVerifying, splitVerifyingNote)) @MainActor func aSteadySplitFrameCostsItsPinnedAllocations() throws {
    func window(block: Bool, at: (Float, Float) = (30, 40)) throws -> TestWindow {
        let log = NVLog()
        let w = try harnessWindow(size: sz(200, 200), options: .init(accessibilityClientActive: false)) {
            ZStack(alignment: .topLeading) {
                SplitCostFixture()
                EqFakeRep(name: "c", log: log, fits: SizeD(width: 100, height: 50)).offset(x: Pixels(20), y: Pixels(30))
                if block { Color.red.frame(width: Pixels(20), height: Pixels(20)).offset(x: Pixels(at.0), y: Pixels(at.1)) }
            }
        }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        return w
    }
    _ = try window(block: true)
    let plain = try window(block: false)
    #expect(plain.lastNativeSplit == nil)
    let plainCost = try steadyCost(plain)
    // The same block elsewhere (no overlap): what the block itself costs, so the split's own cost is the difference.
    let beside = try window(block: true, at: (150, 150))
    #expect(beside.lastNativeSplit == nil)
    let besideCost = try steadyCost(beside)
    let w = try window(block: true)
    #expect(w.lastNativeSplit != nil, "the block is over the view")
    let cuts = w.nativeOverlayCuts.count, visibility = w.nativeOverlayVisibility.count
    let cost = try steadyCost(w)
    #expect(w.lastNativeSplit != nil && w.lastFrameDrawables == 2)
    #expect(w.nativeOverlayVisibility.count == visibility, "a steady split changes no layer's visibility")
    #expect(w.nativeOverlayCuts.count == cuts + 1 && w.nativeFrameSyncFlags.last == false, "one call, async")
    #expect(cost.requests == NVSplit.requests && cost.requests == besideCost.requests, "requests \(cost.requests) against \(besideCost.requests) beside")
    #if canImport(Darwin)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        print("NV3 steady split frame: requests \(cost.requests) allocations \(cost.allocations); the block beside the view \(besideCost.requests) / \(besideCost.allocations); without the block \(plainCost.requests) / \(plainCost.allocations)")
        #expect(cost.allocations <= besideCost.allocations + 10, "the split itself costs at most 10 allocations: \(cost.allocations - besideCost.allocations)")
        #expect(cost.allocations <= NVSplit.allocations, "allocations \(cost.allocations)")
    }
    #endif
}

/// This branch's numbers for `aSteadySplitFrameCostsItsPinnedAllocations`.
enum NVSplit {
    static let requests = 39
    static let allocations = 3245   // no accessibility client; stage 3 and 4 measured 3934 with the harness's default client
}
