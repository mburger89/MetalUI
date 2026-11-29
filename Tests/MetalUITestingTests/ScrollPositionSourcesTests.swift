import Foundation
@testable import MetalUI
import MetalUIScene
import MetalUITestSupport
import MetalUITesting
import Testing

// Record 452 (`SP-P`): `scrollPosition(id:)` follows the offset the scroller committed, whatever moved it, and ranks
// targets as SwiftUI does (probe `docs/probes/swiftui-scroll-position.swift`, arms `SC1`..`SC5`). MetalUI's scroller has
// no thumb to drag and no key that scrolls it; the sources here are the wheel, momentum, `scrollTo`, a glide, the
// app's own binding write, and a write to the scroller's state that no input path of the registry knows (what a
// thumb or a key handler would be). Counts and frames, never time.

@MainActor private final class Box {
    var id: Int?
    var writes = 0
    init(_ id: Int? = nil) { self.id = id }
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0; self.writes += 1 }) }
}

@MainActor private final class Proxy {
    var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
}

@MainActor private func settle(_ window: TestWindow, frames: Int = 4) {
    for _ in 0..<frames { window.tick() }
}

private let pt20 = 20

/// A lazy list of 1000 rows of 20 points in a 200 x 200 window.
@MainActor private func rows(_ box: Box, proxy: Proxy? = nil, anchor: UnitPoint? = nil) throws -> TestWindow {
    let binding = box.binding
    return try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollViewReader { reader in
                let _: Bool = proxy?.keep(reader) ?? true
                ProposalScrollView {
                    LazyVStack(spacing: Pixels(0)) {
                        ForEach(0..<1000) { index in ProposalText("row \(index)").frame(height: Pixels(20)) }
                    }.scrollTargetLayout()
                }.scrollPosition(id: binding, anchor: anchor)
            }
        }
    }
}

/// Five targets of 100 points and a short one of 30 (530 in all, 330 of travel in a 200 window): the probe's `SC1`.
@MainActor private func shortLast(_ box: Box, proxy: Proxy? = nil, anchor: UnitPoint? = nil) throws -> TestWindow {
    let binding = box.binding
    let heights: [Float] = [100, 100, 100, 100, 100, 30]
    return try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ScrollViewReader { reader in
                let _: Bool = proxy?.keep(reader) ?? true
                ProposalScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<6) { index in ProposalText("t\(index)").frame(height: Pixels(heights[index])) }
                    }.scrollTargetLayout()
                }.scrollPosition(id: binding, anchor: anchor)
            }
        }
    }
}

private func notes(_ heights: [Double]) -> [ScrollTargetNote] {
    let scroller = GlobalElementID.child(of: nil, at: 0, name: nil)
    var top = 0.0
    return heights.enumerated().map { index, height in
        defer { top += height }
        return ScrollTargetNote(scroller: scroller, key: AnyHashable(index), start: top, end: top + height)
    }
}

@MainActor private func report(_ heights: [Double], _ offset: Double, _ anchor: UnitPoint?) -> Int? {
    let content = heights.reduce(0, +)
    return ScrollPositionRegistry.target(in: notes(heights), offset: offset, viewport: 200, content: content,
                                         anchor: anchor, axis: .vertical, fresh: true)?.base as? Int
}

