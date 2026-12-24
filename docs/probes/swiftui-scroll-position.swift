// SwiftUI probe: pinned section headers/footers of LazyVStack/LazyHStack, `scrollPosition(id:anchor:)` with
// `scrollTargetLayout()`, an animated `scrollTo`, `@Bindable`, and `ScrollView([.horizontal, .vertical])`, for item
// R3-4 (docs/superpowers/2026-10-31-scroll-position-decisions.md, rulings SP-...).
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-scroll-position.swift
//
// `/usr/bin/swift` is Apple's toolchain; a swift.org toolchain's JIT fails on SwiftUI symbols.
//
// METHOD. Each arm hosts the view in a 200x200 borderless NSWindow behind a ScrollView. A header or footer is an
// `NSViewRepresentable` marker whose NSView frame is read back in the NSScrollView's space after the clip view is
// scrolled with AppKit (`GeometryReader.onChange` never fires headless, the broken control of
// swiftui-lazy-containers.swift H0). A marker that is not attached to a window is printed `gone`. Every pinned arm has
// an UNPINNED CONTROL (same content, no `pinnedViews`) that must differ.
//
// RECORDED 2026-10-31 by the R3-4 session (scroll extras and @Bindable), macOS 27.2, Apple Swift 6.4.2
// (swiftlang-6.4.2.1.9), screen state not controlled (it may have been locked). Run several times, exit 0, identical stdout in the V, W, H, O, X, A and B arms.
//
// THE READING (each line names the arm; the figures are in WHOLE STDOUT below).
// 1. PINNED HEADERS. With pinnedViews [.sectionHeaders, .sectionFooters] header 0 sits at the viewport's leading
//    edge at offsets 100 and 230 (V1: 0), where the unpinned control reads the scrolled place (V0: -100, -230):
//    the pair separates pinned from unpinned. A LazyHStack does the same on its axis (H1 100: 0 against H0 -100).
// 2. NO PUSH-OFF. A pinned header is not pushed by its section's end or by the next header: header 0 stays at 0
//    through offset 229 of a 230-point section (O: 0 ... 0 at 190, 200, 210, 220, 225, 229) while header 1
//    slides under or over it (130, 40, 30, 20, 10, 5, 1), and at 230 it is gone. The next header overlaps it
//    for the last 30 points. (MetalUI's ruling SP-G follows this reading.)
// 3. WINDOWED. 3 sections of 2000 rows, offset 30000: 20 of 6000 rows built and header 0 pinned (W1).
// 4. UNPROVEN HERE (kept visible, as swiftui-lazy-containers.swift kept H0). The markers of a pinned view read a
//    stale place once its section is no longer the first (V1 offset 300: headers -330 -330, where the pinned
//    header 1 must read 0): the AppKit view backing a pinned header is not moved with the pin, so V1 proves
//    header 0 only, and the footers of later sections read off screen (V1 footers 210, 220, 205). Pinned footers
//    of the FIRST section are shown at the trailing edge (V1 offset 0: footer 0 at 170 where the control has no
//    footer on screen); the rest is ruled by symmetry with the header (SP-G).
// 5. scrollPosition(id:anchor:), P and X arms: UNMEASURABLE HEADLESS. A programmatic scroll of the clip view
//    (and a synthesized wheel event) left the binding nil and the body never re-ran (P0 ... P4), and a button
//    writing the binding scrolled nothing (X: clip y 0, row 50 would be 1000) - the broken instrument of
//    swiftui-lifecycle.swift ("scrollTo is a broken instrument headless"), here for the position binding. No
//    claim about which id SwiftUI reports at a partly visible row or what the anchor selects is made; MetalUI's
//    SP-A is documentation-based and marked so.
// 6. withAnimation { proxy.scrollTo }, A arms: UNMEASURABLE HEADLESS for the same reason (A1 and the plain
//    control A0 both leave the clip view at 0). SP-F is ruled from SwiftUI's documented behaviour.
// 7. @Bindable, B arms: Bindable(model).name is a Binding<String> that writes through to the observable
//    (B1 "b"), and += composes (B2 2).
// 8. ScrollView([.horizontal, .vertical]) is not probed: MetalUI's ScrollAxis is a closed enum and two-axis
//    scrolling is carried (SP-K).
//
// 9. SC ARMS, RECORDED 2026-11-29 by the record 452 session (`SP-P`), macOS 27.2, Apple Swift 6.4.2, a titled
//    window made key and a `.regular` activation policy (the P and X arms above ran as an accessory app with a
//    borderless window and saw nothing: THAT was the instrument, not SwiftUI). Sources that DID update the binding:
//    `NSScrollView.pageDown`/`pageUp` (a keyboard scroll) and the legacy scroller's knob dragged with posted mouse events
//    (`NSApp.postEvent` of the drag and the release, then `sendEvent` of the press, whose tracking loop consumes
//    them). Sources that did NOT: `ScrollViewProxy.scrollTo` (SC4: the offset moves, the binding keeps its old value), a
//    clip view moved by `scroll(to:)`, and a wheel event posted to the app (not delivered at all, SC5).
// 10. THE RULE (SC2, SC3, SC1). The reported target is the one whose ANCHOR POINT (`start + f * length`, f = the anchor's
//    y: 0 for no anchor and `.top`, .5, 1) is nearest the viewport's anchor point (`offset + f * viewport`). With
//    targets of 60 140 20 100 100 110 500 500 and no anchor the id changes at 30 130 210 270 370 475 780 (SC2:
//    33 -> 1, 139 -> 2, 212 -> 3, 277 -> 4, 375 -> 5, 481 -> 6, 783 -> 7), which are the midpoints of the targets, not their
//    ends; `.center` and `.bottom` change at the midpoints of the anchor points (SC2). So a half-scrolled row leads
//    once it is half gone, which the old MetalUI rule (the first target whose end is past the leading edge) did not do.
// 11. THE BOTTOM EDGE (SC1). At the end of the content (offset 329 of 530 in 200) with the short last target of 30:
//    no anchor and `.top` read 3, `.center` 4, `.bottom` 5, eager and lazy alike. A last target that cannot reach the
//    leading edge is therefore NOT the position of a leading anchor in SwiftUI either (MetalUI read the same at the
//    end; only its mid-list transitions differed).
// 12. WRITES (SC4). A binding written to 5 (the short last target) scrolls to the end (329) and the id STAYS 5, though
//    the rule would read 3; the next keyboard scroll (pageUp, offset 138) reads 1 by the rule. A written 4 or 3 stay as
//    written. `ScrollViewProxy.scrollTo(5)` did not change the binding at all (nil stays nil): whether a real user
//    session differs is not measured, so MetalUI keeps reporting where a `scrollTo` lands (`SP-C`) and records the
//    difference as carried (`SP-P`).
//
// 13. AP ARMS, RECORDED 2026-12-23 by the record 523 session (`SP-S`), macOS 27.2, screen unlocked, argument `AP`, a titled key
//    window, run twice with identical output outside the `pageUp` lines (the page is animated, so which ids it passes
//    varies). A default anchor's own moves write NOTHING: not at appearance, not on appends at a held end, not on a
//    resize or a removal there. A keyboard page does write. STDOUT of the first run is below, after the older arms'.
//
// WHOLE STDOUT (lines starting with // are this comment; run time about 40 seconds before the SC arms, about 8 minutes with them):
//
//   === V: LazyVStack in a 200x200 ScrollView; 3 sections of header 30 + 10 rows of 20 + footer 30 = 260 each (780)
//       per offset: (leading edge of every attached marker, a/b when two instances; gone = none)
//   V1 pinnedViews [.sectionHeaders, .sectionFooters]
//      offset 0: headers 0 gone gone | footers 170 gone gone
//      offset 100: headers 0 160 gone | footers 130 210 gone
//      offset 230: headers 0 30 gone | footers 0 220 gone
//      offset 245: headers 0 15 gone | footers -15 205 gone
//      offset 250: headers 0 10 gone | footers -20 220 gone
//      offset 260: headers -290 0 gone | footers -30 210 gone
//      offset 300: headers -330 -330 gone | footers -70 190 gone
//      offset 500: headers -530 -530 20 | footers -270 -10 210
//      offset 580: headers -610 -610 -610 | footers -350 -90 170
//   V0 control, no pinnedViews
//      offset 0: headers 0 gone gone | footers gone gone gone
//      offset 100: headers -100 160 gone | footers 130 gone gone
//      offset 230: headers -230 30 gone | footers 0 gone gone
//      offset 245: headers -245 15 gone | footers -15 gone gone
//      offset 250: headers -250 10 gone | footers -20 gone gone
//      offset 260: headers -260 0 gone | footers -30 gone gone
//      offset 300: headers -300 -40 gone | footers -70 190 gone
//      offset 500: headers -500 -240 20 | footers -270 -10 gone
//      offset 580: headers -580 -320 -60 | footers -350 -90 170
//   === W: windowing with pinned headers: 3 sections of 2000 rows, pinnedViews [.sectionHeaders], scrolled to 30000
//   W1 rows built 20 of 6000; header 0 0 header 1 gone header 2 gone
//   === H: LazyHStack, horizontal ScrollView, 3 sections of header 30 + 10 columns of 20 + footer 30
//   H1 pinnedViews [.sectionHeaders]
//      offset 0: headers 0 gone gone
//      offset 100: headers 0 160 gone
//      offset 300: headers -330 -330 gone
//   H0 control
//      offset 0: headers 0 gone gone
//      offset 100: headers -100 160 gone
//      offset 300: headers -300 -40 gone
//   === O: where does a pinned header go at the end of its section? 3 sections of header 30 + 10 rows of 20 (230 each), headers only pinned
//      offset 0: headers 0 gone gone
//      offset 100: headers 0 130 gone
//      offset 190: headers 0 40 gone
//      offset 200: headers 0 30 gone
//      offset 210: headers 0 20 gone
//      offset 220: headers 0 10 gone
//      offset 225: headers 0 5 gone
//      offset 229: headers 0 1 gone
//      offset 230: headers -260 0 gone
//      offset 231: headers -261 -1 gone
//      offset 240: headers -270 -10 gone
//   === P: scrollPosition(id:anchor:) with scrollTargetLayout (LazyVStack of 100 rows of 20 in 200x200)
//   P1 no anchor: at 300 body ran with ids [] (initial ["nil"])
//   P1 no anchor: at 310 body ran with ids [] (initial ["nil"])
//   P1 no anchor: at 330 body ran with ids [] (initial ["nil"])
//   P2 anchor .top: at 300 body ran with ids [] (initial ["nil"])
//   P2 anchor .top: at 310 body ran with ids [] (initial ["nil"])
//   P2 anchor .top: at 330 body ran with ids [] (initial ["nil"])
//   P3 anchor .bottom: at 300 body ran with ids [] (initial ["nil"])
//   P3 anchor .bottom: at 310 body ran with ids [] (initial ["nil"])
//   P3 anchor .bottom: at 330 body ran with ids [] (initial ["nil"])
//   P4 anchor .center: at 300 body ran with ids [] (initial ["nil"])
//   P4 anchor .center: at 310 body ran with ids [] (initial ["nil"])
//   P4 anchor .center: at 330 body ran with ids [] (initial ["nil"])
//   P0 control, no scrollTargetLayout: at 300 body ran with ids [] (initial ["nil"])
//   P0 control, no scrollTargetLayout: at 310 body ran with ids [] (initial ["nil"])
//   P0 control, no scrollTargetLayout: at 330 body ran with ids [] (initial ["nil"])
//   === X: writing the binding scrolls (P5)
//   P5 before: clip y 0
//   P5 after write id = 50 (button pressed: true): clip y 0 (row 50 top = 1000 if the binding scrolls to it)
//   === A: withAnimation { proxy.scrollTo(50, anchor: .top) }
//   A1 animated (linear 1s) pressed true: clip y samples every 0.2s ["0", "0", "0", "0", "0", "0"]
//   A0 control, plain pressed true: clip y samples every 0.2s ["0", "0", "0", "0", "0", "0"]
//   === B: @Bindable
//   B1 Bindable(m).name type Binding<String> wrote through: b
//   B2 count after += 1: 2
//   === SC1: five targets of 100 and a last of 30 in 200 (content 530, travel 329), the id at the end of the content
//   SC1 eager anchor nil: pageDown to the end (offset:id) 329:3; pageUp to the top 0:0
//   SC1 eager anchor .top: pageDown to the end (offset:id) 329:3; pageUp to the top 0:0
//   SC1 eager anchor .center: pageDown to the end (offset:id) 329:4; pageUp to the top 0:1
//   SC1 eager anchor .bottom: pageDown to the end (offset:id) 329:5; pageUp to the top 0:1
//   SC1 lazy  anchor nil: pageDown to the end (offset:id) 329:3; pageUp to the top 0:0
//   SC1 lazy  anchor .top: pageDown to the end (offset:id) 329:3; pageUp to the top 0:0
//   SC1 lazy  anchor .center: pageDown to the end (offset:id) 329:4; pageUp to the top 0:1
//   SC1 lazy  anchor .bottom: pageDown to the end (offset:id) 329:5; pageUp to the top 0:1
//   === SC4: scrollTo, a binding write and the clip view, each from the top, then the id (offset:id), anchor nil, eager
//   SC4 initial: 0:nil
//   SC4 proxy.scrollTo(5) from the top: 329:nil
//   SC4 proxy.scrollTo(5, anchor: .top): 329:nil
//   SC4 clip view scrolled to 150 (AppKit, no scroll event): 150:nil
//   SC4 pageUp: 0:0
//   SC4 binding = 5 (last target, cannot reach the top): 329:5
//   SC4 pageUp from there: 138:1
//   SC4 binding = 4: 299:4
//   SC4 binding = 3: 299:3
//   === SC5: the sources, eager, anchor nil, five of 100 and a last of 30: id after each (offset:id)
//   SC5 pageDown (keyboard Page Down): 191:2
//   SC5 pageDown again: 329:3
//   SC5 pageUp: 138:1
//   SC5 wheel event posted (-150): not delivered headless, offset unchanged: 138:1
//   SC5 scroller knob dragged by 60 points: 170:2
//   SC5 scroller knob dragged by 30 more: 255:3
//   === SC2/SC3: targets of 60 140 20 100 100 110 500 500, the scroller knob dragged 1 point at a time from the top: where the id changes (offset:id)
//   SC2 anchor nil: 0:nil 8:0 33:1 139:2 212:3 277:4 375:5 481:6 783:7
//   SC2 anchor .center: 0:nil 8:1 73:2 147:3 220:4 326:5 530:6 938:7
//   SC2 anchor .bottom: 0:nil 8:1 16:2 73:3 171:4 277:5 587:6
//   DONE
//
// WHOLE STDOUT of the AP arms (`/usr/bin/swift docs/probes/swiftui-scroll-position.swift AP`):
//
//   === AP: 200 rows of 11 pt text in a 300x200 ScrollView, defaultScrollAnchor(.bottom); (offset/content height, last row's bottom in the content) id [writes since the step before]
//   AP lazy  anchor .bottom start: offset 2600/2800 rows 200 id nil writes []
//   AP lazy  anchor .bottom append 20: offset 2880/3080 rows 220 id nil writes []
//   AP lazy  anchor .bottom append 20: offset 3160/3360 rows 240 id nil writes []
//   AP lazy  anchor .bottom append 20: offset 3440/3640 rows 260 id nil writes []
//   AP lazy  anchor .bottom append 1: offset 3454/3654 rows 261 id nil writes []
//   AP lazy  anchor .bottom pageUp (keyboard): offset 3264/3654 rows 261 id 246 writes ["260", "260", "259", "257", "256", "254", "252", "250", "249", "247", "246"]
//   AP lazy  anchor .bottom append 20 away from the end: offset 3264/3934 rows 281 id 246 writes []
//   AP lazy  anchor .bottom paged back to the end: offset 3734/3934 rows 281 (id and writes vary with the animation, not recorded)
//   AP lazy  anchor .bottom append 20 held at the end: offset 3734/4214 rows 301 id unchanged writes []
//   AP lazy  anchor .bottom append 20 held at the end: offset 3734/4494 rows 321 id unchanged writes []
//   AP lazy  anchor .bottom viewport height 150 while held: offset 3784/4494 rows 321 id unchanged writes []
//   AP lazy  anchor .bottom remove the last 10 while held: offset 3784/4354 rows 311 id unchanged writes []
//   AP lazy  anchor .top start: offset 2600/2800 rows 200 id nil writes []
//   AP lazy  anchor .top append 20: offset 2880/3080 rows 220 id nil writes []
//   AP lazy  anchor .top append 20: offset 3160/3360 rows 240 id nil writes []
//   AP lazy  anchor .top append 20: offset 3440/3640 rows 260 id nil writes []
//   AP lazy  anchor .top append 1: offset 3454/3654 rows 261 id nil writes []
//   AP lazy  anchor .top pageUp (keyboard): offset 3264/3654 rows 261 id 233 writes ["246", "245", "243", "241", "240", "238", "236", "235", "234", "233"]
//   AP lazy  anchor .top append 20 away from the end: offset 3264/3934 rows 281 id 233 writes []
//   AP lazy  anchor .top paged back to the end: offset 3734/3934 rows 281 (id and writes vary with the animation, not recorded)
//   AP lazy  anchor .top append 20 held at the end: offset 3734/4214 rows 301 id unchanged writes []
//   AP lazy  anchor .top append 20 held at the end: offset 3734/4494 rows 321 id unchanged writes []
//   AP lazy  anchor .top viewport height 150 while held: offset 3738/4494 rows 321 id unchanged writes []
//   AP lazy  anchor .top remove the last 10 while held: offset 3738/4354 rows 311 id unchanged writes []
//   AP lazy  anchor nil start: offset 2600/2800 rows 200 id nil writes []
//   AP lazy  anchor nil append 20: offset 2880/3080 rows 220 id nil writes []
//   AP lazy  anchor nil append 20: offset 3160/3360 rows 240 id nil writes []
//   AP lazy  anchor nil append 20: offset 3440/3640 rows 260 id nil writes []
//   AP lazy  anchor nil append 1: offset 3454/3654 rows 261 id nil writes []
//   AP lazy  anchor nil pageUp (keyboard): offset 3264/3654 rows 261 id 233 writes ["246", "245", "244", "243", "240", "239", "237", "236", "234", "233"]
//   AP lazy  anchor nil append 20 away from the end: offset 3264/3934 rows 281 id 233 writes []
//   AP lazy  anchor nil paged back to the end: offset 3734/3934 rows 281 (id and writes vary with the animation, not recorded)
//   AP lazy  anchor nil append 20 held at the end: offset 3734/4214 rows 301 id unchanged writes []
//   AP lazy  anchor nil append 20 held at the end: offset 3734/4494 rows 321 id unchanged writes []
//   AP lazy  anchor nil viewport height 150 while held: offset 3724/4494 rows 321 id unchanged writes []
//   AP lazy  anchor nil remove the last 10 while held: offset 3724/4354 rows 311 id unchanged writes []
//   AP eager anchor .bottom start: offset 2600/2800 rows 200 id nil writes []
//   AP eager anchor .bottom append 20: offset 2880/3080 rows 220 id nil writes []
//   AP eager anchor .bottom append 20: offset 3160/3360 rows 240 id nil writes []
//   AP eager anchor .bottom append 20: offset 3440/3640 rows 260 id nil writes []
//   AP eager anchor .bottom append 1: offset 3454/3654 rows 261 id nil writes []
//   AP eager anchor .bottom pageUp (keyboard): offset 3264/3654 rows 261 id 246 writes ["260", "259", "258", "257", "255", "254", "252", "250", "248", "247", "246"]
//   AP eager anchor .bottom append 20 away from the end: offset 3264/3934 rows 281 id 246 writes []
//   AP eager anchor .bottom paged back to the end: offset 3734/3934 rows 281 (id and writes vary with the animation, not recorded)
//   AP eager anchor .bottom append 20 held at the end: offset 4014/4214 rows 301 id unchanged writes []
//   AP eager anchor .bottom append 20 held at the end: offset 4294/4494 rows 321 id unchanged writes []
//   AP eager anchor .bottom viewport height 150 while held: offset 4294/4494 rows 321 id unchanged writes []
//   AP eager anchor .bottom remove the last 10 while held: offset 4204/4354 rows 311 id unchanged writes []
//   AP eager anchor .top start: offset 2600/2800 rows 200 id nil writes []
//   AP eager anchor .top append 20: offset 2880/3080 rows 220 id nil writes []
//   AP eager anchor .top append 20: offset 3160/3360 rows 240 id nil writes []
//   AP eager anchor .top append 20: offset 3440/3640 rows 260 id nil writes []
//   AP eager anchor .top append 1: offset 3454/3654 rows 261 id nil writes []
//   AP eager anchor .top pageUp (keyboard): offset 3264/3654 rows 261 id 233 writes ["247", "246", "245", "243", "242", "240", "238", "236", "235", "234", "233"]
//   AP eager anchor .top append 20 away from the end: offset 3264/3934 rows 281 id 233 writes []
//   AP eager anchor .top paged back to the end: offset 3734/3934 rows 281 (id and writes vary with the animation, not recorded)
//   AP eager anchor .top append 20 held at the end: offset 4014/4214 rows 301 id unchanged writes []
//   AP eager anchor .top append 20 held at the end: offset 4294/4494 rows 321 id unchanged writes []
//   AP eager anchor .top viewport height 150 while held: offset 4294/4494 rows 321 id unchanged writes []
//   AP eager anchor .top remove the last 10 while held: offset 4204/4354 rows 311 id unchanged writes []
//   AP eager anchor nil start: offset 2600/2800 rows 200 id nil writes []
//   AP eager anchor nil append 20: offset 2880/3080 rows 220 id nil writes []
//   AP eager anchor nil append 20: offset 3160/3360 rows 240 id nil writes []
//   AP eager anchor nil append 20: offset 3440/3640 rows 260 id nil writes []
//   AP eager anchor nil append 1: offset 3454/3654 rows 261 id nil writes []
//   AP eager anchor nil pageUp (keyboard): offset 3264/3654 rows 261 id 233 writes ["246", "245", "244", "243", "241", "239", "237", "236", "234", "233"]
//   AP eager anchor nil append 20 away from the end: offset 3264/3934 rows 281 id 233 writes []
//   AP eager anchor nil paged back to the end: offset 3734/3934 rows 281 (id and writes vary with the animation, not recorded)
//   AP eager anchor nil append 20 held at the end: offset 4014/4214 rows 301 id unchanged writes []
//   AP eager anchor nil append 20 held at the end: offset 4294/4494 rows 321 id unchanged writes []
//   AP eager anchor nil viewport height 150 while held: offset 4294/4494 rows 321 id unchanged writes []
//   AP eager anchor nil remove the last 10 while held: offset 4204/4354 rows 311 id unchanged writes []
//   DONE
//
import SwiftUI
import AppKit
import Observation

