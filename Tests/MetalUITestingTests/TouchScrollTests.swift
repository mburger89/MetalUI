import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import MetalUITestSupport
import Testing

// Task 5 (`UK-E`): touch scrolling with iOS physics. The content follows the finger one to one, a release coasts along
// `ScrollDeceleration` (rate 0.998 per millisecond, `IOS-S1`), an end of the content gives by `rubberBand` and springs back in
// half a second. The fixture unless a test says otherwise: a 200 x 400 `ScrollView` over 40 rows of 44 points (1760 of content,
// 1360 of travel). Time is the simulated clock, never wall time. Each test names the mutation that reddens it.

@MainActor private final class ScrollLog {
    var presses = 0
    var pressedLooks: [Bool] = []
    var phases: [String] = []
    var position: Int?
    var binding: Binding<Int?> { Binding(get: { self.position }, set: { self.position = $0 }) }
}

private struct SpyStyle: ButtonStyle {
    let log: ScrollLog
    func makeBody(configuration: Configuration) -> some ElementGroup {
        log.pressedLooks.append(configuration.isPressed)
        return configuration.label
    }
}

private struct Rows: Component {
    var count = 40
    let log: ScrollLog
    var buttonFirst = false
    var positioned = false
    var content: some ElementGroup {
        if positioned {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44)) }
                }.scrollTargetLayout()
            }.scrollPosition(id: log.binding, anchor: .top)
                .onScrollPhaseChange { log.phases.append("\($0)->\($1)") }
                .frame(width: Pixels(200), height: Pixels(400))
        } else {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    if buttonFirst {
                        Button("Go") { log.presses += 1 }.buttonStyle(SpyStyle(log: log)).frame(width: Pixels(200), height: Pixels(44))
                    }
                    ForEach(buttonFirst ? 1..<count : 0..<count, id: \.self) { i in
                        Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44))
                    }
                }
            }.onScrollPhaseChange { log.phases.append("\($0)->\($1)") }
                .frame(width: Pixels(200), height: Pixels(400))
        }
    }
}

