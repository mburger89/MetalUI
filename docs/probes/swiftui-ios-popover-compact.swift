// SwiftUI probe: what a `.popover` becomes in compact width, on an iPhone (iOS stage 3, Task P, 2026-12-17).
// Evidence for spec section 3.7 / `UC-I` and Task 7 of docs/superpowers/plans/2026-12-17-ios-stage3-control-styles.md.
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-popover-compact.swift "iPhone 18 Pro"
//
// Each arm shows a `.popover(isPresented:)` over a white root, waits, and prints the presented controller, its presentation
// controller, the sheet's detents and grabber, the frames and corner radii of the container views, and the content's frame (a
// `GeometryReader` mark) in window coordinates. `W` is the window, `safe` its safe area. The `C` arms scan pixels: the
// column x = window centre and the left edge at the sheet's top, over a yellow root, give the sheet's top edge and the
// outline of its top corners (blue channel 0 outside the sheet, as `IOS-P6`).
//
// FINDINGS (iPhone 18 Pro, 402x874 points at 3x, safe area top 62 bottom 34, horizontal size class compact):
// - A `.popover` with no adaptation modifier is presented as a sheet whatever the content: adaptive style 2 (page sheet), shown as
//   a full-width view from y = 62 (the top safe inset) to the window's bottom, 402x812, for content of 120x60, 40x40, 300x900
//   and 600x200 alike (IOS-C1 to C4). The preferred content size is read (120x68, 68x68, 300x900, 600x200: the popover's 68
//   floor shows) but does not change the sheet. So the sheet is NOT as tall as its content.
// - The content is centred in the sheet's safe-area region, at its own size and not resized or clipped by the sheet: 120x60 at
//   (141,421); 300x900 at (51,1), overflowing the sheet at both ends (the sheet is 812); 600x200 at x = -99, overflowing both
//   sides. (A `Color` content does not fill the sheet; a view that asks for the whole proposal does.)
// - Chrome: top corner radius 38 points, fitted by the probe to the sheet's left outline (IOS-C7, C8: sum of squared errors 1.18 over
//   twelve rows; the outline is x = 42.5, 30.5, 26, 20.5, 17, 14.5, 12 ... at 0, 1, 2, 4, 6, 8, 10 points below the top). The
//   layer's `cornerRadius` reads 0 on every view: the radius is a clip, not a layer property. The presenting view sits in
//   place behind a `UIDimmingView` of black at 0.2 alpha. No view in the hierarchy is named for a grabber or is a small bar of
//   width 80 or less and height 12 or less, other than a `_UIRoundedRectShadowView`; so no grabber was found (a grabber drawn as
//   a layer, not a view, would not show: this is "none found", not "none").
// - Detents: `sheetPresentationController` is nil on the presented controller and its presentation controller reports
//   `UIPopoverPresentationController` with `adaptivePresentationStyle` 2, so the detents, the selected detent and `prefersGrabberVisible`
//   are NOT readable here. What was measured is the result: one height, 812, for every content size, so there is no content-sized detent.
// - `presentationCompactAdaptation(.popover)` (IOS-C5, C6) keeps a real popover on the phone: arrow 2 (down) for 120x60 at frame
//   (140.67,360 120x81), content 120x60; for 300x900 arrow 1 (up) shortened to 300x384.67 at (50.67,461.33) (371.67 + the 13-point arrow),
//   placed below the anchor, with `_UIPopoverGlassBackground`. Not asked for by the plan; recorded because it is the other answer.
// - Not measured: the sheet's fill colour, its drag-to-dismiss, its animation, a landscape phone (vclass 1 gives a different
//   presentation), a Dynamic Island or Plus-sized phone, and the sheet's behaviour with a keyboard up.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPhone 18 Pro (881DBC81-850A-4260-BF62-3E4FAAC09FF5), Xcode 27.3, two runs byte-identical.
// The runner takes a device name, and the name repeats, so the runs used a copy of run-probe.sh matching the UDID too.
//
// OUTPUT, verbatim:
//
//   device=iPhone os=27.3 W=402x874 safe=UIEdgeInsets(top: 62.0, left: 0.0, bottom: 34.0, right: 0.0) hclass=1 vclass=2 scale=3
//   === IOS-C1 120x60 content
//     anchor (173.5,440.83 55x20.33)
//     content (141,421 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     presentationController=UIPopoverPresentationController
//     popover arrow=18446744073709551615 frame=(0,0 0x0)
//     presentedView=(0,62 402x812) r=0 container=-
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//          UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0 0 0 0.2 alpha=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         UIDropShadowView (0,62 402x812) r=0 corners=15 clips=false
//          _UIRoundedRectShadowView (-150,-88 702x1112) r=0 corners=15 clips=false TINY
//          _UIDropShadowClippingView (0,62 402x812) r=0 corners=15 clips=true
//           HostingView (0,62 402x812) r=0 corners=15 clips=false
//   === IOS-C2 300x900 content
//     anchor (173.5,440.83 55x20.33)
//     content (51,1 300x900)
//     presented=PresentationHostingController<AnyView> style=7 preferred=300x900
//     presentationController=UIPopoverPresentationController
//     popover arrow=18446744073709551615 frame=(0,0 0x0)
//     presentedView=(0,62 402x812) r=0 container=-
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//          UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0 0 0 0.2 alpha=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         UIDropShadowView (0,62 402x812) r=0 corners=15 clips=false
//          _UIRoundedRectShadowView (-150,-88 702x1112) r=0 corners=15 clips=false TINY
//          _UIDropShadowClippingView (0,62 402x812) r=0 corners=15 clips=true
//           HostingView (0,62 402x812) r=0 corners=15 clips=false
//   === IOS-C3 40x40 content
//     anchor (173.5,440.83 55x20.33)
//     content (181,431 40x40)
//     presented=PresentationHostingController<AnyView> style=7 preferred=68x68
//     presentationController=UIPopoverPresentationController
//     popover arrow=18446744073709551615 frame=(0,0 0x0)
//     presentedView=(0,62 402x812) r=0 container=-
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//          UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0 0 0 0.2 alpha=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         UIDropShadowView (0,62 402x812) r=0 corners=15 clips=false
//          _UIRoundedRectShadowView (-150,-88 702x1112) r=0 corners=15 clips=false TINY
//          _UIDropShadowClippingView (0,62 402x812) r=0 corners=15 clips=true
//           HostingView (0,62 402x812) r=0 corners=15 clips=false
//   === IOS-C4 600x200 content
//     anchor (173.5,440.83 55x20.33)
//     content (-99,351 600x200)
//     presented=PresentationHostingController<AnyView> style=7 preferred=600x200
//     presentationController=UIPopoverPresentationController
//     popover arrow=18446744073709551615 frame=(0,0 0x0)
//     presentedView=(0,62 402x812) r=0 container=-
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//          UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0 0 0 0.2 alpha=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         UIDropShadowView (0,62 402x812) r=0 corners=15 clips=false
//          _UIRoundedRectShadowView (-150,-88 702x1112) r=0 corners=15 clips=false TINY
//          _UIDropShadowClippingView (0,62 402x812) r=0 corners=15 clips=true
//           HostingView (0,62 402x812) r=0 corners=15 clips=false
//   IOSurfaceClientSetSurfaceNotify failed e00002c7
//   === IOS-C5 120x60, presentationCompactAdaptation(.popover)
//     anchor (173.5,440.83 55x20.33)
//     content (140.67,364 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     presentationController=UIPopoverPresentationController
//     popover arrow=2 frame=(140.67,360 120x81)
//     presentedView=(140.67,360 120x68) r=0 container=(0,0 402x874)
//     presentationController.presentedView=_UIPopoverView (140.67,360 120x81) r=0 maskedCorners=15 clips=false
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        _UITouchFallbackView (0,0 402x874) r=0 corners=15 clips=false
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         _UIPopoverDimmingView (0,0 402x874) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         _UIPopoverView (140.67,360 120x81) r=0 corners=15 clips=false
//          _UIPopoverShapeLayerChromeView (140.67,360 120x81) r=0 corners=15 clips=false
//           _UIPopoverGlassBackground (140.67,360 120x81) r=0 corners=15 clips=false
//            UICoreHostingView<GlassPopoverView> (140.67,360 120x81) r=0 corners=15 clips=false
//             _UIInheritedView (140.67,360 120x68) r=0 corners=15 clips=false
//              _UIInheritedView (140.67,360 120x68) r=0 corners=15 clips=false
//                UIPlatformGlassInteractionView (140.67,360 120x68) r=0 corners=15 clips=false
//       _UIPopoverDimmingView (0,0 402x874) r=0 corners=15
//       _UIPopoverShapeLayerChromeView (140.67,360 120x81) r=0 corners=15
//   === IOS-C6 300x900, presentationCompactAdaptation(.popover)
//     anchor (173.5,440.83 55x20.33)
//     content (50.67,210.17 300x900)
//     presented=PresentationHostingController<AnyView> style=7 preferred=300x900
//     presentationController=UIPopoverPresentationController
//     popover arrow=1 frame=(50.67,461.33 300x384.67)
//     presentedView=(50.67,474.33 300x371.67) r=0 container=(0,0 402x874)
//     presentationController.presentedView=_UIPopoverView (50.67,461.33 300x384.67) r=0 maskedCorners=15 clips=false
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        _UITouchFallbackView (0,0 402x874) r=0 corners=15 clips=false
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         _UIPopoverDimmingView (0,0 402x874) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         _UIPopoverView (50.67,461.33 300x384.67) r=0 corners=15 clips=false
//          _UIPopoverShapeLayerChromeView (50.67,461.33 300x384.67) r=0 corners=15 clips=false
//           _UIPopoverGlassBackground (50.67,461.33 300x384.67) r=0 corners=15 clips=false
//            UICoreHostingView<GlassPopoverView> (50.67,461.33 300x384.67) r=0 corners=15 clips=false
//             _UIInheritedView (50.67,461.33 300x371.67) r=0 corners=15 clips=false
//              _UIInheritedView (50.67,461.33 300x371.67) r=0 corners=15 clips=false
//                UIPlatformGlassInteractionView (50.67,461.33 300x371.67) r=0 corners=15 clips=false
//       _UIPopoverDimmingView (0,0 402x874) r=0 corners=15
//       _UIPopoverShapeLayerChromeView (50.67,461.33 300x384.67) r=0 corners=15
//   === IOS-C7 pixels, 120x60
//     anchor (173.5,440.83 55x20.33)
//     content (141,421 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     presentationController=UIPopoverPresentationController
//     popover arrow=18446744073709551615 frame=(0,0 0x0)
//     presentedView=(0,62 402x812) r=0 container=-
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//          UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0 0 0 0.2 alpha=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         UIDropShadowView (0,62 402x812) r=0 corners=15 clips=false
//          _UIRoundedRectShadowView (-150,-88 702x1112) r=0 corners=15 clips=false TINY
//          _UIDropShadowClippingView (0,62 402x812) r=0 corners=15 clips=true
//           HostingView (0,62 402x812) r=0 corners=15 clips=false
//     sheet top edge at x=centre: y=62 (window height 874)
//     left edge by points below the top (k:x): 0:42.5 1:30.5 2:26 4:20.5 6:17 8:14.5 10:12 12:10 14:8.5 16:7 20:4.5 24:3 28:1.5 32:1 36:0.5 40:0.5 48:0
//     corner radius fitted to the left edge: R=38 sum of squared errors 1.18 over 12 rows
//     right edge by points below the top (k:x): 0:368 4:382.5 8:388.5 16:395.5 24:399.5 40:401.5
//   === IOS-C8 pixels, 300x900
//     anchor (173.5,440.83 55x20.33)
//     content (51,1 300x900)
//     presented=PresentationHostingController<AnyView> style=7 preferred=300x900
//     presentationController=UIPopoverPresentationController
//     popover arrow=18446744073709551615 frame=(0,0 0x0)
//     presentedView=(0,62 402x812) r=0 container=-
//     adaptivePresentationStyle=2 presentationStyle=7 shouldPresentInFullscreen=true sheet=no traitHClass=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDropShadowView (0,0 402x874) r=0 corners=15 clips=false
//          _UIHostingView<Pop> (0,0 402x874) r=0 corners=15 clips=false
//          UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0 0 0 0.2 alpha=1
//        UITransitionView (0,0 402x874) r=0 corners=15 clips=false
//         UIDimmingView (-402,-874 1206x2622) r=0 corners=15 clips=false bg=UIExtendedSRGBColorSpace 0.933333 0.933333 1 0 alpha=1
//         UIDropShadowView (0,62 402x812) r=0 corners=15 clips=false
//          _UIRoundedRectShadowView (-150,-88 702x1112) r=0 corners=15 clips=false TINY
//          _UIDropShadowClippingView (0,62 402x812) r=0 corners=15 clips=true
//           HostingView (0,62 402x812) r=0 corners=15 clips=false
//     sheet top edge at x=centre: y=62 (window height 874)
//     left edge by points below the top (k:x): 0:42.5 1:30.5 2:26 4:20.5 6:17 8:14.5 10:12 12:10 14:8.5 16:7 20:4.5 24:3 28:1.5 32:1 36:0.5 40:0.5 48:0
//     corner radius fitted to the left edge: R=38 sum of squared errors 1.18 over 12 rows
//     right edge by points below the top (k:x): 0:368 4:382.5 8:388.5 16:395.5 24:399.5 40:401.5


