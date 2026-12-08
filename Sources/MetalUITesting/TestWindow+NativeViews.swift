import MetalUI
import MetalUICore
import MetalUIPlatform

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
}
