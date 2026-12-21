import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 7 (`UT-E`, record 521): touch in text. On a window whose platform hosts text input a finger never presses or
// drags text in the core: a press on text is the host's (UIKit's recognizers place the caret and select on a focused field), a lift
// within the slop focuses an unfocused field with the caret of `TextTapCaret`, and a drag that starts on text that scrolls itself
// (an editor, a focused vertical field, a code view) scrolls it, by the wheel events the field already takes, with a coast after the
// lift. No rubber band (divergence 1167). A trackpad or mouse press on the same window stays MetalUI's.

/// The finger's scroll of one text, and its coast.
struct TextScroll {
    enum Stage {
        /// The finger is down.
        case finger
        /// The finger lifted: the glides run from `start` (event clock).
        case coasting(start: Double)
    }

    /// The text being scrolled.
    var id: GlobalElementID
    /// Where its wheel events are sent: where the finger went down, so the cover is the text.
    var position: Point<Pixels>
    /// Where the finger was at the last move, raw.
    var last: Point<Pixels>
    var trackerX = VelocityTracker()
    var trackerY = VelocityTracker()
    /// Whether the gesture's `.began` has been sent (the first event with room sends it).
    var began = false
    var stage = Stage.finger
    var glideX: ScrollDeceleration?
    var glideY: ScrollDeceleration?
    /// How much of each glide's travel has been sent.
    var sentX = 0.0
    var sentY = 0.0
}

/// What a touch on hosted text keeps between events (`nil` on `TextInputRuntime` until the first). Held by the runtime, so a desktop
/// window holds nothing.
struct TextTouchState {
    /// The text a finger went down on and the host owns: a lift within the slop taps it.
    var pressed: GlobalElementID?
    /// The text a finger scrolls or a coast runs on.
    var scroll: TextScroll?
}

extension Window {
    // MARK: The press and the tap

    /// Whether a touch press on `target` belongs to the host: the press neither focuses nor moves the caret (H5). True for a finger's
    /// press on a hosted window's text; a pointer's, a terminal's and a window with no host are not. A touch that only stopped a coast
    /// is no tap.
    func textHostOwnsPress(_ mouse: MouseEvent, on id: GlobalElementID, target: TextInputTarget) -> Bool {
        guard let runtime = stateTable.textInput, inputSource == .touch, let session = touchSession else { return false }
        session.onText = true
        var state = runtime.touch ?? TextTouchState()
        state.pressed = session.caught ? nil : id
        runtime.touch = state
        return true
    }

    /// Whether a drag started on hosted text belongs to the host (H6): a finger's drag from a press the host owns. Nothing selects.
    func textHostOwnsDrag() -> Bool {
        guard stateTable.textInput != nil, inputSource == .touch else { return false }
        return touchSession?.onText == true
    }

    /// The finger that pressed hosted text lifted within the slop. An unfocused field takes the focus and the caret `TextTapCaret`
    /// gives; a focused one is UIKit's, so nothing.
    func textTapped(at point: Point<Pixels>) {
        guard let runtime = stateTable.textInput, let id = runtime.touch?.pressed else { return }
        runtime.touch?.pressed = nil
        guard focusedElement != id,
              let box = lastHitboxes.last(where: { $0.id == id && $0.handlers.textInput != nil }),
              let target = box.handlers.textInput, target.external == nil else { return }
        let local = box.localPoint(point)
        focus(id)
        if let session = target.codeSession {
            StateDispatch.dispatching(to: id) { session.press(at: local, clickCount: 1, extend: false, modifiers: []) }
            return
        }
        let index = target.tapBoundary(atWindowX: Double(local.x.value), y: Double(local.y.value))
        setEditState(id, TextEditing.press(at: index, clickCount: 1, extend: false, text: target.text, state: editState(id)))
    }

    // MARK: Text that scrolls itself

