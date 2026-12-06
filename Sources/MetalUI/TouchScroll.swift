import Foundation
import MetalUICore
import MetalUIPlatform

// Touch scrolling (ruling `UK-E`): the content follows the finger one to one, a release decelerates it with UIKit's
// model (`UK-G`'s `ScrollDeceleration`), and an end of the content gives (`rubberBand`) and springs back. The finger and the
// motion after it live in `TouchScrollSession`, held by the `OverscrollRegistry` the window's `StateTable` hosts (nil until the
// first touch scroll, so a desktop window holds nothing); the scroller's stored offset stays clamped, and the registry's
// overscroll is added when the offset is presented (`ScrollChrome.overscrolled`).

/// The numbers a touch scroll runs on (ruling `UK-E`).
enum TouchScrollConstants {
    /// The deceleration rate after a release, per millisecond (`IOS-S1`, measured: UIKit's `normal`).
    static let decelerationRate = 0.998
    /// How long the spring back to an edge takes, in seconds (the brief's 0.5 s; `UK-E`).
    static let springDuration = 0.5
    /// How far back the release velocity looks, in seconds.
    static let velocityWindow = 0.1
    /// The overscroll, in points, under which a spring back is at rest.
    static let settledBelow = 0.25
    /// How much of a glide's velocity at an edge becomes the overscroll's: the slope of `rubberBand` at 0 (its coefficient).
    static let edgeVelocityGain = 0.55
}

/// The finger's recent positions on one axis: the velocity of a release is read from the last `velocityWindow` seconds.
struct VelocityTracker {
    private var samples: [(time: Double, position: Double)] = []

    mutating func add(_ position: Double, at time: Double) {
        samples.append((time, position))
        let cutoff = time - TouchScrollConstants.velocityWindow
        if let first = samples.firstIndex(where: { $0.time >= cutoff }), first > 0 { samples.removeFirst(first) }
    }

    /// The finger's velocity at `time`, in points per second: 0 for a finger that has been still for the whole window.
    func velocity(at time: Double) -> Double {
        let cutoff = time - TouchScrollConstants.velocityWindow
        let recent = samples.filter { $0.time >= cutoff }
        guard let first = recent.first, let last = recent.last, last.time - first.time > 0.001 else { return 0 }
        return (last.position - first.position) / (last.time - first.time)
    }
}

/// The raw excess past an edge that `rubberBand` shows as `band` (the inverse, signed): a re-grab of a spring starts there.
func inverseRubberBand(_ band: Double, dimension: Double, coefficient: Double = 0.55) -> Double {
    guard band != 0, dimension > 0 else { return 0 }
    let ratio = min(abs(band) / dimension, 0.999)
    let excess = ratio / (1 - ratio) * dimension / coefficient
    return band < 0 ? -excess : excess
}

/// One scrolled axis of a touch scroll.
struct TouchScrollAxis {
    enum Phase {
        /// The finger is down and the content follows it.
        case dragging
        /// The finger lifted: the glide of `ScrollDeceleration` from `from` (an offset), begun at `start`.
        case decelerating(ScrollDeceleration, start: Double, from: Double)
        /// The overscroll returns to 0 along the spring, from `from` with `velocity`, begun at `start`.
        case springingBack(start: Double, from: Double, velocity: Double)
        /// A touch caught the spring mid-way: the content stays as drawn (the overscroll too) until the finger drags or lifts.
        case held
        /// Nothing more to do.
        case settled
    }

    /// The physical axis.
    let axis: ScrollAxis
    /// The horizontal slot of a two-axis scroller.
    let isCross: Bool
    /// `+1` where the offset grows with the finger's position (a right-to-left horizontal scroller), `-1` otherwise.
    let sign: Double
    /// The largest offset, and the viewport's extent along the axis.
    var limit: Double
    var viewport: Double
    /// The offset when the scroll began (a re-grab mid-spring starts from the presented position, so it may lie outside the
    /// range), and the finger's position then. An anchor adjustment shifts it (`shiftTouchScroll`).
    var startOffset: Double
    let startPosition: Double
    var tracker = VelocityTracker()
    var phase = Phase.dragging
    /// The raw offset the finger (or the glide) last asked for: where a release starts from.
    var lastRaw: Double

