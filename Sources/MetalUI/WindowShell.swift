import Foundation
import MetalUICore
import MetalUIPlatform

// The window half of the app shell (rulings `AS-B`, `AS-D`, `AS-E`, `AS-J`,
// `AS-K`; spec `docs/superpowers/specs/2026-10-08-app-shell-design.md` §1.2):
// the close veto's state machine, the title, the edited marker and the
// represented file, the title-bar style and its band press, and the window's
// `.onOpenURL` handlers. `Window.swift` holds one stored `shell` and the hooks
// that call in here.

/// A window's title-bar style — SwiftUI's `.windowStyle(_:)` scene modifier,
/// given as `App.openWindow(…, windowStyle:)` and `Window.windowStyle`
/// because MetalUI has no `Scene` (ruling `AS-E`).
///
/// A closed set, where SwiftUI's `WindowStyle` is a protocol with style types:
/// `.windowStyle(HiddenTitleBarWindowStyle())` and `.plain` are not offered.
public struct WindowStyle: Sendable, Equatable {
    enum Kind: Sendable, Equatable { case automatic, titleBar, hiddenTitleBar }
    let kind: Kind

    /// The platform's default — the standard title bar (`.titleBar`).
    public static let automatic = WindowStyle(kind: .automatic)
    /// The standard title bar: the content sits below it.
    public static let titleBar = WindowStyle(kind: .titleBar)
    /// A transparent title bar with its title hidden and the window buttons
    /// kept; the content lays out **under** it, the whole window's height
    /// (divergence 175: SwiftUI keeps a safe area). Read
    /// `EnvironmentValues.titleBarInsets` to keep clear of the buttons; a press
    /// no element claims in the band drags the window (`AS-J`). On SDL the
    /// window becomes borderless, the insets read the band and the drawn
    /// window buttons' cluster, and the band drags through a hit-test region
    /// (`CW-B`…`CW-E`, divergences 175, 276).
    public static let hiddenTitleBar = WindowStyle(kind: .hiddenTitleBar)

    /// What the platform window is asked for.
    var platformStyle: PlatformTitleBarStyle { kind == .hiddenTitleBar ? .hidden : .standard }
}

/// What `.windowTitleBarMetrics` asks for (ruling `AS-R`); `nil` fields keep the system value.
struct TitleBarMetrics: Equatable, Sendable {
    var height: Float?
    var controlsLeading: Float?
    var isEmpty: Bool { height == nil && controlsLeading == nil }
}

/// One `.onOpenURL` or `.onOpenRequest` present in a build: the action and the element it is
/// dispatched to (`AS-G` item 2, `AS-Z`). One list, so either kind makes its window a target.
struct OpenURLHandler {
    enum Action {
        case url(@MainActor (URL) -> Void)
        case request(@MainActor (OpenRequest) -> Void)
    }

    let owner: GlobalElementID
    let action: Action
}

/// `Window`'s app-shell state, one stored value (`Window.shell`).
struct WindowShellState {
    var title = ""
    var isDocumentEdited = false
    var representedURL: URL?
    var windowStyle = WindowStyle.automatic
    /// The style last sent to the platform; `.standard` until a hidden one is.
    var sentTitleBarStyle = PlatformTitleBarStyle.standard
    /// Whether the platform applied the hidden style (its answer, `AS-E`
    /// item 5); `false` under the standard one.
    var titleBarStyleApplied = false
    var onCloseRequest: (@MainActor () -> CloseRequestReply)?
    var isCloseRequestPending = false
    /// Set once by the platform's close (`onClose`) or ``Window/close()``.
    var isClosed = false
    /// Told every outcome of a pending close request — `App`'s termination
    /// walk (`AS-K` item 2).
    var closeRequestResolved: (@MainActor (Bool) -> Void)?
    /// The last build's `.navigationTitle` / `.navigationDocument`.
    var treeTitle: String?
    /// `.some(nil)` is a reported `navigationDocument(nil)`: no document, whatever `representedURL` says (`AS-V`).
    var treeDocument: URL??
    /// The last build's `.documentEdited` (`AS-V`), and what the platform was last sent (clean initially).
    var treeDocumentEdited: Bool?
    var sentDocumentEdited = false
    /// The last build's `.navigationSubtitle` / `.windowDismissBehavior` (`AE-C`).
    var treeSubtitle: String?
    var treeDismiss: WindowInteractionBehavior?
    /// The last build's `.windowTitleBarMetrics` (`AS-R`), what the platform was last sent (empty initially)
    /// and whether it honoured that.
    var treeTitleBarMetrics: TitleBarMetrics?
    var sentTitleBarMetrics = TitleBarMetrics()
    var titleBarMetricsHonoured = false
    /// The last build's `.containerBackground(_:for: .window)` (`WB-A`), what the platform was last sent
    /// (`.none` initially, so a window that never sets one never calls it), whether the platform drew it,
    /// and the fill `Window` paints itself when it did not (`WB-C`).
    var treeBackdrop: WindowBackdropSpec?
    var sentBackdrop = WindowBackdrop.none
    var backdropHonoured = false
    var backdropFallback: Color?
    /// What the platform was last sent: the subtitle (initially none) and whether dismissing is allowed.
    var sentSubtitle = ""
    var sentDismissEnabled = true
    /// What the platform was last sent: the title (initially the opening
    /// one) and the represented path (initially none).
    var sentTitle = ""
    var sentPath: String?
    /// The last build's `.onOpenURL` handlers, in post-order.
    var openURLHandlers: [OpenURLHandler] = []
    /// The chrome state (`CW-`): drawn buttons, drag-region publication.
    var chrome = WindowChromeState()
}

