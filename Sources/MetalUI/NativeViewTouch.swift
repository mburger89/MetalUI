import MetalUICore
import MetalUIPlatform

// Touches on a hosted native view, the core's side (`UR-F`, iOS stage 5; design §8.3). UIKit gives a touch on a hosted view to the
// view alone, so the core never sees it as a press. It is told of every phase, through `NativeTouchHosting`, only to decide whether
// a MetalUI scroller around the view takes the touch (the view then gets a cancel): a native `TouchSession` is the same session
// a finger on MetalUI makes, marked `isNative`, and it never sends a pointer event.

extension Window {
    /// One phase of a touch a hosted view was given. `release`: the view keeps it for good; `hold`: a scroller may still take it;
    /// `scroll`: MetalUI's scroller took it.
    func handleNativeTouch(_ touch: TouchEvent) -> NativeTouchVerdict {
        let time = touch.timestamp ?? lastTick
        let outerContext = dirtyContext
        dirtyContext = .input
        defer { dirtyContext = outerContext }
        switch touch.phase {
        case .began: return nativeTouchBegan(touch, at: time)
        case .moved: return nativeTouchMoved(touch, at: time)
        case .ended, .cancelled: return nativeTouchEnded(touch, at: time)
        }
    }

    private func nativeTouchBegan(_ touch: TouchEvent, at time: Double) -> NativeTouchVerdict {
        if let orphan = touchSession, orphan.id == touch.id { endNativeSession(orphan, cancelled: true) }   // a reused id, as `touchBegan`
        guard touchSession == nil else { return .release }   // another finger has the window: this one is the view's
        // Anchored on the hosted view the finger is on, never on a touch target near it: the topmost opaque hitbox, when a hosted
        // element owns it (`NV-G`'s order, the one UIKit's hit test already followed).
        guard nativeViewToken(at: touch.position) != nil,
              let index = topmostOpaqueHitbox(in: lastHitboxes, at: touch.position) else { return .release }
        let box = lastHitboxes[index]
        guard enclosingScroller(of: box) != nil else { return .release }
        let caught = catchTouchScroll(target: box)   // a touch on a coasting scroller stops it and is the view's (`UK-E`)
        let session = TouchSession(id: touch.id, state: .pending, position: touch.position, offset: (0, 0), time: time,
                                   tapCount: max(touch.tapCount, 1))
        session.isNative = true
        session.targetID = box.id
        session.targetLayer = box.layer
        guard !caught else {
            resumeHeldTouchScroll(at: time)   // a caught spring the touch will not scroll goes on back
            return .release
        }
        touchSession = session
        return .hold
    }

    private func nativeTouchMoved(_ touch: TouchEvent, at time: Double) -> NativeTouchVerdict {
        guard let session = touchSession, session.isNative, session.id == touch.id else { return .release }
        session.position = touch.position
        if session.state == .scrolling {
            moveTouchScroll(to: touch.position, at: time)
            return .scroll
        }
        let dx = touch.position.x.value - session.downPosition.x.value
        let dy = touch.position.y.value - session.downPosition.y.value
        guard (dx * dx + dy * dy).squareRoot() > TouchConstants.slop else { return .hold }
        session.movedPastSlop = true
        if beginTouchScroll(session, at: time) { return .scroll }
        touchSession = nil   // the gesture is the view's for good
        return .release
    }

    private func nativeTouchEnded(_ touch: TouchEvent, at time: Double) -> NativeTouchVerdict {
        guard let session = touchSession, session.isNative, session.id == touch.id else { return .release }
        session.position = touch.position
        let scrolling = session.state == .scrolling
        if scrolling {
            moveTouchScroll(to: touch.position, at: time)
            if touch.phase == .ended { releaseTouchScroll(at: time) } else { releaseTouchScroll(at: time, velocityScale: 0) }
        }
        touchSession = nil
        return scrolling ? .scroll : .release
    }

    private func endNativeSession(_ session: TouchSession, cancelled: Bool) {
        if session.state == .scrolling { releaseTouchScroll(at: lastTick, velocityScale: 0) }
        touchSession = nil
    }

    /// The innermost scroller hitbox on `box`'s ancestor chain, on its layer, whose viewport overlaps the element's own rect. An
    /// overlap, not a containment of the centre: a view part scrolled out of its viewport, centre clipped, is still inside it.
    func enclosingScroller(of box: Hitbox) -> Hitbox? {
        let rect = box.unclipped ?? box.bounds
        var cursor: GlobalElementID? = box.id
        while let id = cursor {
            if let region = lastHitboxes.last(where: { $0.id == id && $0.scroll != nil && $0.layer == box.layer
                                                        && Self.overlaps($0.bounds, rect) }) {
                return region
            }
            cursor = id.parent
        }
        return nil
    }

    private static func overlaps(_ a: Bounds<Pixels>, _ b: Bounds<Pixels>) -> Bool {
        a.origin.x.value <= b.origin.x.value + b.size.width.value && b.origin.x.value <= a.origin.x.value + a.size.width.value
            && a.origin.y.value <= b.origin.y.value + b.size.height.value && b.origin.y.value <= a.origin.y.value + a.size.height.value
    }

    /// Whether a MetalUI scroller encloses the hosted view `token` names: the element's last opaque hitbox has a scroller among its
    /// ancestors.
    func nativeViewIsInsideScroller(_ token: NativeViewToken) -> Bool {
        guard let element = surfaceRegistry.native?.entry(forToken: token)?.key.element,
              let box = lastHitboxes.last(where: { $0.id == element && $0.opaque }) else { return false }
        return enclosingScroller(of: box) != nil
    }
}