    init(axis: ScrollAxis, isCross: Bool, sign: Double, limit: Double, viewport: Double, startOffset: Double, startPosition: Double) {
        self.axis = axis; self.isCross = isCross; self.sign = sign; self.limit = limit; self.viewport = viewport
        self.startOffset = startOffset; self.startPosition = startPosition; self.lastRaw = startOffset
    }

    /// The raw offset the finger asks for at `position`: not clamped.
    func raw(at position: Double) -> Double { startOffset + sign * (position - startPosition) }
}

/// The touch that is scrolling one scroller, and what it does after the finger lifts (ruling `UK-E`).
@MainActor
final class TouchScrollSession {
    let scroller: GlobalElementID
    var axes: [TouchScrollAxis]
    /// The window's size when it began: a resize ends the session.
    let windowSize: Size<Pixels>
    /// Whether the finger has lifted.
    var released = false

    init(scroller: GlobalElementID, axes: [TouchScrollAxis], windowSize: Size<Pixels>) {
        self.scroller = scroller; self.axes = axes; self.windowSize = windowSize
    }

    /// Whether the display link must tick for it: something moves on its own.
    var needsTicks: Bool {
        axes.contains { axis in
            switch axis.phase {
            case .decelerating, .springingBack: return true
            case .dragging, .settled, .held: return false
            }
        }
    }

    /// Whether the session still has something to keep: it moves on its own, or a caught spring is held.
    var isLive: Bool {
        needsTicks || axes.contains { if case .held = $0.phase { return true } else { return false } }
    }
}

/// What the window remembers of touch scrolling (ruling `UK-E`), hosted by `StateTable` as `ScrollPhaseRegistry` is: the overscroll
/// each scroller is drawn with, and the session in progress. `nil` on the table until the first touch scroll.
@MainActor
final class OverscrollRegistry {
    /// How far past its edge each scroller is drawn, per axis, in offset space (negative before the start).
    var overscroll: [GlobalElementID: (x: Double, y: Double)] = [:]
    /// The one touch scroll under way or coasting.
    var active: TouchScrollSession?
}

extension StateTable {
    /// The window's overscroll registry, made by the first touch scroll.
    @MainActor
    func overscrollRegistry() -> OverscrollRegistry {
        if let overscroll { return overscroll }
        let made = OverscrollRegistry()
        overscroll = made
        return made
    }
}

extension StateTable {
    /// Another writer moves the scroller `id` (a wheel step, a `scrollTo`, a binding write, a key page, a thumb drag): a touch coast or
    /// spring of it ends and its overscroll is dropped (ruling `UK-E`), and the scroller is idle until the writer reports its own phase.
    /// One nil test when no touch has scrolled.
    ///
    /// `reportsPhase`: the writer reports its own phase straight after (a wheel, a key page, a thumb), so the scroller does not blip
    /// through idle. An anchor adjustment does not yield; it shifts the session (`shiftTouchScroll`).
    @MainActor
    func yieldTouchScroll(to id: GlobalElementID, reportsPhase: Bool = false) {
        guard let registry = overscroll, registry.active?.scroller == id else { return }
        registry.active = nil
        registry.overscroll[id] = nil
        if !reportsPhase { scrollPhases?.touchEnded(id) }
    }

    /// A lazy container moved the scroller's content under it by `delta` (an anchor adjustment, `VL-G`): the drag or coast goes on
    /// from the shifted position, so the finger keeps the same content.
    @MainActor
    func shiftTouchScroll(_ id: GlobalElementID, by delta: Double, cross: Bool) {
        guard let session = overscroll?.active, session.scroller == id else { return }
        for index in session.axes.indices where session.axes[index].isCross == cross {
            session.axes[index].startOffset += delta
            session.axes[index].lastRaw += delta
            if case .decelerating(let glide, let start, let from) = session.axes[index].phase {
                session.axes[index].phase = .decelerating(glide, start: start, from: from + delta)
            }
        }
    }
}

