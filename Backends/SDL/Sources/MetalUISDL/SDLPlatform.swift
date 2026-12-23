// Compiled only under the `SDL` trait (ruling PX-H item 2); without it this
// file declares only the unavailable `SDLPlatform` at its end.
#if SDL
import Foundation
import MetalUICore
import MetalUIPlatform
import MetalUIScene
import SDLBridge

public struct SDLPlatformError: Error, CustomStringConvertible {
    public let description: String
    init(_ what: String) { description = "\(what): \(String(cString: replay_error()))" }
}

/// MetalUI's `Platform` over SDL3 (ruling SP-A): windows, input, frame ticks,
/// appearance and close on Linux, Windows and macOS, each window drawing
/// through an ``SDLWindowRenderer``.
///
/// **Input constraints of SDL 3.4** (rulings `CI-I` item 6, `CI-K`, `TP-A`…`TP-G`): SDL gives a wheel
/// event no gesture phase, momentum phase or precise flag, so MetalUI infers them
/// (``Options/scrollPrecision``): an event whose delta is not a whole number, and the
/// events within 0.15 s after it, are `isPrecise` with synthesized `.began`, `.changed`
/// and a late, inferred `.ended`; a whole-notch wheel stays `.none`, `.none`, `false`. A
/// hi-res wheel reads precise and there is no momentum phase (divergences 845, 846);
/// a trackpad pinch arrives as `.magnify` (no position:
/// the window's last pointer position) where the video driver sends one — not
/// on Windows, whose precision touchpads send control+wheel; there is **no
/// rotate** event; the pointer styles map to system cursors, with both grab
/// hands as the move cursor and both zooms as the default one (SDL has no hand
/// or zoom cursor).
@MainActor
public final class SDLPlatform: Platform {
    private var windows: [UInt32: SDLWindow] = [:]
    /// How this platform opens its windows (rulings `IC-J`, `WS-B`, `TF-C`).
    let options: Options
    private var hidden: Bool { options.hidesWindows }
    /// Each window renders into an offscreen target instead of claiming its
    /// swapchain (ruling `TF-C`, `TF-E`).
    private var offscreenRenderers: Bool { options.rendersOffscreen }
    private var running = false
    /// `App.terminatesAfterLastWindowClosed == false` (`AS-X`): the loop waits for events with no window
    /// (an idle wait of at most 250 ms, as with a window and no display link) and ends on `stop()` or a quit.
    public var keepsRunningWithoutWindows = false
    /// The window of this platform with keyboard focus, if any (ruling EV-AB,
    /// amended by EV-AF). Tracked from SDL's focus events rather than read
    /// from `SDL_GetWindowFlags`, which a pushed event does not update; the
    /// flags seed it once, when a window opens.
    private var focusedID: UInt32?

    /// Whether this platform's video driver sends a pinch's cumulative scale
    /// (ruling `CI-K` item 1): read once, at init, from
    /// `SDL_GetCurrentVideoDriver`. Settable for a test on a ratio driver.
    var pinchIsCumulative = true
    /// The window SDL gives mouse focus (0 for none), read when a pinch names
    /// no window (ruling `CI-K` item 2). `SDL_GetMouseFocus` by default; a
    /// test substitutes it, since a pushed event cannot move SDL's focus
    /// (ruling `CI-Z` item 3).
    var mouseFocusWindowID: () -> UInt32 = { mui_mouse_focus_window_id() }

    /// - Parameter options: how windows open; ``Options/headless`` is the
    ///   launch for a CI smoke test with no display (ruling `IC-J`).
    ///
    /// Every window is created hidden and shown after its AccessKit adapter
    /// exists (ruling `WS-B`); with ``Options/hidesWindows`` it is never shown.
    public init(options: Options) throws {
        // The application id goes to SDL's hint before `SDL_Init` (ruling `AP-A`).
        let ready: Bool
        if let id = options.usableApplicationID {
            ready = id.withCString { mui_platform_init($0) }
        } else {
            ready = mui_platform_init(nil)
        }
        guard ready else { throw SDLPlatformError("SDL_Init") }
        self.options = options
        pinchIsCumulative = SDLPinch.isCumulative(driver: String(cString: mui_current_video_driver()))
        options.singleInstance?.attach()   // `SN-G`: the wake event, after SDL_Init
        #if canImport(AppKit)
        Self.installAppKitEventSignal()
        #endif
    }

    /// - Parameter hiddenWindows: open windows hidden — for tests, which need
    ///   a real window and its events but nothing on screen.
    ///
    /// `SDLPlatform(options: Options(hidesWindows: hiddenWindows))`.
    public convenience init(hiddenWindows: Bool = false) throws {
        try self.init(options: Options(hidesWindows: hiddenWindows))
    }

    /// ``init(hiddenWindows:)``, and with `offscreenRenderers` each window's
    /// renderer draws into an offscreen target its pixel size instead of
    /// claiming the window (ruling `TF-C`). Forwards to ``init(options:)``
    /// (ruling `IC-L`); kept as SPI `Checks` so existing checks build — new
    /// code uses ``Options/headless``.
    @_spi(Checks) public convenience init(hiddenWindows: Bool = false, offscreenRenderers: Bool) throws {
        try self.init(options: Options(hidesWindows: hiddenWindows, rendersOffscreen: offscreenRenderers))
    }

    // The platform's end destroys its image cursors (`IC-E` 3).
    nonisolated deinit {
        MainActor.assumeIsolated { destroyImageCursors() }
    }

