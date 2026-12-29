// SwiftUI probe: two edges of defaultScrollAnchor(.bottom) after the user has
// scrolled up (Bismuth gap 16): (E1) a shrink that CLAMPS the offset to the new
// end - does the scroller follow again? (E2) content shrinking to exactly the
// viewport's height - does it count as at its end?
//
// HOW TO RUN (ruling SA-O): as swiftui-default-scroll-anchor.swift
//
//   xcrun swiftc -O docs/probes/swiftui-default-scroll-anchor-edges.swift -o /tmp/dsae && /tmp/dsae
//
// Method as that probe's W arms: a user scroll is a real phased wheel event;
// rows are 20 points, the viewport 200. Each line reads offset / content /
// viewport / fromBottom after each step. "+20" appends 20 rows.
//
// RECORDED 2026-12-28, macOS 27 (Darwin 27.3.0), two runs, byte-identical.
//
// READING. E1: a shrink (rows removed, a block collapsed, the viewport grown) that
// clamps a scrolled-up offset to the new end FOLLOWS again (E1a-d, f, g, i); one
// that does not reach the offset does not (E1e). E2/E3: content exactly the
// viewport is at its end and what is added is followed, wherever the user had
// scrolled (E2a, b, e, g, E3a, c, e, g, h, i, o, p), except under .sizeChanges
// alone for a scroller that was never at the end (E2j, E3b, d). Content shorter
// than the viewport is followed only where an end ALIGNMENT places it (E2c, E3o
// yes; E2f, h, k, E3f, j, k, l, q no): growth from short to overflowing is placed
// by the alignment. E3n: with a .top alignment the growth AFTER that first one
// jumps to the end without the user having been there (MetalUI does not).
//
// WHOLE STDOUT:
//
//   === E1: scrolled up, then a shrink clamps the offset to the new end, then +20
//   E1a lazy, rows removed past the offset: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1652.0 content 2000.0 vp 200.0 fromBottom 148.0] | rows=80 [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | +20 [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0]
//   E1b eager, a 300 block above collapses: start [off 2100.0 content 2300.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1952.0 content 2300.0 vp 200.0 fromBottom 148.0] | block=0.0 [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | +20 [off 2200.0 content 2400.0 vp 200.0 fromBottom 0.0]
//   E1c eager, rows removed past the offset: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1652.0 content 2000.0 vp 200.0 fromBottom 148.0] | rows=80 [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | +20 [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0]
//   E1d lazy, viewport grows 200 -> 350: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 100 [off 1700.0 content 2000.0 vp 200.0 fromBottom 100.0] | viewport=350.0 [off 1650.0 content 2000.0 vp 350.0 fromBottom 0.0] | +20 [off 2050.0 content 2400.0 vp 350.0 fromBottom 0.0]
//   E1e control: shrink that does not reach the offset: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=95 [off 1400.0 content 1900.0 vp 200.0 fromBottom 300.0] | +20 [off 1400.0 content 2300.0 vp 200.0 fromBottom 700.0]
//   E1f lazy, clamp then a second shrink, then +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1652.0 content 2000.0 vp 200.0 fromBottom 148.0] | rows=80 [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | rows=75 [off 1300.0 content 1500.0 vp 200.0 fromBottom 0.0] | +20 [off 1700.0 content 1900.0 vp 200.0 fromBottom 0.0]
//   E1g lazy, clamp, +1, +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1652.0 content 2000.0 vp 200.0 fromBottom 148.0] | rows=80 [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | +1 [off 1420.0 content 1620.0 vp 200.0 fromBottom 0.0] | +20 [off 1820.0 content 2020.0 vp 200.0 fromBottom 0.0]
//   E1h control: clamp, then user wheels to the bottom, +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1652.0 content 2000.0 vp 200.0 fromBottom 148.0] | rows=80 [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | wheel to bottom [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | +20 [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0]
//   E1i .bottom for .sizeChanges, wheeled to bottom, up, clamp, +20: start [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | wheel to bottom [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 150 [off 1652.0 content 2000.0 vp 200.0 fromBottom 148.0] | rows=80 [off 1400.0 content 1600.0 vp 200.0 fromBottom 0.0] | +20 [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0]
//   === E2: scrolled up, then content shrinks to about the viewport, then grows
//   E2a lazy, exactly the viewport (10 rows): start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E2b eager, exactly the viewport: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E2c lazy, shorter (9 rows): start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=9 [off -20.0 content 180.0 vp 200.0 fromBottom 0.0] | +20 [off 380.0 content 580.0 vp 200.0 fromBottom 0.0]
//   E2d lazy, one row over (11 rows): start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=11 [off 20.0 content 220.0 vp 200.0 fromBottom 0.0] | +20 [off 420.0 content 620.0 vp 200.0 fromBottom 0.0]
//   E2e .top for .alignment, exactly the viewport: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E2f .top for .alignment, shorter (9 rows): start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=9 [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | +20 [off 0.0 content 580.0 vp 200.0 fromBottom 380.0]
//   E2g .sizeChanges only, exactly the viewport: start [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | wheel to bottom [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E2h .sizeChanges only, shorter: start [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | wheel to bottom [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=9 [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | +20 [off 0.0 content 580.0 vp 200.0 fromBottom 380.0]
//   E2i starts exactly at the viewport, +20: start [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E2j .sizeChanges only, starts exactly at the viewport, +20: start [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 0.0 content 600.0 vp 200.0 fromBottom 400.0]
//   E2k .top for .alignment, starts shorter, +20: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | +20 [off 0.0 content 500.0 vp 200.0 fromBottom 300.0]
//   E2l not scrolled, shrinks to exactly the viewport, +20 (control): start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   === E3: what decides the exact fit and a short start
//   E3a wheeled to the TOP, shrink to exact, +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 100000 [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3b .sizeChanges only, never scrolled (at the top), shrink to exact, +20: start [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 0.0 content 600.0 vp 200.0 fromBottom 400.0]
//   E3c .sizeChanges only, bottom then wheeled to the top, shrink to exact, +20: start [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | wheel to bottom [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 100000 [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3d .sizeChanges only, 9 rows -> 10 -> 30: start [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 0.0 content 600.0 vp 200.0 fromBottom 400.0]
//   E3e .top alignment, 9 rows -> 10 -> 30: start [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3f .top alignment, at the end, shrinks to 9, +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | rows=9 [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | +20 [off 0.0 content 580.0 vp 200.0 fromBottom 380.0]
//   E3g .top alignment, at the end, shrinks to exact, +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3h .top alignment, starts exact, +20: start [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3i .top alignment, wheeled to the top, shrink to exact, +20: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 100000 [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3j .initialOffset only, 5 rows, +20: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | +20 [off 0.0 content 500.0 vp 200.0 fromBottom 300.0]
//   E3k .initialOffset + .top alignment, 5 rows, +20: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | +20 [off 0.0 content 500.0 vp 200.0 fromBottom 300.0]
//   E3l .initialOffset + .sizeChanges, 5 rows, +20: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | +20 [off 0.0 content 500.0 vp 200.0 fromBottom 300.0]
//   E3m .top alignment, 5 rows -> 30, wheel to bottom, +20: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | +25 [off 0.0 content 600.0 vp 200.0 fromBottom 400.0] | wheel to bottom [off 400.0 content 600.0 vp 200.0 fromBottom 0.0] | +20 [off 800.0 content 1000.0 vp 200.0 fromBottom 0.0]
//   E3n .top alignment, 5 rows -> 30 -> 50 untouched: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | +25 [off 0.0 content 600.0 vp 200.0 fromBottom 400.0] | +20 [off 800.0 content 1000.0 vp 200.0 fromBottom 0.0]
//   E3o wheeled up, 9 rows -> 10 -> 30: start [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | wheel up 400 [off 1400.0 content 2000.0 vp 200.0 fromBottom 400.0] | rows=9 [off -20.0 content 180.0 vp 200.0 fromBottom 0.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3p .sizeChanges only, at the end, 9 rows -> 10 -> 30: start [off 0.0 content 2000.0 vp 200.0 fromBottom 1800.0] | wheel to bottom [off 1800.0 content 2000.0 vp 200.0 fromBottom 0.0] | rows=9 [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | +20 [off 400.0 content 600.0 vp 200.0 fromBottom 0.0]
//   E3q .top alignment, 5 rows -> 10 -> 9 -> 30: start [off 0.0 content 100.0 vp 200.0 fromBottom -100.0] | rows=10 [off 0.0 content 200.0 vp 200.0 fromBottom 0.0] | rows=9 [off 0.0 content 180.0 vp 200.0 fromBottom -20.0] | +21 [off 0.0 content 600.0 vp 200.0 fromBottom 400.0]
//   DONE

