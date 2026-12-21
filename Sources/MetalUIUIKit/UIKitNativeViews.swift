#if canImport(UIKit)
import UIKit
import ObjectiveC
import QuartzCore
import MetalUICore
import MetalUIPlatform
import MetalUIScene

// Native `UIView` hosting on UIKit, stage 5 lane L2 (`UR-D`, `UR-E`; spec `docs/superpowers/specs/2026-12-20-ios-stage5-native-views.md`
// §6, §7): the hosted views live in a lazily made `UIKitHostedViewsContainer`, a subview of the host view above the surface's
// `CAMetalLayer`; each sits in a `UIKitHostedViewClip` that carries its clip rect, corner radii and opacity (SwiftUI does the same on
// iOS, probe `Q2`: one `_UIInheritedView` with the clip, the radius and the alpha). A window that never hosts a view makes none of
// this. The AppKit model is `Sources/MetalUIAppKit/AppKitNativeViews.swift`.

/// One hosted view's wrapper (`NV-F` on UIKit): its frame is the clip in force where the view paints (already the intersection of every
/// ancestor clip and scroll viewport), it clips to bounds with the clip's corner radii, `alpha` is the painted opacity, and the user's
/// view is its only child at its laid-out frame relative to the clip. The app's own view is never mutated beyond its frame: its
/// `alpha`, `transform` and `clipsToBounds` are its own.
@MainActor
final class UIKitHostedViewClip: UIView {
    let token: NativeViewToken
    let hosted: UIView
    /// The z rank of the last placement list: paint order among native views.
    private(set) var zRank = 0
    /// What the last `apply` was given, so an unchanged placement touches nothing.
    private(set) var applied: NativeViewPlacement?
    private var appliedScale: CGFloat = 0
    /// How many shape masks were built, and what the current one was built for — test observability (`aRoundedClip…`).
    private(set) var maskBuilds = 0
    private var maskKey: (corners: [CGFloat], size: CGSize)?
    private(set) var layoutPasses = 0
    /// Whether a MetalUI scroller encloses the view (asked when the placement moved): inside one the view sees no safe area, as
    /// inside SwiftUI's `HostingScrollView` (`IR6c`, `UR-E`, divergence 1212).
    private(set) var isInsideMetalUIScroller = false

    init(token: NativeViewToken, hosted: UIView) {
        self.token = token
        self.hosted = hosted
        super.init(frame: .zero)
        clipsToBounds = true
        isHidden = true
        isAccessibilityElement = false
        backgroundColor = nil
        isOpaque = false
        addSubview(hosted)
    }

    /// **`UR-E`:** zero inside a MetalUI scroller, UIKit's own everywhere else.
    override var safeAreaInsets: UIEdgeInsets { isInsideMetalUIScroller ? .zero : super.safeAreaInsets }

    private func setInsideMetalUIScroller(_ inside: Bool) {
        guard inside != isInsideMetalUIScroller else { return }
        isInsideMetalUIScroller = inside
        insetsLayoutMarginsFromSafeArea = !inside
        safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPasses += 1
    }

    /// Nothing but the hosted view answers: the wrapper's own area is MetalUI's (`NV-G`).
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    /// Puts the view where the placement says, in one go: the wrapper takes the clip rect snapped to the device pixel grid (a web
    /// view's text blurs off it), the hosted view its laid-out frame relative to it, the layer the clip's corner radii, and `alpha`
    /// the opacity. A placement equal to the last one at the same scale touches nothing.
    func apply(_ placement: NativeViewPlacement, rank: Int, scale: CGFloat, insideScroller: ((NativeViewToken) -> Bool)? = nil) {
        zRank = rank
        if applied == placement, appliedScale == scale { return }
        applied = placement
        appliedScale = scale
        if let insideScroller { setInsideMetalUIScroller(insideScroller(token)) }
        let visible = placement.isVisible
        if isHidden == visible { isHidden = !visible }
        guard visible else { return }
        // The laid-out frame is the view's alignment rect, as UIKit's `intrinsicContentSize` is (a `UISwitch` answers 49 wide and
        // draws 51 with a 1-point inset each side), so the view's own frame is that rect grown by its alignment insets.
        let frame = hosted.frame(forAlignmentRect: Self.snap(placement.frame, scale: scale))
        // The clip, or just what of the view it leaves when no corner is rounded (a window-sized wrapper per view would be a
        // window-sized clipping layer for nothing; rounded corners belong to the clip's own rect).
        var clip = Self.snap(placement.clip, scale: scale)
        let rounded = [placement.clipRadii.topLeft, placement.clipRadii.topRight, placement.clipRadii.bottomRight,
                       placement.clipRadii.bottomLeft].contains { $0.value > 0 }
        if !rounded { clip = clip.intersection(frame) }
        if clip.isNull { clip = .zero }
        let relative = CGRect(x: frame.minX - clip.minX, y: frame.minY - clip.minY, width: frame.width, height: frame.height)
        if self.frame != clip { self.frame = clip }
        if hosted.frame != relative { hosted.frame = relative }
        let alpha = CGFloat(placement.opacity)
        if self.alpha != alpha { self.alpha = alpha }
        applyRadii(placement.clipRadii, size: clip.size)
    }

