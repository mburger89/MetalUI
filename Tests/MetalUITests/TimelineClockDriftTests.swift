import Foundation
import Testing
import Metal
import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUITestSupport
@testable import MetalUI

// The timeline clock follows the wall clock after a sleep or a change of the time (ruling `KF-AT`, record 522).
// The display link's clock stands still while the machine sleeps, so an offset taken once fell behind: a periodic
// timeline showed past dates and its next wake was already due, so the window redrew every frame.
//
// **No test sleeps or reads the real clock**: the store's wall clock is a value the test moves, its scheduler is a
// recorder, and the test fires a recorded wake when the fake wall clock reaches it, as the real `Task` would.

/// A window driven tick by tick against a fake wall clock and a recording scheduler.
@MainActor private final class DriftRig {
    static let step = 1.0 / 60
    let window: Window
    let platform: FakePlatformWindow
    var timestamp = 100.0
    /// The fake wall clock, seconds since the reference date.
    var wall = 800_000_000.0
    var wallReads = 0
    var wake: (date: Double, fire: @MainActor () -> Void)?
    var schedules = 0
    var cancels = 0
    /// Element requests of every build adopted.
    var requests = 0

    var store: TimelineStore { window.animationStore.timeline }

    init<Root: Element>(_ content: @escaping @MainActor () -> Root) throws {
        (window, platform) = try makeFakeWindowOnDefaultDevice(size: 200, startsDisplayLink: true, content: content)
        window.testingOnFrameAdopted { [weak self] work in self?.requests += work.elementRequests }
        store.wallClock = { [weak self] in
            self?.wallReads += 1
            return Date(timeIntervalSinceReferenceDate: self?.wall ?? 0)
        }
        store.scheduler = { [weak self] date, fire in
            self?.schedules += 1
            self?.wake = (date.timeIntervalSinceReferenceDate, fire)
            return { [weak self] in
                self?.cancels += 1
                self?.wake = nil
            }
        }
    }

    /// One display-link frame: both clocks move 1/60 s, a due wake fires, the tick runs.
    func tick() {
        timestamp += Self.step
        wall += Self.step
        if let due = wake, due.date <= wall {
            wake = nil
            due.fire()
        }
        platform.simulateTick(timestamp: timestamp)
    }

    /// `count` ticks, answering how many frames they drew.
    @discardableResult
    func run(_ count: Int) -> Int {
        let before = window.framesDrawn
        for _ in 0..<count { tick() }
        return window.framesDrawn - before
    }

}

@MainActor private func periodicRig(_ log: TLLog) throws -> DriftRig {
    try DriftRig {
        HStack {
            TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { tlLeaf($0, log) }
        }
    }
}

/// A shown date is the schedule's last entry not after now, so it trails the wall clock by under one period.
@MainActor private func followsTheWallClock(_ log: TLLog, _ rig: DriftRig) -> Bool {
    guard let shown = log.dates.last else { return false }
    return shown <= rig.wall && rig.wall - shown < 1 + DriftRig.step
}

/// **KF-AT 1.** The wall clock jumps an hour ahead of the link (a sleep): the shown date follows it at the next
/// tick and the window redraws once a second, not every frame. **Mutations:** delete the re-anchor in
/// `reanchorIfDrifted(at:)`; `maximumDrift = .infinity` (the date stays an hour old and every tick draws: 300).
@MainActor @Test func aPeriodicTimelineFollowsTheWallClockAfterAForwardJumpAndDoesNotRedrawEveryFrame() throws {
    let log = TLLog()
    let rig = try periodicRig(log)
    rig.run(90)
    #expect(followsTheWallClock(log, rig))
    rig.wall += 3600
    rig.run(1)
    #expect(followsTheWallClock(log, rig), "shown \(log.dates.last ?? 0), wall \(rig.wall)")
    let drawn = rig.run(300)
    #expect((4...6).contains(drawn), "five seconds, about one frame a second: \(drawn)")
    #expect(followsTheWallClock(log, rig), "shown \(log.dates.last ?? 0), wall \(rig.wall)")
}

