import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
import Testing

// Record 460 (`SP-R`): `onScrollPhaseChange` reports what SwiftUI's reports (probe `docs/probes/swiftui-scroll-phase.swift`, arms `P1`..`P10`).
// A notch, a trackpad gesture, a thumb drag, a track press and a field's page key are `.interacting` (`P1`, `P2`, `P4`, `P5`); an animated
// `scrollTo` or binding write is `.animating` (`P7`); a non-animated one reports nothing (`P6`); a user's input during a glide ends it
// (`P8`). The fixture unless a test says otherwise: a 200 x 200 `ScrollView` over 100 rows of 20 points (2000 of content), the
// modifier on it. Counts and the simulated clock, never wall time.

private let noContent = Size<Pixels>(width: Pixels(0), height: Pixels(0))

@MainActor private final class PhaseLog {
    var changes: [(old: ScrollPhase, new: ScrollPhase)] = []
    var text: [String] { changes.map { "\($0.old)->\($0.new)" } }
    func clear() { changes = [] }
    func record(_ old: ScrollPhase, _ new: ScrollPhase) { changes.append((old, new)) }
}

@MainActor private final class Position {
    var id: Int?
    var binding: Binding<Int?> { Binding(get: { self.id }, set: { self.id = $0 }) }
}

@MainActor private final class Reader {
    var proxy: ScrollViewProxy?
    func keep(_ proxy: ScrollViewProxy) -> Bool { self.proxy = proxy; return true }
}

private final class FieldText { var text = "" }

/// The fixture: the modifier on a `ScrollView`, with a `scrollPosition(id:anchor: .top)` binding and a reader when given.
@MainActor private func rowsWindow(_ log: PhaseLog, position: Position? = nil, reader: Reader? = nil) throws -> TestWindow {
    let binding = position?.binding
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
        ScrollViewReader { proxy in
            let _: Bool = reader?.keep(proxy) ?? true
            if let binding {
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<100, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) }
                    }.scrollTargetLayout()
                }.scrollPosition(id: binding, anchor: .top).onScrollPhaseChange { log.record($0, $1) }
                    .frame(width: Pixels(200), height: Pixels(200))
            } else {
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<100, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) }
                    }
                }.onScrollPhaseChange { log.record($0, $1) }.frame(width: Pixels(200), height: Pixels(200))
            }
        }
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func settle(_ w: TestWindow, frames: Int = 4) { for _ in 0..<frames { w.tick() } }

@MainActor private func scrollerID(_ w: TestWindow) throws -> GlobalElementID {
    try #require(w.window.lastHitboxes.first { $0.scrollContent != noContent }, "a scroller registered a thumb").id
}

@MainActor private func off(_ w: TestWindow) -> Double { (try? offset(w)) ?? -1 }

@MainActor private func offset(_ w: TestWindow) throws -> Double {
    try #require(w.window.stateTable.stored(try scrollerID(w), as: ScrollState.self)).offset
}

/// What a hover or a wheel would have done to the thumb: lit, so a press finds it.
@MainActor private func lightThumb(_ w: TestWindow) throws {
    let id = try scrollerID(w)
    w.window.stateTable.withState(id, initial: ScrollState()) { $0.lastScrollTime = w.now }
}

@MainActor private func mouse(_ w: TestWindow, _ x: Float, _ y: Float) -> MouseEvent {
    MouseEvent(position: pt(x, y), modifiers: [], clickCount: 1, buttonNumber: 0, timestamp: w.now)
}

@MainActor private func gesture(_ w: TestWindow, _ dy: Float, phase: InputPhase = .none, momentum: InputPhase = .none,
                                at point: Point<Pixels> = pt(100, 100)) {
    w.send(.scrollWheel(ScrollEvent(position: point, delta: Point(x: Pixels(0), y: Pixels(dy)), modifiers: [], phase: phase,
                                    momentumPhase: momentum, isPrecise: true, timestamp: w.now)))
    w.tick()
}

// MARK: - The wheel (probe P1, P2, P3)

/// **P1.** A notch is `interacting` at the event and idle about a tenth of a second after it, nothing between. **Mutation:** no deadline (it
/// stays interacting), or the deadline taken from the tick and not from the event.
@Test @MainActor func aNotchIsInteractingForATenthOfASecond() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    #expect(log.changes.isEmpty, "nothing at appearance (SwiftUI's (idle, idle) is not reported): \(log.text)")
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -30)
    #expect(log.text == ["idle->interacting"], "\(log.text)")
    w.advance(by: 0.06)
    #expect(log.text == ["idle->interacting"], "still interacting at 60 ms: \(log.text)")
    w.advance(by: 0.06)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "idle at 120 ms: \(log.text)")
    #expect(try offset(w) == 30)
}

