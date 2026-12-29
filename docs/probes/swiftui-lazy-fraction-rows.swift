// SwiftUI probe (SA-O), record 537 (`FS-AC`): where does a `LazyVStack` put rows of a fractional height, against an eager `VStack` of the same rows?
//
// HOW TO RUN (macOS, 1x display; opens a few borderless windows for under a second each, posts no events, exits by itself):
//   xcrun swiftc -O docs/probes/swiftui-lazy-fraction-rows.swift -o "$TMPDIR/lazyfraction" && "$TMPDIR/lazyfraction"
//
// Each line: stack (V = VStack, L = LazyVStack), arm, then `row:minY/height` in the scroll content's coordinate space.
// ARMS: A 12 rows 10.3 tall, spacing 0. B the same, spacing 8. C 12 rows of (20 pt, 10.3 pt) in an inner VStack, spacing 8.
// D 300 rows 10.3 tall, spacing 0, `scrollTo(299, anchor: .bottom)`: the last 8 rows. E as D, then `scrollTo(150, anchor: .top)`.
//
// RECORDED (macOS 27, 1x display, two identical runs, 2026-12-26):
//
//   backingScaleFactor=1.0
//   V A 0:0.0000/10.3000 1:10.3000/10.3000 2:20.6000/10.3000 3:30.9000/10.3000 4:41.2000/10.3000 5:51.5000/10.3000 6:61.8000/10.3000 7:72.1000/10.3000 8:82.4000/10.3000 9:92.7000/10.3000 10:103.0000/10.3000 11:113.3000/10.3000
//   L A 0:0.0000/10.3000 1:10.3000/10.3000 2:20.6000/10.3000 3:30.9000/10.3000 4:41.2000/10.3000 5:51.5000/10.3000 6:61.8000/10.3000 7:72.1000/10.3000 8:82.4000/10.3000 9:92.7000/10.3000 10:103.0000/10.3000 11:113.3000/10.3000
//   V B 0:0.0000/10.3000 1:18.3000/10.3000 2:36.6000/10.3000 3:54.9000/10.3000 4:73.2000/10.3000 5:91.5000/10.3000 6:109.8000/10.3000 7:128.1000/10.3000 8:146.4000/10.3000 9:164.7000/10.3000 10:183.0000/10.3000 11:201.3000/10.3000
//   L B 0:0.0000/10.3000 1:18.3000/10.3000 2:36.6000/10.3000 3:54.9000/10.3000 4:73.2000/10.3000 5:91.5000/10.3000 6:109.8000/10.3000 7:128.1000/10.3000 8:146.4000/10.3000 9:164.7000/10.3000 10:183.0000/10.3000 11:201.3000/10.3000
//   V C 0:0.0000/30.3000 1:38.3000/30.3000 2:76.6000/30.3000 3:114.9000/30.3000 4:153.2000/30.3000 5:191.5000/30.3000 6:229.8000/30.3000 7:268.1000/30.3000 8:306.4000/30.3000 9:344.7000/30.3000 10:383.0000/30.3000 11:421.3000/30.3000
//   L C 0:0.0000/30.3000 1:38.3000/30.3000 2:76.6000/30.3000 3:114.9000/30.3000 4:153.2000/30.3000 5:191.5000/30.3000 6:229.8000/30.3000 7:268.1000/30.3000
//   V D 292:3007.6000/10.3000 293:3017.9000/10.3000 294:3028.2000/10.3000 295:3038.5000/10.3000 296:3048.8000/10.3000 297:3059.1000/10.3000 298:3069.4000/10.3000 299:3079.7000/10.3000
//   L D 292:3007.6000/10.3000 293:3017.9000/10.3000 294:3028.2000/10.3000 295:3038.5000/10.3000 296:3048.8000/10.3000 297:3059.1000/10.3000 298:3069.4000/10.3000 299:3079.7000/10.3000
//   V E 148:1524.4000/10.3000 149:1534.7000/10.3000 150:1545.0000/10.3000 151:1555.3000/10.3000 152:1565.6000/10.3000 153:1575.9000/10.3000
//   L E 150:1545.0000/10.3000 151:1555.3000/10.3000 152:1565.6000/10.3000 153:1575.9000/10.3000
//
// SwiftUI's lazy and eager tops agree in every arm and are the unrounded cumulative sum (0, 10.3, 20.6, ...), far down a long list too: the
// row's place does not depend on which row is on top.
import AppKit
import SwiftUI

struct Frames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) { value.merge(nextValue()) { $1 } }
}

final class Box { var frames: [Int: CGRect] = [:]; var scroll: ScrollViewProxy? }

struct Row: View {
    let id: Int
    let inner: Bool
    var body: some View {
        Group {
            if inner {
                VStack(spacing: 0) { Color.red.frame(width: 10, height: 20); Color.blue.frame(width: 10, height: 10.3) }
            } else {
                Color.red.frame(width: 10, height: 10.3)
            }
        }
        .background(GeometryReader { p in Color.clear.preference(key: Frames.self, value: [id: p.frame(in: .named("content"))]) })
    }
}

struct Root: View {
    let lazy: Bool, count: Int, spacing: CGFloat, inner: Bool
    let box: Box
    var rows: some View { ForEach(0..<count, id: \.self) { Row(id: $0, inner: inner) } }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Group {
                    if lazy { LazyVStack(spacing: spacing) { rows } } else { VStack(spacing: spacing) { rows } }
                }
                .coordinateSpace(name: "content")
                .onPreferenceChange(Frames.self) { box.frames = $0 }
            }
            .onAppear { box.scroll = proxy }
        }
    }
}

@MainActor func pump(_ seconds: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

@MainActor func run(_ arm: String, count: Int, spacing: CGFloat, inner: Bool, report: [Int], steps: [(Int, UnitPoint)] = []) {
    for lazy in [false, true] {
        let box = Box()
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Root(lazy: lazy, count: count, spacing: spacing, inner: inner, box: box).frame(width: 200, height: 300))
        window.orderFrontRegardless()
        pump(0.5)
        for (id, anchor) in steps { box.scroll?.scrollTo(id, anchor: anchor); pump(0.5) }
        let ids = report.isEmpty ? Array(box.frames.keys.sorted().suffix(8)) : report
        let line = ids.compactMap { i in box.frames[i].map { String(format: "%d:%.4f/%.4f", i, $0.minY, $0.height) } }.joined(separator: " ")
        print("\(lazy ? "L" : "V") \(arm) \(line)")
        window.close()
    }
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApplication.shared.setActivationPolicy(.accessory)
    print("backingScaleFactor=\(NSScreen.main?.backingScaleFactor ?? 0)")
    run("A", count: 12, spacing: 0, inner: false, report: Array(0..<12))
    run("B", count: 12, spacing: 8, inner: false, report: Array(0..<12))
    run("C", count: 12, spacing: 8, inner: true, report: Array(0..<12))
    run("D", count: 300, spacing: 0, inner: false, report: [], steps: [(299, .bottom)])
    run("E", count: 300, spacing: 0, inner: false, report: [148, 149, 150, 151, 152, 153], steps: [(299, .bottom), (150, .top)])
}
