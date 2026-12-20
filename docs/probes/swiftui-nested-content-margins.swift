// SwiftUI probe: does a content margin written above an outer vertical ScrollView (or above both scrollers)
// reach a ScrollView(.horizontal) nested in one of its rows, and where does a scroller's content sit when a
// margin on its non-scrolling axis exceeds its own height? Bismuth's report (record 516): MetalUI moved the inner
// strip's content up by (n - 70) / 2 under `.contentMargins(.bottom, n, for: .scrollContent)` on the outer scroller.
// Rulings: CMG-H (docs/superpowers/2026-11-13-content-margins-decisions.md).
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-nested-content-margins.swift
//   xcrun swiftc -O docs/probes/swiftui-nested-content-margins.swift -o /tmp/nested-cmg && /tmp/nested-cmg
//
// METHOD. A 500x700 borderless NSWindow hosts the view. Three rows, each `Text` / strip / `Text`; the strip is
// `ScrollView(.horizontal) { HStack|LazyHStack(alignment: .top) { 12 cells of 84x47 } }.frame(height: 70)`.
// The first cell and the strip report their frames in the root's named coordinate space through a background
// GeometryReader; an arm prints, for row 0, `dy` = cell.minY - strip.minY (0 = content at the strip's top),
// `dx` = cell.minX - strip.minX (0 = no leading inset), the strip's own height and its top (C0 proves a margin
// takes effect at all). A lazy strip whose viewport is negative realises no cell: "no readings". Every arm has a CONTROL.
//
// ARMS. C1 outer `.contentMargins(.bottom, n, for: .scrollContent)`, n = 0, 40, 90, 200. C2 the same with
// `.automatic` and with `.scrollIndicators`. C3 outer `.contentMargins(.horizontal, 30, for: .scrollContent)`.
// C4 the margin written on a VStack above a vertical ScrollView whose row has the horizontal one. C5 inner
// LazyHStack. C6 the inner scroller with the margin applied directly (`.frame(height: 70)` then
// `.contentMargins(.bottom, 200, for: .scrollContent)`).
//
// READING (macOS 27.2, two identical runs): no margin written above a scroller reaches a ScrollView(.horizontal) nested in
// its content, in any placement or on a container above both (C1..C4: dy and dx equal the control's at every n); a
// margin written on the strip itself applies and a content smaller than what is left is centred in the remainder, past
// the strip's top when the remainder is negative (C6: (70 - 200 - 47) / 2 = -88.5, SwiftUI's frame reads -88). The
// HStack's 12 against the LazyHStack's 0 is the HStack centring its 47 points in the 70 (11.5, snapped), a lazy stack
// sitting at its top; both are the control. C0 shows the margin does take effect on the outer scroller.
//
// WHOLE STDOUT:
//
//   C1 HStack outer bottom 0 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 0 automatic: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 0 scrollIndicators: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 HStack outer bottom 40 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 40 automatic: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 40 scrollIndicators: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 HStack outer bottom 90 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 90 automatic: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 90 scrollIndicators: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 HStack outer bottom 200 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 200 automatic: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 HStack outer bottom 200 scrollIndicators: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 LazyHStack outer bottom 0 scrollContent: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 0 automatic: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 0 scrollIndicators: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 LazyHStack outer bottom 40 scrollContent: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 40 automatic: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 40 scrollIndicators: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 LazyHStack outer bottom 90 scrollContent: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 90 automatic: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 90 scrollIndicators: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C1 LazyHStack outer bottom 200 scrollContent: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 200 automatic: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C2 LazyHStack outer bottom 200 scrollIndicators: dy 0.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C0 HStack outer top 40 scrollContent (the margin takes effect: stripTop moves by 40): dy 12.0 dx 0.0 stripHeight 70.0 stripTop 66.0
//   C3 HStack outer horizontal 30 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C3 HStack control: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C4 HStack container bottom 0 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C4 HStack container bottom 90 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C4 HStack container bottom 200 scrollContent: dy 12.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C4 HStack container top 40 scrollContent (reaches the outer scroller: stripTop 66): dy 12.0 dx 0.0 stripHeight 70.0 stripTop 66.0
//   C6 HStack inner direct bottom 200: dy -88.0 dx 0.0 stripHeight 70.0 stripTop 26.0
//   C6 LazyHStack inner direct bottom 200: no readings

import SwiftUI
import AppKit

@MainActor final class Readings: ObservableObject {
    var frames: [String: CGRect] = [:]
}

struct Report: ViewModifier {
    let key: String
    let readings: Readings
    func body(content: Content) -> some View {
        content.background(GeometryReader { proxy in
            Color.clear.onAppear { readings.frames[key] = proxy.frame(in: .named("root")) }
                .onChange(of: proxy.frame(in: .named("root"))) { _, new in readings.frames[key] = new }
        })
    }
}

