// SPIKE(ios): a minimal UIKit `Platform`/`PlatformWindow` over CAMetalLayer.
#if canImport(UIKit)
import UIKit
import Metal
import QuartzCore
import MetalUICore
import MetalUIPlatform
import MetalUIRender

/// CAMetalLayer-backed surface (copy of `MetalLayerSurface` minus AppKit).
@MainActor
final class UIKitLayerSurface: RenderSurface {
    let layer: CAMetalLayer
    private var currentDrawable: (any CAMetalDrawable)?

    init(device: any MTLDevice) {
        layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = Renderer.pixelFormat
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        layer.framebufferOnly = true
    }

    func resize(pixelSize: CGSize, scaleFactor: CGFloat) {
        layer.drawableSize = pixelSize
        layer.contentsScale = scaleFactor
    }

    func nextFrame() throws -> SurfaceFrame {
        guard let drawable = layer.nextDrawable() else { throw RenderSurfaceError.noDrawableAvailable }
        currentDrawable = drawable
        let view = SurfaceView(
            colorTexture: drawable.texture,
            viewport: MTLViewport(originX: 0, originY: 0, width: Double(drawable.texture.width),
                                  height: Double(drawable.texture.height), znear: 0, zfar: 1))
        return SurfaceFrame(views: [view], scaleFactor: Float(layer.contentsScale))
    }

    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer) {
        present(frame, in: commandBuffer, onPresented: nil)
    }

    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer,
                 onPresented: (@Sendable (Double) -> Void)?) {
        if let drawable = currentDrawable {
            _ = onPresented  // SPIKE: no addPresentedHandler on the iOS SDK; present times unreported
            commandBuffer.present(drawable)
            currentDrawable = nil
        }
    }
}

/// The host view: a CAMetalLayer view turning touches into pointer events and a pan into scroll events.
@MainActor
final class UIKitHostView: UIView {
    var onInput: ((InputEvent) -> Bool)?
    var onLayout: (() -> Void)?
    var surfaceLayer: CAMetalLayer?
    private var lastPan: CGPoint = .zero
    private var touchDown = false

    override class var layerClass: AnyClass { CAMetalLayer.self }

    init(surface: UIKitLayerSurface) {
        super.init(frame: UIScreen.main.bounds)
        isMultipleTouchEnabled = false
        isOpaque = false
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        // Our own layer instance is the surface's; adopt it by adding as a sublayer
        // (layerClass-backed layer is unused).
        layer.addSublayer(surface.layer)
        surface.layer.frame = bounds
        surfaceLayer = surface.layer
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        surfaceLayer?.frame = bounds
        onLayout?()
    }

