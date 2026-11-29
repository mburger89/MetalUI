// SwiftUI probe (record 455, `XS-W`..`XS-AA`): what dragging a ScrollView's scroller knob and clicking its track do,
// for MetalUI's draggable thumb (`docs/superpowers/2026-11-07-two-axis-scroll-decisions.md`). Arms TH1..TH13.
//
// HOW TO RUN (ruling SA-O; needs a window server and an unlocked screen):
//
//   /usr/bin/swift docs/probes/swiftui-scroll-thumb.swift 2>&1 | grep -v 'Connection\]\|warning:\|deprecated\|^ *[0-9]* |\|^ *|\|note:\|WARNING'
//
// `/usr/bin/swift` is Apple's toolchain; a swift.org toolchain's JIT fails on SwiftUI symbols.
//
// METHOD (the SC arms of swiftui-scroll-position.swift). A titled key window and a `.regular` activation policy. A knob
// or track press is a tracking loop inside `window.sendEvent(mouseDown)`, so the rest of the gesture is SCRIPTED: Timers
// in the `.common` run-loop modes post the drag and the release (and sample the offset) while the loop runs. The probe
// cannot click real UI and has no pointer, so tracking-area behaviour (the overlay scroller widening on hover) is NOT
// measured: it is a human check (`SCRT1`).
//
// RECORDED 2026-11-29 by the record 455 session, macOS 27.2, Apple Swift 6.4.2 (swiftlang-6.4.2.1.9), a 1x display, a titled
// key window under a `.regular` policy. System setting at the run: AppleScrollerPagingBehavior false (page), AppleShowScrollBars
// unset (Automatic). Legacy style was forced for the knob arms and overlay for TH2, TH8, TH9, TH10 (SwiftUI's own is overlay).
//
// THE READING, arm by arm.
// TH1  The knob moves the content by (scrollable / (slot - knob)) per point: drags of 10, 50 and 100 read 108, 542 and 1084
//      for 1800 scrollable over a 166 point travel (a 186 slot less the 20 knob; the formula column agrees to a point). MetalUI:
//      the same formula over ITS track (`XS-W`).
// TH2  The knob's minimum on 1e5 and 1e6 points: legacy 20, overlay 26 (both 6 wide in overlay, 11 in legacy). MetalUI keeps its
//      own 20 (`XS-T`); the overlay's 26 is recorded, not copied.
// TH3  Small overshoots read: pointer +200 (34 past the travel) 1800 (the end), +190 1773, +166 1708, +150 1627, +100 1084: AppKit
//      pins at the end and follows again as the pointer comes back, with a softened approach in the last 16 points (a damped
//      follow, not banking: nothing is accumulated past the end). TH3b (+1000, +970, +100) read 1800, 1719, 0: far past the
//      scroller AppKit's drag snaps the content back to where it was when the pointer is far from the scroller. MetalUI clamps
//      linearly and has no snap-back (carried).
// TH4  A click in the track pages by 190 in a 200 point viewport, three times forward (0 190 380 570) and twice back (900 710
//      520): the viewport less 10 (AppKit's page overlap), toward the pointer, the knob not jumped. `trackPageStep(viewport:)`.
// TH5  Option-click in the slot (default setting) jumps the knob's centre to the pointer: knob top 93 for a press at 103 (offset
//      976, the formula 975.9) and carries on as a drag. TH5c (Option on the press only): a further +30 reads 1301 (976 + 325,
//      the same ratio as TH1). TH5 (Option held through the drag) moved the knob a third as far (+10 for +30): not copied.
//      TH5b, the plain click as control, pages (24, 93, 190 at 50, 100, 200 ms: animated over about 0.2 s; MetalUI's is instant).
// TH6  UNMEASURABLE HEADLESS. A held press paged once (190 in 200 ms) and stopped, `sendEvent` returned at once and
//      `NSEvent.pressedMouseButtons` was 0: AppKit's repeat asks the hardware for the button, which a posted event does not
//      set. MetalUI follows the plan's default (0.35 s, then every 0.05 s, until the thumb covers the pointer); human check
//      `SCRT3`.
// TH7  `.scrollIndicators(.hidden)` and `.never`: hasVerticalScroller false, verticalScroller nil, isHidden true; the hit test at
//      the trailing edge is the content (`PlatformGroupContainer`), so there is no scroller to press. Whether the Button fires
//      from the posted press is unmeasured (the automatic control did not fire either: taps 0 in all three arms, the posted
//      press is a broken instrument for a SwiftUI Button). MetalUI: the press reaches the content (`XS-AA`).
// TH8  Overlay style: the hit test at the knob's point is the NSScroller within the flash of a scroll (0.1 s after, and right
//      after `flashScrollers()`) and the content (`PlatformGroupContainer`) 2.5 s after and before any scroll: a faded
//      overlay scroller passes the click to the content. MetalUI: live while held or within 1 s of a scroll.
// TH9  `NSScroller.scrollerWidth(for: .regular)` is 17 in both styles; the legacy knob slot is 11 wide, the overlay knob 6
//      wide, 3 points inside the scroller's edge. MetalUI's press strip is 17 wide. SwiftUI's overlay scroller reveals and widens
//      when the pointer rests in its strip (a tracking-area event, not measurable headless: human check `SCRT1`); MetalUI does
//      NOT reveal or widen on hover, by the user's choice, because the reveal is a state write that costs the scroller's
//      occurrence a redo on entering the strip (divergence 253). Its thumb stays 3 points wide.
// TH10 UNMEASURABLE HEADLESS. In the overlay style the press did not track (sendEvent returned at once) and
//      `NSScroller.alphaValue` read 1.00 at every sample, before and after: the fade is internal to the knob. MetalUI follows
//      the plan's default: the thumb is opaque for as long as it is held (`XS-Y`).
// TH11 A knob drag changes no first responder: `_SystemTextFieldFieldEditor` before and after (offset 325 for 30 points).
// TH12 The binding is written during the drag, once for each move that changed the row: ids 11, 22, 33, 43, 54 for five moves
//      of 20 points (offsets 217 ... 1084). MetalUI reports per frame through #469's committed offset.
// TH13 Right-to-left changed nothing about the vertical scroller: minX 183 in both directions (the hosting view did not
//      flip it). MetalUI's vertical thumb stays on the right.
//
// WHOLE STDOUT (run time about 70 seconds; lines of this comment start with //):
//
//   AppleScrollerPagingBehavior (jump to the spot clicked): false
//   AppleShowScrollBars: nil (Automatic)
//   === TH1: 2000 of content in 200, the legacy knob dragged by 10, 50 and 100 from the top (posted drag and up)
//   TH1 scroller (183.0, 0.0, 17.0, 192.5) knobSlot (3.0, 3.0, 11.0, 186.0) knob (3.0, 3.0, 11.0, 20.0) travel 166.0
//   TH1 drag 10: offset 108 (formula d*scrollable/travel = 108.43373493975903)
//   TH1 drag 50: offset 542 (formula d*scrollable/travel = 542.1686746987951)
//   TH1 drag 100: offset 1084 (formula d*scrollable/travel = 1084.3373493975903)
//   === TH2: the knob's length on a very long document (content 1e5 and 1e6 in 200), legacy and overlay
//   TH2 legacy  content 100000: knob (3.0, 3.0, 11.0, 20.0) slot (3.0, 3.0, 11.0, 186.0) knobProportion 0.002
//   TH2 legacy  content 1000000: knob (3.0, 3.0, 11.0, 20.0) slot (3.0, 3.0, 11.0, 186.0) knobProportion 0.0002
//   TH2 overlay content 100000: knob (8.0, 3.0, 6.0, 26.0) slot (8.0, 3.0, 6.0, 186.0) knobProportion 0.002
//   TH2 overlay content 1000000: knob (8.0, 3.0, 6.0, 26.0) slot (8.0, 3.0, 6.0, 186.0) knobProportion 0.0002
//   === TH3: drag past the end of the travel (travel 166) by 34, back by 10 (still 24 past), then to 16 short of the end, then 66 short
//   TH3 pointer +200 (34 past the end): offset 1800 (max 1800, 10.84 per point)
//   TH3 pointer +190 (24 past): offset 1773 (max 1800, 10.84 per point)
//   TH3 pointer +166 (exactly the end): offset 1708 (max 1800, 10.84 per point)
//   TH3 pointer +150 (16 short): offset 1627 (max 1800, 10.84 per point)
//   TH3 pointer +100 (66 short): offset 1084 (max 1800, 10.84 per point)
//   TH3 [sendEvent returned after 1.35 s; physical button down: no]
//   === TH3b: the same far past: +1000, then +970 (SC5 shape), sampled
//   TH3b pointer +1000: offset 1800
//   TH3b pointer +970: offset 1719
//   TH3b pointer +100: offset 0
//   TH3b [sendEvent returned after 0.85 s; physical button down: no]
//   === TH4: one click in the track below the knob, then one above (pressed and released at once)
//   TH4 click below #1: 0 -> 190 (delta 190)
//   TH4 click below #2: 190 -> 380 (delta 190)
//   TH4 click below #3: 380 -> 570 (delta 190)
//   TH4 click above #1: 900 -> 710 (delta -190)
//   TH4 click above #2: 710 -> 520 (delta -190)
//   === TH5: Option-click in the slot (knob top at 0), then a posted drag of +30 in the same loop
//   TH5 t=50ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5 t=100ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5 t=200ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5 t=300ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5 t=500ms, after drag +30: offset 1088 knob (3.0, 103.0, 11.0, 20.0)
//   TH5 t=700ms: offset 1088 knob (3.0, 103.0, 11.0, 20.0)
//   TH5 [sendEvent returned after 0.75 s; physical button down: no]
//   TH5 press at 100 along the slot, knob length 20.0: the knob centre at the pointer would be offset (100-10.0)/(166.0)*1800 = 975.9036144578313
//   === TH5c: Option on the press only (drag events plain) (knob top at 0), then a posted drag of +30 in the same loop
//   TH5c t=50ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5c t=100ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5c t=200ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5c t=300ms: offset 976 knob (3.0, 93.0, 11.0, 20.0)
//   TH5c t=500ms, after drag +30: offset 1301 knob (3.0, 123.0, 11.0, 20.0)
//   TH5c t=700ms: offset 1301 knob (3.0, 123.0, 11.0, 20.0)
//   TH5c [sendEvent returned after 0.75 s; physical button down: no]
//   TH5c press at 100 along the slot, knob length 20.0: the knob centre at the pointer would be offset (100-10.0)/(166.0)*1800 = 975.9036144578313
//   === TH5b: plain click (control) in the slot (knob top at 0), then a posted drag of +30 in the same loop
//   TH5b t=50ms: offset 24 knob (3.0, 5.0, 11.0, 20.0)
//   TH5b t=100ms: offset 93 knob (3.0, 11.0, 11.0, 20.0)
//   TH5b t=200ms: offset 190 knob (3.0, 20.0, 11.0, 20.0)
//   TH5b t=300ms: offset 190 knob (3.0, 20.0, 11.0, 20.0)
//   TH5b t=500ms, after drag +30: offset 190 knob (3.0, 20.0, 11.0, 20.0)
//   TH5b t=700ms: offset 190 knob (3.0, 20.0, 11.0, 20.0)
//   TH5b [sendEvent returned after 0.00 s; physical button down: no]
//   TH5b press at 100 along the slot, knob length 20.0: the knob centre at the pointer would be offset (100-10.0)/(166.0)*1800 = 975.9036144578313
//   === TH6: press in the track at 150 along the slot (knob at the top) and hold for 1.0 s; the offset sampled every 50 ms
//   TH6 t=50ms offset 31; t=100ms offset 103; t=150ms offset 170; t=200ms offset 190; t=250ms offset 190; t=300ms offset 190; t=350ms offset 190; t=400ms offset 190; t=450ms offset 190; t=500ms offset 190; t=550ms offset 190; t=600ms offset 190
//   TH6 final offset 190; knob (3.0, 20.0, 11.0, 20.0) (pointer at 150 along the slot: covered false)
//   === TH7: .scrollIndicators(.hidden) and (.never) over a full-width Button (rows below it); a press at the trailing edge
//   TH7 hidden: hasVerticalScroller false scroller nil isHidden true alpha -1.0 scrollerStyle 1
//   TH7 hidden: hitTest at the trailing edge over the button: PlatformGroupContainer
//   TH7 hidden: after a press at the trailing edge: button taps 0, offset 0
//   TH7 never: hasVerticalScroller false scroller nil isHidden true alpha -1.0 scrollerStyle 1
//   TH7 never: hitTest at the trailing edge over the button: PlatformGroupContainer
//   TH7 never: after a press at the trailing edge: button taps 0, offset 0
//   TH7 automatic: hasVerticalScroller true scroller (183.0, 0.0, 17.0, 192.5) isHidden false alpha 1.0 scrollerStyle 1
//   TH7 automatic: hitTest at the trailing edge over the button: PlatformGroupContainer
//   TH7 automatic: after a press at the trailing edge: button taps 0, offset 0
//   === TH8: overlay style: what is hit at the knob's point 2 s after a scroll, and right after flashScrollers()
//   TH8 before any scroll (settled): PlatformGroupContainer (scroller alpha 1.0, knob (8.0, 3.0, 6.0, 26.0))
//   TH8 0.1 s after flashScrollers: NSScroller (scroller alpha 1.0, knob (8.0, 11.0, 6.0, 26.0))
//   TH8 2.5 s after: PlatformGroupContainer (scroller alpha 1.0, knob (8.0, 11.0, 6.0, 26.0))
//   TH8 right after flashScrollers(): NSScroller (scroller alpha 1.0, knob (8.0, 11.0, 6.0, 26.0))
//   === TH9: scroller widths
//   TH9 legacy 17.0 overlay 17.0
//   TH9 legacy  scroller (183.0, 0.0, 17.0, 192.5) knobSlot (3.0, 3.0, 11.0, 186.0) knob (3.0, 3.0, 11.0, 20.0) controlSize 0
//   TH9 overlay scroller (183.0, 0.0, 17.0, 192.5) knobSlot (8.0, 3.0, 6.0, 186.0) knob (8.0, 3.0, 6.0, 26.0) controlSize 0
//   === TH10: overlay scroller's alphaValue sampled inside a 2 s still drag (pressed on the knob, no movement), then after the release
//   TH10 t=0.2s alpha 1.00
//   TH10 t=0.7s alpha 1.00
//   TH10 t=1.2s alpha 1.00
//   TH10 t=1.7s alpha 1.00
//   TH10 t=2.2s alpha 1.00
//   TH10 t=2.6s (after up) alpha 1.00
//   TH10 t=3.3s alpha 1.00
//   TH10 t=4.2s alpha 1.00
//   TH10 [sendEvent returned after 0.00 s; physical button down: no]
//   === TH11: the first responder before and after a knob drag, with a focused TextField above the scroll view
//   TH11 before: firstResponder _SystemTextFieldFieldEditor
//   TH11 after a drag of 30: offset 325 firstResponder _SystemTextFieldFieldEditor
//   === TH12: scrollPosition(id:) during one drag of five posted moves (every 0.2 s): the binding's writes
//   TH12 move 1: offset 217 id 11 writes so far ["11"]
//   TH12 move 2: offset 434 id 22 writes so far ["11", "22"]
//   TH12 move 3: offset 651 id 33 writes so far ["11", "22", "33"]
//   TH12 move 4: offset 867 id 43 writes so far ["11", "22", "33", "43"]
//   TH12 move 5: offset 1084 id 54 writes so far ["11", "22", "33", "43", "54"]
//   TH12 [sendEvent returned after 1.35 s; physical button down: no]
//   TH12 all writes (one per change): ["11", "22", "33", "43", "54"]
//   === TH13: where the vertical scroller sits under a right-to-left layout direction
//   TH13 LTR: scrollView (0.0, 0.0, 200.0, 200.0) verticalScroller (183.0, 0.0, 17.0, 192.5) minX 183.0 knob (3.0, 3.0, 11.0, 20.0)
//   TH13 RTL: scrollView (0.0, 0.0, 200.0, 200.0) verticalScroller (183.0, 0.0, 17.0, 192.5) minX 183.0 knob (3.0, 3.0, 11.0, 20.0)
//   DONE
//
import SwiftUI
import AppKit
import Combine

