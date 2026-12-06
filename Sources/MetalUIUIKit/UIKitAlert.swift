#if canImport(UIKit)
import UIKit
import MetalUIPlatform

// Alerts on UIKit (ruling `UK-I`): a `UIAlertController` presented from the window's controller. The
// pressed button's **index** is queued as `.alertResult` after the action handler returns, so
// `Window.handleAlertResult` runs the button's action before `isPresented` flips (`SV-AS`).

extension UIKitWindow {
    /// The input event a pressed button `buttonIndex` of the alert `token` answers with.
    nonisolated static func alertResultEvent(token: Int, buttonIndex: Int) -> InputEvent {
        .alertResult(AlertResultEvent(token: token, button: buttonIndex))
    }

    /// The controller for `alert`: one action per button in the seam's order; the cancel role is
    /// `.cancel` (UIKit allows one, so a second cancel button is a plain action), a destructive
    /// button `.destructive`, the default button the preferred action. The style is `.alert`, or
    /// `.actionSheet` for `PlatformAlert.style == .confirmationDialog`, anchored at the window centre by a
    /// popover (iPad requires an anchor).
    func makeAlertController(for alert: PlatformAlert) -> UIAlertController {
        let style: UIAlertController.Style = alert.style == .confirmationDialog ? .actionSheet : .alert
        let controller = UIAlertController(title: alert.title, message: alert.message, preferredStyle: style)
        var hasCancel = false
        var preferred: UIAlertAction?
        for (index, button) in alert.buttons.enumerated() {
            let actionStyle: UIAlertAction.Style
            if button.isCancel && !hasCancel {
                actionStyle = .cancel
                hasCancel = true
            } else {
                actionStyle = button.isDestructive ? .destructive : .default
            }
            let action = UIAlertAction(title: button.title, style: actionStyle) { [weak self] _ in
                self?.answerPresentation(token: alert.token) { Self.alertResultEvent(token: alert.token, buttonIndex: index) }
            }
            controller.addAction(action)
            if button.isDefault { preferred = action }
        }
        if let preferred { controller.preferredAction = preferred }
        if style == .actionSheet, let popover = controller.popoverPresentationController {
            popover.sourceView = hostView
            let bounds = hostView.bounds
            popover.sourceRect = CGRect(x: bounds.midX, y: bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        return controller
    }

    /// Shows `alert` (ruling `UK-I`); `false` while another presentation is shown or the view is in no window.
    func presentAlert(_ alert: PlatformAlert) -> Bool {
        guard let presenter = presentingController(), presenter.presentedViewController == nil,
              services.presentations.isEmpty else { return false }
        let controller = makeAlertController(for: alert)
        services.presentations[alert.token] = UIKitPresentation(controller: controller)
        presenter.present(controller, animated: true)
        return true
    }
}
#endif
