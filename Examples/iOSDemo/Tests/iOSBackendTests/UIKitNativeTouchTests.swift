#if os(iOS)
import Testing
import UIKit
import MetalUICore
import MetalUILayout
import MetalUIPlatform
@testable import MetalUI
@testable import MetalUIUIKit

// Stage 5 lane L5 (`UR-F`, `UR-E`): touch arbitration over hosted views on UIKit, and the safe area inside a MetalUI scroller. The
// recognizers' decisions are methods taking plain values (`UIKitNativeTouchArbiter`, the recognizers' `handle…`), so no test makes a
// `UITouch`; real touches are lane L8's flows. The measured rules are `docs/probes/ios/ui/p13-representable-touch/App.swift`.

private let slopPast: CGFloat = 30   // well past the 10-point slop

/// A hosted view of `size` in a vertical MetalUI scroller of tall content, and the rig.
@MainActor private func scrolledRig(size: SizeD = SizeD(width: 200, height: 100), under: HarnessClicks? = nil,
                                    make: @escaping @MainActor () -> UIView) throws -> UIKitTestSupport.AppRig {
    try hostedRig {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if let under {
                        ProbeRep(make: make, fits: size).onTapGesture { under.taps += 1 }   // MetalUI's own tap on the hosted element
                    } else {
                        ProbeRep(make: make, fits: size)
                    }
                }
                Color.gray.frame(height: Pixels(2000))
            }
        }.frame(width: Pixels(390), height: Pixels(600))
    }
}

@MainActor final class HarnessClicks { var taps = 0 }

@MainActor private func center(of clip: UIKitHostedViewClip) -> CGPoint { CGPoint(x: clip.frame.midX, y: clip.frame.midY) }