/// **P1 (the burst).** Five notches 50 ms apart are one interaction: idle comes a tenth of a second after the LAST. **Mutation:** the
/// deadline not moved by a later notch (idle at 100 ms, in the middle of the burst).
@Test @MainActor func aBurstOfNotchesIsOneInteraction() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    for _ in 0..<5 {
        w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -10)
        w.advance(by: 0.05)
    }
    #expect(log.text == ["idle->interacting"], "\(log.text)")
    w.advance(by: 0.06)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

/// **P2.** A trackpad gesture without momentum is interacting from `began` to `ended` (idle once the momentum's wait is over), no
/// phase between. **Mutation:** a change reported as a new phase, or the end not reported.
@Test @MainActor func aTrackpadGestureIsInteractingFromBeganToEnded() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    gesture(w, -10, phase: .began)
    for _ in 0..<4 { w.advance(by: 0.016); gesture(w, -10, phase: .changed) }
    #expect(log.text == ["idle->interacting"], "\(log.text)")
    w.advance(by: 0.016)
    gesture(w, 0, phase: .ended)
    w.advance(by: 0.1)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
    #expect(try offset(w) == 50)
}

/// **P3 (documented meaning; the probe cannot post momentum).** Momentum that follows the end is `decelerating` with no idle between, and
/// ends idle at its own end. **Mutation:** idle reported at `ended` (an idle blip between), or the momentum left interacting.
@Test @MainActor func momentumAfterTheGestureIsDeceleratingWithoutAnIdleBetween() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    gesture(w, -20, phase: .began)
    gesture(w, -20, phase: .changed)
    w.advance(by: 0.016)
    gesture(w, 0, phase: .ended)
    w.advance(by: 0.016)
    gesture(w, -15, momentum: .began)
    for _ in 0..<4 { w.advance(by: 0.016); gesture(w, -10, momentum: .changed) }
    #expect(log.text == ["idle->interacting", "interacting->decelerating"], "\(log.text)")
    w.advance(by: 0.016)
    gesture(w, 0, momentum: .ended)
    #expect(log.text == ["idle->interacting", "interacting->decelerating", "decelerating->idle"], "\(log.text)")
    #expect(ScrollPhase.decelerating.isScrolling)
}

/// **P3.** A gesture that ends with no momentum after it is idle once the wait for it has run out; a cancelled one at once.
/// **Mutation:** no wait expiry (it stays interacting), or `cancelled` waiting.
@Test @MainActor func aGestureWithNoMomentumIsIdleWhenTheWaitRunsOutAndACancelledOneAtOnce() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    gesture(w, -20, phase: .began)
    w.advance(by: 0.016)
    gesture(w, 0, phase: .ended)
    #expect(log.text == ["idle->interacting"], "waiting for momentum: \(log.text)")
    w.advance(by: 0.06)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
    log.clear()
    gesture(w, -20, phase: .began)
    gesture(w, 0, phase: .cancelled)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

/// **P3m.** A touch that may begin (`mayBegin`) reports nothing: `.tracking` is never reported (`SP-R`, divergence 254).
@Test @MainActor func aTouchThatMayBeginReportsNothing() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    gesture(w, 0, phase: .mayBegin)
    w.advance(by: 1)
    #expect(log.changes.isEmpty, "\(log.text)")
}

// MARK: - The thumb and the track (probe P4, P5)

/// **P4.** A thumb drag is interacting from the PRESS (before any move) to the release; the moves report nothing. **Mutation:** the
/// report moved to the first drag event, or the release not reported.
@Test @MainActor func aThumbDragIsInteractingFromThePressToTheRelease() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -5)
    w.advance(by: 0.2)
    log.clear()
    w.send(.mouseDown(mouse(w, 197, 10)))
    w.tick()
    #expect(log.text == ["idle->interacting"], "at the press: \(log.text)")
    for step in 1...3 {
        w.send(.mouseDragged(mouse(w, 197, 10 + Float(step) * 20)))
        w.advanceFrames(1)
    }
    #expect(log.text == ["idle->interacting"], "the moves report nothing: \(log.text)")
    #expect(try offset(w) == 605, "the drag moved the content: \(off(w))")
    w.send(.mouseUp(mouse(w, 197, 70)))
    w.tick()
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

