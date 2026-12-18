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
    var writes = 0
    var drags = 0
    var binding: Binding<Int?> { Binding(get: { self.position }, set: { self.position = $0; self.writes += 1 }) }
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
    var allButtons = false
    var dragMinimum: Float?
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
                        if allButtons {
                            Button("Row \(i)") { log.presses += 1 }.frame(width: Pixels(200), height: Pixels(44))
                        } else if let dragMinimum {
                            Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: Pixels(200), height: Pixels(44))
                                .gesture(DragGesture(minimumDistance: Pixels(dragMinimum)).onChanged { _ in log.drags += 1 })
                        } else {
                            Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44))
                        }
                    }
                }
            }.onScrollPhaseChange { log.phases.append("\($0)->\($1)") }
                .frame(width: Pixels(200), height: Pixels(400))
        }
    }
}

@MainActor private func scrollWindow(_ log: ScrollLog, count: Int = 40, buttonFirst: Bool = false, positioned: Bool = false,
                                     allButtons: Bool = false, dragMinimum: Float? = nil) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400)) {
        VStack(spacing: 0) {
            Rows(count: count, log: log, buttonFirst: buttonFirst, positioned: positioned, allButtons: allButtons, dragMinimum: dragMinimum)
        }
    }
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
    let log: ScrollLog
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
        }.onScrollPhaseChange { log.phases.append("\($0)->\($1)") }.frame(width: Pixels(200), height: Pixels(400))
    }
}

/// **The innermost scroller on the dragged axis takes the touch.** A sideways drag on the horizontal strip moves only it; a vertical
/// drag on the same spot moves only the outer one; a same-axis inner scroller at its edge bounces and the outer one does not move.
/// Mutation: the outermost scroller taking it, or the dominant axis ignored.
@Test @MainActor func theInnermostScrollerOnTheDraggedAxisTakesTheTouch() throws {
    let w = try harnessWindow(size: sz(200, 400)) { VStack(spacing: 0) { Nested(log: ScrollLog()) } }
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
    #expect(off(w) == 0, "the exact clamped offset: \(off(w))")
    #expect(w.window.stateTable.overscroll?.overscroll.isEmpty ?? true)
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

/// **A touch on a coasting scroller stops it and is no tap.** Every row is a button, so a button is under the finger; after the stop a
/// plain tap on the same spot does fire one (the stop was the catch's doing, not an absent button). Mutation: the catch removed (the
/// coast runs on under the finger), or `caught` not suppressing the press.
@Test @MainActor func aTouchOnACoastingScrollerStopsItWithoutATap() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, allButtons: true)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    let before = off(w)
    w.touchDown(at: pt(100, 300))
    coast(w, seconds: 1)
    #expect(abs(off(w) - before) <= 1, "stopped at \(before): \(off(w))")
    w.touchUp(at: pt(100, 300))
    #expect(log.presses == 0, "no tap on the catch: \(log.presses)")
    w.tap(at: pt(100, 300))
    #expect(log.presses == 1, "a button is under that spot: \(log.presses)")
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
    #expect(log.phases == ["idle->interacting", "interacting->decelerating", "decelerating->idle"], "idle for an instant scrollTo: \(log.phases)")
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
    let right = log.phases
    coast(w, seconds: 3)
    #expect(abs(off(w) - landed) <= 1, "the coast did not move it on: \(landed) then \(off(w))")
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(right == ["idle->interacting", "interacting->decelerating", "decelerating->interacting"], "no idle blip: \(right)")
    #expect(log.phases.last == "interacting->idle" && log.phases.count == 4, "the notch's own idle: \(log.phases)")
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

