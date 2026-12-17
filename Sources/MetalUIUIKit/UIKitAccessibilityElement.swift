#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// One accessibility element of the window: a node or a container's self element (`UV-C`). It holds no data; Task 5A
/// answers every property from the bridge's current map and geometry.
@MainActor
final class UIKitAccessibilityElement: UIAccessibilityElement {
    let key: TouchAccessibilityKey
    private weak var bridge: UIKitAccessibilityBridge?
    private(set) var isDetached = false

    init(key: TouchAccessibilityKey, bridge: UIKitAccessibilityBridge) {
        self.key = key
        self.bridge = bridge
        super.init(accessibilityContainer: bridge.hostView as Any)
    }

    /// The node left the tree: the object stays valid for whoever holds it and answers nothing (`UV-C`).
    func detach() { isDetached = true }
}
#endif
