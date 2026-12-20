#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

// iOS stage 2, `UT-A` (record 507): `UIKitWindow` as a `TextInputHosting`. The view and the keyboard tracker are made the first time
// a text is focused, so a window with no text focus holds neither and does no work for either.

/// What a `UIKitWindow` keeps for text input; a class so `UIKitWindow` itself gains one stored property.
@MainActor
final class UIKitTextInputState {
    /// The one view that is first responder while text is focused.
    var view: UIKitTextInputView?
    /// The keyboard's height.
    var tracker: UIKitKeyboardTracker?
    var onKeyboardOverlapChange: (() -> Void)?
}

extension UIKitWindow: TextInputHosting {
    var hostsTextInput: Bool { true }

    /// The view that is first responder for the focused text, or nil before the first focus. Stage 4 publishes it as the field's
    /// accessibility element; it is created with `isAccessibilityElement = false`.
    var textInputView: UIKitTextInputView? { textInput.view }

    func setTextInputClient(_ client: (any TextInputClient)?) {
        let view: UIKitTextInputView
        if let existing = textInput.view {
            view = existing
        } else if client != nil {
            view = UIKitTextInputView(host: hostView)
            hostView.addSubview(view)
            textInput.view = view
            hostView.textInputView = view
            accessibilityBridge.keyboardIsUp = { [weak self] in (self?.textInput.tracker?.overlap.height.value ?? 0) > 0 }
        } else {
            return
        }
        if client != nil { ensureKeyboardTracker() }
        view.setClient(client)
        hostView.accessibilityBridge?.textClientDidChange()   // `UV-F`: a change of object is a focus move; nothing runs without a client
    }

    /// Makes the keyboard tracker once: by the first text focus, or by the first hosted view that can raise the keyboard (`UR-H`).
    func ensureKeyboardTracker() {
        guard textInput.tracker == nil else { return }
        let tracker = UIKitKeyboardTracker(host: hostView)
        tracker.onChange = { [weak self] in self?.textInput.onKeyboardOverlapChange?() }
        textInput.tracker = tracker
    }

    func textInputClientDidChange(_ change: TextInputChange) {
        textInput.view?.clientDidChange(change)
    }

    var keyboardOverlap: KeyboardOverlap {
        textInput.tracker?.overlap ?? KeyboardOverlap(height: Pixels(0), isMoving: false)
    }

    var onKeyboardOverlapChange: (() -> Void)? {
        get { textInput.onKeyboardOverlapChange }
        set { textInput.onKeyboardOverlapChange = newValue }
    }
}
#endif
