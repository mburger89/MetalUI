import MetalUI
import MetalUIPlatform

// Touch input by point (ruling `UK-D`): a finger is an `InputEvent.touch` through the platform window's `onInput`, stamped
// ``TestWindow/now``, and every verb draws one frame like the pointer verbs do (`HT-E` item 2). The clock moves only with
// `advance(by:)`, so a held-back press and a long press are tested by letting time pass.

extension TestWindow {
    /// A finger of `tapCount` taps (2 for the second tap of a double tap) goes down at `point` as touch `id`, then one frame.
    public func touchDown(at point: Point<Pixels>, id: Int = 0, tapCount: Int = 1) {
        send(.touch(TouchEvent(id: id, phase: .began, position: point, tapCount: tapCount, timestamp: now)))
        tick()
    }

    /// Touch `id` moves to `point`, then one frame.
    public func touchMove(to point: Point<Pixels>, id: Int = 0) {
        send(.touch(TouchEvent(id: id, phase: .moved, position: point, timestamp: now)))
        tick()
    }

    /// Touch `id` lifts at `point`, then one frame.
    public func touchUp(at point: Point<Pixels>, id: Int = 0, tapCount: Int = 1) {
        send(.touch(TouchEvent(id: id, phase: .ended, position: point, tapCount: tapCount, timestamp: now)))
        tick()
    }

    /// The system takes touch `id` (an incoming call, a system gesture) where the finger was, `point`, then one frame: no
    /// tap, no click, even though the finger is over its control.
    public func touchCancel(at point: Point<Pixels>, id: Int = 0) {
        send(.touch(TouchEvent(id: id, phase: .cancelled, position: point, timestamp: now)))
        tick()
    }

    /// A quick tap at `point`: down and up with no time between. `tapCount` is the platform's count (2 for a double tap).
    public func tap(at point: Point<Pixels>, tapCount: Int = 1) {
        touchDown(at: point, tapCount: tapCount)
        touchUp(at: point, tapCount: tapCount)
    }

    /// A finger held at `point` for `duration` seconds (0.6 by default, past the 0.5 s of a long press), then lifted: the
    /// clock advances in one step, so a press that waits on the clock matures and a long press opens its menu.
    public func longPress(at point: Point<Pixels>, duration: Double = 0.6) {
        touchDown(at: point)
        advance(by: duration)
        touchUp(at: point)
    }
}