extension ScrollChrome {
    /// `offset` with the scroller's overscroll added (ruling `UK-E`), on the device-pixel grid; `offset` itself when the window has
    /// no registry or the scroller no overscroll, so a desktop frame does exactly what it did.
    @MainActor
    func overscrolled(_ offset: Double, id: GlobalElementID, in table: StateTable, scale: Float) -> Double {
        guard let entry = table.overscroll?.overscroll[id] else { return offset }
        let over = axis == .vertical ? entry.y : entry.x
        guard over != 0 else { return offset }
        return Self.snap(offset + over, scale: scale)
    }
}

extension GestureNode {
    /// The smallest `minimumDistance` of a `DragGesture` in this node, or `nil` when it holds none (ruling `UK-E`).
    var smallestDragMinimum: Float? {
        switch self {
        case .leaf(let leaf):
            if case .drag(let minimum, _, _) = leaf.kind { return minimum }
            return nil
        case .exclusive(let nodes), .simultaneous(let nodes):
            return nodes.compactMap(\.smallestDragMinimum).min()
        case .sequence(let first, let second):
            return [first.smallestDragMinimum, second.smallestDragMinimum].compactMap { $0 }.min()
        case .hooked(let node, _):
            return node.smallestDragMinimum
        }
    }
}

extension Window {
    // MARK: Taking the touch

    /// Whether a scroll takes the touch whose travel has just passed the slop (ruling `UK-E`), and if one does, begins it.
    ///
    /// The scroller is the innermost one in the touch target's chain that scrolls along the movement's dominant axis (a same-axis
    /// inner scroller at its edge keeps the touch and bounces: nothing chains outward). **A `DragGesture` wins when its
    /// `minimumDistance` is below the slop** (the smallest on the target's chain, whether or not the press was delivered yet);
    /// the default 10 equals the slop, so it loses to the scroll, as SwiftUI's does. A press on a slider's track is never a scroll.
    /// Starting one cancels the press, delivered or pending, and ends the long press's arming.
    func beginTouchScroll(_ session: TouchSession, at time: Double) -> Bool {
        guard let targetID = session.targetID, !session.blocksScroll else { return false }
        let landed = session.delivered(session.downPosition)
        let dx = session.position.x.value - session.downPosition.x.value
        let dy = session.position.y.value - session.downPosition.y.value
        let vertical = abs(dy) >= abs(dx)
        let want: Axis.Set = vertical ? .vertical : .horizontal
        var chosen: Hitbox?   // the innermost scroller on the axis whose content overflows it
        var fitting: Hitbox?   // else the innermost one whose content fits: it bounces (`IOS-S3`) and rests
        var cursor: GlobalElementID? = targetID
        while let id = cursor, chosen == nil {
            if let region = lastHitboxes.last(where: { $0.id == id && $0.scroll != nil && $0.layer == session.targetLayer
                                                        && $0.contains(landed) }),
               region.scroll == (vertical ? .vertical : .horizontal) || region.scrollAxes.contains(want) {
                if region.scrollTakes.contains(want) { chosen = region } else if fitting == nil { fitting = region }
            }
            cursor = id.parent
        }
        chosen = chosen ?? fitting
        guard let region = chosen, let primary = region.scroll else { return false }
        if let minimum = dragMinimum(onChainOf: targetID, layer: session.targetLayer, at: landed), minimum < TouchConstants.slop {
            return false   // a `DragGesture` that needs less than the slop wins; one that needs the slop or more loses to the scroll
        }
        let content = region.scrollContent
        let none = Size<Pixels>(width: Pixels(0), height: Pixels(0))
        guard content != none else { return false }   // a scroller with no known extent (a custom one) takes no touch
        let viewport = region.unclipped ?? region.bounds
        let state = stateTable.stored(region.id, as: ScrollState.self) ?? ScrollState()
        let axes: [(ScrollAxis, Bool)] = {
            var list: [(ScrollAxis, Bool)] = []
            if region.scrollAxes.contains(.vertical) && region.scrollAxes.contains(.horizontal) {
                list.append((.vertical, false))
                list.append((.horizontal, true))
            } else {
                list.append((primary, false))
            }
            return list
        }()
        let registry = stateTable.overscrollRegistry()
        // Another scroller's session (still coasting or springing) ends here: its overscroll is dropped and it reports idle. The same
        // scroller's is taken over from where it is drawn (`UK-E` item 12).
        if let old = registry.active, old.scroller != region.id { endTouchScroll(registry) }
        let held = registry.overscroll[region.id]
        var motions: [TouchScrollAxis] = []
        for (axis, isCross) in axes {
            let along: (Size<Pixels>) -> Double = { axis == .vertical ? Double($0.height.value) : Double($0.width.value) }
            let limit = max(0, along(content) - along(viewport.size))
            let stored = isCross ? ScrollChrome.currentCrossOffset(state, now: time) : ScrollChrome.currentOffset(state, now: time)
            let down = axis == .vertical ? Double(session.downPosition.y.value) : Double(session.downPosition.x.value)
            let sign = axis == .horizontal && region.scrollMirrored ? 1.0 : -1.0
            let over = (axis == .vertical ? held?.y : held?.x) ?? 0
            var motion = TouchScrollAxis(axis: axis, isCross: isCross, sign: sign, limit: limit, viewport: along(viewport.size),
                                         startOffset: min(max(stored, 0), limit), startPosition: down)
            if over != 0 {   // the content is drawn past an edge: start from the finger position that draws it there
                motion.startOffset += inverseRubberBand(over, dimension: motion.viewport)
                motion.lastRaw = motion.startOffset
            }
            motion.tracker.add(down, at: session.downTime)
            motions.append(motion)
        }
        guard !motions.isEmpty else { return false }
        cancelPress()
        session.longPressArmed = false
        session.state = .scrolling
        registry.active = TouchScrollSession(scroller: region.id, axes: motions, windowSize: platformWindow.contentSize)
        stateTable.scrollPhases?.touchBegan(region.id)
        deliverScrollPhases()
        moveTouchScroll(to: session.position, at: time)
        return true
    }

