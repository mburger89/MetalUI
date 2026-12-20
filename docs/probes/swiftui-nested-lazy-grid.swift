// SwiftUI probe: does a LazyVGrid (or LazyVStack) nested in a row of an outer LazyVStack window against the outer ScrollView?
// (Bismuth report: all 32 cells of a nested grid get onAppear; MetalUI's nested lazy container is eager. Extends
// swiftui-lazy-containers.swift R1 and swiftui-lazy-mixed-content.swift.)
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-nested-lazy-grid.swift
//
// METHOD. The instrument of swiftui-lazy-mixed-content.swift: the view is hosted in a 200x200 borderless window behind a
// ScrollView; each cell is 40x40 and records `body` (built), `onAppear` (appeared, ever) and net-of-`onDisappear` (visible).
// A grid is 60 cells in 4 `.fixed(40)` columns, spacing 0 (15 grid rows, 600 tall). "Tall" rows are 300 tall, id -1000-k.
// Scrolling sets the NSScrollView clip origin and reflects it (ScrollViewReader.scrollTo is broken headless).
//
// RECORDED 2026-12-20, macOS 27.2, /usr/bin/swift, run twice, byte-identical stdout (see WHOLE STDOUT).
//
// THE READING. A grid or stack nested in a row of a LazyVStack windows against the OUTER scroller, as a grid directly in the
// ScrollView does (N1 = N2: cells 0...19, the 5 grid rows the viewport overlaps). A nested container far below the viewport
// builds and appears nothing (N3, N5b). Scrolled so the grid is half visible, the cells visible at rest are the 6 grid rows
// 28...51 in both layouts (N4a, N4b); built/appeared are cumulative over the scroll steps and so also hold 0...27's earlier
// rows. A nested LazyVStack behaves as a nested LazyVGrid (N5a: 5 rows of 40 in the 170 points left). Bottom-anchored (N6) the
// whole grid is built and 44 cells (8...59) report visible and none of 0...7 ever appears, so SwiftUI is not exact here: it
// over-realises a bottom-anchored nested grid, but never the whole 60 as appeared (the 32-of-32 report would be all of them).
//
// WHOLE STDOUT
//   N1 grid directly in ScrollView [offset 0]: built 20 in 0...19; appeared-ever 20 in 0...19; visible 20 in 0...19
//   N2 grid in row 1 of LazyVStack (30 pt row above) [offset 0]: built 20 in 0...19; appeared-ever 20 in 0...19; visible 20 in 0...19
//   N3 grid in the row after 3 tall rows (y 900) [offset 0]: built none; appeared-ever none; visible none
//   N4a N2 layout scrolled to 330 (grid half visible) [offset 330]: built 52 in 0...51; appeared-ever 52 in 0...51; visible 24 in 28...51
//   N4b N3 layout scrolled to 1200 (grid half visible) [offset 1200]: built 52 in 0...51; appeared-ever 52 in 0...51; visible 24 in 28...51
//   N5a LazyVStack of 60 in LazyVStack row, near top [offset 0]: built 5 in 0...4; appeared-ever 5 in 0...4; visible 5 in 0...4
//   N5b LazyVStack of 60 in LazyVStack row, far (y 900) [offset 0]: built none; appeared-ever none; visible none
//   N6 bottom anchor, grid in the last row [offset 6400]: built 60 in 0...59; appeared-ever 44 in 8...59; visible 44 in 8...59
//   N6b same, nudged by one point and back [offset 6400]: built 60 in 0...59; appeared-ever 44 in 8...59; visible 44 in 8...59
//   DONE
import AppKit
import SwiftUI

@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
nonisolated(unsafe) var built = Set<Int>()
nonisolated(unsafe) var appeared = Set<Int>()
nonisolated(unsafe) var visible = Set<Int>()