/// **KF-AT 2.** The wall clock is set an hour back: the shown date goes back with it (the cursor ahead of the clock
/// is dropped, its iterator cannot rewind) and the window redraws once a second. **Mutations:** as 1; keep the
/// cursors on a re-anchor (the shown date stays an hour ahead and nothing redraws).
@MainActor @Test func aPeriodicTimelineFollowsTheWallClockSetBack() throws {
    let log = TLLog()
    let rig = try periodicRig(log)
    rig.run(90)
    rig.wall -= 3600
    rig.run(1)
    #expect(followsTheWallClock(log, rig), "shown \(log.dates.last ?? 0), wall \(rig.wall)")
    let drawn = rig.run(300)
    #expect((4...6).contains(drawn), "five seconds, about one frame a second: \(drawn)")
    #expect(followsTheWallClock(log, rig), "shown \(log.dates.last ?? 0), wall \(rig.wall)")
}

/// **KF-AT 3.** A stepped `.animation` timeline counts from its first appearance, so set back an hour it must start
/// over, not hold its start for an hour. **Mutation:** keep the cursors on a re-anchor.
@MainActor @Test func aSteppedAnimationTimelineStartsOverWhenTheClockIsSetBack() throws {
    let log = TLLog()
    let rig = try DriftRig {
        HStack { TimelineView(.animation(minimumInterval: 0.1)) { tlLeaf($0, log) } }
    }
    rig.run(30)
    rig.wall -= 3600
    rig.run(30)
    let shown = try #require(log.dates.last)
    #expect(shown <= rig.wall && rig.wall - shown < 0.2, "shown \(shown), wall \(rig.wall)")
}

/// **KF-AT 4.** A wake already scheduled for a far date was timed on the old clock: a jump cancels it and schedules
/// it again. **Mutations:** as 1; keep the pending wake on a re-anchor (no cancel, one schedule).
@MainActor @Test func aJumpReschedulesAPendingWake() throws {
    let log = TLLog()
    let rig = try DriftRig {
        HStack {
            TimelineView(.explicit([Date(timeIntervalSinceReferenceDate: 800_100_000)])) { tlLeaf($0, log) }
        }
    }
    rig.run(5)
    #expect(rig.schedules == 1 && rig.cancels == 0)
    rig.wall += 3600
    let drawn = rig.run(1)
    #expect(drawn == 1, "the jump asks for one frame: \(drawn)")
    #expect(rig.cancels == 1 && rig.schedules == 2, "\(rig.cancels) cancels, \(rig.schedules) schedules")
    #expect(rig.wake?.date == 800_100_000)
    #expect(rig.run(30) == 0, "nothing more to draw")
}

/// **KF-AT 5.** 0.3 s of jitter between the wall clock and the link is inside the threshold: the offset is kept and
/// dates differ exactly by tick differences. **Mutation:** `maximumDrift = 0` (every tick re-anchors).
@MainActor @Test func jitterUnderTheThresholdKeepsTheOffsetAndTickDifferences() throws {
    let log = TLLog()
    let rig = try DriftRig { HStack { TimelineView(.animation) { tlLeaf($0, log) } } }
    rig.run(2)
    let offset = try #require(rig.store.clockOffset)
    let base = rig.wall
    var expected: [Double] = []
    let start = log.dates.count
    for index in 0..<12 {
        rig.wall = base + Double(index) * DriftRig.step + (index.isMultiple(of: 2) ? 0.3 : -0.3)
        rig.tick()
        expected.append(Date(timeIntervalSinceReferenceDate: rig.timestamp + offset).timeIntervalSinceReferenceDate)
    }
    #expect(rig.store.clockOffset == offset, "no re-anchor")
    #expect(Array(log.dates.dropFirst(start)) == expected)
}

/// **KF-AT 6.** A test's offset and the harness's simulated clock are never taken again, whatever the wall clock
/// says. **Mutation:** delete `!isPinned` from the guard of `reanchorIfDrifted(at:)`.
@MainActor @Test func aSetOffsetAndASimulatedClockAreNeverReanchored() throws {
    let anchor = 700_000_000.0
    for simulated in [false, true] {
        let log = TLLog()
        let rig = try DriftRig { HStack { TimelineView(.animation) { tlLeaf($0, log) } } }
        if simulated {
            rig.store.useSimulatedClock(anchor: Date(timeIntervalSinceReferenceDate: anchor))
        } else {
            rig.store.clockOffset = anchor
        }
        for jump in [0.0, 3600, -7200] {
            rig.wall += jump
            rig.tick()
            #expect(rig.store.clockOffset == anchor, "simulated \(simulated), jump \(jump)")
            #expect(log.dates.last == rig.timestamp + anchor, "simulated \(simulated), jump \(jump)")
        }
    }
}

