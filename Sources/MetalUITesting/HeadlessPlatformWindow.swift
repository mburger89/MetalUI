import MetalUI
import MetalUIPlatform
import MetalUIScene

/// A `PlatformWindow` with no screen behind it (ruling `HT-D`): it implements
/// **every** requirement honestly — what the window asks of its platform is
/// recorded, in call order, and the platform's own events (input, display-link
/// ticks, resizes, scale and appearance changes, key state, Reduce Motion,
/// close requests, accessibility requests) are simulated by the test.
///
/// Presentation answers are ``Options``: the defaults are AppKit's (menus,
/// alerts, file dialogs and the toolbar shown natively — recorded here, and
/// answered by the test), `false` gives SDL's (the window draws them itself).
/// ``TestWindow`` drives one for you; use this class directly to host a
/// `Window` your own way. MetalUI-only (`HT-B`).
@MainActor
public final class HeadlessPlatformWindow: PlatformWindow {
    /// How the window answers its platform questions, and the state it opens
    /// in. Every field defaults to AppKit's answer.
    public struct Options: Sendable, Equatable {
        /// The system appearance the window opens with (``ColorScheme``).
        public var appearance: Appearance
        /// The backing scale factor the window opens with.
        public var scaleFactor: Float
        /// What `presentMenu` answers: `true` (AppKit) records the menu for
        /// the test to answer; `false` (SDL) makes the window draw it.
        public var presentsMenusNatively: Bool
        /// What `presentAlert` answers: `true` (AppKit) records the alert;
        /// `false` (SDL) makes the window draw it.
        public var presentsAlertsNatively: Bool
        /// What `presentFileDialog` answers: `true` records the dialog for the
        /// test to answer; `false` makes the window complete it as unavailable.
        public var presentsFileDialogs: Bool
        /// What `showQuickLook` answers (`SV-BD`): `true` (AppKit) records the preview; `false` (SDL) makes
        /// the window write the `.quickLookPreview` binding `nil`. Set after `init`.
        public var showsQuickLook: Bool = true
        /// What `setToolbar` answers: `true` (AppKit) records the toolbar;
        /// `false` (SDL) makes the window draw its toolbar strip.
        public var showsToolbarNatively: Bool
        /// What `setTitleBarStyle` answers: `true` (AppKit) or `false` (SDL).
        public var appliesTitleBarStyle: Bool
        /// What `setTitleBarMetrics` answers: `true` (AppKit, SDL) or `false` for a platform that keeps
        /// the system band (`AS-R`).
        public var appliesTitleBarMetrics: Bool
        /// What `setWindowBackdrop` answers: `true` (AppKit) or `false` (SDL: `Window` fills the window itself, `WB-C`).
        public var appliesWindowBackdrop: Bool
        /// What `beginExternalDrag` answers: `false` (SDL) keeps a drag in the
        /// window.
        public var externalDragResult: Bool
        /// Whether an accessibility client is already running when the window
        /// opens: the window then activates the accessibility tree as soon as
        /// `Window` installs its request handler, so the tree is in the first
        /// frame (ruling `HT-D` item 4).
        public var accessibilityClientActive: Bool
        /// What `performWindowDrag` answers: `true` (AppKit, during a drag) or
        /// `false` (SDL).
        public var performsWindowDrag: Bool
        /// Whether Reduce Transparency is on when the window opens (`false`,
        /// AppKit's answer with the setting off); ``HeadlessPlatformWindow/simulateReduceTransparencyChange(to:)``
        /// changes it later.
        public var accessibilityReduceTransparency: Bool
        /// The display-accessibility settings when the window opens (`AD-H`): AppKit's answer
        /// with nothing turned on (standard contrast, Auto-Play Animated Images `true`);
        /// ``HeadlessPlatformWindow/simulateAccessibilityDisplaySettingsChange(to:)`` changes
        /// them later.
        public var accessibilityDisplaySettings: AccessibilityDisplaySettings
        /// What `setWindowDragRegions` answers: `true` (SDL) makes `Window` compute and publish drag
        /// regions; `false` (AppKit) is asked once and never computed for (`CW-F`).
        public var usesWindowDragRegions: Bool
        /// ``HeadlessPlatformWindow/hasNativeWindowControls``: `true` (AppKit's traffic lights) draws no
        /// strip; `false` (SDL) makes the window draw its three buttons (`CW-C`).
        public var hasNativeWindowControls: Bool
        /// Whether the window opens zoomed (``HeadlessPlatformWindow/isZoomed``).
        public var isZoomed: Bool
        /// The insets ``HeadlessPlatformWindow/titleBarInsets`` takes while the hidden style is applied, or
        /// `nil` to leave them as the test sets them (`CW-D`): SDL's band and cluster for ``sdlChrome``.
        public var hiddenTitleBarInsets: Edges<Pixels>?
        /// Whether a `.later` clipboard representation is exported when a consumer reads it (`true`,
        /// AppKit's answer) or at write time (`false`, SDL's); ``HeadlessPlatformWindow/clipboardExportCount``
        /// counts the exports (`CP-F`).
        public var clipboardExportsLazily: Bool
        /// Whether the window answers as a host of text input, as the iOS backend does (`UT-A`, record 521): `Window` then keeps
        /// a text-input runtime and gives this window a client for the focused text. `false`, AppKit's and SDL's answer, makes no
        /// runtime.
        public var hostsTextInput: Bool
        /// The traits the window opens with (`UC-A`): a desktop's; `.touch` shows iOS styles on any host.
        public var interfaceTraits: PlatformInterfaceTraits

