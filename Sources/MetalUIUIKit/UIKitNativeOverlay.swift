#if canImport(UIKit)
import UIKit
import MetalUIPlatform
import MetalUIScene

// The overlay layer above the hosted views (`UR-G`, `NV-D` on UIKit): MetalUI content painted over a hosted view (a popover, a sheet
// and its wash, the compact sheet, a ZStack sibling) draws into a second transparent `CAMetalLayer`, which sits above the container.
// The cut, the scan, the renderer's two-drawable frame and the toggle rule are portable and unchanged; this file is what UIKit adds.

/// The view that holds the overlay's `CAMetalLayer`, the last view the stage inserts above the container (spec §9). UIKit's layer of a
/// plain `UIView` is not replaceable the way AppKit's is (`OverlayMetalView` assigns its layer), so the Metal layer is a **sublayer**
/// that `layoutSubviews` keeps the size of the view. It takes no touch (`hitTest` answers `nil`, so every touch goes where MetalUI's
/// hitboxes and the container's `nativeHitTest` send it) and is no accessibility element.
@MainActor
final class UIKitOverlayMetalView: UIView {
    let surface: UIKitLayerSurface

    init(surface: UIKitLayerSurface, frame: CGRect) {
        self.surface = surface
        super.init(frame: frame)
        backgroundColor = nil
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isHidden = true
        layer.addSublayer(surface.layer)
        fitSurfaceLayer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        fitSurfaceLayer()
    }

    /// The Metal layer is the view's bounds; no implicit animation of a rotation's size change.
    private func fitSurfaceLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.layer.frame = bounds
        CATransaction.commit()
    }
}

extension UIKitWindow {
    /// The cut of this frame's overlay, or `nil` while nothing draws above the hosted views. A cut makes the overlay on first use
    /// (`ensureOverlay`); `nil` makes nothing, so a window whose views have nothing over them never holds a second drawable.
    func prepareNativeOverlay(_ cut: SceneCut?) -> SceneCut? {
        guard let cut else { return nil }
        ensureOverlay()
        return nativeViews.overlaySurface == nil ? nil : cut
    }

    /// Shows or hides the overlay view in the transaction the frame's pixels land in, and only when the state changed.
    func applyNativeOverlayVisibility(_ visible: Bool) {
        guard let overlay = nativeViews.overlayView, overlay.isHidden == visible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overlay.isHidden = !visible
        CATransaction.commit()
    }

    /// Nothing to prepare ahead of the first split frame: the overlay is made by it, so a hosted view with nothing over it costs
    /// nothing (spec §9, §13).
    func prepareNativeOverlayIfNeeded() {}

    /// Makes the overlay view and its surface on the first split frame: directly above the container (so below the stage-2 text input
    /// view, the keyboard probe and a menu anchor, which were inserted above it, spec §6.1), the host's bounds, its surface sized as
    /// the host's drawable and handed to the renderer as its second surface. The renderer's idle release removes both again.
    private func ensureOverlay() {
        guard nativeViews.overlayView == nil, let container = nativeViews.container else { return }
        let surface = UIKitLayerSurface(device: windowRenderer.renderer.device)
        surface.applicationExistsOverride = self.surface.applicationExistsOverride   // `UR-F`: the same stand-in as the primary surface
        let bounds = hostView.bounds.size
        let scale = CGFloat(scaleFactor)
        surface.resize(pixelSize: CGSize(width: max(bounds.width * scale, 1), height: max(bounds.height * scale, 1)), scaleFactor: scale)
        let view = UIKitOverlayMetalView(surface: surface, frame: hostView.bounds)
        hostView.insertSubview(view, aboveSubview: container)
        nativeViews.overlayView = view
        nativeViews.overlaySurface = surface
        windowRenderer.overlaySurface = surface
        windowRenderer.onOverlayReleased = { [weak self] in
            self?.nativeViews.overlayView?.removeFromSuperview()
            self?.nativeViews.overlayView = nil
            self?.nativeViews.overlaySurface = nil
        }
    }
}
#endif