    /// How far text can be scrolled and where it stands, per axis, in points; `nil` for text that does not scroll itself. A vertical
    /// `TextField` scrolls only while focused, as the wheel does (`VT-E`).
    private func textScrollRoom(of id: GlobalElementID, _ target: TextInputTarget)
        -> (x: (at: Double, max: Double), y: (at: Double, max: Double))? {
        guard target.external == nil else { return nil }
        if let session = target.codeSession {
            let scale = Double(session.plan.scale)
            let state = stateTable.readState(id, initial: CodeViewState())
            return ((Double(session.plan.scrollXPx) / scale + state.pendingX, Double(session.plan.maxScrollXPx) / scale),
                    (Double(session.plan.topPx) / scale + state.pendingY, Double(session.plan.maxTopPx) / scale))
        }
        guard target.lines != nil, !target.verticalField || focusedElement == id else { return nil }
        return ((0, 0), (editState(id).scrollY, target.maxScrollY))
    }

    /// The part of the finger's travel `delta` the text can take: none where it stands at that end.
    private static func allowed(_ delta: Double, _ room: (at: Double, max: Double)) -> Double {
        if delta < 0 { return room.at < room.max ? delta : 0 }
        if delta > 0 { return room.at > 0 ? delta : 0 }
        return 0
    }

    /// The text of `id` in the last frame and what it offers a scroll.
    private func scrollableText(_ id: GlobalElementID)
        -> (room: (x: (at: Double, max: Double), y: (at: Double, max: Double)), box: Hitbox)? {
        guard let box = lastHitboxes.last(where: { $0.id == id && $0.handlers.textInput != nil }),
              let target = box.handlers.textInput, let room = textScrollRoom(of: id, target) else { return nil }
        return (room, box)
    }

    /// Whether the finger that has just passed the slop takes the text under it to scroll (called before `beginTouchScroll`): the
    /// text scrolls itself, has room on the axis of the movement, and the host owns the touch. Then the press is cancelled and the
    /// text follows the finger; otherwise the enclosing scroller may take it.
    func beginTextTouchScroll(_ session: TouchSession, at time: Double) -> Bool {
        guard let runtime = stateTable.textInput, let targetID = session.targetID, !session.blocksScroll,
              let found = scrollableText(targetID), found.box.layer == session.targetLayer else { return false }
        let dx = session.position.x.value - session.downPosition.x.value
        let dy = session.position.y.value - session.downPosition.y.value
        guard abs(dy) >= abs(dx) ? found.room.y.max > 0 : found.room.x.max > 0 else { return false }
        endTextCoast(at: time)
        var scroll = TextScroll(id: targetID, position: session.delivered(session.downPosition), last: session.downPosition)
        scroll.trackerX.add(Double(session.downPosition.x.value), at: session.downTime)
        scroll.trackerY.add(Double(session.downPosition.y.value), at: session.downTime)
        var state = runtime.touch ?? TextTouchState()
        state.pressed = nil
        state.scroll = scroll
        runtime.touch = state
        cancelPress()
        session.longPressArmed = false
        session.state = .scrollingText
        moveTextTouchScroll(to: session.position, at: time)
        return true
    }

    /// The finger of a text scroll is at `point`: the text follows it, up to its ends.
    func moveTextTouchScroll(to point: Point<Pixels>, at time: Double) {
        guard let runtime = stateTable.textInput, var scroll = runtime.touch?.scroll, case .finger = scroll.stage else { return }
        guard let found = scrollableText(scroll.id) else {
            runtime.touch?.scroll = nil
            return
        }
        scroll.trackerX.add(Double(point.x.value), at: time)
        scroll.trackerY.add(Double(point.y.value), at: time)
        let dx = Double(point.x.value - scroll.last.x.value), dy = Double(point.y.value - scroll.last.y.value)
        scroll.last = point
        let delta = (x: Self.allowed(dx, found.room.x), y: Self.allowed(dy, found.room.y))
        if delta.x != 0 || delta.y != 0 {
            sendTextScroll(scroll, delta: delta, phase: scroll.began ? .changed : .began, momentum: .none, at: time)
            scroll.began = true
        }
        runtime.touch?.scroll = scroll
    }