extension Window {
    // MARK: - Title, edited marker, represented file (`AS-D`)

    /// The window's title (ruling `AS-D` item 1, MetalUI-only): initially
    /// `openWindow(title:)`'s, settable at any time. The platform shows the
    /// tree's `.navigationTitle(_:)` while it has one, else this; it is sent
    /// only when that effective title changes. Reads back what was assigned.
    public var title: String {
        get { shell.title }
        set {
            shell.title = newValue
            reconcileTitleAndDocument()
        }
    }

    /// Whether the window's document has unsaved changes — AppKit's edited
    /// dot in the close button (`NSWindow.isDocumentEdited`; ruling `AS-D`
    /// item 4, MetalUI-only: SwiftUI marks only a `DocumentGroup`'s
    /// documents). Sent to the platform when it changes. **SDL records it and
    /// shows nothing**; the title is never altered behind the app's back.
    public var isDocumentEdited: Bool {
        get { shell.treeDocumentEdited ?? shell.isDocumentEdited }
        set {
            shell.isDocumentEdited = newValue
            reconcileDocumentEdited()
        }
    }

    /// Sends the effective edited state when it changed: the tree's `.documentEdited(_:)` (ruling `AS-V`)
    /// else the window's own. Compared with what was last sent, so an unchanged frame makes no platform call.
    func reconcileDocumentEdited() {
        let edited = shell.treeDocumentEdited ?? shell.isDocumentEdited
        guard edited != shell.sentDocumentEdited else { return }
        shell.sentDocumentEdited = edited
        platformWindow.setDocumentEdited(edited)
    }

    /// The file the window represents (ruling `AS-D` item 3, MetalUI-only;
    /// AppKit's `NSWindow.representedURL`: the proxy icon and the title's
    /// path menu). The tree's `.navigationDocument(_:)` wins while present.
    /// Only a file URL reaches the platform; any other URL represents nothing.
    /// It never changes the title. SDL records it.
    public var representedURL: URL? {
        get { shell.representedURL }
        set {
            shell.representedURL = newValue
            reconcileTitleAndDocument()
        }
    }

    /// Sends the effective title and represented path when either changed:
    /// the tree's (from the last build) else the window's own.
    func reconcileTitleAndDocument() {
        let title = shell.treeTitle ?? shell.title
        if title != shell.sentTitle {
            shell.sentTitle = title
            platformWindow.title = title
        }
        let subtitle = shell.treeSubtitle ?? ""
        if subtitle != shell.sentSubtitle {
            shell.sentSubtitle = subtitle
            platformWindow.setSubtitle(subtitle)
        }
        let dismissEnabled = shell.treeDismiss?.kind != .disabled
        if dismissEnabled != shell.sentDismissEnabled {
            shell.sentDismissEnabled = dismissEnabled
            platformWindow.setDismissEnabled(dismissEnabled)
        }
        let document = shell.treeDocument ?? .some(shell.representedURL)
        let path = document.flatMap { $0 }.flatMap { $0.isFileURL ? $0.path : nil }
        if path != shell.sentPath {
            shell.sentPath = path
            platformWindow.setRepresentedFilePath(path)
        }
    }

