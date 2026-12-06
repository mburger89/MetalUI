#if canImport(UIKit)
import UIKit
import QuartzCore
import MetalUICore
import MetalUIPlatform

/// The host view: it carries the surface's `CAMetalLayer` and turns a finger or a pencil into `InputEvent.touch` (ruling
/// `UK-D`); an indirect pointer's touch stays a mouse event until Task 7.
@MainActor
final class UIKitHostView: UIView {
    var onInput: ((InputEvent) -> Bool)?
    var onLayout: (() -> Void)?
    var surfaceLayer: CAMetalLayer?
    private var touchDown = false
    private var touchIDs = TouchIDAllocator()
    /// Where each live touch was last, by touch, so a touch the system dropped without an end can be cancelled where it was.
    private var livePositions: [ObjectIdentifier: (id: Int, position: Point<Pixels>)] = [:]

    init(surface: UIKitLayerSurface) {
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = false
        // The surface's layer is a sublayer of the view's own, sized to the view in `layoutSubviews`.
        layer.addSublayer(surface.layer)
        surface.layer.frame = bounds
        surfaceLayer = surface.layer
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        surfaceLayer?.frame = bounds
        onLayout?()
    }

    private func point(_ touch: UITouch) -> Point<Pixels> {
        let p = touch.location(in: self)
        return Point(x: Pixels(Float(p.x)), y: Pixels(Float(p.y)))
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelVanishedTouches(stillDown: event?.allTouches ?? touches)
        for touch in ordered(touches) {
            if isTouch(touch) { sendTouch(touch, .began) } else { pointerBegan(touch) }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in ordered(touches) {
            if isTouch(touch) { sendTouch(touch, .moved) } else { pointerMoved(touch) }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in ordered(touches) {
            if isTouch(touch) { sendTouch(touch, .ended) } else { pointerEnded(touch) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in ordered(touches) {
            if isTouch(touch) { sendTouch(touch, .cancelled) } else { pointerCancelled(touch) }
        }
    }

    /// Touches that arrive together in a deterministic order, so the primary one is the same every time: the earliest
    /// timestamp, then the top-left-most position.
    private func ordered(_ touches: Set<UITouch>) -> [UITouch] {
        touches.sorted {
            if $0.timestamp != $1.timestamp { return $0.timestamp < $1.timestamp }
            let a = $0.location(in: self), b = $1.location(in: self)
            return (a.y, a.x) < (b.y, b.x)
        }
    }

    /// A touch the system dropped with no end (its `UITouch` is gone from the event's touches) is cancelled where it was and
    /// its id freed, so a stuck session cannot swallow the next press.
    private func cancelVanishedTouches(stillDown: Set<UITouch>) {
        let live = Set(stillDown.map { ObjectIdentifier($0) })
        for (key, entry) in livePositions where !live.contains(key) {
            _ = onInput?(.touch(TouchEvent(id: entry.id, phase: .cancelled, position: entry.position)))
            touchIDs.release(key)
            livePositions[key] = nil
        }
    }

    /// A finger or a pencil: a touch the core turns into presses. Anything else is an indirect pointer (Task 7's).
    private func isTouch(_ touch: UITouch) -> Bool { touch.type == .direct || touch.type == .pencil }

    /// One phase of a direct or pencil touch, as `InputEvent.touch`; its id is freed when it ends or is cancelled.
    private func sendTouch(_ touch: UITouch, _ phase: TouchPhase) {
        let key = ObjectIdentifier(touch)
        let id = touchIDs.id(for: key)
        _ = onInput?(.touch(TouchEvent(id: id, phase: phase, position: point(touch), tapCount: max(touch.tapCount, 1),
                                       timestamp: touch.timestamp)))
        livePositions[key] = (id, point(touch))
        if phase == .ended || phase == .cancelled {
            touchIDs.release(key)
            livePositions[key] = nil
        }
    }

    // MARK: Indirect pointer (mouse events until Task 7)

    private func pointerBegan(_ t: UITouch) {
        touchDown = true
        _ = onInput?(.mouseMoved(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.mouseDown(MouseEvent(position: point(t), clickCount: max(t.tapCount, 1), timestamp: t.timestamp)))
    }

    private func pointerMoved(_ t: UITouch) {
        guard touchDown else { return }
        _ = onInput?(.mouseDragged(MouseEvent(position: point(t), timestamp: t.timestamp)))
    }

    private func pointerEnded(_ t: UITouch) {
        guard touchDown else { return }
        touchDown = false
        _ = onInput?(.mouseUp(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.pointerExited)
    }

    private func pointerCancelled(_ t: UITouch) {
        guard touchDown else { return }
        touchDown = false
        // The system took the touch: release far outside so no control sees a click.
        _ = onInput?(.mouseUp(MouseEvent(position: Point(x: Pixels(-10000), y: Pixels(-10000)), timestamp: t.timestamp)))
        _ = onInput?(.pointerExited)
    }
}
#endif
