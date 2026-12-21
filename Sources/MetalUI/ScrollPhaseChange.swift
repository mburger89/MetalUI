import MetalUICore
import MetalUIPlatform

// `onScrollPhaseChange` (record 460, ruling `SP-R`; probe `docs/probes/swiftui-scroll-phase.swift`, arms `P1`..`P10`).
//
// **Reading.** A scroller that carries the modifier reports which phase it is in, once per change, never with `old == new`
// (SwiftUI's one such call, at appearance, is not made: `P1`). A wheel notch, a trackpad gesture, a thumb drag, a track press and a
// field's Page Up or Page Down are the user's: `.interacting` (`P1`, `P2`, `P4`, `P5`); an animated `scrollTo` or binding write is
// `.animating` (`P7`); a non-animated one reports nothing (`P6`). **Nothing is read or written per frame for a scroller without the
// modifier**: the registry exists only once one has been prepainted, and input looks in it with one optional check.
//
// **Where it lives.** Out of line: `ScrollPhaseRegistry`, hosted by the window's `StateTable` and created by the first
// prepaint of a scroller that carries the modifier, never a field of `ScrollState`, `Frame` or `Hitbox`. Input (wheel, keys, the thumb)
// moves a scroller's phase at input time and the transition is delivered when the input's handler ends; a glide is read from the
// scroller's state at prepaint (`animating` while it runs) and delivered after the frame; a delayed return to idle (a notch waits
// about 100 ms, `P1`) is a deadline the display link's tick reaches, exactly while one is pending: the link keeps ticking and the tick draws
// NO frame for the wait (`drawFrameIfNeeded` returns early; an action that wrote state marks the window dirty and the next tick draws).

/// SwiftUI's `ScrollPhase`: what a scroll view is doing, as ``View/onScrollPhaseChange(_:)`` reports it (`SP-R`).
public enum ScrollPhase: Hashable, Sendable, CustomDebugStringConvertible {
    /// Nothing is scrolling it.
    case idle
    /// The user is touching the scroller without scrolling it yet. **MetalUI never reports this** (`SP-R`, divergence 254).
    case tracking
    /// The user is scrolling it: a wheel, a trackpad gesture, a thumb drag, a track press or a page key.
    case interacting
    /// It coasts after the user lifted off a trackpad (the system's momentum).
    case decelerating
    /// An animated `scrollTo`, or a write to a `scrollPosition(id:)` binding under `withAnimation`, moves it.
    case animating

    /// Whether the scroller is in motion in any phase: everything but ``idle``.
    public var isScrolling: Bool { self != .idle }

    /// The case's name.
    public var debugDescription: String {
        switch self {
        case .idle: return "idle"
        case .tracking: return "tracking"
        case .interacting: return "interacting"
        case .decelerating: return "decelerating"
        case .animating: return "animating"
        }
    }
}

/// The action of an `onScrollPhaseChange`, stored as the closure itself: a modifier whose closure captures nothing allocates nothing.
typealias ScrollPhaseAction = @MainActor (ScrollPhase, ScrollPhase) -> Void

/// What the window remembers of each scroller that reports its phase (`SP-R`).
@MainActor
final class ScrollPhaseRegistry {
    /// How long after a notch, or the last of a burst, the scroller stays `interacting` (probe `P1`: 103 ms and 102 ms).
    static let notchSpan = 0.1
    /// How long after a gesture's `ended` the scroller waits for the system's momentum before it is idle (`SP-R`; probe `P3` could
    /// not post momentum): AppKit's first momentum event follows the end within a frame.
    static let momentumGrace = 0.05
    /// A momentum event that is not followed by another within this long ends the coast (a lost `ended`).
    static let momentumSpan = 0.5

    struct Entry {
        var action: ScrollPhaseAction
        var phase = ScrollPhase.idle
        /// The last frame (`generation`) that prepainted the scroller.
        var seen = 0
        /// When the scroller returns to idle by itself, on the clock of the events and of the display link.
        var deadline: Double?
        /// A thumb drag or a track press holds the scroller until its release.
        var thumb = false
    }

    struct Transition {
        let scroller: GlobalElementID
        let old: ScrollPhase
        let new: ScrollPhase
        let action: ScrollPhaseAction
    }

    /// Bounded: a scroller that is not prepainted for a long while is forgotten past 64 of them.
    private(set) var entries: [GlobalElementID: Entry] = [:]
    private(set) var pending: [Transition] = []
    private var spare: [Transition] = []
    /// The scroller a wheel notch, a gesture or its momentum last moved: another scroller taking an event of the gesture ends it here.
    private var owner: GlobalElementID?
    private var deadlines = 0
    private var generation = 1
    /// Counts for the tests: transitions delivered, ever.
    private(set) var delivered = 0

