#if os(iOS)
import Testing
import Observation
import UIKit
import MetalUI
import MetalUICore
import MetalUILayout
import MetalUIPlatform
@testable import MetalUIUIKit

// Stage 5 lane L2 (`UR-D`, `UR-E`): the UIKit host of native views over a real `UIKitWindow` and a real MetalUI `Window` drawing Metal
// frames, through the `package` `PlatformViewRepresentable` (the public `UIViewRepresentable` is lane L1's). The AppKit twin is
// `AppKitNativeViewHostingTests`.

/// A hosted view that says when it is made, dismantled and what its window was then.
@MainActor final class ProbeView: UIView {
    var onDismantle: ((ProbeView) -> Void)?
    var intrinsic = CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    override var intrinsicContentSize: CGSize { intrinsic }
}

@Observable @MainActor final class HostModel {
    var show = true
    var x: Float = 0
    var hidden = false
}

struct ProbeRep: PlatformViewRepresentable {
    var make: @MainActor () -> UIView = { ProbeView() }
    var fits: SizeD?
    func platformMakeCoordinator() -> Int { 0 }
    func platformMake(context: NativeViewContext<Int>) -> UIView { make() }
    func platformUpdate(_ view: UIView, context: NativeViewContext<Int>) {}
    static func platformDismantle(_ view: UIView, coordinator: Int) {
        if let probe = view as? ProbeView { probe.onDismantle?(probe) }
    }
    func platformSizeThatFits(_ proposal: ProposedSize, view: UIView, context: NativeViewContext<Int>) -> SizeD? { fits }
    func platformIntrinsics(of view: UIView) -> NativeViewIntrinsics {
        guard let view = view as? ProbeView else { return .none }
        func metric(_ value: CGFloat) -> Double? { value == UIView.noIntrinsicMetric ? nil : Double(value) }
        return NativeViewIntrinsics(width: metric(view.intrinsic.width), height: metric(view.intrinsic.height),
                                    huggingHorizontal: 1000, huggingVertical: 1000)
    }
}

let hostPhone = CGSize(width: 390, height: 844)

/// A window over `content` pinned to the top-left of a phone-sized frame, drawn until quiet.
@MainActor func hostedRig(scale: CGFloat = 3, points: CGSize = hostPhone, applicationExists: Bool = true,
                          @ElementBuilder _ content: @escaping @MainActor () -> some ElementGroup) throws -> UIKitTestSupport.AppRig {
    let rig = try UIKitTestSupport.app(points: points, scale: scale, applicationExists: applicationExists) {
        ZStack {
            ZStack(alignment: .topLeading) { content() }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).ignoresSafeArea()
        }
    }
    redraw(rig, 3)
    return rig
}

@MainActor func redraw(_ rig: UIKitTestSupport.AppRig, _ times: Int = 1) {
    for _ in 0..<times {
        rig.window.setNeedsRedraw()
        rig.window.drawFrameIfNeeded()
    }
}

@MainActor func clips(_ rig: UIKitTestSupport.AppRig) -> [UIKitHostedViewClip] {
    (rig.uikit.nativeViews.container?.subviews ?? []).compactMap { $0 as? UIKitHostedViewClip }
}

/// A view like `UISwitch`: it answers 49 wide and draws 51, a 1-point alignment inset each side.
@MainActor final class InsetProbeView: UIView {
    override var intrinsicContentSize: CGSize { CGSize(width: 49, height: 31) }
    override var alignmentRectInsets: UIEdgeInsets { UIEdgeInsets(top: 0, left: 1, bottom: 0, right: 1) }
}

@Suite(.serialized) @MainActor struct UIKitNativeViewHostingTests {
    /// **A view's alignment insets are outside its laid-out frame** (the demo's `UISwitch` was cut 1 point each side). The layout
    /// answers the intrinsic 49 x 31 (the alignment rect); the host gives the view the frame that rect grows to, 51 wide, and the
    /// clip is that frame, so nothing of the view is cropped.
    /// Mutation: `apply` sets the view's frame to the layout rect (49 wide, clip 49).
    @Test func aViewsAlignmentInsetsAreOutsideItsLaidOutFrame() throws {
        let rig = try hostedRig {
            HStack(spacing: Pixels(0)) {
                Text("lead")
                ProbeRep(make: { InsetProbeView() }, fits: SizeD(width: 49, height: 31)).onGeometryChange(for: Float.self, of: { $0.size.width.value }) { _ in }
            }.padding(Pixels(16))
        }
        let clip = try #require(clips(rig).first)
        #expect(clip.hosted.bounds.width == 51, "the view draws 51 wide: \(clip.hosted.frame)")
        #expect(clip.frame.width == 51, "the clip is not narrower than the view: \(clip.frame)")
        #expect(clip.hosted.alignmentRect(forFrame: clip.hosted.frame).width == 49, "the alignment rect is the layout's: \(clip.hosted.frame)")
    }

