#if os(macOS)
import AppKit
import ObjectiveC
import QuartzCore
import MetalUICore
import MetalUIPlatform
import MetalUIScene

// Native `NSView` hosting on AppKit, stage 2 of record 490's design (`NV-E`, `NV-F`, `NV-G`; design
// `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md` §4.2, §4.3, §4.5): the hosted views live in a lazily made
// `HostedViewsContainer`, a sibling above `MetalHostView` inside `HostContainerView`; each sits in a `HostedViewClip` that
// carries its clip rect, corner radii and opacity (probe R4: SwiftUI puts the alpha on a wrapper superview too). A window
// that never hosts a view makes none of this.

/// One hosted view's wrapper (`NV-F`): its frame is the clip in force where the view paints (already the intersection of
/// every ancestor clip and scroll viewport), the layer masks to bounds with the clip's corner radii, `alphaValue` is the
/// painted opacity, and the user's view is its only child at its laid-out frame relative to the clip. Wrapping keeps the app's
/// own view unmutated: `masksToBounds` on the view would clip to the view, not to the ancestor clip.
@MainActor
final class HostedViewClip: NSView {
    let token: NativeViewToken
    let hosted: NSView
    /// The z rank of the last placement list: paint order among native views.
    private(set) var zRank = 0
    /// What the last `apply` was given, so an unchanged placement touches nothing.
    private(set) var applied: NativeViewPlacement?
    private var appliedScale: CGFloat = 0

    init(token: NativeViewToken, hosted: NSView) {
        self.token = token
        self.hosted = hosted
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        isHidden = true
        addSubview(hosted)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { false }

    /// What the hosted view's accessibility parent is (`NV-I`): set by the container to the bridge's answer, so the wrapper
    /// being ignored does not cut the chain. Before a client activated the bridge it is the host view.
    var accessibilityParentOfHostedView: (@MainActor (NativeViewToken) -> Any?)?

    /// The element of the native node's parent, or the host view (`NV-I`): AppKit climbs from the hosted view through this
    /// ignored wrapper by asking it for its parent, so the view's unignored-ancestor walk re-enters MetalUI's tree.
    override func accessibilityParent() -> Any? {
        mainActorAnswer(self, fallback: super.accessibilityParent()) { clip in
            clip.accessibilityParentOfHostedView?(clip.token) ?? clip.superview
        }
    }

    /// Nothing but the hosted view answers: the wrapper's own area is MetalUI's (`NV-G`).
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    /// Puts the view where the placement says (`NV-F`), in one go: the wrapper takes the clip rect, snapped to the backing grid
    /// (a web view's text blurs off it), the hosted view its laid-out frame relative to it, the layer the clip's corner radii,
    /// and `alphaValue` the opacity. A placement equal to the last one at the same scale touches nothing.
    func apply(_ placement: NativeViewPlacement, rank: Int, scale: CGFloat) {
        zRank = rank
        if applied == placement, appliedScale == scale { return }
        applied = placement
        appliedScale = scale
        let visible = placement.isVisible
        if isHidden == visible { isHidden = !visible }
        guard visible else { return }
        let frame = Self.snap(placement.frame, scale: scale)
        // The clip, or just what of the view it leaves when no corner is rounded (a window-sized wrapper per view would be a
        // window-sized masking layer for nothing; rounded corners belong to the clip's own rect).
        var clip = Self.snap(placement.clip, scale: scale)
        let rounded = [placement.clipRadii.topLeft, placement.clipRadii.topRight, placement.clipRadii.bottomRight,
                       placement.clipRadii.bottomLeft].contains { $0.value > 0 }
        if !rounded { clip = clip.intersection(frame) }
        let relative = NSRect(x: frame.minX - clip.minX, y: frame.minY - clip.minY, width: frame.width, height: frame.height)
        if self.frame != clip { self.frame = clip }
        if hosted.frame != relative { hosted.frame = relative }
        let alpha = CGFloat(placement.opacity)
        if alphaValue != alpha { alphaValue = alpha }
        applyRadii(placement.clipRadii, size: clip.size)
    }

    private func applyRadii(_ radii: Corners<Pixels>, size: NSSize) {
        guard let layer else { return }
        let limit = min(size.width, size.height) / 2
        func clamped(_ value: Pixels) -> CGFloat { min(max(CGFloat(value.value), 0), limit) }
        let corners = (tl: clamped(radii.topLeft), tr: clamped(radii.topRight),
                       br: clamped(radii.bottomRight), bl: clamped(radii.bottomLeft))
        if corners.tl == corners.tr, corners.tr == corners.br, corners.br == corners.bl {
            if layer.mask != nil { layer.mask = nil }
            if layer.cornerRadius != corners.tl { layer.cornerRadius = corners.tl }
            return
        }
        // Unequal corners: a shape mask, rebuilt only here (a change of radii or size). The path is drawn in the layer's own
        // coordinates, which are flipped relative to the view's unless AppKit flipped the geometry.
        layer.cornerRadius = 0
        let bounds = CGRect(origin: .zero, size: size)
        let flip = !layer.isGeometryFlipped
        func yy(_ value: CGFloat) -> CGFloat { flip ? bounds.height - value : value }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: corners.tl, y: yy(0)))
        path.addLine(to: CGPoint(x: bounds.width - corners.tr, y: yy(0)))
        path.addArc(tangent1End: CGPoint(x: bounds.width, y: yy(0)),
                    tangent2End: CGPoint(x: bounds.width, y: yy(corners.tr)), radius: corners.tr)
        path.addLine(to: CGPoint(x: bounds.width, y: yy(bounds.height - corners.br)))
        path.addArc(tangent1End: CGPoint(x: bounds.width, y: yy(bounds.height)),
                    tangent2End: CGPoint(x: bounds.width - corners.br, y: yy(bounds.height)), radius: corners.br)
        path.addLine(to: CGPoint(x: corners.bl, y: yy(bounds.height)))
        path.addArc(tangent1End: CGPoint(x: 0, y: yy(bounds.height)),
                    tangent2End: CGPoint(x: 0, y: yy(bounds.height - corners.bl)), radius: corners.bl)
        path.addLine(to: CGPoint(x: 0, y: yy(corners.tl)))
        path.addArc(tangent1End: CGPoint(x: 0, y: yy(0)), tangent2End: CGPoint(x: corners.tl, y: yy(0)), radius: corners.tl)
        path.closeSubpath()
        let mask = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
        mask.frame = bounds
        mask.path = path
        if layer.mask !== mask { layer.mask = mask }
    }

    /// `rect` (window points, top-left) rounded to the backing pixel grid.
    static func snap(_ rect: Bounds<Pixels>, scale: CGFloat) -> NSRect {
        func round(_ value: Float) -> CGFloat { (CGFloat(value) * scale).rounded() / scale }
        let minX = round(rect.origin.x.value), minY = round(rect.origin.y.value)
        let maxX = round(rect.origin.x.value + rect.size.width.value)
        let maxY = round(rect.origin.y.value + rect.size.height.value)
        return NSRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    /// Takes the view back out of the wrapper and the wrapper out of the container.
    func release() {
        IntrinsicSizeInvalidation.stopObserving(hosted)
        hosted.removeFromSuperview()
        removeFromSuperview()
    }
}

