import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// iOS stage 5, task L3 (`UR-F`, the core side): the touch seam a platform's hosted views use to let MetalUI's scrollers take a
// touch (`NativeTouchHosting`), read through the headless recorder. SwiftUI's side is the stage 5 probes (`UT*`).

private struct NativeTouchCostFixture: Component {
    let log: HarnessLog
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Button("Go") { log.add("go") }.frame(width: Pixels(100), height: Pixels(30))
                ForEach(Array(1..<20), id: \.self) { i in
                    Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20))
                }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

@MainActor private func nativeTouchMeasure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

/// **A touch window with no hosted view costs what it did.** Measured on the base commit `adab4638a` (the spec and plan commit on
/// `09d82f6bd`) before this lane's first change, `SWIFT_DETERMINISTIC_HASHING=1`, third window of three: 45 element requests for the tap and for the drag's last frame, 4063 allocations for the tap and 13784 for the drag (7 frames). A
/// `tap` on "Go" and a 120-point scroll drag (`touchDown`, 5 `touchMove`, `touchUp`) through the harness touch verbs; the
/// request count is the last frame's. Mutation: `isNative` an optional class property allocated per session.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice")) @MainActor
func aTouchWindowWithNoHostedViewCostsWhatItDid() throws {
    var measured: [(tap: (requests: Int, allocations: Int), drag: (requests: Int, allocations: Int))] = []
    for _ in 0..<3 {
        let log = HarnessLog()
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: 0) { NativeTouchCostFixture(log: log) } }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        let go = try w.element(label: "Go").frame
        let goPoint = pt(go.origin.x.value + go.size.width.value / 2, go.origin.y.value + go.size.height.value / 2)
        let tap = try nativeTouchMeasure(w) { w.tap(at: goPoint) }
        #expect(log.entries == ["go"])
        let start = pt(100, 150)
        let drag = try nativeTouchMeasure(w) {
            w.touchDown(at: start)
            for step in 1...5 { w.touchMove(to: pt(100, 150 - Float(step) * 24)) }
            w.touchUp(at: pt(100, 30))
        }
        measured.append((tap, drag))
    }
    let last = measured[2]
    #expect(last.tap.requests == 45 && last.drag.requests == 45, "requests \(last)")
    #if canImport(Darwin)
    #expect(last.tap.allocations <= 4063, "tap allocations \(last.tap.allocations)")
    #expect(last.drag.allocations <= 13784, "drag allocations \(last.drag.allocations)")
    #endif
}

// MARK: Fixtures for the seam

private let touchBox = SizeD(width: 100, height: 60)

/// A 200 x 200 window: `content` pinned top-left.
@MainActor private func touchWindow(@ElementBuilder _ content: @escaping @MainActor () -> some ElementGroup) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 200)) {
        ZStack(alignment: .topLeading) { content() }.frame(width: Pixels(200), height: Pixels(200), alignment: .topLeading)
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// A hosted view inside a vertical scroller of tall content, and a `Button` the view covers.
private struct ScrolledView: Component {
    let log: NVLog
    let clicks: HarnessLog
    var height: Float = 60
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Button("under") { clicks.add("under") }.frame(width: Pixels(100), height: Pixels(height))
                    FakeRep(name: "v", log: log, fits: SizeD(width: 100, height: Double(height)))
                }.frame(width: Pixels(100), height: Pixels(height))
                Color(red: 0.3, green: 0.5, blue: 0.5).frame(height: Pixels(1500))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
}

@MainActor private func viewCenter(_ w: TestWindow) throws -> Point<Pixels> {
    let f = try #require(w.nativeViewPlacements.first).frame
    return pt(f.origin.x.value + f.size.width.value / 2, f.origin.y.value + f.size.height.value / 2)
}