    /// Reads back what the last build collected (`AS-D` item 2, `AS-G` item
    /// 2): the tree's title and document — applied at once, so a build's
    /// title is in the frame it presents — and its `.onOpenURL` handlers.
    func adoptShellPreferences(of frame: Frame) {
        shell.treeTitle = frame.collectedNavigationTitle
        shell.treeDocument = frame.reportedNavigationDocument
        shell.treeDocumentEdited = frame.collectedDocumentEdited
        shell.treeSubtitle = frame.collectedNavigationSubtitle
        shell.treeDismiss = frame.collectedDismissBehavior
        shell.treeTitleBarMetrics = frame.collectedTitleBarMetrics
        shell.treeBackdrop = frame.collectedWindowBackdrop
        reconcileWindowBackdrop()
        reconcileTitleBarMetrics()
        shell.openURLHandlers = frame.openURLHandlers
        reconcileTitleAndDocument()
        reconcileDocumentEdited()
    }

    // MARK: - Title-bar style (`AS-E`, `AS-J`)

    /// The window's title-bar style (ruling `AS-E`): `openWindow`'s, settable
    /// later. `.hiddenTitleBar` lays the content out under a transparent bar
    /// and stamps `EnvironmentValues.titleBarInsets`; the platform is asked
    /// only when the style it would show changes (`.automatic` and
    /// `.titleBar` are both the standard bar).
    public var windowStyle: WindowStyle {
        get { shell.windowStyle }
        set {
            shell.windowStyle = newValue
            applyWindowStyle()
        }
    }

    /// Sends the style when the platform's would change, keeping its answer.
    func applyWindowStyle() {
        let style = shell.windowStyle.platformStyle
        guard style != shell.sentTitleBarStyle else { return }
        shell.sentTitleBarStyle = style
        let applied = platformWindow.setTitleBarStyle(style)
        shell.titleBarStyleApplied = applied && style == .hidden
        reconcileTitleBarMetrics()
        setNeedsRedraw()
    }

    /// Sends the effective title-bar metrics when they changed (ruling `AS-R`): the last build's while the
    /// hidden style is applied, empty otherwise — so the standard style clears them and a removed
    /// modifier restores the system layout. A change redraws, the insets having moved.
    func reconcileTitleBarMetrics() {
        let wanted = shell.titleBarStyleApplied ? shell.treeTitleBarMetrics ?? TitleBarMetrics() : TitleBarMetrics()
        guard wanted != shell.sentTitleBarMetrics else { return }
        shell.sentTitleBarMetrics = wanted
        shell.titleBarMetricsHonoured = platformWindow.setTitleBarMetrics(height: wanted.height,
                                                                          controlsLeading: wanted.controlsLeading)
            && !wanted.isEmpty
        setNeedsRedraw()
    }

    /// Whether the platform applied the hidden style (`AS-E` item 5; tests).
    var titleBarStyleApplied: Bool { shell.titleBarStyleApplied }

    /// The insets the root is stamped with (`AS-E` item 4): the platform's
    /// while it shows the hidden style, zero otherwise.
    /// On a platform without native window buttons (SDL, `CW-D`) the platform answers the band **and** the
    /// edge of the cluster `Window` would draw; with `drawsWindowControls` off the app owns the cluster, so
    /// the cluster side reads zero and the band stays.
    var effectiveTitleBarInsets: Edges<Pixels> {
        guard shell.titleBarStyleApplied else { return Edges(all: Pixels(0)) }
        var insets = platformWindow.titleBarInsets
        if !platformWindow.hasNativeWindowControls && !shell.chrome.drawsWindowControls {
            insets.left = Pixels(0)
            insets.right = Pixels(0)
        }
        return insets
    }

