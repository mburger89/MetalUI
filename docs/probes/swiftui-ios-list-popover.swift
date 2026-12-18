// SwiftUI probe: list rows and the popover on iPad (iOS stage 3, 2026-12-17). Evidence for the `UC-` list and popover
// rulings (docs/superpowers/2026-12-17-ios-control-styles-decisions.md).
//
// HOW TO RUN (iOS Simulator; the harness compiles, wraps in an .app, installs, launches):
//
//   docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-list-popover.swift "iPad (A16)"
//
// FINDINGS:
// - IOS-L1 to L3. Every row is 52 points tall at the 17 pt body. `.sidebar` outside a split view is `.insetGrouped`: cells
//   inset 20, text 20 further in. `.plain`: cells edge to edge, text at 20.
// - IOS-L4, L5. In a `NavigationSplitView` sidebar a cell is inset 16 and its text 16 further in (32), 20 more per level
//   (52, 72). A section header is 44 tall. The disclosure chevron is trailing (not in the dump: read from the gallery's
//   `side` page, docs/probes/ios/swiftui-ios-control-gallery.swift, centred 22 points from the cell's trailing edge).
// - The selected sidebar row is a capsule (radius 26) filling its cell in the accent colour with a white label
//   (gallery `side`); a `.plain` or grouped list with no split view selects in systemGray4 (gallery `lists`).
// - IOS-P1 to P5. With no `arrowEdge` the popover sits above its anchor (UIKit arrow direction 2, down); the arrow is 13
//   points and its tip touches the anchor; content is as asked, at least 68 tall; a popover taller than the room beside the
//   anchor is shortened to it (IOS-P5: frame 565.5 tall for 900, arrow included, its bottom at 1172 in the 1180-tall window, so 8 points
//   from the window's bottom edge, measured), never over the anchor. Only the bottom margin is measured: every other frame here is
//   placed by its anchor and clear of its edge (P2 at x 27 and y 112.5, P3 ending at x 792 of 820), so a top, left or right margin is not known.
// - IOS-P6. The outline is a circle of radius 34 to within half a point (34 - sqrt(34^2 - (34 - k)^2) at k = 4, 10, 20 is
//   18, 9.9, 3.0; measured 17.5, 9.5, 3). The arrow itself is glass and falls under the scan's threshold.
//
// RECORDED 2026-12-17, iOS Simulator 27.3, iPad (A16), Xcode 27.3, two runs byte-identical.
//
// OUTPUT, verbatim:
//
//   device=iPad os=27.3 window=820x1180 hclass=2
//   === IOS-L1 List(children:) .sidebar, no split view
//     text Recipes (40,186.75 60.5x20.5)
//     text Daily (40,134.75 37.5x20.5)
//     text Projects (40,82.75 62.5x20.5)
//       ListCollectionViewCell (20,67 780x52) r=0 bg=-
//       _UISystemBackgroundView (20,67 780x52) r=0 bg=-
//       ListCollectionViewCell (20,119 780x52) r=0 bg=-
//       _UISystemBackgroundView (20,119 780x52) r=0 bg=-
//       ListCollectionViewCell (20,171 780x52) r=0 bg=-
//       _UISystemBackgroundView (20,171 780x52) r=0 bg=-
//       _UICollectionViewListSeparatorView (40,118 740x1) r=0 bg=#3C3C43@0.12
//   === IOS-L2 List(children:) .plain
//     text Recipes (20,151.75 60.5x20.5)
//     text Daily (20,99.75 37.5x20.5)
//     text Projects (20,47.75 62.5x20.5)
//       ListCollectionViewCell (0,32 820x52) r=0 bg=-
//       _UISystemBackgroundView (0,32 820x52) r=0 bg=-
//       ListCollectionViewCell (0,84 820x52) r=0 bg=-
//       _UISystemBackgroundView (0,84 820x52) r=0 bg=-
//       ListCollectionViewCell (0,136 820x52) r=0 bg=-
//       _UISystemBackgroundView (0,136 820x52) r=0 bg=-
//       _UICollectionViewListSeparatorView (20,83 780x1) r=0 bg=#3C3C43@0.12
//       _UICollectionViewListSeparatorView (20,187 780x1) r=0 bg=#3C3C43@0.12
//   === IOS-L3 List(children:) .insetGrouped
//     text Recipes (40,186.75 60.5x20.5)
//     text Daily (40,134.75 37.5x20.5)
//     text Projects (40,82.75 62.5x20.5)
//       ListCollectionViewCell (20,67 780x52) r=0 bg=-
//       _UISystemBackgroundView (20,67 780x52) r=0 bg=-
//       ListCollectionViewCell (20,119 780x52) r=0 bg=-
//       _UISystemBackgroundView (20,119 780x52) r=0 bg=-
//       ListCollectionViewCell (20,171 780x52) r=0 bg=-
//       _UISystemBackgroundView (20,171 780x52) r=0 bg=-
//       _UICollectionViewListSeparatorView (40,118 740x1) r=0 bg=#3C3C43@0.12
//   === IOS-L4 List(children:) automatic in a NavigationSplitView sidebar
//     text Recipes (32,205.75 60.5x20.5)
//     text Daily (32,153.75 38.5x20.5)
//     text Projects (32,101.75 62.5x20.5)
//       ListCollectionViewCell (16,86 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,86 288x52) r=0 bg=-
//       ListCollectionViewCell (16,138 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,138 288x52) r=0 bg=-
//       ListCollectionViewCell (16,190 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,190 288x52) r=0 bg=-
//       UIImageView (272.5,42 30.5x24) image=24x18.5 tint=#0088FF
//       _UISplitViewControllerAdaptiveColumnSeparatorVie (0,0 0x1180) r=0 bg=#E7E7E8
//       _UISplitViewControllerAdaptiveColumnSeparatorVie (320,0 0x1180) r=0 bg=#E7E7E8
//   === IOS-L5 sections and nested groups in a NavigationSplitView sidebar
//     text GrandChild (72,363.75 86x20.5)
//     text Child (52,259.75 39x20.5)
//     label A (32,145.75 45.5x20.5)
//       ListCollectionViewCell (16,130 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,130 288x52) r=0 bg=-
//       ListCollectionViewCell (16,192 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,192 288x52) r=0 bg=-
//       ListCollectionViewCell (16,244 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,244 288x52) r=0 bg=-
//       ListCollectionViewCell (16,296 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,296 288x52) r=0 bg=-
//       ListCollectionViewCell (16,348 288x52) r=0 bg=-
//       _UISystemBackgroundView (16,348 288x52) r=0 bg=-
//       ListCollectionViewHeaderFooter (16,86 288x44) r=0 bg=-
//       _UISystemBackgroundView (16,86 288x44) r=0 bg=-
//       UIImageView (272.5,42 30.5x24) image=24x18.5 tint=#0088FF
//       _UISplitViewControllerAdaptiveColumnSeparatorVie (0,0 0x1180) r=0 bg=#E7E7E8
//       _UISplitViewControllerAdaptiveColumnSeparatorVie (320,0 0x1180) r=0 bg=#E7E7E8
//   === IOS-P1 centred, arrowEdge default
//     anchor (382.5,585.75 55x20.5)
//     content (389.75,528.75 39.5x20.5)
//     presented=PresentationHostingController<AnyView> style=7 preferred=68x68
//     arrow=2 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(375.5,505 68x81)
//   === IOS-P2 top leading, arrowEdge .top
//     anchor (60,92 55x20.5)
//     content (27,129.5 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     arrow=1 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(27,112.5 120x81)
//   === IOS-P3 bottom trailing, arrowEdge .bottom
//     anchor (705,1079.5 55x20.5)
//     content (672,1002.5 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     arrow=2 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(672,998.5 120x81)
//   === IOS-P4 centred, arrowEdge .leading
//     anchor (382.5,585.75 55x20.5)
//     content (450.5,566 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     arrow=4 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(437.5,562 133x68)
//   === IOS-P5 centred, 300x900 content
//     anchor (382.5,585.75 55x20.5)
//     content (259.5,445.75 300x900)
//     presented=PresentationHostingController<AnyView> style=7 preferred=300x900
//     arrow=1 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(259.5,606.5 300x565.5)
//   === IOS-P6 outline of a 300x300 popover over yellow
//     frame=(260,616 300x313) arrow=1
//     down 0: none   up 0: 39..260.5
//     down 1: none   up 1: 27..273
//     down 2: none   up 2: 23..277
//     down 4: none   up 4: 17.5..282.5
//     down 6: none   up 6: 14.5..285.5
//     down 8: none   up 8: 12..288
//     down 10: none   up 10: 9.5..290.5
//     down 12: none   up 12: 8..292
//     down 13: 39..261   up 13: 7..293
//     down 14: 27..273   up 14: 6.5..293.5
//     down 15: 23..277   up 15: 5.5..294.5
//     down 17: 17.5..282.5   up 17: 4.5..295.5
//     down 20: 13..287   up 20: 3..297
//     down 25: 8..292   up 25: 1.5..298.5
//     down 30: 4.5..295.5   up 30: 1..299
//     down 35: 2.5..297.5   up 35: 0.5..299.5
//     down 40: 1..299   up 40: 0..300
//     down 45: 0.5..299.5   up 45: 0..300
//     down 50: 0.5..299.5   up 50: 0..300
//     down 60: 0..300   up 60: 0..300
//
// ON THE IPHONE (added 2026-12-17, Task P): iOS Simulator 27.3, iPhone 18 Pro (881DBC81-850A-4260-BF62-3E4FAAC09FF5), Xcode 27.3,
// two runs byte-identical, run with a copy of run-probe.sh that also matches a UDID (the device name repeats). Window 402x874, 3x,
// hclass 1. Two edits were needed for the phone and change nothing on the iPad: `n(_:)` prints a value that is not finite or is
// above 1e9 as a Double (the first phone run trapped in `Int(...)` on the split view's column separator, whose frame is
// 1.8e308 wide on the phone), and IOS-P6 is skipped when the presentation has no popover frame.
// - IOS-L1 to L3. Rows are still 52 tall. The inset is 16, not 20: a `.sidebar` or `.insetGrouped` cell is (16, 370 wide) with its
//   text at 36 (16 + 20) and its separator from 36 to 366; `.plain` cells are edge to edge (402) with the text at 16 and separators
//   from 16. (iPad: 20 and 40; plain text 20.) Text sizes are the same.
// - IOS-L4, L5. A `NavigationSplitView` collapses to a stack on the phone: the sidebar's list does not appear (the root shows the
//   detail), so no row, header or disclosure chevron was measured; the only views left are the navigation bar's two images. These
//   arms cannot be measured on the phone with this probe. The column separator's frame is infinite.
// - IOS-P1 to P5. A `.popover` is not a popover on the phone: `arrowDirection` is the "unknown" value (max UInt), the popover frame
//   0x0, margins zero, the presented controller still style 7 with the same preferred size (68x68, 120x68, 300x900). Content is
//   centred in the window (the 120x60 at (141,421); the 40x20 text at (181.33,440.83); 300x900 at (51,1), not shortened). The
//   sheet's own measurements are in swiftui-ios-popover-compact.swift.
// - IOS-P6. Not run: there is no popover outline on the phone.
//
// OUTPUT ON THE IPHONE, verbatim:
//
//   device=iPhone os=27.3 window=402x874 hclass=1
//   === IOS-L1 List(children:) .sidebar, no split view
//     text Recipes (36,216.83 60.33x20.33)
//     text Daily (36,164.83 37.33x20.33)
//     text Projects (36,112.83 62.33x20.33)
//       ListCollectionViewCell (16,97 370x52) r=0 bg=-
//       _UISystemBackgroundView (16,97 370x52) r=0 bg=-
//       ListCollectionViewCell (16,149 370x52) r=0 bg=-
//       _UISystemBackgroundView (16,149 370x52) r=0 bg=-
//       ListCollectionViewCell (16,201 370x52) r=0 bg=-
//       _UISystemBackgroundView (16,201 370x52) r=0 bg=-
//       _UICollectionViewListSeparatorView (36,148 330x1) r=0 bg=#3C3C43@0.12
//   === IOS-L2 List(children:) .plain
//     text Recipes (16,181.83 60.33x20.33)
//     text Daily (16,129.83 37.33x20.33)
//     text Projects (16,77.83 62.33x20.33)
//       ListCollectionViewCell (0,62 402x52) r=0 bg=-
//       _UISystemBackgroundView (0,62 402x52) r=0 bg=-
//       ListCollectionViewCell (0,114 402x52) r=0 bg=-
//       _UISystemBackgroundView (0,114 402x52) r=0 bg=-
//       ListCollectionViewCell (0,166 402x52) r=0 bg=-
//       _UISystemBackgroundView (0,166 402x52) r=0 bg=-
//       _UICollectionViewListSeparatorView (16,113 370x1) r=0 bg=#3C3C43@0.12
//       _UICollectionViewListSeparatorView (16,217 370x1) r=0 bg=#3C3C43@0.12
//   === IOS-L3 List(children:) .insetGrouped
//     text Recipes (36,216.83 60.33x20.33)
//     text Daily (36,164.83 37.33x20.33)
//     text Projects (36,112.83 62.33x20.33)
//       ListCollectionViewCell (16,97 370x52) r=0 bg=-
//       _UISystemBackgroundView (16,97 370x52) r=0 bg=-
//       ListCollectionViewCell (16,149 370x52) r=0 bg=-
//       _UISystemBackgroundView (16,149 370x52) r=0 bg=-
//       ListCollectionViewCell (16,201 370x52) r=0 bg=-
//       _UISystemBackgroundView (16,201 370x52) r=0 bg=-
//       _UICollectionViewListSeparatorView (36,148 330x1) r=0 bg=#3C3C43@0.12
//   === IOS-L4 List(children:) automatic in a NavigationSplitView sidebar
//       UIImageView (16,70.33 19.67x28) image=17x22 tint=#FFFFFF
//       UIImageView (29.67,72.67 16.33x23) image=12.67x17.33 tint=#0088FF
//       _UISplitViewControllerAdaptiveColumnSeparatorVie (-8.988465674311579e+307,-8.988465674311579e+307 1.7976931348623157e+308x1.7976931348623157e+308) r=0 bg=#E7E7E8
//   === IOS-L5 sections and nested groups in a NavigationSplitView sidebar
//       UIImageView (16,70.33 19.67x28) image=17x22 tint=#FFFFFF
//       UIImageView (29.67,72.67 16.33x23) image=12.67x17.33 tint=#0088FF
//       _UISplitViewControllerAdaptiveColumnSeparatorVie (-8.988465674311579e+307,-8.988465674311579e+307 1.7976931348623157e+308x1.7976931348623157e+308) r=0 bg=#E7E7E8
//   === IOS-P1 centred, arrowEdge default
//     anchor (173.5,440.83 55x20.33)
//     content (181.33,440.83 39.33x20.33)
//     presented=PresentationHostingController<AnyView> style=7 preferred=68x68
//     arrow=18446744073709551615 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(0,0 0x0)
//   === IOS-P2 top leading, arrowEdge .top
//     anchor (60,122 55x20.33)
//     content (141,421 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     arrow=18446744073709551615 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(0,0 0x0)
//   === IOS-P3 bottom trailing, arrowEdge .bottom
//     anchor (287,759.67 55x20.33)
//     content (141,421 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     arrow=18446744073709551615 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(0,0 0x0)
//   === IOS-P4 centred, arrowEdge .leading
//     anchor (173.5,440.83 55x20.33)
//     content (141,421 120x60)
//     presented=PresentationHostingController<AnyView> style=7 preferred=120x68
//     arrow=18446744073709551615 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(0,0 0x0)
//   === IOS-P5 centred, 300x900 content
//     anchor (173.5,440.83 55x20.33)
//     content (51,1 300x900)
//     presented=PresentationHostingController<AnyView> style=7 preferred=300x900
//     arrow=18446744073709551615 margins=UIEdgeInsets(top: 0.0, left: 0.0, bottom: 0.0, right: 0.0) frame=(0,0 0x0)
//   === IOS-P6 outline of a 300x300 popover over yellow
//     P6 not run: the presentation has no popover frame (a sheet in compact width)

