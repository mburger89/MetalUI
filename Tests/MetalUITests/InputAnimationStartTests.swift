import Foundation
import Observation
import Testing
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUITestSupport
import MetalUICodeBuffer
@testable import MetalUI

// An animation started by input at an idle window starts at the input (ruling `AN-AL`, record 526): the frame
// drawn at once for it (`FP-M`) carries the link time it is now, not the last tick's, which is as old as the link
// has been paused. No test sleeps or reads the real clock: the wall clock, the pacing clock and the tick
// timestamps are values the test moves.

@Observable @MainActor private final class Model {
    var wide = false
    var shown = false
}

/// A window with immediate input, whose link time, wall clock and pacing clock move together.
@MainActor private final class Rig {
    static let step = 1.0 / 60
    let window: Window
    let platform: FakePlatformWindow
    var timestamp = 100.0
    var wall = 800_000_000.0
    var pacingClock: UInt64 = 1_000_000_000
    var pacingReads = 0
    /// Time each read of the pacing clock takes: a slow build between the reads.
    var slowReads = 0.0
    var requests = 0
    var wake: Double?

    init<Root: Element>(immediate: Bool = true, _ content: @escaping @MainActor () -> Root) throws {
        (window, platform) = try makeFakeWindowOnDefaultDevice(size: 200, startsDisplayLink: true, content: content)
        window.testingOnFrameAdopted { [weak self] work in self?.requests += work.elementRequests }
        window.drawsImmediatelyOnInput = immediate
        window.immediateInputClock = { [weak self] in
            guard let self else { return 0 }
            self.pacingReads += 1
            let now = self.pacingClock
            if self.slowReads > 0 { self.pass(self.slowReads) }
            return now
        }
        window.animationStore.timeline.wallClock = { [weak self] in
            Date(timeIntervalSinceReferenceDate: self?.wall ?? 0)
        }
        window.animationStore.timeline.scheduler = { [weak self] date, _ in
            self?.wake = date.timeIntervalSinceReferenceDate
            return { [weak self] in self?.wake = nil }
        }
    }

    func pass(_ seconds: Double) {
        wall += seconds
        timestamp += seconds
        pacingClock += UInt64(seconds * 1_000_000_000)
    }

    func tick() {
        pass(Self.step)
        platform.simulateTick(timestamp: timestamp)
    }

    func run(_ count: Int) {
        for _ in 0..<count { tick() }
    }

    func key(_ key: String = "a") {
        _ = platform.simulateInput(.keyDown(KeyEvent(charactersIgnoringModifiers: key, characters: key,
                                                     modifiers: [], timestamp: 0)))
    }

    func click(_ x: Float, _ y: Float) {
        let mouse = MouseEvent(position: Point(x: Pixels(x), y: Pixels(y)), modifiers: [])
        _ = platform.simulateInput(.mouseDown(mouse))
        pass(0.1)   // a button is held a while: the release draws at once too (`FP-M`'s pacing)
        _ = platform.simulateInput(.mouseUp(mouse))
    }

    /// The width, in points, of the one rect 9 points high.
    var barWidth: Float {
        guard let bar = window.lastScene.rects.first(where: { abs($0.bounds.size.height - 9 * scale) < 0.01 })
        else { return -1 }
        return bar.bounds.size.width / scale
    }

    /// The opacity of the one rect 9 points high, or 0 when it is not drawn.
    var barAlpha: Float {
        window.lastScene.rects.first { abs($0.bounds.size.height - 9 * scale) < 0.01 }?.background.a ?? 0
    }

    var scale: Float { platform.scaleFactor }
}

@MainActor private func bar(_ model: Model) -> some ProposalElementGroup {
    Rectangle().frame(width: Pixels(model.wide ? 100 : 10), height: Pixels(9))
}

/// A window idle for an hour, its link paused.
@MainActor private func idled(_ rig: Rig) {
    rig.run(5)
    rig.pass(3600)
}