/// Hears a hosted view's `invalidateIntrinsicContentSize` (`NV-C`, carried from stage 1): SwiftUI re-measures when it is called,
/// and an idle MetalUI window would never learn of it. **Measured:** nothing reaches a wrapper or a window for a view with
/// `translatesAutoresizingMaskIntoConstraints == true` (the default), and pinning the view with constraints so AppKit's engine
/// reports it stops reporting as soon as the pins' priority beats the view's hugging and compression ones (they must, or the
/// frame is not ours). So the one hook is the method: `NSView.invalidateIntrinsicContentSize`'s implementation is wrapped
/// **once per process, by the first hosted view**, and calls the original first, then a handler only for a view in this table.
/// An app that hosts no view never has the method touched; an app that does pays one dictionary lookup per invalidation of any
/// view. A subclass that overrides the method and does not call `super` is not heard (its own frames still re-measure it).
@MainActor
enum IntrinsicSizeInvalidation {
    private static var handlers: [ObjectIdentifier: @MainActor () -> Void] = [:]
    private static var installed = false

    static func observe(_ view: NSView, _ handler: @escaping @MainActor () -> Void) {
        install()
        handlers[ObjectIdentifier(view)] = handler
    }

    static func stopObserving(_ view: NSView) { handlers[ObjectIdentifier(view)] = nil }

    /// How many views are observed — test observability.
    static var observedCount: Int { handlers.count }
    /// Whether the method has been wrapped — test observability (`NV-B` cost: false for a process that never hosted a view).
    static var isInstalled: Bool { installed }

    private static func install() {
        guard !installed else { return }
        installed = true
        let selector = #selector(NSView.invalidateIntrinsicContentSize)
        guard let method = class_getInstanceMethod(NSView.self, selector) else { return }
        typealias Original = @convention(c) (AnyObject, Selector) -> Void
        let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
        let wrapped: @convention(block) (AnyObject) -> Void = { view in
            original(view, selector)
            guard Thread.isMainThread, let view = view as? NSView else { return }
            MainActor.assumeIsolated { handlers[ObjectIdentifier(view)]?() }
        }
        method_setImplementation(method, imp_implementationWithBlock(wrapped))
    }
}