/// **SP-P (probe `SC2`, `SC3`).** Targets of 60, 140, 20, 100, 100, 110, 500 and 500 points in a 200 point viewport, the offsets
/// the scroller thumb of a real `ScrollView` was dragged to and the id SwiftUI wrote: no anchor leads from the
/// middle of a target (0 until 30, 1 until 130 ...), `.center` and `.bottom` rank by the same nearest anchor point.
/// Mutation: the old rule (the first target whose end is past the reference, the last that starts before it) reads 0 at 33.
@Test @MainActor func theReportedTargetIsTheOneWhoseAnchorPointIsNearestTheViewportsAnchorPoint() {
    let heights: [Double] = [60, 140, 20, 100, 100, 110, 500, 500]
    for (offset, id) in [(8, 0), (33, 1), (139, 2), (212, 3), (277, 4), (375, 5), (481, 6), (783, 7)] {
        #expect(report(heights, Double(offset), nil) == id, "no anchor at \(offset)")
        #expect(report(heights, Double(offset), .top) == id, ".top at \(offset)")
    }
    for (offset, id) in [(8, 1), (73, 2), (147, 3), (226, 4), (326, 5), (530, 6), (938, 7)] {
        #expect(report(heights, Double(offset), .center) == id, ".center at \(offset)")
    }
    for (offset, id) in [(8, 1), (16, 2), (73, 3), (171, 4), (277, 5), (587, 6)] {
        #expect(report(heights, Double(offset), .bottom) == id, ".bottom at \(offset)")
    }
}

/// **SP-P (probe `SC1`).** At the end of the content (offset 330 of 530) SwiftUI reports 3 with no anchor and with `.top`, 4
/// with `.center` and the short last target, 5, only with `.bottom`: a target too short to reach the leading edge
/// is not the position of a leading anchor, in a real window as well as in the table.
/// The old rule read the same at the end (the report's first gap is not a difference from SwiftUI); the pin is red with the wheel's
/// report removed (the binding stays nil), not with the rule reverted.
@Test @MainActor func atTheEndOfTheContentAShortLastTargetIsOnlyTheTrailingAnchorsPosition() throws {
    for (anchor, expected) in [(nil, 3), (UnitPoint.top, 3), (UnitPoint.center, 4), (UnitPoint.bottom, 5)] as [(UnitPoint?, Int)] {
        #expect(report([100, 100, 100, 100, 100, 30], 330, anchor) == expected, "table, anchor \(String(describing: anchor))")
        let box = Box()
        let window = try shortLast(box, anchor: anchor)
        settle(window)
        window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -1000)
        settle(window)
        #expect(box.id == expected, "wheel to the end, anchor \(String(describing: anchor)): \(String(describing: box.id))")
    }
}

/// **SP-P.** The wheel, as before: offset 300 reads row 15 and one write per change, and the frames after it write nothing.
@Test @MainActor func aWheelReportsAndTheFramesAfterItWriteNothing() throws {
    let box = Box()
    let window = try rows(box)
    settle(window)
    window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -300)
    #expect(box.id == 15, "\(String(describing: box.id))")
    let writes = box.writes
    settle(window, frames: 20)
    #expect(box.writes == writes)
}

/// **SP-P.** Momentum frames report like the wheel: three coasting events of 100 points one frame apart read rows 5, 10 and 15,
/// one write each. Mutation: the registry's update does not flag a changed offset (the binding stays nil).
@Test @MainActor func momentumFramesReportEachTargetTheyCrossOnce() throws {
    let box = Box()
    let window = try rows(box)
    settle(window)
    var seen: [Int?] = []
    for _ in 0..<3 {
        window.send(.scrollWheel(ScrollEvent(position: pt(100, 100), delta: Point(x: Pixels(0), y: Pixels(-100)),
                                             isMomentum: true, timestamp: window.now)))
        window.tick()
        seen.append(box.id)
    }
    #expect(seen == [5, 10, 15], "\(seen)")
    #expect(box.writes == 3, "\(box.writes)")
}