    public func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        try openSDLWindow(title: title, size: size)
    }

    /// Shows a window this platform opened (ruling `WS-B`'s step 3) —
    /// `SDL_ShowWindow` through the bridge, replaceable so a test can see the
    /// show's place in the opening order without putting a window on screen
    /// (ruling `WS-D`).
    var showWindow: @MainActor (UnsafeMutableRawPointer) -> Bool = { mui_window_show($0) }

    /// ``openWindow(title:size:)``, typed.
    public func openSDLWindow(title: String, size: Size<Pixels>) throws -> SDLWindow {
        // Always hidden (ruling `WS-B`): AccessKit's Windows adapter panics on
        // a window already shown, so `SDLWindow.init` shows it after the
        // adapter — unless this platform keeps its windows hidden.
        guard let handle = mui_window_create(title, Int32(size.width.value.rounded()),
                                             Int32(size.height.value.rounded()), true) else {
            throw SDLPlatformError("SDL_CreateWindow")
        }
        let showWindow = showWindow
        // A throw from `SDLWindow.init` comes after it is fully initialised,
        // so its `deinit` has already destroyed the window: no second destroy
        // here (ruling `WS-G`).
        let window = try SDLWindow(handle: OpaquePointer(handle), offscreen: offscreenRenderers,
                                   show: hidden ? nil : { showWindow(handle) })
        windows[window.id] = window
        window.setScrollPrecision(options.scrollPrecision)
        window.platform = self
        applyIcon(to: [window])
        if mui_window_has_input_focus(handle) { focusedID = window.id }
        window.noteControlActiveState()
        publishControlActiveStates()
        return window
    }

    /// `.key` for the focused window, `.active` for another of this
    /// platform's windows while one has focus, `.inactive` when none does —
    /// SDL has no application-activation state apart from window focus
    /// (ruling EV-AB).
    func controlActiveState(of id: UInt32) -> ControlActiveState {
        focusedID == id ? .key : (focusedID != nil ? .active : .inactive)
    }

    /// Fires each window's callback whose state changed since it last
    /// reported — once per drain, so a switch between two of this platform's
    /// windows (`FOCUS_LOST(A)` then `FOCUS_GAINED(B)`) reports no transient
    /// `.inactive` to A (ruling EV-AF).
    private func publishControlActiveStates() {
        for window in windows.values { window.publishControlActiveStateIfChanged() }
    }

    /// Runs until every window has closed or ``stop()`` is called: events are
    /// dispatched, and while any window's display link is running each frame
    /// ticks it (the swapchain acquire paces the loop to the display); with
    /// every link paused the loop sleeps in `SDL_WaitEvent`.
    ///
    /// **Each pass also drains the main queue** (ruling `SV-H`, the gap-10
    /// fix): main-actor work — a `Task` started from a button's action, an
    /// `await` resuming on the main actor — runs in the pass it was enqueued
    /// from input, and within one 250 ms wait when enqueued from another
    /// thread while every display link is paused. **Call it from synchronous
    /// top-level code**, as every MetalUI `main.swift` does: inside a
    /// main-actor job — an `async` main — the drain cannot run main-actor
    /// work on either platform (probes `swift-main-actor-task-loop.swift` `B2`
    /// and `swift-main-queue-drain-nested.swift` `J1`).
    public func run() { run(maxIterations: nil) }

    /// ``run()`` for at most `maxIterations` passes — so a test of the loop
    /// fails by count, not by hanging, when the loop would never end.
    func run(maxIterations: Int?) {
        running = true
        var iterations = 0
        while running && (keepsRunningWithoutWindows || !windows.isEmpty) {
            iterations += 1
            if let maxIterations, iterations > maxIterations { break }
            if windows.values.contains(where: { $0.linkRunning }) {
                pumpEvents()
                drainMainQueue()   // SV-H: after the events, before the ticks
                let now = mui_now()
                expireScrollStreams(now: now)
                for window in windows.values where window.linkRunning { window.tick(now) }
            } else {
                var event = MUIEvent()
                if mui_wait_event(&event, scrollWaitTimeoutMilliseconds(now: mui_now())) { dispatch(event) }
                pumpEvents()   // also drains the single-instance queue (`SN-G`)
                drainMainQueue()   // SV-H
                expireScrollStreams(now: mui_now())   // `TP-I`
            }
        }
        running = false
    }

    /// Ends every window's precise scroll stream whose quiet interval has passed (ruling `TP-I`): one
    /// zero-delta `.ended` each. Called every loop pass with `mui_now()`; tests pass chosen times.
    func expireScrollStreams(now: Double) {
        for window in windows.values { window.expireScrollStream(now: now) }
    }

    /// The loop's idle wait in milliseconds while a scroll stream is open: the time to the earliest deadline
    /// rounded up, at least 1, at most 250 (ruling `TP-I`).
    func scrollWaitTimeoutMilliseconds(now: Double) -> Int32 {
        var wait: Int32 = 250
        for window in windows.values {
            guard let deadline = window.scrollDeadline else { continue }
            let ms = (max(0, deadline - now) * 1000 - 1e-6).rounded(.up)   // 1e-6: clock-sum noise must not add a millisecond
            wait = min(wait, Int32(max(1, min(250, ms))))
        }
        return wait
    }

    /// Windows open and not yet closed.
    var openWindowCount: Int { windows.count }

    /// The application icon: the textures last set, applied to every window
    /// this platform opens (ruling AI-F item 4). `[]` after a clear.
    private var icon: [ImageTexture] = []

    /// Sets every window's icon — SDL3's icon is per window; every desktop
    /// shell shows one application's windows under one icon, and on macOS
    /// SDL's Cocoa backend also makes it the Dock icon (ruling AI-F). Applied
    /// at once to every open window and, from `openSDLWindow`, to every
    /// window opened later. `images` is ordered smallest area first with no
    /// repeated size (the `Platform` contract, `AI-B`); the first is the
    /// primary, the rest high-DPI alternates. Best effort: a backend that
    /// refuses (Wayland without `xdg-toplevel-icon-v1`) is not reported
    /// (`AI-D`).
    ///
    /// **`[]` cannot clear on SDL** (`AI-F` item 5): SDL3 has no way back to
    /// a window's default icon and is never handed `NULL`, so open windows
    /// keep the icon they have and windows opened afterwards get none.
    public func setApplicationIcon(_ images: [ImageTexture]) {
        icon = images
        applyIcon(to: Array(windows.values))
    }

    /// The menu bar `App` last installed (ruling `MN-I` item 3), read by a
    /// test.
    private(set) var menuBar: PlatformMenuBar?

    /// Records the menu bar and answers `false` (rulings `MN-I` item 3,
    /// `SG-A` item 1): SDL3 has no menu-bar API, so MetalUI draws the bar
    /// inside every window of an app that declared `commands` — the desktop
    /// arrangement, above the toolbar strip (divergence 195). The bar is never
    /// asked for its content here. A command's keyboard shortcut works either
    /// way — `Window`'s command stage (`MN-J`) needs no platform menu.
    public func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool {
        self.menuBar = menuBar
        return false
    }

    /// Builds one surface for the stored icon, sets it on `targets` and
    /// destroys it at once (`SDL_SetWindowIcon` keeps its own copy), so no
    /// surface outlives the call. Nothing with no icon or no target.
    private func applyIcon(to targets: [SDLWindow]) {
        guard !icon.isEmpty, !targets.isEmpty else { return }
        let surface = SDLIcon.makeSurface(icon)
        defer { if let surface { mui_surface_destroy(surface) } }
        for window in targets { window.applyIcon(surface, textures: icon) }
    }

    /// Ends ``run()`` after the current iteration.
    public func stop() { running = false }

    // MARK: App shell (rulings `AS-B` item 6, `AS-C` item 8, `AS-G` item 5)

    /// Asked when `SDL_EVENT_QUIT` arrives — ⌘Q under SDL's Cocoa backend,
    /// SIGINT in a terminal, a desktop's session end (ruling `AS-C` item 8):
    /// `nil` or `.now` stops the loop, `.cancel` keeps it running, `.later`
    /// keeps it running until ``replyToTerminateRequest(_:)``.
    public var onTerminateRequest: (() -> CloseRequestReply)?

    /// Whether a quit answered `.later` awaits its reply.
    private var terminateRequestPending = false

    /// Answers the pending `.later` quit: `true` stops the loop, `false`
    /// keeps it running; with none pending it does nothing.
    public func replyToTerminateRequest(_ shouldTerminate: Bool) {
        guard terminateRequestPending else { return }
        terminateRequestPending = false
        if shouldTerminate { stop() }
    }

    /// Stops the loop asking nobody (``stop()``).
    public func terminate() { stop() }

    /// SDL has no application-level activation: raises the key window, else the lowest-id one
    /// (`SDL_RaiseWindow`, restoring a minimised window); with no window, nothing (`WA-A`).
    public func activate() {
        guard let id = focusedID.flatMap({ windows[$0] != nil ? $0 : nil }) ?? windows.keys.min(),
              let window = windows[id] else { return }
        window.orderFrontAndMakeKey()
    }

    /// URL strings opened before ``onOpenURLs`` was set, batch by batch.
    private var parkedURLs: [[String]] = []

    /// Files and URLs SDL reports with no window — `SDL_EVENT_DROP_FILE` on
    /// window 0, sent by its Cocoa backend's `application:openFile:` and URL
    /// events (ruling `AS-G` item 5) — one call per `DROP_COMPLETE`. Assigning
    /// a handler delivers the parked batches, each once.
    public var onOpenURLs: (([String]) -> Void)? {
        didSet {
            guard let onOpenURLs, !parkedURLs.isEmpty else { return }
            let parked = parkedURLs
            parkedURLs = []
            for batch in parked { onOpenURLs(batch) }
        }
    }

    /// The strings of the application-level drop in progress (window 0).
    private var applicationDrop: [String] = []

    /// A window-0 drop event (ruling `AS-G` item 5): FILE strings are copied
    /// at once (SDL owns them until the next poll) and collected; COMPLETE
    /// delivers them — or parks them — as one batch. A string with a URL
    /// scheme followed by `//` is passed as is, anything else is a path
    /// (``SDLWindow/fileURLString(fromPath:)``). TEXT, BEGIN and POSITION are
    /// ignored: an open names documents.
    private func handleApplicationDrop(_ event: MUIEvent) {
        switch Int(event.kind) {
        case Int(MUI_EVENT_DROP_FILE):
            guard let text = event.text else { return }
            let string = String(cString: text)
            applicationDrop.append(Self.hasURLScheme(string) ? string : SDLWindow.fileURLString(fromPath: string))
        case Int(MUI_EVENT_DROP_COMPLETE):
            let urls = applicationDrop
            applicationDrop = []
            guard !urls.isEmpty else { return }
            if let onOpenURLs { onOpenURLs(urls) } else { parkedURLs.append(urls) }
        default:
            break
        }
    }

    /// Raises the window a delivered forward brings forward (ruling `SN-H`): the id of
    /// the one window to raise. `nil` (the default) is `mui_window_raise`: `SDL_RaiseWindow`, restoring
    /// a minimised window and flashing it until focused when it does not take focus;
    /// replaceable so a test sees the choice without a window manager.
    var raiseWindow: (@MainActor (UInt32) -> Void)?

    /// Delivers the batches a later launch forwarded (ruling `SN-G`), each as one
    /// `onOpenURLs` call or parked, then raises one window (`SN-H`) when any
    /// message arrived. Forwarded strings are absolute paths or URLs
    /// (``SingleInstance/claim(id:forwarding:configuration:)`` made them so); a
    /// batch is never mixed with a window-0 drop's (`applicationDrop`).
    private func drainSingleInstance() {
        guard let instance = options.singleInstance else { return }
        var any = false
        while let batch = instance.takeNext() {
            any = true
            handleApplicationOpen(batch)
        }
        guard any, instance.raisesWindow, !hidden else { return }
        guard let id = focusedID.flatMap({ windows[$0] != nil ? $0 : nil }) ?? windows.keys.min() else { return }
        if let raise = raiseWindow { raise(id) } else if let window = windows[id] { _ = mui_window_raise(window.rawHandle) }
    }

    /// One open event's strings (a forwarded batch): a string with a URL scheme is
    /// passed as is, anything else is a path (``SDLWindow/fileURLString(fromPath:)``),
    /// then `onOpenURLs` or parked, like a window-0 drop's batch.
    private func handleApplicationOpen(_ strings: [String]) {
        let urls = strings.map { Self.hasURLScheme($0) ? $0 : SDLWindow.fileURLString(fromPath: $0) }
        guard !urls.isEmpty else { return }
        if let onOpenURLs { onOpenURLs(urls) } else { parkedURLs.append(urls) }
    }

    /// Whether `string` starts with a URL scheme and `//`:
    /// `[A-Za-z][A-Za-z0-9+.-]*://`. A Windows drive path `C:\…` or `C:/…`
    /// has no `//` after its colon and stays a path.
    nonisolated static func hasURLScheme(_ string: String) -> Bool {
        let scalars = Array(string.unicodeScalars)
        guard let first = scalars.first, first.isASCII, first.properties.isAlphabetic else { return false }
        for (index, scalar) in scalars.enumerated().dropFirst() {
            if scalar == ":" {
                return scalars.count >= index + 3 && scalars[index + 1] == "/" && scalars[index + 2] == "/"
            }
            let allowed = scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar)
                                             || scalar == "+" || scalar == "." || scalar == "-")
            if !allowed { return false }
        }
        return false
    }

    /// Takes a closed window out of the platform (``SDLWindow/close()``).
    func remove(_ window: SDLWindow) {
        guard windows[window.id] === window else { return }
        windows.removeValue(forKey: window.id)
        if focusedID == window.id { focusedID = nil }
        if windows.isEmpty { destroyImageCursors() }   // `IC-E` 3
    }

    // MARK: Image cursors (rulings `IC-E`, `IC-O`)

    /// SDL's cursor is process-global (`CI-S`), so the image cursors are the platform's, not a
    /// window's: at most eight, least recently used out (`SDLImageCursorTable`).
    private var imageCursors = SDLImageCursorTable<PlatformCursorImage, UnsafeMutableRawPointer>(
        capacity: 8, create: { SDLCursorImage.make($0) }, destroy: { mui_cursor_destroy($0) })
    /// The image cursor SDL shows now, if the last style was an image.
    private var shownImageCursor: UnsafeMutableRawPointer?

    /// Shows `image`'s cursor, made once per value and set only when it is not the one already
    /// shown (`IC-E` 4). A cursor SDL cannot create leaves the current one (`IC-C` 3).
    func showImageCursor(_ image: PlatformCursorImage) {
        guard let handle = imageCursors.handle(for: image, current: shownImageCursor) else { return }
        guard handle != shownImageCursor else { return }
        if mui_cursor_set(handle) {
            shownImageCursor = handle
            imageCursors.sweepParked(current: handle)
        }
    }

    /// A system cursor replaces whatever image cursor was shown: the parked one can go.
    func noteSystemCursor() {
        shownImageCursor = nil
        imageCursors.sweepParked(current: nil)
    }

    /// Destroys every image cursor (the last window closed, or the platform ends).
    private func destroyImageCursors() {
        shownImageCursor = nil
        imageCursors.removeAll()
    }

    /// Dispatches every pending event without waiting — one run-loop pass
    /// minus the ticks. Tests drive the platform with it.
    public func pumpEvents() {
        var event = MUIEvent()
        while mui_poll_event(&event) { dispatch(event) }
        drainSingleInstance()   // `SN-G`: once per pass, beside the main queue's drain
        publishControlActiveStates()
    }

    /// Waits up to `timeoutMilliseconds` for one event and dispatches it — the
    /// loop's own bounded wait (`mui_wait_event`), so a test waiting on an
    /// answer from another thread waits for the event, not for a clock.
    func waitForEvent(timeoutMilliseconds: Int32) {
        var event = MUIEvent()
        if mui_wait_event(&event, timeoutMilliseconds) { dispatch(event) }
        drainSingleInstance()
        publishControlActiveStates()
    }

    private func dispatch(_ event: MUIEvent) {
        switch Int(event.kind) {
        case Int(MUI_EVENT_QUIT):
            // A termination request (ruling `AS-C` item 8): asked, not obeyed.
            switch onTerminateRequest?() ?? .now {
            case .now:
                terminateRequestPending = false
                stop()
            case .cancel:
                terminateRequestPending = false
            case .later:
                terminateRequestPending = true
            }
        case Int(MUI_EVENT_THEME):
            for window in windows.values { window.appearanceChanged() }
        case Int(MUI_EVENT_CLOSE):
            // A user's close request (ruling `AS-B` item 6): the window's
            // handler decides; only an approved close closes.
            guard let window = windows[event.window_id] else { return }
            guard window.onCloseRequest?() ?? true else { return }
            window.close()
        case Int(MUI_EVENT_DROP_BEGIN), Int(MUI_EVENT_DROP_POSITION), Int(MUI_EVENT_DROP_FILE),
             Int(MUI_EVENT_DROP_TEXT), Int(MUI_EVENT_DROP_COMPLETE):
            // No window: documents opened through the application (`AS-G`
            // item 5). On a window: a drop on it (`DN-M`).
            if event.window_id == 0 {
                handleApplicationDrop(event)
            } else {
                windows[event.window_id]?.handle(event)
            }
        case Int(MUI_EVENT_FOCUS_GAINED):
            // A window this platform does not own is not ours to focus.
            guard windows[event.window_id] != nil else { return }
            focusedID = event.window_id
            // The modifiers held at the moment (`IF-I`): SDL sends no key event
            // for a key pressed while another window had focus.
            windows[event.window_id]?.handle(event)
        case Int(MUI_EVENT_FOCUS_LOST):
            if focusedID == event.window_id { focusedID = nil }
            windows[event.window_id]?.focusLost()   // drops a scroll stream, emits nothing (`TP-F`)
        case Int(MUI_EVENT_CLIPBOARD):
            // The clipboard is the platform's, not a window's (`CP-G`): every window's handler runs.
            for window in windows.values { window.clipboardChangeHandler?() }
        case Int(MUI_EVENT_INSTANCE):
            drainSingleInstance()   // the listener queued a forwarded message (`SN-G`)
        case Int(MUI_EVENT_ACCESSIBILITY):
            windows[event.window_id]?.deliverAccessibilityRequests()
        case Int(MUI_EVENT_PINCH):
            // A pinch names no window on cocoa (ruling `CI-K` item 2): the
            // mouse-focus window, else the keyboard-focused one, else dropped.
            guard let id = SDLPinch.route(windowID: event.window_id, mouseFocus: mouseFocusWindowID(),
                                          keyboardFocus: focusedID ?? 0) else { return }
            windows[id]?.handlePinch(event, cumulative: pinchIsCumulative)
        case Int(MUI_EVENT_DIALOG):
            // A file dialog's answer (ruling `SV-G` item 2), already copied
            // into the bridge's queue by SDL's callback. A window gone since
            // the request leaves nobody to tell: the answer is freed.
            if let window = windows[event.window_id] {
                window.deliverDialogResult(token: event.start)
            } else {
                mui_dialog_result_free(mui_take_dialog_result(event.start))
            }
        default:
            windows[event.window_id]?.handle(event)
        }
    }
}

