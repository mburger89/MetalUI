#if canImport(UIKit)
import UIKit
import QuartzCore
import MetalUICore
import MetalUIPlatform

/// Whether a client the system announces (VoiceOver, Switch Control) is running. A protocol so a test can drive it.
@MainActor protocol UIKitAccessibilityClientSignal: AnyObject {
    /// VoiceOver or Switch Control.
    var isClientRunning: Bool { get }
    func observe(_ handler: @escaping @MainActor () -> Void)
}

@MainActor protocol UIKitAccessibilityPosting: AnyObject {
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?)
}

/// The system's signal: the two status notifications, observed once and removed with the object.
@MainActor final class UIKitSystemAccessibilitySignal: UIKitAccessibilityClientSignal {
    private final class Tokens: @unchecked Sendable {
        var tokens: [any NSObjectProtocol] = []
        deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
    }
    private let bag = Tokens()

    var isClientRunning: Bool { UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning }

    func observe(_ handler: @escaping @MainActor () -> Void) {
        for name in [UIAccessibility.voiceOverStatusDidChangeNotification, UIAccessibility.switchControlStatusDidChangeNotification] {
            bag.tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { handler() }
            })
        }
    }
}

@MainActor final class UIKitSystemAccessibilityPoster: UIKitAccessibilityPosting {
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?) {
        UIAccessibility.post(notification: notification, argument: argument)
    }
}

/// Owns activation, the current tree, its map and the vended elements for one window (`UV-A`, `UV-C`).
///
/// **Nothing runs while no client is there:** the bridge is a weak reference, two observers and these fields until the first
/// read or a running client activates it; `WindowAccessibility` builds no tree before that, so no publish arrives.
@MainActor final class UIKitAccessibilityBridge {
    private(set) weak var hostView: UIKitHostView?
    let notifier: UIKitAccessibilityNotifier
    private let signal: any UIKitAccessibilityClientSignal

    /// The window's request handler. **Assigning it delivers a waiting activation, once** (`AB-B`): a running client reports
    /// inside `UIKitWindow.init`, before `Window.init` assigns this.
    var onRequest: ((MetalUIPlatform.AccessibilityRequest) -> Bool)? {
        didSet {
            guard activationIsPending, let onRequest else { return }
            activationIsPending = false
            _ = onRequest(.activate)
        }
    }
    var onScroll: ((AccessibilityScrollRequest) -> AccessibilityScrollStatus?)?
    /// Set by the first trigger and never cleared (`AB-B`).
    private(set) var isActive = false
    private var activationIsPending = false

    private(set) var tree = AccessibilityTree.empty
    private var cachedMap: TouchAccessibilityMap?
    private var cachedTreeParents: [AccessibilityNodeID: AccessibilityNodeID]?
    private var elements: [TouchAccessibilityKey: UIKitAccessibilityElement] = [:]
    /// Window rectangle to screen rectangle, asked at every read; a test replaces it, since a window outside a scene converts nothing.
    var convertToScreen: (CGRect, UIView) -> CGRect = { UIAccessibility.convertToScreenCoordinates($0, in: $1) }
    private(set) var mapBuildCount = 0, createdElementCount = 0, publishCount = 0

    /// Built on the first read after a structural publish.
    var map: TouchAccessibilityMap {
        if let cachedMap { return cachedMap }
        let built = TouchAccessibilityMap(tree)
        mapBuildCount += 1
        cachedMap = built
        return built
    }

    init(hostView: UIKitHostView, signal: any UIKitAccessibilityClientSignal, poster: any UIKitAccessibilityPosting) {
        self.hostView = hostView
        self.signal = signal
        notifier = UIKitAccessibilityNotifier(poster: poster)
        signal.observe { [weak self] in
            guard let self, self.signal.isClientRunning else { return }
            self.activate()
        }
        if signal.isClientRunning { activate() }
    }

    /// The system's signal and poster.
    convenience init(hostView: UIKitHostView) {
        self.init(hostView: hostView, signal: UIKitSystemAccessibilitySignal(), poster: UIKitSystemAccessibilityPoster())
    }

    /// Sends `.activate` once, now if the window's handler is installed, else on its assignment.
    private func activate() {
        guard !isActive else { return }
        isActive = true
        if let onRequest { _ = onRequest(.activate) } else { activationIsPending = true }
    }

    /// Every read of the host view's elements starts here: a client exists (`UV-A` signal 2).
    func clientDidRead() {
        activate()
        notifier.clientDidRead()
    }

    func publish(_ new: AccessibilityTree) {
        publishCount += 1
        let old = tree
        tree = new
        guard !old.hasSameStructure(as: new) else {
            notifier.geometryDidChange()
            return
        }
        cachedMap = nil
        cachedTreeParents = nil
        if !elements.isEmpty {
            let fresh = map
            for key in elements.keys where fresh.item(key) == nil {
                elements[key]?.detach()
                elements[key] = nil
            }
        }
        notifier.treeDidChange(from: old, to: new, bridge: self)
    }

    func setMapForTesting(_ map: TouchAccessibilityMap, tree: AccessibilityTree) {
        self.tree = tree
        cachedMap = map
        cachedTreeParents = nil
    }

    /// Makes and keeps the key's object (`UV-C`).
    func element(for key: TouchAccessibilityKey) -> UIKitAccessibilityElement {
        if let existing = elements[key] { return existing }
        let made = UIKitAccessibilityElement.make(key: key, bridge: self)
        elements[key] = made
        createdElementCount += 1
        return made
    }