/// **An animated `scrollTo` during a coast reports idle, then animating** (`register` needs the idle). Mutation: `reportsPhase` passed
/// for the scrollTo yield (the scroller stays `decelerating` and `animating` is never reported).
@Test @MainActor func anAnimatedScrollToDuringACoastReportsIdleThenAnimating() throws {
    let log = ScrollLog(), box = ProxyBox()
    let w = try readerWindow(log, box)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    withAnimation(.linear(duration: 0.3)) { box.proxy?.scrollTo(30, anchor: .top) }
    coast(w, seconds: 2)
    #expect(log.phases == ["idle->interacting", "interacting->decelerating", "decelerating->idle", "idle->animating", "animating->idle"],
            "\(log.phases)")
    #expect(abs(off(w) - 1320) <= 1, "\(off(w))")
}

/// **A thumb press during a coast takes the scroller at the press.** No idle blip, the coast is over, and the release is idle.
/// Mutation: the yield at the press removed (the coast writes over the page), or `touchEnded` ignoring `thumb`.
@Test @MainActor func aThumbGrabDuringACoastEndsItAtThePress() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    let thumb = 400 * (400.0 / 1760.0), travel = off(w) / 1360 * (400 - thumb)   // press ON the thumb: no write follows the press
    w.send(.mouseDown(MouseEvent(position: pt(197, Float(travel + thumb / 2)), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: w.now)))
    w.tick()
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(log.phases == ["idle->interacting", "interacting->decelerating", "decelerating->interacting"], "\(log.phases)")
    let held = off(w)
    coast(w, seconds: 1)
    #expect(off(w) <= held && log.phases.last == "decelerating->interacting", "no coast under the grab: \(held) \(off(w)) \(log.phases)")
}

/// **A new scroll on another scroller ends a spring that is still going** (outer bounced, inner swiped within half a second): the outer
/// one is not left overscrolled and reports idle. Mutation: `beginTouchScroll` replacing the session without `endTouchScroll`.
@Test @MainActor func aSwipeOnAnotherScrollerEndsTheSpringOfTheFirst() throws {
    let log = ScrollLog()
    let w = try harnessWindow(size: sz(200, 400)) { VStack(spacing: 0) { Nested(log: log) } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let outer = try scroller(w, .vertical)
    drag(w, from: pt(100, 150), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 250))
    w.advance(by: 0.1)
    #expect(w.window.stateTable.overscroll?.overscroll[outer] != nil, "the outer one is springing")
    drag(w, from: pt(150, 100), dx: -60, dy: 0)
    #expect(w.window.stateTable.overscroll?.overscroll[outer] == nil, "dropped: \(String(describing: w.window.stateTable.overscroll?.overscroll))")
    #expect(log.phases.last == "decelerating->idle", "the outer one is idle: \(log.phases)")
    w.touchUp(at: pt(90, 100))
    coast(w, seconds: 2)
    #expect(w.window.stateTable.overscroll?.overscroll.isEmpty ?? true)
}

/// **Re-grabbing the same scroller mid-spring does not jump:** the first move draws it where it was, then on. Mutation: `startOffset`
/// not folded through the inverse rubber band (the content snaps back toward the finger).
@Test @MainActor func reGrabbingASpringDoesNotJump() throws {
    let w = try scrollWindow(ScrollLog())
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.05)
    w.touchDown(at: pt(100, 100))
    w.advance(by: 0.01)
    let before = -(overscroll(w)?.y ?? 0)
    w.touchMove(to: pt(100, 120))
    let after = -(overscroll(w)?.y ?? 0)
    let expected = rubberBand(inverseRubberBand(before, dimension: 400) + 20, dimension: 400)
    #expect(before > 5 && abs(after - expected) <= 1, "drawn \(before), then \(after), expected \(expected)")
}

/// **`scrollPosition(id:)` reports the clamped position through an overscroll.** A bounce at the bottom with anchor `.top` reports the
/// last reachable row and the spring back writes the binding no more. Mutation: the clamp in `finishPrepaint` removed.
@Test @MainActor func scrollPositionIgnoresTheOverscroll() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, count: 12, positioned: true)   // 128 of travel
    drag(w, from: pt(100, 350), dy: -300, steps: 5)
    #expect((overscroll(w)?.y ?? 0) > 20, "past the end")
    let row = try #require(log.position)
    #expect(row <= 3, "the last row reachable: \(row)")
    let writes = log.writes
    w.touchUp(at: pt(100, 50))
    coast(w, seconds: 1)
    #expect(log.writes == writes && log.position == row, "no write for the spring: \(writes) -> \(log.writes), \(String(describing: log.position))")
}