import SwiftUI
import AppKit

func spin(_ s: TimeInterval) { RunLoop.current.run(until: Date(timeIntervalSinceNow: s)) }

@MainActor final class Model: ObservableObject {
    @Published var n: Int
    @Published var block: CGFloat = 0
    @Published var height: CGFloat = 200
    init(_ n: Int) { self.n = n }
}
struct Row: View {
    let i: Int
    var body: some View { Color.blue.frame(height: 20).overlay(Text("\(i)").font(.system(size: 8))) }
}
/// A block above the rows whose height reads the model in its own body ("a row collapses").
struct Block: View {
    @ObservedObject var m: Model
    var body: some View { Color.red.frame(height: m.block) }
}
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    if let s = view as? NSScrollView { found.append(s) }
    for sub in view.subviews { found += scrollViews(in: sub) }
    return found
}
@MainActor func reading(_ h: NSView) -> String {
    guard let s = scrollViews(in: h).first, let d = s.documentView else { return "(no NSScrollView)" }
    let o = s.contentView.bounds.origin.y
    let ext = d.frame.height
    let vis = s.contentView.bounds.height
    return "off \(o) content \(ext) vp \(vis) fromBottom \(ext - vis - o)"
}
@MainActor func wheel(_ h: NSView, dy: Int32, steps: Int = 4) {
    guard let s = scrollViews(in: h).first else { return }
    s.window?.makeFirstResponder(s)
    for i in 0..<(steps + 1) {
        let last = i == steps
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: last ? 0 : -dy / Int32(steps), wheel2: 0, wheel3: 0) else { continue }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : (last ? 4 : 2))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        if let ev = NSEvent(cgEvent: cg) { s.scrollWheel(with: ev) }
        spin(0.05)
    }
    spin(0.5)
}
struct Host<Content: View>: View {
    @ObservedObject var m: Model
    let content: (Model) -> Content
    var body: some View { content(m) }
}