/// The lazily made container of every hosted view's wrapper, a sibling above `MetalHostView` (`NV-G`, `WB-I` amended).
/// Flipped and filling the content view, so its points are the window points MetalUI places in. **Not an accessibility
/// element and it hides its children** from `HostContainerView.accessibilityChildren`: the native subtree is exposed in place
/// by stage 5, never at window level.
@MainActor
final class HostedViewsContainer: NSView {
    /// MetalUI's own answer: which hosted view the point belongs to by hitbox order, or `nil` (`NV-G`).
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)?
    private(set) var clips: [NativeViewToken: HostedViewClip] = [:]
    /// The bridge's answer for a hosted view's accessibility parent (`NV-I`), handed to every wrapper made after it is set.
    var accessibilityParentOfHostedView: (@MainActor (NativeViewToken) -> Any?)?

    override var isFlipped: Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    func attach(_ view: NSView, token: NativeViewToken, onIntrinsicSizeChange: @escaping @MainActor () -> Void) {
        clips.removeValue(forKey: token)?.release()
        let clip = HostedViewClip(token: token, hosted: view)
        clip.accessibilityParentOfHostedView = accessibilityParentOfHostedView
        IntrinsicSizeInvalidation.observe(view, onIntrinsicSizeChange)
        clips[token] = clip
        addSubview(clip)
    }

    func detach(token: NativeViewToken) {
        clips.removeValue(forKey: token)?.release()
    }

    /// Applies the list (paint order = z order) inside a transaction with actions off: the frames, clips and alphas change at
    /// once, with the drawable the same turn presents (`NV-E`).
    func apply(_ placements: [NativeViewPlacement], scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var inOrder = true
        for (rank, placement) in placements.enumerated() {
            guard let clip = clips[placement.token] else { continue }
            clip.apply(placement, rank: rank, scale: scale)
            if subviews.indices.contains(rank), subviews[rank] !== clip { inOrder = false }
        }
        if !inOrder {
            sortSubviews({ first, second, _ in
                let a = (first as? HostedViewClip)?.zRank ?? 0, b = (second as? HostedViewClip)?.zRank ?? 0
                return a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
            }, context: nil)
        }
    }

    /// Which wrapper holds `point` (this view's coordinates), topmost first, among the shown ones.
    func clip(containing point: NSPoint) -> HostedViewClip? {
        for case let clip as HostedViewClip in subviews.reversed() where !clip.isHidden && clip.frame.contains(point) {
            return clip
        }
        return nil
    }

    /// The window's own hit test, ranked by MetalUI's hitboxes (`NV-G`): `nil` unless the point is over a hosted view **and**
    /// no MetalUI hitbox outranks it, so AppKit falls through to `MetalHostView` for a popover, a scrim or a ZStack sibling
    /// painted over the view, and the hosted view keeps its wheel and clicks everywhere else.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard clip(containing: local) != nil, let nativeHitTest,
              let token = nativeHitTest(Point(x: Pixels(Float(local.x)), y: Pixels(Float(local.y)))),
              let target = clips[token], !target.isHidden, target.frame.contains(local) else { return nil }
        return target.hitTest(local)
    }
}

/// The transparent layer above the hosted views, the last subview of the content view (`NV-D`): MetalUI content painted over
/// a hosted view (a popover, a sheet and its wash, a tooltip, a ZStack sibling) draws here. **Made on the first split frame**
/// and released by the renderer after a second with none. Its layer is the overlay `CAMetalLayer`, transparent and
/// premultiplied, so the sheet's wash dims the native view under it. It answers no hit test (every click goes where MetalUI's
/// hitboxes and the container's `nativeHitTest` send it) and is not an accessibility element.
@MainActor
final class OverlayMetalView: NSView {
    init(surface: MetalLayerSurface, frame: NSRect) {
        super.init(frame: frame)
        // As `MetalHostView`: the layer first, then `wantsLayer`, or AppKit makes its own and drops the Metal layer.
        layer = surface.backingLayer
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        autoresizingMask = [.width, .height]
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }
}

