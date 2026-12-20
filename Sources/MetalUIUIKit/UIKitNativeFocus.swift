#if canImport(UIKit)
import UIKit
import MetalUIPlatform

// First responder, focus and hardware keys for hosted views (`UR-H`). **Stub of lane L2; lane L6 fills it.**

extension UIKitWindow {
    /// Called by the first `attachNativeView` (L6 installs the first-responder observers here).
    func installNativeFocusObservers() {}

    /// Makes the hosted view (or a descendant) first responder (L6); `false` until then.
    func focusHostedView(token: NativeViewToken, direction: NativeFocusDirection) -> Bool { false }

    /// Takes the first responder back to the host view (L6).
    func resignHostedFocus() {}
}
#endif
