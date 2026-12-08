import MetalUICore
import MetalUIPlatform

// A window's hosted native views, driven from `drawFrameIfNeeded` (`NV-B`, `NV-J`, record 488; design §2). Everything here is
// behind `surfaceRegistry.native`: a window that never hosted a view pays one optional check per frame and nothing else.

extension Window {
    /// The platform window as a host of native views, or `nil` when it cannot host any (SDL; `NV-J`).
    private var nativeViewHost: (any NativeViewHosting)? {
        guard let host = platformWindow as? any NativeViewHosting, host.hostsNativeViews else { return nil }
        return host
    }

    /// **Before `finishFrame`:** attaches the views made since the last frame, hidden until placed (stage 1: the platform's
    /// recorder; AppKit from stage 2).
    func attachNativeViews() {
        guard let registry = surfaceRegistry.native else { return }
        registry.attachNewViews(host: nativeViewHost)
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
}
