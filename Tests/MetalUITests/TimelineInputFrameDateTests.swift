import Foundation
import Observation
import Testing
import Metal
import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUITestSupport
@testable import MetalUI

// A frame drawn outside a display-link tick (an input's immediate draw, `FP-M`) carries the last tick's
// timestamp, however old, so a timeline's date on it comes from the wall clock (ruling `KF-AU`, record 525).
//
// **No test sleeps or reads the real clock**: the store's wall clock and the input pacing clock are values the
// test moves, and the wake scheduler only records.

@Observable @MainActor private final class Reveal {
    var shown = false
    var presses = 0
}

/// A window with immediate input on, driven by hand against a fake wall clock.
@MainActor private final class InputRig {
    static let step = 1.0 / 60
    let window: Window
    let platform: FakePlatformWindow
    var timestamp = 100.0
    /// The fake wall clock, seconds since the reference date.
    var wall = 800_000_000.0
    var wallReads = 0
    var pacingClock: UInt64 = 1_000_000_000
    /// Element requests of every build adopted.
    var requests = 0
    /// The pending wake and how often one was scheduled, as the recording scheduler last saw them.
    var wake: (date: Double, fire: @MainActor () -> Void)?

    var store: TimelineStore { window.animationStore.timeline }

    init<Root: Element>(_ reveal: Reveal, _ content: @escaping @MainActor () -> Root) throws {
        (window, platform) = try makeFakeWindowOnDefaultDevice(size: 200, startsDisplayLink: true, content: content)
        window.testingOnFrameAdopted { [weak self] work in self?.requests += work.elementRequests }
        window.drawsImmediatelyOnInput = true
        window.immediateInputClock = { [weak self] in self?.pacingClock ?? 0 }
        window.onInput = { _ in
            reveal.presses += 1
            reveal.shown = true
            return true
        }
        store.wallClock = { [weak self] in
            self?.wallReads += 1
            return Date(timeIntervalSinceReferenceDate: self?.wall ?? 0)
        }
        store.scheduler = { [weak self] date, fire in
            self?.wake = (date.timeIntervalSinceReferenceDate, fire)
            return { [weak self] in self?.wake = nil }
        }
    }

    func tick() {
        timestamp += Self.step
        wall += Self.step
        platform.simulateTick(timestamp: timestamp)
    }

    func run(_ count: Int) {
        for _ in 0..<count { tick() }
    }

    /// The link is paused for `seconds` (both clocks run on, no tick arrives, so the window still holds the last
    /// tick's timestamp), then a key arrives, answering how many frames it drew before any tick.
    @discardableResult
    func press(_ key: String = "a", after seconds: Double = 0) -> Int {
        wall += seconds
        timestamp += seconds
        pacingClock += 1_000_000_000
        let before = window.framesDrawn
        _ = platform.simulateInput(.keyDown(KeyEvent(charactersIgnoringModifiers: key, characters: key,
                                                     modifiers: [], timestamp: 0)))
        return window.framesDrawn - before
    }
}

private struct RevealLogs {
    let anchor = TLLog()
    let periodic = TLLog()
    let paused = TLLog()
}

private let epoch = Date(timeIntervalSinceReferenceDate: 0)

/// A paused timeline on screen (it anchors the store's offset and keeps the window idle), and two more a key reveals.
@MainActor private func revealRig(_ reveal: Reveal, _ logs: RevealLogs) throws -> InputRig {
    try InputRig(reveal) {
        HStack {
            TimelineView(.animation(paused: true)) { tlLeaf($0, logs.anchor) }
            if reveal.shown {
                TimelineView(.periodic(from: epoch, by: 1)) { tlLeaf($0, logs.periodic) }
                TimelineView(.animation(paused: true)) { tlLeaf($0, logs.paused) }
            }
        }
    }
}

/// **KF-AU 1.** A key an hour after the last tick reveals a periodic and a paused timeline: the frame it draws at
/// once dates both now, and the paused one keeps that date. **Mutations:** delete the wall-clock arm of
/// `TimelineStore.frameDate(at:)`; never set `drawsFromTick` back to `false` after a tick.
@MainActor @Test func aTimelineRevealedByAKeyInAnIdleWindowShowsTheCurrentDate() throws {
    let reveal = Reveal(), logs = RevealLogs()
    let rig = try revealRig(reveal, logs)
    rig.run(5)
    let first = try #require(logs.anchor.dates.first)
    #expect(rig.press(after: 3600) == 1, "drawn at once")
    let periodic = try #require(logs.periodic.dates.last)
    let paused = try #require(logs.paused.dates.last)
    #expect(periodic <= rig.wall && rig.wall - periodic < 1, "periodic \(periodic), wall \(rig.wall)")
    #expect(abs(paused - rig.wall) < 1e-6, "paused \(paused), wall \(rig.wall)")
    #expect(logs.anchor.dates.last == first, "a paused timeline already shown keeps its date")
    let shownAt = paused
    rig.run(5)
    rig.window.setNeedsRedraw()
    rig.run(1)
    #expect(logs.paused.dates.last == shownAt, "and the revealed one keeps the date it appeared with")
}