/// **SP-P.** A move that no input path of the registry knows: the scroller's state is written the way a thumb drag or a key
/// handler would write it (`ScrollState.offset`), and the binding follows after the frame. Mutation: the update
/// does not compare the committed offset with the last frame's (the binding stays nil).
@Test @MainActor func anOffsetWrittenByAnyHandlerIsReportedAfterTheFrameItMoved() throws {
    let box = Box()
    let window = try rows(box)
    settle(window)
    let region = try #require(window.window.lastScrollRegions.first)
    window.window.stateTable.withState(region.id, initial: ScrollState()) { $0.offset = 700 }
    window.window.setNeedsRedraw()
    settle(window)
    #expect(box.id == 35, "\(String(describing: box.id))")
    #expect(box.writes == 1)
    window.window.stateTable.withState(region.id, initial: ScrollState()) { $0.offset = 0 }
    window.window.setNeedsRedraw()
    settle(window)
    #expect(box.id == 0 && box.writes == 2, "\(String(describing: box.id)) after \(box.writes)")
}

/// **SP-P, SP-C.** `proxy.scrollTo` is reported where it lands, once: rows 100 at the top reads 100, and a last target that cannot reach the
/// top reads the target the end of the content puts there (3), as the rule says (SwiftUI's own binding is left
/// as it was by `scrollTo`, probe `SC4`: carried, record 452).
/// Mutation: `finishFrame` does not flag a `scrollTo`'s landing.
@Test @MainActor func aScrollToIsReportedWhereItLandsOnce() throws {
    let box = Box()
    let proxy = Proxy()
    let window = try rows(box, proxy: proxy)
    settle(window)
    proxy.proxy?.scrollTo(100, anchor: .top)
    settle(window, frames: 6)
    #expect(box.id == 100 && box.writes == 1, "\(String(describing: box.id)) after \(box.writes)")
    let last = Box(), lastProxy = Proxy()
    let short = try shortLast(last, proxy: lastProxy)
    settle(short)
    lastProxy.proxy?.scrollTo(5, anchor: .top)
    settle(short, frames: 6)
    #expect(last.id == 3 && last.writes == 1, "\(String(describing: last.id)) after \(last.writes)")
}

/// **SP-P, SP-F.** An animated `scrollTo` writes nothing on the way and the id it lands on at the end.
/// Mutation: the glide's frames are not skipped (writes on the way).
@Test @MainActor func anAnimatedScrollToIsReportedAtTheLandingNotOnTheWay() throws {
    let box = Box()
    let proxy = Proxy()
    let window = try rows(box, proxy: proxy)
    settle(window)
    withAnimation(.linear(duration: 1)) { proxy.proxy?.scrollTo(100, anchor: .top) }
    window.tick()
    window.advance(by: 0.5)
    #expect(box.writes == 0, "on the way: \(box.writes)")
    window.advance(by: 0.75)
    settle(window)
    #expect(box.id == 100 && box.writes == 1, "\(String(describing: box.id)) after \(box.writes)")
}

/// **SP-P (probe `SC5`).** The app writes the last target, which cannot reach the top: the scroller goes to the end and the id stays
/// the app's 5 (SwiftUI keeps it), not the 3 the end reads. The next move of the scroller reports as usual.
/// Mutation: the report after a binding write's own scroll is not suppressed (the id reads 3).
@Test @MainActor func aBindingWriteOfALastTargetThatCannotReachTheTopKeepsTheWrittenId() throws {
    let box = Box()
    let window = try shortLast(box)
    settle(window)
    box.id = 5
    window.window.setNeedsRedraw()
    settle(window, frames: 8)
    let region = try #require(window.window.lastScrollRegions.first)
    #expect(window.window.stateTable.peek(region.id, as: ScrollState.self)?.offset == 330, "went to the end")
    #expect(box.id == 5 && box.writes == 0, "\(String(describing: box.id)) after \(box.writes) writes")
    window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 150)
    settle(window)
    #expect(box.id == 2, "scrolled up to 180: \(String(describing: box.id))")
}

/// **SP-P.** An animated binding write is silent until it has landed and then still keeps the app's id.
@Test @MainActor func anAnimatedBindingWriteStaysSilentAndKeepsTheWrittenId() throws {
    let box = Box()
    let window = try rows(box)
    settle(window)
    withAnimation(.linear(duration: 1)) { box.id = 100; window.window.setNeedsRedraw() }
    window.tick()
    window.advance(by: 0.5)
    window.advance(by: 0.75)
    settle(window)
    #expect(box.id == 100 && box.writes == 0, "\(String(describing: box.id)) after \(box.writes)")
    window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -60)
    #expect(box.id == 103, "\(String(describing: box.id))")
}