        /// SDL's answers under `.hiddenTitleBar` (`CW-B`…`CW-F`): the style applies, drag regions are used,
        /// there are no native window buttons, and the insets are the band, 32, and the three-button
        /// cluster's 138 on the right.
        public static var sdlChrome: Options {
            Options(appliesTitleBarStyle: true, usesWindowDragRegions: true, hasNativeWindowControls: false,
                    hiddenTitleBarInsets: Edges(top: Pixels(32), right: Pixels(138), bottom: Pixels(0),
                                                left: Pixels(0)))
        }

        /// Options with every field given, each defaulting to AppKit's answer.
        public init(appearance: Appearance = .light, scaleFactor: Float = 1,
                    presentsMenusNatively: Bool = true, presentsAlertsNatively: Bool = true,
                    presentsFileDialogs: Bool = true, showsToolbarNatively: Bool = true,
                    appliesTitleBarStyle: Bool = true, externalDragResult: Bool = false,
                    accessibilityClientActive: Bool = true, performsWindowDrag: Bool = true,
                    accessibilityReduceTransparency: Bool = false,
                    accessibilityDisplaySettings: AccessibilityDisplaySettings = AccessibilityDisplaySettings(playAnimatedImages: true),
                    usesWindowDragRegions: Bool = false, hasNativeWindowControls: Bool = true,
                    isZoomed: Bool = false, hiddenTitleBarInsets: Edges<Pixels>? = nil,
                    clipboardExportsLazily: Bool = true, appliesTitleBarMetrics: Bool = true,
                    appliesWindowBackdrop: Bool = true, hostsTextInput: Bool = false,
                    interfaceTraits: PlatformInterfaceTraits = .desktop) {
            self.hostsTextInput = hostsTextInput
            self.interfaceTraits = interfaceTraits
            self.appliesTitleBarMetrics = appliesTitleBarMetrics
            self.appliesWindowBackdrop = appliesWindowBackdrop
            self.appearance = appearance
            self.scaleFactor = scaleFactor
            self.presentsMenusNatively = presentsMenusNatively
            self.presentsAlertsNatively = presentsAlertsNatively
            self.presentsFileDialogs = presentsFileDialogs
            self.showsToolbarNatively = showsToolbarNatively
            self.appliesTitleBarStyle = appliesTitleBarStyle
            self.externalDragResult = externalDragResult
            self.accessibilityClientActive = accessibilityClientActive
            self.performsWindowDrag = performsWindowDrag
            self.accessibilityReduceTransparency = accessibilityReduceTransparency
            self.accessibilityDisplaySettings = accessibilityDisplaySettings
            self.usesWindowDragRegions = usesWindowDragRegions
            self.hasNativeWindowControls = hasNativeWindowControls
            self.isZoomed = isZoomed
            self.hiddenTitleBarInsets = hiddenTitleBarInsets
            self.clipboardExportsLazily = clipboardExportsLazily
        }
    }

    /// The answers this window gives (read at each question).
    public var options: Options

    /// The renderer frames are presented through.
    public let headlessRenderer: HeadlessWindowRenderer

    /// A headless window of content size `size` in `options`' state.
    public init(title: String, size: Size<Pixels>, options: Options = Options()) {
        self.options = options
        self.contentSize = size
        self.scaleFactor = options.scaleFactor
        self.appearance = options.appearance
        self.accessibilityReduceTransparency = options.accessibilityReduceTransparency
        self.accessibilityDisplaySettings = options.accessibilityDisplaySettings
        self.isZoomed = options.isZoomed
        self.interfaceTraits = options.interfaceTraits
        self.headlessRenderer = HeadlessWindowRenderer(scaleFactor: options.scaleFactor)
        self.title = title
        self.titleWrites = []
    }

    // MARK: Geometry and state