/// **KF-AU 2.** A frame drawn by the app's own `drawFrameIfNeeded()` is outside a tick too. **Mutation:** as 1.
@MainActor @Test func aDrawOutsideATickShowsTheCurrentDate() throws {
    let reveal = Reveal(), logs = RevealLogs()
    let rig = try revealRig(reveal, logs)
    rig.run(5)
    rig.wall += 3600
    reveal.shown = true
    rig.window.drawFrameIfNeeded()
    let paused = try #require(logs.paused.dates.last)
    #expect(abs(paused - rig.wall) < 1e-6, "paused \(paused), wall \(rig.wall)")
}

/// **KF-AU 3.** A tick's timestamp is when its frame is to be shown, ahead of the clock: an input's frame just
/// after it does not date earlier than that tick's. **Mutation:** the wall clock alone in `frameDate(at:)`
/// (no `max`).
@MainActor @Test func anInputFrameIsNeverDatedBeforeTheLastTicks() throws {
    let log = TLLog()
    let reveal = Reveal()
    let rig = try InputRig(reveal) {
        HStack {
            TimelineView(.animation(paused: reveal.presses > 0)) { _ in Rectangle().frame(width: Pixels(1), height: Pixels(1)) }
            if reveal.shown { TimelineView(.animation(paused: true)) { tlLeaf($0, log) } }
        }
    }
    rig.run(5)
    let offset = try #require(rig.store.clockOffset)
    // The clock is 0.2 s behind the frame the last tick drew (inside `maximumDrift`).
    rig.wall -= 0.2
    reveal.shown = true
    rig.window.drawFrameIfNeeded()
    let shown = try #require(log.dates.last)
    #expect(shown == Date(timeIntervalSinceReferenceDate: rig.timestamp + offset).timeIntervalSinceReferenceDate,
            "shown \(shown), wall \(rig.wall)")
}

/// **KF-AU 4.** A set offset (a test's, the simulated clock's) dates an input's frame from the timestamp alone,
/// as before. **Mutation:** delete `!isPinned` from `frameDate(at:)`.
@MainActor @Test func aPinnedOffsetDatesAnInputFrameFromItsTimestamp() throws {
    let anchor = 700_000_000.0
    let reveal = Reveal(), logs = RevealLogs()
    let rig = try revealRig(reveal, logs)
    rig.store.clockOffset = anchor
    rig.run(5)
    let lastTick = rig.timestamp
    rig.press(after: 3600)
    // `AN-AL`: the frame's timestamp is the link's time now, the last tick's moved on by the pacing clock (1 s here).
    #expect(logs.paused.dates.last == Date(timeIntervalSinceReferenceDate: lastTick + 1 + anchor)
        .timeIntervalSinceReferenceDate)
    #expect(rig.wallReads == 0)
}

/// **KF-AU 5.** Bismuth's shape: Return in a focused `TextField` whose `onSubmit` reveals a row of elapsed seconds,
/// in a window idle for an hour. The row's first frame shows the current second, and its next wake is the next
/// second: nothing is drawn before it, and the frame it draws shows it. `anchored`: another timeline had taken the
/// clock's offset an hour ago; not, the store has never taken one, and an input's frame must not take it from its
/// old timestamp. **Mutations:** as 1; anchor the offset in `frameDate(at:)`'s wall-clock arm (`anchored: false`:
/// the tick after the key takes the offset again and draws an extra frame).
@MainActor @Test(arguments: [true, false])
func aRowRevealedByReturnInAFocusedFieldCountsFromNow(anchored: Bool) throws {
    let reveal = Reveal(), log = TLLog(), anchorLog = TLLog()
    let rig = try InputRig(reveal) {
        HStack {
            if anchored { TimelineView(.animation(paused: true)) { tlLeaf($0, anchorLog) } }
            TextField("Message", text: "hi", onChange: { _ in }).onSubmit { reveal.shown = true }
            if reveal.shown { TimelineView(.periodic(from: epoch, by: 1)) { tlLeaf($0, log) } }
        }
    }
    rig.window.onInput = nil
    rig.run(2)
    rig.press("\t")
    rig.run(5)
    try #require(rig.window.focusedElement != nil, "the field is focused")
    #expect((rig.store.clockOffset != nil) == anchored)
    #expect(rig.press("\r", after: 3600.25) == 1, "drawn at once")
    let shown = try #require(log.dates.last)
    let second = rig.wall.rounded(.down)
    #expect(shown == second, "shown \(shown), wall \(rig.wall)")
    #expect(rig.wake?.date == second + 1, "wake \(rig.wake?.date ?? 0), wall \(rig.wall)")

    let drawn = rig.window.framesDrawn
    while rig.wall + 2 * InputRig.step < second + 1 { rig.tick() }
    #expect(rig.window.framesDrawn == drawn, "nothing draws before the second is up")
    #expect(rig.wake?.date == second + 1)
    while rig.wall < second + 1 { rig.tick() }
    let due = try #require(rig.wake)
    rig.wake = nil
    due.fire()
    rig.tick()
    #expect(rig.window.framesDrawn == drawn + 1)
    #expect(log.dates.last == second + 1, "shown \(log.dates.last ?? 0), wall \(rig.wall)")
    #expect(rig.wake?.date == second + 2)
}

