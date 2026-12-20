import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUIScene

// What a test reads of a window's hosted native views (`NV-K`, record 488). `package`: the harness's own tests and the
// framework's, not API an app's tests use.
extension TestWindow {
    /// The last placement list the window sent its platform: every attached view in paint order (z order), a view built and
    /// not painted last with `isVisible == false`. Empty before one was sent.
    package var nativeViewPlacements: [NativeViewPlacement] { platformWindow.nativeViewPlacementLists.last ?? [] }
    /// How many placement lists the window sent: one only when the list changed.
    package var nativeViewPlacementSends: Int { platformWindow.nativeViewPlacementLists.count }
    /// Every attach, detach and placement call the platform received, in order.
    package var nativeViewEvents: [NativeViewEvent] { platformWindow.nativeViewEvents }
    /// The `synced` flag the window gave the platform for each frame that held hosted views (`NV-E`).
    package var nativeFrameSyncFlags: [Bool] { platformWindow.nativeFrameSyncFlags }
    /// The last presented frame's overlay split (`NV-D`): the cut and the base and overlay runs, or `nil` when it was one drawable.
    package var lastNativeSplit: HeadlessWindowRenderer.Split? { platformWindow.headlessRenderer.lastSplit }
    /// The drawables the last presented frame took: 1, or 2 when split.
    package var lastFrameDrawables: Int { platformWindow.headlessRenderer.lastDrawables }
    package var splitFrames: Int { platformWindow.headlessRenderer.splitFrames }
    /// The cut of every `prepareNativeFrame` call, and each show or hide of the overlay layer the window asked for.
    package var nativeOverlayCuts: [SceneCut?] { platformWindow.nativeOverlayCuts }
    package var nativeOverlayVisibility: [Bool] { platformWindow.nativeOverlayVisibility }
    /// The next split frame finds no overlay drawable and is not presented.
    package func failNextOverlayDrawable() { platformWindow.headlessRenderer.failsNextOverlayDrawable = true }
    /// Which hosted view `point` (window points) belongs to by MetalUI's hitbox order, or `nil` (`NV-G`).
    package func nativeViewToken(at point: Point<Pixels>) -> NativeViewToken? { platformWindow.nativeHitTest?(point) }
    /// A hosted view told the window its intrinsic size changed (`NV-C`): what the platform's callback does.
    package func simulateNativeIntrinsicSizeChange() { platformWindow.onNativeIntrinsicSizeChange?() }
    /// The views attached to the platform now, by token.
    package var attachedNativeViews: [NativeViewToken: AnyObject] { platformWindow.attachedNativeViews }
    /// How many hosted views the window holds, and how many it made and dismantled over its life.
    package var nativeViewCount: Int { window.nativeViewCount }
    package var nativeViewsMade: Int { window.nativeViewsMade }
    package var nativeViewsDismantled: Int { window.nativeViewsDismantled }
    /// Frames that held a hosted element on a window that cannot host (`NV-J`).
    package var nativeViewNonHostingFrames: Int { window.nativeViewNonHostingFrames }

    // MARK: Focus (`NV-H`, record 493)

    /// What a platform reports when the first responder moves into a hosted view, or out of it with a key-loop direction.
    package func simulateNativeFocus(_ event: NativeFocusEvent) {
        platformWindow.onNativeFocus?(event)
        window.drawFrameIfNeeded()
    }
    /// A key equivalent a platform offers while a hosted view is first responder; `true` when the window claimed it.
    package func simulateNativeKeyEquivalent(_ key: KeyEvent) -> Bool { platformWindow.onNativeKeyEquivalent?(key) ?? false }
    /// Every `focusNativeView` call the platform received, and the `resignNativeFocus` count.
    package var nativeFocusRequests: [(token: NativeViewToken, direction: NativeFocusDirection)] { platformWindow.nativeFocusRequests }
    package var nativeFocusResigns: Int { platformWindow.nativeFocusResigns }
    /// Whether the recorder answers a `focusNativeView` with a view that took focus.
    package var nativeFocusAccepts: Bool {
        get { platformWindow.nativeFocusAccepts }
        set { platformWindow.nativeFocusAccepts = newValue }
    }
    /// The hosted view whose element is `id`'s, by its token.
    package func nativeViewToken(forElement id: GlobalElementID) -> NativeViewToken? { window.nativeViewToken(forElement: id) }
}

// MARK: Touches on hosted views (`UR-F`, iOS stage 5)

extension TestWindow {
    /// A touch a hosted view was given, as a UIKit host reports it: the window's verdict. Stamped with the harness clock; no frame is
    /// drawn, as the host's own recognizers draw none.
    package func nativeTouch(_ phase: TouchPhase, at point: Point<Pixels>, id: Int = 0) -> NativeTouchVerdict {
        platformWindow.onNativeTouch?(TouchEvent(id: id, phase: phase, position: point, timestamp: now)) ?? .release
    }
    /// Whether a MetalUI scroller encloses the hosted view `token` names.
    package func nativeViewIsInsideScroller(_ token: NativeViewToken) -> Bool {
        platformWindow.isNativeViewInsideScroller?(token) ?? false
    }
}
