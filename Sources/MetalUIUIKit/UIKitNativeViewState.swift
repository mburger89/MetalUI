#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

// iOS stage 5, `UR-D` (native view hosting on UIKit, `docs/superpowers/specs/2026-12-20-ios-stage5-native-views.md` §3): everything the
// stage keeps for a window, behind the one stored property `UIKitWindow.nativeViews` (the stage 2 pattern, `UIKitTextInputState`).
// Every field is `nil` or empty until the first hosted view is attached, so a window that hosts none holds and does nothing.

/// What a `UIKitWindow` keeps for hosted native views; a class so `UIKitWindow` itself gains one stored property.
@MainActor
final class UIKitNativeViewState {
    /// The container of every wrapper, made by the first `attachNativeView`.
    var container: UIKitHostedViewsContainer?
    /// One wrapper per hosted view.
    var clips: [NativeViewToken: UIKitHostedViewClip] = [:]
    /// The overlay view and its surface (the split, L4).
    var overlayView: UIView?
    var overlaySurface: UIKitLayerSurface?
    /// The press-delay and scroll recognizers (touch arbitration, L5).
    var delayRecognizer: UIGestureRecognizer?
    var scrollRecognizer: UIGestureRecognizer?
    /// The touch arbiter both recognizers feed, their delegate, and the delegate of the host view's trackpad pan (L5).
    var touchArbiter: UIKitNativeTouchArbiter?
    var touchHandler: AnyObject?
    var trackpadHandler: AnyObject?
    /// The window's side of the touch seam, stored by `Window.installNativeViewHost()` (`NativeTouchHosting`).
    var onNativeTouch: (@MainActor (TouchEvent) -> NativeTouchVerdict)?
    var isNativeViewInsideScroller: (@MainActor (NativeViewToken) -> Bool)?
    /// The hosted view that holds the first responder (focus, L6) and the observers L6 installs.
    var focusToken: NativeViewToken?
    var observers: [any NSObjectProtocol] = []
    /// The direction of a hardware Tab that moved focus out of a hosted view, until the report that follows consumes it.
    var pendingTabDirection: NativeFocusDirection?
    /// Called when a touch the scroll recognizer saw ends (a tap into a web page may have moved the first responder); set by L6.
    var scrollTouchEnded: (@MainActor () -> Void)?
    /// The window's side of the seam, stored here by `Window.installNativeViewHost()` and read by the container (`UR-D`).
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)?
    var onNativeFocus: (@MainActor (NativeFocusEvent) -> Void)?
    var onNativeKeyEquivalent: (@MainActor (KeyEvent) -> Bool)?
    var onNativeIntrinsicSizeChange: (@MainActor () -> Void)?
    /// How many placement lists `applyNativePlacements` has applied — test observability (`aStaticHostedViewIdlesOnUIKit`).
    var placementApplications = 0

    /// Whether nothing has been made or installed: true for a window that never hosted a view (the platform closures
    /// `Window` stores at its init are not state of the stage).
    var isPristine: Bool {
        container == nil && clips.isEmpty && overlayView == nil && overlaySurface == nil && delayRecognizer == nil
            && scrollRecognizer == nil && touchArbiter == nil && trackpadHandler == nil && focusToken == nil && observers.isEmpty && placementApplications == 0
    }
}
#endif