@Observable final class Model { var name = "a"; var count = 1 }

nonisolated(unsafe) var markers: [String: [NSView]] = [:]
nonisolated(unsafe) var built = Set<Int>()
nonisolated(unsafe) var positionLog: [String] = []

struct Mark: NSViewRepresentable {
    let name: String
    func makeNSView(context: Context) -> NSView {
        let v = NSView(); markers[name, default: []].append(v); return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
struct Row: View {
    let i: Int
    var body: some View {
        built.insert(i)
        return SwiftUI.Color(red: 0.5, green: 0.5, blue: 0.5).frame(height: 20)
    }
}
struct HCol: View {
    let i: Int
    var body: some View {
        built.insert(i)
        return SwiftUI.Color(red: 0.5, green: 0.5, blue: 0.5).frame(width: 20)
    }
}
func hdrColor(_ s: Int) -> SwiftUI.Color { [SwiftUI.Color(red: 1, green: 0, blue: 0), SwiftUI.Color(red: 1, green: 0.5, blue: 0), SwiftUI.Color(red: 1, green: 1, blue: 0)][s] }
func ftrColor(_ s: Int) -> SwiftUI.Color { [SwiftUI.Color(red: 0, green: 0, blue: 1), SwiftUI.Color(red: 0, green: 1, blue: 1), SwiftUI.Color(red: 1, green: 0, blue: 1)][s] }
@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    if let s = view as? NSScrollView { found.append(s) }
    for sub in view.subviews { found += scrollViews(in: sub) }
    return found
}
@MainActor func host<V: View>(_ v: V) -> (NSWindow, NSHostingView<V>) {
    let h = NSHostingView(rootView: v)
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = h
    win.orderFrontRegardless()
    spin(0.3)
    return (win, h)
}
@MainActor func scroll(_ h: NSView, x: CGFloat = 0, y: CGFloat = 0) {
    guard let s = scrollViews(in: h).first else { print("   (no NSScrollView)"); return }
    // Three moves (target, one point past, target) so pinned views, which lag a large jump, settle on the target.
    for (dx, dy) in [(0, 0), (1, 1), (0, 0)] as [(CGFloat, CGFloat)] {
        s.contentView.scroll(to: NSPoint(x: x + dx, y: y + dy))
        s.reflectScrolledClipView(s.contentView)
        spin(0.3)
    }
}
/// Paints the hosted view and returns, for the column / row through its middle, the spans of each named colour.
@MainActor func spans(_ h: NSView, horizontal: Bool = false) -> String {
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { return "no bitmap" }
    h.cacheDisplay(in: h.bounds, to: rep)
    func name(_ x: Int, _ y: Int) -> String {
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return "?" }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.12 }
        if near(r, 1) && near(g, 0) && near(b, 0) { return "H0" }
        if near(r, 1) && near(g, 0.5) && near(b, 0) { return "H1" }
        if near(r, 1) && near(g, 1) && near(b, 0) { return "H2" }
        if near(r, 0) && near(g, 0) && near(b, 1) { return "F0" }
        if near(r, 0) && near(g, 1) && near(b, 1) { return "F1" }
        if near(r, 1) && near(g, 0) && near(b, 1) { return "F2" }
        if near(r, 0.5) && near(g, 0.5) && near(b, 0.5) { return "row" }
        return "bg"
    }
    let length = horizontal ? rep.pixelsWide : rep.pixelsHigh
    let scale = CGFloat(length) / (horizontal ? h.bounds.width : h.bounds.height)
    var out: [String] = []
    var start = 0
    var current = ""
    for i in 0...length {
        let n = i < length ? name(horizontal ? i : Int(CGFloat(rep.pixelsWide) / 2), horizontal ? Int(CGFloat(rep.pixelsHigh) / 2) : i) : "end"
        if n != current {
            if current != "" && current != "bg" && current != "row" { out.append("\(current) \(Int((CGFloat(start) / scale).rounded()))-\(Int((CGFloat(i) / scale).rounded()))") }
            current = n; start = i
        }
    }
    return out.isEmpty ? "none" : out.joined(separator: ", ")
}
/// Every attached instance of marker `name`: its leading edge in the scroll view's space (top-down y, or x).
@MainActor func edge(_ name: String, in h: NSView, horizontal: Bool = false) -> String {
    guard let s = scrollViews(in: h).first else { return "noscroll" }
    let live = (markers[name] ?? []).filter { $0.window != nil && $0.superview != nil }
    if live.isEmpty { return "gone" }
    return live.map { m -> String in
        let r = s.convert(m.bounds, from: m)
        if horizontal { return String(format: "%.0f", r.minX) }
        return String(format: "%.0f", s.isFlipped ? r.minY : s.bounds.height - r.maxY)
    }.joined(separator: "/")
}
func pruneMarkers() { for k in markers.keys { markers[k] = markers[k]!.filter { $0.window != nil } } }