    private func applyRadii(_ radii: Corners<Pixels>, size: CGSize) {
        let limit = min(size.width, size.height) / 2
        func clamped(_ value: Pixels) -> CGFloat { min(max(CGFloat(value.value), 0), limit) }
        let corners = [clamped(radii.topLeft), clamped(radii.topRight), clamped(radii.bottomRight), clamped(radii.bottomLeft)]
        if corners.allSatisfy({ $0 == corners[0] }) {
            if layer.mask != nil { layer.mask = nil; maskKey = nil }
            if layer.cornerRadius != corners[0] { layer.cornerRadius = corners[0] }
            if layer.cornerCurve != .circular { layer.cornerCurve = .circular }
            return
        }
        // Unequal corners: a shape mask, rebuilt only when the radii or the size change.
        layer.cornerRadius = 0
        if let key = maskKey, key.corners == corners, key.size == size, layer.mask != nil { return }
        maskKey = (corners, size)
        maskBuilds += 1
        let (tl, tr, br, bl) = (corners[0], corners[1], corners[2], corners[3])
        let path = CGMutablePath()
        path.move(to: CGPoint(x: tl, y: 0))
        path.addLine(to: CGPoint(x: size.width - tr, y: 0))
        path.addArc(tangent1End: CGPoint(x: size.width, y: 0), tangent2End: CGPoint(x: size.width, y: tr), radius: tr)
        path.addLine(to: CGPoint(x: size.width, y: size.height - br))
        path.addArc(tangent1End: CGPoint(x: size.width, y: size.height), tangent2End: CGPoint(x: size.width - br, y: size.height), radius: br)
        path.addLine(to: CGPoint(x: bl, y: size.height))
        path.addArc(tangent1End: CGPoint(x: 0, y: size.height), tangent2End: CGPoint(x: 0, y: size.height - bl), radius: bl)
        path.addLine(to: CGPoint(x: 0, y: tl))
        path.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: tl, y: 0), radius: tl)
        path.closeSubpath()
        let mask = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
        mask.frame = CGRect(origin: .zero, size: size)
        mask.path = path
        if layer.mask !== mask { layer.mask = mask }
    }

    /// `rect` (window points, top-left) rounded to the device pixel grid.
    static func snap(_ rect: Bounds<Pixels>, scale: CGFloat) -> CGRect {
        func round(_ value: Float) -> CGFloat { (CGFloat(value) * scale).rounded() / scale }
        let minX = round(rect.origin.x.value), minY = round(rect.origin.y.value)
        let maxX = round(rect.origin.x.value + rect.size.width.value)
        let maxY = round(rect.origin.y.value + rect.size.height.value)
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    /// Takes the view back out of the wrapper and the wrapper out of the container.
    func release() {
        UIKitIntrinsicSizeInvalidation.stopObserving(hosted)
        hosted.removeFromSuperview()
        removeFromSuperview()
    }
}

/// Hears a hosted view's `invalidateIntrinsicContentSize` (`NV-C`, `UR-D`; spec §6.3): SwiftUI re-measures when it is called, and an
/// idle MetalUI window would never learn of it. **Measured (`aPlainUIViewReportsNoIntrinsicInvalidationOnItsOwn`):** a plain `UIView`
/// with `translatesAutoresizingMaskIntoConstraints == true` (the default) reports nothing to its wrapper, container or window, so the one
/// hook is the method: `UIView.invalidateIntrinsicContentSize`'s implementation is wrapped **once per process, by the first hosted
/// view**, and calls the original first, then a handler only for a view in this table. An app that hosts no view never has the method
/// touched. A subclass that overrides the method and does not call `super` is not heard (its own frames still re-measure it).
@MainActor
enum UIKitIntrinsicSizeInvalidation {
    /// Read on the main thread only, and by the wrapped method without an actor hop, so a process that hosts a view pays a dictionary
    /// lookup and no allocation for every other view's invalidation.
    nonisolated(unsafe) private static var handlers: [ObjectIdentifier: @MainActor () -> Void] = [:]
    private static var installed = false
    /// The implementation `UIView` had before the wrap, kept for a test that compares it with the current one.
    private(set) static var original: IMP?