import SwiftUI
import UIKit

@MainActor func p(_ s: String) { print(s); fflush(stdout) }
func n(_ v: CGFloat) -> String { if !v.isFinite || abs(v) > 1e9 { return "\(Double(v))" }; let r = (v * 100).rounded() / 100; return r == r.rounded() ? String(Int(r)) : String(Double(r)) }
func rr(_ c: CGRect) -> String { "(\(n(c.minX)),\(n(c.minY)) \(n(c.width))x\(n(c.height)))" }
func hex(_ c: UIColor, _ t: UITraitCollection) -> String {
    var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
    c.resolvedColor(with: t).getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3)
    func h(_ x: CGFloat) -> String { String(format: "%02X", Int((min(max(x, 0), 1) * 255).rounded())) }
    return "#" + h(a.0) + h(a.1) + h(a.2) + (a.3 < 0.999 ? "@" + n(a.3) : "")
}
struct Node: Identifiable, Hashable { var id: String; var children: [Node]? }
let tree = [Node(id: "Projects", children: [Node(id: "Foil", children: nil)]), Node(id: "Daily", children: nil), Node(id: "Recipes", children: nil)]
@MainActor var marks: [(String, CGRect)] = []
struct M: ViewModifier { let k: String; func body(content: Content) -> some View { content.background(GeometryReader { g in Color.clear.onAppear { marks.append((k, g.frame(in: .global))) } }) } }
extension View { func mark(_ k: String) -> some View { modifier(M(k: k)) } }