// MARK: SC arms (record 452, `SP-P`): what id SwiftUI reports, and after which scroll sources

@MainActor final class PosModel: ObservableObject { @Published var id: Int? = nil }
nonisolated(unsafe) var scHeights: [Int] = [100, 100, 100, 100, 100, 30]
struct ScRow: View {
    let i: Int
    var body: some View { SwiftUI.Color(red: 0.5, green: Double(i) / 10, blue: 0.5).frame(height: CGFloat(scHeights[i])).id(i) }
}
struct ScView: View {
    @ObservedObject var m: PosModel
    let anchor: UnitPoint?
    let lazy: Bool
    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                SwiftUI.Color.clear.frame(height: 1).onReceive(NotificationCenter.default.publisher(for: .init("sc-go"))) { n in
                    if let t = n.object as? Int { proxy.scrollTo(t) } else if let t = n.object as? String, t == "last-top" { proxy.scrollTo(scHeights.count - 1, anchor: .top) }
                }
                let sv = ScrollView {
                    if lazy { LazyVStack(spacing: 0) { ForEach(0..<scHeights.count, id: \.self) { ScRow(i: $0) } }.scrollTargetLayout() }
                    else { VStack(spacing: 0) { ForEach(0..<scHeights.count, id: \.self) { ScRow(i: $0) } }.scrollTargetLayout() }
                }
                if let anchor { sv.scrollPosition(id: $m.id, anchor: anchor) } else { sv.scrollPosition(id: $m.id) }
            }
        }
    }
}
@MainActor func scHost(_ m: PosModel, anchor: UnitPoint?, lazy: Bool) -> (NSWindow, NSHostingView<ScView>, NSScrollView?) {
    let h = NSHostingView(rootView: ScView(m: m, anchor: anchor, lazy: lazy))
    let win = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 202), styleMask: [.titled], backing: .buffered, defer: false)
    win.contentView = h; win.makeKeyAndOrderFront(nil); spin(0.6)
    return (win, h, scrollViews(in: h).first)
}
/// Drags the legacy scroller's knob by `d` points with posted mouse events (the knob's tracking loop runs inside `sendEvent`).
@MainActor func thumbDrag(_ s: NSScrollView, _ win: NSWindow, by d: CGFloat) {
    guard let sc = s.verticalScroller else { return }
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: sc.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    let k = sc.rect(for: .knob), c = NSPoint(x: k.midX, y: k.midY), sign: CGFloat = sc.isFlipped ? 1 : -1
    NSApp.postEvent(mouse(.leftMouseDragged, NSPoint(x: c.x, y: c.y + sign * d)), atStart: false)
    NSApp.postEvent(mouse(.leftMouseUp, NSPoint(x: c.x, y: c.y + sign * d)), atStart: false)
    win.sendEvent(mouse(.leftMouseDown, c))
    spin(0.35)
}
@MainActor func scrollPositionProbes() {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    func go(_ o: Any) { NotificationCenter.default.post(name: .init("sc-go"), object: o) }
    let anchors: [(String, UnitPoint?)] = [("nil", nil), (".top", .top), (".center", .center), (".bottom", .bottom)]
    print("=== SC1: five targets of 100 and a last of 30 in 200 (content 530, travel 329), the id at the end of the content")
    scHeights = [100, 100, 100, 100, 100, 30]
    for lazy in [false, true] {
        for (name, anchor) in anchors {
            let m = PosModel()
            let (w, h, sv) = scHost(m, anchor: anchor, lazy: lazy)
            guard let s = sv else { print("no scroll view"); continue }
            for _ in 0..<6 { s.pageDown(nil); spin(0.1) }; spin(0.5)
            let end = "\(Int(s.contentView.bounds.origin.y)):\(m.id.map { String($0) } ?? "nil")"
            for _ in 0..<6 { s.pageUp(nil); spin(0.1) }; spin(0.5)
            let top = "\(Int(s.contentView.bounds.origin.y)):\(m.id.map { String($0) } ?? "nil")"
            print("SC1 \(lazy ? "lazy " : "eager") anchor \(name): pageDown to the end (offset:id) \(end); pageUp to the top \(top)")
            _ = h; w.orderOut(nil); w.contentView = nil; spin(0.05)
        }
    }
    print("=== SC4: scrollTo, a binding write and the clip view, each from the top, then the id (offset:id), anchor nil, eager")
    do {
        let m = PosModel()
        let (w, _, sv) = scHost(m, anchor: nil, lazy: false)
        if let s = sv {
            func rep(_ what: String) { spin(1.0); print("SC4 \(what): \(Int(s.contentView.bounds.origin.y)):\(m.id.map { String($0) } ?? "nil")") }
            rep("initial")
            go(5); rep("proxy.scrollTo(5) from the top")
            go("last-top"); rep("proxy.scrollTo(5, anchor: .top)")
            s.contentView.scroll(to: NSPoint(x: 0, y: 150)); s.reflectScrolledClipView(s.contentView); rep("clip view scrolled to 150 (AppKit, no scroll event)")
            s.pageUp(nil); rep("pageUp")
            m.id = 5; rep("binding = 5 (last target, cannot reach the top)")
            s.pageUp(nil); rep("pageUp from there")
            m.id = 4; rep("binding = 4")
            m.id = 3; rep("binding = 3")
        }
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }
    print("=== SC5: the sources, eager, anchor nil, five of 100 and a last of 30: id after each (offset:id)")
    do {
        let m = PosModel()
        let (w, _, sv) = scHost(m, anchor: nil, lazy: false)
        if let s = sv {
            func rep(_ what: String) { spin(0.6); print("SC5 \(what): \(Int(s.contentView.bounds.origin.y)):\(m.id.map { String($0) } ?? "nil")") }
            s.pageDown(nil); rep("pageDown (keyboard Page Down)")
            s.pageDown(nil); rep("pageDown again")
            s.pageUp(nil); rep("pageUp")
            if let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -150, wheel2: 0, wheel3: 0), let ev = NSEvent(cgEvent: cg) { NSApp.postEvent(ev, atStart: true) }
            rep("wheel event posted (-150): not delivered headless, offset unchanged")
            s.scrollerStyle = .legacy; s.hasVerticalScroller = true; s.tile(); spin(0.4)
            s.contentView.scroll(to: .zero); s.reflectScrolledClipView(s.contentView); spin(0.3)
            thumbDrag(s, w, by: 60); rep("scroller knob dragged by 60 points")
            thumbDrag(s, w, by: 30); rep("scroller knob dragged by 30 more")
        }
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }
    print("=== SC2/SC3: targets of 60 140 20 100 100 110 500 500, the scroller knob dragged 1 point at a time from the top: where the id changes (offset:id)")
    scHeights = [60, 140, 20, 100, 100, 110, 500, 500]
    for (name, anchor) in [("nil", nil), (".center", UnitPoint.center), (".bottom", UnitPoint.bottom)] as [(String, UnitPoint?)] {
        let m = PosModel()
        let (w, _, sv) = scHost(m, anchor: anchor, lazy: false)
        guard let s = sv else { continue }
        s.scrollerStyle = .legacy; s.hasVerticalScroller = true; s.tile(); spin(0.4)
        var table: [String] = []
        for d in stride(from: 0, through: 125, by: 1) {
            s.contentView.scroll(to: .zero); s.reflectScrolledClipView(s.contentView); spin(0.3)
            thumbDrag(s, w, by: CGFloat(d))
            let e = "\(Int(s.contentView.bounds.origin.y.rounded())):\(m.id.map { String($0) } ?? "nil")"
            if table.last.map({ $0.split(separator: ":")[1] != e.split(separator: ":")[1] }) ?? true { table.append(e) }
        }
        print("SC2 anchor \(name): " + table.joined(separator: " "))
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }
    scHeights = [100, 100, 100, 100, 100, 30]
}