/// The bar's width on the input's frame and after each of `ticks` ticks.
@MainActor private func widths(_ rig: Rig, ticks: Int) -> [Float] {
    var out = [rig.barWidth]
    for _ in 0..<ticks {
        rig.tick()
        out.append(rig.barWidth)
    }
    return out
}

/// The run of a one-second linear animation from 10 to 100 as ticks of 1/60 s show it: at the start on the
/// input's frame, about half way after half a second, finished after a second and a little.
@MainActor private func expectFullRun(_ widths: [Float], _ comment: Comment? = nil,
                                      sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(abs(widths[0] - 10) < 0.01, comment, sourceLocation: sourceLocation)
    #expect(widths[1] > 10 && widths[1] < 16, "first tick \(widths[1])", sourceLocation: sourceLocation)
    #expect(widths[30] > 45 && widths[30] < 65, "after half a second \(widths[30])", sourceLocation: sourceLocation)
    #expect(abs(widths[62] - 100) < 0.01, "after a second \(widths[62])", sourceLocation: sourceLocation)
}

/// **AN-AL 1.** A key handler's `withAnimation` in a window idle for an hour runs its whole duration.
/// **Mutation:** `frameTimestamp()` answers `lastTick`.
@MainActor @Test func anAnimationStartedByAKeyInAnIdleWindowRunsItsFullDuration() throws {
    let model = Model()
    let rig = try Rig { HStack { bar(model) } }
    rig.window.onInput = { _ in
        withAnimation(.linear(duration: 1)) { model.wide = true }
        return true
    }
    idled(rig)
    rig.key()
    expectFullRun(widths(rig, ticks: 62))
}

/// **AN-AL 2.** So does one started by a click, and an implicit `.animation(_:value:)` the click's write reaches.
/// **Mutation:** as 1.
@MainActor @Test(arguments: [true, false])
func anAnimationStartedByAClickRunsItsFullDuration(implicit: Bool) throws {
    let model = Model()
    let rig = try Rig {
        VStack {
            if implicit { bar(model).animation(.linear(duration: 1), value: model.wide) } else { bar(model) }
            Rectangle().frame(width: Pixels(200), height: Pixels(150)).onTapGesture {
                if implicit { model.wide = true } else { withAnimation(.linear(duration: 1)) { model.wide = true } }
            }
        }
    }
    idled(rig)
    rig.click(100, 110)
    try #require(model.wide, "the click landed")
    expectFullRun(widths(rig, ticks: 62))
}

/// **AN-AL 3.** A transition inserted by input fades in over its duration. **Mutation:** as 1.
@MainActor @Test func aTransitionStartedByInputRunsItsFullDuration() throws {
    let model = Model()
    let rig = try Rig {
        VStack {
            Rectangle().frame(width: Pixels(20), height: Pixels(20))
            if model.shown { Rectangle().frame(width: Pixels(10), height: Pixels(9)).transition(.opacity) }
        }
    }
    rig.window.onInput = { _ in
        withAnimation(.linear(duration: 1)) { model.shown = true }
        return true
    }
    idled(rig)
    rig.key()
    #expect(rig.barAlpha < 0.01, "on the input's frame \(rig.barAlpha)")
    var alphas: [Float] = []
    for _ in 0..<62 {
        rig.tick()
        alphas.append(rig.barAlpha)
    }
    #expect(alphas[29] > 0.35 && alphas[29] < 0.65, "after half a second \(alphas[29])")
    #expect(alphas[61] > 0.99, "after a second \(alphas[61])")
}

/// **AN-AL 4.** A spring started by input starts at rest at the input. **Mutation:** as 1.
@MainActor @Test func aSpringStartedByInputStartsAtTheInput() throws {
    let model = Model()
    let rig = try Rig { HStack { bar(model) } }
    rig.window.onInput = { _ in
        withAnimation(.spring(duration: 1, bounce: 0)) { model.wide = true }
        return true
    }
    idled(rig)
    rig.key()
    let run = widths(rig, ticks: 12)
    #expect(abs(run[0] - 10) < 0.01, "\(run)")
    #expect(run[1] >= 10 && run[1] < 14, "first tick \(run)")
    #expect(run[12] > 20 && run[12] < 90, "after 0.2 s \(run)")
}