@MainActor private func recognizers(_ rig: UIKitTestSupport.AppRig) throws
    -> (delay: UIKitNativeTouchDelayRecognizer, scroll: UIKitNativeTouchScrollRecognizer, arbiter: UIKitNativeTouchArbiter) {
    (try #require(rig.uikit.nativeViews.delayRecognizer as? UIKitNativeTouchDelayRecognizer),
     try #require(rig.uikit.nativeViews.scrollRecognizer as? UIKitNativeTouchScrollRecognizer),
     try #require(rig.uikit.nativeViews.touchArbiter))
}

@Suite(.serialized) @MainActor struct UIKitNativeTouchTests {
    /// **A view outside any MetalUI scroller gets its touch at once** (`UT1b`: no delay outside a scroller). The delay recognizer
    /// fails inside `began`, before any timer. Mutation: the delay recognizer never fails early (the `release` branch removed) reddens it.
    @Test func aTouchOnAViewOutsideAScrollerFailsTheDelayAtOnce() throws {
        let rig = try hostedRig { ProbeRep(fits: SizeD(width: 200, height: 100)) }
        let (delay, _, arbiter) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        delay.handleBegan(key: 1, at: center(of: clip), time: 1, view: clip.hosted)
        #expect(delay.failures == ["outside a scroller"], "failed at once, no timer")
        #expect(arbiter.verdict == .release)
    }

    /// **Inside a scroller the touch waits 0.15 s, then the view gets it** (`UT1`). Not failed after `began`; failed by the timer's
    /// `fire()`; the delay is the core's `pressDelay`. Mutation: the delay failing at `began` as outside a scroller reddens the first arm.
    @Test func aTouchOnAViewInAScrollerIsDelayedThenDelivered() throws {
        let rig = try scrolledRig { ProbeView() }
        let (delay, _, arbiter) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        delay.handleBegan(key: 1, at: center(of: clip), time: 1, view: clip.hosted)
        #expect(delay.failures.isEmpty && arbiter.verdict == .hold, "held back")
        delay.fire()
        #expect(delay.failures == ["delay"])
        #expect(delay.delay == 0.15)
    }

    /// **The delay and the slop are the core's** (`IOS-S2`, `UK-B`): the module duplicates two constants it cannot read.
    @Test func aTheDelayAndTheSlopAreTheCores() {
        #expect(UIKitNativeTouchConstants.pressDelay == TouchConstants.pressDelay)
        #expect(Float(UIKitNativeTouchConstants.slop) == TouchConstants.slop)
    }

    /// **A drag past the slop on a plain view makes the scroll recognizer begin and MetalUI's scroller move** (`UT2`: the quick drag
    /// on a plain view scrolls the page). Mutation: the scroll recognizer ignoring `.scroll` (never beginning) reddens all arms.
    @Test func aDragPastTheSlopBeginsTheScrollRecognizerAndScrollsMetalUI() throws {
        let rig = try scrolledRig { ProbeView() }
        let (_, scroll, arbiter) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let start = center(of: clip)
        func top() -> CGFloat { clip.convert(clip.hosted.frame.origin, to: rig.uikit.nativeViews.container).y }   // the view's own top
        let before = top()
        scroll.handleBegan(key: 1, at: start, time: 1, view: clip.hosted)
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x, y: start.y - 5), time: 1.01)
        #expect(scroll.lastVerdict == .hold, "inside the slop")
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x, y: start.y - slopPast), time: 1.02)
        #expect(scroll.lastVerdict == .scroll && arbiter.verdict == .scroll && scroll.isScrolling, "the recognizer began")
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x, y: start.y - 2 * slopPast), time: 1.03)
        redraw(rig)
        #expect(before - top() > 20, "MetalUI's scroller moved the content under the finger: \(before) to \(top())")
        scroll.handleEnded(key: 1, at: CGPoint(x: start.x, y: start.y - 2 * slopPast), time: 1.04, cancelled: false)
        #expect(arbiter.key == nil && arbiter.verdict == .release)
    }

    /// **A control keeps a drag along the axis it tracks and not across it** (`UT7` and the follow-up probe arms `UT7b`, `UT7c`: a
    /// slider grabbed on its thumb moves on a horizontal and on a vertical drag with the page still, a vertical drag from its track
    /// scrolls the page; a switch and a segmented control take a horizontal drag and a vertical one scrolls the page; a stepper and a
    /// button have no axis): the vertical scroller takes only a vertical drag, so a button's horizontal drag is no case. Mutation: dropping the control rule (everything scrolls) reddens the keeping arms; a rule that
    /// keeps every drag on any control reddens the vertical switch, segmented and button arms.
    @Test(arguments: [
        ("slider", true, true, false), ("slider", true, false, false), ("slider", false, false, true), ("slider", false, true, false),
        ("switch", false, true, false), ("switch", false, false, true),
        ("segmented", false, true, false), ("segmented", false, false, true), ("button", false, false, true), ("stepper", false, false, true)
    ] as [(String, Bool, Bool, Bool)]) func aControlKeepsADragAlongItsAxisOnly(kind: String, onThumb: Bool, horizontal: Bool,
                                                                               scrolls: Bool) throws {
        let rig = try scrolledRig(size: SizeD(width: 200, height: 40)) {
            switch kind {
            case "slider": UISlider()
            case "switch": UISwitch()
            case "segmented": UISegmentedControl(items: ["A", "B", "C"])
            case "stepper": UIStepper()
            default: UIButton(type: .system)
            }
        }
        let (_, scroll, arbiter) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        var start = center(of: clip)
        if onThumb, let slider = clip.hosted as? UISlider {
            let thumb = slider.thumbRect(forBounds: slider.bounds, trackRect: slider.trackRect(forBounds: slider.bounds), value: slider.value)
            start = slider.convert(CGPoint(x: thumb.midX, y: thumb.midY), to: rig.uikit.nativeViews.container)
        }
        scroll.handleBegan(key: 1, at: start, time: 1, view: clip.hosted)
        let end = horizontal ? CGPoint(x: start.x + slopPast, y: start.y) : CGPoint(x: start.x + 4, y: start.y - slopPast)
        scroll.handleMoved(key: 1, at: end, time: 1.02)
        #expect((scroll.lastVerdict == .scroll) == scrolls,
                "\(kind)\(onThumb ? " from the thumb" : "") \(horizontal ? "horizontal" : "vertical"): \(scroll.lastVerdict)")
        #expect(arbiter.yieldedToTheView == (scrolls ? 0 : 1))
    }

    /// **A control's internal views do not keep a drag the control would not** (`UT7`, measured with real touches on iOS 27.3): a touch on
    /// a `UISwitch` lands on one of its internal subviews, and those carry recognizers of their own, so "a view with its own pan keeps
    /// the drag" kept every vertical drag and the page never scrolled. The nearest control judges the drag by its tracking axis.
    /// Mutation: the walk starting at the touched view (not the nearest control) reddens the vertical arm; the control rule dropped reddens the horizontal one.
    @Test(arguments: [true, false]) func aControlsInternalPanDoesNotKeepADragAcrossItsAxis(horizontal: Bool) throws {
        let inner = UIView()
        inner.addGestureRecognizer(UIPanGestureRecognizer())
        let control = UISwitch()
        control.addSubview(inner)   // a stand-in for the switch's internal track view
        let rig = try scrolledRig(size: SizeD(width: 200, height: 40)) { control }
        let (_, scroll, _) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let start = center(of: clip)
        scroll.handleBegan(key: 1, at: start, time: 1, view: inner)
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x + (horizontal ? slopPast : 4), y: start.y - (horizontal ? 0 : slopPast)), time: 1.02)
        #expect((scroll.lastVerdict == .scroll) == !horizontal, "\(horizontal ? "horizontal" : "vertical"): \(scroll.lastVerdict)")
    }

    /// **A hosted control's own recognizers wait for the scroll recognizer, whatever kind they are** (`UR-F`, measured on iOS 27.3: a
    /// `UISwitch` carries a zero-duration `UILongPressGestureRecognizer` that began at touch-down, and UIKit, finding ours unable to run
    /// beside it, failed both of ours 13 ms in with no move delivered; so a vertical drag on the switch never reached MetalUI's scroller
    /// and the switch toggled). A recognizer that waits for ours cannot begin first. A tap, a long press and a pan inside a hosted view
    /// all wait; one outside it does not; the delay recognizer is waited for by none.
    /// Mutation: the rule back to "a pan" reddens the long-press and tap arms.
    @Test func everyRecognizerInsideAHostedViewWaitsForTheScrollRecognizer() throws {
        let rig = try scrolledRig { ProbeView() }
        let delegate = try #require(rig.uikit.nativeViews.touchHandler as? UIKitNativeTouchDelegate)
        let (delay, scroll, _) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let inside: [UIGestureRecognizer] = [UILongPressGestureRecognizer(), UITapGestureRecognizer(), UIPanGestureRecognizer()]
        for recognizer in inside { clip.hosted.addGestureRecognizer(recognizer) }
        let outside = UILongPressGestureRecognizer()
        rig.uikit.hostView.addGestureRecognizer(outside)
        for recognizer in inside {
            #expect(delegate.gestureRecognizer(scroll, shouldBeRequiredToFailBy: recognizer), "\(type(of: recognizer)) inside")
            #expect(!delegate.gestureRecognizer(delay, shouldBeRequiredToFailBy: recognizer))
        }
        #expect(!delegate.gestureRecognizer(scroll, shouldBeRequiredToFailBy: outside))
    }

    /// **A scroll view's content view with a pan of its own does not keep a drag the scroll view cannot scroll** (`UT3`, measured with a
    /// real `WKWebView` on iOS 27.3: its content view carries pans, and "a view with its own pan keeps the drag" kept every drag on a page
    /// with nothing to scroll). The nearest scroll view judges: no room, the page scrolls; room, the view keeps it.
    /// Mutation: the walk starting at the touched view reddens the no-room arm.
    @Test(arguments: [false, true]) func aScrollViewsContentViewPanDoesNotKeepADragTheScrollViewCannotScroll(room: Bool) throws {
        let inner = UIScrollView()
        inner.contentSize = CGSize(width: 200, height: room ? 1200 : 100)
        let content = UIView()
        content.addGestureRecognizer(UIPanGestureRecognizer())   // a web view's content view
        inner.addSubview(content)
        let rig = try scrolledRig(size: SizeD(width: 200, height: 300)) { inner }
        let (_, scroll, _) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let start = center(of: clip)
        scroll.handleBegan(key: 1, at: start, time: 1, view: content)
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x, y: start.y - slopPast), time: 1.02)
        #expect((scroll.lastVerdict == .scroll) == !room, "room \(room): \(scroll.lastVerdict)")
    }

    /// **Our recognizers are never prevented by one inside a hosted view** (`UR-F`, measured: a `WKWebView`'s two pans began at the slop
    /// and UIKit failed both of ours with no further move, so a drag on a web view with nothing to scroll never reached MetalUI's
    /// scroller). UIKit lets a recognizer on a view below fail one above it unless the upper one says it cannot be prevented.
    /// Mutation: the override removed reddens the inside arms.
    @Test func noRecognizerInsideAHostedViewPreventsOurs() throws {
        let rig = try scrolledRig { ProbeView() }
        let (delay, scroll, _) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let inside = UIPanGestureRecognizer()
        clip.hosted.addGestureRecognizer(inside)
        let outside = UIPanGestureRecognizer()
        rig.uikit.hostView.addGestureRecognizer(outside)
        for ours in [delay, scroll] as [UIGestureRecognizer] {
            #expect(!ours.canBePrevented(by: inside), "\(type(of: ours)) by a pan inside a hosted view")
            #expect(ours.canBePrevented(by: outside), "\(type(of: ours)) by one elsewhere")
        }
    }

    /// **A hosted scroll view keeps a drag it can scroll, hands one it cannot to MetalUI's scroller** (`UT3`): along its axis with
    /// room, the inner view keeps it; across its axis the page scrolls; a new drag at the inner end scrolls the page. Mutation: the
    /// scroll-view rule always keeping (or never keeping) the drag reddens named arms.
    @Test func aHostedScrollViewKeepsADragItCanScrollAndHandsOnTheRest() throws {
        func verdict(offset: CGFloat, drag: CGPoint, across: Bool = false) throws -> NativeTouchVerdict {
            let inner = UIScrollView()
            inner.contentSize = across ? CGSize(width: 1500, height: 100) : CGSize(width: 200, height: 1200)
            let rig = try scrolledRig(size: SizeD(width: 200, height: 300)) { inner }
            let (_, scroll, _) = try recognizers(rig)
            let clip = try #require(clips(rig).first)
            inner.contentOffset = across ? CGPoint(x: offset, y: 0) : CGPoint(x: 0, y: offset)
            let start = center(of: clip)
            scroll.handleBegan(key: 1, at: start, time: 1, view: inner)
            scroll.handleMoved(key: 1, at: CGPoint(x: start.x + drag.x, y: start.y + drag.y), time: 1.02)
            return scroll.lastVerdict
        }
        #expect(try verdict(offset: 0, drag: CGPoint(x: 0, y: -slopPast)) == .release, "up with room below")
        #expect(try verdict(offset: 900, drag: CGPoint(x: 0, y: -slopPast)) == .scroll, "up at the end: the page")
        #expect(try verdict(offset: 900, drag: CGPoint(x: 0, y: slopPast)) == .release, "down from the end: the inner view")
        #expect(try verdict(offset: 0, drag: CGPoint(x: 0, y: slopPast)) == .scroll, "down at the start: the page")
        #expect(try verdict(offset: 100, drag: CGPoint(x: 0, y: -slopPast), across: true) == .scroll, "a horizontal inner view, a vertical drag: the page")
        #expect(try verdict(offset: 100, drag: CGPoint(x: -slopPast, y: 0), across: true) == .release, "a horizontal inner view, along its axis")
    }

    /// **A view with a pan recognizer of its own keeps both axes** (`UT4`: a map pans on a vertical and a horizontal drag and the
    /// page never moves). Mutation: dropping the own-pan rule reddens both arms.
    @Test(arguments: [true, false]) func aViewWithItsOwnPanKeepsTheDrag(horizontal: Bool) throws {
        let pannable = UIView()
        pannable.addGestureRecognizer(UIPanGestureRecognizer())
        let rig = try scrolledRig { pannable }
        let (_, scroll, _) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let start = center(of: clip)
        scroll.handleBegan(key: 1, at: start, time: 1, view: pannable)
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x + (horizontal ? slopPast : 0), y: start.y + (horizontal ? 0 : slopPast)), time: 1.02)
        #expect(scroll.lastVerdict == .release)
    }

    /// **The recognizers see a hosted view's touches only** (`UR-F`): a touch on the host view, on the container's empty area, or on
    /// the text input view is not theirs; the scroll recognizer goes before a pan inside a hosted view and before none elsewhere.
    /// Mutation: `concerns` answering true for any view reddens the first arms.
    @Test func aTouchOnTheHostViewIsNotTheRecognizersConcern() throws {
        let rig = try scrolledRig { ProbeView() }
        let client = UIKitFakeTextClient("a")
        rig.uikit.setTextInputClient(client)
        let delegate = try #require(rig.uikit.nativeViews.touchHandler as? UIKitNativeTouchDelegate)
        let clip = try #require(clips(rig).first)
        #expect(delegate.concerns(clip.hosted) && delegate.concerns(clip))
        #expect(!delegate.concerns(rig.uikit.hostView))
        #expect(!delegate.concerns(rig.uikit.nativeViews.container))
        #expect(!delegate.concerns(rig.uikit.textInputView))
        #expect(!delegate.concerns(nil))
        let (delay, scroll, _) = try recognizers(rig)
        let insidePan = UIPanGestureRecognizer()
        clip.hosted.addGestureRecognizer(insidePan)
        let outsidePan = UIPanGestureRecognizer()
        rig.uikit.hostView.addGestureRecognizer(outsidePan)
        #expect(delegate.gestureRecognizer(scroll, shouldBeRequiredToFailBy: insidePan))
        #expect(!delegate.gestureRecognizer(scroll, shouldBeRequiredToFailBy: outsidePan))
        #expect(!delegate.gestureRecognizer(delay, shouldBeRequiredToFailBy: insidePan))
        #expect(delegate.gestureRecognizer(delay, shouldRecognizeSimultaneouslyWith: scroll))
        #expect(delegate.gestureRecognizer(scroll, shouldRecognizeSimultaneouslyWith: delay))
        #expect(!delegate.gestureRecognizer(scroll, shouldRecognizeSimultaneouslyWith: insidePan))
        _ = client
    }

    /// **A trackpad scroll over a hosted view moves no MetalUI scroller** (spec §8.1): the host view's pan declines at a point a
    /// hosted view owns by MetalUI's order, and takes the rest. Mutation: the delegate answering `false` (never declining) reddens it.
    @Test func aTrackpadScrollOverAHostedViewMovesNoMetalUIScroller() throws {
        let rig = try scrolledRig { ProbeView() }
        let clip = try #require(clips(rig).first)
        let trackpad = try #require(rig.uikit.nativeViews.trackpadHandler as? UIKitNativeTrackpadDelegate)
        #expect(isSame(rig.uikit.hostView.scrollRecognizer?.delegate, trackpad))
        #expect(trackpad.declinesScroll(at: center(of: clip)))
        #expect(!trackpad.declinesScroll(at: CGPoint(x: 380, y: 590)), "empty scroller area is MetalUI's")
    }

    /// **A window that hosts no view installs no recognizer** (spec §6.4): nothing before the first view, then two recognizers on
    /// the container and a delegate on the trackpad pan.
    @Test func noRecognizerIsInstalledBeforeTheFirstHostedView() throws {
        let model = HostModel()
        model.show = false
        let rig = try hostedRig { if model.show { ProbeRep(fits: SizeD(width: 100, height: 50)) } }
        let nv = rig.uikit.nativeViews
        #expect(nv.isPristine && nv.touchArbiter == nil && nv.delayRecognizer == nil && nv.scrollRecognizer == nil)
        #expect(rig.uikit.hostView.scrollRecognizer?.delegate == nil)
        #expect(rig.uikit.hostView.gestureRecognizers?.allSatisfy { !($0 is UIKitNativeTouchScrollRecognizer) } ?? true)
        model.show = true
        redraw(rig)
        let container = try #require(nv.container)
        #expect(!nv.isPristine)
        #expect(container.gestureRecognizers?.count == 2)
        #expect(container.gestureRecognizers?.contains { $0 is UIKitNativeTouchDelayRecognizer } == true)
        #expect(container.gestureRecognizers?.contains { $0 is UIKitNativeTouchScrollRecognizer } == true)
    }

    /// **A touch the hosted view has reaches no MetalUI press** (review focus): a `.onTapGesture` on the hosted element in the scroller never
    /// fires on a tap the view was given (down, a move inside the slop, up), nor on a drag MetalUI's scroller took. Mutation: the
    /// arbiter sending the touch as an ordinary `InputEvent.touch` (the host view's route) reddens the tap arm.
    @Test func aTouchTheHostedViewHasReachesNoMetalUIPress() throws {
        let clicks = HarnessClicks()
        let rig = try scrolledRig(under: clicks) { ProbeView() }
        let (_, scroll, _) = try recognizers(rig)
        let clip = try #require(clips(rig).first)
        let start = center(of: clip)
        // The host view's own route, `InputEvent.touch` to the window, hears nothing while the hosted view has the finger.
        let original = rig.uikit.hostView.onInput
        var heard = 0
        rig.uikit.hostView.onInput = { heard += 1; return original?($0) ?? false }
        defer { rig.uikit.hostView.onInput = original }
        scroll.handleBegan(key: 1, at: start, time: 1, view: clip.hosted)
        scroll.handleMoved(key: 1, at: CGPoint(x: start.x + 2, y: start.y), time: 1.01)
        scroll.handleEnded(key: 1, at: CGPoint(x: start.x + 2, y: start.y), time: 1.02, cancelled: false)
        redraw(rig)
        #expect(clicks.taps == 0, "a tap the view was given")
        scroll.handleBegan(key: 2, at: start, time: 2, view: clip.hosted)
        scroll.handleMoved(key: 2, at: CGPoint(x: start.x, y: start.y - slopPast), time: 2.01)
        scroll.handleEnded(key: 2, at: CGPoint(x: start.x, y: start.y - slopPast), time: 2.02, cancelled: false)
        redraw(rig)
        #expect(clicks.taps == 0, "a drag MetalUI's scroller took")
        #expect(heard == 0, "no touch went the host view's way")
    }

    /// **A view scrolled under the status bar in a MetalUI scroller sees no safe area** (`IR6c`, `UR-E`, divergence 1212: SwiftUI's
    /// hosted view inside a `ScrollView` reads 0 at every offset); outside a scroller it keeps UIKit's. Mutation: the clip returning
    /// `super.safeAreaInsets` reddens the first arm.
    @Test func aViewInAMetalUIScrollerSeesNoSafeAreaAndOneOutsideDoes() throws {
        let inside = ProbeView(), outside = ProbeView()
        let rig = try hostedRig {
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ProbeRep(make: { inside }, fits: SizeD(width: 200, height: 100))
                    Color.gray.frame(height: Pixels(2000))
                }
            }.frame(width: Pixels(200), height: Pixels(300))
            ProbeRep(make: { outside }, fits: SizeD(width: 100, height: 100)).offset(x: Pixels(250), y: Pixels(0))
        }
        let host = try #require(rig.uikit.hostView.window)
        host.rootViewController?.additionalSafeAreaInsets = UIEdgeInsets(top: 20, left: 0, bottom: 30, right: 0)
        host.layoutIfNeeded()
        redraw(rig)
        host.layoutIfNeeded()
        let bars = rig.uikit.hostView.safeAreaInsets
        #expect(bars.top >= 20)
        #expect(inside.safeAreaInsets == .zero, "inside a MetalUI scroller, under the bar: \(inside.safeAreaInsets)")
        #expect(outside.safeAreaInsets.top > 0, "outside a scroller UIKit's propagation is untouched: \(outside.safeAreaInsets)")
        let clip = try #require(clips(rig).first { $0.hosted === inside })
        #expect(clip.isInsideMetalUIScroller && !clip.insetsLayoutMarginsFromSafeArea)
    }
}
#endif
