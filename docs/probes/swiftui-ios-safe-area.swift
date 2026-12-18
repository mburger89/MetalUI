// SwiftUI probe: safe areas on iOS and iPadOS (iOS stage 1, 2026-12-05). Evidence for ruling UK-B in
// docs/superpowers/2026-12-05-ios-backend-decisions.md; Task 8's safe-area tests cite arms IOS-A1..A8.
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-safe-area.swift                       # iPhone 18 Pro
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-safe-area.swift "iPad Pro 11-inch (M5)"
//
// One app shows the arms one after another as the whole root view, waits 0.8 s for layout, prints each
// reported view's frame in GLOBAL coordinates (x y w h, points) and three pixels of a window snapshot
// (x = middle; top = y 1, under the status bar; body = y just below the top inset; bottom = y h-1, under
// the home indicator), and then exits 0. Where an arm holds a scroll view, the UIScrollView behind it is
// found and its frame in the window, `adjustedContentInset` and `contentOffset` are printed.
// Portrait, light appearance, no keyboard.
//
// FINDINGS (read before resting a ruling on them):
// - Window insets, portrait: iPhone 18 Pro (402 x 874 pt, 3x) top 62, bottom 34, leading 0, trailing 0;
//   iPad Pro 11-inch (M5) (834 x 1210 pt, 2x, full screen) top 32, bottom 20, leading 0, trailing 0. The
//   window fills the screen; the root view's safeAreaInsets equal the window's.
// - A1. A root `Color` is laid out inside the safe area: iPhone (0, 62, 402, 778), iPad (0, 32, 834, 1158). The
//   pixels under the bars are the window's white (px top, bottom), the colour starts below the top inset.
// - A2. `.ignoresSafeArea()` makes the root fill the window: (0, 0, 402, 874), (0, 0, 834, 1210); every
//   sampled pixel is the colour.
// - A3. A root `VStack { Text; Spacer }` and its Text start at y = 62 (iPad 32) and end at 840 (iPad 1190); the
//   stack is 778 tall (iPad 1158). Nothing is drawn under the bars.
// - A4. `.background(Color.red)` (the ShapeStyle overload, A4a) extends under BOTH bars: top, body and
//   bottom pixels are all red while the stack's frame stays (.., 62, .., 778). `.background { Color.red }`
//   (a view, A4b) stops at the safe area: top and bottom pixels stay white.
// - A5. A root `ScrollView` of 40 44-pt rows: SwiftUI's frame for it is the safe region (0, 62, 402, 778) and
//   row 0 rests at y = 62, but the UIScrollView behind it fills the whole window (0, 0, 402, 874) with
//   `adjustedContentInset` top 62, bottom 34 and contentOffset.y = -62 at rest (iPad 32, 20). So content
//   scrolls under both bars; the rest position is the safe-area top.
// - A6. `.safeAreaInset(edge: .bottom) { 50 pt bar }` around the ScrollView puts the bar at (0, 790, 402, 50),
//   its bottom edge on the bottom safe-area edge (840); iPad (0, 1140, 834, 50) ending at 1190. The scroll
//   view's safe region ends 8 pt above the bar (iPhone height 720: 62..782; iPad 1100: 32..1132), and the
//   UIScrollView's adjustedContentInset bottom is 92 = 34 + 50 + 8 (iPad 78 = 20 + 50 + 8). The default
//   spacing between the scroll content and an inset is therefore 8 pt.
// - A7. `.safeAreaPadding(20)` insets the safe area by 20 on all four edges: a Color child is
//   (20, 82, 362, 738) (iPad (20, 52, 794, 1118)); for a ScrollView the UIScrollView's adjustedContentInset
//   becomes top 82 / bottom 54 (iPad 52 / 40), i.e. safe inset + 20, and the content is 362 wide.
// - A8. `.ignoresSafeArea(edges: .top)` on a child that is NOT at the edge does nothing: the gray and orange
//   frames equal the unmodified control (A8a = A8b: first (0, 62, 402, 100), second (0, 162, 402, 100)).
//   On the child AT the edge (A8c) the child moves up to y = 0 with its 100 pt height, and its sibling stays
//   at y = 162 (the pixels at the top are the child's gray).
//
// RECORDED 2026-12-05, iOS Simulator 27.2 (iPhone 18 Pro, iPad Pro 11-inch (M5)), Xcode 27 / Apple Swift 6.4,
// compiled by docs/probes/ios/run-probe.sh; the two iPhone runs byte-identical, exit 0 each.
//
// OUTPUT, iPhone 18 Pro, verbatim:
//
//   device=iPhone screen=402.0x874.0 scale=3.0
//   window=0.00 0.00 402.00 874.00 window.safeAreaInsets top=62.00 left=0.00 bottom=34.00 right=0.00
//   rootVC.view.safeAreaInsets top=62.00 left=0.00 bottom=34.00 right=0.00
//   === IOS-A1 root Color.red, no modifier
//     color = 0.00 62.00 402.00 778.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//   === IOS-A2 root Color.red.ignoresSafeArea()
//     color = 0.00 0.00 402.00 874.00
//     px top=#ff383c body=#ff383c bottom=#ff383c
//   === IOS-A3 root VStack { Text; Spacer }
//     spacer = 201.00 82.33 0.00 757.67
//     text = 186.83 62.00 28.33 20.33
//     vstack = 186.83 62.00 28.33 778.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A4a VStack .background(Color.red) (shape-style overload)
//     text = 186.83 62.00 28.33 20.33
//     vstack = 186.83 62.00 28.33 778.00
//     px top=#ff383c body=#ff383c bottom=#ff383c
//   === IOS-A4b VStack .background { Color.red } (view overload)
//     fill = 186.83 62.00 28.33 778.00
//     text = 186.83 62.00 28.33 20.33
//     vstack = 186.83 62.00 28.33 778.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//   === IOS-A5 root ScrollView of 40 rows
//     row0 = 0.00 62.00 402.00 44.00
//     scroll = 0.00 62.00 402.00 778.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 402.00 874.00 adjustedContentInset top=62.00 left=0.00 bottom=34.00 right=0.00 contentOffset=0.0,-62.0 contentSize=402.0x1760.0
//   === IOS-A6 ScrollView + safeAreaInset(.bottom) 50 pt bar
//     bar = 0.00 790.00 402.00 50.00
//     row0 = 0.00 62.00 402.00 44.00
//     scroll = 0.00 62.00 402.00 720.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 402.00 874.00 adjustedContentInset top=62.00 left=0.00 bottom=92.00 right=0.00 contentOffset=0.0,-62.0 contentSize=402.0x1760.0
//   === IOS-A7a Color.red .safeAreaPadding(20)
//     color = 20.00 82.00 362.00 738.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A7b ScrollView .safeAreaPadding(20)
//     row0 = 20.00 82.00 362.00 44.00
//     scroll = 20.00 82.00 362.00 738.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 402.00 874.00 adjustedContentInset top=82.00 left=0.00 bottom=54.00 right=0.00 contentOffset=0.0,-82.0 contentSize=362.0x1760.0
//   === IOS-A8a VStack(0){ gray 100; orange 100 .ignoresSafeArea(.top); Spacer } (child not at edge)
//     first = 0.00 62.00 402.00 100.00
//     second = 0.00 162.00 402.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A8b control: the same VStack without the modifier
//     first = 0.00 62.00 402.00 100.00
//     second = 0.00 162.00 402.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A8c the FIRST child (at the edge) .ignoresSafeArea(.top)
//     first = 0.00 0.00 402.00 100.00
//     second = 0.00 162.00 402.00 100.00
//     px top=#8e8e93 body=#8e8e93 bottom=#ffffff
//
// OUTPUT, iPad Pro 11-inch (M5), verbatim:
//
//   device=iPad screen=834.0x1210.0 scale=2.0
//   window=0.00 0.00 834.00 1210.00 window.safeAreaInsets top=32.00 left=0.00 bottom=20.00 right=0.00
//   rootVC.view.safeAreaInsets top=32.00 left=0.00 bottom=20.00 right=0.00
//   === IOS-A1 root Color.red, no modifier
//     color = 0.00 32.00 834.00 1158.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//   === IOS-A2 root Color.red.ignoresSafeArea()
//     color = 0.00 0.00 834.00 1210.00
//     px top=#ff383c body=#ff383c bottom=#ff383c
//   === IOS-A3 root VStack { Text; Spacer }
//     spacer = 417.00 52.50 0.00 1137.50
//     text = 402.75 32.00 28.50 20.50
//     vstack = 402.75 32.00 28.50 1158.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A4a VStack .background(Color.red) (shape-style overload)
//     text = 402.75 32.00 28.50 20.50
//     vstack = 402.75 32.00 28.50 1158.00
//     px top=#ff383c body=#ff383c bottom=#ff383c
//   === IOS-A4b VStack .background { Color.red } (view overload)
//     fill = 402.75 32.00 28.50 1158.00
//     text = 402.75 32.00 28.50 20.50
//     vstack = 402.75 32.00 28.50 1158.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//   === IOS-A5 root ScrollView of 40 rows
//     row0 = 0.00 32.00 834.00 44.00
//     scroll = 0.00 32.00 834.00 1158.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 834.00 1210.00 adjustedContentInset top=32.00 left=0.00 bottom=20.00 right=0.00 contentOffset=0.0,-32.0 contentSize=834.0x1760.0
//   === IOS-A6 ScrollView + safeAreaInset(.bottom) 50 pt bar
//     bar = 0.00 1140.00 834.00 50.00
//     row0 = 0.00 32.00 834.00 44.00
//     scroll = 0.00 32.00 834.00 1100.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 834.00 1210.00 adjustedContentInset top=32.00 left=0.00 bottom=78.00 right=0.00 contentOffset=0.0,-32.0 contentSize=834.0x1760.0
//   === IOS-A7a Color.red .safeAreaPadding(20)
//     color = 20.00 52.00 794.00 1118.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A7b ScrollView .safeAreaPadding(20)
//     row0 = 20.00 52.00 794.00 44.00
//     scroll = 20.00 52.00 794.00 1118.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 834.00 1210.00 adjustedContentInset top=52.00 left=0.00 bottom=40.00 right=0.00 contentOffset=0.0,-52.0 contentSize=794.0x1760.0
//   === IOS-A8a VStack(0){ gray 100; orange 100 .ignoresSafeArea(.top); Spacer } (child not at edge)
//     first = 0.00 32.00 834.00 100.00
//     second = 0.00 132.00 834.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A8b control: the same VStack without the modifier
//     first = 0.00 32.00 834.00 100.00
//     second = 0.00 132.00 834.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A8c the FIRST child (at the edge) .ignoresSafeArea(.top)
//     first = 0.00 0.00 834.00 100.00
//     second = 0.00 132.00 834.00 100.00
//     px top=#8e8e93 body=#8e8e93 bottom=#ffffff
//