@MainActor private final class ShapeBox {
    var count = 12
    var show = true
}

@MainActor private func shapeWindow(_ box: ShapeBox, _ log: ScrollLog) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400)) {
        VStack(spacing: 0) { if box.show { Rows(count: box.count, log: log) } }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// **Streaming content during a coast moves the edge:** the limit is read from the latest frame, so a coast that began against 128 of
/// travel goes on into the new 1360. Mutation: the extents kept from the take.
@Test @MainActor func aCoastReadsTheExtentsOfTheLatestFrame() throws {
    let box = ShapeBox()
    let w = try shapeWindow(box, ScrollLog())
    drag(w, from: pt(100, 350), dy: -60, steps: 2, interval: 0.02)
    box.count = 40   // the content streams in while the finger is down
    w.window.setNeedsRedraw(); w.tick()
    w.touchUp(at: pt(100, 290))
    var peak = 0.0
    for _ in 0..<240 { w.advance(by: 1.0 / 60.0); peak = max(peak, overscroll(w)?.y ?? 0) }
    #expect(off(w) > 300, "it went on into the new content: \(off(w))")
    #expect(peak < 1, "and never bounced off the old end: \(peak)")
}

/// **A scroller that leaves the frame ends its session.** Mutation: the presence check removed (the coast writes for an absent scroller
/// and the registry is never cleared).
@Test @MainActor func aScrollerThatLeavesTheFrameEndsItsSession() throws {
    let box = ShapeBox()
    box.count = 40
    let log = ScrollLog()
    let w = try shapeWindow(box, log)
    drag(w, from: pt(100, 300), dy: -120)
    w.touchUp(at: pt(100, 180))
    w.advance(by: 0.1)
    #expect(w.window.stateTable.overscroll?.active != nil)
    box.show = false
    w.window.setNeedsRedraw()
    w.advance(by: 0.05); w.advance(by: 0.05)
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(w.window.stateTable.overscroll?.overscroll.isEmpty ?? true)
    #expect(!w.window.awaitsATimer)
}

/// **Going to the background ends the session and drops the overscroll.** Mutation: the hook in `onScenePhaseChange` removed.
@Test @MainActor func backgroundingEndsATouchScroll() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log)
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.05)
    #expect(overscroll(w) != nil)
    w.platformWindow.simulateScenePhase(.background)
    #expect(w.window.stateTable.overscroll?.active == nil)
    #expect(overscroll(w) == nil)
    #expect(log.phases.last == "decelerating->idle", "\(log.phases)")
}

private struct ShiftProbe: Element {
    let box: ShiftBox
    mutating func requestLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (LayoutNodeID, Void) {
        let node = pass.lowerLegacyLeaf(Style(), declared: Style(), site: .box) {
            pass.frame.requestNativeLeaf { _ in LayoutMeasurement(size: SizeD(width: 100, height: 10)) }
        }
        return (node, ())
    }
    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, pass: inout PrepaintPass) {
        if let delta = box.delta, let scroller = pass.frame.activeScrollerFrame {
            pass.frame.noteScrollAnchorAdjustment(scroller: scroller.scrollerID, delta: delta)
            box.delta = nil
        }
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Void, prepaint: inout Void, pass: inout PaintPass) {}
}

@MainActor private final class ShiftBox { var delta: Double? }

private struct ShiftedRows: Component {
    let box: ShiftBox
    var content: some ElementGroup {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ShiftProbe(box: box)
                ForEach(0..<40, id: \.self) { i in Text("Row \(i)").frame(width: Pixels(200), height: Pixels(44)) }
            }
        }.frame(width: Pixels(200), height: Pixels(400))
    }
}