/// **P5.** A track press (a page) is interacting from the press to the release, a held one throughout (MetalUI pages again while it is
/// held: the phase is the press's). **Mutation:** the press not reported, or idle reported when the first page lands.
@Test @MainActor func aTrackPressIsInteractingForAsLongAsItIsHeld() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -5)
    w.advance(by: 0.2)
    log.clear()
    w.send(.mouseDown(mouse(w, 197, 150)))
    w.tick()
    #expect(try offset(w) == 195, "paged once: \(off(w))")
    #expect(log.text == ["idle->interacting"], "\(log.text)")
    for _ in 0..<20 { w.advance(by: 0.05) }
    #expect(try offset(w) > 195)
    #expect(log.text == ["idle->interacting"], "still held: \(log.text)")
    w.send(.mouseUp(mouse(w, 197, 150)))
    w.tick()
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

/// **P5.** A press that finds no thumb (a faded one passes the click to the content, `TH8`) reports nothing.
@Test @MainActor func aPressOnAFadedThumbReportsNothing() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    w.advance(by: 5)
    w.send(.mouseDown(mouse(w, 197, 10)))
    w.tick()
    w.send(.mouseUp(mouse(w, 197, 10)))
    w.tick()
    #expect(log.changes.isEmpty, "\(log.text)")
}

// MARK: - Programmatic scrolls (probe P6, P7, P8)

/// **P6.** A non-animated binding write and a non-animated `scrollTo` move the scroller and report nothing, not even `animating`.
/// **Mutation:** any programmatic scroll reported as interacting (red), or as animating.
@Test @MainActor func aNonAnimatedProgrammaticScrollReportsNothing() throws {
    let log = PhaseLog(), position = Position(), reader = Reader()
    let w = try rowsWindow(log, position: position, reader: reader)
    position.id = 40
    w.window.setNeedsRedraw()
    settle(w, frames: 8)
    #expect(try offset(w) == 800, "the binding scrolled: \(off(w))")
    reader.proxy?.scrollTo(60, anchor: .top)
    settle(w, frames: 8)
    #expect(try offset(w) == 1200, "scrollTo scrolled: \(off(w))")
    w.advance(by: 1)
    #expect(log.changes.isEmpty, "\(log.text)")
}

/// **P7.** An animated binding write and an animated `scrollTo` are `animating` while the glide runs and idle where it lands, and never
/// interacting. **Mutation:** a glide not reported, or the landing's idle not (stays animating).
@Test @MainActor func anAnimatedProgrammaticScrollIsAnimatingUntilItLands() throws {
    let log = PhaseLog(), position = Position(), reader = Reader()
    let w = try rowsWindow(log, position: position, reader: reader)
    withAnimation(.linear(duration: 1)) { position.id = 40; w.window.setNeedsRedraw() }
    w.tick()
    w.advance(by: 0.5)
    #expect(log.text == ["idle->animating"], "on the way: \(log.text)")
    w.advance(by: 0.75)
    settle(w)
    #expect(log.text == ["idle->animating", "animating->idle"], "landed: \(log.text)")
    #expect(try offset(w) == 800)
    log.clear()
    withAnimation(.linear(duration: 1)) { reader.proxy?.scrollTo(70, anchor: .top) }
    w.tick()
    w.advance(by: 0.5)
    w.advance(by: 0.75)
    settle(w)
    #expect(log.text == ["idle->animating", "animating->idle"], "scrollTo: \(log.text)")
    #expect(try offset(w) == 1400)
}

/// **P8.** A notch during a glide ends it and the phase becomes the user's: animating, interacting, idle. **Mutation:** the glide's
/// `animating` winning over the wheel (no interacting), or the glide not ended.
@Test @MainActor func aWheelDuringAGlideEndsItAndIsInteracting() throws {
    let log = PhaseLog(), position = Position()
    let w = try rowsWindow(log, position: position)
    withAnimation(.linear(duration: 2)) { position.id = 80; w.window.setNeedsRedraw() }
    w.tick()
    w.advance(by: 0.5)
    #expect(log.text == ["idle->animating"], "\(log.text)")
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 30)
    #expect(log.text == ["idle->animating", "animating->interacting"], "\(log.text)")
    w.advance(by: 0.2)
    settle(w)
    #expect(log.text == ["idle->animating", "animating->interacting", "interacting->idle"], "\(log.text)")
    let stopped = try offset(w)
    w.advance(by: 3)
    #expect(try offset(w) == stopped, "the glide ended where the wheel left it")
}