extension AppKitWindow: NativeViewHosting {
    private func makeHostedViewsContainer() -> HostedViewsContainer? {
        guard let content = window.contentView else { return nil }
        let container = HostedViewsContainer(frame: content.bounds)
        container.autoresizingMask = [.width, .height]
        container.nativeHitTest = { [weak self] point in self?.nativeHitTest?(point) }
        // The bridge sees the wrappers (`NV-I`): to vend a hosted view in place of its node and to answer its parent.
        let bridge = accessibilityBridge
        bridge.nativeClip = { [weak container] token in container?.clips[token] }
        container.accessibilityParentOfHostedView = { [weak bridge] token in bridge?.accessibilityParent(forNativeView: token) }
        // Above the host view, which the effect view (a backdrop) sits below: effect, host, container (`WB-I`).
        content.addSubview(container, positioned: .above, relativeTo: hostView)
        hostedViews = container
        installFocusBridge(on: content)
        return container
    }

    func attachNativeView(_ view: AnyObject, token: NativeViewToken) {
        guard let nsView = view as? NSView, let container = hostedViews ?? makeHostedViewsContainer() else { return }
        container.attach(nsView, token: token) { [weak self] in self?.onNativeIntrinsicSizeChange?() }
    }

    func detachNativeView(token: NativeViewToken) {
        hostedViews?.detach(token: token)
    }

    /// `synced` reaches the renderer, which presents this frame inside the transaction (`NV-E`); a cut makes the renderer
    /// draw it into two layers, the overlay made here on the first one (`NV-D`).
    func setBypassesBackpressure(_ bypasses: Bool) { windowRenderer.bypassesBackpressure = bypasses }   // `FP-X`

    func prepareNativeFrame(overlay: SceneCut?, synced: Bool) {
        windowRenderer.pendingSynced = synced
        if overlay != nil { ensureOverlay() }
        windowRenderer.pendingSplit = overlay
    }

    /// Shows or hides the overlay layer in the transaction the frame's pixels land in (`NV-D`).
    func applyNativeOverlay(visible: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        overlayView?.isHidden = !visible
    }

    /// Makes the overlay view and its surface on the first split frame: the last subview of the content view, sized as the
    /// host view, handed to the renderer as its second surface. The renderer's idle release removes both again.
    private func ensureOverlay() {
        guard overlayView == nil, let content = window.contentView else { return }
        let surface = MetalLayerSurface(device: windowRenderer.renderer.device)
        let scale = window.backingScaleFactor
        let bounds = hostView.bounds.size
        surface.resize(pixelSize: CGSize(width: max(bounds.width * scale, 1), height: max(bounds.height * scale, 1)),
                       scaleFactor: scale)
        let view = OverlayMetalView(surface: surface, frame: content.bounds)
        content.addSubview(view, positioned: .above, relativeTo: nil)
        overlayView = view
        overlaySurface = surface
        windowRenderer.overlaySurface = surface
        windowRenderer.onOverlayReleased = { [weak self] in
            self?.overlayView?.removeFromSuperview()
            self?.overlayView = nil
            self?.overlaySurface = nil
        }
    }

    func applyNativePlacements(_ placements: [NativeViewPlacement]) {
        hostedViews?.apply(placements, scale: window.backingScaleFactor)
    }

    // MARK: Focus (`NV-H`, record 493)

