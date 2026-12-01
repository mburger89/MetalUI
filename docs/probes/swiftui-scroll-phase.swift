// SwiftUI probe (record 460, `SP-R`): what `onScrollPhaseChange` reports for a ScrollView, for MetalUI's `onScrollPhaseChange`
// (`docs/superpowers/2026-10-31-scroll-position-decisions.md`). Arms P1..P10.
//
// HOW TO RUN (ruling SA-O; needs a window server and an unlocked screen; about 50 seconds; an argument list selects arms, e.g. `P3 P8`):
//
//   /usr/bin/swift docs/probes/swiftui-scroll-phase.swift 2>&1 | grep -v 'Connection\]\|warning:\|deprecated\|^ *[0-9]* |\|^ *|\|note:\|WARNING'
//
// `/usr/bin/swift` is Apple's toolchain; a swift.org toolchain's JIT fails on SwiftUI symbols.
//
// METHOD (the TH arms of swiftui-scroll-thumb.swift). A titled key window under a `.regular` policy hosting a `ScrollView` of 100 rows of 20
// points in 200 (the NSScrollView found in the hosting view; the legacy style forced for the knob arms). Wheel events are CGEvents
// (`scrollWheelEvent2Source`, line units for a notch, pixel units with the scroll-phase fields for a trackpad) delivered with
// `NSScrollView.scrollWheel(with:)` from Timers; a knob or track press is a tracking loop inside `window.sendEvent(mouseDown)`, so its drag
// and release are posted from Timers (`play`). `[...]` lines are the probe's own marks, `a -> b` lines the `onScrollPhaseChange` action.
// Times are milliseconds since the arm began and vary run to run; everything else is identical across two runs (the one exception
// is the final offset of P8, which depends on when the glide was interrupted: 423 and 417).
//
// RECORDED 2026-12-01 by the record 460 session, macOS 27.2, Apple Swift 6.4.2, a 1x display, twice.
//
// THE READING, arm by arm.
// *   Every scroll view's action runs once at appearance with (idle, idle): old equals new. MetalUI does not report it (`SP-R`,
//     divergence 254).
// P1  A notched wheel event: idle -> interacting at the event, interacting -> idle about 100 ms after the LAST event (103 ms after
//     a single notch; 102 ms after the last of five notches 50 ms apart, which stayed interacting between). No other phase.
// P2  A trackpad gesture with no momentum: idle -> interacting at `began`, interacting -> idle at `ended`, in the same
//     instant. Never `.tracking`.
// P3  UNMEASURABLE HEADLESS for momentum: the posted momentum events (momentumPhase begin, continue, end after an ended gesture) moved
//     nothing (offset 100 after them as before) and reported nothing, delivered to the NSScrollView and through `NSWindow.sendEvent`
//     (which routed none of the gesture to the view at all: offset 0); `ended` read interacting -> idle. `.decelerating` and `.tracking`
//     (a `mayBegin` through `sendEvent` reached nothing, P3m) were never seen. MetalUI follows the documented meaning: momentum is
//     `.decelerating`, a gesture's `ended` waits a moment for it (`SP-R`).
// P4  A knob drag: idle -> interacting at the PRESS (4 ms; before any move), interacting -> idle at the release. The moves report nothing.
// P5  A track press (a page): idle -> interacting at the press, interacting -> idle about 185 ms after the release (AppKit's animated
//     page of 190 points; MetalUI's is instant, so its idle comes at the release).
// P5b UNMEASURABLE HEADLESS: a held press paged once and stopped (as `TH6`), interacting -> idle 200 ms after the press while the
//     posted button was still down. The repeat needs the hardware button.
// P6  A non-animated binding write (`scrollPosition(id:)`, 50 then 10) and P6b a non-animated `ScrollViewReader.scrollTo(60)` (the
//     offset moved to 1200) report NOTHING. A programmatic scroll is never a user phase.
// P7  `withAnimation { binding = 50 }` and P7b `withAnimation { proxy.scrollTo(60) }`: idle -> animating a millisecond after the write,
//     animating -> idle when the glide lands (405 ms of a 400 ms curve; 227 ms for the shorter distance of P7b).
// P8  A notch DURING an animated write: animating -> interacting at the event, interacting -> idle 6 to 16 ms later (not P1's 100:
//     the interrupted scroll has nothing left to wait for). The glide ends where it stands.
// P8b A knob press during the glide: animating -> interacting at the press, then interacting -> idle 3 ms later and the drag moved
//     nothing (this harness's tracking loop ended at once: a measured quirk, not copied; P4's press holds interacting).
// P9  `onScrollPhaseChange { old, new, context in }`: `context.geometry` is read AFTER the change: the `idle -> interacting` of a notch
//     holds the offset before it (0), the `interacting -> idle` after it (30); contentSize 2000 and visibleRect height 200
//     throughout; `context.velocity` is `(0, 0)` in every arm that could be posted (never nil). MetalUI has no `ScrollGeometry`
//     and no `onScrollGeometryChange`, so it does not add this overload (divergence 254).
// P10 Nested scrollers, the modifier on both: a notch over the inner reports the inner only (inner idle -> interacting -> idle); the
//     outer reports nothing (no chaining of the phase to an enclosing scroller that did not scroll).
//
// WHOLE STDOUT (lines of this comment start with //):
//
//   === P1 single notch
//   P1 single notch offset 30; transitions (time since start):
//      P1 single notch 22ms idle -> idle
//      P1 single notch 1126ms [notch]
//      P1 single notch 1126ms idle -> interacting
//      P1 single notch 1228ms interacting -> idle
//   === P1 burst of 5 notches 50 ms apart
//   P1 burst of 5 notches 50 ms apart offset 150; transitions (time since start):
//      P1 burst of 5 notches 50 ms apart 4ms idle -> idle
//      P1 burst of 5 notches 50 ms apart 1107ms [notch]
//      P1 burst of 5 notches 50 ms apart 1107ms idle -> interacting
//      P1 burst of 5 notches 50 ms apart 1157ms [notch]
//      P1 burst of 5 notches 50 ms apart 1208ms [notch]
//      P1 burst of 5 notches 50 ms apart 1258ms [notch]
//      P1 burst of 5 notches 50 ms apart 1307ms [notch]
//      P1 burst of 5 notches 50 ms apart 1409ms interacting -> idle
//   === P2 trackpad, no momentum: began, 4 changed (16 ms apart), ended
//   P2 offset 50; transitions (time since start):
//      P2 5ms idle -> idle
//      P2 1109ms [began]
//      P2 1110ms idle -> interacting
//      P2 1126ms [changed]
//      P2 1141ms [changed]
//      P2 1158ms [changed]
//      P2 1173ms [changed]
//      P2 1209ms [ended]
//      P2 1209ms interacting -> idle
//   === P3 trackpad with momentum, delivered to the NSScrollView: began, 4 changed, ended, momentum begin, 8 continue (16 ms), end
//   P3  offset 100; transitions (time since start):
//      P3  4ms idle -> idle
//      P3  1109ms [began] offset 0
//      P3  1109ms idle -> interacting
//      P3  1125ms [changed] offset 20
//      P3  1141ms [changed] offset 40
//      P3  1155ms [changed] offset 60
//      P3  1172ms [changed] offset 80
//      P3  1189ms [ended] offset 100
//      P3  1189ms interacting -> idle
//      P3  1198ms [momentum began] offset 100
//      P3  1215ms [momentum continue] offset 100
//      P3  1229ms [momentum continue] offset 100
//      P3  1246ms [momentum continue] offset 100
//      P3  1263ms [momentum continue] offset 100
//      P3  1279ms [momentum continue] offset 100
//      P3  1295ms [momentum continue] offset 100
//      P3  1310ms [momentum continue] offset 100
//      P3  1327ms [momentum continue] offset 100
//      P3  1348ms [momentum end] offset 100
//   === P3w trackpad with momentum, delivered through NSWindow.sendEvent: began, 4 changed, ended, momentum begin, 8 continue (16 ms), end
//   P3w offset 0; transitions (time since start):
//      P3w 4ms idle -> idle
//      P3w 1108ms [began] offset 0
//      P3w 1125ms [changed] offset 0
//      P3w 1142ms [changed] offset 0
//      P3w 1158ms [changed] offset 0
//      P3w 1174ms [changed] offset 0
//      P3w 1188ms [ended] offset 0
//      P3w 1199ms [momentum began] offset 0
//      P3w 1216ms [momentum continue] offset 0
//      P3w 1230ms [momentum continue] offset 0
//      P3w 1248ms [momentum continue] offset 0
//      P3w 1263ms [momentum continue] offset 0
//      P3w 1278ms [momentum continue] offset 0
//      P3w 1296ms [momentum continue] offset 0
//      P3w 1311ms [momentum continue] offset 0
//      P3w 1328ms [momentum continue] offset 0
//      P3w 1349ms [momentum end] offset 0
//   === P3m mayBegin (phase 128) then began, delivered through NSWindow.sendEvent
//   P3m offset 0; transitions (time since start):
//      P3m 4ms idle -> idle
//      P3m 1110ms [mayBegin]
//      P3m 1409ms [began]
//      P3m 1425ms [changed]
//      P3m 1459ms [ended]
//   === P4 thumb drag: press on the knob, three moves, release
//   P4 offset 651; transitions (time since start):
//      P4 5ms idle -> idle
//      P4 1007ms [press]
//      P4 1011ms idle -> interacting
//      P4 1107ms [posted drag]
//      P4 1207ms [posted drag]
//      P4 1307ms [posted drag]
//      P4 1407ms [posted up]
//      P4 1408ms interacting -> idle
//   === P5 track press (page): click below the knob and release at once
//   P5 offset 190; transitions (time since start):
//      P5 5ms idle -> idle
//      P5 1010ms [press]
//      P5 1010ms idle -> interacting
//      P5 1031ms [posted up]
//      P5 1216ms interacting -> idle
//   === P5b held track press (a posted event does not set the physical button; AppKit's repeat needs it): press, hold 1.0 s
//   P5b offset 190; transitions (time since start):
//      P5b 3ms idle -> idle
//      P5b 1006ms [press]
//      P5b 1006ms idle -> interacting
//      P5b 1212ms interacting -> idle
//      P5b 2007ms [held 1.0 s]
//      P5b 2108ms [posted up]
//   === P6 non-animated: binding write 50 (scrollPosition id), then a second write 10
//   P6 offset 200; transitions (time since start):
//      P6 4ms idle -> idle
//      P6 1107ms [binding = 50]
//      P6 1707ms [binding = 10]
//   === P6b non-animated ScrollViewReader.scrollTo(60) (a broken instrument headless per swiftui-lifecycle.swift: the offset says whether it moved)
//   P6b offset 1200; transitions (time since start):
//      P6b 3ms idle -> idle
//      P6b 1106ms [scrollTo 60]
//   === P7 animated: withAnimation { binding = 50 }
//   P7 offset 820; transitions (time since start):
//      P7 3ms idle -> idle
//      P7 1107ms [animated binding = 50]
//      P7 1108ms idle -> animating
//      P7 1513ms animating -> idle
//   === P7b animated: withAnimation { proxy.scrollTo(60) }
//   P7b offset 1200; transitions (time since start):
//      P7b 3ms idle -> idle
//      P7b 1108ms [animated scrollTo 60]
//      P7b 1108ms idle -> animating
//      P7b 1335ms animating -> idle
//   === P8 a wheel notch during an animated binding write (0.8 s glide, wheel at 300 ms)
//   P8 offset 423; transitions (time since start):
//      P8 3ms idle -> idle
//      P8 1109ms [animated binding = 80]
//      P8 1109ms idle -> animating
//      P8 1407ms [notch up]
//      P8 1407ms animating -> interacting
//      P8 1423ms interacting -> idle
//   === P8b a thumb drag during an animated binding write
//   P8b offset 488; transitions (time since start):
//      P8b 3ms idle -> idle
//      P8b 0ms [animated binding = 80]
//      P8b 0ms idle -> animating
//      P8b 302ms [press]
//      P8b 302ms animating -> interacting
//      P8b 305ms interacting -> idle
//      P8b 404ms [posted drag]
//      P8b 602ms [posted up]
//   === P9 the three-argument form (geometry and velocity at each change): notch, trackpad with momentum, thumb drag
//   P9 offset 542; transitions (time since start):
//      P9 3ms idle -> idle geometry offset 0 content 2000 visible 200 velocity (0, 0)
//      P9 1106ms [notch]
//      P9 1106ms idle -> interacting geometry offset 0 content 2000 visible 200 velocity (0, 0)
//      P9 1207ms interacting -> idle geometry offset 30 content 2000 visible 200 velocity (0, 0)
//      P9 2506ms [began]
//      P9 2506ms idle -> interacting geometry offset 30 content 2000 visible 200 velocity (0, 0)
//      P9 2522ms [changed]
//      P9 2537ms [changed]
//      P9 2554ms [changed]
//      P9 2586ms [ended]
//      P9 2586ms interacting -> idle geometry offset 110 content 2000 visible 200 velocity (0, 0)
//      P9 2596ms [momentum began]
//      P9 2612ms [momentum continue]
//      P9 2628ms [momentum continue]
//      P9 2644ms [momentum continue]
//      P9 2658ms [momentum continue]
//      P9 2706ms [momentum end]
//      P9 4006ms [press]
//      P9 4006ms idle -> interacting geometry offset 110 content 2000 visible 200 velocity (0, 0)
//      P9 4107ms [posted drag]
//      P9 4208ms [posted drag]
//      P9 4307ms [posted up]
//      P9 4307ms interacting -> idle geometry offset 542 content 2000 visible 200 velocity (0, 0)
//   === P10 nested: a notch over the inner scroller (outer has the modifier too)
//   P10 scroll views: 2
//   P10 offset 0; transitions (time since start):
//      P10 5ms outer idle -> idle
//      P10 5ms inner idle -> idle
//      P10 1110ms [notch on inner]
//      P10 1110ms inner idle -> interacting
//      P10 1211ms inner interacting -> idle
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
nonisolated(unsafe) var t0 = Date()
nonisolated(unsafe) var log: [String] = []
nonisolated(unsafe) var viaWindow = false
func stamp() -> Int { Int(Date().timeIntervalSince(t0) * 1000) }
func mark(_ s: String) { log.append("\(stamp())ms \(s)") }