/// **SP-P.** The binding is written only when the id changes: wheel steps of 3 points inside one target's first half
/// write the first report (row 0) and nothing after, and idle frames write nothing.
/// Mutation: `report` writes without comparing.
@Test @MainActor func theBindingIsNotWrittenWhileTheIdStaysTheSame() throws {
    let box = Box()
    let window = try rows(box)
    settle(window)
    for _ in 0..<3 { window.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -3) }
    #expect(box.id == 0 && box.writes == 1, "\(String(describing: box.id)) after \(box.writes)")
    settle(window, frames: 20)
    #expect(box.writes == 1)
}

/// **SP-P, cost.** A scroller without `scrollPosition` touches no registry (nothing in it, nothing written) through a wheel and a
/// glide, and an idle frame and a glide frame cost the same element requests whether or not the same scroller is
/// bound; the bound one's idle frame writes nothing and bumps no state version. (Allocations: Darwin only, a
/// same-process comparison of two identical windows, no literal.)
@Test @MainActor func aScrollerWithoutAPositionCostsTheRegistryNothingAndAnIdleBoundFrameWritesNothing() throws {
    func window(bound: Bool) throws -> (TestWindow, Box, Proxy) {
        let box = Box(), proxy = Proxy()
        let binding = box.binding
        let w = try harnessWindow(size: sz(200, 200)) {
            VStack(spacing: Pixels(0)) { ScrollViewReader { reader in
                let _: Bool = proxy.keep(reader)
                if bound {
                    ProposalScrollView {
                        LazyVStack(spacing: Pixels(0)) {
                            ForEach(0..<1000) { index in ProposalText("row \(index)").frame(height: Pixels(20)) }
                        }.scrollTargetLayout()
                    }.scrollPosition(id: binding)
                } else {
                    ProposalScrollView {
                        LazyVStack(spacing: Pixels(0)) {
                            ForEach(0..<1000) { index in ProposalText("row \(index)").frame(height: Pixels(20)) }
                        }
                    }
                }
            } }
        }
        settle(w)
        return (w, box, proxy)
    }
    let (plain, plainBox, plainProxy) = try window(bound: false)
    let (twin, _, _) = try window(bound: false)
    let (bound, boundBox, _) = try window(bound: true)
    plain.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -300)
    withAnimation(.linear(duration: 1)) { plainProxy.proxy?.scrollTo(100, anchor: .top) }
    plain.tick(); plain.advance(by: 0.5)
    #expect(plain.window.scrollRequests.positions.entries.isEmpty && plainBox.writes == 0)
    func cost(_ w: TestWindow) throws -> (requests: Int, allocations: Int) {
        var allocations = 0
        #if canImport(Darwin)
        allocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        #else
        w.window.setNeedsRedraw(); w.tick()
        #endif
        return (w.lastFrameWork.elementRequests, allocations)
    }
    for w in [plain, twin, bound] { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40); settle(w) }
    let idlePlain = try cost(plain), idleTwin = try cost(twin), idleBound = try cost(bound)
    #expect(idlePlain.requests == idleBound.requests, "idle requests \(idlePlain) against \(idleBound)")
    #if canImport(Darwin)
    #expect(idlePlain.allocations > 0)
    #endif
    #expect(idlePlain.requests == idleTwin.requests)
    let region = try #require(bound.window.lastScrollRegions.first)
    let writes = boundBox.writes
    let version = bound.window.stateTable.entryVersion(region.id)
    _ = try cost(bound)
    #expect(boundBox.writes == writes && bound.window.stateTable.entryVersion(region.id) == version)
}