    private func point(_ touch: UITouch) -> Point<Pixels> {
        let p = touch.location(in: self)
        return Point(x: Pixels(Float(p.x)), y: Pixels(Float(p.y)))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        touchDown = true
        _ = onInput?(.mouseMoved(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.mouseDown(MouseEvent(position: point(t), clickCount: max(t.tapCount, 1), timestamp: t.timestamp)))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, touchDown else { return }
        _ = onInput?(.mouseDragged(MouseEvent(position: point(t), timestamp: t.timestamp)))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first, touchDown else { return }
        touchDown = false
        _ = onInput?(.mouseUp(MouseEvent(position: point(t), timestamp: t.timestamp)))
        _ = onInput?(.pointerExited)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard touchDown else { return }
        touchDown = false
        // The pan took the touch: release far outside so no control sees a click.
        _ = onInput?(.mouseUp(MouseEvent(position: Point(x: Pixels(-10000), y: Pixels(-10000)),
                                         timestamp: touches.first?.timestamp)))
        _ = onInput?(.pointerExited)
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let loc = g.location(in: self)
        let pos = Point(x: Pixels(Float(loc.x)), y: Pixels(Float(loc.y)))
        let t = g.translation(in: self)
        let phase: InputPhase
        switch g.state {
        case .began: phase = .began; lastPan = .zero
        case .changed: phase = .changed
        default: phase = .ended
        }
        let d = CGPoint(x: t.x - lastPan.x, y: t.y - lastPan.y)
        lastPan = t
        _ = onInput?(.scrollWheel(ScrollEvent(
            position: pos, delta: Point(x: Pixels(Float(d.x)), y: Pixels(Float(d.y))), phase: phase,
            momentumPhase: .none, isPrecise: true, timestamp: ProcessInfo.processInfo.systemUptime)))
        if g.state == .ended {
            // Hand momentum to the framework as a fling, via the pan velocity (spike: single decaying burst).
            let v = g.velocity(in: self)
            startMomentum(position: pos, velocity: v)
        }
    }

    private var momentumLink: CADisplayLink?
    private var momentumVelocity = CGPoint.zero
    private var momentumPos = Point<Pixels>(x: Pixels(0), y: Pixels(0))
    private func startMomentum(position: Point<Pixels>, velocity: CGPoint) {
        momentumLink?.invalidate()
        momentumVelocity = velocity; momentumPos = position
        let l = CADisplayLink(target: self, selector: #selector(momentumTick(_:)))
        l.add(to: .main, forMode: .common)
        momentumLink = l
    }

    @objc private func momentumTick(_ l: CADisplayLink) {
        let dt = l.targetTimestamp - l.timestamp
        let d = CGPoint(x: momentumVelocity.x * dt, y: momentumVelocity.y * dt)
        momentumVelocity = CGPoint(x: momentumVelocity.x * 0.95, y: momentumVelocity.y * 0.95)
        let done = abs(momentumVelocity.x) < 20 && abs(momentumVelocity.y) < 20
        _ = onInput?(.scrollWheel(ScrollEvent(
            position: momentumPos, delta: Point(x: Pixels(Float(d.x)), y: Pixels(Float(d.y))), phase: .none,
            momentumPhase: done ? .ended : .changed, isPrecise: true, timestamp: l.timestamp)))
        if done { l.invalidate(); momentumLink = nil }
    }
}

@MainActor
final class UIKitWindow: NSObject, PlatformWindow {
    let surface: UIKitLayerSurface
    let windowRenderer: MetalWindowRenderer
    let hostView: UIKitHostView
    private var tick: ((Double) -> Void)?
    private var displayLink: CADisplayLink?

    init(device: any MTLDevice, renderer: Renderer, title: String) {
        surface = UIKitLayerSurface(device: device)
        windowRenderer = MetalWindowRenderer(renderer: renderer, surface: surface)
        hostView = UIKitHostView(surface: surface)
        self.title = title
        super.init()
        hostView.onInput = { [weak self] e in self?.onInput?(e) ?? false }
        hostView.onLayout = { [weak self] in self?.syncSurfaceGeometry() }
        syncSurfaceGeometry()
        Self.installDebugSynthesizer(self)
    }

    private func syncSurfaceGeometry() {
        let scale = hostView.window?.screen.scale ?? UIScreen.main.scale
        let b = hostView.bounds.size
        surface.resize(pixelSize: CGSize(width: max(b.width * scale, 1), height: max(b.height * scale, 1)),
                       scaleFactor: scale)
        onResize?(contentSize, Float(scale))
    }

    var contentSize: Size<Pixels> {
        let b = hostView.bounds.size
        return Size(width: Pixels(Float(b.width)), height: Pixels(Float(b.height)))
    }
    var scaleFactor: Float { Float(hostView.window?.screen.scale ?? UIScreen.main.scale) }
    var renderer: any WindowRenderer { windowRenderer }
    var title: String
    var appearance: Appearance { hostView.traitCollection.userInterfaceStyle == .dark ? .dark : .light }
    var onInput: ((InputEvent) -> Bool)?
    var onResize: ((Size<Pixels>, Float) -> Void)?
    var onAppearanceChange: ((Appearance) -> Void)?
    func setPreferredColorScheme(_ colorScheme: ColorScheme?) {}
    var controlActiveState: ControlActiveState { .key }
    var onControlActiveStateChange: ((ControlActiveState) -> Void)?
    var accessibilityReduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }
    var onAccessibilityReduceMotionChange: ((Bool) -> Void)?
    var accessibilityReduceTransparency: Bool { UIAccessibility.isReduceTransparencyEnabled }
    var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)?
    var accessibilityDisplaySettings: AccessibilityDisplaySettings { AccessibilityDisplaySettings() }
    var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?
    var onClose: (() -> Void)?
    var onAccessibilityRequest: ((MetalUIPlatform.AccessibilityRequest) -> Bool)?
    func publishAccessibilityTree(_ tree: AccessibilityTree) {}
    func setTextInputArea(_ caret: Bounds<Pixels>?) {}
    func readClipboard() -> String? { UIPasteboard.general.string }
    func writeClipboard(_ text: String) { UIPasteboard.general.string = text }
    func writeClipboard(_ representations: [ClipboardRepresentation]) -> Bool { false }
    func clipboardTypeIdentifiers() -> [String] { [] }
    func readClipboard(identifier: String) -> [UInt8]? { nil }
    func setClipboardCommands(_ commands: ClipboardCommands) {}
    func writeClipboard(items: [ClipboardItem]) -> Bool { false }
    func clipboardItems() -> [[String]] { [] }
    func readClipboard(item: Int, identifier: String) -> [UInt8]? { nil }
    func setClipboardChangeHandler(_ handler: (@MainActor () -> Void)?) {}