@MainActor private func viewTop(_ w: TestWindow) throws -> Float { try #require(w.nativeViewPlacements.first).frame.origin.y.value }

// MARK: Tests

/// A hosted view with no MetalUI scroller around it keeps its touch at once: no session, no pointer event, a `Button` under it
/// never fires. Mutation: answering `.hold` at `began` reddens it.
@Test @MainActor func aTouchOnAViewWithNoScrollerIsReleasedAtOnce() throws {
    let log = NVLog(), clicks = HarnessLog()
    let w = try touchWindow {
        Button("under") { clicks.add("under") }.frame(width: Pixels(100), height: Pixels(60))
        FakeRep(name: "v", log: log, fits: touchBox)
    }
    let c = try viewCenter(w)
    #expect(w.nativeTouch(.began, at: c) == .release)
    #expect(w.window.touchSession == nil)
    #expect(w.nativeTouch(.ended, at: c) == .release)
    #expect(clicks.entries.isEmpty, "no press reached the button under the view: \(clicks.entries)")
}

/// Inside a vertical scroller the touch is held; a horizontal drag past the slop cannot scroll it and goes to the view for good.
@Test @MainActor func aTouchOnAViewInAScrollerIsHeldThenReleasedWhenItCannotScroll() throws {
    let w = try touchWindow { ScrolledView(log: NVLog(), clicks: HarnessLog()) }
    let c = try viewCenter(w)
    #expect(w.nativeTouch(.began, at: c) == .hold)
    #expect(w.nativeTouch(.moved, at: pt(c.x.value + 4, c.y.value)) == .hold, "within the slop")
    #expect(w.nativeTouch(.moved, at: pt(c.x.value + 30, c.y.value)) == .release)
    #expect(w.window.touchSession == nil)
    #expect(w.nativeTouch(.moved, at: pt(c.x.value + 40, c.y.value)) == .release, "a released touch stays the view's")
}

/// A vertical drag past the slop is the scroller's: the verdict is `.scroll`, the view moves with the finger, and the fling goes
/// on after the lift. Mutation: skipping `beginTouchScroll` for native sessions reddens it.
@Test @MainActor func aDragPastTheSlopOnAViewInAScrollerScrollsIt() throws {
    let w = try touchWindow { ScrolledView(log: NVLog(), clicks: HarnessLog()) }
    let c = try viewCenter(w)
    let top0 = try viewTop(w)
    #expect(w.nativeTouch(.began, at: c) == .hold)
    var y = c.y.value
    for _ in 0..<5 {
        w.advance(by: 0.016)
        y -= 12
        #expect(w.nativeTouch(.moved, at: pt(c.x.value, y)) == .scroll || y > c.y.value - 10)
        w.tick()
    }
    let top1 = try viewTop(w)
    #expect(top1 < top0 - 30, "the view followed the finger: \(top0) to \(top1)")
    w.advance(by: 0.016)
    #expect(w.nativeTouch(.ended, at: pt(c.x.value, y)) == .scroll)
    w.tick()
    let top2 = try viewTop(w)
    for _ in 0..<6 { w.advanceFrames() }
    #expect(try viewTop(w) < top2, "the fling goes on after the lift")
}

/// Held for 0.5 s and more (the press delay and the long press pass) a native touch still delivers no press and opens no menu.
/// Mutation: removing the `deliverTouchPress` guard reddens it.
@Test @MainActor func aNativeTouchNeverDeliversAPress() throws {
    let clicks = HarnessLog()
    let w = try touchWindow {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Button("under") { clicks.add("under") }.frame(width: Pixels(100), height: Pixels(60))
                    FakeRep(name: "v", log: NVLog(), fits: touchBox)
                }.contextMenu { Button("Menu item") { clicks.add("menu") } }
                Color(red: 0.3, green: 0.5, blue: 0.5).frame(height: Pixels(800))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    let c = try viewCenter(w)
    #expect(w.nativeTouch(.began, at: c) == .hold)
    for _ in 0..<4 { w.advance(by: 0.15) }
    #expect(w.window.touchSession?.state == .pending, "still waiting, never pressed")
    #expect(w.window.menuSession == nil)
    #expect(w.nativeTouch(.ended, at: c) == .release)
    w.tick()
    #expect(clicks.entries.isEmpty && w.window.menuSession == nil, "\(clicks.entries)")
}

/// A touch that lands on a coasting scroller stops it and is the view's.
@Test @MainActor func aTouchOnACoastingScrollerStopsItAndIsTheViews() throws {
    let w = try touchWindow { ScrolledView(log: NVLog(), clicks: HarnessLog(), height: 900) }
    let c = pt(try viewCenter(w).x.value, 100)
    _ = w.nativeTouch(.began, at: c)
    var y = c.y.value
    for _ in 0..<5 { w.advance(by: 0.016); y -= 12; _ = w.nativeTouch(.moved, at: pt(c.x.value, y)); w.tick() }
    w.advance(by: 0.016)
    _ = w.nativeTouch(.ended, at: pt(c.x.value, y))
    w.advanceFrames(2)
    let coasting = try viewTop(w)
    w.advanceFrames(2)
    #expect(try viewTop(w) < coasting, "it is coasting")
    #expect(w.nativeTouch(.began, at: c) == .release, "the touch stopped it and is the view's")
    w.tick()
    let stopped = try viewTop(w)
    w.advanceFrames(6)
    #expect(abs(try viewTop(w) - stopped) < 0.01, "the scroller no longer moves")
}

/// The token finds the element's scroller: true for a view in one, false for one beside it.
@Test @MainActor func theScrollerIsFoundThroughTheToken() throws {
    let w = try touchWindow {
        HStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    FakeRep(name: "in", log: NVLog(), fits: SizeD(width: 50, height: 60))
                    Color(red: 0.3, green: 0.5, blue: 0.5).frame(height: Pixels(800))
                }
            }.frame(width: Pixels(100), height: Pixels(200))
            FakeRep(name: "out", log: NVLog(), fits: SizeD(width: 50, height: 60))
        }
    }
    let placements = w.nativeViewPlacements
    #expect(placements.count == 2)
    let inside = try #require(placements.first { $0.frame.origin.x.value < 100 })
    let outside = try #require(placements.first { $0.frame.origin.x.value >= 100 })
    #expect(w.nativeViewIsInsideScroller(inside.token))
    #expect(!w.nativeViewIsInsideScroller(outside.token))
    #expect(!w.nativeViewIsInsideScroller(NativeViewToken(rawValue: 9999)))
}