// MARK: AP arms (record 523, `SP-S`): appends while `defaultScrollAnchor(.bottom)` holds the end

@MainActor final class ApModel: ObservableObject { @Published var rows = Array(0..<200); @Published var id: Int? = nil; @Published var height: CGFloat = 200; var writes: [String] = [] }
struct ApView: View {
    @ObservedObject var m: ApModel
    let anchor: UnitPoint?
    let lazy: Bool
    var body: some View {
        let id = Binding<Int?>(get: { m.id }, set: { m.writes.append($0.map(String.init) ?? "nil"); m.id = $0 })
        let sv = ScrollView {
            if lazy { LazyVStack(spacing: 0) { ForEach(m.rows, id: \.self) { SwiftUI.Text("row \($0)").font(.system(size: 11)) } }.scrollTargetLayout() }
            else { VStack(spacing: 0) { ForEach(m.rows, id: \.self) { SwiftUI.Text("row \($0)").font(.system(size: 11)) } }.scrollTargetLayout() }
        }.defaultScrollAnchor(.bottom)
        Group {
            if let anchor { sv.scrollPosition(id: id, anchor: anchor) } else { sv.scrollPosition(id: id) }
        }.frame(width: 300, height: m.height)
    }
}
@MainActor func appendProbes() {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    print("=== AP: 200 rows of 11 pt text in a 300x200 ScrollView, defaultScrollAnchor(.bottom); (offset/content height, last row's bottom in the content) id [writes since the step before]")
    for lazy in [true, false] {
        for (name, anchor) in [(".bottom", UnitPoint.bottom), (".top", .top), ("nil", nil)] as [(String, UnitPoint?)] {
            let m = ApModel()
            let h = NSHostingView(rootView: ApView(m: m, anchor: anchor, lazy: lazy))
            let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = h; w.makeKeyAndOrderFront(nil); spin(0.8)
            guard let s = scrollViews(in: h).first else { print("no scroll view"); continue }
            func rep(_ what: String) {
                spin(0.8)
                print("AP \(lazy ? "lazy " : "eager") anchor \(name) \(what): offset \(Int(s.contentView.bounds.origin.y.rounded()))/\(Int((s.documentView?.frame.height ?? 0).rounded())) rows \(m.rows.count) id \(m.id.map(String.init) ?? "nil") writes \(m.writes)")
                m.writes = []
            }
            rep("start")
            for _ in 0..<3 { let n = m.rows.count; m.rows += Array(n..<(n + 20)); rep("append 20") }
            let n = m.rows.count; m.rows.append(n); rep("append 1")
            s.pageUp(nil); rep("pageUp (keyboard)")
            let k = m.rows.count; m.rows += Array(k..<(k + 20)); rep("append 20 away from the end")
            // A keyboard page scroll is animated: page and wait until the clip view is at the end.
            for _ in 0..<12 where s.contentView.bounds.origin.y < (s.documentView?.frame.height ?? 0) - m.height - 0.5 { s.pageDown(nil); spin(0.8) }
            spin(0.8); m.writes = []
            let atEnd = "\(Int(s.contentView.bounds.origin.y.rounded()))/\(Int((s.documentView?.frame.height ?? 0).rounded()))"
            print("AP \(lazy ? "lazy " : "eager") anchor \(name) paged back to the end: offset \(atEnd) rows \(m.rows.count) (id and writes vary with the animation, not recorded)")
            let held = m.id
            for _ in 0..<2 { let j = m.rows.count; m.rows += Array(j..<(j + 20)); spin(0.8); print("AP \(lazy ? "lazy " : "eager") anchor \(name) append 20 held at the end: offset \(Int(s.contentView.bounds.origin.y.rounded()))/\(Int((s.documentView?.frame.height ?? 0).rounded())) rows \(m.rows.count) id \(m.id == held ? "unchanged" : "changed to \(m.id.map(String.init) ?? "nil")") writes \(m.writes)"); m.writes = [] }
            func held2(_ what: String) { spin(0.8); print("AP \(lazy ? "lazy " : "eager") anchor \(name) \(what): offset \(Int(s.contentView.bounds.origin.y.rounded()))/\(Int((s.documentView?.frame.height ?? 0).rounded())) rows \(m.rows.count) id \(m.id == held ? "unchanged" : "changed to \(m.id.map(String.init) ?? "nil")") writes \(m.writes)"); m.writes = [] }
            m.height = 150; held2("viewport height 150 while held")
            m.rows.removeLast(10); held2("remove the last 10 while held")
            w.orderOut(nil); w.contentView = nil; spin(0.05)
        }
    }
}