@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var out: [NSScrollView] = []
    if let s = view as? NSScrollView { out.append(s) }
    for k in view.subviews { out += scrollViews(in: k) }
    return out
}
@MainActor final class Box: ObservableObject { @Published var id: Int? = nil; @Published var taps = 0 }
nonisolated(unsafe) var idLog: [String] = []
nonisolated(unsafe) var cancellables: [AnyCancellable] = []

struct Rows: View {
    let n: Int
    var body: some View {
        VStack(spacing: 0) { ForEach(0..<n, id: \.self) { i in SwiftUI.Color(red: 0.5, green: Double(i % 10) / 10, blue: 0.5).frame(height: 20).id(i) } }
    }
}
struct Tall: View {
    let height: CGFloat
    var body: some View { SwiftUI.Color.gray.frame(width: 100, height: height) }
}
struct Posn: View {
    @ObservedObject var m: Box
    var body: some View { ScrollView { Rows(n: 100).scrollTargetLayout() }.scrollPosition(id: $m.id) }
}
struct Hid: View {
    @ObservedObject var m: Box
    let style: ScrollIndicatorVisibility
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                SwiftUI.Button(action: { m.taps += 1 }) { SwiftUI.Color.red.frame(maxWidth: .infinity).frame(height: 40) }.buttonStyle(.plain)
                Rows(n: 99)
            }
        }.scrollIndicators(style)
    }
}
struct Focus: View {
    @State var text = ""
    @FocusState var focused: Bool
    var body: some View {
        VStack(spacing: 0) {
            TextField("t", text: $text).focused($focused).frame(height: 24)
            ScrollView { Rows(n: 100) }
        }.onAppear { focused = true }
    }
}