/// **AN-AL 5.** A link that stopped delivering ticks with no idle tick to pause it (an occluded window) leaves the
/// last drawn tick's frame to measure from. **Mutation:** do not note the link time on a tick's committed frame.
@MainActor @Test func aLinkThatStoppedWithoutPausingStillStartsAnAnimationAtTheInput() throws {
    let model = Model()
    let rig = try Rig { HStack { bar(model) } }
    rig.window.onInput = { _ in
        withAnimation(.linear(duration: 1)) { model.wide = true }
        return true
    }
    // Every tick draws, so none pauses the link.
    for _ in 0..<5 {
        rig.window.setNeedsRedraw()
        rig.tick()
    }
    rig.pass(3600)
    rig.key()
    expectFullRun(widths(rig, ticks: 62))
}

/// **AN-AL 6.** An input's frame does not become the link time: its commit is a build's length after the time it
/// was given, so a second input measured from it would start that much early. Here the first input's build takes
/// half a second and no tick follows it. **Mutation:** note the link time on every committed frame.
@MainActor @Test func anInputFramesSlowBuildDoesNotMoveTheNextAnimationsStart() throws {
    let model = Model()
    let rig = try Rig { HStack { bar(model) } }
    rig.window.onInput = { _ in
        if model.shown { withAnimation(.linear(duration: 1)) { model.wide = true } }
        model.shown = true
        return true
    }
    idled(rig)
    // The first key draws; its frame's commit reads the clock half a second after its time was taken.
    rig.slowReads = 0.5
    rig.key()
    rig.slowReads = 0
    rig.pass(3600)
    rig.key()
    expectFullRun(widths(rig, ticks: 62))
}

/// **AN-AL 7** (amends `KF-AU` item 5). A code view's caret deadline noted on an input's frame lies ahead of the
/// clock, and the next tick draws nothing for it. **Mutation:** as 1.
@MainActor @Test func aCaretDeadlineNotedOnAnInputFrameIsNotAlreadyPast() throws {
    let buffer = CodeBuffer("let a = 1\nlet b = 2\n")
    let decorations = CodeDecorations(buffer: buffer)
    let rig = try Rig { CodeView(buffer: buffer, decorations: decorations).font(size: 12) }
    rig.run(3)
    rig.click(60, 8)
    rig.run(3)
    try #require(rig.window.focusedElement != nil)
    #expect(rig.window.animationStore.timeline.clockOffset != nil, "the caret anchored the clock")
    rig.pass(3600.1)
    rig.wake = nil
    rig.click(80, 8)
    let wake = try #require(rig.wake)
    #expect(wake > rig.wall && wake - rig.wall < 0.6, "wake \(wake), wall \(rig.wall)")
    let drawn = rig.window.framesDrawn
    rig.tick()
    #expect(rig.window.framesDrawn == drawn, "nothing is due yet")
}

/// **AN-AL 8.** A window that does not draw on input reads the pacing clock for nothing, on ticks or input.
/// **Mutation:** delete the `drawsImmediatelyOnInput` test where the link time is noted.
@MainActor @Test func aWindowWithoutImmediateInputNeverReadsThePacingClock() throws {
    let model = Model()
    let rig = try Rig(immediate: false) { HStack { bar(model) } }
    rig.window.onInput = { _ in
        withAnimation(.linear(duration: 1)) { model.wide = true }
        return true
    }
    idled(rig)
    rig.key()
    rig.run(70)
    #expect(rig.pacingReads == 0)
}

