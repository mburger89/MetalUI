// SwiftUI probe: does a scrolled container keep its place when an item is inserted at index 0 (Plexus report)?
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-lazy-prepend.swift
//
// `/usr/bin/swift` is Apple's toolchain.
//
// METHOD. Each arm hosts a fresh ScrollView in a 200x200 borderless NSWindow (opened in front, not key, closed after the
// arm). Items are 60 long with 0 spacing; ids 0..<n, the inserted item has id 100. Each item carries an
// `NSViewRepresentable` marker whose frame is read in the NSScrollView clip view's coordinates. `offset` is the clip
// view's origin on the axis; `lead` is the id covering the viewport's leading edge and `(x)` where its own leading edge
// sits relative to the viewport's. A scroll is `NSClipView.scroll(to:)` (no events posted), except the "wheeled" arms (`k`, `j1`), which hand a
// `CGEvent`-made scroll event straight to the scroll view (`scrollWheel(with:)`, nothing posted): only those make SwiftUI
// write a `scrollPosition` binding or release a `defaultScrollAnchor`. The insert is an `ObservableObject` write without
// animation, of one item (id 100) or, in `i5`..`i7`, two (100, 101). `header` arms (`h`) put a 40-long view before the
// stack in the same scroller; `grid` arms (`i`, `j`) are a `LazyVGrid`/`LazyHGrid` of two 100-wide tracks over 40 items;
// `nested` arms (`n1`, `n2`) wrap the header and the stack in an outer lazy stack, each its own unit, and `n3`, `n4` put
// both in one eager stack that is the outer lazy stack's only unit.
//
// The arms after `g2` were added with ruling `LZ-AC`; the whole run was repeated twice, identical.
//
// RECORDED 2026-12-23, macOS 27.2.1, swift-driver version: 1.168.6 Apple Swift version 6.4.4 (swiftlang-6.4.4.3.6 clang-2100.5.3.3), Target: arm64-apple-macosx27.2.0. Run twice, exit 0, identical stdout.
//
// THE READING.
// 1. At offset 0 an insert at index 0 SHOWS the new item, lazy or eager, on both axes (a, a2, c, d0, e, f): no anchoring.
// 2. At any offset above 0 (g: 1 point; g2: 30; b, d, e2, f2: 330) a LAZY stack keeps what is on screen (offset grows by
//    the new item's 60); an eager stack keeps its offset, so its content moves by one item.
// 3. With a scrollPosition id held (d1: id 0 written; k: id 0 reported after a wheel away and back) the lazy stack keeps
//    that item in view even at offset 0.
// 4. d2, incidental: writing id 5 from offset 0 with no anchor lands at 160 (item 5 at the TRAILING edge), not 300.
//    d0, d: a clip-view scroll never wrote the binding, so those arms do not measure an engaged position.
// 5. A header above the stack: at offset 0 the new item shows (h); at offset 20, inside the header, it STILL shows with
//    the offset kept (h1); at 330 the lazy stack anchors (h2). So SwiftUI asks whether the STACK is scrolled, not the
//    scroller.
// 6. Grids: at offset 0 the new items show (i, i1, i5); in the middle a lazy grid keeps its first visible item's line
//    (i2: one item, offset unchanged; i6: two items, 330 -> 390); a written id holds (i7; i4 cannot tell). i3: at offset 30
//    one item does not move the offset.
// 7. defaultScrollAnchor(.bottom): after a clip-view scroll to 0 the scroller is still pinned and jumps to the end (j);
//    released by a wheel and at offset 0 it shows the new item (j1).
//
// 8. Nested in a lazy stack (n1..n4) the answer is the same as in 5: with the offset inside a header above the inner
//    stack the new item shows and the offset is kept, whether the header is a unit of its own (n1) or shares the stack's
//    unit (n3); scrolled into the inner stack it anchors (n2, n4).
//
// WHOLE STDOUT:
//
//   a offset 0 H Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a offset 0 H eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a offset 0 V Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a offset 0 V eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a2 scrolled then back to 0 H Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a2 scrolled then back to 0 H eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a2 scrolled then back to 0 V Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   a2 scrolled then back to 0 V eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   b middle H Lazy: offset 330 lead 5(-30) -> offset 390 lead 5(-30)
//   b middle H eager: offset 330 lead 5(-30) -> offset 330 lead 4(-30)
//   b middle V Lazy: offset 330 lead 5(-30) -> offset 390 lead 5(-30)
//   b middle V eager: offset 330 lead 5(-30) -> offset 330 lead 4(-30)
//   c fits H Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   c fits H eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   c fits V Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   c fits V eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   d0 scrollPosition offset 0 H Lazy: offset 0 lead 0(0) id nil -> offset 0 lead 100(0) id nil
//   d0 scrollPosition offset 0 H eager: offset 0 lead 0(0) id nil -> offset 0 lead 100(0) id nil
//   d0 scrollPosition offset 0 V Lazy: offset 0 lead 0(0) id nil -> offset 0 lead 100(0) id nil
//   d0 scrollPosition offset 0 V eager: offset 0 lead 0(0) id nil -> offset 0 lead 100(0) id nil
//   d scrollPosition middle H Lazy: offset 330 lead 5(-30) id nil -> offset 390 lead 5(-30) id nil
//   d scrollPosition middle H eager: offset 330 lead 5(-30) id nil -> offset 330 lead 4(-30) id nil
//   d scrollPosition middle V Lazy: offset 330 lead 5(-30) id nil -> offset 390 lead 5(-30) id nil
//   d scrollPosition middle V eager: offset 330 lead 5(-30) id nil -> offset 330 lead 4(-30) id nil
//   e defaultScrollAnchor offset 0 H Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   e defaultScrollAnchor offset 0 H eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   e defaultScrollAnchor offset 0 V Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   e defaultScrollAnchor offset 0 V eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   e2 defaultScrollAnchor middle H Lazy: offset 330 lead 5(-30) -> offset 390 lead 5(-30)
//   e2 defaultScrollAnchor middle H eager: offset 330 lead 5(-30) -> offset 330 lead 4(-30)
//   e2 defaultScrollAnchor middle V Lazy: offset 330 lead 5(-30) -> offset 390 lead 5(-30)
//   e2 defaultScrollAnchor middle V eager: offset 330 lead 5(-30) -> offset 330 lead 4(-30)
//   f scrollTargetLayout offset 0 H Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   f scrollTargetLayout offset 0 H eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   f scrollTargetLayout offset 0 V Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   f scrollTargetLayout offset 0 V eager: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   f2 scrollTargetLayout middle H Lazy: offset 330 lead 5(-30) -> offset 390 lead 5(-30)
//   f2 scrollTargetLayout middle H eager: offset 330 lead 5(-30) -> offset 330 lead 4(-30)
//   f2 scrollTargetLayout middle V Lazy: offset 330 lead 5(-30) -> offset 390 lead 5(-30)
//   f2 scrollTargetLayout middle V eager: offset 330 lead 5(-30) -> offset 330 lead 4(-30)
//   d1 scrollPosition written 0 H Lazy: offset 0 lead 0(0) id 0 -> offset 60 lead 0(0) id 0
//   d1 scrollPosition written 0 H eager: offset 0 lead 0(0) id 0 -> offset 0 lead 100(0) id 0
//   d1 scrollPosition written 0 V Lazy: offset 0 lead 0(0) id 0 -> offset 60 lead 0(0) id 0
//   d1 scrollPosition written 0 V eager: offset 0 lead 0(0) id 0 -> offset 0 lead 100(0) id 0
//   d2 scrollPosition written 5 H Lazy: offset 160 lead 2(-40) id 5 -> offset 220 lead 2(-40) id 5
//   d2 scrollPosition written 5 H eager: offset 160 lead 2(-40) id 5 -> offset 160 lead 1(-40) id 5
//   d2 scrollPosition written 5 V Lazy: offset 160 lead 2(-40) id 5 -> offset 220 lead 2(-40) id 5
//   d2 scrollPosition written 5 V eager: offset 160 lead 2(-40) id 5 -> offset 160 lead 1(-40) id 5
//   g offset 1 H Lazy: offset 1 lead 0(-1) -> offset 61 lead 0(-1)
//   g offset 1 H eager: offset 1 lead 0(-1) -> offset 1 lead 100(-1)
//   g offset 1 V Lazy: offset 1 lead 0(-1) -> offset 61 lead 0(-1)
//   g offset 1 V eager: offset 1 lead 0(-1) -> offset 1 lead 100(-1)
//   g2 offset 30 H Lazy: offset 30 lead 0(-30) -> offset 90 lead 0(-30)
//   g2 offset 30 H eager: offset 30 lead 0(-30) -> offset 30 lead 100(-30)
//   g2 offset 30 V Lazy: offset 30 lead 0(-30) -> offset 90 lead 0(-30)
//   g2 offset 30 V eager: offset 30 lead 0(-30) -> offset 30 lead 100(-30)
//   h header offset 0 H Lazy: offset 0 lead 0(40) -> offset 0 lead 100(40)
//   h header offset 0 H eager: offset 0 lead 0(40) -> offset 0 lead 100(40)
//   h header offset 0 V Lazy: offset 0 lead 0(40) -> offset 0 lead 100(40)
//   h header offset 0 V eager: offset 0 lead 0(40) -> offset 0 lead 100(40)
//   h1 header offset 20 H Lazy: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   h1 header offset 20 H eager: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   h1 header offset 20 V Lazy: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   h1 header offset 20 V eager: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   h2 header middle H Lazy: offset 330 lead 4(-50) -> offset 390 lead 4(-50)
//   h2 header middle H eager: offset 330 lead 4(-50) -> offset 330 lead 3(-50)
//   h2 header middle V Lazy: offset 330 lead 4(-50) -> offset 390 lead 4(-50)
//   h2 header middle V eager: offset 330 lead 4(-50) -> offset 330 lead 3(-50)
//   n1 nested, offset 20 above the stack H Lazy: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   n2 nested middle H Lazy: offset 330 lead 4(-50) -> offset 390 lead 4(-50)
//   n3 header and stack in one unit, offset 20 H Lazy: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   n4 header and stack in one unit, middle H Lazy: offset 330 lead 4(-50) -> offset 390 lead 4(-50)
//   n1 nested, offset 20 above the stack V Lazy: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   n2 nested middle V Lazy: offset 330 lead 4(-50) -> offset 390 lead 4(-50)
//   n3 header and stack in one unit, offset 20 V Lazy: offset 20 lead 0(20) -> offset 20 lead 100(20)
//   n4 header and stack in one unit, middle V Lazy: offset 330 lead 4(-50) -> offset 390 lead 4(-50)
//   i grid offset 0 H Lazy: offset 0 lead 0(0)+1(0) -> offset 0 lead 0(0)+100(0)
//   i grid offset 0 V Lazy: offset 0 lead 0(0)+1(0) -> offset 0 lead 0(0)+100(0)
//   i1 grid scrolled then back to 0 H Lazy: offset 0 lead 0(0)+1(0) -> offset 0 lead 0(0)+8(0)+9(0)+100(0)
//   i1 grid scrolled then back to 0 V Lazy: offset 0 lead 0(0)+1(0) -> offset 0 lead 0(0)+8(0)+9(0)+100(0)
//   i2 grid middle H Lazy: offset 330 lead 10(-30)+11(-30) -> offset 330 lead 9(-30)+10(-30)
//   i2 grid middle V Lazy: offset 330 lead 10(-30)+11(-30) -> offset 330 lead 9(-30)+10(-30)
//   i3 grid offset 30 H Lazy: offset 30 lead 0(-30)+1(-30) -> offset 30 lead 0(-30)+100(-30)
//   i3 grid offset 30 V Lazy: offset 30 lead 0(-30)+1(-30) -> offset 30 lead 0(-30)+100(-30)
//   i4 grid scrollPosition written 0 H Lazy: offset 0 lead 0(0)+1(0) id 0 -> offset 0 lead 0(0)+100(0) id 0
//   i4 grid scrollPosition written 0 V Lazy: offset 0 lead 0(0)+1(0) id 0 -> offset 0 lead 0(0)+100(0) id 0
//   j bottom anchor scrolled to 0 H Lazy: offset 0 lead 0(0) -> offset 1060 lead 16(-40)
//     (wheel away: offset 120 lead 2(0) id 2)
//   k scrollPosition wheeled back to 0 H Lazy: offset 0 lead 0(0) id 0 -> offset 60 lead 0(0) id 0
//   j1 bottom anchor wheeled to 0 H Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   j bottom anchor scrolled to 0 V Lazy: offset 0 lead 0(0) -> offset 1060 lead 16(-40)
//     (wheel away: offset 120 lead 2(0) id 2)
//   k scrollPosition wheeled back to 0 V Lazy: offset 0 lead 0(0) id 0 -> offset 60 lead 0(0) id 0
//   j1 bottom anchor wheeled to 0 V Lazy: offset 0 lead 0(0) -> offset 0 lead 100(0)
//   i5 grid offset 0, two inserted H Lazy: offset 0 lead 0(0)+1(0) -> offset 0 lead 100(0)+101(0)
//   i6 grid middle, two inserted H Lazy: offset 330 lead 10(-30)+11(-30) -> offset 390 lead 10(-30)+11(-30)
//   i7 grid scrollPosition written 0, two inserted H Lazy: offset 0 lead 0(0)+1(0) id 0 -> offset 60 lead 0(0)+1(0) id 0
//   i5 grid offset 0, two inserted V Lazy: offset 0 lead 0(0)+1(0) -> offset 0 lead 100(0)+101(0)
//   i6 grid middle, two inserted V Lazy: offset 330 lead 10(-30)+11(-30) -> offset 390 lead 10(-30)+11(-30)
//   i7 grid scrollPosition written 0, two inserted V Lazy: offset 0 lead 0(0)+1(0) id 0 -> offset 60 lead 0(0)+1(0) id 0
import AppKit
import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var items: [Int] = []
    @Published var position: Int?
}
final class Weak { weak var view: NSView?; init(_ v: NSView) { view = v } }
@MainActor var markers: [Int: [Weak]] = [:]
struct Mark: NSViewRepresentable {
    let id: Int
    func makeNSView(context: Context) -> NSView { let v = NSView(); markers[id, default: []].append(Weak(v)); return v }
    func updateNSView(_ v: NSView, context: Context) {}
}
enum Kind: String, CaseIterable { case lazy = "Lazy", eager = "eager" }
enum Mod: String { case none, position, anchor, targets, bottom }
enum Shape { case stack, header, grid, nested, nestedRow }

