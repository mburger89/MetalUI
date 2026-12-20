import MetalUICore
import MetalUIPlatform

// Touch input (ruling `UK-D`): the primary finger becomes the pointer events the framework already understands, so a
// button, a gesture, a field and a menu need no touch code of their own. Raw touches arrive as `InputEvent.touch`; this file
// turns them into `mouseMoved`/`mouseDown`/`mouseDragged`/`mouseUp` with `Window.inputSource == .touch`, which keeps hover
// callbacks, tooltips and pointer styles (a pointer's) out of a finger's way. Task 5 (touch scrolling) takes over a pending
// press that moves past the slop; Task 6 (pinch) takes the second finger.

/// Where the input being handled came from (ruling `UK-D`): a pointer, or a touch being turned into pointer events.
enum InputSource: Sendable {
    /// A mouse, a trackpad or an indirect pointer.
    case pointer
    /// A finger or a pencil.
    case touch
}

/// The numbers a touch is judged by (ruling `UK-D`). The measured ones cite the arm of `docs/probes/swiftui-ios-scroll.swift`
/// that measured them (ruling `UK-B`); the approximations say so.
enum TouchConstants {
    /// How long a press inside a scroller waits before it is delivered, in seconds (`IOS-S2`, measured: a `UIScrollView`
    /// delays content touches by 0.15 s, so a flick never flashes the control it started on).
    static let pressDelay = 0.15
    /// How far a touch may travel and still be a press, in points (`UK-B`, an approximation of UIKit's tap slop).
    static let slop: Float = 10
    /// How long a held touch waits before it opens a context menu, in seconds (`IOS-S6`, an approximation).
    static let longPressDuration = 0.5
    /// The least a touch target is, per side, in points: a hit within this of a smaller control's centre reaches it
    /// (Apple's Human Interface Guidelines' 44 x 44).
    static let minimumTarget: Float = 44
}

/// A two-finger pinch (ruling `UK-F`): the second touch's id and place, the distance between the fingers at the start and at
/// the last event, and which fingers are still down.
struct TouchPinch {
    var secondID: Int
    var secondPosition: Point<Pixels>
    var startDistance: Float
    var lastDistance: Float
    /// Whether the pinch's `.began` was sent and its end has not been.
    var live = true
    var primaryDown = true
    var secondDown = true
}

/// The primary touch while it is down (ruling `UK-D`): held by `Window` as `touchSession`, `nil` until the first touch.
@MainActor
final class TouchSession {
    /// What the touch has done so far.
    enum State {
        /// Down inside a scroller: the press is held back for `pressDelay` so a scroll can take the touch first.
        case pending
        /// The press has been delivered as `mouseDown`.
        case pressed
        /// A long press opened a context menu: the finger now drives that menu.
        case menu
        /// The press was cancelled (a long press whose menu did not open): nothing more is delivered but the end.
        case spent
        /// A scroller took the touch (`UK-E`): the press is cancelled and the finger drives the scroll.
        case scrolling
        /// A second finger joined (`UK-F`): the two drive a pinch; after either lifts the rest do nothing.
        case pinching
        /// Text that scrolls itself took the touch (`UT-E`): the press is cancelled and the finger drives that text.
        case scrollingText
    }

    /// The touch's id, `TouchEvent.id`.
    let id: Int
    /// What it has done.
    var state: State
    /// Where it went down, raw.
    var downPosition: Point<Pixels>
    /// Where it is now, raw.
    var position: Point<Pixels>
    /// How far the 44-point acquisition moved the delivered point from the raw one: the touch reaches a small control the
    /// finger missed, and its drag and release keep the same offset.
    var offset: (dx: Float, dy: Float)
    /// When it went down, on the event clock.
    var downTime: Double
    /// The tap count the platform reported at the down.
    var tapCount: Int
    /// Whether it has travelled further than `TouchConstants.slop`: it is no press-and-hold any more.
    var movedPastSlop = false
    /// The touch target's id and layer, and whether it is a control that tracks the finger itself (a slider): the scroller chain
    /// a scroll starts from (`UK-E`).
    var targetID: GlobalElementID?
    var targetLayer = 0
    var blocksScroll = false
    /// Whether the touch landed on a coasting scroller and stopped it: it is no tap on what is under it.
    var caught = false
    /// Whether the delivered press could still become a long press, which keeps the display link ticking.
    var longPressArmed = false
    /// Whether the press landed on text the host owns (`UT-E`): a lift within the slop taps it, and no long press opens a menu.
    var onText = false
    /// Where the finger was, raw, when a long press opened a menu (`.menu`): a menu follows the finger only once it has
    /// travelled past the slop from here, so a jittery lift chooses no row.
    var menuOpenedAt: Point<Pixels>?
    /// Whether the finger has travelled past the slop since the menu opened.
    var menuTravelled = false
    /// The pinch the second finger began (`UK-F`), `nil` until one does.
    var pinch: TouchPinch?
    /// Whether a hosted native view has the touch (`UR-F`, iOS stage 5): the session only decides whether MetalUI's scroller
    /// takes it, and delivers no press, no long press and no pointer event of its own.
    var isNative = false