import SwiftUI
import UIKit

@MainActor func p(_ s: String) { print(s); fflush(stdout) }
func n(_ v: CGFloat) -> String { let r = (v * 100).rounded() / 100; return r == r.rounded() ? String(Int(r)) : String(Double(r)) }
func rr(_ c: CGRect) -> String { "(\(n(c.minX)),\(n(c.minY)) \(n(c.width))x\(n(c.height)))" }
@MainActor func w(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)) }
@MainActor var marks: [(String, CGRect)] = []
struct M: ViewModifier { let k: String; func body(content: Content) -> some View { content.background(GeometryReader { g in Color.clear.onAppear { marks.append((k, g.frame(in: .global))) } }) } }
extension View { func mark(_ k: String) -> some View { modifier(M(k: k)) } }
@MainActor func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }

struct Pop: View {
    let cw: CGFloat, ch: CGFloat; let adapt: Bool; let yellow: Bool
    @State var show = false
    var body: some View {
        (yellow ? Color(red: 1, green: 1, blue: 0) : Color.white).ignoresSafeArea().overlay {
            let b = Button("Anchor") {}.mark("anchor")
            if adapt {
                b.popover(isPresented: $show) { Color(red: 0.2, green: 0.4, blue: 0.9).frame(width: cw, height: ch).mark("content").presentationCompactAdaptation(.popover) }
            } else {
                b.popover(isPresented: $show) { Color(red: 0.2, green: 0.4, blue: 0.9).frame(width: cw, height: ch).mark("content") }
            }
        }.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { show = true } }
    }
}