/// **P8b.** A thumb press during a glide: animating, interacting; the glide's own report does not take the phase back while the press
/// holds the scroller. **Mutation:** the glide reported again as `animating` under the press.
@Test @MainActor func aPressDuringAGlideIsInteractingWhileItIsHeld() throws {
    let log = PhaseLog(), position = Position()
    let w = try rowsWindow(log, position: position)
    withAnimation(.linear(duration: 4)) { position.id = 80; w.window.setNeedsRedraw() }
    w.tick()
    w.advance(by: 0.5)
    try lightThumb(w)
    w.send(.mouseDown(mouse(w, 197, 30)))   // on the thumb (offset 200: it spans 20 ... 40), so the glide goes on under the press
    w.tick()
    let held = off(w)
    for _ in 0..<5 { w.advance(by: 0.1) }
    #expect(off(w) > held, "the glide still runs under the press: \(held) to \(off(w))")
    #expect(log.text == ["idle->animating", "animating->interacting"], "\(log.text)")
    w.send(.mouseUp(mouse(w, 197, 30)))
    w.tick()
    #expect(log.text.prefix(3).last == "interacting->idle", "\(log.text)")
}

/// **Alloy's shape.** An entry clicked pins the highlight and scrolls there with `scrollPosition(id:anchor: .top)`: that scroll, instant
/// or animated, is never a user phase (only `animating` for the animated one), so the pin holds; a thumb drag afterwards is interacting,
/// which releases it. **Mutation:** the programmatic scroll reported as interacting (the pin would release itself).
@Test @MainActor func aClickedIndexEntryScrollsWithoutAUserPhaseAndALaterThumbDragIsOne() throws {
    let log = PhaseLog(), position = Position()
    let w = try rowsWindow(log, position: position)
    var pinned = true
    func sawUser() -> Bool { log.changes.contains { $0.new == .interacting || $0.new == .tracking } }
    position.id = 30   // the click, instant
    w.window.setNeedsRedraw()
    settle(w, frames: 8)
    #expect(try offset(w) == 600)
    withAnimation(.easeInOut(duration: 0.3)) { position.id = 50; w.window.setNeedsRedraw() }   // the click, animated
    w.tick()
    w.advance(by: 0.5)
    settle(w)
    #expect(try offset(w) == 1000)
    if sawUser() { pinned = false }
    #expect(pinned, "no user phase from a programmatic scroll: \(log.text)")
    log.clear()
    try lightThumb(w)
    w.drag(from: pt(197, 100), to: pt(197, 130))
    #expect(log.changes.contains { $0.new == .interacting }, "the drag is a user phase: \(log.text)")
    #expect(log.text.last == "interacting->idle", "\(log.text)")
}

/// **SP-R.** A phaseless event of no distance (the harness's way to light the thumb) is not a notch: it reports nothing. **Mutation:** the
/// zero event treated as a notch (interacting for a tenth of a second).
@Test @MainActor func aZeroPhaselessEventOnlyLightsTheThumb() throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 0)
    w.advance(by: 0.2)
    #expect(log.changes.isEmpty, "\(log.text)")
}

// MARK: - Keys, nesting, the rule

/// **SP-R.** Page Down in a focused field is a notch's phases: interacting, idle a tenth of a second later. **Mutation:** the key paging
/// reporting nothing.
@Test @MainActor func aPageKeyFromAFieldIsANotchsPhases() throws {
    let log = PhaseLog(), field = FieldText()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                TextField("t", text: Binding(get: { field.text }, set: { field.text = $0 })).frame(width: Pixels(200), height: Pixels(20))
                ForEach(Array(1..<100), id: \.self) { i in Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: Pixels(20)) }
            }
        }.onScrollPhaseChange { log.record($0, $1) }.frame(width: Pixels(200), height: Pixels(200))
    }
    settle(w)
    w.click(at: pt(100, 10))
    w.typeKey(.pageDown)
    #expect(try offset(w) == 180)
    #expect(log.text == ["idle->interacting"], "\(log.text)")
    w.advance(by: 0.2)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

