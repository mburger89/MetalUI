import Foundation
import MetalUICore

// MARK: - The window's timeline bookkeeping (rulings `KF-K` items 2–4, `KF-V` item 3, `KF-Y`)

/// Per-window `TimelineView` state, held by the window's `AnimationStore` — so
/// a `Window`'s frames share one and a headless `renderFrame` or a test-built
/// `Frame` gets a fresh one (`LC-D`'s reason).
///
/// Per timeline position (`$timeline<depth>` under the view's position, plus
/// `#<n>` when the key is touched again in one build, `KF-V` item 3): the date
/// it first appeared, and — a schedule other than `.animation` — an iterator
/// over `entries(from:)`, the entry shown and the next one. **Every position a
/// build does not touch is dropped at the end of that build** (`AN-AB`'s rule),
/// so a timeline that returns starts over. Nothing here is a `StateTable`
/// entry, a `$`-slot or a reserved name.
///
/// **One wake** (`KF-K` item 3): after each build the earliest next entry
/// across the window's scheduled timelines is handed to `scheduler`, which
/// fires the window's `@State` write path (`StateTable.onWrite`) from outside
/// every phase; a newer earliest entry replaces the pending wake, an equal one
/// keeps it, and a build with no scheduled timeline cancels it. `.animation`
/// takes no wake: it keeps the display link running through
/// `Frame.noteActiveAnimation()`.
@MainActor
final class TimelineStore {
    /// Schedules `fire` at `date` (this store's clock) and answers how to
    /// cancel it. Tests install a recorder (they never sleep).
    typealias Scheduler = (_ date: Date, _ fire: @escaping @MainActor () -> Void) -> (() -> Void)

    /// Seconds added to a display-link timestamp to make a date (`KF-K` item
    /// 4): successive dates differ exactly by tick differences. `nil` until
    /// taken — at the first NONZERO timestamp, as `now − timestamp`
    /// (`KF-Y` item 1: a window's first frame, drawn before its first tick,
    /// carries timestamp 0, which is not on the link's timebase); until then a
    /// date is the wall clock. Taken again when the wall clock has left it
    /// behind (``reanchorIfDrifted(at:)``, `KF-AT`). Setting it pins it: a
    /// test's offset (0: a date's `timeIntervalSinceReferenceDate` is the
    /// timestamp) or a simulated clock's is never taken again.
    var clockOffset: TimeInterval? {
        get { offset }
        set {
            offset = newValue
            isPinned = newValue != nil
        }
    }
    private var offset: TimeInterval?
    private var isPinned = false

    /// The wall clock (`KF-AT`); tests shift it against their timestamps.
    package var wallClock: () -> Date = Date.init

    /// How far a date may drift from the wall clock before the offset is taken
    /// again (`KF-AT`): more than frame jitter, far less than a sleep.
    static let maximumDrift: TimeInterval = 0.5

    /// Whether ``useSimulatedClock(anchor:)`` put this store on the harness's clock (`DX-A`); the window's
    /// surface deadlines (`TRM-R`) follow it.
    private(set) var isSimulated = false

    /// The one wake's scheduler; by default a main-actor `Task` that sleeps
    /// until the date and fires.
    var scheduler: Scheduler = TimelineStore.taskScheduler

    private struct Cursor {
        let scheduleType: ObjectIdentifier
        let start: Date
        var iterator: AnyIterator<Date>?
        var shown: Date
        var next: Date?
    }

    private var cursors: [GlobalElementID: Cursor] = [:]
    private var touched: Set<GlobalElementID> = []
    /// Timelines noted this build per base key — the occurrence ordinal.
    private var occurrences: [GlobalElementID: Int] = [:]
    /// The window's state table, whose `onWrite` a wake fires — the last one
    /// a build handed in; weak, as the table's owner holds this store.
    private weak var stateTable: StateTable?
    private var pendingWake: (date: Date, cancel: () -> Void)?
    /// Frames a non-timeline owner asked for this build (`noteDeadline`), joined with the timelines' entries in the one wake.
    private var deadlines: [GlobalElementID: Date] = [:]

    /// How many timelines enclose the one being laid out — the depth in its
    /// key (`LC-C` item 2's reason).
    private(set) var depth = 0

    /// The most entries one build advances a cursor by: a schedule whose
    /// entries never pass now (equal past dates, forever) cannot hang a build.
    static let maximumAdvance = 10_000

    init() {}

    /// The one wake a simulated clock holds, until ``fireDueSimulatedWake(atTimestamp:)`` finds it due (`DX-A`).
    private var simulatedWake: (date: Date, fire: @MainActor () -> Void)?

    /// Puts this store on a simulated clock (`DX-A`, the test harness): a date is `anchor` plus the frame
    /// timestamp, and the wake is held here instead of sleeping on the wall clock, to be fired by
    /// ``fireDueSimulatedWake(atTimestamp:)``. Cursors made before are forgotten (`RK-AE`).
    func useSimulatedClock(anchor: Date) {
        scheduler = { [weak self] date, fire in
            self?.simulatedWake = (date, fire)
            return { [weak self] in self?.simulatedWake = nil }
        }
        clockOffset = anchor.timeIntervalSinceReferenceDate
        isSimulated = true
        resetCursors()
        simulatedWake = nil
    }