@MainActor final class Box: ObservableObject { @Published var id: Int? = nil; var proxy: ScrollViewProxy? }

struct Rows: View {
    let n: Int
    var body: some View {
        VStack(spacing: 0) { ForEach(0..<n, id: \.self) { i in SwiftUI.Color(red: 0.5, green: Double(i % 10) / 10, blue: 0.5).frame(height: 20).id(i) } }
    }
}
struct Plain: View {
    var body: some View { ScrollView { Rows(n: 100) }.onScrollPhaseChange { o, n in mark("\(o) -> \(n)") } }
}
struct Ctx: View {
    var body: some View {
        ScrollView { Rows(n: 100) }.onScrollPhaseChange { o, n, c in
            mark("\(o) -> \(n) geometry offset \(Int(c.geometry.contentOffset.y)) content \(Int(c.geometry.contentSize.height)) visible \(Int(c.geometry.visibleRect.height)) velocity \(c.velocity.map { "(\(Int($0.dx)), \(Int($0.dy)))" } ?? "nil")")
        }
    }
}
struct Posn: View {
    @ObservedObject var m: Box
    var body: some View {
        ScrollViewReader { p in
            ScrollView { Rows(n: 100).scrollTargetLayout() }.scrollPosition(id: $m.id)
                .onScrollPhaseChange { o, n in mark("\(o) -> \(n)") }
                .onAppear { m.proxy = p }
        }
    }
}
struct Nested: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Rows(n: 5)
                ScrollView { Rows(n: 100) }.frame(height: 100).onScrollPhaseChange { o, n in mark("inner \(o) -> \(n)") }
                Rows(n: 100)
            }
        }.onScrollPhaseChange { o, n in mark("outer \(o) -> \(n)") }
    }
}