@MainActor private func scrollWindow(_ log: ScrollLog, count: Int = 40, buttonFirst: Bool = false,
                                     positioned: Bool = false) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400)) { VStack(spacing: 0) { Rows(count: count, log: log, buttonFirst: buttonFirst, positioned: positioned) } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func scroller(_ w: TestWindow, _ axis: ScrollAxis = .vertical) throws -> GlobalElementID {
    try #require(w.window.lastHitboxes.first { $0.scroll == axis && $0.scrollContent.height.value > 0 }, "a scroller registered").id
}

@MainActor private func offset(_ w: TestWindow, _ axis: ScrollAxis = .vertical) throws -> Double {
    try #require(w.window.stateTable.stored(try scroller(w, axis), as: ScrollState.self)).offset
}

@MainActor private func off(_ w: TestWindow, _ axis: ScrollAxis = .vertical) -> Double { (try? offset(w, axis)) ?? -1 }

@MainActor private func overscroll(_ w: TestWindow) -> (x: Double, y: Double)? {
    w.window.stateTable.overscroll?.overscroll.first?.value
}

/// Drags from `from` by `dy` in `steps` equal moves, `interval` seconds apart, ending at the last move (finger still down).
@MainActor private func drag(_ w: TestWindow, from: Point<Pixels>, dx: Float = 0, dy: Float, steps: Int = 6, interval: Double = 0.02) {
    w.touchDown(at: from)
    for step in 1...steps {
        w.advance(by: interval)
        w.touchMove(to: pt(from.x.value + dx * Float(step) / Float(steps), from.y.value + dy * Float(step) / Float(steps)))
    }
}

@MainActor private func coast(_ w: TestWindow, seconds: Double = 6) {
    for _ in 0..<Int(seconds * 60) { w.advance(by: 1.0 / 60.0) }
}

/// **The content follows the finger.** A drag up by 120 points over six moves is an offset of 120, whatever the slop did on the way.
/// Mutation: the scroll's start measured from the move that passed the slop (offset 100), or the sign flipped.
@Test @MainActor func theContentFollowsTheFinger() throws {
    let w = try scrollWindow(ScrollLog())
    drag(w, from: pt(100, 300), dy: -120)
    #expect(abs(off(w) - 120) <= 0.5, "\(off(w))")
    #expect(w.window.touchSession?.state == .scrolling)
}

/// **A fling coasts to where the formula says.** Released at 1000 points a second, the scroller ends 120 + `ScrollDeceleration`'s
/// total distance, within a point, and is no longer ticking. Mutation: the rate 0.99 or 0.9995, or the velocity read over the
/// whole drag and not the last 100 ms (the first test below moves the clock to make that differ).
@Test @MainActor func aFlingDeceleratesToWhereTheFormulaSays() throws {
    let w = try scrollWindow(ScrollLog())
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    coast(w)
    let glide = ScrollDeceleration(velocity: 1000, rate: 0.998)
    let expected = 120 + glide.offset(at: .infinity)
    #expect(abs(off(w) - expected) <= 1, "\(off(w)) against \(expected)")
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(!w.window.awaitsATimer)
}

/// **The release velocity is the last 100 ms.** A finger that crawled for a second and then flicked releases at the flick's speed;
/// one that rested before lifting releases at rest. Mutation: the window removed (the average over the whole drag).
@Test @MainActor func theReleaseVelocityIsTheLast100Milliseconds() throws {
    let w = try scrollWindow(ScrollLog())
    w.touchDown(at: pt(100, 300))
    for step in 1...10 { w.advance(by: 0.1); w.touchMove(to: pt(100, 300 - Float(step) * 2)) }   // 20 points a second
    for step in 1...4 { w.advance(by: 0.02); w.touchMove(to: pt(100, 280 - Float(step) * 20)) }   // then 1000 points a second
    let before = try offset(w)
    w.touchUp(at: pt(100, 200))
    coast(w)
    #expect(off(w) - before > 400, "flicked: \(off(w) - before)")
    let rest = try scrollWindow(ScrollLog())
    drag(rest, from: pt(100, 300), dy: -120)
    rest.advance(by: 0.3)   // the finger rests
    rest.touchUp(at: pt(100, 180))
    coast(rest)
    #expect(abs(off(rest) - 120) <= 1, "rested: \(off(rest))")
}

/// **A drag past the top gives by the rubber band and springs back.** 100 points down at offset 0 draws the content `rubberBand(100,
/// 400)` below the top; released, it is back at 0 within 0.6 s. Mutation: no rubber band (100 points), or the spring never run.
@Test @MainActor func aDragPastTheTopRubberBands() throws {
    let w = try scrollWindow(ScrollLog())
    let rest = try w.element(label: "Row 0").frame.origin.y.value
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    let band = rubberBand(100, dimension: 400)
    let row0 = try w.element(label: "Row 0").frame.origin.y.value - rest
    #expect(abs(Double(row0) - band) <= 1, "row 0 moved \(row0), band \(band)")
    #expect(off(w) == 0, "the stored offset stays clamped")
    w.touchUp(at: pt(100, 200))
    var seconds = 0.0
    while seconds < 0.6 { w.advance(by: 1.0 / 60.0); seconds += 1.0 / 60.0 }
    #expect(overscroll(w) == nil, "back at rest: \(String(describing: overscroll(w)))")
    #expect((try? w.element(label: "Row 0").frame.origin.y.value) == rest)
    #expect(w.window.stateTable.overscroll?.active == nil)
}

/// **A fling into the end carries its speed into the overscroll, then springs back.** Mutation: the glide clamped at the edge
/// (no overscroll is ever seen), or no hand-over to the spring.
@Test @MainActor func aFlingIntoTheEndOvershootsAndSettlesAtTheEnd() throws {
    let w = try scrollWindow(ScrollLog(), count: 12)   // 528 of content, 128 of travel
    drag(w, from: pt(100, 350), dy: -60, steps: 2, interval: 0.02)   // 1500 points a second, 60 in: the glide reaches the end
    #expect(off(w) == 60 && overscroll(w) == nil)
    w.touchUp(at: pt(100, 290))
    var peak = 0.0
    for _ in 0..<90 { w.advance(by: 1.0 / 60.0); peak = max(peak, overscroll(w)?.y ?? 0) }   // 1.5 s: the crossing, then half a second back
    #expect(peak > 5, "it went past the end: \(peak)")
    #expect(off(w) == 128, "\(off(w))")
    #expect(overscroll(w) == nil, "back at the end within 1.5 s: \(String(describing: overscroll(w)))")
}

/// **A scroll that starts on a button never fires it** (Review Focus 2): quickly, the press is never delivered; after the delay it
/// is delivered, and the scroll cancels it. Either way no action runs, not at the release, and nothing stays pressed.
/// Mutation: the scroll not cancelling the press (the delivered arm clicks on release).
@Test(arguments: [false, true]) @MainActor func aScrollThatStartsOnAButtonNeverFiresIt(held: Bool) throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, buttonFirst: true)
    let button = try w.element(label: "Go").frame
    let down = pt(button.origin.x.value + button.size.width.value / 2, button.origin.y.value + button.size.height.value / 2)
    w.touchDown(at: down)
    if held { w.advance(by: 0.2) }
    #expect((log.pressedLooks.last ?? false) == held, "the button is pressed only once the delay passed")
    w.advance(by: 0.02)
    w.touchMove(to: pt(down.x.value, down.y.value - 30))
    #expect(w.window.touchSession?.state == .scrolling)
    #expect(log.pressedLooks.last == false, "no longer pressed: \(log.pressedLooks)")
    #expect(w.window.active == nil)
    w.touchUp(at: pt(down.x.value, down.y.value - 30))
    #expect(log.presses == 0, "\(log.presses)")
}

