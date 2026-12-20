#if canImport(UIKit)
import UIKit
import MetalUIPlatform

// First responder, focus and hardware keys for hosted views (`UR-H`, `NV-H` on UIKit, spec §10). iOS has no public
// `UIWindow.firstResponder`, so the window asks for it with `UIApplication.sendAction(_:to: nil, ...)` (delivered to the first
// responder), and only when a signal says it may have changed and only while a view is attached.

/// Where `metaluiReportFirstResponder(_:)` records the responder it reached.
@MainActor
private final class FirstResponderBox {
    static let shared = FirstResponderBox()
    weak var responder: UIResponder?
}

extension UIResponder {
    /// The action `currentFirstResponder()` sends to `nil`: the first responder records itself.
    @MainActor @objc func metaluiReportFirstResponder(_ sender: Any?) {
        FirstResponderBox.shared.responder = self
    }
}

@MainActor
func currentFirstResponder() -> UIResponder? {
    FirstResponderBox.shared.responder = nil
    UIApplication.shared.sendAction(#selector(UIResponder.metaluiReportFirstResponder(_:)), to: nil, from: nil, for: nil)
    return FirstResponderBox.shared.responder
}

/// Whether `view` or a descendant can become first responder (the same rule the core asked at make and update).
@MainActor
func viewHasResponder(_ view: UIView) -> Bool {
    view.canBecomeFirstResponder || view.subviews.contains { viewHasResponder($0) }
}

extension UIKitWindow {
    /// The token of the hosted view `responder` is in: a view walks `superview`, any other responder `next`, up to a wrapper.
    func hostedToken(for responder: UIResponder?) -> NativeViewToken? {
        var current = responder
        while let r = current {
            if let clip = r as? UIKitHostedViewClip { return clip.token }
            if r === nativeViews.container || r === hostView { return nil }
            current = (r as? UIView)?.superview ?? r.next
        }
        return nil
    }

    /// Called by the first `attachNativeView`: observes what can change the first responder. A window that hosts no view never
    /// gets here, so it observes nothing.
    func installNativeFocusObservers() {
        guard nativeViews.observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UITextField.textDidBeginEditingNotification, UITextField.textDidEndEditingNotification,
            UITextView.textDidBeginEditingNotification, UITextView.textDidEndEditingNotification,
            UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification
        ]
        for name in names {
            nativeViews.observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    // An end of editing is posted while the old responder may still be recorded: settle on the next turn too.
                    self.reportFirstResponder()
                    if name == UITextField.textDidEndEditingNotification || name == UITextView.textDidEndEditingNotification
                        || name == UIResponder.keyboardWillHideNotification {
                        DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.reportFirstResponder() } }
                    }
                }
            })
        }
        hostView.hostedResponderIsActive = { [weak self] in self?.hostedResponderIsActive ?? false }
        hostView.onHostedTab = { [weak self] direction in self?.nativeViews.pendingTabDirection = direction }
        nativeViews.scrollTouchEnded = { [weak self] in self?.reportFirstResponder() }
    }

    /// Compares the first responder with the focused hosted view and reports a change once (`entered` or `left`). Idempotent: a
    /// second call with the same responder changes and sends nothing, so it never loops with the core's reconcile.
    /// `known` is a responder that just took focus, for a window that is not the key window (the action would not reach it).
    func reportFirstResponder(known: UIResponder? = nil) {
        guard nativeViews.container != nil else { return }
        let now = hostedToken(for: known ?? currentFirstResponder() ?? heldByAHostedView())
        guard now != nativeViews.focusToken else { return }
        let old = nativeViews.focusToken
        nativeViews.focusToken = now
        let direction = nativeViews.pendingTabDirection ?? .direct
        nativeViews.pendingTabDirection = nil
        if let now {
            nativeViews.onNativeFocus?(.entered(now))
        } else if let old {
            nativeViews.onNativeFocus?(.left(old, direction))
        }
    }

    /// The responder inside a hosted subtree, found by walking it: the answer for a window that is not the key window, where the
    /// action sent to `nil` does not reach (an inactive Stage Manager window, a test's unscened window).
    private func heldByAHostedView() -> UIResponder? {
        func holder(_ view: UIView) -> UIView? {
            if view.isFirstResponder { return view }
            for sub in view.subviews { if let found = holder(sub) { return found } }
            return nil
        }
        for clip in nativeViews.clips.values { if let found = holder(clip.hosted) { return found } }
        return nil
    }

    /// Test seam: asks again.
    func reportFirstResponderForTesting() { reportFirstResponder() }

    /// The first (or last) descendant of `view`, itself included, that can become first responder.
    private func responderDescendant(of view: UIView, last: Bool) -> UIView? {
        if view.canBecomeFirstResponder { return view }
        for sub in (last ? view.subviews.reversed() : view.subviews) {
            if let found = responderDescendant(of: sub, last: last) { return found }
        }
        return nil
    }

    /// Makes the hosted view (or its first, for `backward` last, descendant that can) first responder; `false` when none takes it.
    func focusHostedView(token: NativeViewToken, direction: NativeFocusDirection) -> Bool {
        guard let clip = nativeViews.clips[token], !clip.isHidden, clip.window != nil else { return false }
        if nativeViews.focusToken == token { return true }
        guard let target = responderDescendant(of: clip.hosted, last: direction == .backward),
              target.becomeFirstResponder() else { return false }
        reportFirstResponder(known: target)
        return nativeViews.focusToken == token
    }

    /// Takes the first responder back to the host view so hardware keys return to MetalUI, unless a MetalUI text element holds or
    /// is about to hold it (then the hosted view already resigned and the keyboard stays up). The focus token is cleared first, so
    /// the notifications this causes find nothing changed.
    func resignHostedFocus() {
        guard nativeViews.focusToken != nil else { return }
        nativeViews.focusToken = nil
        nativeViews.pendingTabDirection = nil
        if textInput.view?.isFirstResponder == true { return }
        _ = hostView.becomeFirstResponder()
    }

    /// Whether a hosted view holds the first responder and the stage-2 text input view does not.
    var hostedResponderIsActive: Bool {
        nativeViews.focusToken != nil && textInput.view?.isFirstResponder != true
    }

    /// Makes the keyboard tracker for a view that can raise the keyboard, before its first `willShow` (spec §10.3).
    func noteAttachedNativeView(_ view: UIView) {
        if viewHasResponder(view) { ensureKeyboardTracker() }
    }
}
#endif
