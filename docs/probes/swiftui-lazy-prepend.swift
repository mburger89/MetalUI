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
// sits relative to the viewport's. A scroll is `NSClipView.scroll(to:)` (no events posted). The insert is an
// `ObservableObject` write without animation.
//
// RECORDED 2026-12-23, macOS 27.2.1, swift-driver version: 1.168.6 Apple Swift version 6.4.4 (swiftlang-6.4.4.3.6 clang-2100.5.3.3), Target: arm64-apple-macosx27.2.0. Run twice, exit 0, identical stdout.
//
// THE READING.
// 1. At offset 0 an insert at index 0 SHOWS the new item, lazy or eager, on both axes (a, a2, c, d0, e, f): no anchoring.
// 2. At any offset above 0 (g: 1 point; g2: 30; b, d, e2, f2: 330) a LAZY stack keeps what is on screen (offset grows by
//    the new item's 60); an eager stack keeps its offset, so its content moves by one item.
// 3. With a scrollPosition id written (d1: id 0 at offset 0) the lazy stack keeps that item in view even at offset 0.
// 4. d2, incidental: writing id 5 from offset 0 with no anchor lands at 160 (item 5 at the TRAILING edge), not 300.
//    d0, d: a clip-view scroll never wrote the binding, so those arms do not measure an engaged position.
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
enum Mod: String { case none, position, anchor, targets }

struct Probe: View {
    @ObservedObject var m: Model
    let horizontal: Bool, kind: Kind, mod: Mod
    var cells: some View {
        ForEach(m.items, id: \.self) { i in
            SwiftUI.Color.gray.frame(width: horizontal ? 60 : 200, height: horizontal ? 200 : 60).overlay(Mark(id: i))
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
            if mod == .targets || mod == .position { stack.scrollTargetLayout() } else { stack }
        }
        switch mod {
        case .position: scroll.scrollPosition(id: $m.position)
        case .anchor: scroll.defaultScrollAnchor(horizontal ? .leading : .top)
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
@MainActor func state(_ s: NSScrollView, _ horizontal: Bool, _ m: Model, _ mod: Mod) -> String {
    let clip = s.contentView
    let offset = horizontal ? clip.bounds.origin.x : clip.bounds.origin.y
    var lead = "none"
    for (id, views) in markers.sorted(by: { $0.key < $1.key }) {
        for v in views.compactMap({ $0.view }) where v.window != nil {
            let r = v.convert(v.bounds, to: clip)
            let start = (horizontal ? r.minX : r.minY) - offset
            if start <= 0.5 && start + (horizontal ? r.width : r.height) > 0.5 { lead = "\(id)(\(Int(start.rounded())))" }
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

enum Start { case atZero, middle, scrolledBack, fits, small, write0, write5, onePoint }
@MainActor func arm(_ name: String, _ start: Start, _ mod: Mod, _ horizontal: Bool, _ kind: Kind) {
    markers = [:]
    let m = Model()
    m.items = Array(0..<(start == .fits ? 2 : 20))
    let h = NSHostingView(rootView: Probe(m: m, horizontal: horizontal, kind: kind, mod: mod))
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
    if start == .write0 { scroll(330); m.position = 0; spin(0.8) }
    if start == .write5 { m.position = 5; spin(0.8) }
    let before = state(s, horizontal, m, mod)
    m.items.insert(100, at: 0)
    spin(0.8)
    let after = state(s, horizontal, m, mod)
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
}
MainActor.assumeIsolated { run() }
