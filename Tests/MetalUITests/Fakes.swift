import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIRender
import simd
@testable import MetalUI

/// A `RenderSurface` that renders into a plain offscreen texture and can be
/// told to fail. The real `MetalLayerSurface` needs a window on screen, so the
/// frame loop's failure path is unreachable from the AppKit backend in a test.
@MainActor
final class FakeRenderSurface: RenderSurface {
    /// When true, `nextFrame()` throws `.noDrawableAvailable` — the everyday
    /// "no drawable this tick" condition of spec 3.2, not an error.
    var failsNextFrame = false

    /// The drawable's device scale factor, which `nextFrame()` reports and so
    /// `WindowRenderer.beginFrame()` returns — the scale a frame is drawn at
    /// and its root `displayScale` (ruling EV-AA). Settable apart from
    /// `FakePlatformWindow.scaleFactor` so a test can make the two disagree
    /// (`aBackingScaleChangeReachesTheDisplayScaleOnTheNextFrame`).
    var scaleFactor: Float = 1

    private(set) var nextFrameCalls = 0
    private(set) var presentCalls = 0

    private let texture: any MTLTexture
    private let size: Int

    init(device: any MTLDevice, size: Int = 64) throws {
        self.size = size
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.pixelFormat, width: size, height: size, mipmapped: false)
        descriptor.usage = .renderTarget
        // **`.shared`, not `.private`**, so a test can read back what the window
        // actually drew. That is the only way to see a defect whose symptom is
        // "the first frame is blank": `lastScene` holds the right primitives
        // either way, and the AppKit surface renders into a drawable no test can
        // sample. See `aWindowUploadsTheAtlasBeforeEncodingSoTheFirstFrameOfTextIsNotBlank`.
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RendererError.bufferAllocationFailed
        }
        self.texture = texture
    }

    /// The command buffer the window last presented into, so `readPixels` can
    /// wait on the right one. `Window.drawFrameIfNeeded` commits without
    /// waiting, and a barrier committed on a *different* queue would not be
    /// ordered against it.
    private(set) var lastCommandBuffer: (any MTLCommandBuffer)?

    /// The BGRA bytes of the most recently rendered frame, row-major.
    func readPixels() -> [UInt8] {
        lastCommandBuffer?.waitUntilCompleted()
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { preconditionFailure("empty pixel buffer") }
            texture.getBytes(base,
                             bytesPerRow: size * 4,
                             from: MTLRegionMake2D(0, 0, size, size),
                             mipmapLevel: 0)
        }
        return pixels
    }

    func nextFrame() throws -> SurfaceFrame {
        nextFrameCalls += 1
        if failsNextFrame { throw RenderSurfaceError.noDrawableAvailable }
        let view = SurfaceView(
            colorTexture: texture,
            viewport: MTLViewport(originX: 0, originY: 0,
                                  width: Double(size), height: Double(size),
                                  znear: 0, zfar: 1),
            projection: matrix_identity_float4x4)
        return SurfaceFrame(views: [view], scaleFactor: scaleFactor)
    }

    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer) {
        presentCalls += 1
        lastCommandBuffer = commandBuffer
    }
}

/// A `WindowRenderer` that records the surface requests `Window` hands it,
/// one array per finished frame, and draws the frame through `inner` with no
/// requests (MetalView, spec §8 lane 1): a test reads what the window asked
/// for as a value, and a wrong answer — two requests for one target — cannot
/// trap inside a renderer's `SurfaceTargetTable` (`MV-L` item 1).
@MainActor
final class SpyWindowRenderer: WindowRenderer {
    let inner: MetalWindowRenderer
    /// Each finished frame's requests, in frame order.
    private(set) var frames: [[SurfaceDrawRequest]] = []

    init(inner: MetalWindowRenderer) { self.inner = inner }

    func beginFrame() -> Float? { inner.beginFrame() }

    func finishFrame(scene: Scene, atlas: GlyphAtlas, surfaces: [SurfaceDrawRequest]) -> Bool {
        frames.append(surfaces)
        return inner.finishFrame(scene: scene, atlas: atlas, surfaces: [])
    }
}

/// A `PlatformWindow` that records display-link pausing, so the "idles at zero
/// cost" claim (spec 4.4) can be asserted instead of observed by hand.
@MainActor
final class FakePlatformWindow: PlatformWindow {
    let fakeSurface: FakeRenderSurface