@MainActor func hostScroll<V: View>(_ v: V, size: CGSize = CGSize(width: 200, height: 200), style: NSScroller.Style? = .legacy) -> (NSWindow, NSHostingView<AnyView>, NSScrollView)? {
    let h = NSHostingView(rootView: AnyView(v))
    let win = NSWindow(contentRect: NSRect(x: 100, y: 100, width: size.width, height: size.height), styleMask: [.titled], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = h; win.makeKeyAndOrderFront(nil); spin(0.6)
    guard let s = scrollViews(in: h).first else { print("   no NSScrollView"); return nil }
    if let style { s.scrollerStyle = style; s.hasVerticalScroller = true; s.tile(); spin(0.4) }
    return (win, h, s)
}
@MainActor func close(_ w: NSWindow) { w.orderOut(nil); w.contentView = nil; spin(0.05) }
@MainActor func off(_ s: NSScrollView) -> Int { Int(s.contentView.bounds.origin.y.rounded()) }

/// A scroll-wheel event. `phase`/`momentum` are CGScrollPhase / CGMomentumScrollPhase raw values.
func wheel(dy: Int32, continuous: Bool, phase: Int64 = 0, momentum: Int64 = 0) -> NSEvent? {
    guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: continuous ? .pixel : .line, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) else { return nil }
    cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
    cg.location = CGPoint(x: 200, y: (NSScreen.main?.frame.height ?? 1080) - 200) // the window's centre (content 100,100 200x200)
    return NSEvent(cgEvent: cg)
}
@MainActor func deliver(_ w: NSWindow, _ s: NSScrollView, _ e: NSEvent?) {
    guard let e else { return }
    if viaWindow { w.sendEvent(e) } else { s.scrollWheel(with: e) }
}
@MainActor func begin(_ name: String) { print("=== \(name)"); log = []; t0 = Date() }
@MainActor func finish(_ name: String, _ s: NSScrollView, wait: Double = 1.5) {
    spin(wait)
    print("\(name) offset \(off(s)); transitions (time since start):")
    for l in log { print("   \(name) \(l)") }
    if log.isEmpty { print("   \(name) (none)") }
}
@MainActor func at(_ ms: Int, _ f: @escaping @MainActor () -> Void) {
    let tm = Timer(timeInterval: Double(ms) / 1000, repeats: false) { _ in MainActor.assumeIsolated { f() } }
    RunLoop.main.add(tm, forMode: .common)
}