    func startDisplayLink(_ tick: @escaping (Double) -> Void) {
        self.tick = tick
        let link = CADisplayLink(target: self, selector: #selector(displayLinkFired))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }
    @objc private func displayLinkFired() {
        if let link = displayLink { tick?(link.targetTimestamp) }
    }
    func setDisplayLinkPaused(_ paused: Bool) { displayLink?.isPaused = paused }

    func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool { false }
    func setDropOperation(_ operation: PlatformDropOperation) {}
    func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool { false }
    func presentFileDialog(_ dialog: PlatformFileDialog) -> Bool { false }
    func presentAlert(_ alert: PlatformAlert) -> Bool { false }
    func dismissPresentation(token: Int) {}
    func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?) {}
    func setToolbar(_ toolbar: PlatformToolbar?) -> Bool { false }
    func setPointerStyle(_ style: PlatformPointerStyle) {}
    func openURL(_ url: String) -> Bool {
        guard let u = URL(string: url) else { return false }
        UIApplication.shared.open(u); return true
    }
    func orderFrontAndMakeKey() {}
    var onCloseRequest: (() -> Bool)?
    func close() { onClose?() }
    func setDocumentEdited(_ edited: Bool) {}
    func setRepresentedFilePath(_ path: String?) {}
    func setTitleBarStyle(_ style: PlatformTitleBarStyle) -> Bool { false }
    var titleBarInsets: Edges<Pixels> { Edges(all: Pixels(0)) }
    func performTitleBarPress(clickCount: Int) -> Bool { false }
    func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool { false }
    func performWindowDrag() -> Bool { false }
    func setSubtitle(_ subtitle: String) {}
    func setDismissEnabled(_ enabled: Bool) {}
    func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool { false }
    func performWindowAction(_ action: PlatformWindowAction) -> Bool { false }
    var hasNativeWindowControls: Bool { false }
    var isZoomed: Bool { false }

    // SPIKE debug: METALUI_IOS_TAP="x,y" taps after 2 s; METALUI_IOS_DRAG="x,y,dx,dy" drags (as a pan) after 4 s.
    static func installDebugSynthesizer(_ w: UIKitWindow) {
        let env = ProcessInfo.processInfo.environment
        func nums(_ s: String?) -> [Float]? { s.map { $0.split(separator: ",").compactMap { Float($0) } } }
        func mouse(_ x: Float, _ y: Float) -> MouseEvent { MouseEvent(position: Point(x: Pixels(x), y: Pixels(y))) }
        if let t = nums(env["METALUI_IOS_TAP"]), t.count == 2 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak w] in
                _ = w?.onInput?(.mouseMoved(mouse(t[0], t[1])))
                _ = w?.onInput?(.mouseDown(mouse(t[0], t[1])))
                _ = w?.onInput?(.mouseUp(mouse(t[0], t[1])))
            }
        }
        if let d = nums(env["METALUI_IOS_DRAG"]), d.count == 4 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak w] in
                let steps = 10
                for i in 0...steps {
                    let f = Float(i) / Float(steps)
                    _ = w?.onInput?(.scrollWheel(ScrollEvent(
                        position: Point(x: Pixels(d[0]), y: Pixels(d[1])),
                        delta: Point(x: Pixels(i == 0 ? 0 : d[2] / Float(steps)), y: Pixels(i == 0 ? 0 : d[3] / Float(steps))),
                        phase: i == 0 ? .began : (i == steps ? .ended : .changed), momentumPhase: .none,
                        isPrecise: true, timestamp: ProcessInfo.processInfo.systemUptime)))
                    _ = f
                }
            }
        }
    }
}

@MainActor
public final class UIKitPlatform: Platform {
    private let device: any MTLDevice
    private var sharedRenderer: Renderer?
    var windows: [UIKitWindow] = []
    public init(device: any MTLDevice) { self.device = device }

    public func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        let renderer = try sharedRenderer ?? Renderer(device: device)
        sharedRenderer = renderer
        let window = UIKitWindow(device: device, renderer: renderer, title: title)
        windows.append(window)
        UIKitPlatform.current = self
        attachIfLaunched()
        return window
    }

    nonisolated(unsafe) static var current: UIKitPlatform?
    var uiWindow: UIWindow?
    func attachIfLaunched() {
        guard let first = windows.first, uiWindow != nil else { return }
        let vc = uiWindow!.rootViewController!
        if first.hostView.superview == nil {
            first.hostView.frame = vc.view.bounds
            first.hostView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            vc.view.addSubview(first.hostView)
        }
    }

    public func run() {
        UIKitPlatform.current = self
        _ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(MetalUIAppDelegate.self))
    }

    public func setApplicationIcon(_ images: [ImageTexture]) {}
    public func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool { false }
    public var onTerminateRequest: (() -> CloseRequestReply)?
    public func replyToTerminateRequest(_ shouldTerminate: Bool) {}
    public func terminate() {}
    public func activate() {}
    public var onOpenURLs: (([String]) -> Void)?
}

final class MetalUIRootViewController: UIViewController {
    override var prefersStatusBarHidden: Bool { true }
}

@MainActor
@objc(MetalUIAppDelegate)
final class MetalUIAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = MetalUIRootViewController()
        w.makeKeyAndVisible()
        window = w
        UIKitPlatform.current?.uiWindow = w
        UIKitPlatform.current?.attachIfLaunched()
        return true
    }
}
#endif