    /// **No hosted view is made before the application exists** (`UR-F`). `App.openWindow` draws its first frame inside `main`, before
    /// `UIApplicationMain`; every recognizer made in it (the container's, a hosted scroll view's pan) never joins a gesture environment
    /// and the first touch on it throws. The surface declines every frame until the process has a `UIApplication`, so the window stays
    /// dirty and builds nothing. With the application standing in as absent: no frame, no view made, no container; then the application
    /// exists, one frame makes the view, once, with its recognizers in a window.
    /// Mutation: `UIKitLayerSurface.nextFrame` not asking `applicationExists` reddens the first arms (the view is made at open).
    @Test func noHostedViewIsMadeBeforeTheApplicationExists() throws {
        var made = 0
        let rig = try hostedRig(applicationExists: false) { ProbeRep(make: { made += 1; return ProbeView() }, fits: SizeD(width: 100, height: 50)) }
        #expect(made == 0, "nothing is built while no application exists")
        #expect(rig.uikit.nativeViews.container == nil && rig.window.framesDrawn == 0)
        #expect(rig.window.needsRedraw, "the declined frame leaves the window dirty for the display link")
        rig.uikit.surface.applicationExistsOverride = true   // the run loop is running
        redraw(rig)
        #expect(made == 1 && clips(rig).count == 1, "the first frame after launch makes the view")
        let hosted = try #require(clips(rig).first).hosted
        #expect(hosted.window != nil)
    }

    /// **The container is made by the first hosted view, above the Metal layer, below the text input view** (spec §6.1). Before the
    /// view: no container. The text input view exists first, then a view is hosted: the container sits under it.
    /// Mutation: `addSubview` after the text input view (the container above it) reddens the order arm.
    @Test func theContainerIsMadeByTheFirstHostedViewAboveTheMetalLayer() throws {
        let model = HostModel()
        model.show = false
        let rig = try hostedRig { if model.show { ProbeRep(fits: SizeD(width: 100, height: 50)) } }
        let host = rig.uikit.hostView
        #expect(rig.uikit.nativeViews.container == nil)
        #expect(host.subviews.isEmpty)
        let client = UIKitFakeTextClient("a")
        rig.uikit.setTextInputClient(client)
        let textView = try #require(rig.uikit.textInputView)
        model.show = true
        redraw(rig)
        let container = try #require(rig.uikit.nativeViews.container)
        #expect(host.subviews.filter { $0 is UIKitHostedViewsContainer }.count == 1)
        let layers = host.layer.sublayers ?? []
        let surfaceIndex = try #require(layers.firstIndex { $0 === rig.uikit.surface.layer })
        let containerIndex = try #require(layers.firstIndex { $0 === container.layer })
        let textIndex = try #require(layers.firstIndex { $0 === textView.layer })
        #expect(surfaceIndex < containerIndex, "the Metal layer is below the container")
        #expect(containerIndex < textIndex, "the container is below the text input view")
        #expect(container.isAccessibilityElement == false && container.accessibilityElements?.isEmpty == true)
        _ = client
    }

    /// **A rounded clip is the wrapper's corner radius, the opacity is on the wrapper** (spec Q2): frame (10, 20, 200, 100),
    /// `clipsToBounds`, radius 12, alpha 0.5 on the wrapper, the view's alpha 1 and its own `clipsToBounds` untouched.
    /// Mutation: the alpha set on the hosted view reddens it.
    @Test func aRoundedClipIsTheWrappersCornerRadiusAndTheOpacityIsOnTheWrapper() throws {
        let rig = try hostedRig {
            ProbeRep(fits: SizeD(width: 200, height: 100)).clipShape(RoundedRectangle(cornerRadius: Pixels(12)))
                .opacity(0.5).offset(x: Pixels(10), y: Pixels(20))
        }
        let clip = try #require(clips(rig).first)
        #expect(clip.frame == CGRect(x: 10, y: 20, width: 200, height: 100))
        #expect(clip.clipsToBounds && clip.layer.cornerRadius == 12 && clip.layer.mask == nil)
        #expect(clip.layer.cornerCurve == .circular)
        #expect(clip.alpha == 0.5)
        #expect(clip.hosted.alpha == 1 && clip.hosted.frame == CGRect(x: 0, y: 0, width: 200, height: 100))
        #expect(clip.hosted.clipsToBounds == false)
        #expect(clip.superview === rig.uikit.nativeViews.container && clip.hosted.superview === clip)
    }

