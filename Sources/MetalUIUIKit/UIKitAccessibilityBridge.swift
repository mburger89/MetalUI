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
    /// The core's client for a text node that is not focused, for reading it by line (`UV-F`); set by `Window`.
    var onTextClient: ((AccessibilityNodeID) -> (any TextInputClient)?)?
    /// Whether the keyboard is up; the window sets it with its keyboard tracker. A focused field is then left to stage 2's reveal (`UV-F`).
    var keyboardIsUp: () -> Bool = { false }
    /// The key whose object was last the text input view, so a change of object is told (`UV-F`).
    private var lastVendedTextKey: TouchAccessibilityKey?
    /// Set by the first trigger and never cleared (`AB-B`).
    private(set) var isActive = false
    private var activationIsPending = false

    private(set) var tree = AccessibilityTree.empty
    /// The hosted view for a token when it is shown: its wrapper not hidden and in a window (`NV-I`, `UR-I`). Set by `UIKitWindow`
    /// from its wrappers; nil answers nothing, so a window that hosts no view reads one empty dictionary.
    var nativeView: (NativeViewToken) -> UIView? = { _ in nil }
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
            if isActive { lastVendedTextKey = currentVendedTextKey() }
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
        syncNativeLabels()
        notifier.treeDidChange(from: old, to: new, bridge: self)
        lastVendedTextKey = isActive ? currentVendedTextKey() : nil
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

    func rootElements() -> [Any] { map.roots.map { object(for: $0) } }

    // MARK: The focused text (`UV-F`)

    /// The object UIKit is given for `key`: the text input view while it stands for the focused field, else the element. The element
    /// is kept either way, so a blur gives it back and the view reads its properties from it.
    func object(for key: TouchAccessibilityKey) -> AnyObject {
        if let view = shownNativeView(for: key) {
            applyNativeLabel(of: key.id, to: view)
            return view
        }
        return vendedTextView(for: key) ?? element(for: key)
    }

    // MARK: Hosted native views (`NV-I`, `UR-I`)

    /// The hosted view a node stands for, when it is shown: a hidden or not-yet-attached view is the plain element, as on macOS.
    func shownNativeView(for key: TouchAccessibilityKey) -> UIView? {
        guard key.facet == .node, !tree.nativeViews.isEmpty, let token = tree.nativeViews[key.id] else { return nil }
        return nativeView(token)
    }

    /// The node a vended view stands for.
    private func nativeKey(of view: UIView) -> TouchAccessibilityKey? {
        for (id, token) in tree.nativeViews where nativeView(token) === view { return TouchAccessibilityKey(id) }
        return nil
    }

    /// The node's label reaches the view when it is itself an accessibility element and says something else (macOS `NV-I`, probe
    /// R10.4); a container view keeps its own children's words.
    private func applyNativeLabel(of id: AccessibilityNodeID, to view: UIView) {
        guard view.isAccessibilityElement, let label = tree.nodes[id]?.label, view.accessibilityLabel != label else { return }
        view.accessibilityLabel = label
    }

    private func syncNativeLabels() {
        for (id, token) in tree.nativeViews {
            if let view = nativeView(token) { applyNativeLabel(of: id, to: view) }
        }
    }

    /// What a point inside a hosted view hits: the view's own `hitTest` walked up to its nearest accessibility element, else the view.
    private func nativeHit(_ view: UIView, at point: CGPoint) -> UIView {
        guard let hostView, let deepest = view.hitTest(view.convert(point, from: hostView), with: nil) else { return view }
        var current: UIView? = deepest
        while let candidate = current {
            if candidate.isAccessibilityElement { return candidate }
            if candidate === view { break }
            current = candidate.superview
        }
        return view
    }

    /// The text input view when it is the object for `key`: the field has the focus, the view's client is for it and the map says it
    /// is a text element. A joined selection that spans fields reports the container's id, so no member is vended then.
    func vendedTextView(for key: TouchAccessibilityKey) -> UIKitTextInputView? {
        guard key.facet == .node, tree.focused == key.id, let view = hostView?.textInputView, let client = view.client,
              client.elementID == key.id, let item = map.item(key), item.isElement,
              !item.traits.isDisjoint(with: [.textEntry, .secureTextEntry, .textArea]) else { return nil }
        return view
    }

    /// The key the view stands for now, nil when it is not vended.
    func vendedKey(of view: UIKitTextInputView) -> TouchAccessibilityKey? {
        guard let focused = tree.focused else { return nil }
        let key = TouchAccessibilityKey(focused)
        return vendedTextView(for: key) === view ? key : nil
    }

    private func currentVendedTextKey() -> TouchAccessibilityKey? {
        guard let view = hostView?.textInputView else { return nil }
        return vendedKey(of: view)
    }

    /// The key an object UIKit handed back stands for: an element's own, or the text input view's.
    func key(of object: Any) -> TouchAccessibilityKey? {
        if let element = object as? UIKitAccessibilityElement { return element.key }
        if let view = object as? UIKitTextInputView { return vendedKey(of: view) }
        if let view = object as? UIView { return nativeKey(of: view) }
        return nil
    }

    /// The text input view took or lost its document: the object for the focused field changed hands, which is a focus move
    /// (`UV-F`). Nothing runs while no client is there.
    func textClientDidChange() {
        guard isActive else { return }
        let now = currentVendedTextKey()
        let before = lastVendedTextKey
        guard now != before else { return }
        lastVendedTextKey = now
        if let now {
            notifier.textObjectDidChange(to: object(for: now))
        } else if let before, hostView?.textInputView?.client == nil, map.item(before) != nil {
            notifier.textObjectDidChange(to: element(for: before))   // a blur: the cursor goes back to the plain element
        }
    }

    /// A window point from a screen point, for a point VoiceOver gives; the window's origin on the screen is a translation.
    func windowPoint(fromScreen point: CGPoint) -> CGPoint {
        guard let hostView else { return point }
        let origin = convertToScreen(CGRect(origin: .zero, size: .zero), hostView).origin
        return CGPoint(x: point.x - origin.x, y: point.y - origin.y)
    }

    func screenRect(fromWindow rect: CGRect) -> CGRect {
        guard let hostView, hostView.window != nil else { return .zero }
        return convertToScreen(rect, hostView)
    }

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
            if let view = shownNativeView(for: TouchAccessibilityKey(current)) {
                applyNativeLabel(of: current, to: view)
                return nativeHit(view, at: point)
            }
            for facet in [TouchAccessibilityKey.Facet.node, .itself] {
                let key = TouchAccessibilityKey(current, facet)
                if let item = map.item(key), item.isElement { return object(for: key) }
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
        if keyboardIsUp(), vendedTextView(for: key) != nil {
            UIKitAccessibilityTrace.log("REVEAL left to the keyboard's own for \(key.id.base)")
            return   // stage 2's reveal (`TextReveal.swift`) keeps the field above the keyboard; two scrolls would fight (`UV-F`)
        }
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

    var onAccessibilityTextClient: ((AccessibilityNodeID) -> (any TextInputClient)?)? {
        get { accessibilityBridge.onTextClient }
        set { accessibilityBridge.onTextClient = newValue }
    }
}
#endif
