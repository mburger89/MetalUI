#if canImport(UIKit)
import UIKit
import MetalUIPlatform
import MetalUIScene

// The overlay layer above the hosted views (`UR-G`, `NV-D` on UIKit). **Stub of lane L2; lane L4 fills it.** Until then no frame is
// split, so no frame fails for want of an overlay drawable.

extension UIKitWindow {
    /// The cut of this frame's overlay, or `nil` while nothing draws above the hosted views (L4 makes the overlay surface here).
    func prepareNativeOverlay(_ cut: SceneCut?) -> SceneCut? { nil }

    /// Shows or hides the overlay view in the transaction the frame's pixels land in (L4).
    func applyNativeOverlayVisibility(_ visible: Bool) {}

    /// Made once with the first hosted view, if the overlay needs preparing ahead of the first split frame (L4).
    func prepareNativeOverlayIfNeeded() {}
}
#endif