/// One step of opening an SDL window, in the order it ran (ruling `WS-B`),
/// recorded for tests (ruling `WS-D`). Each `shown` is SDL's flag
/// (`mui_window_is_shown`), read when the step ran.
enum SDLWindowOpeningStep: Equatable {
    case created(shown: Bool)
    /// Read immediately before the AccessKit adapter is made.
    case accessKitAdapter(windowShown: Bool)
    case shown
    case renderer(windowShown: Bool)
}

/// One SDL window as a MetalUI `PlatformWindow` (ruling SP-A).
@MainActor
public final class SDLWindow: PlatformWindow {
    private let handle: OpaquePointer
    /// SDL's window id (`SDL_GetWindowID`) — public so an executable driving
    /// the bridge's test hooks can name the window (`MainQueueDrainCheck`,
    /// ruling `SV-H` item 3).
    public let id: UInt32
    /// Optional only so `deinit` can release it — and the window's GPU
    /// claim with it — before the window itself is destroyed.
    private var windowRenderer: SDLWindowRenderer?
    private var displayLinkTick: ((Double) -> Void)?
    private var displayLinkPaused = false
    private var closed = false
    /// Optional for the same reason as `windowRenderer`: released before the
    /// window it subclasses is destroyed.
    #if AccessKit
    private var accessKit: AccessKitAdapter?
    private let accessKitIDs = AccessKitIDs()
    #endif
    /// Requests that arrived before `Window` installed its handler — parked,
    /// as the AppKit bridge parks `.activate` (AB-B).
    private var parkedAccessibilityRequests: [AccessibilityRequest] = []
    /// The steps of this window's opening, in order (ruling `WS-D`).
    private(set) var openingSteps: [SDLWindowOpeningStep] = []

    /// `offscreen`: render into a target the window's pixel size instead of
    /// claiming the window (ruling `TF-C`). `show`: shows the window, which
    /// was created hidden, after its AccessKit adapter and before its
    /// renderer (ruling `WS-B`); `nil` leaves it hidden. A `false` answer
    /// throws (ruling `WS-C`), and `deinit` destroys the window (`WS-G`).
    init(handle: OpaquePointer, offscreen: Bool = false, show: (() -> Bool)? = nil) throws {
        self.handle = handle
        let raw = UnsafeMutableRawPointer(handle)
        id = mui_window_id(raw)
        openingSteps = [.created(shown: mui_window_is_shown(raw))]
        #if AccessKit
        // Before the first show (ruling `WS-B`): AccessKit's Windows adapter
        // panics on a visible window (`WS-A`).
        openingSteps.append(.accessKitAdapter(windowShown: mui_window_is_shown(raw)))
        accessKit = AccessKitAdapter(windowID: id, title: String(cString: mui_window_title(raw)),
                                     nativeWindow: mui_window_native_handle(raw))
        #endif
        if let show {
            guard show() else { throw SDLPlatformError("SDL_ShowWindow") }
            openingSteps.append(.shown)
        }
        if offscreen {
            var width: Int32 = 0, height: Int32 = 0
            mui_window_size(UnsafeMutableRawPointer(handle), &width, &height)
            let density = mui_window_pixel_density(UnsafeMutableRawPointer(handle))
            windowRenderer = try SDLWindowRenderer(
                offscreenWidth: max(1, Int((Float(width) * density).rounded())),
                height: max(1, Int((Float(height) * density).rounded())), scaleFactor: density)
        } else {
            windowRenderer = try SDLWindowRenderer(window: handle)
        }
        openingSteps.append(.renderer(windowShown: mui_window_is_shown(raw)))
        updateAccessibilityWindowBounds()
    }

    public var renderer: any WindowRenderer {
        guard let windowRenderer else { preconditionFailure("the window's renderer was read after the window closed") }
        return windowRenderer
    }

    /// The application icon this window was last given (ruling AI-F, `AI-D`):
    /// the textures' identities and `SDL_SetWindowIcon`'s answer (`false`
    /// too when the surface could not be built). `nil` until one is applied.
    /// For tests — the platform does not surface a refusal.
    private(set) var iconResult: (textures: [ObjectIdentifier], applied: Bool)?

    /// Sets `surface` as this window's icon, recording the result. A `nil`
    /// surface is recorded as not applied and never passed to SDL.
    func applyIcon(_ surface: UnsafeMutableRawPointer?, textures: [ImageTexture]) {
        let applied = surface.map { mui_window_set_icon(rawHandle, $0) } ?? false
        iconResult = (textures.map(ObjectIdentifier.init), applied)
    }

    var rawHandle: UnsafeMutableRawPointer { UnsafeMutableRawPointer(handle) }

    /// Points, as `PlatformWindow` wants them.
    public var contentSize: Size<Pixels> {
        var width: Int32 = 0, height: Int32 = 0
        mui_window_size(UnsafeMutableRawPointer(handle), &width, &height)
        return Size(width: Pixels(Float(width)), height: Pixels(Float(height)))
    }

    /// Device pixels per point (`SDL_GetWindowPixelDensity`).
    public var scaleFactor: Float { mui_window_pixel_density(UnsafeMutableRawPointer(handle)) }

    public var title: String {
        get { String(cString: mui_window_title(UnsafeMutableRawPointer(handle))) }
        set { _ = mui_window_set_title(UnsafeMutableRawPointer(handle), newValue) }
    }

    /// The system's light or dark theme (`SDL_GetSystemTheme`); SDL has no
    /// per-window appearance.
    public var appearance: Appearance { mui_system_theme() == 1 ? .dark : .light }

    /// The last `setPreferredColorScheme(_:)` argument (ruling `CR-M`),
    /// recorded for tests; nothing else reads it.
    public private(set) var preferredColorScheme: ColorScheme?

    /// Records the preference and does nothing else (ruling `CR-M`): SDL3 has
    /// no per-window appearance, so `appearance` keeps reporting the system
    /// theme and `SDL_EVENT_SYSTEM_THEME_CHANGED` still reaches
    /// `onAppearanceChange`. `Window` applies the preference to the content
    /// itself; the native decorations follow the system — a documented
    /// platform constraint, not a SwiftUI divergence.
    public func setPreferredColorScheme(_ colorScheme: ColorScheme?) {
        preferredColorScheme = colorScheme
    }

    // MARK: Pointer style (ruling `CI-H` item 8)

    /// Every `setPointerStyle(_:)` argument, in order — recorded so a test
    /// under the offscreen driver, where a cursor may not be creatable, still
    /// sees the request.
    private(set) var pointerStyles: [PlatformPointerStyle] = []

    /// Sets the system cursor `SDLCursorTable` maps `style` to — created once
    /// per kind and cached by the bridge, then `SDL_SetCursor` — and records
    /// the request. **SDL's cursor is process-global**, not per window (hence
    /// `CI-S`'s re-send on re-entry). Both grab hands show SDL's move cursor
    /// and both zooms the default one: SDL has no hand or zoom cursor, a
    /// documented platform constraint (human check Y6). A cursor SDL cannot
    /// create (the offscreen driver) leaves the current one.
    /// `mui_window_raise`: `SDL_RestoreWindow` when minimised, then `SDL_RaiseWindow` (`WA-A`).
    public func orderFrontAndMakeKey() {
        orderFrontCalls += 1
        _ = mui_window_raise(rawHandle)
    }

    /// How many times ``orderFrontAndMakeKey()`` was called — recorded so a test sees it without a window manager.
    public private(set) var orderFrontCalls = 0

    /// Asks the system to open `url` through `SDL_OpenURL` (`mui_open_url`; ruling `LI-D`, a link click's default
    /// action) and answers whether the request was made. A string with no scheme is refused first (`false`,
    /// nothing recorded or sent), so a bare word never reaches a platform's URL handler. Every accepted request
    /// is recorded in ``openedURLRequests``. **A test replaces ``openURLRequest``**: the default would launch the
    /// user's browser.
    public func openURL(_ url: String) -> Bool {
        guard Self.hasURLScheme(url) else { return false }
        openedURLRequests.append(url)
        if let request = openURLRequest { return request(url) }
        return url.withCString { mui_open_url($0) }
    }

    /// Every URL ``openURL(_:)`` accepted, in order.
    public private(set) var openedURLRequests: [String] = []