struct Probe: View {
    @ObservedObject var m: Model
    let horizontal: Bool, kind: Kind, mod: Mod
    var shape = Shape.stack
    var cells: some View {
        ForEach(m.items, id: \.self) { i in
            SwiftUI.Color.gray.frame(width: horizontal ? 60 : 200, height: horizontal ? 200 : 60).overlay(Mark(id: i))
        }
    }
    var gridCells: some View {
        ForEach(m.items, id: \.self) { i in
            SwiftUI.Color.gray.frame(width: horizontal ? 60 : 100, height: horizontal ? 100 : 60).overlay(Mark(id: i))
        }
    }
    var tracks: [GridItem] { [GridItem(.fixed(100), spacing: 0), GridItem(.fixed(100), spacing: 0)] }
    /// `header`: a 40-long view above (before) the stack in the same scroller. `grid`: two tracks of 100.
    @ViewBuilder var content: some View {
        switch shape {
        case .stack: stack
        case .header:
            let head = SwiftUI.Color.red.frame(width: horizontal ? 40 : 200, height: horizontal ? 200 : 40)
            if horizontal { HStack(spacing: 0) { head; stack } } else { VStack(spacing: 0) { head; stack } }
        case .nested, .nestedRow:
            // an outer lazy stack around the header and the stack: each its own unit (`n1`, `n2`), or both in ONE unit (`n3`, `n4`)
            let head = SwiftUI.Color.red.frame(width: horizontal ? 40 : 200, height: horizontal ? 200 : 40)
            if shape == .nested {
                if horizontal { LazyHStack(spacing: 0) { head; stack } } else { LazyVStack(spacing: 0) { head; stack } }
            } else if horizontal { LazyHStack(spacing: 0) { HStack(spacing: 0) { head; stack } } }
            else { LazyVStack(spacing: 0) { VStack(spacing: 0) { head; stack } } }
        case .grid:
            if horizontal { LazyHGrid(rows: tracks, spacing: 0) { gridCells } }
            else { LazyVGrid(columns: tracks, spacing: 0) { gridCells } }
        }
    }
    @ViewBuilder var stack: some View {
        switch (horizontal, kind) {
        case (true, .lazy): LazyHStack(spacing: 0) { cells }
        case (true, .eager): HStack(spacing: 0) { cells }
        case (false, .lazy): LazyVStack(spacing: 0) { cells }
        case (false, .eager): VStack(spacing: 0) { cells }
        }
    }
    var body: some View {
        let scroll = ScrollView(horizontal ? .horizontal : .vertical) {
            if mod == .targets || mod == .position { content.scrollTargetLayout() } else { content }
        }
        switch mod {
        case .position: scroll.scrollPosition(id: $m.position)
        case .anchor: scroll.defaultScrollAnchor(horizontal ? .leading : .top)
        case .bottom: scroll.defaultScrollAnchor(horizontal ? .trailing : .bottom)
        default: scroll
        }
    }
}