    /// The band press (ruling `AS-J`), at the end of `onInput`'s path when
    /// nothing claimed the event: a primary press in the hidden title bar's
    /// band with no opaque hitbox under it (`active`, the one ranking's
    /// answer for this press) and no gesture arena formed asks the platform
    /// to drag the window — or, for a double click, to run the title bar's
    /// double-click action. No lookup of its own.
    ///
    /// **The background press** (`BG-G`, `BG-H`): with ``backgroundDragBehavior`` `.enabled`, the same
    /// unclaimed primary press anywhere else is a single press (`clickCount` 1, never the title bar's double
    /// click) that asks for the same title-bar drag. A platform that moves the window through hit-test
    /// regions (SDL, `CW-E`) has moved it already, so it is not asked.
    func answerUnclaimedTitleBarPress(_ event: InputEvent) {
        guard case .mouseDown(let mouse) = event, active == nil, !hasGestureArena else { return }
        // A disabled control moves nothing, as a native one does not (`AS-S`): no drag, no double-click action.
        if lastInertChromeBlockers.contains(where: { $0.contains(mouse.position) }) { return }
        if shell.windowStyle == .hiddenTitleBar, shell.titleBarStyleApplied,
           mouse.position.y.value < effectiveTitleBarInsets.top.value {
            _ = platformWindow.performTitleBarPress(clickCount: mouse.clickCount)
            return
        }
        guard shell.chrome.backgroundDragBehavior.dragsFromBackground, mouse.clickCount == 1,
              shell.chrome.platformUsesDragRegions != true else { return }
        _ = platformWindow.performTitleBarPress(clickCount: 1)
    }

    // MARK: - The close veto (`AS-B`, `AS-K`)

    /// Asked before a user's close — the close button, ⌘W, SDL's
    /// `SDL_EVENT_WINDOW_CLOSE_REQUESTED` (the window manager's close,
    /// Alt-F4), ``performClose()``, and each window in turn on a quit with no
    /// `App.onTerminateRequest` (ruling `AS-B`, MetalUI-only: SwiftUI has no
    /// close veto). `nil` (the default) closes at once.
    ///
    /// Return `.now` to close, `.cancel` to keep the window, or `.later` to
    /// keep it and answer with ``replyToCloseRequest(_:)`` — typically from
    /// an `.alert` the handler presents by setting an `@Observable` model the
    /// tree reads. While a request is pending, further requests keep the
    /// window and run nothing. **A `.later` that is never answered leaves a
    /// window only ``close()`` can close.** It runs outside every phase.
    public var onCloseRequest: (@MainActor () -> CloseRequestReply)? {
        get { shell.onCloseRequest }
        set { shell.onCloseRequest = newValue }
    }

    /// Whether a close request answered `.later` awaits
    /// ``replyToCloseRequest(_:)``.
    public var isCloseRequestPending: Bool { shell.isCloseRequestPending }

    /// Answers a pending close request: `true` closes the window, `false`
    /// keeps it and forgets the request. With nothing pending it does
    /// nothing (``close()`` is the unconditional spelling).
    public func replyToCloseRequest(_ shouldClose: Bool) {
        guard shell.isCloseRequestPending else { return }
        shell.isCloseRequestPending = false
        if shouldClose { close() }
        shell.closeRequestResolved?(shouldClose)
    }

    /// Closes the window now, asking nobody — AppKit's `close()`. Every
    /// present `onDisappear` runs once; a pending close request is answered
    /// `true` (`AS-K` item 2). A closed window draws nothing more.
    public func close() {
        guard !shell.isClosed else { return }
        platformWindow.close()
        // The platform's `onClose` normally marked it; a window no `App`
        // opened has nobody listening.
        if !shell.isClosed {
            noteClosed()
            resolvePendingCloseRequest()
        }
    }

    /// Asks exactly as the close button does, and closes if the answer allows
    /// — AppKit's `performClose(_:)`.
    public func performClose() {
        if answerCloseRequest(userInitiated: true) { close() }
    }

    /// The platform's question (`PlatformWindow.onCloseRequest`, `AS-B` item
    /// 5) and the termination walk's: closed or pending → `false` (the
    /// handler is not run); no handler or `.now` → `true`; `.cancel` →
    /// `false`; `.later` → pending, `false`.
    ///
    /// `userInitiated` (ruling `AE-D`): the user's close — the button, ⌘W, the window manager, `performClose()`
    /// — is also refused while the tree holds `.windowDismissBehavior(.disabled)`, the handler not run. The
    /// termination walk asks with `false`: a quit is not a dismissal (`close()` never asks either).
    func answerCloseRequest(userInitiated: Bool = true) -> Bool {
        guard !shell.isClosed, !shell.isCloseRequestPending else { return false }
        if userInitiated, shell.treeDismiss?.kind == .disabled { return false }
        guard let handler = shell.onCloseRequest else { return true }
        switch handler() {
        case .now: return true
        case .cancel: return false
        case .later:
            shell.isCloseRequestPending = true
            return false
        }
    }