@MainActor func describe(_ win: UIWindow) {
    let pc = win.rootViewController?.presentedViewController
    p("  presented=\(pc.map { String(describing: type(of: $0)).prefix(44) } ?? "nil") style=\(pc?.modalPresentationStyle.rawValue ?? -1) preferred=\(pc.map { "\(n($0.preferredContentSize.width))x\(n($0.preferredContentSize.height))" } ?? "-")")
    guard let pc else { return }
    p("  presentationController=\(String(describing: type(of: pc.presentationController!)))")
    if let sh = pc.sheetPresentationController {
        p("  sheet detents=\(sh.detents.map { String(describing: $0.identifier.rawValue) }) selected=\(sh.selectedDetentIdentifier?.rawValue ?? "nil") grabber=\(sh.prefersGrabberVisible) preferredCornerRadius=\(sh.preferredCornerRadius.map(n) ?? "nil") edgeAttached=\(sh.prefersEdgeAttachedInCompactHeight) widthFollowsPreferredContentSize=\(sh.widthFollowsPreferredContentSizeWhenEdgeAttached) scrolling=\(sh.prefersScrollingExpandsWhenScrolledToEdge) largestUndimmed=\(sh.largestUndimmedDetentIdentifier?.rawValue ?? "nil")")
    }
    if let pop = pc.popoverPresentationController { p("  popover arrow=\(pop.arrowDirection.rawValue) frame=\(rr(pop.frameOfPresentedViewInContainerView))") }
    p("  presentedView=\(rr(pc.view.convert(pc.view.bounds, to: nil))) r=\(n(pc.view.layer.cornerRadius)) container=\(pc.presentationController?.containerView.map { rr($0.convert($0.bounds, to: nil)) } ?? "-")")
    if let sup = pc.presentationController?.presentedView { p("  presentationController.presentedView=\(String(describing: type(of: sup)).prefix(40)) \(rr(sup.convert(sup.bounds, to: nil))) r=\(n(sup.layer.cornerRadius)) maskedCorners=\(sup.layer.maskedCorners.rawValue) clips=\(sup.clipsToBounds)") }
    let ppc = pc.presentationController!
    p("  adaptivePresentationStyle=\(ppc.adaptivePresentationStyle.rawValue) presentationStyle=\(ppc.presentationStyle.rawValue) shouldPresentInFullscreen=\(ppc.shouldPresentInFullscreen) sheet=\(pc.sheetPresentationController == nil ? "no" : "yes") traitHClass=\(pc.traitCollection.horizontalSizeClass.rawValue)")
    // every view of the window below its root that is at least 20 points on a side or has a radius, with its type
    for (i, v) in all(win).enumerated() where i > 0 {
        let f = v.convert(v.bounds, to: nil); let name = String(describing: type(of: v))
        let tiny = f.width > 0 && f.width <= 80 && f.height > 0 && f.height <= 12
        if (f.width >= 20 && f.height >= 20 && f.width < 5000) || v.layer.cornerRadius > 0 || tiny || name.contains("Grabber") {
            var depth = 0; var s: UIView? = v; while let x = s, x !== win { depth += 1; s = x.superview }
            if depth <= 9 { p("    " + String(repeating: " ", count: depth) + "\(name.prefix(46)) \(rr(f)) r=\(n(v.layer.cornerRadius)) corners=\(v.layer.maskedCorners.rawValue) clips=\(v.clipsToBounds)\(v is UIImageView || tiny ? " TINY" : "")\(name.contains("Dimming") ? " bg=\(v.backgroundColor.map { "\($0)" } ?? "-") alpha=\(n(v.alpha))" : "")") }
        }
    }
    // the views that carry the chrome: any with a corner radius, a grabber-sized view, or a dimming fill
    if let cv = pc.presentationController?.containerView {
        for v in all(cv) {
            let name = String(describing: type(of: v)); let f = v.convert(v.bounds, to: nil)
            if v.layer.cornerRadius > 0 || name.contains("Grabber") || name.contains("Dimming") || name.contains("Chrome") || name.contains("Shadow") {
                p("    \(name.prefix(44)) \(rr(f)) r=\(n(v.layer.cornerRadius)) corners=\(v.layer.maskedCorners.rawValue)")
            }
        }
    }
}

