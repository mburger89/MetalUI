#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// What a sheet or alert a `UIKitWindow` began holds until it answers (ruling `UK-I`).
@MainActor
final class UIKitPresentation {
    /// The view controller shown (the picker or the alert).
    let controller: UIViewController
    /// Keeps the picker's delegate alive (`UIDocumentPickerViewController.delegate` is weak).
    let retained: AnyObject?
    /// Set by `dismissPresentation(token:)`: the completion that follows answers nothing.
    var isSuppressed = false
    /// A temporary directory the presentation made (a save dialog's export source), removed with it.
    let temporaryDirectory: URL?

    init(controller: UIViewController, retained: AnyObject? = nil, temporaryDirectory: URL? = nil) {
        self.controller = controller
        self.retained = retained
        self.temporaryDirectory = temporaryDirectory
    }
}

/// The state the platform-service extensions of `UIKitWindow` keep (ruling `UK-I`): one stored
/// property on the window, so the services live in their own files.
@MainActor
final class UIKitServiceState {
    /// Presentations shown and not yet answered, by request token.
    var presentations: [Int: UIKitPresentation] = [:]
    /// The pasteboard the clipboard members use; a test may set a private one.
    var pasteboard: UIPasteboard = .general
    /// What `setClipboardChangeHandler(_:)` installed.
    var clipboardChangeHandler: (@MainActor () -> Void)?
    /// The pasteboard's `changeCount` the handler last saw.
    var lastClipboardChangeCount = 0
    /// Whether the window is inside its own pasteboard write.
    var isWritingClipboard = false
    /// The `UIPasteboard.changedNotification` observer.
    var clipboardObserver: (any NSObjectProtocol)?
}

extension UIKitWindow {
    /// The view controller a sheet or alert is presented from: the window's root view controller, else
    /// the host view's own controller, then the topmost controller already presented over it is not
    /// used (one presentation at a time, as AppKit's one sheet). `nil` when the view is in no window.
    func presentingController() -> UIViewController? {
        if let root = hostView.window?.rootViewController { return root }
        var responder: UIResponder? = hostView
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller }
            responder = next
        }
        return nil
    }

    /// Queues `event` onto `onInput` for after UIKit's completion handler returns (`SV-B` item 2), in
    /// every run-loop mode; nothing when the presentation was dismissed.
    func answerPresentation(token: Int, _ event: @escaping @MainActor () -> InputEvent) {
        let presentation = services.presentations.removeValue(forKey: token)
        if let directory = presentation?.temporaryDirectory { try? FileManager.default.removeItem(at: directory) }
        guard let presentation, !presentation.isSuppressed else { return }
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated { _ = self?.onInput?(event()) }
        }
    }

    /// Dismisses the presentation `token` names and suppresses its answer. Nothing when it names nothing shown.
    func dismissPresentation(token: Int) {
        guard let presentation = services.presentations[token] else { return }
        presentation.isSuppressed = true
        presentation.controller.dismiss(animated: true)
        services.presentations[token] = nil
        if let directory = presentation.temporaryDirectory { try? FileManager.default.removeItem(at: directory) }
    }
}
#endif