// MARK: - Cost

#if canImport(Darwin)
private struct FrameCost: CustomStringConvertible {
    var requests: Int
    var allocations: Int
    var wallReads: Int
    var description: String { "requests \(requests), allocations \(allocations), wall reads \(wallReads)" }
}

/// The cheapest of several samples of `body`.
@MainActor private func cheapest(_ rig: InputRig, _ body: () -> Void) throws -> FrameCost {
    var best: FrameCost?
    for _ in 0..<24 {
        let reads = rig.wallReads, requests = rig.requests
        let counted = countAllocations(body)
        let sample = FrameCost(requests: rig.requests - requests, allocations: try #require(counted),
                               wallReads: rig.wallReads - reads)
        if best.map({ sample.allocations < $0.allocations }) ?? true { best = sample }
    }
    return try #require(best)
}

/// The three frames a window can be asked for: an idle tick (nothing to draw), a tick's drawn frame and an
/// input's, warmed, measured in one window.
@MainActor private func costs(_ rig: InputRig) throws -> (idle: FrameCost, ticked: FrameCost, input: FrameCost) {
    for _ in 0..<5 { rig.press(); rig.tick() }
    let idle = try cheapest(rig) { rig.tick() }
    let ticked = try cheapest(rig) { rig.window.setNeedsRedraw(); rig.tick() }
    let before = rig.window.framesDrawn
    let input = try cheapest(rig) { rig.press() }
    #expect(rig.window.framesDrawn - before == 24, "every press drew at once")
    return (idle, ticked, input)
}

/// **KF-AU 6.** A window with no timeline never reads the wall clock, on a tick or an input, and costs the same
/// frames with the clock moved an hour. **Mutation:** read `wallClock()` in `frameDate(at:)`'s caller for every
/// frame (in `drawFrameIfNeeded`).
@MainActor @Test func anInputFrameWithNoTimelineCostsWhatItDid() throws {
    let reveal = Reveal()
    let rig = try InputRig(reveal) {
        HStack { Rectangle().frame(width: Pixels(reveal.presses > 0 ? 10 : 11), height: Pixels(9)) }
    }
    let steady = try costs(rig)
    rig.wall += 3600
    let jumped = try costs(rig)
    #expect(rig.wallReads == 0)
    #expect(steady.idle.requests == 0 && steady.ticked.requests == 2 && steady.input.requests == 2, "\(steady)")
    #expect(jumped.idle.requests == 0 && jumped.ticked.requests == 2 && jumped.input.requests == 2, "\(jumped)")
    #expect(jumped.idle.allocations == steady.idle.allocations, "\(jumped) against \(steady)")
    #expect(jumped.ticked.allocations == steady.ticked.allocations, "\(jumped) against \(steady)")
    #expect(jumped.input.allocations == steady.input.allocations, "\(jumped) against \(steady)")
    print("KF-AU costs none: \(steady) / \(jumped)")
}

/// **KF-AU 7.** A periodic timeline's idle, ticked and input frames cost what they do with the offset pinned
/// (the frame before this ruling: no read, no arm), in the same window: an input frame reads the clock once, no
/// allocation, no element request. **Mutation:** allocate in `frameDate(at:)`'s wall-clock arm.
@MainActor @Test func aPeriodicTimelinesInputFrameCostsNothingForTheDate() throws {
    let reveal = Reveal(), log = TLLog()
    log.dates.reserveCapacity(1_000)
    log.cadences.reserveCapacity(1_000)
    let rig = try InputRig(reveal) {
        HStack {
            TimelineView(.periodic(from: epoch, by: 1000)) { tlLeaf($0, log) }
            Rectangle().frame(width: Pixels(reveal.presses > 0 ? 10 : 11), height: Pixels(9))
        }
    }
    let checked = try costs(rig)
    let offset = rig.store.clockOffset
    rig.store.clockOffset = offset
    let pinned = try costs(rig)
    #expect(checked.input.wallReads == 1 && pinned.input.wallReads == 0, "\(checked) / \(pinned)")
    #expect(checked.idle.requests == 0 && checked.ticked.requests == 4 && checked.input.requests == 4, "\(checked)")
    #expect(pinned.idle.requests == 0 && pinned.ticked.requests == 4 && pinned.input.requests == 4, "\(pinned)")
    #expect(checked.idle.allocations == pinned.idle.allocations, "\(checked) against \(pinned)")
    #expect(checked.ticked.allocations == pinned.ticked.allocations, "\(checked) against \(pinned)")
    #expect(checked.input.allocations == pinned.input.allocations, "\(checked) against \(pinned)")
    print("KF-AU costs periodic: \(checked) / pinned \(pinned)")
}
#endif