// ARMS A8d, A8e, A9a-c (added for Task 8, ruling UK-H) and THE iPHONE AIR's own run. These numbers come from the
// **iPhone Air** simulator (420 x 912 pt, 3x, portrait: insets top 68, bottom 34, leading 0, trailing 0), NOT from the
// iPhone 18 Pro above; Task 8's tests for these arms use the Air's frames. Recorded 2026-12-05, two byte-identical runs,
// `docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-safe-area.swift "iPhone Air"`. Landscape was not run (the harness
// is portrait only), so a leading single-sided arm is not recorded; the rule below is by symmetry.
// - A8d. The LAST child (fixed 100 pt, at the bottom edge) with `.ignoresSafeArea(edges: .bottom)` is placed at y = 812,
//   its bottom at the window's bottom (912), still 100 tall: a child that does not fill the grown rect is anchored to the
//   side it grew toward (A8c: top). A8e: the same modifier on a child that is not at the bottom edge changes nothing.
// - A9a. A root `GeometryReader` is the safe region (0, 68, 420, 810) and reports safeAreaInsets top 68, bottom 34.
// - A9b. A `GeometryReader` inside a full-screen `.ignoresSafeArea()` container is (0, 0, 420, 912) and reports 0 on every
//   edge: the content of an ignoring node sees depth 0 on the ignored edges.
// - A9c. A `GeometryReader` as the second child of a VStack (top 168) reports top 0 and bottom 34 (it touches the bottom line).
// - The Air's A1..A8c lines equal the 18 Pro's with 68/34 in place of 62/34 (A6: bar y 828, scroll 68..820, UIScrollView
//   bottom inset 92; A7b top 88, bottom 54; A8c first (0,0,420,100), second (0,168,..)).
//
// OUTPUT, iPhone Air, verbatim (the whole run):
//
//   device=iPhone screen=420.0x912.0 scale=3.0
//   window=0.00 0.00 420.00 912.00 window.safeAreaInsets top=68.00 left=0.00 bottom=34.00 right=0.00
//   rootVC.view.safeAreaInsets top=68.00 left=0.00 bottom=34.00 right=0.00
//   === IOS-A1 root Color.red, no modifier
//     color = 0.00 68.00 420.00 810.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//   === IOS-A2 root Color.red.ignoresSafeArea()
//     color = 0.00 0.00 420.00 912.00
//     px top=#ff383c body=#ff383c bottom=#ff383c
//   === IOS-A3 root VStack { Text; Spacer }
//     spacer = 210.00 88.33 0.00 789.67
//     text = 195.83 68.00 28.33 20.33
//     vstack = 195.83 68.00 28.33 810.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A4a VStack .background(Color.red) (shape-style overload)
//     text = 195.83 68.00 28.33 20.33
//     vstack = 195.83 68.00 28.33 810.00
//     px top=#ff383c body=#ff383c bottom=#ff383c
//   === IOS-A4b VStack .background { Color.red } (view overload)
//     fill = 195.83 68.00 28.33 810.00
//     text = 195.83 68.00 28.33 20.33
//     vstack = 195.83 68.00 28.33 810.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//   === IOS-A5 root ScrollView of 40 rows
//     row0 = 0.00 68.00 420.00 44.00
//     scroll = 0.00 68.00 420.00 810.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 420.00 912.00 adjustedContentInset top=68.00 left=0.00 bottom=34.00 right=0.00 contentOffset=0.0,-68.0 contentSize=420.0x1760.0
//   === IOS-A6 ScrollView + safeAreaInset(.bottom) 50 pt bar
//     bar = 0.00 828.00 420.00 50.00
//     row0 = 0.00 68.00 420.00 44.00
//     scroll = 0.00 68.00 420.00 752.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 420.00 912.00 adjustedContentInset top=68.00 left=0.00 bottom=92.00 right=0.00 contentOffset=0.0,-68.0 contentSize=420.0x1760.0
//   === IOS-A7a Color.red .safeAreaPadding(20)
//     color = 20.00 88.00 380.00 770.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A7b ScrollView .safeAreaPadding(20)
//     row0 = 20.00 88.00 380.00 44.00
//     scroll = 20.00 88.00 380.00 770.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//     UIScrollView frame=0.00 0.00 420.00 912.00 adjustedContentInset top=88.00 left=0.00 bottom=54.00 right=0.00 contentOffset=0.0,-88.0 contentSize=380.0x1760.0
//   === IOS-A8a VStack(0){ gray 100; orange 100 .ignoresSafeArea(.top); Spacer } (child not at edge)
//     first = 0.00 68.00 420.00 100.00
//     second = 0.00 168.00 420.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A8b control: the same VStack without the modifier
//     first = 0.00 68.00 420.00 100.00
//     second = 0.00 168.00 420.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A8c the FIRST child (at the edge) .ignoresSafeArea(.top)
//     first = 0.00 0.00 420.00 100.00
//     second = 0.00 168.00 420.00 100.00
//     px top=#8e8e93 body=#8e8e93 bottom=#ffffff
//   === IOS-A8d the LAST child (at the bottom edge) .ignoresSafeArea(.bottom)
//     last = 0.00 812.00 420.00 100.00
//     px top=#ffffff body=#ffffff bottom=#8e8e93
//   === IOS-A8e the FIRST child .ignoresSafeArea(.bottom) (not at the bottom edge)
//     first = 0.00 68.00 420.00 100.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//   === IOS-A9a root GeometryReader reports safeAreaInsets
//     reader = 0.00 68.00 420.00 810.00
//     root: size=420.00x810.00 safeAreaInsets top=68.00 leading=0.00 bottom=34.00 trailing=0.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A9b GeometryReader inside a full-screen .ignoresSafeArea() container
//     reader = 0.00 0.00 420.00 912.00
//     inner: size=420.00x912.00 safeAreaInsets top=0.00 leading=0.00 bottom=0.00 trailing=0.00
//     px top=#ffffff body=#ffffff bottom=#ffffff
//   === IOS-A9c GeometryReader as the 2nd child of a VStack (not at the top edge)
//     reader = 0.00 168.00 420.00 710.00
//     second: size=420.00x710.00 safeAreaInsets top=0.00 leading=0.00 bottom=34.00 trailing=0.00
//     px top=#ffffff body=#8e8e93 bottom=#ffffff
//