/// **The phases are interacting, decelerating, idle.** Mutation: the release reporting nothing, or idle never reported.
@Test @MainActor func phasesAreInteractingDeceleratingIdle() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log)
    drag(w, from: pt(100, 300), dy: -120)
    #expect(log.phases == ["idle->interacting"], "\(log.phases)")
    w.touchUp(at: pt(100, 180))
    #expect(log.phases == ["idle->interacting", "interacting->decelerating"], "\(log.phases)")
    coast(w)
    #expect(log.phases == ["idle->interacting", "interacting->decelerating", "decelerating->idle"], "\(log.phases)")
}

/// **A bound `scrollPosition(id:)` follows a touch scroll** (the offset prepaint committed). Mutation: the overscroll written into
/// the stored offset, or the registry bypassing the prepaint.
@Test @MainActor func scrollPositionFollowsATouchScroll() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, positioned: true)
    drag(w, from: pt(100, 300), dy: -220)
    let first = try #require(log.position, "a position after the drag")
    #expect(first >= 4 && first <= 6, "220 points down is row 5: \(first)")
    w.touchUp(at: pt(100, 80))
    coast(w)
    #expect((log.position ?? 0) > first, "the coast moved it on: \(String(describing: log.position))")
}

private struct Nested: Component {
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(0..<12, id: \.self) { i in Text("Cell \(i)").frame(width: Pixels(100), height: Pixels(100)) }
                    }
                }.frame(width: Pixels(200), height: Pixels(100))
                ForEach(0..<30, id: \.self) { i in Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44)) }
            }
        }.frame(width: Pixels(200), height: Pixels(400))
    }
}