    /// The smallest `DragGesture` minimum among the gestures on the chain of `id` (hitboxes of that layer containing `point`).
    private func dragMinimum(onChainOf id: GlobalElementID, layer: Int, at point: Point<Pixels>) -> Float? {
        var smallest: Float?
        var cursor: GlobalElementID? = id
        while let current = cursor {
            for box in lastHitboxes where box.id == current && box.layer == layer && box.contains(point) {
                for attachment in box.handlers.gestures {
                    if let minimum = attachment.node.smallestDragMinimum { smallest = min(smallest ?? minimum, minimum) }
                }
            }
            cursor = current.parent
        }
        return smallest
    }

    // MARK: The finger

    /// The finger of a scroll is at `point` at `time`: every dragged axis follows it.
    func moveTouchScroll(to point: Point<Pixels>, at time: Double) {
        guard let registry = stateTable.overscroll, let session = registry.active else { return }
        guard refreshTouchScroll(registry, session) else { return }
        for index in session.axes.indices {
            guard case .dragging = session.axes[index].phase else { continue }
            let position = session.axes[index].axis == .vertical ? Double(point.y.value) : Double(point.x.value)
            session.axes[index].tracker.add(position, at: time)
            let raw = session.axes[index].raw(at: position)
            session.axes[index].lastRaw = raw
            writeTouchScroll(registry, session, session.axes[index], raw: raw, stamp: time)
        }
    }

    private func writeTouchScroll(_ registry: OverscrollRegistry, _ session: TouchScrollSession, _ motion: TouchScrollAxis,
                                  raw: Double, stamp: Double) {
        let clamped = min(max(raw, 0), motion.limit)
        let excess = raw - clamped
        setTouchScroll(registry, session.scroller, motion, offset: clamped,
                       overscroll: excess == 0 ? 0 : rubberBand(excess, dimension: motion.viewport), stamp: stamp)
    }