/// **KF-AT 7.** A deadline (a caret's toggle, `CV-AC`) noted after a jump wakes half a second out, not at once.
/// **Mutations:** as 1.
@MainActor @Test func aDeadlineAfterAJumpWakesAHalfSecondOut() throws {
    let store = TimelineStore()
    let table = StateTable()
    var wall = 800_000_000.0
    var wake: Double?
    store.wallClock = { Date(timeIntervalSinceReferenceDate: wall) }
    store.scheduler = { date, _ in
        wake = date.timeIntervalSinceReferenceDate
        return {}
    }
    let owner = GlobalElementID.child(of: nil, at: 0, name: nil)
    func frame(at timestamp: Double) {
        store.reanchorIfDrifted(at: timestamp)
        store.noteDeadline(atTimestamp: timestamp + 0.5, frameTimestamp: timestamp, owner: owner, stateTable: table)
        store.endFrame()
    }
    frame(at: 100)
    var due = try #require(wake) - wall
    #expect(abs(due - 0.5) < 1e-6, "due in \(due)")
    wall += 3601
    frame(at: 101)
    due = try #require(wake) - wall
    #expect(abs(due - 0.5) < 1e-6, "due in \(due)")
}

// MARK: - Cost

#if canImport(Darwin)
private struct DriftCounts: CustomStringConvertible {
    var requests: Int
    var allocations: Int
    var wallReads: Int
    var description: String { "requests \(requests), allocations \(allocations), wall reads \(wallReads)" }
}

/// The cheapest of several drawn ticks of a warmed rig: a frame's count wanders by the odd array growth.
@MainActor private func steadyFrame(_ rig: DriftRig) throws -> DriftCounts {
    for _ in 0..<5 { rig.window.setNeedsRedraw(); rig.tick() }
    var best: DriftCounts?
    for _ in 0..<24 {
        let reads = rig.wallReads, requests = rig.requests
        rig.window.setNeedsRedraw()
        var counted: Int?
        counted = countAllocations { rig.tick() }
        let sample = DriftCounts(requests: rig.requests - requests, allocations: try #require(counted),
                                 wallReads: rig.wallReads - reads)
        if best.map({ sample.allocations < $0.allocations }) ?? true { best = sample }
    }
    return try #require(best)
}

/// **KF-AT 8.** A window with no timeline never takes an offset, so it never reads the wall clock on a tick, and
/// costs what it does with the clock moved an hour: one window, measured before and after. **Mutation:** anchor the
/// offset in `reanchorIfDrifted(at:)` when there is none (the wall clock is read).
@MainActor @Test func aWindowWithNoTimelineCostsWhatItDid() throws {
    let rig = try DriftRig { HStack { Rectangle().frame(width: Pixels(10), height: Pixels(9)) } }
    let steady = try steadyFrame(rig)
    rig.wall += 3600
    let jumped = try steadyFrame(rig)
    #expect(steady.wallReads == 0 && jumped.wallReads == 0, "\(steady) / \(jumped)")
    #expect(jumped.requests == steady.requests, "\(jumped) against \(steady)")
    #expect(jumped.allocations == steady.allocations, "\(jumped) against \(steady)")
}

/// **KF-AT 9.** A periodic timeline's steady frame with the drift check running costs what it does with the check
/// off (a set offset is pinned), in the same window: one read of the clock, no allocation, no element request.
/// **Mutation:** allocate in the check (an array of `now` kept alive).
@MainActor @Test func aPeriodicTimelinesSteadyFrameCostsNothingForTheCheck() throws {
    let rig = try periodicRig(TLLog())
    let checked = try steadyFrame(rig)
    let offset = rig.store.clockOffset
    rig.store.clockOffset = offset
    let pinned = try steadyFrame(rig)
    #expect(checked.wallReads == 1 && pinned.wallReads == 0, "\(checked) / \(pinned)")
    #expect(checked.requests == pinned.requests, "\(checked) against \(pinned)")
    #expect(checked.allocations == pinned.allocations, "\(checked) against \(pinned)")
}
#endif