struct Cell: View {
    let i: Int; let h: CGFloat
    var body: some View {
        built.insert(i)
        return SwiftUI.Color.clear.frame(width: 40, height: h)
            .onAppear { appeared.insert(i); visible.insert(i) }
            .onDisappear { visible.remove(i) }
    }
}
func range(_ s: Set<Int>) -> String {
    guard let lo = s.min(), let hi = s.max() else { return "none" }
    return "\(s.count) in \(lo)...\(hi)"
}
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    if let s = view as? NSScrollView { found.append(s) }
    for sub in view.subviews { found += scrollViews(in: sub) }
    return found
}
let cols = Array(repeating: GridItem(.fixed(40), spacing: 0), count: 4)
struct Grid60: View {
    var body: some View {
        LazyVGrid(columns: cols, spacing: 0) { ForEach(0..<60, id: \.self) { Cell(i: $0, h: 40) } }
    }
}
struct Stack60: View {
    var body: some View {
        LazyVStack(spacing: 0) { ForEach(0..<60, id: \.self) { Cell(i: $0, h: 40) } }
    }
}
func tall(_ n: Int) -> some View {
    ForEach(0..<n, id: \.self) { k in SwiftUI.Color.clear.frame(width: 40, height: 300).onAppear { appeared.insert(-1000 - k) } }
}
@MainActor func arm<V: View>(_ label: String, offset: CGFloat = 0, anchorBottom: Bool = false, nudge: Bool = false, _ v: V) {
    built = []; appeared = []; visible = []
    let sv = ScrollView { v }
    let root = anchorBottom ? AnyView(sv.defaultScrollAnchor(.bottom)) : AnyView(sv)
    let h = NSHostingView(rootView: root)
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.contentView = h
    win.orderFrontRegardless()
    spin(0.3)
    if offset > 0, let s = scrollViews(in: h).first {
        // step down in 100-point moves so the lazy content size settles between moves
        var y: CGFloat = 0
        while y < offset {
            y = min(offset, y + 100)
            s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView); spin(0.15)
        }
    }
    spin(0.5)
    if anchorBottom, nudge, let s = scrollViews(in: h).first {   // N6b: an explicit scroll to the same bottom offset
        let y = s.contentView.bounds.origin.y
        s.contentView.scroll(to: NSPoint(x: 0, y: y - 1)); s.reflectScrolledClipView(s.contentView); spin(0.2)
        s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView); spin(0.4)
    }
    let off = scrollViews(in: h).first.map { Int($0.contentView.bounds.origin.y) } ?? -1
    let cellsB = built.filter { $0 >= 0 }, cellsA = appeared.filter { $0 >= 0 }, cellsV = visible.filter { $0 >= 0 }
    print("\(label) [offset \(off)]: built \(range(cellsB)); appeared-ever \(range(cellsA)); visible \(range(cellsV))")
    fflush(stdout)
    win.orderOut(nil); win.contentView = nil; spin(0.05)
}
@MainActor func probes() {
    arm("N1 grid directly in ScrollView", Grid60())
    arm("N2 grid in row 1 of LazyVStack (30 pt row above)", LazyVStack(spacing: 0) {
        SwiftUI.Color.clear.frame(width: 40, height: 30); Grid60(); tall(5) })
    arm("N3 grid in the row after 3 tall rows (y 900)", LazyVStack(spacing: 0) { tall(3); Grid60(); tall(3) })
    arm("N4a N2 layout scrolled to 330 (grid half visible)", offset: 330, LazyVStack(spacing: 0) {
        SwiftUI.Color.clear.frame(width: 40, height: 30); Grid60(); tall(5) })
    arm("N4b N3 layout scrolled to 1200 (grid half visible)", offset: 1200, LazyVStack(spacing: 0) { tall(3); Grid60(); tall(3) })
    arm("N5a LazyVStack of 60 in LazyVStack row, near top", LazyVStack(spacing: 0) {
        SwiftUI.Color.clear.frame(width: 40, height: 30); Stack60(); tall(5) })
    arm("N5b LazyVStack of 60 in LazyVStack row, far (y 900)", LazyVStack(spacing: 0) { tall(3); Stack60(); tall(3) })
    arm("N6 bottom anchor, grid in the last row", anchorBottom: true, LazyVStack(spacing: 0) { tall(20); Grid60() })
    arm("N6b same, nudged by one point and back", anchorBottom: true, nudge: true, LazyVStack(spacing: 0) { tall(20); Grid60() })
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
MainActor.assumeIsolated { probes() }
print("DONE")
