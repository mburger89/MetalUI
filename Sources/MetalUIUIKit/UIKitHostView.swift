#if canImport(UIKit)
import UIKit
import QuartzCore
import MetalUICore
import MetalUIPlatform

/// The host view: it carries the surface's `CAMetalLayer` and, until `InputEvent.touch` lands, turns a
/// touch into the pointer events the framework already understands.
@MainActor
final class UIKitHostView: UIView {
    var onInput: ((InputEvent) -> Bool)?
    var onLayout: (() -> Void)?
    var surfaceLayer: CAMetalLayer?
    private var touchDown = false

    init(surface: UIKitLayerSurface) {
        super.init(frame: .zero)
        isMultipleTouchEnabled = false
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

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        touchDown = true
        _ = onInput?(.mouseMoved(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.mouseDown(MouseEvent(position: point(t), clickCount: max(t.tapCount, 1), timestamp: t.timestamp)))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, touchDown else { return }
        _ = onInput?(.mouseDragged(MouseEvent(position: point(t), timestamp: t.timestamp)))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, touchDown else { return }
        touchDown = false
        _ = onInput?(.mouseUp(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.pointerExited)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touchDown else { return }
        touchDown = false
        // The system took the touch: release far outside so no control sees a click.
        _ = onInput?(.mouseUp(MouseEvent(position: Point(x: Pixels(-10000), y: Pixels(-10000)),
                                         timestamp: touches.first?.timestamp)))
        _ = onInput?(.pointerExited)
    }
}
#endif