@MainActor func hostScroll<V: View>(_ v: V, size: CGSize = CGSize(width: 200, height: 200), style: NSScroller.Style? = .legacy,
                                    rtl: Bool = false) -> (NSWindow, NSHostingView<AnyView>, NSScrollView)? {
    let root = AnyView(v.environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight))
    let h = NSHostingView(rootView: root)
    let win = NSWindow(contentRect: NSRect(x: 100, y: 100, width: size.width, height: size.height), styleMask: [.titled], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = h; win.makeKeyAndOrderFront(nil); spin(0.6)
    guard let s = scrollViews(in: h).first else { print("   no NSScrollView"); return nil }
    if let style { s.scrollerStyle = style; s.hasVerticalScroller = true; s.tile(); spin(0.4) }
    return (win, h, s)
}
@MainActor func close(_ w: NSWindow) { w.orderOut(nil); w.contentView = nil; spin(0.05) }
@MainActor func off(_ s: NSScrollView) -> Int { Int(s.contentView.bounds.origin.y.rounded()) }
func r(_ rect: NSRect) -> String { String(format: "(%.1f, %.1f, %.1f, %.1f)", rect.minX, rect.minY, rect.width, rect.height) }

enum Act { case move(NSPoint), up(NSPoint), sample(String) }
/// Presses at `down` (scroller space) with `flags`, then plays `script` (seconds after the press) from timers while the
/// tracking loop runs. `sampler` reads the state at each `.sample`. Returns the samples in order.
@MainActor func play(_ win: NSWindow, _ sc: NSScroller, down: NSPoint, flags: NSEvent.ModifierFlags = [], dragFlags: NSEvent.ModifierFlags? = nil,
                     script: [(Double, Act)], sampler: @escaping () -> String) -> [String] {
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint, _ f: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: sc.convert(p, to: nil), modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    final class Out: @unchecked Sendable { var lines: [String] = [] }
    let out = Out()
    var timers: [Timer] = []
    var sawUp = false
    for (t, a) in script {
        let tm = Timer(timeInterval: t, repeats: false) { _ in
            MainActor.assumeIsolated {
                switch a {
                case .move(let p): NSApp.postEvent(mouse(.leftMouseDragged, p, dragFlags ?? flags), atStart: false)
                case .up(let p): NSApp.postEvent(mouse(.leftMouseUp, p, dragFlags ?? flags), atStart: false)
                case .sample(let label): out.lines.append("\(label) \(sampler())")
                }
            }
        }
        RunLoop.main.add(tm, forMode: .common); timers.append(tm)
        if case .up = a { sawUp = true }
    }
    let last = script.map { $0.0 }.max() ?? 0
    let fail = Timer(timeInterval: last + 1.5, repeats: false) { _ in
        MainActor.assumeIsolated { if !sawUp { NSApp.postEvent(mouse(.leftMouseUp, down), atStart: false) } }
    }
    RunLoop.main.add(fail, forMode: .common)
    let t0 = Date()
    win.makeKeyAndOrderFront(nil)
    win.sendEvent(mouse(.leftMouseDown, down, flags))
    let looped = Date().timeIntervalSince(t0)
    spin(max(0.3, last + 0.3 - looped))
    for t in timers { t.invalidate() }
    fail.invalidate()
    while NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) != nil {}
    out.lines.append(String(format: "[sendEvent returned after %.2f s; physical button down: %@]", looped, NSEvent.pressedMouseButtons != 0 ? "yes" : "no"))
    return out.lines
}
@MainActor func knobCentre(_ sc: NSScroller) -> NSPoint { let k = sc.rect(for: .knob); return NSPoint(x: k.midX, y: k.midY) }
/// A point `d` points along the track, positive toward the end of the document.
@MainActor func along(_ sc: NSScroller, _ p: NSPoint, _ d: CGFloat) -> NSPoint { NSPoint(x: p.x, y: p.y + (sc.isFlipped ? d : -d)) }