    /// Opens the **folder holding** the file at `url` in the system's file viewer (ruling `AS-Y`): `SDL_OpenURL` of
    /// its parent directory as a `file://` URL, through ``openURL(_:)`` (so ``openedURLRequests`` records it and a
    /// test's ``openURLRequest`` replaces the native call). SDL has no call that selects a file, so **the file is
    /// not selected**. `false`, and nothing sent, for a URL that is not a file URL or names nothing.
    public func revealFile(_ url: URL) -> Bool {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return false }
        return openURL(url.deletingLastPathComponent().absoluteString)
    }

    /// Replaces `SDL_OpenURL` (a test's seam; `nil`, the default, is the native call).
    var openURLRequest: (@MainActor (String) -> Bool)?

    /// Whether `url` starts with an RFC 3986 scheme (`ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ) ":"`).
    static func hasURLScheme(_ url: String) -> Bool {
        var count = 0
        for unit in url.utf8 {
            switch unit {
            case UInt8(ascii: ":"): return count > 0
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"): break
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "."):
                if count == 0 { return false }
            default: return false
            }
            count += 1
        }
        return false
    }

    public func setPointerStyle(_ style: PlatformPointerStyle) {
        pointerStyles.append(style)
        // Hidden is `SDL_HideCursor`; any other style shows the pointer first (`PH-G`). SDL's visibility
        // is process-global and idempotent, so there is nothing to balance. A driver that refuses
        // (the offscreen one may) leaves it as it was.
        if style == .hidden {
            _ = mui_set_cursor_visible(false)
            return
        }
        _ = mui_set_cursor_visible(true)
        if case .image(let image) = style {
            platform?.showImageCursor(image)   // `IC-E`; a window with no platform has no table
            return
        }
        platform?.noteSystemCursor()
        _ = mui_set_system_cursor(SDLCursorTable.systemCursor(for: style).bridgeValue)
    }

    public var onInput: ((InputEvent) -> Bool)?
    public var onResize: ((Size<Pixels>, Float) -> Void)?
    public var onAppearanceChange: ((Appearance) -> Void)?
    public var onClose: (() -> Void)?

    // MARK: Control active state (ruling EV-AB, amended by EV-AF)

    /// The platform whose focus tracking this window reads.
    weak var platform: SDLPlatform?
    /// The state last reported through ``onControlActiveStateChange`` (or
    /// noted before anyone listened) — what a change is measured against.
    private var reportedControlActiveState: ControlActiveState = .inactive

    /// This window's key state: `.key` while it has keyboard focus, `.active`
    /// while another window of its platform does, `.inactive` otherwise. Read
    /// from the platform's tracked focus, not SDL's window flags.
    public var controlActiveState: ControlActiveState {
        platform?.controlActiveState(of: id) ?? .inactive
    }

    /// Fired with the new value when ``controlActiveState`` changes — once per
    /// ``SDLPlatform/pumpEvents()``, and never for an unchanged state.
    public var onControlActiveStateChange: ((ControlActiveState) -> Void)?

    func noteControlActiveState() { reportedControlActiveState = controlActiveState }

    // MARK: Reduce Motion (plan task 13, ruling AN-AD)

    /// Always `false`: SDL3 has no Reduce Motion query. A per-OS read (GNOME's
    /// `enable-animations`, Windows' `SPI_GETCLIENTAREAANIMATION`, macOS's
    /// `NSWorkspace`) is a cross-platform roadmap item, not built here.
    public var accessibilityReduceMotion: Bool { false }

    /// Never fired — the value never changes (see ``accessibilityReduceMotion``).
    public var onAccessibilityReduceMotionChange: ((Bool) -> Void)?

    /// Always `false` (`MT-E`): SDL3 has no accessibility-display query, and the
    /// OS settings (GNOME's, the Windows transparency effect) are reachable only
    /// through a new dependency or a per-OS shell-out -- a documented platform
    /// constraint, not a divergence: `false` is SwiftUI's default.
    public var accessibilityReduceTransparency: Bool { false }

    /// Never fired -- the value never changes (see ``accessibilityReduceTransparency``).
    public var onAccessibilityReduceTransparencyChange: ((Bool) -> Void)?

    /// The standard settings, always (`AD-F`, divergence 1075): SDL 3.4 has no accessibility-display
    /// query (only `SDL_GetSystemTheme`), and a per-OS read (Windows `SPI_GETHIGHCONTRAST`,
    /// GNOME's `high-contrast`, KDE's) is carried. Auto-Play Animated Images answers `true`, the
    /// reading of a SwiftUI app whose user never turned it off (probe H0), not a bare
    /// `EnvironmentValues()`'s `false`.
    public var accessibilityDisplaySettings: AccessibilityDisplaySettings {
        AccessibilityDisplaySettings(playAnimatedImages: true)
    }

    /// Never fired -- the value never changes (see ``accessibilityDisplaySettings``).
    public var onAccessibilityDisplaySettingsChange: ((AccessibilityDisplaySettings) -> Void)?

    func publishControlActiveStateIfChanged() {
        let state = controlActiveState
        guard state != reportedControlActiveState else { return }
        reportedControlActiveState = state
        onControlActiveStateChange?(state)
    }

    /// Called with AccessKit's requests (ruling AX-C): `.activate` when a
    /// screen reader first asks for the tree, then the actions it performs.
    /// Delivered on the main thread from ``SDLPlatform/pumpEvents()``.
    public var onAccessibilityRequest: ((AccessibilityRequest) -> Bool)? {
        didSet { deliverAccessibilityRequests() }
    }

    #if AccessKit
    /// Hands the tree to AccessKit — AT-SPI on Linux, UI Automation on
    /// Windows, NSAccessibility on macOS (ruling AX-B).
    public func publishAccessibilityTree(_ tree: AccessibilityTree) {
        accessKit?.publish(.translate(tree, title: title, scale: Double(scaleFactor), ids: accessKitIDs))
    }

    /// Whether AccessKit's platform adapter exists for this window.
    public var isAccessibilityConnected: Bool { accessKit?.isConnected ?? false }

    /// AccessKit's own rendering of the tree it holds — Linux only, and only
    /// once a screen reader (or ``simulateAccessibilityActivation()``) asked.
    var accessKitDebugDescription: String? { accessKit?.debugDescription }

    /// Queues requests as AccessKit's callbacks would — for tests, which have
    /// no screen reader.
    func simulateAccessKitRequest(_ queued: AccessKitAdapter.Queued) { accessKit?.enqueueForTesting(queued) }
    #else
    /// Accepts the tree and drops it: built without the `AccessKit` trait,
    /// this window has no screen-reader bridge (ruling PX-H item 2).
    public func publishAccessibilityTree(_ tree: AccessibilityTree) {}

    /// Always `false` without the `AccessKit` trait — no adapter exists, so
    /// ``onAccessibilityRequest`` never fires.
    public var isAccessibilityConnected: Bool { false }
    #endif

    func deliverAccessibilityRequests() {
        #if AccessKit
        if let accessKit {
            for queued in accessKit.drain() {
                if let request = AccessKitSnapshot.request(for: queued, ids: accessKitIDs) {
                    parkedAccessibilityRequests.append(request)
                }
            }
        }
        #endif
        guard let onAccessibilityRequest, !parkedAccessibilityRequests.isEmpty else { return }
        let requests = parkedAccessibilityRequests
        parkedAccessibilityRequests = []
        for request in requests { _ = onAccessibilityRequest(request) }
    }

    /// AT-SPI asks no window handle, so Linux is told where the window is.
    private func updateAccessibilityWindowBounds() {
        #if AccessKit
        var x: Int32 = 0, y: Int32 = 0
        mui_window_position(UnsafeMutableRawPointer(handle), &x, &y)
        let scale = Double(scaleFactor), size = contentSize
        accessKit?.setWindowBounds(x: Double(x) * scale, y: Double(y) * scale,
                                   width: Double(size.width.value) * scale,
                                   height: Double(size.height.value) * scale)
        #endif
    }

    // MARK: Text input (ruling TI-A)

    /// The caret `setTextInputArea` last set; nil while text input is off.
    private(set) var textInputCaret: Bounds<Pixels>?
    /// Non-empty `TEXT_EDITING` text since the last commit or cancel (`KF-AB`).
    private(set) var isComposing = false

    public func setTextInputArea(_ caret: Bounds<Pixels>?) {
        guard caret != textInputCaret else { return }
        textInputCaret = caret
        if caret == nil { isComposing = false }
        let raw = UnsafeMutableRawPointer(handle)
        if let caret {
            _ = mui_window_start_text_input(raw, Int32(caret.origin.x.value.rounded(.down)),
                                            Int32(caret.origin.y.value.rounded(.down)),
                                            Int32(max(1, caret.size.width.value.rounded(.up))),
                                            Int32(max(1, caret.size.height.value.rounded(.up))))
        } else {
            _ = mui_window_stop_text_input(raw)
        }
    }

    /// Whether both Alt keys act as meta (`TRM-X`): an Alt combination is then a plain key, never text.
    private(set) var rawOptionKeys = false

    public func setRawOptionKeys(_ raw: Bool) { rawOptionKeys = raw }

    /// Whether keypad characters are keys, never text (`TRM-BM`): `producesText` is false for them and the
    /// `TEXT_INPUT` SDL sends after one is dropped.
    private(set) var rawKeypadKeys = false

    /// The text SDL will send for the keypad key just delivered as a key (`TRM-BM`), dropped when it arrives. Set by
    /// a key-down, cleared by the next key-down and by the text itself; SDL sends a key's text right after it.
    private var droppedKeypadText: String?

    public func setRawKeypadKeys(_ raw: Bool) {
        rawKeypadKeys = raw
        if !raw { droppedKeypadText = nil }
    }

    public func readClipboard() -> String? {
        guard let text = mui_clipboard_text() else { return nil }
        defer { mui_free(text) }
        return String(cString: text)
    }

    public func writeClipboard(_ text: String) { _ = mui_set_clipboard_text(text) }

    // MARK: Typed clipboard (rulings CB-D, CB-E, CB-H, CB-I)

    /// Replaces the clipboard with `representations`, each keyed by its
    /// `ClipboardMime` mime type (the first of two that map alike wins). The bridge
    /// copies every payload into one box (`CB-H`), so nothing here must outlive
    /// the call. `false` when nothing was written.
    public func writeClipboard(_ representations: [ClipboardRepresentation]) -> Bool {
        var seen = Set<String>()
        var mimes: [String] = []
        var payloads: [[UInt8]] = []
        for representation in representations where !representation.bytes.isEmpty {
            let mime = ClipboardMime.mime(forIdentifier: representation.type.identifier)
            guard seen.insert(mime).inserted else { continue }
            mimes.append(mime)
            payloads.append(representation.bytes)
        }
        guard !mimes.isEmpty else { return false }
        let names: [UnsafeMutablePointer<CChar>?] = mimes.map { duplicateCString($0) }
        defer { names.forEach { free($0) } }
        var sizes = payloads.map(\.count)
        var pointers = [UnsafePointer<UInt8>?](repeating: nil, count: payloads.count)
        func bind(_ index: Int) -> Bool {
            if index == payloads.count {
                let constNames = names.map { UnsafePointer<CChar>($0) }
                return constNames.withUnsafeBufferPointer { nameBuffer in
                    pointers.withUnsafeBufferPointer { byteBuffer in
                        sizes.withUnsafeMutableBufferPointer { sizeBuffer in
                            mui_clipboard_set(nameBuffer.baseAddress, byteBuffer.baseAddress,
                                              sizeBuffer.baseAddress, payloads.count)
                        }
                    }
                }
            }
            return payloads[index].withUnsafeBufferPointer { buffer in
                pointers[index] = buffer.baseAddress
                return bind(index + 1)
            }
        }
        return bind(0)
    }

    /// The identifiers of the clipboard's mime types, as SDL lists them (`CB-D`).
    public func clipboardTypeIdentifiers() -> [String] {
        var count = 0
        guard let list = mui_clipboard_mime_types(&count) else { return [] }
        defer { mui_free(UnsafeMutableRawPointer(list)) }
        return (0..<count).compactMap { index in
            list[index].map { ClipboardMime.identifier(forMime: String(cString: $0)) }
        }.filter { $0 != SDLWindow.clipboardPackIdentifier }   // the private pack is not a type (`CP-C`)
    }

    /// The clipboard's bytes as `identifier`'s mime type; `nil` when absent
    /// (`SDL_HasClipboardData` gates the read, `CB-H`).
    public func readClipboard(identifier: String) -> [UInt8]? {
        var size = 0
        let mime = ClipboardMime.mime(forIdentifier: identifier)
        guard let data = mui_clipboard_get(mime, &size) else { return nil }
        defer { mui_free(data) }
        return Array(UnsafeRawBufferPointer(start: data, count: size))
    }

    /// What the focus chain can do with the clipboard; SDL has no native Edit menu
    /// to enable, and the drawn bar reads the window's own state (`CB-E`), so this
    /// only records.
    private(set) var clipboardCommands: ClipboardCommands = []

    public func setClipboardCommands(_ commands: ClipboardCommands) { clipboardCommands = commands }

    // MARK: Clipboard items (`CP-E`); the item requirements are in `SDLClipboardItems.swift`.

    /// What `setClipboardChangeHandler(_:)` installed; `SDLPlatform.dispatch` calls it on
    /// `SDL_EVENT_CLIPBOARD_UPDATE` (`CP-G`).
    var clipboardChangeHandler: (@MainActor () -> Void)?

    public func setClipboardChangeHandler(_ handler: (@MainActor () -> Void)?) { clipboardChangeHandler = handler }

    /// Whether a key-down is one SDL will also send as `SDL_EVENT_TEXT_INPUT`
    /// — a printable keycode with no control or command — and so, while text
    /// input is on, not a key (ruling TI-A).
    /// Whether a key event belongs to the input method (ruling `KF-AB`): SDL sends key events
    /// and `TEXT_EDITING` separately, so while marked text is non-empty a key without control
    /// or command (↑ ↓ Esc, Return choosing a candidate) is not forwarded to `Window`.
    nonisolated static func suppressesKey(composing: Bool, modifiers: Modifiers) -> Bool {
        composing && modifiers.isDisjoint(with: [.control, .command])
    }

    nonisolated static func producesText(keycode: UInt32, modifiers: Modifiers, rawOptionKeys: Bool = false,
                                         scancode: UInt32 = 0, rawKeypadKeys: Bool = false) -> Bool {
        guard modifiers.isDisjoint(with: [.control, .command]) else { return false }
        if rawOptionKeys, modifiers.contains(.option) { return false }   // `TRM-X`
        // `TRM-BJ`: a keypad character key (digit, operator, period) sends text with Num Lock on, whatever
        // keycode the platform gave it; Enter sends none, so it stays a key.
        // `TRM-BM`: with the keypad hint on, it is a key, and its text is dropped when it arrives.
        if let keypad = SDLKeys.keypadCharacter(scancode: scancode, keycode: keycode) { return keypad != "\r" && !rawKeypadKeys }
        return keycode >= 0x20 && keycode < 0x7F
    }

    public func startDisplayLink(_ tick: @escaping (Double) -> Void) {
        displayLinkTick = tick
        displayLinkPaused = false
    }

    public func setDisplayLinkPaused(_ paused: Bool) { displayLinkPaused = paused }

    /// Always `false` (ruling `DN-K` item 4): SDL3 has no API to start an
    /// operating-system drag — `SDL_events.h` lists only the five incoming
    /// `SDL_EVENT_DROP_*` events — so a drag stays in the window, and SDL's
    /// mouse auto-capture keeps its motion arriving outside it.
    public func beginExternalDrag(_ representations: [DragRepresentation], at position: Point<Pixels>) -> Bool {
        false
    }

    /// Ignored (ruling `DE-H`): SDL3 has no way to tell the drag source what a
    /// drop would do (`SDL_events.h` offers no feedback for `SDL_EVENT_DROP_*`).
    public func setDropOperation(_ operation: PlatformDropOperation) {}

    /// Always `false` (ruling `MN-C` item 3): SDL3 has no menu API, so
    /// `Window` draws the menu in the window (`MN-F`).
    public func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool {
        false
    }

    // MARK: Platform services (rulings `SV-G`, `SV-J`, `SV-M`)

    /// Calls `SDL_ShowOpenFileDialog` (`allow_many` as asked),
    /// `SDL_ShowOpenFolderDialog` for directory types alone
    /// (``dialogMode(_:)``, ruling `SV-AM`) or `SDL_ShowSaveFileDialog` (`default_location` = the default name) with
    /// this window as parent, filtered by ``dialogFilters(_:)``, and answers
    /// `true` (ruling `SV-G` item 1): every outcome — chosen, cancelled, or
    /// failed with `SDL_GetError()`'s text — arrives through SDL's callback,
    /// on whatever thread SDL calls it from, hopped onto the main thread by
    /// the bridge as `MUI_EVENT_DIALOG` and delivered as `.fileDialogResult`.
    /// The seam's texts reach SDL3's properties form when ``dialogLabels(_:)``
    /// yields any (ruling `SV-AO`): the `prompt` as the accept button's label,
    /// the `message` — SDL has no message field — or else the `title` as the
    /// dialog's title; each platform's dialog may ignore either (divergence
    /// 935). `false` only for a token outside `Int32`.
    public func presentFileDialog(_ dialog: PlatformFileDialog) -> Bool {
        guard let token = Int32(exactly: dialog.token) else { return false }
        let request: OpaquePointer?
        let location = Self.dialogLocation(dialog)
        switch Self.dialogMode(dialog) {
        case .openFiles(let allowMany):
            request = mui_dialog_request_new(token, false, allowMany, location)
        case .openFolders(let allowMany):
            request = mui_dialog_request_new(token, false, allowMany, location)
            if let request { mui_dialog_request_choose_folders(request) }
        case .save:
            request = mui_dialog_request_new(token, true, false, location)
        }
        guard let request else { return false }
        let labels = Self.dialogLabels(dialog)
        if labels.title != nil || labels.accept != nil {
            mui_dialog_request_set_labels(request, labels.title, labels.accept)
        }
        for filter in Self.dialogFilters(dialog.allowedTypes) {
            _ = mui_dialog_request_add_filter(request, filter.name, filter.pattern)
        }
        return mui_dialog_request_show(request, rawHandle)
    }

    /// Which SDL dialog shows `dialog` (ruling `SV-AM`).
    enum DialogMode: Equatable {
        /// `SDL_ShowOpenFileDialog`.
        case openFiles(allowMany: Bool)
        /// `SDL_ShowOpenFolderDialog` — no filters.
        case openFolders(allowMany: Bool)
        /// `SDL_ShowSaveFileDialog`, `default_location` the name.
        case save(defaultFilename: String?)
    }

    /// The SDL dialog for `dialog` (ruling `SV-AM`): an open dialog over
    /// directory types alone (`canChooseFiles` false, `[.folder]`) is
    /// `SDL_ShowOpenFolderDialog`; every other open dialog is the file
    /// dialog — SDL3 has none choosing both, so a folder type beside a file
    /// type chooses files only here (divergence 209).
    nonisolated static func dialogMode(_ dialog: PlatformFileDialog) -> DialogMode {
        switch dialog.kind {
        case .open(let allowsMultipleSelection):
            return dialog.canChooseFiles ? .openFiles(allowMany: allowsMultipleSelection)
                                         : .openFolders(allowMany: allowsMultipleSelection)
        case .save(let defaultFilename):
            return .save(defaultFilename: defaultFilename)
        }
    }

    /// SDL's `default_location` for `dialog` (ruling `SV-AQ`). SDL3 documents it
    /// as "the default folder or file to start the dialog at" and that "not all
    /// platforms support this option". Open: the directory with a trailing
    /// separator (so a GTK or portal dialog reads it as a folder), `nil` with
    /// none. Save: the directory joined with the default filename when both are
    /// given (the "or file" form, which names the starting folder and the
    /// suggested name at once), the directory alone with no name, and with no
    /// directory exactly what was passed before — the bare filename.
    nonisolated static func dialogLocation(_ dialog: PlatformFileDialog) -> String? {
        var directory = dialog.directory
        if let path = directory, !path.hasSuffix("/"), !path.hasSuffix("\\") { directory = path + "/" }
        if case .save(let defaultFilename) = dialog.kind {
            guard let directory else { return defaultFilename }
            return directory + (defaultFilename ?? "")
        }
        return directory
    }

    /// The texts SDL's dialog takes from `dialog` (ruling `SV-AO`): the accept
    /// button's label is the seam's `prompt`; the title is the `message` when
    /// there is one — SDL has no message field, and the title is the only text
    /// its dialogs show — else the seam's `title`. Each `nil` for the
    /// platform's own.
    nonisolated static func dialogLabels(_ dialog: PlatformFileDialog) -> (title: String?, accept: String?) {
        (dialog.message ?? dialog.title, dialog.prompt)
    }

    /// SDL's filters for `types` (rulings `SV-E`, `VD-G`, divergence 129): one
    /// per type that has filename extensions and none for a type without
    /// (`public.data`), so a list with no extension anywhere filters nothing
    /// (SDL is passed `NULL`). The pattern joins the extensions by `;`. The
    /// name — which SDL and the desktop's dialog show verbatim — is
    /// `"<description> (*.a;*.b)"` when the type has a description and
    /// `"*.a;*.b"` when not, never the identifier. Off Apple a type is
    /// matched by extension only.
    nonisolated static func dialogFilters(_ types: [PlatformFileType]) -> [(name: String, pattern: String)] {
        types.compactMap { type in
            guard !type.filenameExtensions.isEmpty else { return nil }
            let globs = type.filenameExtensions.map { "*.\($0)" }.joined(separator: ";")
            let name: String
            if let description = type.localizedDescription, !description.isEmpty {
                name = "\(description) (\(globs))"
            } else {
                name = globs
            }
            return (name, type.filenameExtensions.joined(separator: ";"))
        }
    }

    /// Takes the answer the bridge queued for `token` and delivers it as
    /// `.fileDialogResult` — an empty list a cancel, SDL's `NULL` a failure.
    func deliverDialogResult(token: Int32) {
        guard let result = mui_take_dialog_result(token) else { return }
        defer { mui_dialog_result_free(result) }
        let outcome: FileDialogResultEvent.Outcome
        switch mui_dialog_result_status(result) {
        case 1:
            outcome = .chosen((0..<mui_dialog_result_count(result)).compactMap { index in
                mui_dialog_result_path(result, index).map { String(cString: $0) }
            })
        case 0:
            outcome = .cancelled
        default:
            outcome = .failed(String(cString: mui_dialog_result_error(result)))
        }
        _ = onInput?(.fileDialogResult(FileDialogResultEvent(token: Int(token), outcome: outcome)))
    }

    /// Always `false` (ruling `SV-J` item 2): SDL's `SDL_ShowMessageBox`
    /// blocks in a nested loop — no frames, no display link, no AccessKit
    /// updates while it is up — and fails under the offscreen driver, so
    /// `Window` draws its in-window alert, as it draws the in-window menu.
    public func presentAlert(_ alert: PlatformAlert) -> Bool {
        false
    }

    /// Does nothing (ruling `SV-G` item 5): SDL3 has no call that closes a
    /// file dialog it showed, and this platform shows no alert. The answer
    /// that eventually arrives is delivered as input; `Window` has forgotten
    /// the token and runs nothing.
    public func dismissPresentation(token: Int) {}

    /// The last `setToolbar(_:)` argument (ruling `MD-J` item 5), recorded for
    /// tests; nothing else reads it.
    public private(set) var toolbar: PlatformToolbar?

    /// Records `toolbar` and answers `false` (ruling `MD-J` item 5): SDL3 has
    /// no native toolbar, so `Window` draws the toolbar inside the window
    /// (`MD-K`). `nil` clears the record.
    public func setToolbar(_ toolbar: PlatformToolbar?) -> Bool {
        self.toolbar = toolbar
        return false
    }

    /// `SDL_SetWindowMinimumSize`/`SDL_SetWindowMaximumSize` (ruling `SV-M`):
    /// the minimum rounded up, the maximum down, `nil` — and an axis beyond
    /// `Int32` (the seam's unbounded `greatestFiniteMagnitude`) — as 0, SDL's
    /// "no limit". SDL resizes a window outside the new limits itself, and
    /// its resize reaches `onResize`.
    public func setContentSizeLimits(minimum: Size<Pixels>?, maximum: Size<Pixels>?) {
        func points(_ value: Float?, _ rule: FloatingPointRoundingRule) -> Int32 {
            guard let value, value.isFinite, value > 0 else { return 0 }
            return Int32(exactly: value.rounded(rule)) ?? 0
        }
        let minW = points(minimum?.width.value, .up), minH = points(minimum?.height.value, .up)
        // A maximum that rounds below its minimum (the same fractional value
        // rounds the two apart) is raised to it; 0 stays "no limit" (`SV-AG`
        // item 1).
        func atLeast(_ high: Int32, _ low: Int32) -> Int32 { high == 0 ? 0 : max(high, low) }
        let maxW = atLeast(points(maximum?.width.value, .down), minW)
        let maxH = atLeast(points(maximum?.height.value, .down), minH)
        _ = mui_window_set_size_limits(rawHandle, minW, minH, maxW, maxH)
        sizeLimits = (minW, minH, maxW, maxH)
        publishChrome()
    }

    // MARK: Drops in (ruling `DN-M`)

    /// The drop session SDL's events are building, or `nil` between them.
    /// `entered` is whether `.entered` was sent; `position` the last place the
    /// drop was reported.
    private struct DropSession {
        var entered = false
        var position = Point(x: Pixels(0), y: Pixels(0))
        var items: [DropItem] = []
    }
    private var dropSession: DropSession?

    /// `public.file-url` and `public.utf8-plain-text` with their parents —
    /// `ContentType.fileURL`'s and `.utf8PlainText`'s conformance, spelled as
    /// strings because this package does not import `MetalUI`.
    nonisolated static let fileURLType = PasteboardType(identifier: "public.file-url",
                                                        conformsTo: ["public.data", "public.item", "public.url"])
    nonisolated static let utf8TextType = PasteboardType(identifier: "public.utf8-plain-text",
                                                         conformsTo: ["public.data", "public.item",
                                                                      "public.plain-text", "public.text"])

    /// One run of `SDL_EVENT_DROP_*` events as one drop session (`DN-M` item
    /// 1): the first position — or, if none came, the first item's — enters
    /// with the items unknown (SDL gives none until the drop); each later
    /// position moves; `COMPLETE` performs at the last position with every
    /// item gathered, or exits when none arrived. Each event's text is copied
    /// here, at once: SDL owns it until the next poll.
    private func handleDrop(_ event: MUIEvent) {
        let position = Point(x: Pixels(event.x), y: Pixels(event.y))
        func enter() {
            dropSession?.position = position
            guard dropSession?.entered == false else { return }
            dropSession?.entered = true
            _ = onInput?(.drop(.entered(position: position, items: nil)))
        }
        switch Int(event.kind) {
        case Int(MUI_EVENT_DROP_BEGIN):
            dropSession = DropSession()
        case Int(MUI_EVENT_DROP_POSITION):
            if dropSession == nil { dropSession = DropSession() }
            if dropSession?.entered == true {
                dropSession?.position = position
                _ = onInput?(.drop(.moved(position: position)))
            } else {
                enter()
            }
        case Int(MUI_EVENT_DROP_FILE), Int(MUI_EVENT_DROP_TEXT):
            guard let text = event.text else { return }
            if dropSession == nil { dropSession = DropSession() }
            let string = String(cString: text)
            let isFile = Int(event.kind) == Int(MUI_EVENT_DROP_FILE)
            let type = isFile ? Self.fileURLType : Self.utf8TextType
            let bytes = Array((isFile ? Self.fileURLString(fromPath: string) : string).utf8)
            dropSession?.items.append(DropItem(types: [type]) { $0 == type.identifier ? bytes : nil })
            if dropSession?.entered == false { enter() }
        case Int(MUI_EVENT_DROP_COMPLETE):
            guard let session = dropSession else { return }
            dropSession = nil
            if !session.items.isEmpty {
                _ = onInput?(.drop(.performed(position: session.position, items: session.items)))
            } else if session.entered {
                _ = onInput?(.drop(.exited))
            }
        default:
            break
        }
    }

    /// Ends an open drop session with `.exited` — an ordinary pointer motion
    /// means the drag left without a `COMPLETE` (`DN-M` item 1).
    private func endDropSessionOnMotion() {
        guard let session = dropSession else { return }
        dropSession = nil
        if session.entered { _ = onInput?(.drop(.exited)) }
    }

    /// A dropped path as a `file://` URL string (`DN-M` item 1): RFC 3986's
    /// unreserved characters and `/` kept, every other byte of its UTF-8
    /// percent-encoded; a Windows path's backslashes become slashes, and a
    /// drive path `C:\…` becomes `file:///C:/…` (the drive's colon kept).
    nonisolated static func fileURLString(fromPath path: String) -> String {
        var slashed = path.replacingBackslashes()
        var prefix = "file://"
        let scalars = Array(slashed.unicodeScalars)
        if scalars.count >= 2, scalars[1] == ":", scalars[0].isASCIILetter {
            prefix = "file:///" + String(scalars[0]) + ":"
            slashed = String(String.UnicodeScalarView(scalars.dropFirst(2)))
        } else if !slashed.hasPrefix("/") {
            prefix = "file:///"
        }
        var encoded = ""
        for byte in slashed.utf8 {
            let c = Character(Unicode.Scalar(byte))
            if byte < 0x80, c.isASCIILetterOrDigit || "-._~/".contains(c) {
                encoded.append(c)
            } else {
                let hex = String(byte, radix: 16, uppercase: true)
                encoded += "%" + (hex.count == 1 ? "0" + hex : hex)
            }
        }
        return prefix + encoded
    }

    /// Whether the platform should tick this window this pass.
    var linkRunning: Bool { displayLinkTick != nil && !displayLinkPaused && !closed }

    func tick(_ now: Double) { displayLinkTick?(now) }

    /// Shows a window opened hidden.
    public func show() { _ = mui_window_show(UnsafeMutableRawPointer(handle)) }

    func appearanceChanged() { onAppearanceChange?(appearance) }

    // MARK: App shell (rulings `AS-B` item 6, `AS-D` item 5, `AS-E` item 6, `AS-J` item 2)

    /// Asked when SDL reports a close request for this window — the window
    /// manager's close button, Alt-F4 (ruling `AS-B` item 6): `nil` or `true`
    /// closes, `false` keeps the window open. Never asked by ``close()``.
    public var onCloseRequest: (() -> Bool)?

    /// Closes the window without asking: hides it (`SDL_HideWindow`), takes
    /// it out of its platform and fires ``onClose`` once; a second call does
    /// nothing. The window itself is destroyed when this object is released.
    /// The platform's approved close request runs the same body. Pinned by
    /// `sdlCloseHidesRemovesAndFiresOnCloseOnce`.
    public func close() {
        guard !closed else { return }
        closed = true
        scrollClassifier.reset()   // no `.ended` after a close (`TP-F`)
        _ = mui_window_hide(rawHandle)
        platform?.remove(self)
        onClose?()
    }

    /// Every `setDocumentEdited(_:)` argument, in order — recorded for tests.
    public private(set) var documentEditedCalls: [Bool] = []

    /// Records the value and changes nothing (ruling `AS-D` item 5): SDL3 has
    /// no edited marker, and the title is never altered behind the app's back
    /// (`Window.title` must read what the window shows). An app wanting a
    /// marker on Linux or Windows writes it into its title.
    public func setDocumentEdited(_ edited: Bool) { documentEditedCalls.append(edited) }

    /// Every `setSubtitle(_:)` argument, in order (`AE-D`).
    public private(set) var subtitleCalls: [String] = []

    /// Records the subtitle and changes nothing (ruling `AE-D`): SDL3 has no subtitle, and the title is
    /// never altered behind the app's back (the edited marker's rule, `AS-D` item 5).
    public func setSubtitle(_ subtitle: String) { subtitleCalls.append(subtitle) }

    /// Every `setDismissEnabled(_:)` argument, in order (`AE-D`).
    public private(set) var dismissEnabledCalls: [Bool] = []

    /// Records the value and changes nothing (ruling `AE-D`): the system title bar's close button cannot be
    /// disabled through SDL3. `Window` refuses the request it raises (`onCloseRequest` answers `false`).
    public func setDismissEnabled(_ enabled: Bool) { dismissEnabledCalls.append(enabled) }

    /// Every `setRepresentedFilePath(_:)` argument, in order.
    public private(set) var representedPaths: [String?] = []

    /// Records the path and changes nothing (ruling `AS-D` item 5): SDL3 has
    /// no represented file.
    public func setRepresentedFilePath(_ path: String?) { representedPaths.append(path) }

    /// Every `setTitleBarStyle(_:)` argument, in order.
    public private(set) var titleBarStyles: [PlatformTitleBarStyle] = []

    /// The style `Window` asked for last (`CW-S`): applied at once, or on leaving fullscreen.
    private var requestedStyle: PlatformTitleBarStyle = .standard
    /// Whether the window has no system frame now (`SDL_WINDOW_BORDERLESS`).
    var isBorderless: Bool { mui_window_is_borderless(rawHandle) }
    /// Tests: stands in for the window manager's fullscreen flag, which a hidden window never sets.
    var fullscreenOverride: Bool?
    private var isFullscreen: Bool { fullscreenOverride ?? mui_window_is_fullscreen(rawHandle) }
    /// Whether a style was requested in fullscreen and waits for the leave.
    private var styleDeferred = false

    /// `.hidden` makes the window borderless (`SDL_SetWindowBordered`), `.standard` restores the border
    /// (ruling `CW-B`); both answer `true`. A fullscreen window cannot change its border: the request is
    /// recorded, answered `true` (the insets are zero in fullscreen anyway) and applied on leaving
    /// fullscreen (`CW-S`). `false` only where SDL refuses.
    public func setTitleBarStyle(_ style: PlatformTitleBarStyle) -> Bool {
        titleBarStyles.append(style)
        requestedStyle = style
        if isFullscreen { styleDeferred = true; return true }
        styleDeferred = false
        let applied = mui_window_set_bordered(rawHandle, style == .standard)
        publishChrome()
        return applied
    }

    /// Every `setTitleBarMetrics(height:controlsLeading:)` pair, in order (ruling `AS-R`).
    public private(set) var titleBarMetricsRequests: [(height: Float?, controlsLeading: Float?)] = []
    /// The pair last asked for; `nil` fields keep the system value.
    private var titleBarMetrics: (height: Float?, controlsLeading: Float?) = (nil, nil)

    /// Stores the pair and answers `true` (ruling `AS-R`): the band is drawn by `Window`, so SDL has
    /// nothing to move — ``titleBarInsets`` follows `height`, and under macOS `controlsLeading` the drawn
    /// cluster's left inset. A right-hand cluster (Windows, Linux) ignores `controlsLeading`.
    public func setTitleBarMetrics(height: Float?, controlsLeading: Float?) -> Bool {
        titleBarMetricsRequests.append((height, controlsLeading))
        titleBarMetrics = (height, controlsLeading)
        return true
    }

    /// The band `Window` keeps clear while the hidden style is applied and the window is not fullscreen
    /// (ruling `CW-D`): 32 points (the app's `height`, `AS-R`), plus the edge of the cluster of window
    /// buttons `Window` draws — 138 on the right on Linux and Windows, 70 on the left through macOS (the
    /// app's `controlsLeading` + 62 there: 52 of circles and a 10-point margin). Zero otherwise.
    public var titleBarInsets: Edges<Pixels> {
        guard isBorderless, !isFullscreen else { return Edges(all: Pixels(0)) }
        let band = titleBarMetrics.height ?? 32
        #if os(macOS)
        return Edges(top: Pixels(band), right: Pixels(0), bottom: Pixels(0),
                     left: Pixels(titleBarMetrics.controlsLeading.map { $0 + 62 } ?? 70))
        #else
        return Edges(top: Pixels(band), right: Pixels(138), bottom: Pixels(0), left: Pixels(0))
        #endif
    }

    /// Every `performTitleBarPress(clickCount:)` argument, in order.
    public private(set) var titleBarPresses: [Int] = []

    /// A double click (or more) toggles zoom and answers what the window manager answered; a single click
    /// answers `false` — the hit test already moved the window (rulings `AS-J` item 2, `CW-I`).
    public func performTitleBarPress(clickCount: Int) -> Bool {
        titleBarPresses.append(clickCount)
        guard clickCount >= 2 else { return false }
        return performWindowAction(.toggleZoom)
    }

    /// Every `performWindowDrag()` call, in order (ruling `WD-F`).
    public private(set) var windowDragRequests = 0

    /// Records the request and answers `false` (ruling `WD-F`, divergence 276 amended): a handle moves the
    /// window through a drag region, which SDL honours before the press reaches `Window` (`CW-E`).
    public func performWindowDrag() -> Bool {
        windowDragRequests += 1
        return false
    }

    // MARK: Window chrome (item S1, rulings `CW-B`…`CW-I`)

    /// The last list `Window` published through `setWindowDragRegions(_:)` (capped at 64).
    public private(set) var windowDragRegions: [Bounds<Pixels>] = []

    /// The limits last set, to find the axes that cannot change (`CW-G`).
    private var sizeLimits: (minW: Int32, minH: Int32, maxW: Int32, maxH: Int32) = (0, 0, 0, 0)

    /// Records `regions` and publishes them with the borderless window's edges through
    /// `SDL_SetWindowHitTest` over a locked snapshot (`CW-E`, `CW-H`). Answers `true` — the platform uses
    /// regions — unless SDL refuses the callback. A window with neither edges nor regions installs nothing.
    public func setWindowDragRegions(_ regions: [Bounds<Pixels>]) -> Bool {
        windowDragRegions = Array(regions.prefix(ChromeHitSnapshot.maximumRegions))
        return publishChrome()
    }

    /// Builds the snapshot from the window's current size, flags and limits and hands it to the bridge, or
    /// clears the callback when nothing needs it. Main thread; also called on every resize (`CW-M` 2).
    @discardableResult
    func publishChrome() -> Bool {
        let borderless = isBorderless
        guard borderless || !windowDragRegions.isEmpty else {
            return mui_window_set_hit_test(rawHandle, nil)
        }
        var width: Int32 = 0, height: Int32 = 0
        mui_window_size(rawHandle, &width, &height)
        let zoomed = mui_window_is_maximized(rawHandle) || isFullscreen
        let fixedW = sizeLimits.maxW > 0 && sizeLimits.maxW <= sizeLimits.minW
        let fixedH = sizeLimits.maxH > 0 && sizeLimits.maxH <= sizeLimits.minH
        var snapshot = MUIChromeSnapshot()
        mui_chrome_snapshot_init(&snapshot, Float(width), Float(height), borderless, zoomed, !fixedW, !fixedH)
        for r in windowDragRegions {
            _ = mui_chrome_snapshot_add_rect(&snapshot, r.origin.x.value, r.origin.y.value,
                                             r.size.width.value, r.size.height.value)
        }
        return mui_window_set_hit_test(rawHandle, &snapshot)
    }

    /// Whether the bridge has the hit-test callback installed.
    var hitTestInstalled: Bool { mui_window_hit_test_installed(rawHandle) }

    /// The callback's answer at `point`, through the same locked copy SDL's callback takes.
    func chromeHit(at point: Point<Pixels>) -> ChromeHit {
        SDLChrome.hit(fromBridge: mui_window_chrome_hit(rawHandle, point.x.value, point.y.value))
    }

    /// Every `performWindowAction(_:)` argument, in order.
    public private(set) var windowActions: [PlatformWindowAction] = []
    /// What the window manager answered the last time.
    private(set) var lastWindowActionAnswer = false

    /// Minimises, or maximises a normal window and restores a maximised one (`SDL_MinimizeWindow`,
    /// `SDL_MaximizeWindow`, `SDL_RestoreWindow`); answers SDL's result.
    public func performWindowAction(_ action: PlatformWindowAction) -> Bool {
        windowActions.append(action)
        switch action {
        case .minimize:
            lastWindowActionAnswer = mui_window_minimize(rawHandle)
        case .toggleZoom:
            lastWindowActionAnswer = mui_window_is_maximized(rawHandle)
                ? mui_window_restore(rawHandle) : mui_window_maximize(rawHandle)
        }
        return lastWindowActionAnswer
    }

    /// `false`: SDL has no native window buttons under the hidden style (`CW-C`) — `Window` draws them.
    public var hasNativeWindowControls: Bool { false }

    /// The window manager's maximised flag.
    public var isZoomed: Bool { mui_window_is_maximized(rawHandle) }

    /// A resize, maximise or fullscreen event: refresh the snapshot (`CW-M` 2) and, on leaving fullscreen,
    /// apply the style asked for meanwhile (`CW-S`).
    private func chromeWindowChanged() {
        if styleDeferred && !isFullscreen {
            styleDeferred = false
            _ = mui_window_set_bordered(rawHandle, requestedStyle == .standard)
        }
        publishChrome()
    }

    // MARK: Scroll streams (rulings `TP-B`…`TP-F`, `TP-I`, `TP-M`)

    private var scrollClassifier = SDLScrollClassifier()
    /// The last precise event's position and modifiers, which the inferred `.ended` repeats.
    private var scrollStreamPosition = Point(x: Pixels(0), y: Pixels(0))
    private var scrollStreamModifiers: Modifiers = []

    func setScrollPrecision(_ mode: SDLScrollPrecision) { scrollClassifier.mode = mode }

    /// When the open precise stream ends, or `nil`.
    var scrollDeadline: Double? { scrollClassifier.deadline }

    /// A wheel event, classified: precise events carry synthesized phases, a stale stream's `.ended` comes
    /// first. `timestamp` is `mui_now`'s clock (SDL's `SDL_GetTicksNS`).
    func handleWheel(dx: Float, dy: Float, timestamp: Double, modifiers: Modifiers, position: Point<Pixels>) {
        let result = scrollClassifier.classify(dx: dx, dy: dy, at: timestamp)
        if result.closedStale { deliverScrollEnd(timestamp: timestamp) }
        if result.isPrecise {
            scrollStreamPosition = position
            scrollStreamModifiers = modifiers
        }
        _ = onInput?(.scrollWheel(ScrollEvent(position: position,
                                              delta: SDLKeys.scrollDelta(x: dx, y: dy),
                                              modifiers: modifiers, phase: result.phase, momentumPhase: .none,
                                              isPrecise: result.isPrecise, timestamp: timestamp)))
    }

    /// Delivers the inferred `.ended` when the quiet interval has passed.
    func expireScrollStream(now: Double) {
        if scrollClassifier.expire(at: now) { deliverScrollEnd(timestamp: now) }
    }

    private func deliverScrollEnd(timestamp: Double) {
        _ = onInput?(.scrollWheel(ScrollEvent(position: scrollStreamPosition,
                                              delta: Point(x: Pixels(0), y: Pixels(0)),
                                              modifiers: scrollStreamModifiers, phase: .ended,
                                              momentumPhase: .none, isPrecise: true, timestamp: timestamp)))
    }

    /// Focus loss: the stream is dropped and nothing is delivered (`Window` cancels the gesture, `IF-H`).
    func focusLost() { scrollClassifier.reset() }

    /// The last pointer position a motion, button or wheel event delivered —
    /// where a pinch, which has none in SDL, is placed (ruling `CI-K` item 2).
    private var lastPointerPosition = Point(x: Pixels(0), y: Pixels(0))
    /// The previous scale of the pinch under way (1 at its start), for a
    /// cumulative driver's delta.
    private var pinchPreviousScale: Double = 1

    /// A pinch step as `.magnify` (ruling `CI-K` item 1): BEGIN and END carry
    /// no delta; an UPDATE's is `SDLPinch.delta` against the previous scale.
    func handlePinch(_ event: MUIEvent, cumulative: Bool) {
        let phase: InputPhase
        var magnification = 0.0
        switch Int(event.phase) {
        case Int(MUI_PINCH_BEGIN):
            phase = .began
            pinchPreviousScale = 1
        case Int(MUI_PINCH_UPDATE):
            phase = .changed
            let scale = Double(event.scale)
            magnification = SDLPinch.delta(scale: scale, previous: pinchPreviousScale, cumulative: cumulative)
            pinchPreviousScale = scale
        default:
            phase = .ended
            pinchPreviousScale = 1
        }
        _ = onInput?(.magnify(MagnifyEvent(position: lastPointerPosition, magnification: magnification,
                                           phase: phase, modifiers: SDLKeys.modifiers(event.modifiers),
                                           timestamp: event.timestamp)))
    }

    func handle(_ event: MUIEvent) {
        let position = Point(x: Pixels(event.x), y: Pixels(event.y))
        let modifiers = SDLKeys.modifiers(event.modifiers)
        switch Int(event.kind) {
        case Int(MUI_EVENT_MOUSE_DOWN), Int(MUI_EVENT_MOUSE_UP), Int(MUI_EVENT_RIGHT_DOWN),
             Int(MUI_EVENT_RIGHT_UP), Int(MUI_EVENT_OTHER_DOWN), Int(MUI_EVENT_OTHER_UP),
             Int(MUI_EVENT_MOUSE_MOVE), Int(MUI_EVENT_MOUSE_DRAG), Int(MUI_EVENT_RIGHT_DRAG),
             Int(MUI_EVENT_OTHER_DRAG), Int(MUI_EVENT_WHEEL):
            lastPointerPosition = position
        default:
            break
        }
        switch Int(event.kind) {
        case Int(MUI_EVENT_RESIZE), Int(MUI_EVENT_EXPOSED):
            if Int(event.kind) == Int(MUI_EVENT_RESIZE) { chromeWindowChanged() }
            updateAccessibilityWindowBounds()
            onResize?(contentSize, scaleFactor)
        case Int(MUI_EVENT_MOUSE_DOWN):
            _ = onInput?(.mouseDown(MouseEvent(position: position, modifiers: modifiers,
                                               clickCount: Int(event.clicks), timestamp: event.timestamp)))
        case Int(MUI_EVENT_MOUSE_UP):
            _ = onInput?(.mouseUp(MouseEvent(position: position, modifiers: modifiers,
                                             clickCount: Int(event.clicks), timestamp: event.timestamp)))
        case Int(MUI_EVENT_RIGHT_DOWN):   // the secondary button (ruling MN-B item 3)
            _ = onInput?(.rightMouseDown(MouseEvent(position: position, modifiers: modifiers,
                                                    clickCount: Int(event.clicks), buttonNumber: 1)))
        case Int(MUI_EVENT_RIGHT_UP):
            _ = onInput?(.rightMouseUp(MouseEvent(position: position, modifiers: modifiers,
                                                  clickCount: Int(event.clicks), buttonNumber: 1)))
        case Int(MUI_EVENT_OTHER_DOWN):   // middle, X1, X2… in AppKit's numbering (ruling CI-E item 4)
            _ = onInput?(.otherMouseDown(MouseEvent(position: position, modifiers: modifiers,
                                                    clickCount: Int(event.clicks),
                                                    buttonNumber: SDLButtons.appKitNumber(sdlButton: event.button))))
        case Int(MUI_EVENT_OTHER_UP):
            _ = onInput?(.otherMouseUp(MouseEvent(position: position, modifiers: modifiers,
                                                  clickCount: Int(event.clicks),
                                                  buttonNumber: SDLButtons.appKitNumber(sdlButton: event.button))))
        case Int(MUI_EVENT_RIGHT_DRAG):
            endDropSessionOnMotion()
            _ = onInput?(.rightMouseDragged(MouseEvent(position: position, modifiers: modifiers, buttonNumber: 1)))
        case Int(MUI_EVENT_OTHER_DRAG):
            endDropSessionOnMotion()
            _ = onInput?(.otherMouseDragged(MouseEvent(position: position, modifiers: modifiers,
                                                       buttonNumber: SDLButtons.appKitNumber(sdlButton: event.button))))
        case Int(MUI_EVENT_MOUSE_MOVE):
            endDropSessionOnMotion()
            _ = onInput?(.mouseMoved(MouseEvent(position: position, modifiers: modifiers)))
        case Int(MUI_EVENT_MOUSE_DRAG):
            endDropSessionOnMotion()
            _ = onInput?(.mouseDragged(MouseEvent(position: position, modifiers: modifiers,
                                                  timestamp: event.timestamp)))
        case Int(MUI_EVENT_MOUSE_LEAVE):   // the pointer left the window (ruling SV-N item 7)
            _ = onInput?(.pointerExited)
        case Int(MUI_EVENT_DROP_BEGIN), Int(MUI_EVENT_DROP_POSITION), Int(MUI_EVENT_DROP_FILE),
             Int(MUI_EVENT_DROP_TEXT), Int(MUI_EVENT_DROP_COMPLETE):
            handleDrop(event)
        case Int(MUI_EVENT_TEXT_INPUT):
            guard textInputCaret != nil, let text = event.text else { return }
            // `TRM-X`: with Alt as meta, the text an Alt combination produced is not typed (the key went as a key).
            if rawOptionKeys, modifiers.contains(.option) { return }
            // `TRM-BM`: the text of a keypad key that went as a key is not typed as well.
            if let dropped = droppedKeypadText {
                droppedKeypadText = nil
                if dropped == String(cString: text) { return }
            }
            isComposing = false   // a commit ends the composition
            _ = onInput?(.textInput(String(cString: text)))
        case Int(MUI_EVENT_TEXT_EDITING):
            guard textInputCaret != nil, let text = event.text else { return }
            let marked = String(cString: text)
            isComposing = !marked.isEmpty
            _ = onInput?(.textComposition(SDLKeys.composition(marked,
                                                             start: Int(event.start), length: Int(event.length))))
        case Int(MUI_EVENT_WHEEL):
            // SDL 3.4 has no scroll phase, momentum or precise flag (`CI-I` item 6): the delta is lines,
            // scaled to points; precision and phases are inferred (`TP-B`, `TP-F`).
            handleWheel(dx: event.dx, dy: event.dy, timestamp: event.timestamp, modifiers: modifiers,
                        position: position)
        case Int(MUI_EVENT_FOCUS_GAINED):
            _ = onInput?(.modifiersChanged(modifiers))
        case Int(MUI_EVENT_KEY_DOWN), Int(MUI_EVENT_KEY_UP):
            if Int(event.kind) == Int(MUI_EVENT_KEY_DOWN) { droppedKeypadText = nil }
            if textInputCaret != nil,
               Self.producesText(keycode: event.keycode, modifiers: modifiers, rawOptionKeys: rawOptionKeys,
                                 scancode: event.scancode, rawKeypadKeys: rawKeypadKeys) { return }
            // `TRM-BM`: a keypad character that went as a key still gets its text from SDL: remember to drop it.
            if rawKeypadKeys, textInputCaret != nil, Int(event.kind) == Int(MUI_EVENT_KEY_DOWN),
               modifiers.isDisjoint(with: [.control, .command]),
               !(rawOptionKeys && modifiers.contains(.option)),
               let keypad = SDLKeys.keypadCharacter(scancode: event.scancode, keycode: event.keycode), keypad != "\r" {
                droppedKeypadText = String(keypad)
            }
            // KF-AB: while the input method composes, its keys are its own.
            if Self.suppressesKey(composing: isComposing, modifiers: modifiers) { return }
            let key = SDLKeys.keyEvent(keycode: event.keycode, scancode: event.scancode, modifiers: modifiers,
                                       isRepeat: event.repeat, timestamp: event.timestamp)
            _ = onInput?(Int(event.kind) == Int(MUI_EVENT_KEY_DOWN) ? .keyDown(key) : .keyUp(key))
        default:
            break
        }
    }

    // The window outlives no one but its platform; deinit is its end.
    nonisolated deinit {
        MainActor.assumeIsolated {
            windowRenderer = nil
            #if AccessKit
            accessKit = nil
            #endif
            mui_window_destroy(UnsafeMutableRawPointer(handle))
        }
    }
}