    /// Every `setDisplayLinkPaused` argument, in call order.
    private(set) var pauseCalls: [Bool] = []
    private(set) var displayLinkStarted = false

    /// The tick callback `startDisplayLink` was handed, so a test can drive a
    /// tick at a timestamp of its own choosing rather than waiting on a real
    /// `CADisplayLink`.
    private var tick: ((Double) -> Void)?

    /// The timestamp of the most recent `simulateTick`, `0` until the first
    /// one. Tracked here — not read off `Window`, which keeps its own copy
    /// private — purely so `simulateInput` below has a deterministic "now" to
    /// fall back on; it never advances on its own, so a test that drives no
    /// ticks between two `simulateInput` calls sees no drift.
    private(set) var currentTime: Double = 0

    var contentSize: Size<Pixels>
    var scaleFactor: Float = 1
    /// Draws through the Metal renderer into ``fakeSurface``, as an AppKit
    /// window draws into its layer (ruling RS-B), so the surface's counters
    /// and readback see exactly what they did before the seam.
    let windowRenderer: MetalWindowRenderer
    /// When set, frames go through it instead of ``windowRenderer`` directly
    /// (MetalView, `MV-L` item 1): it records each frame's surface requests
    /// and forwards the frame with none, so no surface table runs.
    var spyRenderer: SpyWindowRenderer?
    var renderer: any WindowRenderer { spyRenderer ?? windowRenderer }
    var title: String = "Fake" {
        didSet { titleWrites.append(title) }
    }
    /// Every assignment to ``title``, in order — the opening platform's
    /// included (app shell lane 2, test 2.16: `Window` sends a title only
    /// when its effective value changes, `AS-D` item 1).
    private(set) var titleWrites: [String] = []

    /// Settable, unlike AppKit's, which is a live read of `effectiveAppearance`.
    ///
    /// The fake is here so a `Window` test can pick an appearance without
    /// touching application-wide state — **not** because the AppKit path is
    /// untestable. It is:
    /// `theWindowFollowsTheApplicationsEffectiveAppearance` in
    /// `MetalUIPlatformTests` drives the real one through
    /// `NSApplication.shared.appearance`.
    var appearance: Appearance = .light

    var onInput: ((InputEvent) -> Bool)?
    var onResize: ((Size<Pixels>, Float) -> Void)?
    var onAppearanceChange: ((Appearance) -> Void)?
    var onClose: (() -> Void)?

    /// Settable, unlike AppKit's live read of key status (ruling EV-AB);
    /// `.key` by default, the bare value's, so no existing test sees a change.
    /// `AppKitControlStateTests` drives the real one.
    var controlActiveState: ControlActiveState = .key
    var onControlActiveStateChange: ((ControlActiveState) -> Void)?

    /// Settable, unlike AppKit's live read of
    /// `NSWorkspace.accessibilityDisplayShouldReduceMotion` (ruling `AN-AD`);
    /// `false` by default, the bare value's, so no existing test sees a change.
    /// `AppKitReduceMotionTests` drives the real one.
    var accessibilityReduceMotion = false
    var onAccessibilityReduceMotionChange: ((Bool) -> Void)?