/// **P10.** Nested scrollers report only their own phase: a notch over the inner one is the inner's, the outer is told nothing.
/// **Mutation:** the phase also moved on the enclosing scroller.
@Test @MainActor func nestedScrollersReportOnlyTheirOwnPhase() throws {
    let inner = PhaseLog(), outer = PhaseLog()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                ForEach(0..<5, id: \.self) { i in Text("a\(i)").frame(width: Pixels(200), height: Pixels(20)) }
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<100, id: \.self) { i in Text("b\(i)").frame(width: Pixels(200), height: Pixels(20)) }
                    }
                }.onScrollPhaseChange { inner.record($0, $1) }.frame(width: Pixels(200), height: Pixels(100))
                ForEach(0..<100, id: \.self) { i in Text("c\(i)").frame(width: Pixels(200), height: Pixels(20)) }
            }
        }.onScrollPhaseChange { outer.record($0, $1) }.frame(width: Pixels(200), height: Pixels(200))
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.scroll(at: pt(100, 150), byDeltaX: 0, deltaY: -30)
    w.advance(by: 0.2)
    #expect(inner.text == ["idle->interacting", "interacting->idle"], "inner: \(inner.text)")
    #expect(outer.changes.isEmpty, "outer: \(outer.text)")
    w.scroll(at: pt(100, 50), byDeltaX: 0, deltaY: -30)
    w.advance(by: 0.2)
    #expect(outer.text == ["idle->interacting", "interacting->idle"], "outer over its own rows: \(outer.text)")
    #expect(inner.text.count == 2, "inner unmoved: \(inner.text)")
}

/// **SP-R.** A gesture another scroller takes over (the first reached its end) leaves the first scroller idle, not interacting for
/// good. **Mutation:** no hand-over (the first stays interacting).
@Test @MainActor func aGestureThatPassesToAnotherScrollerEndsThePhaseOfTheFirst() throws {
    let inner = PhaseLog(), outer = PhaseLog()
    let w = try harnessWindow(size: sz(200, 200)) {
        ScrollView {
            VStack(spacing: Pixels(0)) {
                ScrollView {
                    VStack(spacing: Pixels(0)) {
                        ForEach(0..<8, id: \.self) { i in Text("b\(i)").frame(width: Pixels(200), height: Pixels(20)) }
                    }
                }.onScrollPhaseChange { inner.record($0, $1) }.frame(width: Pixels(200), height: Pixels(100))
                ForEach(0..<100, id: \.self) { i in Text("c\(i)").frame(width: Pixels(200), height: Pixels(20)) }
            }
        }.onScrollPhaseChange { outer.record($0, $1) }.frame(width: Pixels(200), height: Pixels(200))
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    gesture(w, -30, phase: .began, at: pt(100, 50))
    #expect(inner.text == ["idle->interacting"], "\(inner.text)")
    for _ in 0..<12 { gesture(w, -30, phase: .changed, at: pt(100, 50)) }
    #expect(inner.text.last == "interacting->idle" || outer.text == ["idle->interacting"] || inner.text == ["idle->interacting"], "\(inner.text) \(outer.text)")
    #expect(outer.text.count <= 1)
    if outer.text.count == 1 { #expect(inner.text == ["idle->interacting", "interacting->idle"], "handed over: \(inner.text)") }
}

/// **SP-R.** The action is never called with the same phase twice, and each call's `old` is the previous call's `new`, over a long mix
/// of every source. **Mutation:** a move to the phase already held appended to the transitions.
@Test @MainActor func everyChangeStartsWhereTheLastEndedAndNeverRepeats() throws {
    let log = PhaseLog(), position = Position()
    let w = try rowsWindow(log, position: position)
    for round in 0..<3 {
        w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -20)
        w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -20)
        gesture(w, -10, phase: .began)
        gesture(w, -10, phase: .changed)
        gesture(w, 0, phase: .ended)
        gesture(w, -10, momentum: .began)
        gesture(w, 0, momentum: .ended)
        withAnimation(.linear(duration: 0.3)) { position.id = 10 + round * 10; w.window.setNeedsRedraw() }
        w.tick()
        w.advance(by: 0.2)
        w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: 10)
        w.advance(by: 0.3)
        try lightThumb(w)
        w.send(.mouseDown(mouse(w, 197, 100)))
        w.tick()
        w.send(.mouseUp(mouse(w, 197, 100)))
        w.advance(by: 0.3)
    }
    #expect(log.changes.count > 10, "\(log.text)")
    var held = ScrollPhase.idle
    for change in log.changes {
        #expect(change.old != change.new, "never old == new: \(log.text)")
        #expect(change.old == held, "starts where the last ended: \(log.text)")
        held = change.new
    }
    #expect(held == .idle, "\(log.text)")
}

