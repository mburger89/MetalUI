#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// Which hardware keys UIKit gets while the text view is first responder (`UT-F`). Task 4 writes it; Task 1 holds the signatures
/// and the answer that changes nothing: every press goes to UIKit.
@MainActor
final class UIKitTextKeyRouter {
    private unowned let host: UIKitHostView

    init(host: UIKitHostView) {
        self.host = host
    }

    /// Returns the presses UIKit must get (`super`); the rest were taken.
    func began(_ presses: Set<UIPress>, client: any TextInputClient) -> Set<UIPress> { presses }

    func ended(_ presses: Set<UIPress>) -> Set<UIPress> { presses }

    func cancelled(_ presses: Set<UIPress>) {}
}
#endif