/// **The innermost scroller on the dragged axis takes the touch.** A sideways drag on the horizontal strip moves only it; a vertical
/// drag on the same spot moves only the outer one; a same-axis inner scroller at its edge bounces and the outer one does not move.
/// Mutation: the outermost scroller taking it, or the dominant axis ignored.
@Test @MainActor func theInnermostScrollerOnTheDraggedAxisTakesTheTouch() throws {
    let w = try harnessWindow(size: sz(200, 400)) { VStack(spacing: 0) { Nested() } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    drag(w, from: pt(150, 50), dx: -60, dy: 0)
    #expect(abs(off(w, .horizontal) - 60) <= 0.5, "inner \(off(w, .horizontal))")
    #expect(off(w, .vertical) == 0, "outer unmoved")
    w.touchUp(at: pt(90, 50))
    coast(w)
    let inner = try offset(w, .horizontal)
    #expect(inner > 60, "it coasted: \(inner)")
    // Back at its start edge, a sideways drag the other way bounces the inner scroller and leaves the outer one.
    w.window.stateTable.withState(try scroller(w, .horizontal), initial: ScrollState()) { $0.offset = 0 }
    w.window.setNeedsRedraw(); w.tick()
    drag(w, from: pt(50, 50), dx: 80, dy: 0)
    #expect(off(w, .vertical) == 0)
    #expect((overscroll(w)?.x ?? 0) < 0, "the inner strip gave: \(String(describing: overscroll(w)))")
    w.touchUp(at: pt(130, 50))
    coast(w, seconds: 2)
    drag(w, from: pt(100, 300), dy: -100)
    #expect(abs(off(w, .vertical) - 100) <= 0.5, "outer \(off(w, .vertical))")
}

/// **A resize during an overscroll settles inside the new range** (Review Focus 3): the session ends at the next frame and the
/// overscroll is dropped. Mutation: the size not compared (the spring runs on against the old viewport).
@Test @MainActor func aResizeDuringOverscrollSettlesInsideTheNewRange() throws {
    let w = try scrollWindow(ScrollLog())
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.05)
    #expect(overscroll(w) != nil, "it is springing back")
    w.resize(to: sz(200, 300))
    w.advance(by: 0.02)
    #expect(overscroll(w) == nil, "dropped: \(String(describing: overscroll(w)))")
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(off(w) >= 0)
}

/// **A cancelled touch mid-scroll settles and clicks nothing** (Review Focus 4). Mutation: the cancel ending the session without
/// releasing it (the overscroll stays), or the cancel running the press's click.
@Test @MainActor func aCancelledTouchMidScrollSettlesWithoutAClick() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, buttonFirst: true)
    let button = try w.element(label: "Go").frame
    let down = pt(button.origin.x.value + button.size.width.value / 2, button.origin.y.value + button.size.height.value / 2)
    drag(w, from: down, dy: 100, steps: 5)   // past the top: an overscroll
    #expect(overscroll(w) != nil)
    w.touchCancel(at: pt(down.x.value, down.y.value + 100))
    coast(w, seconds: 1)
    #expect(log.presses == 0)
    #expect(overscroll(w) == nil, "settled: \(String(describing: overscroll(w)))")
    #expect(w.window.touchSession == nil && w.window.active == nil)
    #expect(off(w) == 0)
}

/// **A scroller whose content fits bounces and rests at 0** (`IOS-S3`, Review Focus 5): SwiftUI's default `.automatic` bounces on
/// every axis it scrolls. Mutation: no overscroll when the content fits.
@Test @MainActor func aFittingScrollerBouncesAndRestsAtZero() throws {
    let w = try scrollWindow(ScrollLog(), count: 3)   // 132 of content in 400
    drag(w, from: pt(100, 200), dy: -100, steps: 5)
    #expect((overscroll(w)?.y ?? 0) > 0, "past the end: \(String(describing: overscroll(w)))")
    #expect(off(w) == 0)
    drag(w, from: pt(100, 200), dy: 0, steps: 1)   // the second touch cannot begin while one is down
    w.touchUp(at: pt(100, 100))
    coast(w, seconds: 1)
    #expect(overscroll(w) == nil)
    #expect(off(w) == 0)
}

/// **A touch on a coasting scroller stops it and is no tap.** Mutation: the catch removed (the coast runs on under the finger).
@Test @MainActor func aTouchOnACoastingScrollerStopsItWithoutATap() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, buttonFirst: true)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    let before = try offset(w)
    w.touchDown(at: pt(100, 300))
    coast(w, seconds: 1)
    #expect(abs(off(w) - before) <= 1, "stopped at \(before): \(off(w))")
    w.touchUp(at: pt(100, 300))
    #expect(log.presses == 0)
}

// MARK: - Another writer wins (UK-E item 11)

@MainActor private final class ProxyBox {
    var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
}