    /// Installed with the first hosted view, never before (`NV-H` cost): the key equivalent offer on the content view and the
    /// observation of `NSWindow.firstResponder`.
    private func installFocusBridge(on content: NSView) {
        (content as? HostContainerView)?.nativeKeyEquivalent = { [weak self] event in self?.offerNativeKeyEquivalent(event) ?? false }
        firstResponderObservation = window.observe(\.firstResponder, options: []) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.firstResponderChanged() }
        }
    }

    /// The hosted view whose subtree holds `responder` (a view, or the field editor a text field edits with, which is its
    /// subview), or `nil`.
    func hostedToken(for responder: NSResponder?) -> NativeViewToken? {
        guard let container = hostedViews, let responder = responder as? NSView else { return nil }
        var view: NSView? = responder
        while let current = view, current !== container {
            if let clip = current as? HostedViewClip { return clip.token }
            view = current.superview
        }
        return nil
    }

    /// `NSWindow.firstResponder` changed: a transition into a hosted view is `entered`, one out of it to anything else is `left`
    /// with the key loop's direction (`selectingNext` and `selectingPrevious` are Tab and Shift-Tab, a click or a
    /// `makeFirstResponder` is direct). AppKit passes through the window itself while a field editor resigns; that is not a
    /// stop, and a responder that really ends there is read once more after the run-loop turn. Idempotent: a repeated
    /// notification for the same state reports nothing.
    private func firstResponderChanged() {
        let responder = window.firstResponder
        if responder === window {
            guard hostedFocusToken != nil, !firstResponderRecheckScheduled else { return }
            firstResponderRecheckScheduled = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.firstResponderRecheckScheduled = false
                    self.reportFirstResponder()
                }
            }
            return
        }
        reportFirstResponder()
    }

    private func reportFirstResponder() {
        let now = hostedToken(for: window.firstResponder)
        guard now != hostedFocusToken else { return }
        let old = hostedFocusToken
        hostedFocusToken = now
        if let now {
            repointKeyViews(for: now)
            onNativeFocus?(.entered(now))
        } else if let old {
            let direction: NativeFocusDirection
            switch window.keyViewSelectionDirection {
            case .selectingNext: direction = .forward
            case .selectingPrevious: direction = .backward
            default: direction = .direct
            }
            onNativeFocus?(.left(old, direction))
        }
    }

    /// While a hosted view holds focus it and the host view are each other's neighbours in the key loop (design §4.6): a page
    /// whose last element asks for the next key view lands on the host view with `selectingNext`, and a Shift-Tab from its first
    /// element with `selectingPrevious`. Only one hosted view holds focus at a time, so one host view can be both.
    private func repointKeyViews(for token: NativeViewToken) {
        guard let clip = hostedViews?.clips[token] else { return }
        clip.hosted.nextKeyView = hostView
        hostView.nextKeyView = clip.hosted
    }

    /// The first (or last) descendant of `view`, itself included, that can become the first responder.
    private func keyViewDescendant(of view: NSView, last: Bool) -> NSView? {
        if view.acceptsFirstResponder, view.canBecomeKeyView { return view }
        for sub in (last ? view.subviews.reversed() : view.subviews) {
            if let found = keyViewDescendant(of: sub, last: last) { return found }
        }
        return nil
    }

    /// Makes the hosted view's subtree first responder the way `direction` says. `forward` and `backward` run the key loop from
    /// the host view, so a view that reads `window.keyViewSelectionDirection` in `becomeFirstResponder` (a `WKWebView`) enters its
    /// first or its last element; `direct` is a `makeFirstResponder`. A view that is not itself a key view but holds one is
    /// entered through its first (or last) key descendant.
    func focusNativeView(token: NativeViewToken, direction: NativeFocusDirection) -> Bool {
        guard let clip = hostedViews?.clips[token], !clip.isHidden, clip.window != nil else { return false }
        let view = clip.hosted
        func landed() -> Bool { hostedToken(for: window.firstResponder) == token }
        if hostedToken(for: window.firstResponder) == token { return true }
        switch direction {
        case .forward:
            hostView.nextKeyView = view
            window.selectKeyView(following: hostView)
        case .backward:
            view.nextKeyView = hostView
            window.selectKeyView(preceding: hostView)
        case .direct:
            _ = window.makeFirstResponder(view)
        }
        if landed() { return true }
        guard let inner = keyViewDescendant(of: view, last: direction == .backward) else { return false }
        _ = window.makeFirstResponder(inner)
        return landed()
    }

    /// Takes the first responder back to the host view (`NV-H`): `makeFirstResponder` is direct, so the report that follows is
    /// `left(.direct)` for an element that no longer holds focus, which changes nothing.
    func resignNativeFocus() {
        guard hostedToken(for: window.firstResponder) != nil else { return }
        _ = window.makeFirstResponder(hostView)
    }

    /// A key equivalent while a hosted view holds the first responder (`NV-H`, probe R9): the window's shortcut stage first,
    /// the hosted responder only if it declines, because SwiftUI's `Button` shortcut won over a native text view's own select-all
    /// and copy, and an ancestor's `onKeyPress` saw a plain key before the view. A key an input method is composing, and one the
    /// window already declined, are not offered.
    private func offerNativeKeyEquivalent(_ event: NSEvent) -> Bool {
        guard hostedToken(for: window.firstResponder) != nil, event !== lastNativeOffered else { return false }
        if (window.firstResponder as? NSTextInputClient)?.hasMarkedText() == true { return false }
        lastNativeOffered = event
        return onNativeKeyEquivalent?(hostView.keyEvent(event)) ?? false
    }

    /// Whether the pointer is over a hosted view MetalUI does not outrank: its cursor stands, MetalUI's is not set (`NV-G`).
    var pointerIsOverNativeView: Bool {
        guard let container = hostedViews, let nativeHitTest, let nsWindow = hostView.window else { return false }
        let local = container.convert(pointerLocationOverride?() ?? nsWindow.mouseLocationOutsideOfEventStream, from: nil)
        guard container.clip(containing: local) != nil else { return false }
        return nativeHitTest(Point(x: Pixels(Float(local.x)), y: Pixels(Float(local.y)))) != nil
    }
}
#endif