    func existingElement(for key: TouchAccessibilityKey) -> UIKitAccessibilityElement? { elements[key] }

    func rootElements() -> [Any] { map.roots.map { element(for: $0) } }

    // MARK: Geometry

    /// The greatest `(layer, order)` whose visible frame contains `point`, then up to the nearest element (`AB-W`, `UV-C`).
    func hitTest(_ point: CGPoint) -> Any? {
        let x = Float(point.x), y = Float(point.y)
        var best: (id: AccessibilityNodeID, layer: Int, order: Int)?
        for (id, geometry) in tree.geometry {
            let visible = geometry.visibleFrame
            guard x >= visible.origin.x.value, x < visible.origin.x.value + visible.size.width.value,
                  y >= visible.origin.y.value, y < visible.origin.y.value + visible.size.height.value else { continue }
            if let current = best, (current.layer, current.order) >= (geometry.layer, geometry.order) { continue }
            best = (id, geometry.layer, geometry.order)
        }
        guard let best else { return nil }
        let map = self.map
        var id: AccessibilityNodeID? = best.id
        while let current = id {
            for facet in [TouchAccessibilityKey.Facet.node, .itself] {
                let key = TouchAccessibilityKey(current, facet)
                if let item = map.item(key), item.isElement { return element(for: key) }
            }
            id = treeParents[current]
        }
        return nil
    }

    private var treeParents: [AccessibilityNodeID: AccessibilityNodeID] {
        if let cachedTreeParents { return cachedTreeParents }
        var parents: [AccessibilityNodeID: AccessibilityNodeID] = [:]
        for (id, node) in tree.nodes { for child in node.children { parents[child] = id } }
        cachedTreeParents = parents
        return parents
    }

    /// The node's unclipped frame in screen coordinates **now** (`AB-E`); zero without a window.
    func screenFrame(of key: TouchAccessibilityKey) -> CGRect {
        guard let hostView, hostView.window != nil, let geometry = tree.geometry[key.id] else { return .zero }
        return convertToScreen(Self.rect(geometry.frame), hostView)
    }

    /// The centre of the visible part, so a simulated touch lands on what shows; the frame's centre when nothing does.
    func activationPoint(of key: TouchAccessibilityKey) -> CGPoint {
        guard let hostView, hostView.window != nil, let geometry = tree.geometry[key.id] else { return .zero }
        let visible = Self.rect(geometry.visibleFrame)
        let chosen = visible.isEmpty ? Self.rect(geometry.frame) : visible
        let centre = CGRect(x: chosen.midX, y: chosen.midY, width: 0, height: 0)
        return convertToScreen(centre, hostView).origin
    }

    private static func rect(_ bounds: Bounds<Pixels>) -> CGRect {
        CGRect(x: CGFloat(bounds.origin.x.value), y: CGFloat(bounds.origin.y.value),
               width: CGFloat(bounds.size.width.value), height: CGFloat(bounds.size.height.value))
    }

    // MARK: Requests

    @discardableResult func send(_ request: MetalUIPlatform.AccessibilityRequest) -> Bool { onRequest?(request) ?? false }

    /// VoiceOver's focus arrived: the core brings the element on screen (`UV-D`).
    func reveal(_ key: TouchAccessibilityKey) {
        guard onScroll?(.reveal(key.id)) != nil else { return }
        UIKitAccessibilityTrace.log("REVEAL moved the page for \(key.id.base)")
        notifier.revealDidScroll()
    }

    /// UIKit's direction as the side of the content wanted (V12); false at the end, so VoiceOver tries the parent.
    func scroll(_ key: TouchAccessibilityKey?, _ direction: UIAccessibilityScrollDirection) -> Bool {
        let sides: [AccessibilityScrollSide]
        switch direction {
        case .down: sides = [.below]
        case .up: sides = [.above]
        case .left: sides = [.right]
        case .right: sides = [.left]
        case .next: sides = [.below, .right]
        case .previous: sides = [.above, .left]
        @unknown default: sides = []
        }
        for side in sides {
            if let status = onScroll?(.page(key?.id, side)) {
                UIKitAccessibilityTrace.log("SCROLL \(direction.rawValue) \(side) -> page \(status.page) of \(status.pageCount) offset \(status.offset)")
                notifier.pageDidScroll(status)
                return true
            }
        }
        UIKitAccessibilityTrace.log("SCROLL \(direction.rawValue) -> false")
        return false
    }

    /// Escape, down then up, through the window's input; the answer is whether the key went down handled (`UV-D`).
    func performEscape() -> Bool {
        guard let onInput = hostView?.onInput else { return false }
        let time = CACurrentMediaTime()
        let event = KeyEvent(charactersIgnoringModifiers: "\u{1B}", characters: "\u{1B}", timestamp: time)
        let handled = onInput(.keyDown(event))
        _ = onInput(.keyUp(event))
        UIKitAccessibilityTrace.log("ESCAPE -> \(handled)")
        return handled
    }
}

extension UIKitWindow: AccessibilityScrollHosting {
    var onAccessibilityScroll: ((AccessibilityScrollRequest) -> AccessibilityScrollStatus?)? {
        get { accessibilityBridge.onScroll }
        set { accessibilityBridge.onScroll = newValue }
    }
}
#endif