    static func observe(_ view: UIView, _ handler: @escaping @MainActor () -> Void) {
        install()
        handlers[ObjectIdentifier(view)] = handler
    }

    static func stopObserving(_ view: UIView) { handlers[ObjectIdentifier(view)] = nil }

    /// How many views are observed — test observability.
    static var observedCount: Int { handlers.count }
    /// Whether the method has been wrapped — test observability (a process that never hosted a view: false).
    static var isInstalled: Bool { installed }
    /// The method's implementation now.
    static var currentImplementation: IMP? {
        class_getInstanceMethod(UIView.self, #selector(UIView.invalidateIntrinsicContentSize)).map(method_getImplementation)
    }

    private static func install() {
        guard !installed else { return }
        installed = true
        let selector = #selector(UIView.invalidateIntrinsicContentSize)
        guard let method = class_getInstanceMethod(UIView.self, selector) else { return }
        typealias Original = @convention(c) (AnyObject, Selector) -> Void
        let implementation = method_getImplementation(method)
        original = implementation
        let original = unsafeBitCast(implementation, to: Original.self)
        let wrapped: @convention(block) (AnyObject) -> Void = { view in
            original(view, selector)
            guard Thread.isMainThread, let handler = handlers[ObjectIdentifier(view)] else { return }
            MainActor.assumeIsolated { handler() }
        }
        method_setImplementation(method, imp_implementationWithBlock(wrapped))
    }
}

/// The lazily made container of every hosted view's wrapper, a subview of the host view above the surface's layer (`UR-D`). It fills
/// the host view, so its points are the window points MetalUI places in. Transparent, **not an accessibility element, and it lists
/// no accessibility children** (stage 5's VoiceOver lane exposes the native subtree in place).
@MainActor
final class UIKitHostedViewsContainer: UIView {
    /// MetalUI's own answer: which hosted view the point belongs to by hitbox order, or `nil` (`NV-G`).
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)?
    /// Whether a MetalUI scroller encloses a hosted view (`UR-E`).
    var isInsideScroller: (@MainActor (NativeViewToken) -> Bool)?
    private(set) var clips: [NativeViewToken: UIKitHostedViewClip] = [:]
    private(set) var layoutPasses = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = nil
        isOpaque = false
        isAccessibilityElement = false
        accessibilityElements = []
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { registerGestureRecognizersWithTheWindow(deep: true) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPasses += 1
    }

    func attach(_ view: UIView, token: NativeViewToken, onIntrinsicSizeChange: @escaping @MainActor () -> Void) {
        clips.removeValue(forKey: token)?.release()
        let clip = UIKitHostedViewClip(token: token, hosted: view)
        UIKitIntrinsicSizeInvalidation.observe(view, onIntrinsicSizeChange)
        clips[token] = clip
        addSubview(clip)
    }

    func detach(token: NativeViewToken) {
        clips.removeValue(forKey: token)?.release()
    }

    /// Applies the list (paint order = z order): the frames, clips and alphas change at once. The caller wraps this in the
    /// transaction with actions off and `performWithoutAnimation`.
    func apply(_ placements: [NativeViewPlacement], scale: CGFloat) {
        var inOrder = true
        for (rank, placement) in placements.enumerated() {
            guard let clip = clips[placement.token] else { continue }
            clip.apply(placement, rank: rank, scale: scale, insideScroller: isInsideScroller)
            if subviews.indices.contains(rank), subviews[rank] !== clip { inOrder = false }
        }
        if !inOrder {
            for placement in placements {
                if let clip = clips[placement.token] { bringSubviewToFront(clip) }
            }
        }
    }

    /// The wrapper holding `point` (this view's coordinates), topmost first, among the shown ones.
    func clip(containing point: CGPoint) -> UIKitHostedViewClip? {
        for case let clip as UIKitHostedViewClip in subviews.reversed()
        where !clip.isHidden && clip.alpha > 0.01 && clip.isUserInteractionEnabled && clip.frame.contains(point) {
            return clip
        }
        return nil
    }