typealias Mod = (AnyView) -> AnyView
enum Step { case up(Int32), rows(Int), add(Int), block(CGFloat), height(CGFloat), bottom }

@MainActor func arm(_ name: String, count: Int = 100, lazy: Bool = true, block: CGFloat = 0,
                    mod: @escaping Mod = { AnyView($0.defaultScrollAnchor(.bottom)) }, _ steps: [Step]) {
    let m = Model(count)
    m.block = block
    let h = NSHostingView(rootView: Host(m: m) { m in
        mod(AnyView(ScrollView {
            if lazy {
                LazyVStack(spacing: 0) { ForEach(0..<m.n, id: \.self) { Row(i: $0) } }
            } else {
                VStack(spacing: 0) { Block(m: m); ForEach(0..<m.n, id: \.self) { Row(i: $0) } }
            }
        }))
        .frame(width: 200, height: m.height)
        .frame(width: 200, height: 400, alignment: .top)
    })
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = h
    w.orderFrontRegardless()
    spin(0.5)
    var line = "\(name): start [\(reading(h))]"
    for step in steps {
        let label: String
        switch step {
        case .up(let d): wheel(h, dy: -d); label = "wheel up \(d)"
        case .bottom: wheel(h, dy: 100000); label = "wheel to bottom"
        case .rows(let n): m.n = n; spin(0.5); label = "rows=\(n)"
        case .add(let n): m.n += n; spin(0.5); label = "+\(n)"
        case .block(let b): m.block = b; spin(0.5); label = "block=\(b)"
        case .height(let v): m.height = v; spin(0.5); label = "viewport=\(v)"
        }
        line += " | \(label) [\(reading(h))]"
    }
    print(line)
    w.orderOut(nil); w.contentView = nil; spin(0.05)
}

