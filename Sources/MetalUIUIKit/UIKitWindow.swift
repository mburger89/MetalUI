#if canImport(UIKit)
import UIKit
import Metal
import QuartzCore
import MetalUICore
import MetalUIPlatform
import MetalUIRender

@MainActor
final class UIKitWindow: NSObject, PlatformWindow {
    let surface: UIKitLayerSurface
    let windowRenderer: MetalWindowRenderer
    let hostView: UIKitHostView
    /// What the clipboard, file dialog and alert services keep (`UIKitServiceState`; ruling `UK-I`).
    let services = UIKitServiceState()
    /// The text-input view and the keyboard tracker (`UT-A`, record 521).
    let textInput = UIKitTextInputState()
    /// The container, clips, overlay, recognizers and focus of hosted native views (`UR-D`, stage 5); every field is empty until the first view.
    let nativeViews = UIKitNativeViewState()
    /// Activation, the published tree and the elements VoiceOver and the other clients read (`UV-A`).
    private(set) lazy var accessibilityBridge = UIKitAccessibilityBridge(hostView: hostView)
    private var tick: ((Double) -> Void)?
    private var displayLink: CADisplayLink?

    init(device: any MTLDevice, renderer: Renderer, title: String) {
        surface = UIKitLayerSurface(device: device)
        windowRenderer = MetalWindowRenderer(renderer: renderer, surface: surface)
        hostView = UIKitHostView(surface: surface)
        self.title = title
        super.init()
        hostView.onInput = { [weak self] e in self?.onInput?(e) ?? false }
        hostView.textInputIsActive = { [weak self] in self?.textInput.view?.isFirstResponder == true }   // `UT-F`
        hostView.onLayout = { [weak self] in self?.syncSurfaceGeometry() }
        hostView.onTouchesEnded = { [weak self] in self?.retryUndisplayedMenu() }
        hostView.onSafeAreaInsetsChange = { [weak self] in
            guard let self else { return }
            self.onSafeAreaInsetsChange?(self.safeAreaInsets)
        }
        syncSurfaceGeometry()
        observeTraits()
        observeAccessibility()
        hostView.accessibilityBridge = accessibilityBridge   // makes the bridge, which reads the client signal (`UV-A`)
        accessibilityBridge.nativeView = { [weak self] token in self?.shownNativeView(for: token) }   // `UR-I`
    }

    /// Removes the observers when the window goes away.
    private final class TokenBag: @unchecked Sendable {
        var tokens: [any NSObjectProtocol] = []
        deinit { tokens.forEach { NotificationCenter.default.removeObserver($0) } }
    }
    private let notificationTokens = TokenBag()