enum Act { case move(NSPoint), up(NSPoint), sample(String) }
@MainActor func play(_ win: NSWindow, _ sc: NSScroller, down: NSPoint, script: [(Double, Act)]) {
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: sc.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    var timers: [Timer] = []
    var sawUp = false
    for (t, a) in script {
        let tm = Timer(timeInterval: t, repeats: false) { _ in
            MainActor.assumeIsolated {
                switch a {
                case .move(let p): NSApp.postEvent(mouse(.leftMouseDragged, p), atStart: false); mark("[posted drag]")
                case .up(let p): NSApp.postEvent(mouse(.leftMouseUp, p), atStart: false); mark("[posted up]")
                case .sample(let l): mark("[\(l)]")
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
    let t = Date()
    win.makeKeyAndOrderFront(nil)
    mark("[press]")
    win.sendEvent(mouse(.leftMouseDown, down))
    let looped = Date().timeIntervalSince(t)
    spin(max(0.3, last + 0.3 - looped))
    for t in timers { t.invalidate() }
    fail.invalidate()
    while NSApp.nextEvent(matching: .any, until: Date(), inMode: .default, dequeue: true) != nil {}
}
@MainActor func knobCentre(_ sc: NSScroller) -> NSPoint { let k = sc.rect(for: .knob); return NSPoint(x: k.midX, y: k.midY) }
@MainActor func along(_ sc: NSScroller, _ p: NSPoint, _ d: CGFloat) -> NSPoint { NSPoint(x: p.x, y: p.y + (sc.isFlipped ? d : -d)) }

func on(_ name: String) -> Bool { let a = CommandLine.arguments.dropFirst(); return a.isEmpty || a.contains(name) }
@MainActor func probes() {
    _ = NSApplication.shared; setvbuf(stdout, nil, _IOLBF, 0)
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)

    if on("P1") {
        for (name, count, gap) in [("P1 single notch", 1, 0), ("P1 burst of 5 notches 50 ms apart", 5, 50)] {
            begin(name)
            if let (w, _, s) = hostScroll(Plain()) {
                for i in 0..<count { at(100 + i * gap) { deliver(w, s, wheel(dy: -3, continuous: false)); mark("[notch]") } }
                finish(name, s); close(w)
            }
        }
    }
    if on("P2") {
        begin("P2 trackpad, no momentum: began, 4 changed (16 ms apart), ended")
        if let (w, _, s) = hostScroll(Plain()) {
            at(100) { deliver(w, s, wheel(dy: -10, continuous: true, phase: 1)); mark("[began]") }
            for i in 1...4 { at(100 + i * 16) { deliver(w, s, wheel(dy: -10, continuous: true, phase: 2)); mark("[changed]") } }
            at(200) { deliver(w, s, wheel(dy: 0, continuous: true, phase: 4)); mark("[ended]") }
            finish("P2", s); close(w)
        }
    }
    if on("P3") {
        for (name, via) in [("P3 trackpad with momentum, delivered to the NSScrollView", false), ("P3w trackpad with momentum, delivered through NSWindow.sendEvent", true)] {
            begin(name + ": began, 4 changed, ended, momentum begin, 8 continue (16 ms), end")
            viaWindow = via
            if let (w, _, s) = hostScroll(Plain()) {
                func off(_ l: String) { mark("[\(l)] offset \(Int(s.contentView.bounds.origin.y.rounded()))") }
                at(100) { deliver(w, s, wheel(dy: -20, continuous: true, phase: 1)); off("began") }
                for i in 1...4 { at(100 + i * 16) { deliver(w, s, wheel(dy: -20, continuous: true, phase: 2)); off("changed") } }
                at(180) { deliver(w, s, wheel(dy: 0, continuous: true, phase: 4)); off("ended") }
                at(190) { deliver(w, s, wheel(dy: -15, continuous: true, momentum: 1)); off("momentum began") }
                for i in 1...8 { at(190 + i * 16) { deliver(w, s, wheel(dy: -12 + Int32(i), continuous: true, momentum: 2)); off("momentum continue") } }
                at(340) { deliver(w, s, wheel(dy: 0, continuous: true, momentum: 3)); off("momentum end") }
                finish(String(name.prefix(3)), s); close(w)
            }
            viaWindow = false
        }
        for (name, via) in [("P3m mayBegin (phase 128) then began, delivered through NSWindow.sendEvent", true)] {
            begin(name)
            viaWindow = via
            if let (w, _, s) = hostScroll(Plain()) {
                at(100) { deliver(w, s, wheel(dy: 0, continuous: true, phase: 128)); mark("[mayBegin]") }
                at(400) { deliver(w, s, wheel(dy: -20, continuous: true, phase: 1)); mark("[began]") }
                at(416) { deliver(w, s, wheel(dy: -20, continuous: true, phase: 2)); mark("[changed]") }
                at(450) { deliver(w, s, wheel(dy: 0, continuous: true, phase: 4)); mark("[ended]") }
                finish("P3m", s); close(w)
            }
            viaWindow = false
        }
    }
    if on("P4") {
        begin("P4 thumb drag: press on the knob, three moves, release")
        if let (w, _, s) = hostScroll(Plain()), let sc = s.verticalScroller {
            let c = knobCentre(sc)
            play(w, sc, down: c, script: [(0.1, .move(along(sc, c, 20))), (0.2, .move(along(sc, c, 40))), (0.3, .move(along(sc, c, 60))), (0.4, .up(along(sc, c, 60)))])
            finish("P4", s); close(w)
        }
    }
    if on("P5") {
        begin("P5 track press (page): click below the knob and release at once")
        if let (w, _, s) = hostScroll(Plain()), let sc = s.verticalScroller {
            let slot = sc.rect(for: .knobSlot)
            let below = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.maxY - 20 : slot.minY + 20)
            play(w, sc, down: below, script: [(0.02, .up(below))])
            finish("P5", s); close(w)
        }
        begin("P5b held track press (a posted event does not set the physical button; AppKit's repeat needs it): press, hold 1.0 s")
        if let (w, _, s) = hostScroll(Plain()), let sc = s.verticalScroller {
            let slot = sc.rect(for: .knobSlot)
            let p = NSPoint(x: slot.midX, y: sc.isFlipped ? slot.minY + 150 : slot.maxY - 150)
            play(w, sc, down: p, script: [(1.0, .sample("held 1.0 s")), (1.1, .up(p))])
            finish("P5b", s); close(w)
        }
    }
    if on("P6") {
        begin("P6 non-animated: binding write 50 (scrollPosition id), then a second write 10")
        let m = Box()
        if let (w, _, s) = hostScroll(Posn(m: m)) {
            at(100) { m.id = 50; mark("[binding = 50]") }
            at(700) { m.id = 10; mark("[binding = 10]") }
            finish("P6", s, wait: 1.6); close(w)
        }
        begin("P6b non-animated ScrollViewReader.scrollTo(60) (a broken instrument headless per swiftui-lifecycle.swift: the offset says whether it moved)")
        let m2 = Box()
        if let (w, _, s) = hostScroll(Posn(m: m2)) {
            at(100) { m2.proxy?.scrollTo(60, anchor: .top); mark("[scrollTo 60]") }
            finish("P6b", s); close(w)
        }
    }
    if on("P7") {
        begin("P7 animated: withAnimation { binding = 50 }")
        let m = Box()
        if let (w, _, s) = hostScroll(Posn(m: m)) {
            at(100) { withAnimation(.easeInOut(duration: 0.4)) { m.id = 50 }; mark("[animated binding = 50]") }
            finish("P7", s, wait: 2.0); close(w)
        }
        begin("P7b animated: withAnimation { proxy.scrollTo(60) }")
        let m2 = Box()
        if let (w, _, s) = hostScroll(Posn(m: m2)) {
            at(100) { withAnimation(.easeInOut(duration: 0.4)) { m2.proxy?.scrollTo(60, anchor: .top) }; mark("[animated scrollTo 60]") }
            finish("P7b", s, wait: 2.0); close(w)
        }
    }
    if on("P8") {
        begin("P8 a wheel notch during an animated binding write (0.8 s glide, wheel at 300 ms)")
        let m = Box()
        if let (w, _, s) = hostScroll(Posn(m: m)) {
            at(100) { withAnimation(.easeInOut(duration: 0.8)) { m.id = 80 }; mark("[animated binding = 80]") }
            at(400) { deliver(w, s, wheel(dy: 3, continuous: false)); mark("[notch up]") }
            finish("P8", s, wait: 2.5); close(w)
        }
        begin("P8b a thumb drag during an animated binding write")
        let m2 = Box()
        if let (w, _, s) = hostScroll(Posn(m: m2)), let sc = s.verticalScroller {
            t0 = Date()
            withAnimation(.easeInOut(duration: 1.2)) { m2.id = 80 }; mark("[animated binding = 80]")
            spin(0.3)
            let c = knobCentre(sc)
            play(w, sc, down: c, script: [(0.1, .move(along(sc, c, 30))), (0.3, .up(along(sc, c, 30)))])
            finish("P8b", s, wait: 2.0); close(w)
        }
    }
    if on("P9") {
        begin("P9 the three-argument form (geometry and velocity at each change): notch, trackpad with momentum, thumb drag")
        if let (w, _, s) = hostScroll(Ctx()), let sc = s.verticalScroller {
            at(100) { deliver(w, s, wheel(dy: -3, continuous: false)); mark("[notch]") }
            at(1500) { deliver(w, s, wheel(dy: -20, continuous: true, phase: 1)); mark("[began]") }
            for i in 1...3 { at(1500 + i * 16) { deliver(w, s, wheel(dy: -20, continuous: true, phase: 2)); mark("[changed]") } }
            at(1580) { deliver(w, s, wheel(dy: 0, continuous: true, phase: 4)); mark("[ended]") }
            at(1590) { deliver(w, s, wheel(dy: -15, continuous: true, momentum: 1)); mark("[momentum began]") }
            for i in 1...4 { at(1590 + i * 16) { deliver(w, s, wheel(dy: -10, continuous: true, momentum: 2)); mark("[momentum continue]") } }
            at(1700) { deliver(w, s, wheel(dy: 0, continuous: true, momentum: 3)); mark("[momentum end]") }
            spin(3.0)
            let c = knobCentre(sc)
            play(w, sc, down: c, script: [(0.1, .move(along(sc, c, 20))), (0.2, .move(along(sc, c, 40))), (0.3, .up(along(sc, c, 40)))])
            finish("P9", s); close(w)
        }
    }
    if on("P10") {
        begin("P10 nested: a notch over the inner scroller (outer has the modifier too)")
        if let (w, _, s) = hostScroll(Nested()) {
            let all = scrollViews(in: w.contentView!)
            print("P10 scroll views: \(all.count)")
            if let inner = all.last {
                at(100) { deliver(w, inner, wheel(dy: -3, continuous: false)); mark("[notch on inner]") }
            }
            finish("P10", s); close(w)
        }
    }
    fflush(stdout)
}

MainActor.assumeIsolated { probes() }
print("DONE")