@MainActor func probes() {
    print("=== E1: scrolled up, then a shrink clamps the offset to the new end, then +20")
    arm("E1a lazy, rows removed past the offset", [.up(150), .rows(80), .add(20)])
    arm("E1b eager, a 300 block above collapses", lazy: false, block: 300, [.up(150), .block(0), .add(20)])
    arm("E1c eager, rows removed past the offset", lazy: false, [.up(150), .rows(80), .add(20)])
    arm("E1d lazy, viewport grows 200 -> 350", [.up(100), .height(350), .add(20)])
    arm("E1e control: shrink that does not reach the offset", [.up(400), .rows(95), .add(20)])
    arm("E1f lazy, clamp then a second shrink, then +20", [.up(150), .rows(80), .rows(75), .add(20)])
    arm("E1g lazy, clamp, +1, +20", [.up(150), .rows(80), .add(1), .add(20)])
    arm("E1h control: clamp, then user wheels to the bottom, +20", [.up(150), .rows(80), .bottom, .add(20)])
    arm("E1i .bottom for .sizeChanges, wheeled to bottom, up, clamp, +20",
        mod: { AnyView($0.defaultScrollAnchor(.bottom, for: .sizeChanges)) }, [.bottom, .up(150), .rows(80), .add(20)])
    print("=== E2: scrolled up, then content shrinks to about the viewport, then grows")
    arm("E2a lazy, exactly the viewport (10 rows)", [.up(400), .rows(10), .add(20)])
    arm("E2b eager, exactly the viewport", lazy: false, [.up(400), .rows(10), .add(20)])
    arm("E2c lazy, shorter (9 rows)", [.up(400), .rows(9), .add(20)])
    arm("E2d lazy, one row over (11 rows)", [.up(400), .rows(11), .add(20)])
    arm("E2e .top for .alignment, exactly the viewport",
        mod: { AnyView($0.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)) }, [.up(400), .rows(10), .add(20)])
    arm("E2f .top for .alignment, shorter (9 rows)",
        mod: { AnyView($0.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)) }, [.up(400), .rows(9), .add(20)])
    arm("E2g .sizeChanges only, exactly the viewport",
        mod: { AnyView($0.defaultScrollAnchor(.bottom, for: .sizeChanges)) }, [.bottom, .up(400), .rows(10), .add(20)])
    arm("E2h .sizeChanges only, shorter", mod: { AnyView($0.defaultScrollAnchor(.bottom, for: .sizeChanges)) }, [.bottom, .up(400), .rows(9), .add(20)])
    arm("E2i starts exactly at the viewport, +20", count: 10, [.add(20)])
    arm("E2j .sizeChanges only, starts exactly at the viewport, +20", count: 10,
        mod: { AnyView($0.defaultScrollAnchor(.bottom, for: .sizeChanges)) }, [.add(20)])
    arm("E2k .top for .alignment, starts shorter, +20", count: 5,
        mod: { AnyView($0.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)) }, [.add(20)])
    arm("E2l not scrolled, shrinks to exactly the viewport, +20 (control)", [.rows(10), .add(20)])
    print("=== E3: what decides the exact fit and a short start")
    let topAlign: Mod = { AnyView($0.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)) }
    let changes: Mod = { AnyView($0.defaultScrollAnchor(.bottom, for: .sizeChanges)) }
    let initialOnly: Mod = { AnyView($0.defaultScrollAnchor(.bottom, for: .initialOffset)) }
    arm("E3a wheeled to the TOP, shrink to exact, +20", [.up(100000), .rows(10), .add(20)])
    arm("E3b .sizeChanges only, never scrolled (at the top), shrink to exact, +20", mod: changes, [.rows(10), .add(20)])
    arm("E3c .sizeChanges only, bottom then wheeled to the top, shrink to exact, +20", mod: changes, [.bottom, .up(100000), .rows(10), .add(20)])
    arm("E3d .sizeChanges only, 9 rows -> 10 -> 30", count: 9, mod: changes, [.rows(10), .add(20)])
    arm("E3e .top alignment, 9 rows -> 10 -> 30", count: 9, mod: topAlign, [.rows(10), .add(20)])
    arm("E3f .top alignment, at the end, shrinks to 9, +20", mod: topAlign, [.rows(9), .add(20)])
    arm("E3g .top alignment, at the end, shrinks to exact, +20", mod: topAlign, [.rows(10), .add(20)])
    arm("E3h .top alignment, starts exact, +20", count: 10, mod: topAlign, [.add(20)])
    arm("E3i .top alignment, wheeled to the top, shrink to exact, +20", mod: topAlign, [.up(100000), .rows(10), .add(20)])
    arm("E3j .initialOffset only, 5 rows, +20", count: 5, mod: initialOnly, [.add(20)])
    arm("E3k .initialOffset + .top alignment, 5 rows, +20", count: 5,
        mod: { AnyView($0.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.top, for: .alignment)) }, [.add(20)])
    arm("E3l .initialOffset + .sizeChanges, 5 rows, +20", count: 5,
        mod: { AnyView($0.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.bottom, for: .sizeChanges)) }, [.add(20)])
    arm("E3m .top alignment, 5 rows -> 30, wheel to bottom, +20", count: 5, mod: topAlign, [.add(25), .bottom, .add(20)])
    arm("E3n .top alignment, 5 rows -> 30 -> 50 untouched", count: 5, mod: topAlign, [.add(25), .add(20)])
    arm("E3o wheeled up, 9 rows -> 10 -> 30", [.up(400), .rows(9), .rows(10), .add(20)])
    arm("E3p .sizeChanges only, at the end, 9 rows -> 10 -> 30", mod: changes, [.bottom, .rows(9), .rows(10), .add(20)])
    arm("E3q .top alignment, 5 rows -> 10 -> 9 -> 30", count: 5, mod: topAlign, [.rows(10), .rows(9), .add(21)])
    fflush(stdout)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
MainActor.assumeIsolated { probes() }
print("DONE")
