import MetalUICore
import MetalUIPlatform
import MetalUIScene

// A window's hosted native views, driven from `drawFrameIfNeeded` (`NV-B`, `NV-J`, record 488; design §2). Everything here is
// behind `surfaceRegistry.native`: a window that never hosted a view pays one optional check per frame and nothing else.

extension Window {
    /// The platform window as a host of native views, or `nil` when it cannot host any (SDL; `NV-J`).
    private var nativeViewHost: (any NativeViewHosting)? {
        guard let host = platformWindow as? any NativeViewHosting, host.hostsNativeViews else { return nil }
        return host
    }

    /// Hands the platform the window's side of the seam (`NV-G`, `NV-C`), once at init: the hit test that answers from MetalUI's
    /// own hitbox order and the callback a view's `invalidateIntrinsicContentSize` ends in. A platform that does not host gets
    /// nothing.
    func installNativeViewHost() {
        surfaceRegistry.nativeHostAvailable = { [weak self] in self?.nativeViewHost != nil }
        guard let host = platformWindow as? any NativeViewHosting else { return }
        host.nativeHitTest = { [weak self] point in self?.nativeViewToken(at: point) }
        host.onNativeFocus = { [weak self] event in self?.handleNativeFocus(event) }
        host.onNativeKeyEquivalent = { [weak self] key in self?.dispatchNativeKeyEquivalent(key) ?? false }
        // A view that invalidates its size while the frame is being built is measured by that build anyway.
        host.onNativeIntrinsicSizeChange = { [weak self] in
            guard let self, !self.isDrawingFrame else { return }
            self.setNeedsRedraw()
        }
        if let touchHost = host as? any NativeTouchHosting {
            touchHost.onNativeTouch = { [weak self] touch in self?.handleNativeTouch(touch) ?? .release }
            touchHost.isNativeViewInsideScroller = { [weak self] token in self?.nativeViewIsInsideScroller(token) ?? false }
        }
    }

    /// Which hosted view `point` (window points) belongs to: the one whose element owns the topmost opaque hitbox there, so a
    /// popover, a scrim or a sibling painted over the view outranks it and the view keeps what nothing outranks it for
    /// (`NV-G`, `MN-Z`).
    func nativeViewToken(at point: Point<Pixels>) -> NativeViewToken? {
        // The drawn alert takes every pointer event (`SV-J` item 3): no hosted view is under the pointer while it is up.
        guard drawnAlert == nil, let registry = surfaceRegistry.native, let owner = topmostHitboxOwner(at: point) else { return nil }
        return registry.token(ownedBy: owner, at: point)
    }

    /// **Inside the platform's resize** (`NV-E`): while a hosted view is attached, the frame is drawn here and now, not on the
    /// next tick, and is synced, so the window frame, MetalUI's pixels and the view's frame land in AppKit's own transaction.
    /// One draw per size: `setFrameSize` may call this several times for one step.
    func drawNativeResizeFrame(_ size: Size<Pixels>, _ scale: Float) {
        guard let registry = surfaceRegistry.native, !isDrawingFrame, registry.hasAttachedViews else { return }
        let key = (width: size.width.value, height: size.height.value, scale: scale)
        if let last = registry.lastResizeDrawn, last == key { return }
        registry.lastResizeDrawn = key
        registry.drawingFromResize = true
        // `FP-X`: this draw cannot wait for the GPU, a skipped one would leave the view's frame and the pixels apart.
        let host = nativeViewHost
        host?.setBypassesBackpressure(true)
        defer { registry.drawingFromResize = false; host?.setBypassesBackpressure(false) }
        drawFrameIfNeeded()
    }

    /// **Before `finishFrame`:** attaches the views made since the last frame, hidden until placed (stage 1: the platform's
    /// recorder; AppKit from stage 2).
    func attachNativeViews(scene: Scene, scale: Float) {
        guard let registry = surfaceRegistry.native else { return }
        registry.attachNewViews(host: nativeViewHost, scene: scene, scale: scale)
    }

    /// **Before a surface-only frame's `finishFrame`:** the last full frame's overlay split is sent again (`NV-D`): the frame
    /// draws the same scene, and drawing it unsplit would put a popover under the view.
    func resendNativeOverlay() {
        guard let registry = surfaceRegistry.native else { return }
        registry.resendOverlay(host: nativeViewHost)
    }

    /// **After a successful `finishFrame`:** sends the placements when they changed, then dismantles and detaches what the
    /// last build did not reach. On a platform that cannot host, a hosted element lays out, registers nothing and shows nothing
    /// (divergence 1138): its view is made and dismantled and never attached.
    func finishNativeViews() {
        guard let registry = surfaceRegistry.native else { return }
        registry.finishFrame(host: nativeViewHost)
    }

    /// The window closed: every hosted view is dismantled, the way SwiftUI's is when its hosting view is released (probe R0).
    func dismantleNativeViews() {
        guard let registry = surfaceRegistry.native else { return }
        registry.dismantleAll(host: nativeViewHost)
    }

    /// The attached hosted view whose element is `id`, by its token (`NV-H`).
    package func nativeViewToken(forElement id: GlobalElementID) -> NativeViewToken? {
        surfaceRegistry.native?.attachedEntry(forElement: id)?.token
    }

    // MARK: Focus (`NV-H`, record 493)