private extension String {
    func replacingBackslashes() -> String { String(map { $0 == "\\" ? "/" : $0 }) }
}

private extension Unicode.Scalar {
    var isASCIILetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
}

private extension Character {
    var isASCIILetterOrDigit: Bool {
        guard let scalar = unicodeScalars.first, unicodeScalars.count == 1 else { return false }
        return scalar.isASCIILetter || ("0"..."9").contains(scalar)
    }
}

/// SDL keys and wheels in the vocabulary AppKit's events use, which is the one
/// `Keymap` spells bindings in (ruling SP-C).
public enum SDLKeys {
    /// `(charactersIgnoringModifiers, characters)` for an SDL keycode: printable
    /// keycodes are their Unicode scalar (letters lowercase; shift uppercases
    /// `characters`), and keys with no printable spelling map to AppKit's
    /// private-use function-key characters, which `Keymap.namedKeys` reads.
    public static func characters(forKeycode keycode: UInt32, modifiers: Modifiers)
        -> (ignoringModifiers: String, characters: String) {
        if let named = named[keycode] { return (named, named) }
        guard keycode < 0x4000_0000, let scalar = Unicode.Scalar(keycode) else { return ("", "") }
        let plain = String(scalar)
        return (plain, modifiers.contains(.shift) ? plain.uppercased() : plain)
    }

