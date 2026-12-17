#if canImport(UIKit)
import UIKit
import MetalUICore
import MetalUIPlatform

/// The keyboard's overlap with the window, read from a view pinned to its layout guide (`UT-H`, spec L8). Task 4 writes it; Task 1
/// holds the signatures and a keyboard that is never up.
@MainActor
final class UIKitKeyboardTracker {
    var onChange: (() -> Void)?

    init(host: UIView) {}

    var overlap: KeyboardOverlap { KeyboardOverlap(height: Pixels(0), isMoving: false) }
}
#endif
