#if os(iOS)
import Testing
import Observation
import UIKit
import MetalUI
import MetalUICore
import MetalUIPlatform
@testable import MetalUIUIKit

// Stage 5 lane L4 (`UR-G`, `NV-D` on UIKit): the z-order split. MetalUI content painted over a hosted view draws into a second
// `CAMetalLayer`, the overlay, above the container. The AppKit twin is `AppKitNativeViewHostingTests`' NVA-11 and NVA-12.

@Observable @MainActor private final class OverModel {
    var over = false
}

/// A hosted view painted red, 200 x 100 at the top-left.
private struct RedView: PlatformViewRepresentable {
    func platformMakeCoordinator() -> Int { 0 }
    func platformMake(context: NativeViewContext<Int>) -> UIView {
        let view = ProbeView()
        view.backgroundColor = .red
        return view
    }
    func platformUpdate(_ view: UIView, context: NativeViewContext<Int>) {}
    func platformSizeThatFits(_ proposal: ProposedSize, view: UIView, context: NativeViewContext<Int>) -> SizeD? {
        SizeD(width: 200, height: 100)
    }
}

/// The red view with a 50 % blue sibling over it while `model.over`.
@MainActor private func overRig(_ model: OverModel) throws -> UIKitTestSupport.AppRig {
    try hostedRig {
        RedView()
        if model.over {
            Color(red: 0, green: 0, blue: 1).opacity(0.5).frame(width: Pixels(100), height: Pixels(60))
                .offset(x: Pixels(50), y: Pixels(20))
        }
    }
}

@Suite(.serialized) @MainActor struct UIKitNativeOverlayTests {
    /// **No overlay while nothing paints over the view** (spec §9): a hosted view, a sibling beside it that does not overlap, frames
    /// drawn: no overlay view, no surface on the renderer, no split frame. A window with no hosted view never scans. Mutation: the
    /// overlay made when the container is (in `makeHostedViewsContainer`) reddens the first arm.
    @Test func noOverlayIsMadeWhileNothingPaintsOverTheView() throws {
        let rig = try hostedRig {
            RedView()
            Color(red: 0, green: 0, blue: 1).frame(width: Pixels(40), height: Pixels(40)).offset(x: Pixels(250), y: Pixels(300))
        }
        redraw(rig, 4)
        let state = rig.uikit.nativeViews
        #expect(state.container != nil)
        #expect(state.overlayView == nil && state.overlaySurface == nil && rig.uikit.windowRenderer.overlaySurface == nil)
        #expect(rig.uikit.windowRenderer.splitFrames == 0)
        #expect(rig.uikit.hostView.subviews.count == 1, "the container alone: \(rig.uikit.hostView.subviews)")
        #expect(rig.window.nativeOverlapScans > 0)
    }