@MainActor func all(_ v: UIView) -> [UIView] { [v] + v.subviews.flatMap(all) }
@MainActor func w(_ t: Double) async { try? await Task.sleep(nanoseconds: UInt64(t * 1e9)) }

@MainActor func dumpCells(_ root: UIView) {
    for v in all(root) {
        let name = String(describing: type(of: v))
        if v is UICollectionViewCell || name.contains("SeparatorView") || name.contains("BackgroundView") && v.bounds.width > 20 {
            p("    \(name.prefix(48)) \(rr(v.convert(v.bounds, to: nil))) r=\(n(v.layer.cornerRadius)) bg=\(v.backgroundColor.map { hex($0, v.traitCollection) } ?? "-")")
        }
        if let i = v as? UIImageView, i.bounds.width < 40, let c = i.image { p("    UIImageView \(rr(v.convert(v.bounds, to: nil))) image=\(n(c.size.width))x\(n(c.size.height)) tint=\(hex(i.tintColor, v.traitCollection))") }
    }
}

struct L1<S: ListStyle>: View { let style: S; let sel: String?
    var body: some View { List(tree, children: \.children, selection: .constant(sel)) { Text($0.id).mark("text \($0.id)") }.listStyle(style) } }
struct Split: View { var body: some View { NavigationSplitView(columnVisibility: .constant(.all)) {
    List(tree, children: \.children, selection: .constant("Daily" as String?)) { Text($0.id).mark("text \($0.id)") } } detail: { Text("Detail") }.navigationSplitViewStyle(.balanced) } }