    var hasPending: Bool { !pending.isEmpty }
    /// Whether some scroller returns to idle on a clock: the display link ticks for it.
    var hasDeadline: Bool { deadlines > 0 }

    private func store(_ id: GlobalElementID, _ entry: Entry) {
        let had = entries[id]?.deadline != nil
        if had != (entry.deadline != nil) { deadlines += entry.deadline != nil ? 1 : -1 }
        entries[id] = entry
    }

    private func move(_ id: GlobalElementID, _ entry: inout Entry, to phase: ScrollPhase) {
        guard entry.phase != phase else { return }
        pending.append(Transition(scroller: id, old: entry.phase, new: phase, action: entry.action))
        entry.phase = phase
    }

    /// The scroller's prepaint half (`SP-R`): hands the window the action and whether the scroller's state holds a glide, which is
    /// what `animating` is. Allocates nothing in a steady frame; a scroller without the modifier never calls it.
    static func finishPrepaint(_ id: GlobalElementID, action: @escaping ScrollPhaseAction, pass: PrepaintPass) {
        // The scroller's own state, which `resolvedOffsets` has just read (it is in the frame's read set): peeked, not read again.
        let state = pass.frame.stateTable.stored(id, as: ScrollState.self)
        pass.frame.stateTable.phaseRegistry().register(id, action: action,
                                                               gliding: state.map { $0.glide != nil || $0.cross.glide != nil } ?? false)
    }

    /// Prepaint's report (`SP-R`): a scroller with a glide running is `animating`, one whose glide ended is idle again. A user phase
    /// is not touched: input ended the glide, or a press holds the scroller.
    func register(_ id: GlobalElementID, action: @escaping ScrollPhaseAction, gliding: Bool) {
        var entry = entries[id] ?? Entry(action: action)
        entry.action = action
        if gliding, entry.phase == .idle { move(id, &entry, to: .animating) }
        else if !gliding, entry.phase == .animating { move(id, &entry, to: .idle) }
        entry.seen = generation
        store(id, entry)
    }

    /// After a frame: forgets the scrollers a long run of frames never prepainted again.
    func finishFrame() {
        if entries.count > 64 {
            for (id, entry) in entries where entry.seen < generation {
                if entry.deadline != nil { deadlines -= 1 }
                entries[id] = nil
            }
        }
        generation += 1
    }

    // MARK: Input

    /// The scroller `id` took a wheel or trackpad event (`SP-R`, probe `P1`..`P3`) at `time`.
    func wheel(_ id: GlobalElementID, phase: InputPhase, momentum: InputPhase, moves: Bool, at time: Double) {
        guard var entry = entries[id], !entry.thumb else { return }
        if let previous = owner, previous != id { endWheel(of: previous) }
        owner = id
        switch (phase, momentum) {
        case (.none, .none):   // a notch (and a page key): interacting until it has been quiet for a moment
            guard moves else { return }   // a phaseless zero event only lights the thumb
            entry.deadline = time + Self.notchSpan
            move(id, &entry, to: .interacting)
        case (.began, _), (.changed, _):
            entry.deadline = nil
            move(id, &entry, to: .interacting)
        case (.ended, _):
            if entry.phase == .interacting { entry.deadline = time + Self.momentumGrace }   // momentum may follow
        case (.cancelled, _):
            entry.deadline = nil
            move(id, &entry, to: .idle)
        case (_, .began), (_, .changed):
            entry.deadline = time + Self.momentumSpan
            move(id, &entry, to: .decelerating)
        case (_, .ended), (_, .cancelled):
            entry.deadline = nil
            move(id, &entry, to: .idle)
        default:   // a `mayBegin`: the touch is not scrolling yet, and `.tracking` is never reported
            break
        }
        store(id, entry)
    }

    /// A wheel or gesture phase of `id` is over without its terminal event (another scroller took the gesture, the window left key).
    private func endWheel(of id: GlobalElementID) {
        guard var entry = entries[id], !entry.thumb, entry.phase == .interacting || entry.phase == .decelerating else { return }
        entry.deadline = nil
        move(id, &entry, to: .idle)
        store(id, entry)
    }

    /// A gesture whose terminal event was lost ends (`IF-H`).
    func endWheelGesture() {
        guard let id = owner else { return }
        owner = nil
        endWheel(of: id)
    }

    /// A press on the scroller's thumb or track (`SP-R`, probe `P4`, `P5`): interacting from the press, whatever moved before.
    func thumbBegan(_ id: GlobalElementID) {
        guard var entry = entries[id] else { return }
        entry.thumb = true
        entry.deadline = nil
        move(id, &entry, to: .interacting)
        store(id, entry)
    }

    /// The press ended: idle at the release (AppKit's animated page of a track click lingers 185 ms, `P5`; MetalUI's is instant).
    func thumbEnded(_ id: GlobalElementID) {
        guard var entry = entries[id], entry.thumb else { return }
        entry.thumb = false
        move(id, &entry, to: .idle)
        store(id, entry)
    }

