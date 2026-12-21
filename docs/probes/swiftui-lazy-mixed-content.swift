// SwiftUI probe: does a LazyVStack stay lazy when its content mixes `if`, `if`/`else`, `switch`, several ForEach blocks and
// Sections? (record 508, ruling LZ-AA; extends swiftui-lazy-containers.swift R1, which probed one ForEach only.)
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-lazy-mixed-content.swift
//
// METHOD. The R1 instrument of swiftui-lazy-containers.swift: the view is hosted in a 200x200 window behind a ScrollView,
// rows are 20 tall (spacing 0), each records `body` (built) and `onAppear` (visible); the first-row ids are -1 (a header), -2 (a
// label), -5 (a leading `if`). 150 rows per ForEach, 75 each where there are two. Printed: built and visible id ranges at
// offset 0.
//
// RECORDED 2026-12-18, macOS 27.2, /usr/bin/swift, run twice, byte-identical stdout (7 lines). SwiftUI's LazyVStack builds only the
// window in EVERY shape, an `if` inside a Section included (M5):
//
// WHOLE STDOUT
//   M0 one ForEach of 150: built [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]; visible 0...9 (10)
//   M1 header, ForEach 75, label, ForEach 75: built [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8]; visible -1...8 (10)
//   M2 `if` row, ForEach 150, `if` row: built [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8]; visible -1...8 (10)
//   M3 if/else row, if/else ForEach 150: built [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8]; visible -1...8 (10)
//   M4 two Sections: built [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8]; visible -1...8 (10)
//   M5 `if` row inside a Section, ForEach 150: built [-5, -1, 0, 1, 2, 3, 4, 5, 6, 7]; visible -5...7 (10)
//   DONE
import AppKit
import SwiftUI

@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
nonisolated(unsafe) var built = Set<Int>()
nonisolated(unsafe) var visible = Set<Int>()
nonisolated(unsafe) var serialSeen: [Int: Int] = [:]   // child -> the serial its @State drew at first appear
nonisolated(unsafe) var appearLog: [(Int, Int)] = []   // (child, serial) per appearance
nonisolated(unsafe) var nextSerial = 100
nonisolated(unsafe) var contentSize = CGSize.zero
nonisolated(unsafe) var panelWidth: CGFloat = 0

struct Item: View {
    let i: Int; let w: CGFloat; let h: CGFloat
    @State private var serial = 0
    var body: some View {
        built.insert(i)
        return SwiftUI.Color.clear.frame(width: w, height: h)
            .onAppear {
                visible.insert(i)
                if serial == 0 { nextSerial += 1; serial = nextSerial }
                appearLog.append((i, serial))
            }
            .onDisappear { visible.remove(i) }
    }
}
func range(_ s: Set<Int>) -> String {
    guard let lo = s.min(), let hi = s.max() else { return "none" }
    return "\(lo)...\(hi) (\(s.count))"
}
func resetInstrument() {
    built = []; visible = []; serialSeen = [:]; appearLog = []; nextSerial = 100; contentSize = .zero
}
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    if let s = view as? NSScrollView { found.append(s) }
    for sub in view.subviews { found += scrollViews(in: sub) }
    return found
}
@MainActor func host<V: View>(_ v: V, width: CGFloat = 200, height: CGFloat = 200) -> (NSWindow, NSHostingView<V>) {
    let h = NSHostingView(rootView: v)
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                       styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = h
    win.orderFrontRegardless()
    spin(0.3)
    return (win, h)
}
func ids(_ s: Set<Int>) -> String {
    let sorted = s.sorted()
    return sorted.count > 14 ? "\(sorted.prefix(6)) ... \(sorted.count) in all" : "\(sorted)"
}
@MainActor func arm<V: View>(_ label: String, @ViewBuilder _ content: () -> V) {
    resetInstrument()
    let (w, h) = host(ScrollView { LazyVStack(spacing: 0) { content() } })
    print("\(label): built \(ids(built)); visible \(range(visible))")
    _ = h
    w.orderOut(nil); w.contentView = nil; spin(0.05)
    fflush(stdout)
}
@MainActor func probes() {
    let show = true
    arm("M0 one ForEach of 150") { ForEach(0..<150, id: \.self) { Item(i: $0, w: 50, h: 20) } }
    arm("M1 header, ForEach 75, label, ForEach 75") {
        Item(i: -1, w: 50, h: 20)
        ForEach(0..<75, id: \.self) { Item(i: $0, w: 50, h: 20) }
        Item(i: -2, w: 50, h: 20)
        ForEach(100..<175, id: \.self) { Item(i: $0, w: 50, h: 20) }
    }
    arm("M2 `if` row, ForEach 150, `if` row") {
        if show { Item(i: -1, w: 50, h: 20) }
        ForEach(0..<150, id: \.self) { Item(i: $0, w: 50, h: 20) }
        if show { Item(i: -2, w: 50, h: 20) }
    }
    arm("M3 if/else row, if/else ForEach 150") {
        if show { Item(i: -1, w: 50, h: 20) } else { Item(i: -3, w: 50, h: 20) }
        if show { ForEach(0..<150, id: \.self) { Item(i: $0, w: 50, h: 20) } } else { Item(i: -4, w: 50, h: 20) }
    }
    arm("M4 two Sections") {
        Section { ForEach(0..<75, id: \.self) { Item(i: $0, w: 50, h: 20) } } header: { Item(i: -1, w: 50, h: 20) }
        Section { ForEach(100..<175, id: \.self) { Item(i: $0, w: 50, h: 20) } } header: { Item(i: -2, w: 50, h: 20) }
    }
    arm("M5 `if` row inside a Section, ForEach 150") {
        Section {
            if show { Item(i: -5, w: 50, h: 20) }
            ForEach(0..<150, id: \.self) { Item(i: $0, w: 50, h: 20) }
        } header: { Item(i: -1, w: 50, h: 20) }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
MainActor.assumeIsolated { probes() }
print("DONE")