    /// Settable, unlike AppKit's live read (`MT-D`); `false` by default.
    var accessibilityReduceTransparency = false
    var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)?

    /// Settable, unlike AppKit's live read (`AD-C`); the bare settings by default, so no
    /// existing test sees a change.
    var accessibilityDisplaySettings = AccessibilityDisplaySettings()
    var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?

    /// The accessibility seam (ruling AB-A): every tree `Window` published, in
    /// order, so a test asserts exactly what a platform would have been handed.
    var onAccessibilityRequest: ((AccessibilityRequest) -> Bool)?
    private(set) var publishedAccessibilityTrees: [AccessibilityTree] = []
    func publishAccessibilityTree(_ tree: AccessibilityTree) {
        publishedAccessibilityTrees.append(tree)
    }

    /// Every `setTextInputArea` argument, in call order (ruling TI-A).
    private(set) var textInputAreas: [Bounds<Pixels>?] = []
    func setTextInputArea(_ caret: Bounds<Pixels>?) { textInputAreas.append(caret) }

    /// Every `setRawOptionKeys` argument, in call order (`TRM-X`).
    private(set) var rawOptionKeyRequests: [Bool] = []
    func setRawOptionKeys(_ raw: Bool) { rawOptionKeyRequests.append(raw) }

    /// A clipboard private to this window.
    var clipboard: String?
    func readClipboard() -> String? { clipboard }
    func writeClipboard(_ text: String) { clipboard = text }
    private(set) var clipboardRepresentations: [ClipboardRepresentation] = []
    private(set) var clipboardCommandRequests: [ClipboardCommands] = []
    func writeClipboard(_ representations: [ClipboardRepresentation]) -> Bool {
        guard !representations.isEmpty else { return false }
        clipboardRepresentations = representations
        return true
    }
    func clipboardTypeIdentifiers() -> [String] { clipboardRepresentations.map(\.type.identifier) }
    func readClipboard(identifier: String) -> [UInt8]? {
        clipboardRepresentations.first { $0.type.identifier == identifier }?.bytes
    }
    func setClipboardCommands(_ commands: ClipboardCommands) { clipboardCommandRequests.append(commands) }
    private(set) var clipboardItemStore: [ClipboardItem] = []
    func writeClipboard(items: [ClipboardItem]) -> Bool {
        let kept = items.filter { !$0.payloads.isEmpty }
        guard !kept.isEmpty else { return false }
        clipboardItemStore = kept
        return true
    }
    func clipboardItems() -> [[String]] { clipboardItemStore.map { $0.payloads.map(\.type.identifier) } }
    func readClipboard(item: Int, identifier: String) -> [UInt8]? {
        guard clipboardItemStore.indices.contains(item),
              let payload = clipboardItemStore[item].payloads.first(where: { $0.type.identifier == identifier })
        else { return nil }
        switch payload.bytes {
        case .now(let bytes): return bytes
        case .later(let export): return export()
        }
    }
    private(set) var clipboardChangeHandler: (@MainActor () -> Void)?
    func setClipboardChangeHandler(_ handler: (@MainActor () -> Void)?) { clipboardChangeHandler = handler }

    /// Send a request the way an accessibility client's query or action would
    /// reach `onAccessibilityRequest`, and return the window's answer.
    @discardableResult
    func simulateAccessibilityRequest(_ request: AccessibilityRequest) -> Bool {
        onAccessibilityRequest?(request) ?? false
    }

    /// Change the appearance and notify, the way AppKit does: the getter already
    /// reports the new value by the time the callback runs.
    func simulateAppearanceChange(to newAppearance: Appearance) {
        appearance = newAppearance
        onAppearanceChange?(newAppearance)
    }

    /// Every `setPreferredColorScheme` argument, in call order (ruling
    /// `CR-M`). The fake's `appearance` is left alone: it plays the platform's
    /// own appearance, which `Window` combines with the preference itself.
    private(set) var preferredColorSchemeRequests: [ColorScheme?] = []
    func setPreferredColorScheme(_ colorScheme: ColorScheme?) {
        preferredColorSchemeRequests.append(colorScheme)
    }

    /// Every `setPointerStyle` argument, in call order (ruling `CI-J` item 2).
    private(set) var pointerStyles: [PlatformPointerStyle] = []
    func setPointerStyle(_ style: PlatformPointerStyle) { pointerStyles.append(style) }

    /// Every `openURL` argument, in call order (`LI-D`); the fake answers `true` and opens nothing.
    var openedURLs: [String] = []
    func openURL(_ url: String) -> Bool {
        openedURLs.append(url)
        return true
    }

    /// Counts the call (`WA-A`).
    var orderFrontCalls = 0
    func orderFrontAndMakeKey() { orderFrontCalls += 1 }

    /// Change the key state and notify, the getter already reporting it.
    ///
    /// **Fires on every call, a no-op included** — `AppKitWindow` and
    /// `SDLWindow` fire only on a change — so a test of `Window`'s own change
    /// guard can report a state the window already has.
    func simulateControlActiveStateChange(to state: ControlActiveState) {
        controlActiveState = state
        onControlActiveStateChange?(state)
    }

    /// Change Reduce Motion and notify, the getter already reporting it —
    /// **on every call, a no-op included**, so a test of `Window`'s own change
    /// guard can report the value the window already has.
    func simulateReduceTransparencyChange(to value: Bool) {
        accessibilityReduceTransparency = value
        onAccessibilityReduceTransparencyChange?(value)
    }

    /// Change the display-accessibility settings and notify, **on every call, a no-op included**
    /// (`simulateReduceTransparencyChange`'s reason).
    func simulateAccessibilityDisplaySettingsChange(to value: AccessibilityDisplaySettings) {
        accessibilityDisplaySettings = value
        onAccessibilityDisplaySettingsChange?(value)
    }

    func simulateReduceMotionChange(to value: Bool) {
        accessibilityReduceMotion = value
        onAccessibilityReduceMotionChange?(value)
    }

    /// Move to a display of another backing scale, the way
    /// `AppKitWindow.viewDidChangeBackingProperties` → `syncSurfaceGeometry`
    /// does: the platform's and the drawable's scales are both the new one when
    /// `onResize` fires, carrying it.
    func simulateBackingScaleChange(to scale: Float) {
        scaleFactor = scale
        fakeSurface.scaleFactor = scale
        onResize?(contentSize, scale)
    }

    /// Resize the way `AppKitWindow.syncSurfaceGeometry` does: the reported
    /// content size is already the new one when `onResize` fires.
    func simulateResize(to newSize: Size<Pixels>) {
        contentSize = newSize
        onResize?(newSize, scaleFactor)
    }

    /// Deliver an input event the way `MetalHostView` does, and return what the
    /// window said about it.
    ///
    /// **This fake is the only reader of that answer.** In production it stops
    /// at `PlatformWindow.onInput`: `AppKitWindow` forwards it one hop and every
    /// `MetalHostView` event override discards it with `_ =` and calls no
    /// `super`, so AppKit never sees it and an unhandled event does not continue
    /// down the responder chain. The return value is still worth asserting —
    /// it is what `Window`'s keymap/`onKey`/`onInput` routing decided, and a
    /// test that ignored it would not notice a window that always claimed
    /// "unhandled" — but no test passing here says anything about AppKit.
    ///
    /// **A `.scrollWheel` event whose `timestamp` is left at `ScrollEvent`'s
    /// default (`0`) is stamped with `currentTime` before delivery.** Real
    /// AppKit always supplies a populated `NSEvent.timestamp`, so this is what
    /// stands in for that here — every test written before `ScrollEvent`
    /// gained a `timestamp` field constructs one with the implicit `0`, and
    /// this fallback reproduces exactly what `Window.applyScroll` used to
    /// stamp in that case (`lastTick`, which `currentTime` mirrors), so none of
    /// those tests observes any change. A test that wants to simulate the
    /// event's own clock diverging from the display link's last tick — a wheel
    /// event arriving after the link has paused and real time has moved on —
    /// sets `timestamp` explicitly and this leaves it untouched.
    ///
    /// **A `.scrollWheel` event's `location` is set to its `position`**, as
    /// both platforms deliver it (ruling `CI-J` item 4): an element makes it
    /// local, not the seam.
    @discardableResult
    func simulateInput(_ event: InputEvent) -> Bool {
        if case .scrollWheel(var scroll) = event {
            if scroll.timestamp == 0 { scroll.timestamp = currentTime }
            scroll.location = scroll.position
            return onInput?(.scrollWheel(scroll)) ?? false
        }
        return onInput?(event) ?? false
    }

    /// `renderer` shares one `Renderer` between several fake windows, as
    /// `AppKitPlatform` shares one across its windows (`RS-C`) — MetalView's
    /// per-window target tables are tested against exactly that (`MV-E` item
    /// 3); `nil` makes a fresh one.
    init(device: any MTLDevice, size: Int = 64, renderer: Renderer? = nil) throws {
        self.fakeSurface = try FakeRenderSurface(device: device, size: size)
        self.windowRenderer = MetalWindowRenderer(renderer: try renderer ?? Renderer(device: device),
                                                  surface: fakeSurface)
        self.contentSize = Size(width: Pixels(Float(size)), height: Pixels(Float(size)))
    }

    func startDisplayLink(_ tick: @escaping (Double) -> Void) {
        displayLinkStarted = true
        self.tick = tick
    }

    func setDisplayLinkPaused(_ paused: Bool) {
        pauseCalls.append(paused)
    }

    /// Every `beginExternalDrag` call, in order (ruling `DN-K`).
    private(set) var externalDrags: [([DragRepresentation], Point<Pixels>)] = []
    /// What `beginExternalDrag` answers; `false`, as SDL does, by default.
    var externalDragResult = false
    func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool {
        externalDrags.append((representations, position))
        return externalDragResult
    }

    /// Every `setDropOperation` call, in order (`DE-H`).
    private(set) var dropOperations: [PlatformDropOperation] = []
    func setDropOperation(_ operation: PlatformDropOperation) { dropOperations.append(operation) }

    /// Every `presentMenu` call, in order (ruling `MN-C` item 3).
    private(set) var presentedMenus: [(menu: PlatformMenu, at: Point<Pixels>)] = []
    /// What `presentMenu` answers; `false`, as SDL does, by default — so
    /// `Window` draws its in-window menu.
    var presentsMenusNatively = false
    func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool {
        presentedMenus.append((menu, position))
        return presentsMenusNatively
    }

    // MARK: Platform services (ruling `SV-B` item 4)

    /// Every `presentFileDialog` request, in order.
    private(set) var presentedFileDialogs: [PlatformFileDialog] = []
    /// What `presentFileDialog` answers; `true`, a platform that shows one, by
    /// default. A test delivers the answer with `simulateInput(.fileDialogResult(…))`.
    var presentsFileDialogs = true
    func presentFileDialog(_ dialog: PlatformFileDialog) -> Bool {
        presentedFileDialogs.append(dialog)
        return presentsFileDialogs
    }

    /// Every `presentAlert` request, in order.
    private(set) var presentedAlerts: [PlatformAlert] = []
    /// What `presentAlert` answers; `false`, as SDL does, by default — so
    /// `Window` draws its in-window alert (`presentMenu`'s default).
    var presentsAlertsNatively = false
    func presentAlert(_ alert: PlatformAlert) -> Bool {
        presentedAlerts.append(alert)
        return presentsAlertsNatively
    }

    /// Every `dismissPresentation` token, in order.
    private(set) var dismissedPresentations: [Int] = []
    func dismissPresentation(token: Int) { dismissedPresentations.append(token) }

    // MARK: Toolbar (ruling `MD-J` item 5)

    /// Every `setToolbar` argument, in order (`nil` for a removal).
    private(set) var toolbars: [PlatformToolbar?] = []
    /// What `setToolbar` answers; `true`, a platform that shows it natively
    /// (AppKit), by default — so no existing window draws a strip. A test
    /// delivers a control's outcome with `simulateInput(.toolbarAction(…))`.
    var toolbarIsNative = true
    func setToolbar(_ toolbar: PlatformToolbar?) -> Bool {
        toolbars.append(toolbar)
        return toolbarIsNative
    }

    /// One `setContentSizeLimits` call, with how many frames the surface had
    /// presented when it came (spec test 2.40: limits precede the first frame).
    struct ContentSizeLimitsCall {
        var minimum: Size<Pixels>?
        var maximum: Size<Pixels>?
        var presentsBefore: Int
    }
    /// Every `setContentSizeLimits` call, in order.
    private(set) var contentSizeLimitCalls: [ContentSizeLimitsCall] = []
    /// Records the call and, as a platform does (`SV-M`), resizes a content
    /// size outside the new limits into them, reporting it through `onResize`.
    func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?) {
        contentSizeLimitCalls.append(ContentSizeLimitsCall(minimum: minimum, maximum: maximum,
                                                           presentsBefore: fakeSurface.presentCalls))
        let lowW = minimum?.width.value ?? 0, lowH = minimum?.height.value ?? 0
        let highW = maximum?.width.value ?? .greatestFiniteMagnitude
        let highH = maximum?.height.value ?? .greatestFiniteMagnitude
        let clamped = Size(width: Pixels(min(max(contentSize.width.value, lowW), highW)),
                           height: Pixels(min(max(contentSize.height.value, lowH), highH)))
        if clamped != contentSize { simulateResize(to: clamped) }
    }

    // MARK: App shell (ruling `AS-H` item 4)

    /// The platform's question before a user's close (`AS-B` item 5).
    var onCloseRequest: (() -> Bool)?
    /// Whether the window has closed (``close()`` ran once).
    private(set) var isClosed = false
    /// Every ``close()`` call, a repeat and a request's included.
    private(set) var closeCalls = 0

    /// Closes without asking: counted, and ``onClose`` fires the first time
    /// only — as a platform's close does.
    func close() {
        closeCalls += 1
        guard !isClosed else { return }
        isClosed = true
        onClose?()
    }

    /// A user's close request, the way the close button or SDL's
    /// `SDL_EVENT_WINDOW_CLOSE_REQUESTED` makes one: ``onCloseRequest`` is
    /// asked and the window closes only on `true` (or with no handler).
    /// Answers whether it closed.
    @discardableResult
    func simulateCloseRequest() -> Bool {
        guard onCloseRequest?() ?? true else { return false }
        close()
        return true
    }

    /// Every `setDocumentEdited` argument, in order.
    private(set) var documentEditedCalls: [Bool] = []
    func setDocumentEdited(_ edited: Bool) { documentEditedCalls.append(edited) }

    /// Every `setRepresentedFilePath` argument, in order.
    private(set) var representedPaths: [String?] = []
    func setRepresentedFilePath(_ path: String?) { representedPaths.append(path) }

    /// Every `setTitleBarStyle` argument, in order.
    private(set) var titleBarStyles: [PlatformTitleBarStyle] = []
    /// What `setTitleBarStyle` answers; `true`, a platform that applies it
    /// (AppKit), by default.
    var titleBarStyleApplies = true
    /// How many frames the surface had presented at each `setTitleBarStyle`
    /// (test 2.22: `openWindow(windowStyle:)` applies before the first frame).
    private(set) var titleBarStylePresentsBefore: [Int] = []
    func setTitleBarStyle(_ style: PlatformTitleBarStyle) -> Bool {
        titleBarStyles.append(style)
        titleBarStylePresentsBefore.append(fakeSurface.presentCalls)
        return titleBarStyleApplies
    }

    /// Scripted by a test; zero, a standard title bar's, by default. A test
    /// that changes it reports the change itself (`simulateResize`), as
    /// AppKit's `contentLayoutRect` observation does.
    var titleBarInsets = Edges(all: Pixels(0))

    /// Every `performTitleBarPress` click count, in order.
    private(set) var titleBarPresses: [Int] = []
    /// What `performTitleBarPress` answers; `true` by default.
    var titleBarPressResult = true
    func performTitleBarPress(clickCount: Int) -> Bool {
        titleBarPresses.append(clickCount)
        return titleBarPressResult
    }

    /// Every `setTitleBarMetrics` pair, in order (`AS-R`).
    private(set) var titleBarMetricsRequests: [(height: Float?, controlsLeading: Float?)] = []
    /// What `setTitleBarMetrics` answers; `true` by default.
    var titleBarMetricsResult = true
    func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool {
        titleBarMetricsRequests.append((height, controlsLeading))
        return titleBarMetricsResult
    }

    /// Every `setWindowBackdrop` argument, in order (`WB-A`).
    private(set) var windowBackdropRequests: [WindowBackdrop] = []
    /// What `setWindowBackdrop` answers; `true` (AppKit) by default, `false` is SDL's.
    var windowBackdropResult = true
    func setWindowBackdrop(_ backdrop: WindowBackdrop) -> Bool {
        windowBackdropRequests.append(backdrop)
        return windowBackdropResult
    }

    /// How many times `Window` asked the platform to move the window for a
    /// `WindowDragGesture` (`WD-E`).
    private(set) var windowDrags = 0
    /// What `performWindowDrag` answers; `true` by default.
    var performsWindowDrag = true
    func performWindowDrag() -> Bool {
        windowDrags += 1
        return performsWindowDrag
    }

    /// Every `setSubtitle` and `setDismissEnabled` argument, in order (`AE-D`).
    private(set) var subtitleCalls: [String] = []
    private(set) var dismissEnabledCalls: [Bool] = []
    func setSubtitle(_ subtitle: String) { subtitleCalls.append(subtitle) }
    func setDismissEnabled(_ enabled: Bool) { dismissEnabledCalls.append(enabled) }

    /// Every `setWindowDragRegions` list, in order (`CW-F`).
    private(set) var windowDragRegionLists: [[Bounds<Pixels>]] = []
    /// What `setWindowDragRegions` answers; `false`, AppKit's answer, by default.
    var usesWindowDragRegions = false
    func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool {
        windowDragRegionLists.append(regions)
        return usesWindowDragRegions
    }

    /// Every `performWindowAction`, in order (`CW-F`).
    private(set) var windowActions: [PlatformWindowAction] = []
    func performWindowAction(_ action: PlatformWindowAction) -> Bool {
        windowActions.append(action)
        return true
    }

    /// Whether the platform draws its own window buttons; `true`, AppKit's answer, by default.
    var hasNativeWindowControls = true
    /// Scripted by a test.
    var isZoomed = false

    /// Delivers a drag from outside the window (ruling `DN-C`), as the
    /// platform's drop path would, and answers what the window answered.
    @discardableResult
    func simulateDrop(_ event: DropEvent) -> Bool {
        onInput?(.drop(event)) ?? false
    }

    /// Deliver a display-link tick at `timestamp`, the way a real
    /// `CADisplayLink` fires `displayLinkFired`. A test that needs a specific,
    /// non-zero timestamp on a window built with `startsDisplayLink: false`
    /// calls this directly instead — `simulateInput` is the analogous shape for
    /// input events.
    func simulateTick(timestamp: Double) {
        currentTime = timestamp
        tick?(timestamp)
    }
}