    /// The finger lifted (`coast`) or was taken (not): the gesture ends, and the text goes on along the finger's last velocity.
    func endTextTouchScroll(at time: Double, coast: Bool) {
        guard let runtime = stateTable.textInput, var scroll = runtime.touch?.scroll, case .finger = scroll.stage else { return }
        if scroll.began { sendTextScroll(scroll, delta: (0, 0), phase: coast ? .ended : .cancelled, momentum: .none, at: time) }
        guard coast, let found = scrollableText(scroll.id) else {
            runtime.touch?.scroll = nil
            return
        }
        func glide(_ tracker: VelocityTracker, _ room: (at: Double, max: Double)) -> ScrollDeceleration? {
            let velocity = tracker.velocity(at: time)
            guard room.max > 0, abs(velocity) >= ScrollDeceleration.finishedBelow else { return nil }
            return ScrollDeceleration(velocity: velocity, rate: TouchScrollConstants.decelerationRate)
        }
        scroll.glideX = glide(scroll.trackerX, found.room.x)
        scroll.glideY = glide(scroll.trackerY, found.room.y)
        guard scroll.glideX != nil || scroll.glideY != nil else {
            runtime.touch?.scroll = nil
            return
        }
        scroll.stage = .coasting(start: time)
        scroll.began = false
        runtime.touch?.scroll = scroll
        setNeedsRedraw()
    }

    /// A touch landed on text that is coasting: the coast stops where it is and the touch is no tap. Answers whether it caught one.
    func catchTextScroll(target: Hitbox?) -> Bool {
        guard let runtime = stateTable.textInput, let scroll = runtime.touch?.scroll, case .coasting = scroll.stage,
              let target, FocusRegistry.id(target.id, isWithin: scroll.id) else { return false }
        endTextCoast(at: lastTick)
        return true
    }

    /// Stops a coast, telling the field's scroll gesture it is over.
    private func endTextCoast(at time: Double) {
        guard let runtime = stateTable.textInput, let scroll = runtime.touch?.scroll, case .coasting = scroll.stage else { return }
        runtime.touch?.scroll = nil
        if scroll.began { sendTextScroll(scroll, delta: (0, 0), phase: .none, momentum: .ended, at: time) }
    }

    /// A text scroll's coast, at each tick (H2): the glides' travel since the last tick goes to the text as momentum events; an axis
    /// that has slowed or has no room left in its direction stops, and the last to stop ends the coast. Nothing without a coast.
    func advanceTextTouch(to time: Double) {
        guard let runtime = stateTable.textInput, var scroll = runtime.touch?.scroll, case .coasting(let start) = scroll.stage else {
            return
        }
        guard let found = scrollableText(scroll.id) else {
            endTextCoast(at: time)
            return
        }
        let elapsed = max(0, time - start)
        func step(_ glide: inout ScrollDeceleration?, sent: inout Double, _ room: (at: Double, max: Double)) -> Double {
            guard let g = glide else { return 0 }
            let travel = g.offset(at: elapsed)
            let delta = Self.allowed(travel - sent, room)
            sent = travel
            if g.isFinished(at: elapsed) || Self.allowed(g.velocity, room) == 0 { glide = nil }
            return delta
        }
        let delta = (x: step(&scroll.glideX, sent: &scroll.sentX, found.room.x),
                     y: step(&scroll.glideY, sent: &scroll.sentY, found.room.y))
        if delta.x != 0 || delta.y != 0 {
            sendTextScroll(scroll, delta: delta, phase: .none, momentum: scroll.began ? .changed : .began, at: time)
            scroll.began = true
        }
        runtime.touch?.scroll = scroll
        if scroll.glideX == nil, scroll.glideY == nil {
            endTextCoast(at: time)
        } else {
            setNeedsRedraw()
        }
    }

    /// One wheel event of a text scroll through the whole input pipeline, with the touch input source set.
    @discardableResult
    private func sendTextScroll(_ scroll: TextScroll, delta: (x: Double, y: Double), phase: InputPhase, momentum: InputPhase,
                                at time: Double) -> Bool {
        let saved = inputSource
        inputSource = .touch
        defer { inputSource = saved }
        let event = ScrollEvent(position: scroll.position, delta: Point(x: Pixels(Float(delta.x)), y: Pixels(Float(delta.y))),
                                modifiers: [], phase: phase, momentumPhase: momentum, isPrecise: true, timestamp: time)
        return handleInput(.scrollWheel(event))
    }
}