struct Cells: View {
    let row: Int
    let readings: Readings
    var body: some View {
        ForEach(0..<12, id: \.self) { n in
            Color.blue.frame(width: 84, height: 47)
                .modifier(Report(key: n == 0 ? "cell\(row)" : "other\(row)-\(n)", readings: readings))
        }
    }
}

struct Strip<Mod: ViewModifier>: View {
    let row: Int
    let lazy: Bool
    let readings: Readings
    let innerMod: Mod
    var body: some View {
        ScrollView(.horizontal) {
            if lazy {
                LazyHStack(alignment: .top, spacing: 6) { Cells(row: row, readings: readings) }
            } else {
                HStack(alignment: .top, spacing: 6) { Cells(row: row, readings: readings) }
            }
        }
        .modifier(innerMod)
        .frame(height: 70)
        .modifier(Report(key: "strip\(row)", readings: readings))
    }
}

struct Plain: ViewModifier { func body(content: Content) -> some View { content } }
struct InnerBottom200: ViewModifier {
    func body(content: Content) -> some View { content.contentMargins(.bottom, 200, for: .scrollContent) }
}

struct Rows<Mod: ViewModifier>: View {
    let lazy: Bool
    let readings: Readings
    let innerMod: Mod
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<3, id: \.self) { i in
                Text("Row \(i)")
                Strip(row: i, lazy: lazy, readings: readings, innerMod: innerMod).frame(maxWidth: 400)
                Text("After")
            }
        }
    }
}

@MainActor func run<V: View>(_ id: String, _ what: String, _ readings: Readings, _ view: V) {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 700), styleMask: .borderless,
                          backing: .buffered, defer: false)
    let hosting = NSHostingView(rootView: view.frame(width: 500, height: 700).coordinateSpace(name: "root"))
    window.contentView = hosting
    window.orderFrontRegardless()
    for _ in 0..<8 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)); hosting.layoutSubtreeIfNeeded() }
    guard let cell = readings.frames["cell0"], let strip = readings.frames["strip0"] else {
        print("\(id) \(what): no readings"); window.close(); return
    }
    print("\(id) \(what): dy \(cell.minY - strip.minY) dx \(cell.minX - strip.minX) stripHeight \(strip.height) stripTop \(strip.minY)")
    window.close()
}

@MainActor func main() {
    for lazy in [false, true] {
        let kind = lazy ? "LazyHStack" : "HStack"
        for n in [0, 40, 90, 200] {
            var r = Readings()
            run("C1", "\(kind) outer bottom \(n) scrollContent", r,
                ScrollView { Rows(lazy: lazy, readings: r, innerMod: Plain()) }
                    .contentMargins(.bottom, CGFloat(n), for: .scrollContent))
            r = Readings()
            run("C2", "\(kind) outer bottom \(n) automatic", r,
                ScrollView { Rows(lazy: lazy, readings: r, innerMod: Plain()) }
                    .contentMargins(.bottom, CGFloat(n)))
            r = Readings()
            run("C2", "\(kind) outer bottom \(n) scrollIndicators", r,
                ScrollView { Rows(lazy: lazy, readings: r, innerMod: Plain()) }
                    .contentMargins(.bottom, CGFloat(n), for: .scrollIndicators))
        }
    }
    var r = Readings()
    run("C0", "HStack outer top 40 scrollContent (the margin takes effect: stripTop moves by 40)", r,
        ScrollView { Rows(lazy: false, readings: r, innerMod: Plain()) }
            .contentMargins(.top, 40, for: .scrollContent))
    r = Readings()
    run("C3", "HStack outer horizontal 30 scrollContent", r,
        ScrollView { Rows(lazy: false, readings: r, innerMod: Plain()) }
            .contentMargins(.horizontal, 30, for: .scrollContent))
    r = Readings()
    run("C3", "HStack control", r, ScrollView { Rows(lazy: false, readings: r, innerMod: Plain()) })
    for n in [0, 90, 200] {
        r = Readings()
        run("C4", "HStack container bottom \(n) scrollContent", r,
            VStack { ScrollView { Rows(lazy: false, readings: r, innerMod: Plain()) } }
                .contentMargins(.bottom, CGFloat(n), for: .scrollContent))
    }
    r = Readings()
    run("C4", "HStack container top 40 scrollContent (reaches the outer scroller: stripTop 66)", r,
        VStack { ScrollView { Rows(lazy: false, readings: r, innerMod: Plain()) } }
            .contentMargins(.top, 40, for: .scrollContent))
    r = Readings()
    run("C6", "HStack inner direct bottom 200", r,
        ScrollView { Rows(lazy: false, readings: r, innerMod: InnerBottom200()) })
    r = Readings()
    run("C6", "LazyHStack inner direct bottom 200", r,
        ScrollView { Rows(lazy: true, readings: r, innerMod: InnerBottom200()) })
}

MainActor.assumeIsolated { _ = NSApplication.shared; main() }
