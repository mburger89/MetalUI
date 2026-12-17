#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// The host view as an accessibility container (`UV-A`, `UV-C`). Each read of the elements is also the signal that a client
/// exists, so it activates the window and answers from the bridge; nothing here runs while nobody reads (V1, V8).
extension UIKitHostView {
    override var accessibilityElements: [Any]? {
        get {
            guard let bridge = accessibilityBridge else { return nil }
            bridge.clientDidRead()
            return bridge.rootElements()
        }
        set {}
    }

    override func accessibilityElementCount() -> Int {
        guard let bridge = accessibilityBridge else { return 0 }
        bridge.clientDidRead()
        return bridge.rootElements().count
    }

    override func accessibilityElement(at index: Int) -> Any? {
        guard let bridge = accessibilityBridge else { return nil }
        bridge.clientDidRead()
        let roots = bridge.rootElements()
        return roots.indices.contains(index) ? roots[index] : nil
    }

    override func index(ofAccessibilityElement element: Any) -> Int {
        guard let bridge = accessibilityBridge else { return NSNotFound }
        bridge.clientDidRead()
        guard let element = element as? UIKitAccessibilityElement else { return NSNotFound }
        return bridge.rootElements().firstIndex { ($0 as? UIKitAccessibilityElement) === element } ?? NSNotFound
    }

    override var automationElements: [Any]? {
        get {
            guard let bridge = accessibilityBridge else { return nil }
            bridge.clientDidRead()
            return bridge.rootElements()
        }
        set {}
    }

    override func accessibilityHitTest(_ point: CGPoint, event: UIEvent?) -> Any? {
        guard let bridge = accessibilityBridge else { return super.accessibilityHitTest(point, event: event) }
        bridge.clientDidRead()
        return bridge.hitTest(point)
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        accessibilityBridge?.scroll(nil, direction) ?? false
    }

    override func accessibilityPerformEscape() -> Bool {
        accessibilityBridge?.performEscape() ?? false
    }
}
#endif