@MainActor private func shiftWindow(_ box: ShiftBox) throws -> TestWindow {
    let w = try harnessWindow(size: sz(200, 400)) { VStack(spacing: 0) { ShiftedRows(box: box) } }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

/// **An anchor adjustment does not end a drag or a coast:** rows that re-measure above the anchor move the stored offset by `delta`
/// and the session goes on from there, so the finger keeps the content under it. Mutation: `shiftTouchScroll` not called (the next
/// write puts the old position back), or the adjustment ending the session (the finger goes dead).
@Test @MainActor func anAnchorAdjustmentDuringADragAndACoastContinuesSeamlessly() throws {
    let box = ShiftBox()
    let w = try shiftWindow(box)
    drag(w, from: pt(100, 300), dy: -60)
    let before = off(w)
    box.delta = 30
    w.window.setNeedsRedraw(); w.tick(); w.tick()
    #expect(abs(off(w) - (before + 30)) <= 1, "shifted with the content: \(before) -> \(off(w))")
    w.advance(by: 0.02)
    w.touchMove(to: pt(100, 220))   // the finger goes on 20 further
    #expect(abs(off(w) - (before + 30 + 20)) <= 1, "still tracking: \(off(w))")
    w.touchUp(at: pt(100, 220))
    w.advance(by: 0.1)
    let coasting = off(w)
    box.delta = 40
    w.window.setNeedsRedraw()
    w.advance(by: 1.0 / 60.0)
    w.advance(by: 1.0 / 60.0)
    #expect(off(w) >= coasting + 40 - 1 && off(w) <= coasting + 40 + 45,
            "the coast continues from the shifted position, shifted once: \(coasting) -> \(off(w))")
}

/// **A touch elsewhere leaves a coast going and is a tap** (an iPad's sidebar beside a coasting detail). Mutation: `catchTouchScroll`
/// ignoring the chain (any touch stops the detail and swallows the tap).
@Test @MainActor func aTapOnTheSidebarDuringTheDetailsCoastFiresAndTheCoastGoesOn() throws {
    let log = ScrollLog()
    let w = try harnessWindow(size: sz(200, 400)) {
        HStack(spacing: 0) {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(0..<5, id: \.self) { i in Button("Side \(i)") { log.presses += 1 }.frame(width: Pixels(100), height: Pixels(44)) }
                }
            }.frame(width: Pixels(100), height: Pixels(400))
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(0..<40, id: \.self) { i in Text("Row \(i)").frame(width: Pixels(100), height: Pixels(44)) }
                }
            }.onScrollPhaseChange { log.phases.append("\($0)->\($1)") }.frame(width: Pixels(100), height: Pixels(400))
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    let detail = try #require(w.window.lastHitboxes.first { $0.scroll == .vertical && $0.bounds.origin.x.value > 90 }).id
    drag(w, from: pt(150, 300), dy: -120)
    w.touchUp(at: pt(150, 180))
    w.advance(by: 0.1)
    let at = Double(try #require(w.window.stateTable.stored(detail, as: ScrollState.self)).offset)
    let button = try w.element(label: "Side 0").frame
    w.tap(at: pt(button.origin.x.value + button.size.width.value / 2, button.origin.y.value + button.size.height.value / 2))
    #expect(log.presses == 1, "the sidebar row fired: \(log.presses)")
    #expect(w.window.stateTable.overscroll?.active != nil, "the detail still coasts")
    coast(w, seconds: 1)
    let later = Double(try #require(w.window.stateTable.stored(detail, as: ScrollState.self)).offset)
    #expect(later > at + 50, "and moved on: \(at) -> \(later)")
}

/// **A `DragGesture` that needs less than the slop wins; the default one (10) loses to the scroll.** Mutation: the rule inverted or
/// the minimum ignored.
@Test(arguments: [Float(2), Float(10)]) @MainActor func aDragGestureBelowTheSlopWinsOverTheScroll(minimum: Float) throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, dragMinimum: minimum)
    drag(w, from: pt(100, 300), dy: -40, steps: 4)
    if minimum < 10 {
        #expect(w.window.touchSession?.state != .scrolling && off(w) == 0 && log.drags > 0, "drag \(log.drags) offset \(off(w))")
    } else {
        #expect(w.window.touchSession?.state == .scrolling && off(w) > 30 && log.drags == 0, "drag \(log.drags) offset \(off(w))")
    }
}