    /// The content size in window points; changed by ``simulateResize(to:)``
    /// and by content size limits the window sets.
    public private(set) var contentSize: Size<Pixels>
    /// The backing scale factor; changed by ``simulateScaleFactorChange(to:)``.
    public private(set) var scaleFactor: Float
    /// ``headlessRenderer``.
    public var renderer: any WindowRenderer { headlessRenderer }
    /// The window title; every assignment is recorded in ``titleWrites``.
    public var title: String {
        didSet { titleWrites.append(title) }
    }
    /// Every assignment to ``title`` after the window was made, in order.
    public private(set) var titleWrites: [String]
    /// The system appearance; changed by ``simulateAppearanceChange(to:)``.
    public private(set) var appearance: Appearance
    /// The key state; `.key` until ``simulateControlActiveStateChange(to:)``.
    public private(set) var controlActiveState: ControlActiveState = .key
    /// Reduce Motion; `false` until ``simulateReduceMotionChange(to:)``.
    public private(set) var accessibilityReduceMotion = false
    /// Reduce Transparency; ``Options/accessibilityReduceTransparency`` until
    /// ``simulateReduceTransparencyChange(to:)``.
    public private(set) var accessibilityReduceTransparency: Bool
    /// The display-accessibility settings; ``Options/accessibilityDisplaySettings`` until
    /// ``simulateAccessibilityDisplaySettingsChange(to:)`` (`AD-H`).
    public private(set) var accessibilityDisplaySettings: AccessibilityDisplaySettings

    // MARK: Callbacks the window installs