    /// **Unequal radii are a shape mask built once.** Four redraws and a move of the view's neighbours rebuild nothing; a change
    /// of radii does. Mutation: rebuilding the mask on every apply reddens the build count.
    @Test func unequalRadiiAreAShapeMaskBuiltOnce() throws {
        let model = HostModel()
        let rig = try hostedRig {
            ProbeRep(fits: SizeD(width: 200, height: 100))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: Pixels(20), bottomLeadingRadius: Pixels(0),
                                                  bottomTrailingRadius: Pixels(8), topTrailingRadius: Pixels(0)))
                .offset(x: Pixels(model.x), y: Pixels(0))
        }
        let clip = try #require(clips(rig).first)
        #expect(clip.layer.mask is CAShapeLayer && clip.layer.cornerRadius == 0)
        #expect(clip.maskBuilds == 1)
        redraw(rig, 4)
        #expect(clip.maskBuilds == 1, "still frames build no mask")
        model.x = 30
        redraw(rig)
        #expect(clip.frame.minX == 30 && clip.maskBuilds == 1, "a move keeps the mask (same size)")
    }

    /// **Hidden and culled views are hidden wrappers** (spec Q5): `.hidden()` is never shown; `.opacity(0)` is in the window, not shown.
    @Test func hiddenAndCulledViewsAreHiddenWrappers() throws {
        let rig = try hostedRig {
            Box { ProbeRep(fits: SizeD(width: 100, height: 50)) }.hidden()
            ProbeRep(fits: SizeD(width: 100, height: 50)).opacity(0).offset(x: Pixels(0), y: Pixels(60))
            ProbeRep(fits: SizeD(width: 100, height: 50)).offset(x: Pixels(0), y: Pixels(120))
        }
        let all = clips(rig)
        #expect(all.count == 3)
        #expect(all.filter { $0.isHidden }.count == 2 && all.filter { !$0.isHidden }.count == 1)
        for clip in all where clip.isHidden { #expect(clip.hosted.alpha == 1, "the view's own alpha is never touched") }
    }

    /// **Frames snap to the device pixel grid** at scale 3: a view at x = 10.2 sits at 10.333…
    @Test func framesSnapToTheDevicePixelGrid() throws {
        let rig = try hostedRig(scale: 3) {
            ProbeRep(fits: SizeD(width: 100, height: 50)).offset(x: Pixels(10.2), y: Pixels(5.1))
        }
        let clip = try #require(clips(rig).first)
        func onGrid(_ value: CGFloat) -> Bool { abs(value * 3 - (value * 3).rounded()) < 1e-6 }
        #expect(onGrid(clip.frame.minX) && onGrid(clip.frame.minY) && onGrid(clip.frame.maxX) && onGrid(clip.frame.maxY))
        #expect(abs(clip.frame.minX - 31.0 / 3) < 1e-6)
    }

    /// **UIKit's hit test gives the view what MetalUI does not outrank** (spec §8.1): the centre answers the view; under a MetalUI
    /// `Button` sibling it answers the host view; with `allowsHitTesting(false)` on the sibling, the view again.
    /// Mutation: the container returning the wrapper's hit without asking `nativeHitTest` reddens the second arm.
    @Test func theHitTestGivesTheViewWhatMetalUIDoesNotOutrank() throws {
        let model = HostModel()
        let rig = try hostedRig {
            ProbeRep(fits: SizeD(width: 200, height: 100))
            if model.show { Button("over") {}.frame(width: Pixels(200), height: Pixels(100)).allowsHitTesting(!model.hidden) }
        }
        let host = rig.uikit.hostView
        let centre = CGPoint(x: 100, y: 50)
        let clip = try #require(clips(rig).first)
        // The button is later in the ZStack, so above: its hitbox outranks the view.
        #expect(host.hitTest(centre, with: nil) === host, "a MetalUI button over the view takes the touch: \(String(describing: host.hitTest(centre, with: nil)))")
        model.hidden = true
        redraw(rig)
        #expect(host.hitTest(centre, with: nil) === clip.hosted, "allowsHitTesting(false) leaves the view its touches")
        #expect(host.hitTest(CGPoint(x: 300, y: 300), with: nil) === host, "outside the view the host view answers")
    }

    /// **A frame is presented with the transaction only when it moved a hosted view** (`NV-E`): after a moving frame the layer's
    /// `presentsWithTransaction` is on, after a still one it is off. Mutation: `synced` always true reddens the still arm.
    @Test func aFrameIsPresentedWithTheTransactionOnlyWhenItMovedAHostedView() throws {
        let model = HostModel()
        let rig = try hostedRig { ProbeRep(fits: SizeD(width: 100, height: 50)).offset(x: Pixels(model.x), y: Pixels(0)) }
        let layer = rig.uikit.surface.layer
        redraw(rig)
        #expect(layer.presentsWithTransaction == false, "a still frame")
        let before = rig.uikit.surface.transactionPresents
        model.x = 40
        redraw(rig)
        #expect(layer.presentsWithTransaction == true, "a frame that moved the view")
        #expect(rig.uikit.surface.transactionPresents == before + 1)
        redraw(rig)
        #expect(layer.presentsWithTransaction == false, "the next still frame clears it")
        #expect(rig.uikit.surface.transactionPresents == before + 1)
    }

    /// **A resize draws the hosted frame before it returns** (`UIKitTestSupport.resize`): a view that fills the width has the new
    /// width when `layoutIfNeeded` comes back, with no further tick.
    @Test func aResizeDrawsTheHostedFrameBeforeReturning() throws {
        let rig = try hostedRig { ProbeRep(fits: nil).frame(maxWidth: .infinity).frame(height: Pixels(100)) }
        let clip = try #require(clips(rig).first)
        #expect(clip.frame.width == 390)
        UIKitTestSupport.resize(rig.uikit, to: CGSize(width: 300, height: 600))
        #expect(clip.frame.width == 300, "the layout of the new size, drawn inside the resize")
        UIKitTestSupport.resize(rig.uikit, to: CGSize(width: 420, height: 700))
        #expect(clip.frame.width == 420)
    }

    /// **Invalidating the intrinsic size measures again** (`NV-C`, spec §6.3): a view that changes its intrinsic size without telling
    /// anyone keeps its frame (the window is idle); one that invalidates is measured at its next frame.
    @Test func invalidatingTheIntrinsicSizeMeasuresItAgain() throws {
        let view = ProbeView()
        view.intrinsic = CGSize(width: 100, height: 50)
        let rig = try hostedRig { ProbeRep(make: { view }) }
        let clip = try #require(clips(rig).first)
        #expect(clip.frame.size == CGSize(width: 100, height: 50))
        view.intrinsic = CGSize(width: 160, height: 80)
        rig.window.drawFrameIfNeeded()
        #expect(clip.frame.size == CGSize(width: 100, height: 50), "nothing told the window")
        view.invalidateIntrinsicContentSize()
        rig.window.drawFrameIfNeeded()
        #expect(clip.frame.size == CGSize(width: 160, height: 80))
    }

    /// **A plain `UIView` reports nothing on its own** (spec §6.3, Step 5): with the observer removed, `invalidateIntrinsicContentSize` on
    /// a view with `translatesAutoresizingMaskIntoConstraints == true` lays out neither its wrapper, the container nor the host view,
    /// and no handler runs, so the method wrap is the only signal.
    @Test func aPlainUIViewReportsNoIntrinsicInvalidationOnItsOwn() throws {
        let view = ProbeView()
        view.intrinsic = CGSize(width: 100, height: 50)
        let rig = try hostedRig { ProbeRep(make: { view }) }
        let clip = try #require(clips(rig).first)
        let container = try #require(rig.uikit.nativeViews.container)
        #expect(view.translatesAutoresizingMaskIntoConstraints)
        UIKitIntrinsicSizeInvalidation.stopObserving(view)
        var signalled = 0
        rig.uikit.onNativeIntrinsicSizeChange = { signalled += 1 }
        let host = rig.uikit.hostView
        host.window?.layoutIfNeeded()
        let layouts = (clip.layoutPasses, container.layoutPasses)
        view.invalidateIntrinsicContentSize()
        host.window?.layoutIfNeeded()
        #expect(signalled == 0 && (clip.layoutPasses, container.layoutPasses) == layouts)
    }

    /// **A hosted scroll view gets UIKit's own safe area** (spec Q3a, Q3b): zero inside the safe area; the window's top and bottom
    /// where `.ignoresSafeArea()` puts it under the bars. Mutation: none of ours touches it: the arm is red if the wrapper's
    /// frame leaves UIKit's propagation (for instance a wrapper on a zero-inset view controller).
    @Test func aHostedScrollViewGetsUIKitsSafeArea() throws {
        let model = HostModel()
        let inside = UIScrollView(), under = UIScrollView()
        for scroller in [inside, under] { scroller.contentSize = CGSize(width: 1000, height: 3000) }   // scrollable, so `.automatic` adjusts
        let rig = try hostedRig {
            if !model.hidden { ProbeRep(make: { inside }, fits: SizeD(width: 200, height: 200)).offset(x: Pixels(100), y: Pixels(300)) }
            if model.hidden { ProbeRep(make: { under }, fits: nil).frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea() }
        }
        let host = try #require(rig.uikit.hostView.window)
        host.rootViewController?.additionalSafeAreaInsets = UIEdgeInsets(top: 20, left: 0, bottom: 30, right: 0)
        host.layoutIfNeeded()
        redraw(rig)
        host.layoutIfNeeded()
        let bars = rig.uikit.hostView.safeAreaInsets
        #expect(bars.top >= 20 && bars.bottom >= 30)
        #expect(inside.adjustedContentInset == .zero, "a view inside the safe area has none")
        model.hidden = true
        redraw(rig)
        host.layoutIfNeeded()
        #expect(under.window != nil, "the second view is in the window")
        #expect(under.adjustedContentInset.top == bars.top && under.adjustedContentInset.bottom == bars.bottom,
                "under the bars it has the window's insets: \(under.adjustedContentInset) against \(bars), frame \(under.frame) clip \(String(describing: under.superview?.frame)) safe \(under.safeAreaInsets)")
    }

    /// **A detached view leaves the window after its dismantle** (`NV-B`'s order on UIKit): inside `dismantle` the view still has its
    /// window; afterwards it has none.
    @Test func aDetachedViewLeavesTheWindowAfterItsDismantle() throws {
        let model = HostModel()
        let view = ProbeView()
        var windowInside: Bool?
        view.onDismantle = { windowInside = $0.window != nil }
        let rig = try hostedRig { if model.show { ProbeRep(make: { view }, fits: SizeD(width: 100, height: 50)) } }
        #expect(view.window != nil)
        model.show = false
        redraw(rig)
        #expect(windowInside == true, "dismantled with its window")
        #expect(view.window == nil && view.superview == nil)
        #expect(rig.uikit.nativeViews.clips.isEmpty)
    }

    /// **A placement list applied inside an enclosing `UIView.animate` block does not animate** (spec §6.2): the clip and the view
    /// are at their new frames at once and carry no layer animation, so a rotation's animation block never moves a hosted view on its
    /// own. Mutation (the report's answer to "was `performWithoutAnimation` needed"): it removed, and `setDisableActions` removed.
    @Test func placementsAppliedInsideAnAnimationBlockDoNotAnimate() throws {
        let rig = try hostedRig { ProbeRep(fits: SizeD(width: 100, height: 50)) }
        let clip = try #require(clips(rig).first)
        var moved = try #require(clip.applied)
        moved.frame.origin.x = Pixels(moved.frame.origin.x.value + 40)
        moved.clip.origin.x = Pixels(moved.clip.origin.x.value + 40)
        UIView.animate(withDuration: 1) { rig.uikit.applyNativePlacements([moved]) }
        #expect(clip.frame.minX == 40, "at the new frame at once")
        #expect(clip.layer.animationKeys() == nil && clip.hosted.layer.animationKeys() == nil, "no animation: \(String(describing: clip.layer.animationKeys()))")
        #expect(clip.layer.presentation()?.frame.minX ?? 40 == 40)
    }
}
#endif
