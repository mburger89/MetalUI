import MetalUICore
import MetalUIScene

// The seam between `Window` and a platform that can host native views (`NV-J`, record 488; design
// `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md` §5): `package`, portable, with `AnyObject` views, so
// the registry, the lifecycle and the placement can be built and tested with no AppKit. `AppKitWindow` conforms from
// stage 2 on (record 488 stage 1 ships the recorder, `HeadlessPlatformWindow`, only); SDL's window does not, and `Window`
// answers a hosted element there by laying it out and showing nothing.

/// One hosted view as the window and its platform name it: minted per window, never reused (`NV-B`).
package struct NativeViewToken: Hashable, Sendable {
    package let rawValue: UInt64
    package init(rawValue: UInt64) { self.rawValue = rawValue }
}

/// Where one hosted view goes this frame, in window points with a top-left origin, after the scroll translation and every
/// flattening effect (`NV-F`).
package struct NativeViewPlacement: Equatable {
    package var token: NativeViewToken
    /// The laid-out rect.
    package var frame: Bounds<Pixels>
    /// The clip in force where the view paints, already the intersection of every ancestor clip and scroll viewport.
    package var clip: Bounds<Pixels>
    package var clipRadii: Corners<Pixels>
    package var opacity: Float
    /// `false` for a view built and not painted (`.hidden()`), or painted but culled (clipped out, scrolled out, zero
    /// size, opacity 0): the view is kept and not shown (`NV-B`).
    package var isVisible: Bool

    package init(token: NativeViewToken, frame: Bounds<Pixels>, clip: Bounds<Pixels>, clipRadii: Corners<Pixels>,
                 opacity: Float, isVisible: Bool) {
        self.token = token
        self.frame = frame
        self.clip = clip
        self.clipRadii = clipRadii
        self.opacity = opacity
        self.isVisible = isVisible
    }
}

/// How a focus move reached or left a hosted view (stage 4).
package enum NativeFocusDirection: Sendable { case direct, forward, backward }

/// A native focus change a platform reports (stage 4).
package enum NativeFocusEvent: Sendable { case entered(NativeViewToken), left(NativeViewToken, NativeFocusDirection) }

/// A platform window that can host native views. **Stage 2 uses attach, detach, `prepareNativeFrame`'s `synced` flag,
/// `applyNativePlacements`, `nativeHitTest` and `onNativeIntrinsicSizeChange`, stage 3 the overlay cut and
/// `applyNativeOverlay`**; focus is stage 4 (records 490, 492).
@MainActor
package protocol NativeViewHosting: AnyObject {
    /// Whether this window can show native views at all. A window that conforms and answers `false` is treated as one that
    /// does not conform (`NV-J`): a test's way to be SDL.
    var hostsNativeViews: Bool { get }
    /// Puts `view` into the window, hidden until placed.
    func attachNativeView(_ view: AnyObject, token: NativeViewToken)
    /// Takes the view out of the window.
    func detachNativeView(token: NativeViewToken)
    /// Before `finishFrame`: the overlay cut (`NV-D`: where in the scene's draw order the content that must draw above the
    /// hosted views begins) or `nil` when nothing does, and whether this frame presents with the Core Animation transaction
    /// (`NV-E`). A non-nil cut makes the renderer draw the frame into two layers and fail the frame when the second has no
    /// drawable; it never draws it unsplit.
    func prepareNativeFrame(overlay: SceneCut?, synced: Bool)
    /// After a successful `finishFrame`, in the same turn, **only when it changed** (`NV-D`): the overlay layer is now shown
    /// (the frame was split) or hidden (it was not). Runs in the transaction the frame's pixels land in.
    func applyNativeOverlay(visible: Bool)
    /// After a successful `finishFrame`, in the same turn: every attached view, in paint order (= z order), unpainted ones
    /// last with `isVisible == false`. Sent only when it changed.
    func applyNativePlacements(_ placements: [NativeViewPlacement])
    /// Which hosted view, if any, the point (window points) belongs to (stage 2).
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)? { get set }
    /// The platform's report of a native focus change (stage 4).
    var onNativeFocus: (@MainActor (NativeFocusEvent) -> Void)? { get set }
    func focusNativeView(token: NativeViewToken, direction: NativeFocusDirection)
    func resignNativeFocus()
    /// Installed by `Window`: the platform calls it when a hosted view says its intrinsic content size changed
    /// (`invalidateIntrinsicContentSize`), so the window builds again and measures it (`NV-C`, stage 2).
    var onNativeIntrinsicSizeChange: (@MainActor () -> Void)? { get set }
}

extension NativeViewHosting {
    package var hostsNativeViews: Bool { true }
}