    /// The one writer: the stored offset (when `offset` is given), the overscroll, and the stamp that makes the scroller redo.
    private func setTouchScroll(_ registry: OverscrollRegistry, _ id: GlobalElementID, _ motion: TouchScrollAxis,
                                offset: Double?, overscroll: Double, stamp: Double) {
        stateTable.withState(id, initial: ScrollState()) {
            if motion.isCross {
                if let offset { $0.cross.offset = offset; $0.cross.residue = 0 }
                $0.cross.glide = nil
            } else {
                if let offset { $0.offset = offset; $0.residue = 0 }
                $0.glide = nil
            }
            $0.lastScrollTime = stamp
        }
        var entry = registry.overscroll[id] ?? (x: 0, y: 0)
        if motion.axis == .vertical { entry.y = overscroll } else { entry.x = overscroll }
        registry.overscroll[id] = entry.x == 0 && entry.y == 0 ? nil : entry
        setNeedsRedraw()
    }

    /// Re-reads the scroller's extents from the latest frame (content may have streamed in or the viewport changed). Ends the session
    /// and answers `false` when the window was resized or the scroller left the frame.
    private func refreshTouchScroll(_ registry: OverscrollRegistry, _ session: TouchScrollSession) -> Bool {
        guard platformWindow.contentSize == session.windowSize,
              let region = lastHitboxes.last(where: { $0.id == session.scroller && $0.scroll != nil }) else {
            endTouchScroll(registry)
            return false
        }
        let content = region.scrollContent, viewport = (region.unclipped ?? region.bounds).size
        for index in session.axes.indices {
            let vertical = session.axes[index].axis == .vertical
            let contentExtent = Double(vertical ? content.height.value : content.width.value)
            let viewportExtent = Double(vertical ? viewport.height.value : viewport.width.value)
            session.axes[index].limit = max(0, contentExtent - viewportExtent)
            session.axes[index].viewport = viewportExtent
        }
        return true
    }

    /// The touch session ends where it stands (the window went to the background): no overscroll is left drawn.
    func endTouchScrollSession() {
        if let registry = stateTable.overscroll, registry.active != nil { endTouchScroll(registry) }
    }

    // MARK: The release

    /// The finger lifted (`velocityScale` 1) or was taken by the system (0): each axis springs back if it is past an edge, else
    /// coasts at the finger's last velocity.
    func releaseTouchScroll(at time: Double, velocityScale: Double = 1) {
        guard let registry = stateTable.overscroll, let session = registry.active else { return }
        session.released = true
        for index in session.axes.indices {
            var axis = session.axes[index]
            guard case .dragging = axis.phase else { continue }
            let clamped = min(max(axis.lastRaw, 0), axis.limit)
            if axis.lastRaw != clamped {
                axis.phase = .springingBack(start: time, from: rubberBand(axis.lastRaw - clamped, dimension: axis.viewport), velocity: 0)
            } else {
                let velocity = axis.sign * axis.tracker.velocity(at: time) * velocityScale
                let glide = ScrollDeceleration(velocity: velocity, rate: TouchScrollConstants.decelerationRate)
                axis.phase = abs(velocity) < ScrollDeceleration.finishedBelow ? .settled
                    : .decelerating(glide, start: time, from: clamped)
            }
            session.axes[index] = axis
        }
        if session.needsTicks {
            stateTable.scrollPhases?.touchDecelerating(session.scroller)
            deliverScrollPhases()
            setNeedsRedraw()
        } else {
            endTouchScroll(registry)
        }
    }