    /// Installed by `Window`; ``simulateInput(_:)`` calls it.
    public var onInput: ((InputEvent) -> Bool)?
    /// Installed by `Window`; resizes and scale changes call it.
    public var onResize: ((Size<Pixels>, Float) -> Void)?
    /// Installed by `Window`; ``simulateAppearanceChange(to:)`` calls it.
    public var onAppearanceChange: ((Appearance) -> Void)?
    /// Installed by `Window`; ``simulateControlActiveStateChange(to:)`` calls it.
    public var onControlActiveStateChange: ((ControlActiveState) -> Void)?
    /// Installed by `Window`; ``simulateReduceMotionChange(to:)`` calls it.
    public var onAccessibilityReduceMotionChange: ((Bool) -> Void)?
    /// Installed by `Window`; ``simulateReduceTransparencyChange(to:)`` calls it.
    public var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)?
    /// Installed by `Window`; ``simulateAccessibilityDisplaySettingsChange(to:)`` calls it.
    public var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?
    /// Installed by the app; fires once when the window closes.
    public var onClose: (() -> Void)?
    /// Installed by `Window`; asked by ``simulateCloseRequest()``.
    public var onCloseRequest: (() -> Bool)?

    // MARK: Text input (`UT-A`, record 521)

    /// Every client the window gave this window, in order (`nil`: none), recorded by `HeadlessPlatformWindow+TextInput.swift`.
    package internal(set) var textInputClients: [(any TextInputClient)?] = []
    /// Every change the window reported for its client other than through a call this host made, in order.
    package internal(set) var textInputChanges: [TextInputChange] = []
    /// The keyboard's overlap as a test sets it (`setKeyboardOverlap(_:)`).
    package internal(set) var keyboardOverlapValue = KeyboardOverlap(height: Pixels(0), isMoving: false)
    /// Installed by `Window`; `setKeyboardOverlap(_:)` calls it.
    package var onKeyboardOverlapChangeHandler: (() -> Void)?

    // MARK: Native views (`NV-J`, record 488)

    /// Whether this window answers as a host of native views (`true`, AppKit's answer) or as one that cannot (`false`, SDL's:
    /// `Window` lays a hosted element out and shows nothing). `package`: a test's switch, not an `Options` field.
    package var hostsNativeViews = true
    /// The views attached now, by token.
    package internal(set) var attachedNativeViews: [NativeViewToken: AnyObject] = [:]
    /// Every attach, detach and placement call, in order (`NV-K`).
    package internal(set) var nativeViewEvents: [NativeViewEvent] = []
    /// Every placement list the window sent, in order; a list is sent only when it changed.
    package internal(set) var nativeViewPlacementLists: [[NativeViewPlacement]] = []
    /// Stage 2 and later: installed by `Window`, never called by stage 1.
    package var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)?
    package var onNativeFocus: (@MainActor (NativeFocusEvent) -> Void)?
    package var onNativeKeyEquivalent: (@MainActor (KeyEvent) -> Bool)?
    /// Every `focusNativeView` call the window made, in order, and how many `resignNativeFocus` calls (`NV-H`); whether the
    /// recorder answers a request with a view that took focus.
    package internal(set) var nativeFocusRequests: [(token: NativeViewToken, direction: NativeFocusDirection)] = []
    package internal(set) var nativeFocusResigns = 0
    package var nativeFocusAccepts = true
    package var onNativeIntrinsicSizeChange: (@MainActor () -> Void)?
    package var onNativeTouch: (@MainActor (TouchEvent) -> NativeTouchVerdict)?
    package var isNativeViewInsideScroller: (@MainActor (NativeViewToken) -> Bool)?
    /// The `synced` flag of every `prepareNativeFrame` call, in order (`NV-E`).
    package internal(set) var nativeFrameSyncFlags: [Bool] = []
    /// Every `setBypassesBackpressure` call, in order (`FP-X`).
    package internal(set) var backpressureBypassCalls: [Bool] = []
    /// The overlay cut of every `prepareNativeFrame` call (`nil`: not split), and every show or hide of the overlay layer the
    /// window asked for (`NV-D`).
    package internal(set) var nativeOverlayCuts: [SceneCut?] = []
    package internal(set) var nativeOverlayVisibility: [Bool] = []
    /// Installed by `Window` (`UV-D`): the headless window scrolls for an accessibility client as a touch window does, so the
    /// wiring is reachable from the root package. Nothing calls it unless a test does.
    package var onAccessibilityScroll: ((AccessibilityScrollRequest) -> AccessibilityScrollStatus?)?
    /// Installed by `Window` (`UV-F`): the core's client for a text node, asked only by a reading client (a test).
    package var onAccessibilityTextClient: ((AccessibilityNodeID) -> (any TextInputClient)?)?
    /// Installed by `Window`; ``simulateAccessibilityRequest(_:)`` calls it.
    /// With ``Options/accessibilityClientActive`` the first handler installed
    /// is sent `.activate` at once (`HT-D` item 4).
    public var onAccessibilityRequest: ((AccessibilityRequest) -> Bool)? {
        didSet {
            guard options.accessibilityClientActive, !hasActivatedAccessibility,
                  let handler = onAccessibilityRequest else { return }
            hasActivatedAccessibility = true
            _ = handler(.activate)
        }
    }
    private var hasActivatedAccessibility = false

    // MARK: Recorded requests

    /// Every `setPreferredColorScheme` argument, in order.
    public private(set) var preferredColorSchemeRequests: [ColorScheme?] = []
    /// Every `setPointerStyle` argument, in order.
    public private(set) var pointerStyles: [PlatformPointerStyle] = []
    /// Every URL `openURL(_:)` was asked to open, in order (a link click's default action, `LI-D`). Nothing is
    /// opened: a test reads this instead of a browser.
    public private(set) var openedURLs: [String] = []
    /// Every `setTextInputArea` argument, in order; a non-`nil` last entry
    /// means a text field has the caret.
    public private(set) var textInputAreas: [Bounds<Pixels>?] = []
    /// Every `setRawOptionKeys` argument, in order (`TRM-X`).
    public private(set) var rawOptionKeyRequests: [Bool] = []
    /// Every `setRawKeypadKeys` argument, in order (`TRM-BM`).
    public private(set) var rawKeypadKeyRequests: [Bool] = []
    /// Every `setSecureTextInput` argument, in order (`SCF-B`): `[true, false]` is one enable and one disable.
    public private(set) var secureTextInputRequests: [Bool] = []
    /// Every `setContentSizeLimits` call, in order.
    public private(set) var contentSizeLimits: [(minimum: Size<Pixels>?, maximum: Size<Pixels>?)] = []
    /// Every `setDocumentEdited` argument, in order.
    public private(set) var documentEditedCalls: [Bool] = []
    /// Every `setRepresentedFilePath` argument, in order.
    public private(set) var representedPaths: [String?] = []
    /// Every `setTitleBarStyle` argument, in order.
    public private(set) var titleBarStyles: [PlatformTitleBarStyle] = []
    /// Every `setTitleBarMetrics` pair, in order (`AS-R`).
    public private(set) var titleBarMetricsRequests: [(height: Float?, controlsLeading: Float?)] = []
    /// The style last applied, and the metrics last accepted, so the hidden insets can be recomputed.
    private var appliedTitleBarStyle = PlatformTitleBarStyle.standard
    private var acceptedTitleBarMetrics: (height: Float?, controlsLeading: Float?) = (nil, nil)

    /// The width of the three window buttons, `leading` to the zoom button's right edge (AppKit, measured).
    public static let controlsClusterWidth: Float = 60

    /// Recomputes ``titleBarInsets`` from ``Options/hiddenTitleBarInsets`` and the accepted metrics (`AS-R`):
    /// `top` is the chosen height, and where the buttons sit on the left (`left > 0`) the inset moves them,
    /// `left` becoming `leading + controlsClusterWidth`. A right-hand cluster ignores the inset. Zero under
    /// the standard style. Does nothing without `hiddenTitleBarInsets`, which a test sets by hand.
    private func recomputeHiddenInsets() {
        guard options.appliesTitleBarStyle, var insets = options.hiddenTitleBarInsets else { return }
        if appliedTitleBarStyle != .hidden { titleBarInsets = Edges(all: Pixels(0)); return }
        if let height = acceptedTitleBarMetrics.height { insets.top = Pixels(height) }
        if let leading = acceptedTitleBarMetrics.controlsLeading, insets.left.value > 0 {
            insets.left = Pixels(leading + Self.controlsClusterWidth)
        }
        titleBarInsets = insets
    }

    /// Records the pair and, where ``Options/appliesTitleBarMetrics``, recomputes the hidden insets
    /// (`AS-R`); answers that option.
    public func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool {
        titleBarMetricsRequests.append((height, controlsLeading))
        guard options.appliesTitleBarMetrics else { return false }
        acceptedTitleBarMetrics = (height, controlsLeading)
        recomputeHiddenInsets()
        return true
    }

    /// Every `setWindowBackdrop` argument, in order (`WB-A`).
    public private(set) var windowBackdropRequests: [WindowBackdrop] = []

    /// Records the backdrop and answers ``Options/appliesWindowBackdrop``.
    public func setWindowBackdrop(_ backdrop: WindowBackdrop) -> Bool {
        windowBackdropRequests.append(backdrop)
        return options.appliesWindowBackdrop
    }

    /// Every `performTitleBarPress` click count, in order.
    public private(set) var titleBarPresses: [Int] = []
    /// How many times `Window` asked the platform to move the window for a
    /// `WindowDragGesture` (`performWindowDrag()`, ruling `WD-E`).
    public private(set) var windowDrags = 0
    /// The last list `Window` published through `setWindowDragRegions` (`CW-E`); empty before any.
    public private(set) var windowDragRegions: [Bounds<Pixels>] = []
    /// How many times `Window` called `setWindowDragRegions`, the opening ask (with `[]`) included.
    public private(set) var windowDragRegionPublishes = 0
    /// Every `performWindowAction`, in order (`CW-F`).
    public private(set) var windowActions: [PlatformWindowAction] = []
    /// Every `beginExternalDrag` call, in order.
    public private(set) var externalDrags: [([DragRepresentation], Point<Pixels>)] = []
    /// Every `setDropOperation` call, in order (`DE-H`, `HT-X` 1).
    public private(set) var dropOperations: [PlatformDropOperation] = []
    /// Every `presentMenu` call, in order.
    public private(set) var presentedMenus: [(menu: PlatformMenu, at: Point<Pixels>)] = []
    /// Every `presentAlert` request, in order.
    public private(set) var presentedAlerts: [PlatformAlert] = []
    /// Every `presentFileDialog` request, in order.
    public private(set) var presentedFileDialogs: [PlatformFileDialog] = []
    /// Every `dismissPresentation` token, in order.
    public private(set) var dismissedPresentations: [Int] = []
    /// Every `showQuickLook` request, in order (`SV-BD`).
    public private(set) var quickLookRequests: [PlatformQuickLook] = []
    /// How many times the window asked for the Quick Look preview to be hidden (`SV-BD`).
    public private(set) var quickLookHides = 0
    /// What the preview shows now: the last `showQuickLook` that answered `true`, until a `hideQuickLook`.
    public private(set) var quickLookShown: PlatformQuickLook?
    /// Every `setToolbar` argument, in order (`nil` for a removal).
    public private(set) var toolbars: [PlatformToolbar?] = []
    /// The trees the window published — only the latest unless
    /// ``keepsAccessibilityHistory`` (a benchmark must not grow an array per
    /// frame).
    public private(set) var publishedAccessibilityTrees: [AccessibilityTree] = []
    /// Keeps every published tree in ``publishedAccessibilityTrees``.
    public var keepsAccessibilityHistory = false
    /// Every `setDisplayLinkPaused` argument, in order.
    public private(set) var displayLinkPauses: [Bool] = []
    /// The window's clipboard items, private to it (rulings `CB-K`, `CP-E`): every write replaces all
    /// of it, text included. `HeadlessPlatformWindow+Clipboard.swift` reads and writes it.
    var clipboardStore: [ClipboardItem] = []
    /// The closure `Window` installed through `setClipboardChangeHandler(_:)` (`CP-G`).
    var clipboardChangeHandler: (@MainActor () -> Void)?
    /// How many `.later` representations have been exported so far (`CP-F`): at write time with
    /// ``Options/clipboardExportsLazily`` `false`, else at each read of one.
    public internal(set) var clipboardExportCount = 0
    /// Every `setClipboardCommands` argument, in call order (`CB-E`).
    public private(set) var clipboardCommandRequests: [ClipboardCommands] = []
    /// Whether the window has closed.
    public private(set) var isClosed = false
    /// How far a title bar overlaps the content; zero by default. A test that
    /// changes it reports the change with ``simulateResize(to:)``.
    public var titleBarInsets = Edges(all: Pixels(0))

    /// The display link's callback, fired by ``simulateTick(timestamp:)``.
    private var tick: ((Double) -> Void)?
    /// The timestamp of the last ``simulateTick(timestamp:)``, stamped on a
    /// wheel event that carries none.
    private var currentTime: Double = 0

    // MARK: PlatformWindow requirements

    /// Records the request.
    public func setPreferredColorScheme(_ colorScheme: ColorScheme?) {
        preferredColorSchemeRequests.append(colorScheme)
    }

    /// Records the tree (only the latest unless ``keepsAccessibilityHistory``).
    public func publishAccessibilityTree(_ tree: AccessibilityTree) {
        if keepsAccessibilityHistory {
            publishedAccessibilityTrees.append(tree)
        } else {
            publishedAccessibilityTrees = [tree]
        }
    }

    /// Records the hint in ``rawOptionKeyRequests`` (`TRM-X`).
    public func setRawOptionKeys(_ raw: Bool) { rawOptionKeyRequests.append(raw) }

    /// Records the request in ``secureTextInputRequests`` (`SCF-B`).
    public func setSecureTextInput(_ secure: Bool) { secureTextInputRequests.append(secure) }

    /// Records the hint in ``rawKeypadKeyRequests`` (`TRM-BM`).
    public func setRawKeypadKeys(_ raw: Bool) { rawKeypadKeyRequests.append(raw) }

    /// Records the caret rect (`nil`: text input stopped).
    /// A `nil` caret discards the input method's marked text with no event to
    /// `Window`, as `MetalHostView.textInputCaret.didSet` does (ruling `IM-C`).
    public func setTextInputArea(_ caret: Bounds<Pixels>?) {
        textInputAreas.append(caret)
        if caret == nil { markedText = "" }
    }

    /// The input method's current marked text, as `MetalHostView.markedText`
    /// holds it: set by a delivered `.textComposition`, cleared by a delivered
    /// `.textInput` and when the caret goes (ruling `IM-C`).
    public private(set) var markedText: String = ""

    /// Records the argument in ``clipboardCommandRequests``.
    public func setClipboardCommands(_ commands: ClipboardCommands) {
        clipboardCommandRequests.append(commands)
    }

    /// Keeps `tick` for ``simulateTick(timestamp:)``; nothing fires on its own.
    public func startDisplayLink(_ tick: @escaping (Double) -> Void) { self.tick = tick }

    /// Records the call and answers ``Options/externalDragResult``.
    public func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool {
        externalDrags.append((representations, position))
        return options.externalDragResult
    }

    /// Records the operation (`DE-H`).
    public func setDropOperation(_ operation: PlatformDropOperation) { dropOperations.append(operation) }

    /// Records the menu and answers ``Options/presentsMenusNatively``.
    public func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool {
        presentedMenus.append((menu, position))
        return options.presentsMenusNatively
    }

    /// Records the dialog and answers ``Options/presentsFileDialogs``.
    public func presentFileDialog(_ dialog: PlatformFileDialog) -> Bool {
        presentedFileDialogs.append(dialog)
        return options.presentsFileDialogs
    }

    /// Records the alert and answers ``Options/presentsAlertsNatively``.
    public func presentAlert(_ alert: PlatformAlert) -> Bool {
        presentedAlerts.append(alert)
        return options.presentsAlertsNatively
    }

    /// Records the token.
    public func dismissPresentation(token: Int) { dismissedPresentations.append(token) }

    /// Records the preview and answers ``Options/showsQuickLook`` (`SV-BD`).
    public func showQuickLook(_ preview: PlatformQuickLook) -> Bool {
        quickLookRequests.append(preview)
        if options.showsQuickLook { quickLookShown = preview }
        return options.showsQuickLook
    }

    /// The user's close, as the platform's preview would have it: nothing is shown any more (`SV-BD`).
    func userClosedQuickLook() { quickLookShown = nil }

    /// The user's paging: the preview now shows `index` (`SV-BD`).
    func userPagedQuickLook(to index: Int) { quickLookShown?.index = index }

    /// Counts the hide (`SV-BD`).
    public func hideQuickLook() {
        quickLookHides += 1
        quickLookShown = nil
    }

    /// Records the limits and, as a platform does (`SV-M`), resizes a content
    /// size outside them into them, reporting it through `onResize`.
    public func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?) {
        contentSizeLimits.append((minimum, maximum))
        let lowW = minimum?.width.value ?? 0, lowH = minimum?.height.value ?? 0
        let highW = maximum?.width.value ?? .greatestFiniteMagnitude
        let highH = maximum?.height.value ?? .greatestFiniteMagnitude
        let clamped = Size(width: Pixels(min(max(contentSize.width.value, lowW), highW)),
                           height: Pixels(min(max(contentSize.height.value, lowH), highH)))
        if clamped != contentSize { simulateResize(to: clamped) }
    }

    /// Records the toolbar and answers ``Options/showsToolbarNatively``.
    public func setToolbar(_ toolbar: PlatformToolbar?) -> Bool {
        toolbars.append(toolbar)
        return options.showsToolbarNatively
    }

    /// Records the style.
    public func setPointerStyle(_ style: PlatformPointerStyle) { pointerStyles.append(style) }

    /// Records the URL in ``openedURLs`` and answers `true`, as a platform that opened it would (`LI-D`, `HT-X` 1).
    public func openURL(_ url: String) -> Bool {
        openedURLs.append(url)
        return true
    }

    /// Counts the call and does what a platform that honoured it does (`WA-A`, `HT-X` 1): a minimised
    /// window is restored (``isMiniaturized`` becomes `false`), and the window is key and frontmost.
    public func orderFrontAndMakeKey() {
        orderFrontCalls += 1
        isMiniaturized = false
        isFrontmost = true
        isKey = true
    }

    /// How many times ``orderFrontAndMakeKey()`` was called.
    public private(set) var orderFrontCalls = 0
    /// Whether the window is minimised; a test may set it. ``orderFrontAndMakeKey()`` clears it.
    public var isMiniaturized = false
    /// Whether ``orderFrontAndMakeKey()`` made the window frontmost.
    public private(set) var isFrontmost = false
    /// Whether ``orderFrontAndMakeKey()`` made the window the key window.
    public private(set) var isKey = false

    /// Records the call.
    public func setDisplayLinkPaused(_ paused: Bool) { displayLinkPauses.append(paused) }

    /// Closes without asking: ``onClose`` fires the first time only.
    public func close() {
        guard !isClosed else { return }
        isClosed = true
        onClose?()
    }

    /// Records the marker.
    public func setDocumentEdited(_ edited: Bool) { documentEditedCalls.append(edited) }

    /// Records the path.
    public func setRepresentedFilePath(_ path: String?) { representedPaths.append(path) }

    /// Records the style and answers ``Options/appliesTitleBarStyle``.
    public func setTitleBarStyle(_ style: PlatformTitleBarStyle) -> Bool {
        titleBarStyles.append(style)
        appliedTitleBarStyle = style
        recomputeHiddenInsets()
        return options.appliesTitleBarStyle
    }

    /// Records the click count and answers `false`: a headless window has no
    /// title bar to drag or zoom.
    public func performTitleBarPress(clickCount: Int) -> Bool {
        titleBarPresses.append(clickCount)
        return false
    }

    /// Every `setSubtitle(_:)` argument, in order (`AE-D`).
    public private(set) var subtitleWrites: [String] = []
    /// Records the subtitle and changes nothing: a headless window has no title bar to show it.
    public func setSubtitle(_ subtitle: String) { subtitleWrites.append(subtitle) }

    /// Every `setDismissEnabled(_:)` argument, in order (`AE-D`).
    public private(set) var dismissEnabledCalls: [Bool] = []
    /// Records the value and changes nothing: a headless window has no close button to disable.
    public func setDismissEnabled(_ enabled: Bool) { dismissEnabledCalls.append(enabled) }

    /// Records the request and answers `Options.performsWindowDrag`.
    public func performWindowDrag() -> Bool {
        windowDrags += 1
        return options.performsWindowDrag
    }

    /// Records the list and answers ``Options/usesWindowDragRegions``.
    public func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool {
        windowDragRegions = regions
        windowDragRegionPublishes += 1
        return options.usesWindowDragRegions
    }

    /// Records the action and answers `true`; a zoom toggles ``isZoomed`` as a platform that honoured it
    /// does; a minimise sets ``isMiniaturized``.
    public func performWindowAction(_ action: PlatformWindowAction) -> Bool {
        windowActions.append(action)
        if action == .toggleZoom { isZoomed.toggle() }
        if action == .minimize { isMiniaturized = true }
        return true
    }

    /// ``Options/hasNativeWindowControls``.
    public var hasNativeWindowControls: Bool { options.hasNativeWindowControls }

    /// Whether the window is zoomed: ``Options/isZoomed`` at open, toggled by a `.toggleZoom` action; a test
    /// may set it (and report the change with ``simulateResize(to:)``).
    public var isZoomed: Bool

    // MARK: Simulated platform events

    /// Delivers `event` as the platform would and answers what the window
    /// said. A wheel event's `location` is set to its `position` and, when
    /// its `timestamp` is 0, it is stamped with the last tick's.
    @discardableResult
    public func simulateInput(_ event: InputEvent) -> Bool {
        if case .scrollWheel(var scroll) = event {
            if scroll.timestamp == 0 { scroll.timestamp = currentTime }
            scroll.location = scroll.position
            return onInput?(.scrollWheel(scroll)) ?? false
        }
        switch event {
        case .textComposition(let composition): markedText = composition.text
        case .textInput: markedText = ""
        default: break
        }
        return onInput?(event) ?? false
    }

    /// Fires one display-link tick at `timestamp` (seconds).
    public func simulateTick(timestamp: Double) {
        currentTime = timestamp
        tick?(timestamp)
    }

    /// Resizes the content to `size` and reports it through `onResize`.
    public func simulateResize(to size: Size<Pixels>) {
        contentSize = size
        onResize?(size, scaleFactor)
    }

    /// Moves the window to a display of backing scale `scale`: the renderer's
    /// scale follows and the change is reported through `onResize`.
    public func simulateScaleFactorChange(to scale: Float) {
        scaleFactor = scale
        headlessRenderer.scaleFactor = scale
        onResize?(contentSize, scale)
    }

    /// Switches the system appearance and notifies, the getter already
    /// reporting the new value.
    public func simulateAppearanceChange(to appearance: Appearance) {
        self.appearance = appearance
        onAppearanceChange?(appearance)
    }

    /// Changes the key state and notifies.
    public func simulateControlActiveStateChange(to state: ControlActiveState) {
        controlActiveState = state
        onControlActiveStateChange?(state)
    }

    /// The scene phase; `.active` until ``simulateScenePhase(_:)``.
    public private(set) var scenePhase: PlatformScenePhase = .active
    /// Installed by `Window`; ``simulateScenePhase(_:)`` calls it.
    public var onScenePhaseChange: ((PlatformScenePhase) -> Void)?

    /// The interface traits; the options' until ``simulateInterfaceTraits(_:)`` (`UC-A`).
    public private(set) var interfaceTraits: PlatformInterfaceTraits = .desktop
    /// Installed by `Window`; ``simulateInterfaceTraits(_:)`` calls it.
    public var onInterfaceTraitsChange: ((PlatformInterfaceTraits) -> Void)?

    /// Changes the interface traits and notifies (`UC-A`).
    public func simulateInterfaceTraits(_ traits: PlatformInterfaceTraits) {
        interfaceTraits = traits
        onInterfaceTraitsChange?(traits)
    }

    /// The safe-area insets; zero until ``simulateSafeAreaInsets(_:)`` (ruling `UK-H`).
    public private(set) var safeAreaInsets = Edges<Pixels>(all: Pixels(0))
    /// Installed by `Window`; ``simulateSafeAreaInsets(_:)`` calls it.
    public var onSafeAreaInsetsChange: ((Edges<Pixels>) -> Void)?

    /// Changes the safe-area insets and notifies (ruling `UK-H`).
    public func simulateSafeAreaInsets(_ insets: Edges<Pixels>) {
        safeAreaInsets = insets
        onSafeAreaInsetsChange?(insets)
    }

    /// Changes the scene phase and notifies (ruling `UK-C`).
    public func simulateScenePhase(_ phase: PlatformScenePhase) {
        scenePhase = phase
        onScenePhaseChange?(phase)
    }

    /// Changes Reduce Motion and notifies.
    public func simulateReduceMotionChange(to value: Bool) {
        accessibilityReduceMotion = value
        onAccessibilityReduceMotionChange?(value)
    }

    /// The user turned Reduce Transparency on or off: records the value and tells
    /// the window.
    public func simulateReduceTransparencyChange(to value: Bool) {
        accessibilityReduceTransparency = value
        onAccessibilityReduceTransparencyChange?(value)
    }

    /// The user changed a display-accessibility setting: records the settings and tells the
    /// window, which repaints only if they differ from what it holds (`AD-E`, `AD-H`).
    public func simulateAccessibilityDisplaySettingsChange(to value: AccessibilityDisplaySettings) {
        accessibilityDisplaySettings = value
        onAccessibilityDisplaySettingsChange?(value)
    }

    /// A user's close request (the close button, ⌘W, Alt-F4): ``onCloseRequest``
    /// is asked and the window closes only on `true` or with no handler.
    /// Answers whether it closed.
    @discardableResult
    public func simulateCloseRequest() -> Bool {
        guard !isClosed else { return false }
        guard onCloseRequest?() ?? true else { return false }
        close()
        return true
    }

    /// Sends `request` as an accessibility client would and answers the
    /// window's reply.
    @discardableResult
    public func simulateAccessibilityRequest(_ request: AccessibilityRequest) -> Bool {
        onAccessibilityRequest?(request) ?? false
    }
}

extension HeadlessPlatformWindow: AccessibilityScrollHosting {}