/// A `Window` over the fakes above.
///
/// `Window.init` is internal, so `@testable import MetalUI` reaches it with no
/// production change.
///
/// **Only the failure and idle paths are genuinely unreachable through
/// `App.openWindow`**, and for one shared reason: they need a surface that
/// refuses to vend a drawable, which the AppKit one does only for a window that
/// is off screen. The fake supplies `failsNextFrame`.
///
/// **Resize and appearance are NOT in that category**, and this doc said resize
/// was until it was measured. Both drive end to end through a real
/// `AppKitPlatform` window, synchronously and with no run-loop spin —
/// `aRealAppKitResizeDirtiesTheWindowAndTheNextFrameReflows` below, and
/// `theWindowReportsAContentSizeChangeThroughOnResize` /
/// `theWindowFollowsTheApplicationsEffectiveAppearance` in
/// `MetalUIPlatformTests`. The fake is used for them only because it is cheaper
/// to point at a size or an appearance than to reach through
/// `NSApplication.shared.windows` for the `NSWindow`.
@MainActor
func makeFakeWindow<Root: Element>(
    device: any MTLDevice,
    size: Int = 64,
    appearance: Appearance = .light,
    // False by default for the reason every other call site passes it: the
    // fake's `startDisplayLink` schedules nothing on its own, but leaving
    // `Window`'s registration path untaken keeps this indistinguishable from
    // every existing test that never drives a tick. A test that needs
    // `FakePlatformWindow.simulateTick(timestamp:)` to reach `Window` — the
    // frame-clock tests — passes `true` so `Window.init` hands the fake the
    // closure `simulateTick` fires.
    startsDisplayLink: Bool = false,
    // A window builds production frames, so anything with no lowering TRAPS
    // rather than reporting — `Window` never sets `reportsUnlowerableFields` —
    // and the process ends with no summary line. (Its `layoutAuthority:`
    // parameter went with the legacy authority at stage 9, `LR-FC`.)
    content: @escaping @MainActor () -> Root
) throws -> (Window, FakePlatformWindow) {
    let platformWindow = try FakePlatformWindow(device: device, size: size)
    platformWindow.appearance = appearance
    let window = Window(platformWindow: platformWindow,
                        startsDisplayLink: startsDisplayLink,
                        content: content)
    return (window, platformWindow)
}