    /// The store left the simulated clock (`testingAnchorTimelineOnWallClock()`).
    func markOffSimulatedClock() { isSimulated = false }

    /// Fires the held simulated wake if its date is not after `timestamp`'s date: the window's `@State`
    /// write path, from outside every phase. Answers whether it fired.
    @discardableResult
    func fireDueSimulatedWake(atTimestamp timestamp: Double) -> Bool {
        if let wake = simulatedWake { print("COPYDBG tick t=\(timestamp) wake=\(wake.date.timeIntervalSinceReferenceDate) now=\(date(at: timestamp).timeIntervalSinceReferenceDate)") }
        guard let wake = simulatedWake, wake.date <= date(at: timestamp) else { return false }
        simulatedWake = nil
        wake.fire()
        return true
    }

    /// The date the pending wake fires at, or `nil` — test observability.
    var scheduledWake: Date? { pendingWake?.date }

    /// The wake date a recording scheduler last saw (`testingAnchorTimelineOnWallClock()`).
    var recordedWake: Date?

    /// Timeline positions the last completed build kept — test observability.
    var count: Int { cursors.count }

    /// `timestamp` as a date (`KF-K` item 4, `KF-Y` item 1).
    func date(at timestamp: Double) -> Date {
        if let offset { return Date(timeIntervalSinceReferenceDate: timestamp + offset) }
        let now = wallClock()
        guard timestamp != 0 else { return now }
        offset = now.timeIntervalSinceReferenceDate - timestamp
        return now
    }

    /// Set while a display-link tick's frame is drawn (`KF-AU`): only then is the frame's timestamp now.
    var drawsFromTick = false

    /// The date of the frame carrying `timestamp` (`KF-AU`). A frame drawn outside a tick (an input's, `FP-M`)
    /// carries the last tick's timestamp, however old, so it is dated by the wall clock, never before that
    /// tick's date (a tick's timestamp is when its frame is to be shown), and takes no offset from it. A pinned
    /// offset (a test, the simulated clock) dates every frame from its timestamp.
    private func frameDate(at timestamp: Double) -> Date {
        if drawsFromTick || isPinned { return date(at: timestamp) }
        let now = wallClock()
        guard let offset else { return now }
        return max(now, Date(timeIntervalSinceReferenceDate: timestamp + offset))
    }

    /// A display-link tick, before the frame it may draw (`KF-AT`): a link's
    /// clock stands still while the machine sleeps and does not follow a change
    /// of the wall clock, so a date more than ``maximumDrift`` from the wall
    /// clock takes the offset again. Only a tick is checked: a frame drawn for
    /// an input event carries the last tick's timestamp, however old (its dates are the wall clock's, `KF-AU`).
    ///
    /// On a re-anchor a cursor whose shown date is now ahead of the clock is
    /// dropped (its iterator cannot rewind; the next build asks the schedule
    /// again), the pending wake is cancelled (its delay was measured on the old
    /// clock) and one frame is asked for, which schedules the next wake. A
    /// forward jump keeps the cursors: they advance to the last entry not after
    /// now.
    func reanchorIfDrifted(at timestamp: Double) {
        guard let offset, !isPinned, timestamp != 0 else { return }
        let now = wallClock()
        guard abs(now.timeIntervalSinceReferenceDate - timestamp - offset) > Self.maximumDrift else { return }
        self.offset = now.timeIntervalSinceReferenceDate - timestamp
        guard !cursors.isEmpty || pendingWake != nil else { return }
        // An `.animation` cursor has no iterator; its `shown` is its start.
        cursors = cursors.filter { $0.value.shown <= now }
        pendingWake?.cancel()
        pendingWake = nil
        requestFrame()
    }

    /// The window's `@State` write path, named for the trace (`FP-S`).
    private func requestFrame() {
        stateTable?.writer = DirtyOwner(named: "TimelineSchedule")
        stateTable?.onWrite?()
        stateTable?.writer = nil
    }