    /// The `KeyEvent` for an SDL key-down or key-up (`TRM-BJ`). A key on the numeric keypad (by `scancode`) carries
    /// the character AppKit gives it (digit, operator, `.`, Enter as `\r`) and `isKeypad`, so a terminal can send
    /// its application-keypad sequence; every other key is `characters(forKeycode:modifiers:)`.
    static func keyEvent(keycode: UInt32, scancode: UInt32, modifiers: Modifiers, isRepeat: Bool,
                         timestamp: Double) -> KeyEvent {
        if let keypad = keypadCharacter(scancode: scancode, keycode: keycode) {
            var key = KeyEvent(charactersIgnoringModifiers: keypad, characters: keypad, modifiers: modifiers,
                               isRepeat: isRepeat, timestamp: timestamp)
            key.unshiftedKey = keypad
            key.isKeypad = true
            return key
        }
        let keys = characters(forKeycode: keycode, modifiers: modifiers)
        var key = KeyEvent(charactersIgnoringModifiers: keys.ignoringModifiers,
                           characters: keys.characters, modifiers: modifiers,
                           isRepeat: isRepeat, timestamp: timestamp)
        key.unshiftedKey = keys.ignoringModifiers   // SDL's keycode is the unshifted key (`KF-AL`)
        return key
    }