    /// A new touch lands on a coasting scroller: the coast stops where it is (an overscroll goes on springing back). Only a touch
    /// whose target chain contains that scroller catches it; any other touch (a sidebar beside a coasting detail) leaves it going.
    /// Answers whether it caught one, so the touch is not also a tap on what is under it.
    func catchTouchScroll(target: Hitbox?) -> Bool {
        guard let registry = stateTable.overscroll, let session = registry.active, session.released, let target else { return false }
        var cursor: GlobalElementID? = target.id
        var onIt = false
        while let id = cursor { if id == session.scroller { onIt = true; break }; cursor = id.parent }
        guard onIt else { return false }
        var caught = false
        for index in session.axes.indices {
            switch session.axes[index].phase {
            case .decelerating: session.axes[index].phase = .settled; caught = true
            case .springingBack: session.axes[index].phase = .held; caught = true   // frozen as drawn
            default: break
            }
        }
        if !session.isLive { endTouchScroll(registry) }
        return caught
    }

    /// The session is over: no overscroll, nothing moving, and the scroller is idle.
    func endTouchScroll(_ registry: OverscrollRegistry) {
        guard let session = registry.active else { return }
        registry.active = nil
        if registry.overscroll.removeValue(forKey: session.scroller) != nil {
            stateTable.withState(session.scroller, initial: ScrollState()) { $0.lastScrollTime = lastTick }   // redo without it
            setNeedsRedraw()
        }
        stateTable.scrollPhases?.touchEnded(session.scroller)
        deliverScrollPhases()
    }

    // MARK: The clock

    /// The display link's turn (called beside `advanceScrollPhases`): a coast moves along its glide and turns into a spring at an
    /// edge, a spring returns to rest, and a resized window ends the session with the overscroll dropped.
    func advanceTouchScroll(to time: Double) {
        guard let registry = stateTable.overscroll, let session = registry.active, session.released else { return }
        guard refreshTouchScroll(registry, session) else { return }
        let spring = Animation.spring(duration: TouchScrollConstants.springDuration, bounce: 0)
        for index in session.axes.indices {
            var axis = session.axes[index]
            switch axis.phase {
            case .decelerating(let glide, let start, let from):
                let elapsed = max(0, time - start)
                let position = from + glide.offset(at: elapsed)
                axis.lastRaw = position
                writeTouchScroll(registry, session, axis, raw: position, stamp: time)
                if position < 0 || position > axis.limit {
                    let edge = position < 0 ? 0 : axis.limit
                    let carried = glide.velocity(at: elapsed) * TouchScrollConstants.edgeVelocityGain
                    axis.phase = .springingBack(start: time, from: rubberBand(position - edge, dimension: axis.viewport),
                                                velocity: carried)
                } else if glide.isFinished(at: elapsed) {
                    axis.phase = .settled
                }
            case .springingBack(let start, let from, let velocity):
                let step = spring.value(at: max(0, time - start), from: from, to: 0, initialVelocity: velocity)
                // Settled when the codebase's spring says so or when what is left is under a quarter point: the spring's own
                // threshold (a thousandth of its travel) keeps an invisible tail ticking for another half second.
                let done = step.isFinished || abs(step.value) < TouchScrollConstants.settledBelow
                setTouchScroll(registry, session.scroller, axis, offset: nil, overscroll: done ? 0 : step.value, stamp: time)
                if done { axis.phase = .settled }
            case .dragging, .settled, .held:
                break
            }
            session.axes[index] = axis
        }
        if !session.isLive { endTouchScroll(registry) }
    }

    /// A touch that caught a spring lifted (or was cancelled) without dragging: the spring goes on from where it was held.
    func resumeHeldTouchScroll(at time: Double) {
        guard let registry = stateTable.overscroll, let session = registry.active else { return }
        let held = registry.overscroll[session.scroller]
        for index in session.axes.indices {
            guard case .held = session.axes[index].phase else { continue }
            let over = (session.axes[index].axis == .vertical ? held?.y : held?.x) ?? 0
            session.axes[index].phase = over == 0 ? .settled : .springingBack(start: time, from: over, velocity: 0)
        }
        if !session.isLive { endTouchScroll(registry) } else { setNeedsRedraw() }
    }
}