    /// Installs the window's half of the seam (from `init`): the opening
    /// title as the one already sent, and the close question.
    func installShell() {
        shell.title = platformWindow.title
        shell.sentTitle = platformWindow.title
        platformWindow.onCloseRequest = { [weak self] in self?.answerCloseRequest() ?? true }
    }

    /// The real close happened (`AS-B` item 4): marks the window closed and
    /// runs every `onDisappear` once (`LC-J`). Idempotent.
    func noteClosed() {
        guard !shell.isClosed else { return }
        shell.isClosed = true
        runDisappearancesForClose()
        dismantleNativeViews()   // `NV-B`: the hosting view is released
    }

    /// A pending request whose window really closed is answered `true`,
    /// once, whatever closed it (`AS-K` item 2).
    func resolvePendingCloseRequest() {
        guard shell.isCloseRequestPending else { return }
        shell.isCloseRequestPending = false
        shell.closeRequestResolved?(true)
    }

    // MARK: - Open URLs (`AS-G`)

    /// The owners of the last build's `.onOpenURL` handlers, in post-order
    /// (tests).
    var openURLHandlerOwners: [GlobalElementID] { shell.openURLHandlers.map(\.owner) }

    /// Runs every handler of the last build once, in reverse post-order,
    /// each under `StateDispatch` for its owner, then marks the window dirty
    /// (`AS-G` item 2).
    func deliverOpenURL(_ url: URL) {
        for handler in shell.openURLHandlers.reversed() {
            guard case .url(let action) = handler.action else { continue }
            StateDispatch.dispatching(to: handler.owner) { action(url) }
        }
        setNeedsRedraw()
    }

    /// The same for the `.onOpenRequest` handlers, once per batch (`AS-Z`).
    func deliverOpenRequest(_ request: OpenRequest) {
        for handler in shell.openURLHandlers.reversed() {
            guard case .request(let action) = handler.action else { continue }
            StateDispatch.dispatching(to: handler.owner) { action(request) }
            setNeedsRedraw()
        }
    }
}

// MARK: - Window preference reports (`AS-D`, `AS-G`, `AE-C`, `RW-X`)

/// One window preference a build reported through `EnvironmentScope.reportingPreference`.
enum WindowPreferenceReport {
    case title(String), subtitle(String), dismiss(WindowInteractionBehavior), titleBarMetrics(TitleBarMetrics)
    case backdrop(WindowBackdropSpec), document(URL?), edited(Bool), openURL(OpenURLHandler)
}

extension Frame {
    /// Applies a report: the first title, subtitle, dismiss behavior, metrics, backdrop and document win (the order the
    /// calls arrive in is the scope's pre- or post-order), an `.onOpenURL` appends. A graft window journals the
    /// report whether or not it won, so a replay under a different earlier report decides again (`RW-X`).
    func reportWindowPreference(_ report: WindowPreferenceReport) {
        let journal = stateTable.contentMemos.journal
        if journal.isRecording { journal.record(.windowPreference(report)) }
        switch report {
        case .title(let title): if collectedNavigationTitle == nil { collectedNavigationTitle = title }
        case .subtitle(let subtitle): if collectedNavigationSubtitle == nil { collectedNavigationSubtitle = subtitle }
        case .dismiss(let behavior): if collectedDismissBehavior == nil { collectedDismissBehavior = behavior }
        case .titleBarMetrics(let metrics): if collectedTitleBarMetrics == nil { collectedTitleBarMetrics = metrics }
        case .backdrop(let spec): if collectedWindowBackdrop == nil { collectedWindowBackdrop = spec }
        case .document(let url):
            if collectedDocumentFlags & 1 == 0 { collectedDocumentFlags |= 1; collectedNavigationDocument = url }
        case .edited(let edited):
            if collectedDocumentFlags & 2 == 0 { collectedDocumentFlags |= edited ? 6 : 2 }
        case .openURL(let handler): openURLHandlers.append(handler)
        }
    }
}