@main struct Probe: App { var body: some Scene { WindowGroup { Color.white.onAppear { Task { @MainActor in
    await w(0.8)
    let win = (UIApplication.shared.connectedScenes.first as! UIWindowScene).windows.first!
    p("device=\(UIDevice.current.model) os=\(UIDevice.current.systemVersion) W=\(n(win.bounds.width))x\(n(win.bounds.height)) safe=\(win.safeAreaInsets) hclass=\(win.traitCollection.horizontalSizeClass.rawValue) vclass=\(win.traitCollection.verticalSizeClass.rawValue) scale=\(n(UIScreen.main.scale))")
    @MainActor func show(_ name: String, _ v: some View) async {
        marks = []; win.rootViewController = UIHostingController(rootView: v); await w(1.6)
        p("=== \(name)")
        for m in marks { p("  \(m.0) \(rr(m.1))") }
        describe(win)
    }
    for (nm, cw, ch) in [("IOS-C1 120x60 content", 120 as CGFloat, 60 as CGFloat), ("IOS-C2 300x900 content", 300, 900), ("IOS-C3 40x40 content", 40, 40), ("IOS-C4 600x200 content", 600, 200)] {
        await show(nm, Pop(cw: cw, ch: ch, adapt: false, yellow: false))
        win.rootViewController?.presentedViewController?.dismiss(animated: false); await w(0.6)
    }
    for (nm, cw, ch) in [("IOS-C5 120x60, presentationCompactAdaptation(.popover)", 120 as CGFloat, 60 as CGFloat), ("IOS-C6 300x900, presentationCompactAdaptation(.popover)", 300, 900)] {
        await show(nm, Pop(cw: cw, ch: ch, adapt: true, yellow: false))
        win.rootViewController?.presentedViewController?.dismiss(animated: false); await w(0.6)
    }
    // pixels: the sheet's top edge and corners over a yellow root
    for (nm, cw, ch) in [("IOS-C7 pixels, 120x60", 120 as CGFloat, 60 as CGFloat), ("IOS-C8 pixels, 300x900", 300, 900)] {
        await show(nm, Pop(cw: cw, ch: ch, adapt: false, yellow: true))
        let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; f.preferredRange = .standard
        let img = UIGraphicsImageRenderer(bounds: win.bounds, format: f).image { _ in win.drawHierarchy(in: win.bounds, afterScreenUpdates: false) }
        let cg = img.cgImage!; let W = cg.width, H = cg.height; var px = [UInt8](repeating: 0, count: 4 * W * H)
        let c = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 4 * W, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        func isYellow(_ x: Int, _ y: Int) -> Bool { let i = 4 * (y * W + x); return px[i] > 200 && px[i + 1] > 200 && px[i + 2] < 60 }
        // top edge at the centre column: the first row, scanning down from the middle of the window upward, that is yellow
        let cx = W / 2; var top = -1
        for y in stride(from: H / 2, through: 0, by: -1) where isYellow(cx, y) { top = y + 1; break }
        p("  sheet top edge at x=centre: y=\(n(CGFloat(top) / 2)) (window height \(n(CGFloat(H) / 2)))")
        if top >= 0 {
            // outline of the top corners: for rows below the top, the first non-yellow column from the left
            var out: [String] = []
            for k in [0, 1, 2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 36, 40, 48] as [Int] {
                let y = top + k * 2; if y >= H { continue }
                var x = 0; while x < W && isYellow(x, y) { x += 1 }
                out.append("\(k):\(n(CGFloat(x) / 2))")
            }
            p("  left edge by points below the top (k:x): " + out.joined(separator: " "))
            // least-squares fit of a circle radius R to the left edge: x(k) = R - sqrt(R^2 - (R - k)^2), k in points below the top
            let ks: [Int] = [2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32]
            var meas: [Int: CGFloat] = [:]
            for k in ks { let y = top + k * 2; var x = 0; while x < W && isYellow(x, y) { x += 1 }; meas[k] = CGFloat(x) / 2 }
            var best: (CGFloat, CGFloat) = (0, .infinity)
            var R: CGFloat = 20
            while R <= 60 { var e: CGFloat = 0; for k in ks { let kk = CGFloat(k); let m = R - (R * R - (R - kk) * (R - kk)).squareRoot(); e += (m - meas[k]!) * (m - meas[k]!) }; if e < best.1 { best = (R, e) }; R += 0.5 }
            p("  corner radius fitted to the left edge: R=\(n(best.0)) sum of squared errors \(n(best.1)) over \(ks.count) rows")
            var rows: [String] = []
            for k in [0, 4, 8, 16, 24, 40] as [Int] {
                let y = top + k * 2 + 1; if y >= H { continue }
                var x = W - 1; while x >= 0 && isYellow(x, y) { x -= 1 }
                rows.append("\(k):\(n(CGFloat(x + 1) / 2))")
            }
            p("  right edge by points below the top (k:x): " + rows.joined(separator: " "))
        }
        win.rootViewController?.presentedViewController?.dismiss(animated: false); await w(0.6)
    }
    exit(0)
} } } } }
