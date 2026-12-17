#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

// iOS stage 2, `UT-A` (record 507): `UIKitWindow` as a `TextInputHosting`. Task 1 holds the skeleton: the state box, the
// conformance with `hostsTextInput` **false**, and nothing behind it. Task 3 fills it in and turns the host on.

/// What a `UIKitWindow` keeps for text input; a class so `UIKitWindow` itself gains one stored property.
@MainActor
final class UIKitTextInputState {
    /// The one view that is first responder while text is focused (Task 3).
    var view: UIKitTextInputView?
    /// The keyboard's height (Task 4).
    var tracker: UIKitKeyboardTracker?
    var onKeyboardOverlapChange: (() -> Void)?
}

extension UIKitWindow: TextInputHosting {
    /// `false` until Task 3: `Window` then makes no text-input runtime for this window.
    var hostsTextInput: Bool { false }

    func setTextInputClient(_ client: (any TextInputClient)?) {}

    func textInputClientDidChange(_ change: TextInputChange) {}

    var keyboardOverlap: KeyboardOverlap {
        textInput.tracker?.overlap ?? KeyboardOverlap(height: Pixels(0), isMoving: false)
    }

    var onKeyboardOverlapChange: (() -> Void)? {
        get { textInput.onKeyboardOverlapChange }
        set { textInput.onKeyboardOverlapChange = newValue }
    }
}
#endif
