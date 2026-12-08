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
        // A view that invalidates its size while the frame is being built is measured by that build anyway.
        host.onNativeIntrinsicSizeChange = { [weak self] in
            guard let self, !self.isDrawingFrame else { return }
            self.setNeedsRedraw()
        }
    }

    /// Which hosted view `point` (window points) belongs to: the one whose element owns the topmost opaque hitbox there, so a
    /// popover, a scrim or a sibling painted over the view outranks it and the view keeps what nothing outranks it for
    /// (`NV-G`, `MN-Z`).
    func nativeViewToken(at point: Point<Pixels>) -> NativeViewToken? {
        guard let registry = surfaceRegistry.native, let owner = topmostHitboxOwner(at: point) else { return nil }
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
        defer { registry.drawingFromResize = false }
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