struct SplitSections: View { var body: some View { NavigationSplitView(columnVisibility: .constant(.all)) {
    List(selection: .constant("a" as String?)) { Section("Favourites") { Label("A", systemImage: "doc").tag("a").mark("label A") }; DisclosureGroup("Group", isExpanded: .constant(true)) { Text("Child").tag("c").mark("text Child"); DisclosureGroup("Deep", isExpanded: .constant(true)) { Text("GrandChild").mark("text GrandChild") } } } } detail: { Text("Detail") }.navigationSplitViewStyle(.balanced) } }
struct Pop: View { let edge: Edge?; let align: Alignment; let big: Bool
    @State var show = false
    var body: some View {
        Color.white.overlay(alignment: align) {
            Button("Anchor") {}.mark("anchor").popover(isPresented: $show, arrowEdge: edge ?? .top) {
                Color.clear.frame(width: big ? 300 : 120, height: big ? 900 : 60).mark("content") }.padding(60)
        }.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { show = true } }
    } }
struct PopNoEdge: View { @State var show = false
    var body: some View { Color.white.overlay { Button("Anchor") {}.mark("anchor").popover(isPresented: $show) { Text("Body").mark("content") } }.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { show = true } } } }

@main struct Probe: App { var body: some Scene { WindowGroup { Color.white.onAppear { Task { @MainActor in
    await w(0.8)
    let win = (UIApplication.shared.connectedScenes.first as! UIWindowScene).windows.first!
    p("device=\(UIDevice.current.model) os=\(UIDevice.current.systemVersion) window=\(n(win.bounds.width))x\(n(win.bounds.height)) hclass=\(win.traitCollection.horizontalSizeClass.rawValue)")
    @MainActor func show(_ name: String, _ v: some View) async {
        marks = []; win.rootViewController = UIHostingController(rootView: v); await w(1.2)
        p("=== \(name)")
        for m in marks { p("  \(m.0) \(rr(m.1))") }
    }
    await show("IOS-L1 List(children:) .sidebar, no split view", L1(style: .sidebar, sel: "Daily")); dumpCells(win)
    await show("IOS-L2 List(children:) .plain", L1(style: .plain, sel: "Daily")); dumpCells(win)
    await show("IOS-L3 List(children:) .insetGrouped", L1(style: .insetGrouped, sel: "Daily")); dumpCells(win)
    await show("IOS-L4 List(children:) automatic in a NavigationSplitView sidebar", Split()); dumpCells(win)
    await show("IOS-L5 sections and nested groups in a NavigationSplitView sidebar", SplitSections()); dumpCells(win)
    for (nm, v) in [("IOS-P1 centred, arrowEdge default", AnyView(PopNoEdge())), ("IOS-P2 top leading, arrowEdge .top", AnyView(Pop(edge: .top, align: .topLeading, big: false))), ("IOS-P3 bottom trailing, arrowEdge .bottom", AnyView(Pop(edge: .bottom, align: .bottomTrailing, big: false))), ("IOS-P4 centred, arrowEdge .leading", AnyView(Pop(edge: .leading, align: .center, big: false))), ("IOS-P5 centred, 300x900 content", AnyView(Pop(edge: .top, align: .center, big: true)))] {
        await show(nm, v)
        let pc = win.rootViewController?.presentedViewController
        p("  presented=\(pc.map { String(describing: type(of: $0)).prefix(40) } ?? "nil") style=\(pc?.modalPresentationStyle.rawValue ?? -1) preferred=\(pc.map { "\(n($0.preferredContentSize.width))x\(n($0.preferredContentSize.height))" } ?? "-")")
        if let pop = pc?.popoverPresentationController { p("  arrow=\(pop.arrowDirection.rawValue) margins=\(pop.popoverLayoutMargins) frame=\(rr(pop.frameOfPresentedViewInContainerView))") }
        pc?.dismiss(animated: false); await w(0.5)
    }
    // IOS-P6: the bubble's outline, scanned over a yellow root (blue channel 0 outside the bubble).
    struct Yellow: View { @State var show = false; let edge: Edge
        var body: some View { Color(red: 1, green: 1, blue: 0).ignoresSafeArea().overlay { Color.clear.frame(width: 40, height: 40).popover(isPresented: $show, arrowEdge: edge) { Color.white.frame(width: 300, height: 300) } }.onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { show = true } } } }
    await show("IOS-P6 outline of a 300x300 popover over yellow", Yellow(edge: .top))
    if let pop = win.rootViewController?.presentedViewController?.popoverPresentationController, !pop.frameOfPresentedViewInContainerView.isEmpty {
        let b = pop.frameOfPresentedViewInContainerView
        let f = UIGraphicsImageRendererFormat(); f.scale = 2; f.opaque = true; f.preferredRange = .standard
        let img = UIGraphicsImageRenderer(bounds: win.bounds, format: f).image { _ in win.drawHierarchy(in: win.bounds, afterScreenUpdates: false) }
        let cg = img.cgImage!; var px = [UInt8](repeating: 0, count: 4 * cg.width * cg.height)
        let c = CGContext(data: &px, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 4 * cg.width, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        func run(_ y: CGFloat) -> String {
            let row = Int(y * 2) * cg.width; let hit = (0..<cg.width).filter { px[4 * (row + $0) + 2] > 128 }
            return hit.isEmpty ? "none" : "\(n(CGFloat(hit.first!) / 2 - b.minX))..\(n(CGFloat(hit.last! + 1) / 2 - b.minX))"
        }
        p("  frame=\(rr(b)) arrow=\(pop.arrowDirection.rawValue)")
        for k in [0, 1, 2, 4, 6, 8, 10, 12, 13, 14, 15, 17, 20, 25, 30, 35, 40, 45, 50, 60] as [CGFloat] { p("  down \(n(k)): \(run(b.minY + k))   up \(n(k)): \(run(b.maxY - k - 0.5))") }
    }
    if win.rootViewController?.presentedViewController?.popoverPresentationController?.frameOfPresentedViewInContainerView.isEmpty ?? true { p("  P6 not run: the presentation has no popover frame (a sheet in compact width)") }
    exit(0)
} } } } }
