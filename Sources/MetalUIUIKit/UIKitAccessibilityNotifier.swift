#if canImport(UIKit)
import UIKit
import QuartzCore
import MetalUICore
import MetalUIPlatform

/// Decides what to post after a publish (`UV-E`). A stub until Task 5B: it posts nothing.
@MainActor
final class UIKitAccessibilityNotifier {
    var now: () -> Double = { CACurrentMediaTime() }
    var after: (Double, @escaping @MainActor () -> Void) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { work() } }
    }
    private let poster: any UIKitAccessibilityPosting

    init(poster: any UIKitAccessibilityPosting) { self.poster = poster }

    func clientDidRead() {}
    func treeDidChange(from old: AccessibilityTree, to new: AccessibilityTree, bridge: UIKitAccessibilityBridge) {}
    /// After a publish that only moved things: a pending page or reveal.
    func geometryDidChange() {}
    /// Posts at the next publish.
    func pageDidScroll(_ status: AccessibilityScrollStatus) {}
    func revealDidScroll() {}
    func clientAskedForFocus(_ id: AccessibilityNodeID) {}
}
#endif