// ARM A10 (fix round 1 of Task 8; iPhone Air, two byte-identical runs): a root `ScrollView` of 40 rows; row 0 has `.background(Color.red)`
// and `GeometryReader`s in row 0, row 1, the last row and over the whole content report `safeAreaInsets`.
// - A10. Every reader reports 0 on every edge (the scroller passes no scroll-axis safe area to its content; the cross axis is
//   0 in portrait and was not probed in landscape), row 0's red background does NOT go under the status bar (the pixel at y 1
//   is white; the red starts at the safe line, row 0 = (0, 68, 420, 44)), and the UIScrollView behind the scroller fills the
//   window with `adjustedContentInset` top 68, bottom 34: the scroll-axis safe area became the scroller's own content inset.
//
// OUTPUT, iPhone Air, A10 only, verbatim:
//
//   === IOS-A10 root ScrollView: row 0 has .background(Color.red) and readers report safeAreaInsets (does the scroller pass its scroll-axis safe area on?)
//     row0 = 0.00 68.00 420.00 44.00
//     scroll = 0.00 68.00 420.00 810.00
//     content: size=420.00x1716.00 safeAreaInsets top=0.00 leading=0.00 bottom=0.00 trailing=0.00
//     row0: size=420.00x44.00 safeAreaInsets top=0.00 leading=0.00 bottom=0.00 trailing=0.00
//     row1: size=420.00x44.00 safeAreaInsets top=0.00 leading=0.00 bottom=0.00 trailing=0.00
//     rowLast: size=420.00x44.00 safeAreaInsets top=0.00 leading=0.00 bottom=0.00 trailing=0.00
//     px top=#ffffff body=#ff383c bottom=#ffffff
//     UIScrollView frame=0.00 0.00 420.00 912.00 adjustedContentInset top=68.00 left=0.00 bottom=34.00 right=0.00 contentOffset=0.0,-68.0 contentSize=420.0x1716.0
//