    init(id: Int, state: State, position: Point<Pixels>, offset: (dx: Float, dy: Float), time: Double, tapCount: Int) {
        self.id = id; self.state = state; self.downPosition = position; self.position = position
        self.offset = offset; self.downTime = time; self.tapCount = tapCount
    }

    /// Whether the session waits on the clock: a held-back press, or a press that may become a long press.
    var needsTicks: Bool {
        switch state {
        case .pending: return !movedPastSlop && !caught && !isNative
        case .pressed: return longPressArmed && !movedPastSlop
        case .menu, .spent, .scrolling, .pinching, .scrollingText: return false
        }
    }

    /// `raw` moved by the acquisition offset.
    func delivered(_ raw: Point<Pixels>) -> Point<Pixels> {
        Point(x: Pixels(raw.x.value + offset.dx), y: Pixels(raw.y.value + offset.dy))
    }
}

extension Window {
    /// Whether a hitbox is a touch target: it takes a click, a gesture, text or a value (ruling `UK-D`).
    private static func isTouchTarget(_ box: Hitbox) -> Bool {
        box.handlers.onClick != nil || !box.handlers.gestures.isEmpty
            || box.handlers.textInput != nil || box.handlers.valueTrack != nil
    }

    /// Takes one touch event (`InputEvent.touch`): the first touch down while there is no session is the primary touch and
    /// becomes pointer events; a second finger belongs to the pinch (Task 6) and is declined here. Answers whether the
    /// events it sent were claimed.
    func handleTouch(_ touch: TouchEvent) -> Bool {
        let time = touch.timestamp ?? lastTick
        if touch.phase == .ended || touch.phase == .cancelled { touchesLifted() }   // `UT-K`: a held selection handle's scroll stops
        // Input's footing for every dirtying below (`FP-Q`), restored for a caller on the tick's (`.timer`).
        let outerContext = dirtyContext
        dirtyContext = .input
        defer { dirtyContext = outerContext }
        // A pinch that has ended waits for its fingers to lift; a new finger meanwhile is a lost lift, not a wait (`UK-F`).
        if let session = touchSession, let pinch = session.pinch, !pinch.live, touch.phase == .began,
           touch.id != session.id, touch.id != pinch.secondID {
            touchSession = nil
        }
        if let session = touchSession, touch.id != session.id || session.pinch != nil {
            if session.isNative { return false }   // a native session's second finger is the view's (`UR-F`)
            return pinchTouch(session, touch, at: time)
        }
        switch touch.phase {
        case .began: return touchBegan(touch, at: time)
        case .moved: return touchMoved(touch, at: time)
        case .ended: return touchEnded(touch, at: time)
        case .cancelled: return touchCancelled(touch)
        }
    }

    /// Sends one pointer event through the whole input pipeline with the touch input source set.
    @discardableResult
    private func sendTouchPointer(_ make: (MouseEvent) -> InputEvent, at point: Point<Pixels>, clickCount: Int = 1,
                                  time: Double) -> Bool {
        let saved = inputSource
        inputSource = .touch
        defer { inputSource = saved }
        return handleInput(make(MouseEvent(position: point, clickCount: clickCount, timestamp: time)))
    }

    /// Sends one magnify step through the whole input pipeline with the touch input source set.
    @discardableResult
    private func sendTouchMagnify(_ delta: Double, _ phase: InputPhase, at point: Point<Pixels>, time: Double) -> Bool {
        let saved = inputSource
        inputSource = .touch
        defer { inputSource = saved }
        return handleInput(.magnify(MagnifyEvent(position: point, magnification: delta, phase: phase, timestamp: time)))
    }