    /// The user interface style and the display scale drive `onAppearanceChange` and a geometry report (`UK-C`).
    private func observeTraits() {
        reportedInterfaceTraits = interfaceTraits
        hostView.registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self,
                                          UITraitHorizontalSizeClass.self,
                                          UITraitPreferredContentSizeCategory.self]) { [weak self] (_: UIKitHostView, previous: UITraitCollection) in
            guard let self else { return }
            let traits = self.interfaceTraits
            if traits != self.reportedInterfaceTraits {   // `UC-A`: reported once per change, whichever trait moved
                self.reportedInterfaceTraits = traits
                self.onInterfaceTraitsChange?(traits)
            }
            if previous.userInterfaceStyle != self.hostView.traitCollection.userInterfaceStyle {
                self.onAppearanceChange?(self.appearance)
            }
            self.syncSurfaceGeometry()
        }
    }

    /// Reduce Motion, Reduce Transparency and Increase Contrast drive their existing callbacks (`UK-C`).
    private func observeAccessibility() {
        func observe(_ name: Notification.Name, _ handler: @escaping @MainActor (UIKitWindow) -> Void) {
            notificationTokens.tokens.append(NotificationCenter.default.addObserver(
                forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { handler(self) } }
            })
        }
        observe(UIAccessibility.reduceMotionStatusDidChangeNotification) {
            $0.onAccessibilityReduceMotionChange?($0.accessibilityReduceMotion)
        }
        observe(UIAccessibility.reduceTransparencyStatusDidChangeNotification) {
            $0.onAccessibilityReduceTransparencyChange?($0.accessibilityReduceTransparency)
        }
        observe(UIAccessibility.darkerSystemColorsStatusDidChangeNotification) {
            $0.onAccessibilityDisplaySettingsChange?($0.accessibilityDisplaySettings)
        }
    }

    /// Where the scene is in its life. A change to `.background` suspends the surface and the display link; the
    /// way back resumes both (`UK-C`).
    private(set) var scenePhase: PlatformScenePhase = .active
    var onScenePhaseChange: ((PlatformScenePhase) -> Void)?

    /// Called by the platform when the scene's activation state changes.
    func applyScenePhase(_ phase: PlatformScenePhase) {
        guard phase != scenePhase else { return }
        scenePhase = phase
        surface.isSuspended = phase == .background
        displayLink?.isPaused = linkPaused || phase == .background
        if phase == .background { closeOpenMenu(answering: true) }   // `UC-D`: the menu is gone, so the core is told
        onScenePhaseChange?(phase)
    }

    /// A touch device (`UC-A`): the size class and the system text size come from the host view's traits.
    var interfaceTraits: PlatformInterfaceTraits {
        let traits = hostView.traitCollection
        return PlatformInterfaceTraits(idiom: .touch, isHorizontallyCompact: traits.horizontalSizeClass == .compact,
                                       textSize: Self.textSize(of: traits.preferredContentSizeCategory))
    }
    var onInterfaceTraitsChange: ((PlatformInterfaceTraits) -> Void)?
    /// What a trait change last reported, so a trait the window does not read reports nothing.
    private var reportedInterfaceTraits: PlatformInterfaceTraits?

    /// The text size a content-size category names; an unspecified one is the default, `.large`.
    static func textSize(of category: UIContentSizeCategory) -> PlatformInterfaceTraits.TextSize {
        switch category {
        case .extraSmall: return .xSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .extraLarge: return .xLarge
        case .extraExtraLarge: return .xxLarge
        case .extraExtraExtraLarge: return .xxxLarge
        case .accessibilityMedium: return .accessibility1
        case .accessibilityLarge: return .accessibility2
        case .accessibilityExtraLarge: return .accessibility3
        case .accessibilityExtraExtraLarge: return .accessibility4
        case .accessibilityExtraExtraExtraLarge: return .accessibility5
        default: return .large
        }
    }

    /// The host view's safe-area insets in points (`UK-H`), reported through `UIKitHostView.onSafeAreaInsetsChange`.
    var safeAreaInsets: Edges<Pixels> {
        let insets = hostView.safeAreaInsets
        return Edges(top: Pixels(Float(insets.top)), right: Pixels(Float(insets.right)),
                     bottom: Pixels(Float(insets.bottom)), left: Pixels(Float(insets.left)))
    }
    var onSafeAreaInsetsChange: ((Edges<Pixels>) -> Void)?

    /// What `syncSurfaceGeometry` last sent, so a layout pass that changes nothing reports nothing.
    private var reportedGeometry: (size: Size<Pixels>, scale: Float)?
    private var isDrawingForLayout = false

    /// Resizes the drawable to the view and reports it, once per change. Called from the host view's
    /// `layoutSubviews`, which UIKit runs for a rotation, a Stage Manager resize and a fold; the frame
    /// is then drawn **synchronously**, as the AppKit backend draws during a live resize, so the new
    /// size never shows stretched content for one display refresh.
    private func syncSurfaceGeometry() {
        let scale = scaleFactor
        let size = contentSize
        if let last = reportedGeometry, last.size == size, last.scale == scale { return }
        reportedGeometry = (size, scale)
        let b = hostView.bounds.size
        surface.resize(pixelSize: CGSize(width: max(b.width * CGFloat(scale), 1),
                                         height: max(b.height * CGFloat(scale), 1)),
                       scaleFactor: CGFloat(scale))
        nativeViews.overlaySurface?.resize(pixelSize: CGSize(width: max(b.width * CGFloat(scale), 1), height: max(b.height * CGFloat(scale), 1)),
                                           scaleFactor: CGFloat(scale))
        onResize?(size, scale)
        guard let tick, !isDrawingForLayout, scenePhase != .background else { return }
        isDrawingForLayout = true
        defer { isDrawingForLayout = false }
        tick(CACurrentMediaTime())
    }

    var contentSize: Size<Pixels> {
        let b = hostView.bounds.size
        return Size(width: Pixels(Float(b.width)), height: Pixels(Float(b.height)))
    }
    /// The view's display scale: the trait collection's, which a window's trait overrides and the screen
    /// it is on both feed; 1 until the view has one.
    var scaleFactor: Float {
        let scale = hostView.traitCollection.displayScale
        return Float(scale > 0 ? scale : 1)
    }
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
    var accessibilityDisplaySettings: AccessibilityDisplaySettings {
        AccessibilityDisplaySettings(colorSchemeContrast: UIAccessibility.isDarkerSystemColorsEnabled ? .increased : .standard)
    }
    var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?
    var onClose: (() -> Void)?
    var onAccessibilityRequest: ((MetalUIPlatform.AccessibilityRequest) -> Bool)? {
        get { accessibilityBridge.onRequest }
        set { accessibilityBridge.onRequest = newValue }
    }
    func publishAccessibilityTree(_ tree: AccessibilityTree) { accessibilityBridge.publish(tree) }
    func setTextInputArea(_ caret: Bounds<Pixels>?) {}

    func startDisplayLink(_ tick: @escaping (Double) -> Void) {
        self.tick = tick
        let link = CADisplayLink(target: self, selector: #selector(displayLinkFired))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }
    @objc private func displayLinkFired() {
        if let link = displayLink { tick?(link.targetTimestamp) }
    }
    /// What the window last asked of the display link; a backgrounded scene holds it paused regardless.
    private var linkPaused = false
    func setDisplayLinkPaused(_ paused: Bool) {
        linkPaused = paused
        displayLink?.isPaused = paused || scenePhase == .background
    }
    var isDisplayLinkPaused: Bool { displayLink?.isPaused ?? true }

    func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool { false }
    func setDropOperation(_ operation: PlatformDropOperation) {}
    func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?) {}
    func setToolbar(_ toolbar: PlatformToolbar?) -> Bool { false }
    func setPointerStyle(_ style: PlatformPointerStyle) { hostView.setPointerStyle(style) }
    func openURL(_ url: String) -> Bool {
        guard let u = URL(string: url) else { return false }
        UIApplication.shared.open(u); return true
    }
    func orderFrontAndMakeKey() {}
    var onCloseRequest: (() -> Bool)?
    /// Set by the platform: removes this window from its list once it has closed.
    var onDidClose: (() -> Void)?
    func close() {
        closeOpenMenu(answering: false)
        onClose?()
        onDidClose?()
    }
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
}
#endif