    /// The character of a numeric-keypad key, or nil when the event is not one. The physical key (`scancode`,
    /// SDL_SCANCODE_KP_*) says "keypad"; the keycode must still be a keypad one (SDLK_KP_*, or the plain
    /// character or `\r` a layout or platform may give it): with Num Lock off SDL reports the key as End,
    /// Insert and so on, and then it is that key, not a keypad key.
    static func keypadCharacter(scancode: UInt32, keycode: UInt32) -> String? {
        guard let character = keypadScancodes[scancode] else { return nil }
        guard let plain = character.unicodeScalars.first?.value else { preconditionFailure("keypad characters are never empty") }
        guard keycode == 0x4000_0000 | scancode || keycode == plain else { return nil }
        return character
    }

    /// SDL_SCANCODE_KP_* (SDL_scancode.h) → the character AppKit reports for that key.
    static let keypadScancodes: [UInt32: String] = [
        84: "/", 85: "*", 86: "-", 87: "+", 88: "\r",
        89: "1", 90: "2", 91: "3", 92: "4", 93: "5", 94: "6", 95: "7", 96: "8", 97: "9", 98: "0",
        99: ".", 103: "=", 133: ","
    ]

    /// SDL keycodes whose AppKit character is not the keycode itself.
    static let named: [UInt32: String] = [
        0x08: "\u{7f}",            // SDLK_BACKSPACE → AppKit's delete (NSDeleteCharacter)
        0x7F: "\u{f728}",          // SDLK_DELETE → NSDeleteFunctionKey (forward delete)
        0x0D: "\r", 0x09: "\t", 0x1B: "\u{1b}", 0x20: " ",
        0x4000_0052: "\u{f700}", 0x4000_0051: "\u{f701}",   // up, down
        0x4000_0050: "\u{f702}", 0x4000_004F: "\u{f703}",   // left, right
        0x4000_004A: "\u{f729}", 0x4000_004D: "\u{f72b}",   // home, end
        0x4000_004B: "\u{f72c}", 0x4000_004E: "\u{f72d}",   // page up, page down
        0x4000_0049: "\u{f727}",   // SDLK_INSERT → NSInsertFunctionKey (`TRM-BJ`)
        0x4000_0065: "\u{f735}",   // SDLK_APPLICATION → NSMenuFunctionKey, the Menu key (ruling MN-G)
        0x4000_003A: "\u{f704}", 0x4000_003B: "\u{f705}", 0x4000_003C: "\u{f706}", 0x4000_003D: "\u{f707}",
        0x4000_003E: "\u{f708}", 0x4000_003F: "\u{f709}", 0x4000_0040: "\u{f70a}", 0x4000_0041: "\u{f70b}",
        0x4000_0042: "\u{f70c}", 0x4000_0043: "\u{f70d}", 0x4000_0044: "\u{f70e}", 0x4000_0045: "\u{f70f}",
        // F13-F20 (SDLK_F13...SDLK_F20) → NSF13FunctionKey...NSF20FunctionKey (ruling KF-AH)
        0x4000_0068: "\u{f710}", 0x4000_0069: "\u{f711}", 0x4000_006a: "\u{f712}", 0x4000_006b: "\u{f713}", 0x4000_006c: "\u{f714}", 0x4000_006d: "\u{f715}", 0x4000_006e: "\u{f716}", 0x4000_006f: "\u{f717}"
    ]