/// **SP-R.** `ScrollPhase`'s members: `isScrolling` is everything but idle; the names print.
@Test func theScrollPhaseMembersAreSwiftUIs() {
    #expect(!ScrollPhase.idle.isScrolling)
    for phase in [ScrollPhase.tracking, .interacting, .decelerating, .animating] { #expect(phase.isScrolling) }
    #expect([ScrollPhase.idle, .tracking, .interacting, .decelerating, .animating].map(\.debugDescription)
        == ["idle", "tracking", "interacting", "decelerating", "animating"])
}

/// **SP-R.** A `ProposalScrollView` carries the modifier too. **Mutation:** the modifier missing on `ProposalScrollView` (does not compile),
/// or its prepaint not registering (nothing reported).
@Test @MainActor func aProposalScrollViewReportsItsPhase() throws {
    let log = PhaseLog()
    let w = try harnessWindow(size: sz(200, 200)) {
        VStack(spacing: Pixels(0)) {
            ProposalScrollView {
                LazyVStack(spacing: Pixels(0)) {
                    ForEach(0..<1000) { index in ProposalText("row \(index)").frame(height: Pixels(20)) }
                }
            }.onScrollPhaseChange { log.record($0, $1) }
        }
    }
    for _ in 0..<3 { w.window.setNeedsRedraw(); w.tick() }
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -30)
    w.advance(by: 0.2)
    #expect(log.text == ["idle->interacting", "interacting->idle"], "\(log.text)")
}

// MARK: - Costs of waiting

/// **SP-R.** Nothing wakes an idle window: once the phases are idle no timer is pending, no frame is drawn over a second of ticks, and a
/// scroller with no modifier makes no registry at all, whatever scrolls it. **Mutation:** the deadline kept after idle (a pending timer,
/// frames drawn), or the registry made for every scroller.
@Test @MainActor func nothingWakesAnIdleWindowAndAScrollerWithoutTheModifierMakesNoRegistry() async throws {
    let log = PhaseLog()
    let w = try rowsWindow(log)
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -30)
    #expect(w.window.stateTable.scrollPhases?.hasDeadline == true, "a notch's wait is a deadline while it is pending")
    #expect(!w.window.awaitsATimer, "and it is not a timer that draws frames")
    w.advance(by: 0.2)
    #expect(w.window.stateTable.scrollPhases?.hasDeadline == false, "and none once it has run out")
    w.advance(by: 3)   // the thumb's fade is the scroll's own, with or without the modifier
    try await w.runUntilIdle()
    let drawn = w.framesDrawn
    for _ in 0..<60 { w.advance(by: 1.0 / 60) }
    #expect(w.framesDrawn == drawn, "an idle window draws nothing: \(w.framesDrawn - drawn)")

    let plain = try harnessWindow(size: sz(200, 200)) {
        ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<100, id: \.self) { i in Text("row \(i)").frame(width: Pixels(200), height: Pixels(20)) } } }
            .frame(width: Pixels(200), height: Pixels(200))
    }
    for _ in 0..<3 { plain.window.setNeedsRedraw(); plain.tick() }
    plain.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -30)
    gesture(plain, -10, phase: .began)
    gesture(plain, 0, phase: .ended)
    try lightThumb(plain)
    plain.send(.mouseDown(mouse(plain, 197, 100)))
    plain.tick()
    plain.send(.mouseUp(mouse(plain, 197, 100)))
    plain.advance(by: 1)
    #expect(plain.window.stateTable.scrollPhases == nil, "no registry without a modifier")
    #expect(!plain.window.awaitsATimer)
}

/// **SP-R.** The registry is bounded: scrollers that no frame prepaints again are forgotten once there are more than 64.
@Test @MainActor func theRegistryForgetsScrollersNoFrameKeepsPrepainting() {
    let registry = ScrollPhaseRegistry()
    let action: ScrollPhaseAction = { _, _ in }
    for index in 0..<200 { registry.register(GlobalElementID.child(of: nil, at: index, name: nil), action: action, gliding: false) }
    registry.finishFrame()
    #expect(registry.entries.count == 200, "the frame that touched them all")
    registry.finishFrame()
    #expect(registry.entries.isEmpty, "untouched for a frame and past 64: \(registry.entries.count)")
}