import SwiftUI
import UIKit

nonisolated(unsafe) var frames: [String: CGRect] = [:]
nonisolated(unsafe) var notes: [String: String] = [:]

/// Records a GeometryReader's size and `safeAreaInsets` (arms A9).
func note(_ id: String, _ g: GeometryProxy) {
    let i = g.safeAreaInsets
    notes[id] = String(format: "size=%.2fx%.2f safeAreaInsets top=%.2f leading=%.2f bottom=%.2f trailing=%.2f",
                       g.size.width, g.size.height, i.top, i.leading, i.bottom, i.trailing)
}

extension View {
    func rep(_ id: String) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[id] = $0 }
    }
}

func f(_ r: CGRect) -> String {
    String(format: "%.2f %.2f %.2f %.2f", r.minX, r.minY, r.width, r.height)
}
func ins(_ i: UIEdgeInsets) -> String {
    String(format: "top=%.2f left=%.2f bottom=%.2f right=%.2f", i.top, i.left, i.bottom, i.right)
}

@MainActor func theWindow() -> UIWindow? {
    (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first
}

@MainActor func scrollViews(in v: UIView) -> [UIScrollView] {
    var out: [UIScrollView] = []
    if let s = v as? UIScrollView, s.contentSize.height > 0 || s.contentSize.width > 0 { out.append(s) }
    for c in v.subviews { out += scrollViews(in: c) }
    return out
}

@MainActor func snapshot(_ w: UIWindow) -> CGImage? {
    let fmt = UIGraphicsImageRendererFormat()
    fmt.scale = 1
    fmt.preferredRange = .standard
    let img = UIGraphicsImageRenderer(bounds: w.bounds, format: fmt).image { _ in
        w.drawHierarchy(in: w.bounds, afterScreenUpdates: true)
    }
    return img.cgImage
}

func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> String {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
    return String(format: "#%02x%02x%02x", px[0], px[1], px[2])
}

struct Row: View {
    let i: Int
    var body: some View {
        Text("Row \(i)").frame(maxWidth: .infinity).frame(height: 44)
    }
}

struct Arm {
    let id: String
    let title: String
    let scroll: Bool
    let view: AnyView
}

@MainActor func arms() -> [Arm] {
    let rows = { (tag: Bool) in
        VStack(spacing: 0) {
            ForEach(0..<40, id: \.self) { i in
                if i == 0 && tag { Row(i: i).rep("row0") } else { Row(i: i) }
            }
        }
    }
    return [
        Arm(id: "IOS-A1", title: "root Color.red, no modifier", scroll: false,
            view: AnyView(Color.red.rep("color"))),
        Arm(id: "IOS-A2", title: "root Color.red.ignoresSafeArea()", scroll: false,
            view: AnyView(Color.red.rep("color").ignoresSafeArea())),
        Arm(id: "IOS-A3", title: "root VStack { Text; Spacer }", scroll: false,
            view: AnyView(VStack { Text("Top").rep("text"); Spacer().rep("spacer") }.rep("vstack"))),
        Arm(id: "IOS-A4a", title: "VStack .background(Color.red) (shape-style overload)", scroll: false,
            view: AnyView(VStack { Text("Top").rep("text"); Spacer() }.rep("vstack").background(Color.red))),
        Arm(id: "IOS-A4b", title: "VStack .background { Color.red } (view overload)", scroll: false,
            view: AnyView(VStack { Text("Top").rep("text"); Spacer() }.rep("vstack")
                .background { Color.red.rep("fill") })),
        Arm(id: "IOS-A5", title: "root ScrollView of 40 rows", scroll: true,
            view: AnyView(ScrollView { rows(true) }.rep("scroll"))),
        Arm(id: "IOS-A6", title: "ScrollView + safeAreaInset(.bottom) 50 pt bar", scroll: true,
            view: AnyView(ScrollView { rows(true) }.rep("scroll")
                .safeAreaInset(edge: .bottom) { Color.blue.frame(height: 50).rep("bar") })),
        Arm(id: "IOS-A7a", title: "Color.red .safeAreaPadding(20)", scroll: false,
            view: AnyView(Color.red.rep("color").safeAreaPadding(20))),
        Arm(id: "IOS-A7b", title: "ScrollView .safeAreaPadding(20)", scroll: true,
            view: AnyView(ScrollView { rows(true) }.rep("scroll").safeAreaPadding(20))),
        Arm(id: "IOS-A8a", title: "VStack(0){ gray 100; orange 100 .ignoresSafeArea(.top); Spacer } (child not at edge)",
            scroll: false,
            view: AnyView(VStack(spacing: 0) {
                Color.gray.frame(height: 100).rep("first")
                Color.orange.frame(height: 100).rep("second").ignoresSafeArea(edges: .top)
                Spacer()
            })),
        Arm(id: "IOS-A8b", title: "control: the same VStack without the modifier", scroll: false,
            view: AnyView(VStack(spacing: 0) {
                Color.gray.frame(height: 100).rep("first")
                Color.orange.frame(height: 100).rep("second")
                Spacer()
            })),
        Arm(id: "IOS-A8c", title: "the FIRST child (at the edge) .ignoresSafeArea(.top)", scroll: false,
            view: AnyView(VStack(spacing: 0) {
                Color.gray.frame(height: 100).rep("first").ignoresSafeArea(edges: .top)
                Color.orange.frame(height: 100).rep("second")
                Spacer()
            })),
        Arm(id: "IOS-A8d", title: "the LAST child (at the bottom edge) .ignoresSafeArea(.bottom)", scroll: false,
            view: AnyView(VStack(spacing: 0) {
                Spacer()
                Color.gray.frame(height: 100).rep("last").ignoresSafeArea(edges: .bottom)
            })),
        Arm(id: "IOS-A8e", title: "the FIRST child .ignoresSafeArea(.bottom) (not at the bottom edge)", scroll: false,
            view: AnyView(VStack(spacing: 0) {
                Color.gray.frame(height: 100).rep("first").ignoresSafeArea(edges: .bottom)
                Spacer()
            })),
        Arm(id: "IOS-A9a", title: "root GeometryReader reports safeAreaInsets", scroll: false,
            view: AnyView(GeometryReader { g in Color.clear.onAppear { note("root", g) }.frame(width: 10, height: 10) }
                .rep("reader"))),
        Arm(id: "IOS-A9b", title: "GeometryReader inside a full-screen .ignoresSafeArea() container", scroll: false,
            view: AnyView(ZStack { GeometryReader { g in Color.clear.onAppear { note("inner", g) } }.rep("reader") }
                .ignoresSafeArea())),
        Arm(id: "IOS-A10", title: "root ScrollView: row 0 has .background(Color.red) and readers report safeAreaInsets (does the scroller pass its scroll-axis safe area on?)", scroll: true,
            view: AnyView(ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 44).background(Color.red)
                        .overlay { GeometryReader { g in Color.clear.onAppear { note("row0", g) } } }.rep("row0")
                    Color.clear.frame(height: 44)
                        .overlay { GeometryReader { g in Color.clear.onAppear { note("row1", g) } } }
                    ForEach(2..<38, id: \.self) { _ in Color.clear.frame(height: 44) }
                    Color.clear.frame(height: 44).background(Color.blue)
                        .overlay { GeometryReader { g in Color.clear.onAppear { note("rowLast", g) } } }
                }.overlay { GeometryReader { g in Color.clear.onAppear { note("content", g) } } }
            }.rep("scroll"))),
        Arm(id: "IOS-A9c", title: "GeometryReader as the 2nd child of a VStack (not at the top edge)", scroll: false,
            view: AnyView(VStack(spacing: 0) {
                Color.gray.frame(height: 100)
                GeometryReader { g in Color.clear.onAppear { note("second", g) } }.rep("reader")
            })),
    ]
}