@MainActor func spin(_ s: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func scrollView(in view: NSView) -> NSScrollView? {
    if let s = view as? NSScrollView { return s }
    for sub in view.subviews { if let s = scrollView(in: sub) { return s } }
    return nil
}
@MainActor func state(_ s: NSScrollView, _ horizontal: Bool, _ m: Model, _ mod: Mod, _ shape: Shape = .stack) -> String {
    let clip = s.contentView
    let offset = horizontal ? clip.bounds.origin.x : clip.bounds.origin.y
    var lead = "none"
    for (id, views) in markers.sorted(by: { $0.key < $1.key }) {
        for v in views.compactMap({ $0.view }) where v.window != nil {
            let r = v.convert(v.bounds, to: clip)
            let start = (horizontal ? r.minX : r.minY) - offset
            if start <= 0.5 && start + (horizontal ? r.width : r.height) > 0.5 {
                // a grid line holds two items: name both
                lead = shape == .grid && lead != "none" ? "\(lead)+\(id)(\(Int(start.rounded())))" : "\(id)(\(Int(start.rounded())))"
            }
        }
    }
    // content that does not reach the leading edge: name the first attached item instead
    if lead == "none" {
        let all = markers.flatMap { id, vs in vs.compactMap { $0.view }.filter { $0.window != nil }.map { v -> (Int, CGFloat) in
            let r = v.convert(v.bounds, to: clip); return (id, (horizontal ? r.minX : r.minY) - offset) } }
        if let f = all.min(by: { $0.1 < $1.1 }) { lead = "\(f.0)(\(Int(f.1.rounded())))" }
    }
    return "offset \(Int(offset.rounded())) lead \(lead)" + (mod == .position ? " id \(m.position.map(String.init) ?? "nil")" : "")
}

enum Start { case atZero, middle, scrolledBack, fits, small, write0, write5, onePoint, twenty, wheelBack, wheelTop }
@MainActor func arm(_ name: String, _ start: Start, _ mod: Mod, _ horizontal: Bool, _ kind: Kind, _ shape: Shape = .stack, inserted: Int = 1) {
    markers = [:]
    let m = Model()
    m.items = Array(0..<(start == .fits ? 2 : shape == .grid ? 40 : 20))
    let h = NSHostingView(rootView: Probe(m: m, horizontal: horizontal, kind: kind, mod: mod, shape: shape))
    let win = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = h
    win.orderFrontRegardless()
    spin()
    defer { win.orderOut(nil); win.contentView = nil; win.close(); spin(0.05) }
    guard let s = scrollView(in: h) else { print("\(name): no NSScrollView"); return }
    func scroll(_ v: CGFloat) {
        for d in [v, v + 1, v] {
            s.contentView.scroll(to: horizontal ? NSPoint(x: d, y: 0) : NSPoint(x: 0, y: d))
            s.reflectScrolledClipView(s.contentView); spin(0.15)
        }
        spin(0.3)
    }
    if start == .middle { scroll(330) }
    if start == .scrolledBack { scroll(330); scroll(0) }
    if start == .small { scroll(30) }
    if start == .onePoint { scroll(1) }
    if start == .twenty { scroll(20) }
    // A wheel scroll handed to the scroll view itself (no event is posted): SwiftUI then writes the binding.
    func wheel(_ points: Int32) {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                               wheel1: horizontal ? 0 : points, wheel2: horizontal ? points : 0, wheel3: 0),
              let event = NSEvent(cgEvent: cg) else { return }
        s.scrollWheel(with: event)
        spin(0.5)
    }
    if start == .wheelTop { wheel(2000) }
    if start == .wheelBack { wheel(-120); print("  (wheel away: \(state(s, horizontal, m, mod, shape)))"); wheel(400) }
    if start == .write0 { scroll(330); m.position = 0; spin(0.8) }
    if start == .write5 { m.position = 5; spin(0.8) }
    let before = state(s, horizontal, m, mod, shape)
    m.items.insert(contentsOf: (0..<inserted).map { 100 + $0 }, at: 0)
    spin(0.8)
    let after = state(s, horizontal, m, mod, shape)
    print("\(name) \(horizontal ? "H" : "V") \(kind.rawValue): \(before) -> \(after)")
}