@MainActor private func readerWindow(_ log: ScrollLog, _ box: ProxyBox) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400)) {
        VStack(spacing: Pixels(0)) {
            ScrollViewReader { proxy in
                let _: Bool = box.keep(proxy)
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<40, id: \.self) { i in Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44)) }
                    }
                }.onScrollPhaseChange { log.phases.append("\($0)->\($1)") }.frame(width: Pixels(200), height: Pixels(400))
            }
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// **A `scrollTo` during a coast wins.** The scroller lands on the target and stays; the coast does not overwrite it, nothing is
/// overscrolled, and the phase is not a stale `decelerating`. Mutation: the `yieldTouchScroll` call in `applyScrollResolutions` removed.
@Test @MainActor func aScrollToDuringACoastWins() throws {
    let log = ScrollLog(), box = ProxyBox()
    let w = try readerWindow(log, box)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    #expect(log.phases.last == "interacting->decelerating", "\(log.phases)")
    box.proxy?.scrollTo(30, anchor: .top)
    w.advance(by: 0.02); w.advance(by: 0.02)
    coast(w, seconds: 3)
    #expect(abs(off(w) - 1320) <= 1, "stays at the target: \(off(w))")
    #expect(w.window.stateTable.overscroll?.active == nil && overscroll(w) == nil)
    #expect(log.phases.last == "decelerating->idle", "no stale decelerating: \(log.phases)")
}

/// **A wheel step during a coast wins.** Mutation: the yield in `Window.scroll(_:by:along:)` removed (the next tick overwrites it).
@Test @MainActor func aWheelStepDuringACoastWins() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 300)   // content follows the fingers: back 300
    let landed = off(w)
    coast(w, seconds: 3)
    #expect(abs(off(w) - landed) <= 1, "the coast did not move it on: \(landed) then \(off(w))")
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(!log.phases.contains("decelerating->idle") || log.phases.last != "interacting->decelerating", "\(log.phases)")
}

/// **A `scrollPosition` binding write during a spring-back wins:** the overscroll is dropped at once and the scroller goes to the
/// row. Mutation: the yield in `applyScrollResolutions` removed (the spring and its stale offset write go on).
@Test @MainActor func aBindingWriteDuringSpringBackWins() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, positioned: true)
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.05)
    #expect(overscroll(w) != nil, "springing back")
    log.position = 20
    w.window.setNeedsRedraw()
    w.advance(by: 0.02); w.advance(by: 0.02)
    #expect(overscroll(w) == nil && w.window.stateTable.overscroll?.active == nil, "dropped at once: \(String(describing: overscroll(w)))")
    coast(w, seconds: 1)
    #expect(abs(off(w) - 880) <= 1, "at row 20: \(off(w))")
    #expect(overscroll(w) == nil && w.window.stateTable.overscroll?.active == nil)
    #expect(log.phases.last != "interacting->decelerating", "\(log.phases)")
}

// MARK: - Cost

private struct DesktopScroller: Component {
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(0..<40, id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(44)) }
            }
        }.frame(width: Pixels(200), height: Pixels(400))
    }
}

@MainActor private func costWindow() throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400)) { VStack(spacing: 0) { DesktopScroller() } }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func measure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

private let verifyNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

/// **A desktop scroller costs what it did.** An idle frame and one wheel step of this fixture, after two warm windows, measured on
/// the base commit `445c7e5c` (the same fixture and sequence): 83 element requests, 2729 allocations idle and 2779 for a wheel step
/// of -40. No touch has scrolled, so the registry is nil and no path of the frame reads it. Mutation: a registry made at window
/// creation, or a per-frame lookup that allocates.
@Test(.enabled(if: !rsVerifying, verifyNote)) @MainActor func aDesktopScrollerCostsWhatItDid() throws {
    for _ in 0..<2 {   // two warm windows, each measured as the third is: the first wheel step of a process costs more
        let warm = try costWindow()
        warm.window.setNeedsRedraw(); warm.tick()
        warm.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40)
    }
    let w = try costWindow()
    let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    let wheel = try measure(w) { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40) }
    #expect(w.window.stateTable.overscroll == nil)
    #expect(idle.requests == 83 && wheel.requests == 83, "requests \(idle) \(wheel)")
    #if canImport(Darwin)
    #expect(idle.allocations == 2729, "idle allocations \(idle.allocations)")
    #expect(wheel.allocations == 2779, "wheel allocations \(wheel.allocations)")
    #endif
}