@MainActor func probes() {
    func vstack(_ pinned: PinnedScrollableViews) -> some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: pinned) {
                ForEach(0..<3, id: \.self) { s in
                    Section {
                        ForEach(0..<10, id: \.self) { Row(i: s * 10 + $0) }
                    } header: {
                        hdrColor(s % 3).frame(height: 30).overlay(Mark(name: "h\(s)"))
                    } footer: {
                        ftrColor(s % 3).frame(height: 30).overlay(Mark(name: "f\(s)"))
                    }
                }
            }
        }
    }
    print("=== V: LazyVStack in a 200x200 ScrollView; 3 sections of header 30 + 10 rows of 20 + footer 30 = 260 each (780)")
    print("    per offset: (leading edge of every attached marker, a/b when two instances; gone = none)")
    for (label, pinned) in [("V1 pinnedViews [.sectionHeaders, .sectionFooters]", PinnedScrollableViews([.sectionHeaders, .sectionFooters])),
                            ("V0 control, no pinnedViews", PinnedScrollableViews())] {
        print(label)
        markers = [:]
        let (w, h) = host(vstack(pinned))
        for offset in [0, 100, 230, 245, 250, 260, 300, 500, 580] as [CGFloat] {
            scroll(h, y: offset)
            pruneMarkers()
            let hs = (0..<3).map { edge("h\($0)", in: h) }.joined(separator: " ")
            let fs = (0..<3).map { edge("f\($0)", in: h) }.joined(separator: " ")
            print("   offset \(Int(offset)): headers \(hs) | footers \(fs)")
        }
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }

    print("=== W: windowing with pinned headers: 3 sections of 2000 rows, pinnedViews [.sectionHeaders], scrolled to 30000")
    do {
        built = []; markers = [:]
        let (w, h) = host(ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(0..<3, id: \.self) { s in
                    Section { ForEach(0..<2000, id: \.self) { Row(i: s * 2000 + $0) } } header: { hdrColor(s % 3).frame(height: 30).overlay(Mark(name: "h\(s)")) }
                }
            }
        })
        scroll(h, y: 30000)
        print("W1 rows built \(built.count) of 6000; header 0 \(edge("h0", in: h)) header 1 \(edge("h1", in: h)) header 2 \(edge("h2", in: h))")
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }

    print("=== H: LazyHStack, horizontal ScrollView, 3 sections of header 30 + 10 columns of 20 + footer 30")
    for (label, pinned) in [("H1 pinnedViews [.sectionHeaders]", PinnedScrollableViews([.sectionHeaders])), ("H0 control", PinnedScrollableViews())] {
        print(label)
        markers = [:]
        let (w, h) = host(ScrollView(.horizontal) {
            LazyHStack(spacing: 0, pinnedViews: pinned) {
                ForEach(0..<3, id: \.self) { s in
                    Section { ForEach(0..<10, id: \.self) { HCol(i: s * 10 + $0) } } header: {
                        hdrColor(s % 3).frame(width: 30).overlay(Mark(name: "h\(s)"))
                    } footer: { ftrColor(s % 3).frame(width: 30).overlay(Mark(name: "f\(s)")) }
                }
            }
        })
        for offset in [0, 100, 300] as [CGFloat] {
            scroll(h, x: offset)
            pruneMarkers(); print("   offset \(Int(offset)): headers " + (0..<3).map { edge("h\($0)", in: h, horizontal: true) }.joined(separator: " "))
        }
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }

    print("=== O: where does a pinned header go at the end of its section? 3 sections of header 30 + 10 rows of 20 (230 each), headers only pinned")
    do {
        markers = [:]
        let (w, h) = host(ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(0..<3, id: \.self) { s in
                    Section { ForEach(0..<10, id: \.self) { Row(i: s * 10 + $0) } } header: { hdrColor(s).frame(height: 30).overlay(Mark(name: "h\(s)")) }
                }
            }
        })
        for offset in [0, 100, 190, 200, 210, 220, 225, 229, 230, 231, 240] as [CGFloat] {
            scroll(h, y: offset); pruneMarkers()
            print("   offset \(Int(offset)): headers " + (0..<3).map { edge("h\($0)", in: h) }.joined(separator: " "))
        }
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }

    print("=== P: scrollPosition(id:anchor:) with scrollTargetLayout (LazyVStack of 100 rows of 20 in 200x200)")
    struct PosView: View {
        @State var id: Int? = nil
        let anchor: UnitPoint?
        let targets: Bool
        var body: some View {
            let base = ScrollView {
                if targets {
                    LazyVStack(spacing: 0) { ForEach(0..<100, id: \.self) { Row(i: $0) } }.scrollTargetLayout()
                } else {
                    LazyVStack(spacing: 0) { ForEach(0..<100, id: \.self) { Row(i: $0) } }
                }
            }
            let _ = positionLog.append("\(String(describing: id))")
            if let anchor { base.scrollPosition(id: $id, anchor: anchor) } else { base.scrollPosition(id: $id) }
        }
    }
    for (label, anchor, targets) in [("P1 no anchor", nil as UnitPoint?, true), ("P2 anchor .top", UnitPoint.top, true),
                                     ("P3 anchor .bottom", UnitPoint.bottom, true), ("P4 anchor .center", UnitPoint.center, true),
                                     ("P0 control, no scrollTargetLayout", nil as UnitPoint?, false)] {
        positionLog = []
        let (w, h) = host(PosView(anchor: anchor, targets: targets)); w.makeKeyAndOrderFront(nil); spin(0.3)
        let first = positionLog
        for y in [300, 310, 330] as [CGFloat] {
            positionLog = []
            scroll(h, y: y)
            spin(0.5)
            if let sv = scrollViews(in: h).first, let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0), let ev = NSEvent(cgEvent: cg) {
                sv.scrollWheel(with: ev); spin(0.5)
            }
            print("\(label): at \(Int(y)) body ran with ids \(positionLog) (initial \(first))")
        }
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }
    print("=== X: writing the binding scrolls (P5)")
    do {
        struct Writer: View {
            @State var id: Int? = nil
            var body: some View {
                VStack(spacing: 0) {
                    SwiftUI.Button("go") { id = 50 }.frame(height: 20)
                    ScrollView { LazyVStack(spacing: 0) { ForEach(0..<100, id: \.self) { Row(i: $0) } }.scrollTargetLayout() }.scrollPosition(id: $id)
                }
            }
        }
        let (w, h) = host(Writer())
        func offsetNow() -> String { scrollViews(in: h).first.map { String(format: "%.0f", $0.contentView.bounds.origin.y) } ?? "none" }
        print("P5 before: clip y \(offsetNow())")
        // Click the button via accessibility is not available headless; drive the state through the responder chain.
        func press(_ v: NSView) -> Bool {
            if let b = v as? NSControl, b.isEnabled { b.performClick(nil); return true }
            for s in v.subviews { if press(s) { return true } }
            return false
        }
        let pressed = press(h)
        spin(0.4)
        print("P5 after write id = 50 (button pressed: \(pressed)): clip y \(offsetNow()) (row 50 top = 1000 if the binding scrolls to it)")
        w.orderOut(nil); w.contentView = nil; spin(0.05)
    }

    print("=== A: withAnimation { proxy.scrollTo(50, anchor: .top) }")
    do {
        struct Anim: View {
            let animated: Bool
            var body: some View {
                ScrollViewReader { proxy in
                    VStack(spacing: 0) {
                        SwiftUI.Button("go") {
                            if animated { withAnimation(.linear(duration: 1)) { proxy.scrollTo(50, anchor: .top) } } else { proxy.scrollTo(50, anchor: .top) }
                        }.frame(height: 20)
                        ScrollView { LazyVStack(spacing: 0) { ForEach(0..<100, id: \.self) { Row(i: $0).id($0) } } }
                    }
                }
            }
        }
        for animated in [true, false] {
            let (w, h) = host(Anim(animated: animated))
            func y() -> String { scrollViews(in: h).first.map { String(format: "%.0f", $0.contentView.bounds.origin.y) } ?? "none" }
            func press(_ v: NSView) -> Bool {
                if let b = v as? NSControl, b.isEnabled { b.performClick(nil); return true }
                for s in v.subviews { if press(s) { return true } }
                return false
            }
            let pressed = press(h)
            var samples: [String] = []
            for _ in 0..<6 { spin(0.2); samples.append(y()) }
            print("A\(animated ? "1 animated (linear 1s)" : "0 control, plain") pressed \(pressed): clip y samples every 0.2s \(samples)")
            w.orderOut(nil); w.contentView = nil; spin(0.05)
        }
    }

    print("=== B: @Bindable")
    do {
        struct Edit: View {
            @Bindable var model: Model
            var body: some View { TextField("n", text: $model.name) }
        }
        let m = Model()
        let b = Bindable(m).name
        b.wrappedValue = "b"
        print("B1 Bindable(m).name type \(type(of: b)) wrote through: \(m.name)")
        let c = Bindable(m).count
        c.wrappedValue += 1
        print("B2 count after += 1: \(m.count)")
        _ = Edit(model: m)
    }
    scrollPositionProbes()
    fflush(stdout)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
// `AP` as the argument runs the append arms alone (record 523).
MainActor.assumeIsolated { if CommandLine.arguments.contains("AP") { appendProbes() } else { probes(); appendProbes() } }
print("DONE")