@MainActor func run() {
    NSApplication.shared.setActivationPolicy(.accessory)
    let arms: [(String, Start, Mod)] = [
        ("a offset 0", .atZero, .none), ("a2 scrolled then back to 0", .scrolledBack, .none), ("b middle", .middle, .none),
        ("c fits", .fits, .none), ("d0 scrollPosition offset 0", .atZero, .position), ("d scrollPosition middle", .middle, .position),
        ("e defaultScrollAnchor offset 0", .atZero, .anchor), ("e2 defaultScrollAnchor middle", .middle, .anchor),
        ("f scrollTargetLayout offset 0", .atZero, .targets), ("f2 scrollTargetLayout middle", .middle, .targets),
        ("d1 scrollPosition written 0", .write0, .position), ("d2 scrollPosition written 5", .write5, .position),
        ("g offset 1", .onePoint, .none), ("g2 offset 30", .small, .none),
    ]
    for (name, start, mod) in arms {
        for horizontal in [true, false] {
            for kind in Kind.allCases { arm(name, start, mod, horizontal, kind) }
        }
    }
    let headers: [(String, Start, Mod)] = [
        ("h header offset 0", .atZero, .none), ("h1 header offset 20", .twenty, .none), ("h2 header middle", .middle, .none),
    ]
    for (name, start, mod) in headers {
        for horizontal in [true, false] {
            for kind in Kind.allCases { arm(name, start, mod, horizontal, kind, .header) }
        }
    }
    for horizontal in [true, false] {
        arm("n1 nested, offset 20 above the stack", .twenty, .none, horizontal, .lazy, .nested)
        arm("n2 nested middle", .middle, .none, horizontal, .lazy, .nested)
        arm("n3 header and stack in one unit, offset 20", .twenty, .none, horizontal, .lazy, .nestedRow)
        arm("n4 header and stack in one unit, middle", .middle, .none, horizontal, .lazy, .nestedRow)
    }
    let grids: [(String, Start, Mod)] = [
        ("i grid offset 0", .atZero, .none), ("i1 grid scrolled then back to 0", .scrolledBack, .none),
        ("i2 grid middle", .middle, .none), ("i3 grid offset 30", .small, .none), ("i4 grid scrollPosition written 0", .write0, .position),
    ]
    for (name, start, mod) in grids {
        for horizontal in [true, false] { arm(name, start, mod, horizontal, .lazy, .grid) }
    }
    for horizontal in [true, false] {
        arm("j bottom anchor scrolled to 0", .scrolledBack, .bottom, horizontal, .lazy)
        arm("k scrollPosition wheeled back to 0", .wheelBack, .position, horizontal, .lazy)
        arm("j1 bottom anchor wheeled to 0", .wheelTop, .bottom, horizontal, .lazy)
    }
    // two items inserted: a whole grid line, so the old first line stays a line
    for horizontal in [true, false] {
        arm("i5 grid offset 0, two inserted", .atZero, .none, horizontal, .lazy, .grid, inserted: 2)
        arm("i6 grid middle, two inserted", .middle, .none, horizontal, .lazy, .grid, inserted: 2)
        arm("i7 grid scrollPosition written 0, two inserted", .write0, .position, horizontal, .lazy, .grid, inserted: 2)
    }
}
MainActor.assumeIsolated { run() }