/// **AN-AL 10.** A freshly opened window draws its first frame outside a tick and its ticks find it clean: the
/// tick that pauses the link is the only one to measure from. **Mutation:** do not note the link time there.
@MainActor @Test func aFreshWindowWhoseTicksDrewNothingStartsAnAnimationAtTheInput() throws {
    let model = Model()
    let rig = try Rig { HStack { bar(model) } }
    rig.window.onInput = { _ in
        withAnimation(.linear(duration: 1)) { model.wide = true }
        return true
    }
    rig.window.drawFrameIfNeeded()
    let drawn = rig.window.framesDrawn
    idled(rig)
    try #require(rig.window.framesDrawn == drawn, "no tick drew")
    rig.key()
    expectFullRun(widths(rig, ticks: 62))
}

// MARK: - Cost

#if canImport(Darwin)
private struct FrameCost: CustomStringConvertible {
    var requests: Int
    var allocations: Int
    var clockReads: Int
    var description: String { "requests \(requests), allocations \(allocations), clock reads \(clockReads)" }
}

@MainActor private func cheapest(_ rig: Rig, _ body: () -> Void, prepare: () -> Void = {}) throws -> FrameCost {
    var best: FrameCost?
    for _ in 0..<24 {
        prepare()
        let reads = rig.pacingReads, requests = rig.requests
        let counted = countAllocations(body)
        let sample = FrameCost(requests: rig.requests - requests, allocations: try #require(counted),
                               clockReads: rig.pacingReads - reads)
        if best.map({ sample.allocations < $0.allocations }) ?? true { best = sample }
    }
    return try #require(best)
}

/// **AN-AL 9.** An idle tick, a ticked frame and an input frame, with and without an animation: the element
/// requests, and allocations equal to a same-process control that never takes the link time (the frame as it was:
/// with no tick-noted link time `frameTimestamp()` is `lastTick`). An idle tick that pauses the link reads the
/// monotonic clock once, an input frame once for its time and once for its commit (and once to decide), no
/// allocation. **Mutation:** allocate in `frameTimestamp()`'s estimate; read the clock on a tick frame.
@MainActor @Test(arguments: [false, true])
func takingTheLinkTimeCostsNoRequestAndNoAllocation(animated: Bool) throws {
    func measure(_ noted: Bool) throws -> (idle: FrameCost, ticked: FrameCost, input: FrameCost) {
        let model = Model()
        let rig = try Rig { HStack { bar(model) } }
        rig.window.onInput = { _ in
            if animated {
                withAnimation(.linear(duration: 0.001)) { model.wide.toggle() }
            } else {
                model.wide.toggle()
            }
            return true
        }
        rig.window.testingDisablesLinkTime = !noted
        for _ in 0..<5 { rig.pass(1); rig.key(); rig.run(3) }
        let idle = try cheapest(rig) { rig.tick() }
        let ticked = try cheapest(rig) { rig.window.setNeedsRedraw(); rig.tick() }
        let before = rig.window.framesDrawn
        let input = try cheapest(rig, { rig.key() }, prepare: { rig.run(3); rig.pass(1) })
        #expect(rig.window.framesDrawn > before)
        return (idle, ticked, input)
    }
    let taken = try measure(true)
    let control = try measure(false)
    print("AN-AL costs animated=\(animated): \(taken) / control \(control)")
    #expect(taken.idle.requests == 0 && control.idle.requests == 0)
    #expect(taken.ticked.requests == control.ticked.requests && taken.ticked.requests == 2, "\(taken)")
    #expect(taken.input.requests == control.input.requests && taken.input.requests == 2, "\(taken)")
    #expect(taken.idle.allocations == control.idle.allocations, "\(taken) against \(control)")
    #expect(taken.ticked.allocations == control.ticked.allocations, "\(taken) against \(control)")
    #expect(taken.input.allocations == control.input.allocations, "\(taken) against \(control)")
    #expect(taken.idle.clockReads == 1 && control.idle.clockReads == 0, "\(taken) / \(control)")
    #expect(taken.ticked.clockReads == 1 && control.ticked.clockReads == 1, "\(taken) / \(control)")
    #expect(taken.input.clockReads == 3 && control.input.clockReads == 2, "\(taken) / \(control)")
}
#endif