/// **A touch during a spring-back freezes it and swallows the tap.** The overscroll stays as drawn under a resting finger, a lift
/// without a drag springs back from there (the spring started again from the held value), a drag goes on from it, and a catch is no
/// tap on the button under it. Mutation: the `.springingBack` arm of `catchTouchScroll` removed (the spring runs on under the finger
/// and the tap fires).
@Test @MainActor func aTouchDuringSpringBackFreezesAndSwallowsTheTap() throws {
    let log = ScrollLog()
    let w = try scrollWindow(log, allButtons: true)
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.1)
    w.touchDown(at: pt(100, 150))
    let frozen = try #require(overscroll(w)?.y)
    coast(w, seconds: 0.5)
    #expect(overscroll(w)?.y == frozen && w.window.stateTable.overscroll?.active != nil, "frozen at \(frozen): \(String(describing: overscroll(w)))")
    w.touchUp(at: pt(100, 150))
    #expect(log.presses == 0, "no tap: \(log.presses)")
    w.advance(by: 0.05)
    #expect(abs((overscroll(w)?.y ?? 0)) < abs(frozen), "it springs back from there: \(frozen) -> \(String(describing: overscroll(w)))")
    coast(w, seconds: 1)
    #expect(overscroll(w) == nil && w.window.stateTable.overscroll?.active == nil)
    w.tap(at: pt(100, 150))
    #expect(log.presses == 1, "the next tap fires: \(log.presses)")
}

/// **A drag that follows the catch of a spring continues from the frozen position.** Mutation: the catch removed (it jumps).
@Test @MainActor func aDragAfterCatchingASpringContinuesFromTheFrozenPosition() throws {
    let w = try scrollWindow(ScrollLog(), allButtons: true)
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.1)
    w.touchDown(at: pt(100, 150))
    let frozen = -(overscroll(w)?.y ?? 0)
    w.advance(by: 0.2)
    w.touchMove(to: pt(100, 170))
    let after = -(overscroll(w)?.y ?? 0)
    let expected = rubberBand(inverseRubberBand(frozen, dimension: 400) + 20, dimension: 400)
    #expect(frozen > 5 && abs(after - expected) <= 1, "frozen \(frozen), then \(after), expected \(expected)")
}

/// **A held spring resumes when the catching touch ends without scrolling.** Catch it, drag sideways 30 points on a vertical list (no
/// scroller takes that), lift: it springs back to the edge and the overscroll is nil. Mutation: the resume in `touchEnded` limited to
/// the pending state (the content stays frozen overscrolled).
@Test @MainActor func aHeldSpringResumesWhenTheTouchEndsWithoutScrolling() throws {
    let w = try scrollWindow(ScrollLog())
    drag(w, from: pt(100, 100), dy: 100, steps: 5)
    w.touchUp(at: pt(100, 200))
    w.advance(by: 0.1)
    w.touchDown(at: pt(100, 150))
    let frozen = try #require(overscroll(w)?.y)
    w.advance(by: 0.05)
    w.touchMove(to: pt(130, 150))   // sideways: the vertical list does not take it
    #expect(w.window.touchSession?.state != .scrolling && overscroll(w)?.y == frozen, "still held: \(String(describing: overscroll(w)))")
    w.touchUp(at: pt(130, 150))
    coast(w, seconds: 1.5)
    #expect(overscroll(w) == nil && w.window.stateTable.overscroll?.active == nil, "settled: \(String(describing: overscroll(w)))")
    #expect(off(w) == 0)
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