    /// SDL's editing event as a composition: `start`/`length` are code
    /// points (SDL's unit), converted to Character offsets and clamped; an
    /// empty text ends the composition. A negative start is "no selection":
    /// the caret at the end.
    static func composition(_ text: String, start: Int, length: Int) -> TextComposition {
        guard !text.isEmpty else { return .none }
        // The Characters that end at or before `codePoints` — rounding down
        // inside a grapheme.
        func characters(upTo codePoints: Int) -> Int {
            var scalars = 0, characters = 0
            for character in text {
                scalars += character.unicodeScalars.count
                if scalars > codePoints { break }
                characters += 1
            }
            return characters
        }
        guard start >= 0 else { return TextComposition(text: text, selection: text.count..<text.count) }
        let lower = characters(upTo: start)
        return TextComposition(text: text, selection: lower..<max(lower, characters(upTo: start + max(0, length))))
    }

    static func modifiers(_ bits: UInt32) -> Modifiers {
        var result: Modifiers = []
        if bits & UInt32(MUI_MOD_SHIFT) != 0 { result.insert(.shift) }
        if bits & UInt32(MUI_MOD_CONTROL) != 0 { result.insert(.control) }
        if bits & UInt32(MUI_MOD_OPTION) != 0 { result.insert(.option) }
        if bits & UInt32(MUI_MOD_COMMAND) != 0 { result.insert(.command) }
        return result
    }

    /// Points per wheel line — AppKit's `pointsPerScrollLine`, so a notched
    /// wheel scrolls the same distance on both platforms.
    public static let pointsPerScrollLine: Float = 10

    /// SDL reports wheel motion in lines, positive `y` away from the user
    /// (with "natural" scrolling already applied); AppKit's `scrollingDeltaY`
    /// is positive the same way.
    public static func scrollDelta(x: Float, y: Float) -> Point<Pixels> {
        Point(x: Pixels(x * pointsPerScrollLine), y: Pixels(y * pointsPerScrollLine))
    }
}
/// The bridge's hit answers as MetalUI's `ChromeHit` (`CW-H`), converted explicitly.
enum SDLChrome {
    static func hit(fromBridge raw: Int32) -> ChromeHit {
        switch raw {
        case Int32(MUI_CHROME_HIT_DRAGGABLE): return .draggable
        case Int32(MUI_CHROME_HIT_TOP_LEFT): return .resizeTopLeft
        case Int32(MUI_CHROME_HIT_TOP): return .resizeTop
        case Int32(MUI_CHROME_HIT_TOP_RIGHT): return .resizeTopRight
        case Int32(MUI_CHROME_HIT_RIGHT): return .resizeRight
        case Int32(MUI_CHROME_HIT_BOTTOM_RIGHT): return .resizeBottomRight
        case Int32(MUI_CHROME_HIT_BOTTOM): return .resizeBottom
        case Int32(MUI_CHROME_HIT_BOTTOM_LEFT): return .resizeBottomLeft
        case Int32(MUI_CHROME_HIT_LEFT): return .resizeLeft
        default: return .normal
        }
    }
}

/// `strdup`, spelled `_strdup` where the UCRT deprecates the POSIX name.
private func duplicateCString(_ string: String) -> UnsafeMutablePointer<CChar>? {
    #if os(Windows)
    _strdup(string)
    #else
    strdup(string)
    #endif
}
#else
/// The scroll heuristic's spelling with the `SDL` trait off (ruling `TP-N`).
public enum SDLScrollPrecision: Sendable, Hashable { case automatic, disabled }

/// Not built: the `SDL` trait is off (ruling PX-H item 4). `MetalUISDL` is
/// compiled with SDL3 only when a dependent enables the trait on its MetalUI
/// dependency — `.package(url: …, traits: ["SDL", "AccessKit"])`, or
/// `["SDL"]` without the screen-reader bridge — so a package that forgot it
/// reads the remedy in the error instead of "cannot find 'SDLPlatform'".
@available(*, unavailable, message: "enable the trait 'SDL' on the MetalUI dependency: .package(url: …, traits: [\"SDL\", \"AccessKit\"]) — docs/getting-started.md")
public final class SDLPlatform {
    /// The real initialiser's spelling, public so a call reports the class's
    /// unavailability — an implicit internal `init()` would report only
    /// "inaccessible due to 'internal' protection level" (guard 1.6).
    public init(hiddenWindows: Bool = false) throws {}

    /// The real `Options`' spelling (ruling `IC-J`), so `SDLPlatform(options:)`
    /// reports the trait's remedy too (guard 1.6).
    public struct Options: Sendable, Hashable {
        public var hidesWindows: Bool
        public var rendersOffscreen: Bool
        /// The single-instance role's spelling (item S7, guard 1.6b).
        public var singleInstance: SingleInstance?
        /// The application id's spelling (item XP-G13, ruling `AP-C`).
        public var applicationID: String?
        /// The scroll heuristic's spelling (ruling `TP-N`).
        public var scrollPrecision: SDLScrollPrecision
        public init(hidesWindows: Bool = false, rendersOffscreen: Bool = false,
                    singleInstance: SingleInstance? = nil, applicationID: String? = nil,
                    scrollPrecision: SDLScrollPrecision = .automatic) {
            self.scrollPrecision = scrollPrecision
            self.hidesWindows = hidesWindows
            self.rendersOffscreen = rendersOffscreen
            self.singleInstance = singleInstance
            self.applicationID = applicationID
        }
        public static let `default` = Options()
        public static let headless = Options(hidesWindows: true, rendersOffscreen: true)
        public static func headlessIfRequested(environment: [String: String] = [:]) -> Options { .default }
    }

    public init(options: Options) throws {}

    /// The real launcher's spelling (item S7, guard 1.6b).
    public static func launchingSingleInstance(id: String, forwarding: [String],
                                               options: Options = .default) throws -> SDLPlatform? { nil }
}

/// Not built: the `SDL` trait is off (ruling PX-H item 4); the real type is
/// `SingleInstance` (item S7). The same remedy as `SDLPlatform`'s.
@available(*, unavailable, message: "enable the trait 'SDL' on the MetalUI dependency: .package(url: …, traits: [\"SDL\", \"AccessKit\"]) — docs/getting-started.md")
public final class SingleInstance: Sendable, Hashable {
    public enum Outcome: Sendable { case primary(SingleInstance), forwarded, unavailable(Failure) }
    public enum Failure: Error, Equatable, Sendable {
        case emptyID, noListener, refused, insecureDirectory, pathTooLong, insecure, io(Int32)
    }
    public struct Configuration: Sendable {
        public init() {}
        public static let `default` = Configuration()
    }
    public static func claim(id: String, forwarding arguments: [String],
                             configuration: Configuration = .default) -> Outcome { .forwarded }
    public static func == (lhs: SingleInstance, rhs: SingleInstance) -> Bool { true }
    public func hash(into hasher: inout Hasher) {}
}
#endif