/// A plain touch is unchanged by a hosted view elsewhere in the window: the same log and the same scroll as with none.
@Test @MainActor func aPlainTouchIsUnchanged() throws {
    func run(hosted: Bool) throws -> (log: [String], top: Float) {
        let log = HarnessLog()
        let w = try harnessWindow(size: sz(200, 230)) {
            VStack(spacing: 0) {
                NativeTouchCostFixture(log: log)
                if hosted { FakeRep(name: "below", log: NVLog(), fits: SizeD(width: 20, height: 20)) }
            }.frame(width: Pixels(200), height: Pixels(230), alignment: .topLeading)
        }
        for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
        let go = try w.element(label: "Go").frame
        w.tap(at: pt(go.origin.x.value + go.size.width.value / 2, go.origin.y.value + go.size.height.value / 2))
        w.touchDown(at: pt(100, 150))
        for step in 1...5 { w.advance(by: 0.016); w.touchMove(to: pt(100, 150 - Float(step) * 24)) }
        w.touchUp(at: pt(100, 30))
        w.advanceFrames(5)
        return (log.entries, try w.element(label: "Go").frame.origin.y.value)
    }
    let with = try run(hosted: true), without = try run(hosted: false)
    #expect(with.log == ["go"] && without.log == ["go"], "\(with) \(without)")
    #expect(with.top == without.top && with.top < 0, "scrolled alike: \(with.top) \(without.top)")
}

/// A hosted view that is not inside the scroller, over the scroller's tap area: the touch is the view's. Anchoring on the nearest
/// touch target (the button, in the scroller) would hold it. Mutation: `nativeTouchBegan` anchored through `acquireTouchTarget`
/// again reddens it.
@Test @MainActor func aViewOverAScrollersButtonButNotInItIsReleased() throws {
    let clicks = HarnessLog()
    let w = try touchWindow {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(600))
                    .onTapGesture { clicks.add("tall") }
            }
        }.frame(width: Pixels(200), height: Pixels(200))
        FakeRep(name: "over", log: NVLog(), fits: touchBox)
    }
    let c = try viewCenter(w)
    let nearest = w.window.acquireTouchTarget(at: c)
    #expect(nearest.insideScroller, "the premise: the nearest touch target is the scroller's tap area \(nearest.target?.id as Any)")
    #expect(w.nativeTouch(.began, at: c) == .release)
    #expect(w.window.touchSession == nil)
    #expect(w.nativeTouch(.moved, at: pt(c.x.value, c.y.value - 40)) == .release)
    #expect(clicks.entries.isEmpty)
}

/// A view part scrolled out of its scroller's viewport (its centre outside it) is still inside the scroller. Mutation: requiring
/// the viewport to contain the view's centre reddens it.
@Test @MainActor func aViewWhoseCentreIsOutsideTheViewportIsStillInTheScroller() throws {
    let w = try touchWindow {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(100), height: Pixels(150))
                FakeRep(name: "edge", log: NVLog(), fits: SizeD(width: 100, height: 200))
                Color(red: 0.3, green: 0.5, blue: 0.5).frame(height: Pixels(800))
            }
        }.frame(width: Pixels(200), height: Pixels(200))
    }
    let p = try #require(w.nativeViewPlacements.first)
    #expect(p.frame.origin.y.value + p.frame.size.height.value / 2 > 200, "the centre is below the viewport")
    #expect(w.nativeViewIsInsideScroller(p.token))
    // Its visible strip takes a touch as a held one.
    #expect(w.nativeTouch(.began, at: pt(50, 175)) == .hold)
}