    /// A finger took the scroller (`UK-E`): interacting until it lifts.
    func touchBegan(_ id: GlobalElementID) {
        guard var entry = entries[id] else { return }
        entry.deadline = nil
        move(id, &entry, to: .interacting)
        store(id, entry)
    }

    /// The finger lifted and the scroller coasts or springs back (`UK-E`).
    func touchDecelerating(_ id: GlobalElementID) {
        guard var entry = entries[id] else { return }
        entry.deadline = nil
        move(id, &entry, to: .decelerating)
        store(id, entry)
    }

    /// The touch scroll is over (`UK-E`).
    func touchEnded(_ id: GlobalElementID) {
        guard var entry = entries[id], !entry.thumb else { return }
        move(id, &entry, to: .idle)
        store(id, entry)
    }

    // MARK: The clock

    /// A tick at `time`: every scroller whose deadline has come is idle.
    func advance(to time: Double) {
        guard deadlines > 0 else { return }
        for (id, var entry) in entries {
            guard let deadline = entry.deadline, time >= deadline else { continue }
            entry.deadline = nil
            move(id, &entry, to: .idle)
            store(id, entry)
        }
    }

    /// Calls the actions of the transitions made since the last delivery, in order, each as an input handler of its scroller
    /// (`StateDispatch`) so a `@State` write lands on the occurrence that declared it.
    func deliver() {
        while !pending.isEmpty {
            var batch = spare   // empty, with the capacity the last batch had: the next `move` appends without allocating
            spare = []
            swap(&batch, &pending)
            for transition in batch {
                delivered += 1
                StateDispatch.dispatching(to: transition.scroller) { transition.action(transition.old, transition.new) }
            }
            batch.removeAll(keepingCapacity: true)
            spare = batch
        }
    }
}

extension StateTable {
    /// The window's scroll-phase registry, made by the first scroller that reports its phase (`SP-R`).
    @MainActor
    func phaseRegistry() -> ScrollPhaseRegistry {
        if let scrollPhases { return scrollPhases }
        let made = ScrollPhaseRegistry()
        scrollPhases = made
        return made
    }
}

extension Window {
    /// Delivers the phase changes input, a tick or a frame made, outside every phase (`SP-R`). One optional check when no scroller reports.
    func deliverScrollPhases() {
        guard let phases = stateTable.scrollPhases, phases.hasPending else { return }
        phases.deliver()
    }

    /// The display link's turn (`SP-R`): scrollers whose wait has run out are idle. Does nothing without a deadline.
    func advanceScrollPhases(to time: Double) {
        guard let phases = stateTable.scrollPhases, phases.hasDeadline || phases.hasPending else { return }
        phases.advance(to: time)
        phases.deliver()
    }

    /// After a frame's build: the registry forgets what no frame prepaints, and the animating transitions it saw are delivered.
    func finishScrollPhases() {
        guard let phases = stateTable.scrollPhases else { return }
        phases.finishFrame()
        deliverScrollPhases()
    }
}

extension ScrollView {
    /// SwiftUI's `onScrollPhaseChange(_:)`: calls `action` with the phase the scroll view was in and the one it is in now, each time
    /// it changes (`SP-R`).
    ///
    /// - A wheel notch, a trackpad gesture, a drag of the scroller's thumb, a press on its track and Page Up or Page Down in a focused
    ///   text field report ``ScrollPhase/interacting``, and a coast after the fingers lift ``ScrollPhase/decelerating``; an animated
    ///   `scrollTo` or a `scrollPosition(id:)` write under `withAnimation` reports ``ScrollPhase/animating``; a non-animated
    ///   one reports nothing. A user's input during an animated scroll ends it and reports `interacting`.
    /// - It returns to ``ScrollPhase/idle`` when the input ends: at a trackpad gesture's end (a moment later when momentum follows),
    ///   at a thumb or track release, and about a tenth of a second after the last notch.
    /// - The action is never called with the same phase twice in a row, and not when the scroll view appears. It runs on the main
    ///   actor, after the input that caused it or the frame that showed it, never during layout or paint.
    /// - Only the scroll view it is written on reports: an enclosing or nested one is not told.
    public func onScrollPhaseChange(_ action: @escaping @MainActor (ScrollPhase, ScrollPhase) -> Void) -> Self {
        var copy = self
        copy.phaseAction = action
        return copy
    }
}

extension ProposalScrollView {
    /// ``ScrollView/onScrollPhaseChange(_:)`` for a scroller over proposal content.
    public func onScrollPhaseChange(_ action: @escaping @MainActor (ScrollPhase, ScrollPhase) -> Void) -> Self {
        var copy = self
        copy.phaseAction = action
        return copy
    }
}