    /// The context for the timeline at `owner` this build, and whether it is
    /// live (`.animation`, not paused: the caller notes an active animation).
    ///
    /// - `.animation` (`KF-K` item 2): the frame's date (`KF-AU`); paused, the date it
    ///   first appeared; with `minimumInterval`, stepped in whole intervals
    ///   from the first appearance.
    /// - every other schedule (`KF-K` item 3): the last entry not after now —
    ///   the first appearance until the first entry arrives. A schedule of
    ///   another type at a known position starts over.
    func context<S: TimelineSchedule>(owner: GlobalElementID, schedule: S, timestamp: Double,
                                      stateTable: StateTable) -> (context: TimelineViewDefaultContext, live: Bool) {
        self.stateTable = stateTable
        let base = GlobalElementID.child(of: owner, at: 0, name: ElementID("$timeline\(depth)"))
        let occurrence = occurrences[base, default: 0]
        occurrences[base] = occurrence + 1
        let key = occurrence == 0
            ? base
            : GlobalElementID.child(of: owner, at: 0, name: ElementID("$timeline\(depth)#\(occurrence)"))
        touched.insert(key)

        let now = frameDate(at: timestamp)
        let type = ObjectIdentifier(S.self)
        if let animation = schedule as? AnimationTimelineSchedule {
            let start: Date
            if let cursor = cursors[key], cursor.scheduleType == type {
                start = cursor.start
            } else {
                start = now
                cursors[key] = Cursor(scheduleType: type, start: now, iterator: nil, shown: now, next: nil)
            }
            if animation.paused { return (TimelineViewDefaultContext(date: start, cadence: .live), false) }
            guard let interval = animation.minimumInterval, interval > 0, interval.isFinite else {
                return (TimelineViewDefaultContext(date: now, cadence: .live), true)
            }
            let steps = (now.timeIntervalSince(start) / interval).rounded(.down)
            return (TimelineViewDefaultContext(date: start.addingTimeInterval(max(0, steps) * interval),
                                               cadence: .live), true)
        }

        var cursor: Cursor
        if let known = cursors[key], known.scheduleType == type {
            cursor = known
        } else {
            let iterator = AnyIterator(schedule.entries(from: now, mode: .normal).makeIterator())
            cursor = Cursor(scheduleType: type, start: now, iterator: iterator, shown: now, next: iterator.next())
        }
        var advanced = 0
        while let next = cursor.next, next <= now, advanced < Self.maximumAdvance {
            cursor.shown = next
            cursor.next = cursor.iterator?.next()
            advanced += 1
        }
        cursors[key] = cursor
        return (TimelineViewDefaultContext(date: cursor.shown, cadence: .live), false)
    }

    /// Runs `body` one timeline deeper.
    func withScope<R>(_ body: () -> R) -> R {
        depth += 1
        defer { depth -= 1 }
        return body()
    }

    /// Forgets every cursor and the pending wake, so the next build anchors them on the clock now in force
    /// (`RK-AE`): a cursor made before `clockOffset` was set holds a wall-clock date.
    func resetCursors() {
        cursors.removeAll()
        pendingWake?.cancel()
        pendingWake = nil
    }

    /// Forgets the build in progress (`RK-M`): the occurrence counts a redo would count twice.
    func rollbackBuild() {
        occurrences.removeAll(keepingCapacity: true)
    }

    /// Positions the build in progress reached (`RK-F`): a graft window that moves it cannot be replayed.
    var buildActivity: Int { occurrences.count &+ touched.count }

    /// Closes a build (`AnimationStore.endFrame()`): drops every position it
    /// did not touch, then schedules, keeps or cancels the one wake.
    func endFrame() {
        defer {
            touched.removeAll(keepingCapacity: true)
            occurrences.removeAll(keepingCapacity: true)
            deadlines.removeAll(keepingCapacity: true)
        }
        if touched.count != cursors.count {
            cursors = cursors.filter { touched.contains($0.key) }
        }
        let earliest = (cursors.values.compactMap(\.next) + deadlines.values).min()
        guard let earliest else {
            pendingWake?.cancel()
            pendingWake = nil
            return
        }
        guard pendingWake?.date != earliest else { return }
        pendingWake?.cancel()
        let cancel = scheduler(earliest) { [weak self] in
            guard let self else { return }
            self.pendingWake = nil
            self.requestFrame()
        }
        pendingWake = (earliest, cancel)
    }

    /// The default scheduler: a main-actor `Task` that sleeps until `date`
    /// (the store's clock, which tracks the wall clock) and fires unless
    /// cancelled.
    nonisolated static func taskScheduler(_ date: Date, _ fire: @escaping @MainActor () -> Void) -> (() -> Void) {
        let task = Task { @MainActor in
            let delay = date.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            fire()
        }
        return { task.cancel() }
    }
}

extension TimelineStore {
    /// Asks for one frame at `timestamp` (the display link's clock) without a timeline and without
    /// `noteActiveAnimation`: the one wake is set to the earliest of this build's deadlines and the timelines'
    /// next entries (`CV-AC`, a code view's caret toggling twice a second). A deadline lives for the build that
    /// noted it; the frame it wakes notes the next.
    ///
    /// `frameTimestamp` is the timestamp of the frame noting it: **the clock is anchored on that, never on the
    /// deadline** (`TW-A`). A deadline lies up to half a second ahead of the frame, so anchoring on it left every
    /// date that much early, the wake fired before its frame's clock reached the deadline, and each such frame
    /// asked for the next at once. Frame 0 carries timestamp 0, which anchors nothing (`KF-Y`): its deadline is
    /// then the real clock plus its distance from the frame.
    package func noteDeadline(atTimestamp timestamp: Double, frameTimestamp: Double, owner: GlobalElementID,
                              stateTable: StateTable) {
        self.stateTable = stateTable   // the table a wake writes through, as a timeline's build hands it in
        let frame = date(at: frameTimestamp)   // anchors the clock on the frame, when it has a timestamp
        let date = clockOffset == nil ? frame.addingTimeInterval(timestamp - frameTimestamp) : self.date(at: timestamp)
        if let known = deadlines[owner], known <= date { return }
        deadlines[owner] = date
    }
}