    /// The window's own hit test, ranked by MetalUI's hitboxes (spec §8.1): `nil` unless the point is over a hosted view **and** no
    /// MetalUI hitbox outranks it, so UIKit falls through to the host view for a popover, a scrim or a ZStack sibling painted over
    /// the view, and the hosted view keeps its touches everywhere else.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard clip(containing: point) != nil, let nativeHitTest,
              let token = nativeHitTest(Point(x: Pixels(Float(point.x)), y: Pixels(Float(point.y)))),
              let target = clips[token], !target.isHidden, target.alpha > 0.01, target.frame.contains(point) else { return nil }
        return target.hitTest(convert(point, to: target), with: event)
    }
}

extension UIKitWindow: NativeViewHosting {
    private func makeHostedViewsContainer() -> UIKitHostedViewsContainer {
        let container = UIKitHostedViewsContainer(frame: hostView.bounds)
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.nativeHitTest = { [weak self] point in self?.nativeViews.nativeHitTest?(point) }
        container.isInsideScroller = { [weak self] token in self?.nativeViews.isNativeViewInsideScroller?(token) ?? false }
        // Below the lowest of the views that must stay above everything hosted or drawn: the text input view, the keyboard probe and
        // an open menu's anchor (spec §6.1); else on top.
        let keep: [UIView] = [textInput.view, textInput.tracker?.probeView].compactMap { $0 }
        if let lowest = hostView.subviews.first(where: { sub in keep.contains { $0 === sub } || sub is UIKitMenuAnchor }) {
            hostView.insertSubview(container, belowSubview: lowest)
        } else {
            hostView.addSubview(container)
        }
        nativeViews.container = container
        // Everything else the stage installs waits for the first hosted view, each in its lane's file.
        installNativeTouchRecognizers()
        installNativeFocusObservers()
        prepareNativeOverlayIfNeeded()
        return container
    }

    func attachNativeView(_ view: AnyObject, token: NativeViewToken) {
        guard let uiView = view as? UIView else { return }
        let container = nativeViews.container ?? makeHostedViewsContainer()
        container.attach(uiView, token: token) { [weak self] in self?.nativeViews.onNativeIntrinsicSizeChange?() }
        nativeViews.clips[token] = container.clips[token]
        noteAttachedNativeView(uiView)
    }

    /// The hosted view VoiceOver is given for its node: shown (its wrapper not hidden) and in a window, else nil (`UR-I`, `NV-I`).
    func shownNativeView(for token: NativeViewToken) -> UIView? {
        guard let clip = nativeViews.clips[token], !clip.isHidden, clip.window != nil else { return nil }
        return clip.hosted
    }

    func detachNativeView(token: NativeViewToken) {
        nativeViews.container?.detach(token: token)
        nativeViews.clips[token] = nil
    }

    func setBypassesBackpressure(_ bypasses: Bool) { windowRenderer.bypassesBackpressure = bypasses }   // `FP-X`

    /// `synced` reaches the renderer, which presents this frame inside the transaction (`NV-E`); the cut is the overlay's (L4).
    func prepareNativeFrame(overlay: SceneCut?, synced: Bool) {
        windowRenderer.pendingSynced = synced
        windowRenderer.pendingSplit = prepareNativeOverlay(overlay)
    }

    func applyNativeOverlay(visible: Bool) { applyNativeOverlayVisibility(visible) }

    /// After `finishFrame`, in the same main-thread turn: no implicit layer action and no enclosing UIKit animation block moves a
    /// hosted view on its own (spec §6.2).
    func applyNativePlacements(_ placements: [NativeViewPlacement]) {
        guard let container = nativeViews.container else { return }
        nativeViews.placementApplications += 1
        let scale = CGFloat(scaleFactor)
        UIView.performWithoutAnimation {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            container.apply(placements, scale: scale)
            CATransaction.commit()
        }
    }

    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)? {
        get { nativeViews.nativeHitTest }
        set { nativeViews.nativeHitTest = newValue }
    }
    var onNativeFocus: (@MainActor (NativeFocusEvent) -> Void)? {
        get { nativeViews.onNativeFocus }
        set { nativeViews.onNativeFocus = newValue }
    }
    var onNativeKeyEquivalent: (@MainActor (KeyEvent) -> Bool)? {
        get { nativeViews.onNativeKeyEquivalent }
        set { nativeViews.onNativeKeyEquivalent = newValue }
    }
    var onNativeIntrinsicSizeChange: (@MainActor () -> Void)? {
        get { nativeViews.onNativeIntrinsicSizeChange }
        set { nativeViews.onNativeIntrinsicSizeChange = newValue }
    }

    func focusNativeView(token: NativeViewToken, direction: NativeFocusDirection) -> Bool {
        focusHostedView(token: token, direction: direction)
    }

    func resignNativeFocus() { resignHostedFocus() }
}
#endif