    /// The platform's report of a native focus change.
    ///
    /// - `entered`: the hosted view (or a descendant) is the first responder, so its element is the focused one. The composer or
    ///   a field that had focus loses it (`setTextInputArea(nil)` follows), the way a click on another SwiftUI field does.
    /// - `left` by a click or a direct selection: the element's focus is cleared; the click then focuses what it hit.
    /// - `left` by Tab or Shift-Tab (the page's last or first element passed it on): focus moves to the next or previous element
    ///   of the tab order, wrapping (`TI-J`).
    ///
    /// A report for an element that no longer holds focus (focus moved first, and the window resigned the view) changes nothing.
    func handleNativeFocus(_ event: NativeFocusEvent) {
        guard let registry = surfaceRegistry.native else { return }
        switch event {
        case .entered(let token):
            guard let entry = registry.entry(forToken: token) else { return }
            registry.clearHeldFocus(except: token)
            entry.holdsFocus = true
            registry.pendingDirection = nil
            focus(entry.key.element)
        case .left(let token, let direction):
            guard let entry = registry.entry(forToken: token) else { return }
            entry.holdsFocus = false
            guard focusedElement == entry.key.element else { return }
            switch direction {
            case .direct: focus(nil)
            case .forward: if !moveFocusInTabOrder(backward: false, from: entry.key.element) { focus(nil) }
            case .backward: if !moveFocusInTabOrder(backward: true, from: entry.key.element) { focus(nil) }
            }
        }
    }

    /// **After the frame** (`NV-H`): the platform's first responder follows `focusedElement`. A focused hosted element whose view
    /// does not hold the first responder is entered (`focusNativeView`, with the direction of the Tab that moved here); a view
    /// that holds it while the focus is elsewhere — a `@FocusState` write, a click on a MetalUI field, a modal presentation
    /// that seated focus, the drawn alert — is resigned. A request no view takes is skipped in the direction of travel, so
    /// Tab passes over a view that cannot take focus now. One optional check for a window with no hosted view.
    func reconcileNativeFocus() {
        guard let registry = surfaceRegistry.native else { return }
        let direction = registry.pendingDirection
        registry.pendingDirection = nil
        // Nothing to reconcile: no hosted view is focused or holds the first responder, and no alert is up. The common frame.
        if drawnAlert == nil, !registry.holdsFocus {
            guard let focused = focusedElement, registry.attachedEntry(forElement: focused) != nil else { return }
        }
        guard let host = nativeViewHost else { return }
        // The drawn alert is modal: keys go to it, so no hosted view keeps the keyboard (a sheet seats focus inside itself,
        // which resigns the view by the rule below).
        if drawnAlert != nil {
            if registry.holdsFocus { registry.clearHeldFocus(); host.resignNativeFocus() }
            if let focused = focusedElement, registry.attachedEntry(forElement: focused) != nil { focus(nil) }
            return
        }
        let travel = direction ?? .direct
        var attempts = lastFocusRegistry.tabOrder.count + 1
        while attempts > 0 {
            attempts -= 1
            guard let focused = focusedElement, let entry = registry.attachedEntry(forElement: focused) else {
                if registry.holdsFocus { registry.clearHeldFocus(); host.resignNativeFocus() }
                return
            }
            if entry.holdsFocus { return }
            if host.focusNativeView(token: entry.token, direction: travel) {
                registry.clearHeldFocus(except: entry.token)
                entry.holdsFocus = true
                return
            }
            // Nothing in the view took focus: skip it.
            switch travel {
            case .direct: focus(nil); return
            case .forward, .backward:
                guard moveFocusInTabOrder(backward: travel == .backward, from: focused) else { focus(nil); return }
                registry.pendingDirection = nil
            }
        }
        focus(nil)
    }

    /// A key equivalent offered while a hosted view is the first responder, **before the view sees it** (`NV-H`, probe R9: a
    /// SwiftUI `Button`'s shortcut ran and won over the first responder's own select-all and copy, and an ancestor's `onKeyPress`
    /// saw a plain key first and could keep it from the view). A ⌘ or ⌃ key goes to the Button shortcuts and the app's commands,
    /// a plain key to `onKeyPress` along the focus chain; the keymap, a field's editing keys and `onKey` are the window's own and
    /// are not offered. `true` claims the key: the hosted view never sees it.
    func dispatchNativeKeyEquivalent(_ key: KeyEvent) -> Bool {
        let event = InputEvent.keyDown(key)
        let handled: Bool
        if key.modifiers.contains(.command) || key.modifiers.contains(.control) {
            handled = dispatchShortcut(event) || dispatchCommandShortcut(event)
        } else {
            handled = dispatchKeyPress(event, along: keyChain)
        }
        if handled { setNeedsRedraw() }
        return handled
    }

    /// How many hosted views the window holds now — test observability (`NV-K`).
    package var nativeViewCount: Int { surfaceRegistry.native?.count ?? 0 }
    /// How many hosted views were made, and dismantled, over the window's life — test observability (`NV-K`).
    package var nativeViewsMade: Int { surfaceRegistry.native?.madeCount ?? 0 }
    package var nativeViewsDismantled: Int { surfaceRegistry.native?.dismantledCount ?? 0 }
    /// Frames that held a hosted element on a platform that cannot host (`NV-J`) — test observability.
    package var nativeViewNonHostingFrames: Int { surfaceRegistry.native?.nonHostingFrames ?? 0 }
    /// How many times the overlap scan ran over a scene (`NV-D`): 0 for a window that never hosted a view.
    package var nativeOverlapScans: Int { surfaceRegistry.native?.overlapScans ?? 0 }
}