@MainActor func report(_ arm: Arm) {
    print("=== \(arm.id) \(arm.title)")
    for k in frames.keys.sorted() { print("  \(k) = \(f(frames[k]!))") }
    for k in notes.keys.sorted() { print("  \(k): \(notes[k]!)") }
    notes = [:]
    guard let w = theWindow() else { print("  no window"); return }
    if let img = snapshot(w) {
        let top = Int(w.safeAreaInsets.top)
        print("  px top=\(pixel(img, img.width / 2, 1)) body=\(pixel(img, img.width / 2, top + 2)) bottom=\(pixel(img, img.width / 2, img.height - 2))")
    }
    if arm.scroll {
        for s in scrollViews(in: w) {
            let fr = s.convert(s.bounds, to: nil)
            print("  UIScrollView frame=\(f(fr)) adjustedContentInset \(ins(s.adjustedContentInset)) contentOffset=\(s.contentOffset.x),\(s.contentOffset.y) contentSize=\(s.contentSize.width)x\(s.contentSize.height)")
        }
    }
}

@main
struct SafeAreaProbe: App {
    var body: some Scene { WindowGroup { Host() } }
}

struct Host: View {
    @State private var index = -1
    private let list = arms()
    var body: some View {
        Group {
            if index >= 0 && index < list.count { list[index].view.id(index) } else { Color.white }
        }
        .task(id: index) {
            if index < 0 {
                try? await Task.sleep(nanoseconds: 800_000_000)
                if let w = theWindow() {
                    print("device=\(UIDevice.current.model) screen=\(UIScreen.main.bounds.width)x\(UIScreen.main.bounds.height) scale=\(UIScreen.main.scale)")
                    print("window=\(f(w.frame)) window.safeAreaInsets \(ins(w.safeAreaInsets))")
                    print("rootVC.view.safeAreaInsets \(ins(w.rootViewController?.view.safeAreaInsets ?? .zero))")
                }
                frames = [:]; index = 0
                return
            }
            try? await Task.sleep(nanoseconds: 800_000_000)
            report(list[index])
            frames = [:]
            if index + 1 < list.count { index += 1 } else { fflush(stdout); exit(0) }
        }
    }
}