    private static func midpoint(_ a: Point<Pixels>, _ b: Point<Pixels>) -> Point<Pixels> {
        Point(x: Pixels((a.x.value + b.x.value) / 2), y: Pixels((a.y.value + b.y.value) / 2))
    }

    private static func distance(_ a: Point<Pixels>, _ b: Point<Pixels>) -> Float {
        let dx = a.x.value - b.x.value, dy = a.y.value - b.y.value
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Every touch that is not the lone primary one (ruling `UK-F`): a second finger beginning while the primary is held back
    /// or pressed (not scrolling, in a menu or spent) cancels the press and begins a pinch at the midpoint; moves of either
    /// finger send the change in distance; lifting or cancelling either ends the pinch, and the other finger then does
    /// nothing until it lifts. A further finger, or a second one at any other time, is ignored.
    private func pinchTouch(_ session: TouchSession, _ touch: TouchEvent, at time: Double) -> Bool {
        if touch.phase == .began {
            guard session.pinch == nil, touch.id != session.id, session.state == .pending || session.state == .pressed else {
                return false
            }
            let start = max(Self.distance(session.position, touch.position), 1)
            cancelPress()
            if session.caught { session.caught = false; resumeHeldTouchScroll(at: time) }   // a held spring goes on (`UK-E`)
            session.state = .pinching
            session.pinch = TouchPinch(secondID: touch.id, secondPosition: touch.position, startDistance: start, lastDistance: start)
            return sendTouchMagnify(0, .began, at: Self.midpoint(session.position, touch.position), time: time)
        }
        guard var pinch = session.pinch, touch.id == session.id || touch.id == pinch.secondID else { return false }
        let isPrimary = touch.id == session.id
        if isPrimary { session.position = touch.position } else { pinch.secondPosition = touch.position }
        var claimed = false
        switch touch.phase {
        case .moved:
            if pinch.live {
                let distance = max(Self.distance(session.position, pinch.secondPosition), 0)
                // The gesture's value is 1 plus the sum of the deltas, so each delta is the change over the START distance: the
                // sum is `current / start - 1`, exactly (`UK-F`).
                let delta = Double(distance - pinch.lastDistance) / Double(pinch.startDistance)
                pinch.lastDistance = distance
                claimed = sendTouchMagnify(delta, .changed, at: Self.midpoint(session.position, pinch.secondPosition), time: time)
            }
        case .ended, .cancelled:
            if pinch.live {
                pinch.live = false
                claimed = sendTouchMagnify(0, touch.phase == .ended ? .ended : .cancelled,
                                           at: Self.midpoint(session.position, pinch.secondPosition), time: time)
            }
            if isPrimary { pinch.primaryDown = false } else { pinch.secondDown = false }
        case .began:
            break
        }
        session.pinch = pinch
        if !pinch.primaryDown && !pinch.secondDown { touchSession = nil }
        return claimed
    }

    private func touchBegan(_ touch: TouchEvent, at time: Double) -> Bool {
        if let orphan = touchSession, orphan.id == touch.id {
            // The platform reused this id, so the old touch is gone and its end never came: it ends as cancelled.
            _ = touchCancelled(TouchEvent(id: orphan.id, phase: .cancelled, position: orphan.position))
        }
        guard touchSession == nil else { return false }   // a second finger is Task 6's
        let acquired = acquireTouchTarget(at: touch.position)
        let caughtText = catchTextScroll(target: acquired.target)   // so does one on coasting text (`UT-E`)
        let caught = catchTouchScroll(target: acquired.target) || caughtText   // a touch on a coasting scroller stops it and is no tap (`UK-E`)
        let session = TouchSession(id: touch.id, state: acquired.insideScroller ? .pending : .pressed, position: touch.position,
                                   offset: acquired.offset, time: time, tapCount: max(touch.tapCount, 1))
        touchSession = session
        session.targetID = acquired.target?.id
        session.targetLayer = acquired.target?.layer ?? 0
        // A slider holds the scroll only when the press is the slider's (`UC-L`): a touch off its thumb scrolls the list.
        session.blocksScroll = acquired.target.map { box in
            box.handlers.valueTrack.map { $0.takesPress(atWindowX: Double(box.localPoint(session.delivered(touch.position)).x.value)) } ?? false
        } ?? false
        session.caught = caught && (acquired.insideScroller || caughtText)
        if acquired.insideScroller {
            // Held back, and the display link must tick to deliver it (`IOS-S2`).
            setNeedsRedraw()
            return false
        }
        return deliverTouchPress(session, at: time)
    }

    /// Delivers the held press: `mouseMoved` and `mouseDown` at the touch-down point.
    @discardableResult
    private func deliverTouchPress(_ session: TouchSession, at time: Double) -> Bool {
        if session.isNative { return false }   // the hosted view's touch is never a press (`UR-F`)
        let point = session.delivered(session.downPosition)
        session.state = .pressed
        sendTouchPointer({ .mouseMoved($0) }, at: point, time: time)
        let claimed = sendTouchPointer({ .mouseDown($0) }, at: point, clickCount: session.tapCount, time: time)
        // A long press can only follow where there is a menu to open and no `LongPressGesture` of its own to race it.
        session.longPressArmed = !session.onText && contextMenuTarget(at: point) != nil && !gestureArenaHasLongPress && !dragIsLive
        if session.longPressArmed { setNeedsRedraw() }
        return claimed
    }

    private func touchMoved(_ touch: TouchEvent, at time: Double) -> Bool {
        guard let session = touchSession, session.id == touch.id else { return false }
        session.position = touch.position
        let dx = touch.position.x.value - session.downPosition.x.value
        let dy = touch.position.y.value - session.downPosition.y.value
        let travel = (dx * dx + dy * dy).squareRoot()
        let crossed = travel > TouchConstants.slop && !session.movedPastSlop
        if travel > TouchConstants.slop { session.movedPastSlop = true }
        let point = session.delivered(touch.position)
        // A scroller takes the touch at the move that passes the slop (`UK-E`), from a held-back press or a delivered one.
        if crossed, session.state == .pending || session.state == .pressed,
           beginTextTouchScroll(session, at: time) || beginTouchScroll(session, at: time) {   // text's own scroll first (`UT-E`)
            beginKeyboardDrag(session)   // `UT-I`
            return true
        }
        if isDraggingCompactSheet(touch.id) { moveCompactSheetDrag(to: touch.position, at: time); return true }   // `UC-I`
        if crossed, session.state == .pending || session.state == .pressed, beginCompactSheetDrag(session, at: time) { return true }
        switch session.state {
        case .pending:
            guard session.movedPastSlop else { return false }
            // No scroller took it: the press is delivered, then the drag.
            deliverTouchPress(session, at: time)
            return sendTouchPointer({ .mouseDragged($0) }, at: point, time: time)
        case .pressed:
            return sendTouchPointer({ .mouseDragged($0) }, at: point, time: time)
        case .menu:
            // A native menu is UIKit's: it takes the finger's choosing, and the core's session has no row to follow (`UC-D`).
            if menuSession?.isNative == true { return false }
            // A lift after jitter must not choose a row (`MenuSession` takes any move as the press having moved): the menu
            // follows the finger only once it has travelled past the slop from where the menu opened.
            if let origin = session.menuOpenedAt, !session.menuTravelled {
                let mx = touch.position.x.value - origin.x.value, my = touch.position.y.value - origin.y.value
                if (mx * mx + my * my).squareRoot() > TouchConstants.slop { session.menuTravelled = true }
            }
            guard session.menuTravelled else { return false }
            return sendTouchPointer({ .mouseMoved($0) }, at: point, time: time)
        case .spent, .pinching:
            return false
        case .scrolling:
            moveTouchScroll(to: touch.position, at: time)
            return true
        case .scrollingText:
            moveTextTouchScroll(to: touch.position, at: time)
            return true
        }
    }

    private func touchEnded(_ touch: TouchEvent, at time: Double) -> Bool {
        guard let session = touchSession, session.id == touch.id else { return false }
        session.position = touch.position
        endKeyboardDrag(session)   // `UT-I`
        let point = session.delivered(touch.position)
        var claimed = false
        if isDraggingCompactSheet(touch.id) { releaseCompactSheetDrag(at: time); claimed = true }   // `UC-I`
        switch session.state {
        case .pending:
            // Lifted before the delay: the press and the release at once (`IOS-S2`), unless it only stopped a coast (`UK-E`).
            guard !session.caught, !session.isNative else { break }
            deliverTouchPress(session, at: time)
            claimed = sendTouchPointer({ .mouseUp($0) }, at: point, clickCount: session.tapCount, time: time)
        case .pressed:
            claimed = sendTouchPointer({ .mouseUp($0) }, at: point, clickCount: session.tapCount, time: time)
        case .menu:
            claimed = sendTouchPointer({ .rightMouseUp($0) }, at: point, time: time)
        case .spent, .pinching:
            break
        case .scrolling:
            moveTouchScroll(to: touch.position, at: time)
            releaseTouchScroll(at: time)
            claimed = true
        case .scrollingText:
            moveTextTouchScroll(to: touch.position, at: time)
            endTextTouchScroll(at: time, coast: true)
            claimed = true
        }
        if session.onText, !session.movedPastSlop { textTapped(at: point) }   // a finger that lifted within the slop taps the text (`UT-E`)
        if session.caught { resumeHeldTouchScroll(at: time) }   // a caught spring the touch did not scroll goes on back (`UK-E`)
        touchSession = nil
        if session.isNative { return claimed }   // nothing was sent, so nothing is exited (`UR-F`)
        // The finger is gone: nothing is under it, and no hover callback hears of it.
        sendTouchPointer({ _ in .pointerExited }, at: point, time: time)
        return claimed
    }

    /// The window lost its touches for certain (the scene went to the background, the window lost key or closed; ruling
    /// `UK-F`): any held-back or delivered press, scroll or pinch is cancelled (the pinch arena owes `onCancelled`), and no
    /// finger's end is waited for.
    func cancelTouchSession() {
        guard let session = touchSession else { return }
        touchSession = nil
        if isDraggingCompactSheet(session.id) { releaseCompactSheetDrag(at: lastTick, cancelled: true) }   // `UC-I`
        let outerContext = dirtyContext
        dirtyContext = .input
        defer { dirtyContext = outerContext }
        if session.pinch != nil { cancelPinchArena() }
        if session.state == .scrollingText { endTextTouchScroll(at: lastTick, coast: false) }
        if session.state == .scrolling { releaseTouchScroll(at: lastTick, velocityScale: 0) } else if !session.isNative { cancelPress() }
        if session.caught { resumeHeldTouchScroll(at: lastTick) }
    }

    private func touchCancelled(_ touch: TouchEvent) -> Bool {
        guard let session = touchSession, session.id == touch.id else { return false }
        touchSession = nil
        if isDraggingCompactSheet(touch.id) { releaseCompactSheetDrag(at: lastTick, cancelled: true) }   // `UC-I`
        if session.caught { resumeHeldTouchScroll(at: lastTick) }
        if session.state == .scrollingText { endTextTouchScroll(at: lastTick, coast: false) }
        if session.state == .scrolling { releaseTouchScroll(at: lastTick, velocityScale: 0) }   // settles where it is, no click (`UK-E`)
        if !session.isNative, session.state == .pressed || session.state == .pending || session.state == .spent { cancelPress() }
        return false
    }

    /// The display link's tick (called beside `advanceGestures(to:)`): delivers a held-back press once `pressDelay` has
    /// passed within the slop, and opens the context menu of a touch held for `longPressDuration`.
    func advanceTouch(to time: Double) {
        advanceCompactSheetDrag(to: time)   // `UC-I`: a let-go sheet eases back
        guard let session = touchSession else { return }
        switch session.state {
        case .pending:
            guard !session.movedPastSlop, !session.caught, !session.isNative,
                  time - session.downTime >= TouchConstants.pressDelay else { return }
            deliverTouchPress(session, at: time)
            setNeedsRedraw()
        case .pressed:
            guard session.longPressArmed, !session.movedPastSlop,
                  time - session.downTime >= TouchConstants.longPressDuration else { return }
            openLongPressMenu(session, at: time)
        case .menu, .spent, .scrolling, .pinching, .scrollingText:
            break
        }
    }

    /// The long press (`IOS-S6`): the press is cancelled, with no click, and the context menu opens at the touch.
    private func openLongPressMenu(_ session: TouchSession, at time: Double) {
        session.longPressArmed = false
        let point = session.delivered(session.position)
        guard contextMenuTarget(at: point) != nil, !gestureArenaHasLongPress, !dragIsLive else { return }
        cancelPress()
        sendTouchPointer({ .rightMouseDown($0) }, at: point, time: time)
        session.state = menuSession != nil ? .menu : .spent
        session.menuOpenedAt = session.position
        setNeedsRedraw()
    }

    /// The hitbox whose context menu a press at `point` opens, if any.
    private func contextMenuTarget(at point: Point<Pixels>) -> Int? {
        contextualTarget(at: point, where: { $0.menu != nil })
    }

    /// Where a touch at `point` lands (ruling `UK-D`): on the topmost hitbox that takes a click, a gesture, text or a value
    /// when one contains it; otherwise on the nearest such hitbox whose rect, grown to at least `minimumTarget` square about
    /// its centre, contains it, with the delivered point moved onto that hitbox. And whether a scroller encloses the target,
    /// which holds the press back for `pressDelay`.
    func acquireTouchTarget(at point: Point<Pixels>) -> (offset: (dx: Float, dy: Float), insideScroller: Bool, target: Hitbox?) {
        var anchor: Int?
        var offset: (dx: Float, dy: Float) = (0, 0)
        // A drawn menu, a drawn alert or a popover is modal to the press: what is under the finger is what it hits.
        let modal = menuSession != nil || drawnAlert != nil || !lastOpenPopovers.isEmpty
        let coverIndex = topmostOpaqueHitbox(in: lastHitboxes, at: point)
        if let hit = topmostHitbox(in: lastHitboxes, at: point, where: Self.isTouchTarget) {
            anchor = hit
        } else if !modal {
            var best: (index: Int, distance: Float)?
            let minimum = TouchConstants.minimumTarget
            for (index, box) in lastHitboxes.enumerated() where Self.isTouchTarget(box) && box.transform == nil {
                let b = box.bounds
                let width = max(b.size.width.value, minimum), height = max(b.size.height.value, minimum)
                let centerX = b.origin.x.value + b.size.width.value / 2, centerY = b.origin.y.value + b.size.height.value / 2
                guard abs(point.x.value - centerX) < width / 2, abs(point.y.value - centerY) < height / 2 else { continue }
                let dx = max(b.origin.x.value - point.x.value, 0, point.x.value - (b.origin.x.value + b.size.width.value))
                let dy = max(b.origin.y.value - point.y.value, 0, point.y.value - (b.origin.y.value + b.size.height.value))
                let distance = dx * dx + dy * dy
                // Not through what covers the finger: a candidate under an opaque hitbox above it (an overlay, a panel's
                // padding) is occluded, unless that hitbox is its own container.
                if let cover = coverIndex, cover != index {
                    let top = lastHitboxes[cover]
                    if (top.layer, cover) > (box.layer, index), !box.id.isOrDescends(from: top.id) { continue }
                }
                // The nearest wins; among equals the topmost one (the later registration, the higher layer).
                if let current = best, distance > current.distance
                    || (distance == current.distance && (box.layer, index) < (lastHitboxes[current.index].layer, current.index)) {
                    continue
                }
                best = (index, distance)
            }
            if let best {
                anchor = best.index
                let b = lastHitboxes[best.index].bounds
                let x = min(max(point.x.value, b.origin.x.value), b.origin.x.value + b.size.width.value - 0.01)
                let y = min(max(point.y.value, b.origin.y.value), b.origin.y.value + b.size.height.value - 0.01)
                offset = (x - point.x.value, y - point.y.value)
            }
        }
        let landed = Point(x: Pixels(point.x.value + offset.dx), y: Pixels(point.y.value + offset.dy))
        if anchor == nil, let index = topmostOpaqueHitbox(in: lastHitboxes, at: landed) { anchor = index }
        guard let anchor else { return (offset, false, nil) }
        let target = lastHitboxes[anchor]
        // The chain `dispatchScrollChain` walks: the target's id, then each parent's.
        var cursor: GlobalElementID? = target.id
        while let id = cursor {
            if lastHitboxes.contains(where: { $0.id == id && $0.scroll != nil && $0.layer == target.layer && $0.contains(landed) }) {
                return (offset, true, target)
            }
            cursor = id.parent
        }
        return (offset, false, target)
    }
}