struct NoMetalDevice: Error, CustomStringConvertible {
    var description: String { "no Metal device; run on macOS hardware" }
}

/// `makeFakeWindow` plus the default Metal device, for a test file that must
/// not `import Metal` itself.
///
/// **`AnimationTests.swift` cannot import Metal**, and the reason is a real
/// collision rather than taste: `Metal` re-exports `Foundation`, whose
/// `Dimension` (the `NSDimension` units base class) is ambiguous against
/// `MetalUICore.Dimension` — the type half of that file's fixtures are written
/// in. Measured, by importing it: 4 test files failed to compile and the
/// diagnostics ranged from "'Dimension' is ambiguous" to "unable to type-check
/// this expression in reasonable time".
@MainActor
func makeFakeWindowOnDefaultDevice<Root: Element>(
    size: Int = 64,
    startsDisplayLink: Bool = false,
    content: @escaping @MainActor () -> Root
) throws -> (Window, FakePlatformWindow) {
    guard let device = MTLCreateSystemDefaultDevice() else { throw NoMetalDevice() }
    return try makeFakeWindow(device: device, size: size,
                              startsDisplayLink: startsDisplayLink, content: content)
}

/// A `Platform` that records every `setApplicationIcon` call (ruling `AI-B`),
/// so `App.icon`'s contract (`AI-C`) can be pinned headless. Its windows are
/// `FakePlatformWindow`s over `device`; `run()` returns at once.
@MainActor
final class FakePlatform: Platform {
    private let device: any MTLDevice