    /// **A popover over the view makes the overlay above the container and below the text input view** (spec §6.1, §9), by subview and
    /// by layer order. Mutation: `addSubview` for the overlay (on top of the text input view) reddens the text arm; inserting it below
    /// the container reddens the container arm.
    @Test func aPopoverOverTheViewMakesTheOverlayAboveTheContainerAndBelowTheTextView() throws {
        var open = false
        let rig = try hostedRig {
            RedView()
            Color(red: 0, green: 0.4, blue: 0).frame(width: Pixels(20), height: Pixels(20)).offset(x: Pixels(300), y: Pixels(400))
                .popover(isPresented: Binding(get: { open }, set: { open = $0 })) {
                    Color(red: 0, green: 0, blue: 1).frame(width: Pixels(120), height: Pixels(80))
                }
        }
        let client = UIKitFakeTextClient("a")
        rig.uikit.setTextInputClient(client)
        let textView = try #require(rig.uikit.textInputView)
        let host = rig.uikit.hostView
        redraw(rig, 2)
        #expect(rig.uikit.nativeViews.overlayView == nil)
        open = true
        redraw(rig, 2)
        let overlay = try #require(rig.uikit.nativeViews.overlayView)
        let container = try #require(rig.uikit.nativeViews.container)
        let order = host.subviews
        let containerIndex = try #require(order.firstIndex { $0 === container })
        let overlayIndex = try #require(order.firstIndex { $0 === overlay })
        let textIndex = try #require(order.firstIndex { $0 === textView })
        #expect(containerIndex < overlayIndex && overlayIndex < textIndex, "container \(containerIndex), overlay \(overlayIndex), text \(textIndex)")
        let layers = host.layer.sublayers ?? []
        let surfaceIndex = try #require(layers.firstIndex { $0 === rig.uikit.surface.layer })
        let layerIndexes = [container.layer, overlay.layer, textView.layer].compactMap { target in layers.firstIndex { $0 === target } }
        #expect(layerIndexes.count == 3 && surfaceIndex < layerIndexes[0] && layerIndexes[0] < layerIndexes[1] && layerIndexes[1] < layerIndexes[2],
                "sublayers: surface \(surfaceIndex), then \(layerIndexes)")
        _ = client
    }

    /// **A split frame draws two drawables and shows the overlay** (`NV-D`): the overlay's `CAMetalLayer` is a sublayer of its layer, the
    /// size of the host's drawable, transparent and premultiplied; the first split frame is synced and presents both inside the
    /// transaction, a steady one presents async; the renderer counts the split frames. Mutation: `prepareNativeOverlay` returning `nil`
    /// reddens it (no overlay, no split frame).
    @Test func aSplitFrameDrawsTwoDrawablesAndShowsTheOverlay() throws {
        let model = OverModel()
        let rig = try overRig(model)
        let before = rig.uikit.surface.transactionPresents
        model.over = true
        redraw(rig, 1)
        let overlay = try #require(rig.uikit.nativeViews.overlayView, "the first split frame makes the overlay")
        let surface = try #require(rig.uikit.nativeViews.overlaySurface)
        #expect(rig.uikit.windowRenderer.overlaySurface === surface)
        #expect(!overlay.isHidden && rig.uikit.windowRenderer.splitFrames == 1)
        #expect(overlay.layer.sublayers?.count == 1 && overlay.layer.sublayers?.first === surface.layer)
        #expect(!surface.layer.isOpaque && surface.layer.pixelFormat == rig.uikit.surface.layer.pixelFormat)
        #expect(surface.layer.drawableSize == rig.uikit.surface.layer.drawableSize, "\(surface.layer.drawableSize)")
        #expect(surface.layer.frame == rig.uikit.hostView.bounds && overlay.frame == rig.uikit.hostView.bounds)
        #expect(surface.layer.contentsScale == 3)
        #expect(surface.transactionPresents == 1 && rig.uikit.surface.transactionPresents == before + 1,
                "both drawables presented in the transaction once")
        redraw(rig, 2)
        #expect(rig.uikit.windowRenderer.splitFrames == 3 && !overlay.isHidden)
        #expect(!surface.layer.presentsWithTransaction && !rig.uikit.surface.layer.presentsWithTransaction, "a steady split presents async")
    }

    /// **Closing the content hides the overlay in the same frame, and a second with no split releases it** (`BB-U`'s watcher). The
    /// next split makes it again. Mutations: the hide left out of `applyNativeOverlayVisibility` reddens the hidden arm; the release
    /// callback removed reddens the release arm.
    @Test func closingThePopoverHidesTheOverlayInTheSameFrameAndTheOverlayIsReleasedAfterASecond() async throws {
        let model = OverModel()
        let rig = try overRig(model)
        rig.uikit.windowRenderer.idleReleaseDelay = .milliseconds(300)
        model.over = true
        redraw(rig, 2)
        let overlay = try #require(rig.uikit.nativeViews.overlayView)
        #expect(!overlay.isHidden)
        model.over = false
        redraw(rig, 1)
        #expect(overlay.isHidden && rig.uikit.nativeViews.overlayView === overlay, "hidden in the frame that does not split, not yet released")
        #expect(rig.uikit.surface.layer.presentsWithTransaction, "the frame that unsplits is synced")
        redraw(rig, 2)
        #expect(overlay.isHidden)
        try await Task.sleep(for: .milliseconds(900))
        let state = rig.uikit.nativeViews
        #expect(state.overlayView == nil && state.overlaySurface == nil && rig.uikit.windowRenderer.overlaySurface == nil,
                "released after the idle delay")
        #expect(overlay.superview == nil && rig.uikit.hostView.subviews.count == 1)
        model.over = true
        redraw(rig, 2)
        #expect(state.overlayView != nil && state.overlayView?.isHidden == false)
        #expect(state.overlayView?.superview === rig.uikit.hostView)
    }

    /// **The overlay's drawable follows the window** (`UIKitTestSupport.resize`): after a rotation-sized change its view, its layer and its
    /// drawable are the host's. Mutation: the overlay's resize left out of `syncSurfaceGeometry`, or the layer frame left out of
    /// `layoutSubviews`, reddens it.
    @Test func theOverlayResizesWithTheWindow() throws {
        let model = OverModel()
        let rig = try overRig(model)
        model.over = true
        redraw(rig, 2)
        let overlay = try #require(rig.uikit.nativeViews.overlayView)
        let surface = try #require(rig.uikit.nativeViews.overlaySurface)
        UIKitTestSupport.resize(rig.uikit, to: CGSize(width: 844, height: 390))
        redraw(rig, 2)
        #expect(surface.layer.drawableSize == CGSize(width: 2532, height: 1170), "\(surface.layer.drawableSize)")
        #expect(surface.layer.drawableSize == rig.uikit.surface.layer.drawableSize)
        #expect(overlay.frame == rig.uikit.hostView.bounds && surface.layer.frame == rig.uikit.hostView.bounds,
                "overlay \(overlay.frame), layer \(surface.layer.frame), host \(rig.uikit.hostView.bounds)")
    }

    /// **The overlay takes no touch and is no accessibility element** (spec §9): `hitTest` answers `nil` everywhere, the host view's own
    /// hit test never names it, it is not an element and hides its (empty) children. Mutation: `hitTest` answering `super` reddens it.
    @Test func theOverlayTakesNoTouchAndIsNoAccessibilityElement() throws {
        let model = OverModel()
        let rig = try overRig(model)
        model.over = true
        redraw(rig, 2)
        let overlay = try #require(rig.uikit.nativeViews.overlayView)
        for point in [CGPoint(x: 60, y: 30), CGPoint(x: 300, y: 600), CGPoint(x: 1, y: 1)] {
            #expect(overlay.hitTest(point, with: nil) == nil)
            let hit = rig.uikit.hostView.hitTest(point, with: nil)
            #expect(hit !== overlay && !(hit?.isDescendant(of: overlay) ?? false), "\(point) reached \(String(describing: hit))")
        }
        #expect(!overlay.isUserInteractionEnabled)
        #expect(!overlay.isAccessibilityElement && overlay.accessibilityElementsHidden)
    }

    /// **A window whose view has nothing over it costs what it did** (cost): hosted frames make no overlay view or surface and no frame
    /// is split, and the hosted-frame pin of `NativeViewCostTests` holds. Mutation: the overlay made with the container reddens the
    /// subview count here.
    @Test func aHostedViewWithNothingOverItDrawsOneDrawableAFrame() throws {
        let rig = try hostedRig { RedView() }
        redraw(rig, 6)
        #expect(rig.uikit.nativeViews.overlayView == nil && rig.uikit.nativeViews.overlaySurface == nil)
        #expect(rig.uikit.windowRenderer.splitFrames == 0 && rig.uikit.hostView.layer.sublayers?.count == 2)
    }
}
#endif