func on(_ name: String) -> Bool { let a = CommandLine.arguments.dropFirst(); return a.isEmpty || a.contains(name) }
@MainActor func probes() {
    _ = NSApplication.shared; setvbuf(stdout, nil, _IOLBF, 0)
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    print("AppleScrollerPagingBehavior (jump to the spot clicked): \(UserDefaults.standard.bool(forKey: "AppleScrollerPagingBehavior"))")
    print("AppleShowScrollBars: \(UserDefaults.standard.string(forKey: "AppleShowScrollBars") ?? "nil (Automatic)")")

    // TH1: content 2000 in 200; knob drags of 10, 50 and 100.
    print("=== TH1: 2000 of content in 200, the legacy knob dragged by 10, 50 and 100 from the top (posted drag and up)")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let k = sc.rect(for: .knob), slot = sc.rect(for: .knobSlot)
        print("TH1 scroller \(r(sc.frame)) knobSlot \(r(slot)) knob \(r(k)) travel \(slot.height - k.height)")
        for d in [10, 50, 100] as [CGFloat] {
            s.contentView.scroll(to: .zero); s.reflectScrolledClipView(s.contentView); spin(0.3)
            let c = knobCentre(sc)
            _ = play(w, sc, down: c, script: [(0.1, .move(along(sc, c, d))), (0.25, .up(along(sc, c, d)))], sampler: { "" })
            let scrollable = 2000.0 - 200 - 0, travel = Double(slot.height - k.height)
            print("TH1 drag \(Int(d)): offset \(off(s)) (formula d*scrollable/travel = \(Double(d) * scrollable / travel))")
        }
        close(w)
    }

    // TH2: minimum knob length.
    print("=== TH2: the knob's length on a very long document (content 1e5 and 1e6 in 200), legacy and overlay")
    for style in [NSScroller.Style.legacy, .overlay] {
        for len in [100_000, 1_000_000] as [CGFloat] {
            if let (w, _, s) = hostScroll(ScrollView { Tall(height: len) }, style: style), let sc = s.verticalScroller {
                print("TH2 \(style == .legacy ? "legacy " : "overlay") content \(Int(len)): knob \(r(sc.rect(for: .knob))) slot \(r(sc.rect(for: .knobSlot))) knobProportion \(sc.knobProportion)")
                close(w)
            }
        }
    }

    // TH3: past the end, then back.
    print("=== TH3: drag past the end of the travel (travel 166) by 34, back by 10 (still 24 past), then to 16 short of the end, then 66 short")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let c = knobCentre(sc)
        let lines = play(w, sc, down: c, script: [
            (0.10, .move(along(sc, c, 200))), (0.30, .sample("pointer +200 (34 past the end):")),
            (0.35, .move(along(sc, c, 190))), (0.55, .sample("pointer +190 (24 past):")),
            (0.60, .move(along(sc, c, 166))), (0.80, .sample("pointer +166 (exactly the end):")),
            (0.85, .move(along(sc, c, 150))), (1.05, .sample("pointer +150 (16 short):")),
            (1.10, .move(along(sc, c, 100))), (1.30, .sample("pointer +100 (66 short):")),
            (1.35, .up(along(sc, c, 100))),
        ], sampler: { "offset \(off(s)) (max 1800, 10.84 per point)" })
        lines.forEach { print("TH3 \($0)") }
        close(w)
    }
    print("=== TH3b: the same far past: +1000, then +970 (SC5 shape), sampled")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let c = knobCentre(sc)
        let lines = play(w, sc, down: c, script: [
            (0.10, .move(along(sc, c, 1000))), (0.30, .sample("pointer +1000:")),
            (0.35, .move(along(sc, c, 970))), (0.55, .sample("pointer +970:")),
            (0.60, .move(along(sc, c, 100))), (0.80, .sample("pointer +100:")),
            (0.85, .up(along(sc, c, 100))),
        ], sampler: { "offset \(off(s))" })
        lines.forEach { print("TH3b \($0)") }
        close(w)
    }

    // TH4: a track click.
    print("=== TH4: one click in the track below the knob, then one above (pressed and released at once)")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let slot = sc.rect(for: .knobSlot)
        let below = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.maxY - 20 : slot.minY + 20)
        for i in 0..<3 {
            let before = off(s)
            _ = play(w, sc, down: below, script: [(0.02, .up(below))], sampler: { "" })
            print("TH4 click below #\(i + 1): \(before) -> \(off(s)) (delta \(off(s) - before))")
        }
        let top = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.minY + 2 : slot.maxY - 2)
        s.contentView.scroll(to: NSPoint(x: 0, y: 900)); s.reflectScrolledClipView(s.contentView); spin(0.3)
        for i in 0..<2 {
            let before = off(s)
            _ = play(w, sc, down: top, script: [(0.02, .up(top))], sampler: { "" })
            print("TH4 click above #\(i + 1): \(before) -> \(off(s)) (delta \(off(s) - before))")
        }
        close(w)
    }

    // TH5: option-click.
    print("=== TH5: Option-click in the slot (knob top at 0), then a posted drag of +30 in the same loop")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let slot = sc.rect(for: .knobSlot), kl = sc.rect(for: .knob).height
        let target = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.minY + 100 : slot.maxY - 100)
        let lines = play(w, sc, down: target, flags: [.option], script: [
            (0.05, .sample("t=50ms:")), (0.10, .sample("t=100ms:")), (0.20, .sample("t=200ms:")), (0.30, .sample("t=300ms:")),
            (0.35, .move(along(sc, target, 30))), (0.50, .sample("t=500ms, after drag +30:")), (0.70, .sample("t=700ms:")), (0.75, .up(along(sc, target, 30))),
        ], sampler: { "offset \(off(s)) knob \(r(sc.rect(for: .knob)))" })
        lines.forEach { print("TH5 \($0)") }
        print("TH5 press at 100 along the slot, knob length \(kl): the knob centre at the pointer would be offset (100-\(kl / 2))/(\(slot.height - kl))*1800 = \((100 - Double(kl) / 2) / Double(slot.height - kl) * 1800)")
        close(w)
    }

    // TH5c: Option held for the press only.
    print("=== TH5c: Option on the press only (drag events plain) (knob top at 0), then a posted drag of +30 in the same loop")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let slot = sc.rect(for: .knobSlot), kl = sc.rect(for: .knob).height
        let target = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.minY + 100 : slot.maxY - 100)
        let lines = play(w, sc, down: target, flags: [.option], dragFlags: [], script: [
            (0.05, .sample("t=50ms:")), (0.10, .sample("t=100ms:")), (0.20, .sample("t=200ms:")), (0.30, .sample("t=300ms:")),
            (0.35, .move(along(sc, target, 30))), (0.50, .sample("t=500ms, after drag +30:")), (0.70, .sample("t=700ms:")), (0.75, .up(along(sc, target, 30))),
        ], sampler: { "offset \(off(s)) knob \(r(sc.rect(for: .knob)))" })
        lines.forEach { print("TH5c \($0)") }
        print("TH5c press at 100 along the slot, knob length \(kl): the knob centre at the pointer would be offset (100-\(kl / 2))/(\(slot.height - kl))*1800 = \((100 - Double(kl) / 2) / Double(slot.height - kl) * 1800)")
        close(w)
    }

    // TH5b: the same press without Option (the control).
    print("=== TH5b: plain click (control) in the slot (knob top at 0), then a posted drag of +30 in the same loop")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let slot = sc.rect(for: .knobSlot), kl = sc.rect(for: .knob).height
        let target = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.minY + 100 : slot.maxY - 100)
        let lines = play(w, sc, down: target, flags: [], script: [
            (0.05, .sample("t=50ms:")), (0.10, .sample("t=100ms:")), (0.20, .sample("t=200ms:")), (0.30, .sample("t=300ms:")),
            (0.35, .move(along(sc, target, 30))), (0.50, .sample("t=500ms, after drag +30:")), (0.70, .sample("t=700ms:")), (0.75, .up(along(sc, target, 30))),
        ], sampler: { "offset \(off(s)) knob \(r(sc.rect(for: .knob)))" })
        lines.forEach { print("TH5b \($0)") }
        print("TH5b press at 100 along the slot, knob length \(kl): the knob centre at the pointer would be offset (100-\(kl / 2))/(\(slot.height - kl))*1800 = \((100 - Double(kl) / 2) / Double(slot.height - kl) * 1800)")
        close(w)
    }

    // TH6: hold in the track.
    print("=== TH6: press in the track at 150 along the slot (knob at the top) and hold for 1.0 s; the offset sampled every 50 ms")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }), let sc = s.verticalScroller {
        let slot = sc.rect(for: .knobSlot)
        let p = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.minY + 150 : slot.maxY - 150)
        var script: [(Double, Act)] = (1...24).map { (Double($0) * 0.05, Act.sample("t=\(Int(Double($0) * 50))ms")) }
        script.append((1.4, .up(p)))
        let lines = play(w, sc, down: p, script: script, sampler: { "offset \(off(s))" })
        print("TH6 " + lines.joined(separator: "; "))
        let knob = sc.rect(for: .knob)
        print("TH6 final offset \(off(s)); knob \(r(knob)) (pointer at \(150) along the slot: covered \(CGFloat(150) >= knob.minY - slot.minY && CGFloat(150) <= knob.maxY - slot.minY))")
        close(w)
    }

    // TH7: hidden indicators.
    print("=== TH7: .scrollIndicators(.hidden) and (.never) over a full-width Button (rows below it); a press at the trailing edge")
    for (name, vis) in [("hidden", ScrollIndicatorVisibility.hidden), ("never", .never), ("automatic", .automatic)] {
        let m = Box()
        if let (w, h, s) = hostScroll(Hid(m: m, style: vis), style: nil) {
            let sc = s.verticalScroller
            print("TH7 \(name): hasVerticalScroller \(s.hasVerticalScroller) scroller \(sc.map { r($0.frame) } ?? "nil") isHidden \(sc?.isHidden ?? true) alpha \(sc?.alphaValue ?? -1) scrollerStyle \(s.scrollerStyle.rawValue)")
            let pt = NSPoint(x: 197, y: 20) // in the hosting view's space, near the trailing edge, over the button (top 40)
            let wp = h.convert(pt, to: nil)
            let hit = h.hitTest(h.superview!.convert(wp, from: nil))
            print("TH7 \(name): hitTest at the trailing edge over the button: \(hit.map { String(describing: type(of: $0)) } ?? "nil")")
            func ev(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: wp, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)! }
            NSApp.postEvent(ev(.leftMouseUp), atStart: false)
            w.sendEvent(ev(.leftMouseDown)); spin(0.3)
            print("TH7 \(name): after a press at the trailing edge: button taps \(m.taps), offset \(off(s))")
            close(w)
        }
    }

    // TH8: overlay scroller liveness.
    print("=== TH8: overlay style: what is hit at the knob's point 2 s after a scroll, and right after flashScrollers()")
    if let (w, h, s) = hostScroll(ScrollView { Rows(n: 100) }, style: .overlay), let sc = s.verticalScroller {
        func hitAtKnob() -> String {
            let c = knobCentre(sc); let wp = sc.convert(c, to: nil)
            let hit = w.contentView!.hitTest(w.contentView!.superview!.convert(wp, from: nil))
            return "\(hit.map { String(describing: type(of: $0)) } ?? "nil") (scroller alpha \(sc.alphaValue), knob \(r(sc.rect(for: .knob))))"
        }
        _ = h
        print("TH8 before any scroll (settled): \(hitAtKnob())")
        s.contentView.scroll(to: NSPoint(x: 0, y: 100)); s.reflectScrolledClipView(s.contentView); s.flashScrollers()
        spin(0.1); print("TH8 0.1 s after flashScrollers: \(hitAtKnob())")
        spin(2.4); print("TH8 2.5 s after: \(hitAtKnob())")
        s.flashScrollers(); print("TH8 right after flashScrollers(): \(hitAtKnob())")
        close(w)
    }

    // TH9: scroller widths.
    print("=== TH9: scroller widths")
    print("TH9 legacy \(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)) overlay \(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay))")
    for style in [NSScroller.Style.legacy, .overlay] {
        if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }, style: style), let sc = s.verticalScroller {
            print("TH9 \(style == .legacy ? "legacy " : "overlay") scroller \(r(sc.frame)) knobSlot \(r(sc.rect(for: .knobSlot))) knob \(r(sc.rect(for: .knob))) controlSize \(sc.controlSize.rawValue)")
            close(w)
        }
    }

    // TH10: visibility during a still drag.
    print("=== TH10: overlay scroller's alphaValue sampled inside a 2 s still drag (pressed on the knob, no movement), then after the release")
    if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }, style: .overlay), let sc = s.verticalScroller {
        s.contentView.scroll(to: NSPoint(x: 0, y: 100)); s.reflectScrolledClipView(s.contentView); s.flashScrollers(); spin(0.2)
        let c = knobCentre(sc)
        var script: [(Double, Act)] = [(0.2, .sample("t=0.2s")), (0.7, .sample("t=0.7s")), (1.2, .sample("t=1.2s")), (1.7, .sample("t=1.7s")), (2.2, .sample("t=2.2s")), (2.3, .up(c))]
        script += [(2.6, .sample("t=2.6s (after up)")), (3.3, .sample("t=3.3s")), (4.2, .sample("t=4.2s"))]
        let lines = play(w, sc, down: c, script: script, sampler: { String(format: "alpha %.2f", sc.alphaValue) })
        spin(2.2)
        lines.forEach { print("TH10 \($0)") }
        close(w)
    }

    // TH11: first responder.
    print("=== TH11: the first responder before and after a knob drag, with a focused TextField above the scroll view")
    if let (w, _, s) = hostScroll(Focus(), size: CGSize(width: 200, height: 224)), let sc = s.verticalScroller {
        spin(0.4)
        print("TH11 before: firstResponder \(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")")
        let c = knobCentre(sc)
        _ = play(w, sc, down: c, script: [(0.1, .move(along(sc, c, 30))), (0.25, .up(along(sc, c, 30)))], sampler: { "" })
        print("TH11 after a drag of 30: offset \(off(s)) firstResponder \(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")")
        close(w)
    }

    // TH12: the binding during one drag.
    print("=== TH12: scrollPosition(id:) during one drag of five posted moves (every 0.2 s): the binding's writes")
    do {
        let m = Box(); idLog = []
        cancellables = [m.$id.sink { id in idLog.append(id.map { String($0) } ?? "nil") }]
        if let (w, _, s) = hostScroll(Posn(m: m)), let sc = s.verticalScroller {
            idLog = []
            let c = knobCentre(sc)
            let lines = play(w, sc, down: c, script: [
                (0.1, .move(along(sc, c, 20))), (0.3, .sample("move 1:")), (0.35, .move(along(sc, c, 40))), (0.55, .sample("move 2:")),
                (0.6, .move(along(sc, c, 60))), (0.8, .sample("move 3:")), (0.85, .move(along(sc, c, 80))), (1.05, .sample("move 4:")),
                (1.1, .move(along(sc, c, 100))), (1.3, .sample("move 5:")), (1.35, .up(along(sc, c, 100))),
            ], sampler: { "offset \(off(s)) id \(m.id.map { String($0) } ?? "nil") writes so far \(idLog)" })
            lines.forEach { print("TH12 \($0)") }
            print("TH12 all writes (one per change): \(idLog)")
            close(w)
        }
        cancellables = []
    }

    // TH13: RTL.
    print("=== TH13: where the vertical scroller sits under a right-to-left layout direction")
    for rtl in [false, true] {
        if let (w, _, s) = hostScroll(ScrollView { Rows(n: 100) }, rtl: rtl), let sc = s.verticalScroller {
            print("TH13 \(rtl ? "RTL" : "LTR"): scrollView \(r(s.frame)) verticalScroller \(r(sc.frame)) minX \(sc.frame.minX) knob \(r(sc.rect(for: .knob)))")
            close(w)
        }
    }
    fflush(stdout)
}

MainActor.assumeIsolated { probes() }
print("DONE")