    /// Every `setApplicationIcon` argument, in call order.
    private(set) var iconCalls: [[ImageTexture]] = []
    /// Every window `openWindow` returned, in order.
    private(set) var openedWindows: [FakePlatformWindow] = []

    init(device: any MTLDevice) {
        self.device = device
    }

    /// The side of every window `openWindow` makes, in points; 64 — the
    /// fake window's default — unless a test sets it.
    var windowSize = 64
    /// Every window's `toolbarIsNative` (`MD-J` item 5), set before the first
    /// frame `App.openWindow` draws; `true` by default.
    var windowsShowToolbars = true
    /// Every window's `windowBackdropResult` (`WB-C`), set before the first frame; `true` (AppKit) by default,
    /// `false` stands for SDL.
    var windowsShowBackdrops = true

    func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        let window = try FakePlatformWindow(device: device, size: windowSize)
        window.toolbarIsNative = windowsShowToolbars
        window.windowBackdropResult = windowsShowBackdrops
        window.title = title
        openedWindows.append(window)
        return window
    }

    func run() {}

    func setApplicationIcon(_ images: [ImageTexture]) {
        iconCalls.append(images)
    }

    /// Every `setMenuBar` argument, in call order (ruling `MN-I` item 3).
    private(set) var menuBars: [PlatformMenuBar] = []
    /// What `setMenuBar` answers (ruling `SG-A` item 1); `true`, a platform
    /// that shows the bar itself (AppKit), by default — so no existing window
    /// draws one. `false` stands for SDL: every window of an app declaring
    /// `commands` draws the bar. Set before `App.init`, which installs it.
    var menuBarIsNative = true

    func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool {
        menuBars.append(menuBar)
        return menuBarIsNative
    }

    // MARK: App shell (ruling `AS-H` item 4)

    /// The platform's question before a termination it starts (`AS-C`).
    var onTerminateRequest: (() -> CloseRequestReply)?
    /// Every `replyToTerminateRequest` argument, in order.
    private(set) var terminateReplies: [Bool] = []
    /// How many times `terminate()` was called.
    private(set) var terminateCalls = 0

    func replyToTerminateRequest(_ shouldTerminate: Bool) { terminateReplies.append(shouldTerminate) }
    func terminate() { terminateCalls += 1 }
    var activateCalls = 0
    func activate() { activateCalls += 1 }

    /// A termination request the way ⌘Q or `SDL_EVENT_QUIT` makes one: the
    /// handler's answer, `.now` with none.
    func simulateTerminateRequest() -> CloseRequestReply {
        onTerminateRequest?() ?? .now
    }

    /// URL batches that arrived before ``onOpenURLs`` was set.
    private var parkedURLs: [(urls: [String], sender: OpenSender?)] = []
    private(set) var openSender: OpenSender?
    /// Assigning a handler delivers the parked batches, each once — the
    /// platforms' parking (`AS-G` item 4).
    var onOpenURLs: (([String]) -> Void)? {
        didSet {
            guard let onOpenURLs, !parkedURLs.isEmpty else { return }
            let parked = parkedURLs
            parkedURLs = []
            for batch in parked { deliver(batch.urls, from: batch.sender, to: onOpenURLs) }
        }
    }

    /// Documents opened through the application, as `application(_:open:)`
    /// or SDL's window-0 drop delivers them — or parked.
    func simulateOpenURLs(_ urls: [String], sender: OpenSender? = nil) {
        if let onOpenURLs { deliver(urls, from: sender, to: onOpenURLs) } else { parkedURLs.append((urls, sender)) }
    }

    private func deliver(_ urls: [String], from sender: OpenSender?, to handler: ([String]) -> Void) {
        openSender = sender
        handler(urls)
        openSender = nil
    }
}

extension Window {
    /// Drops the focus the window seated on its first draw (`FC-E`) and draws the frame that shows it gone. A test
    /// whose premise is "nothing is focused" calls this right after the first `drawFrameIfNeeded()`; the seat is a
    /// plain focus, so `focus(nil)` clears it exactly as it clears any (probe `L3`).
    func clearTheFirstDrawSeat() {
        focus(nil)
        drawFrameIfNeeded()
    }
}
