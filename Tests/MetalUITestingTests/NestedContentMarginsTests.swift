import Foundation
import MetalUI
import MetalUIScene
import MetalUITesting
import Testing

// A content margin does not reach a scroller nested in another scroller's content (`CMG-H`, record 516; Bismuth's
// report, adapted). Probe `docs/probes/swiftui-nested-content-margins.swift`, two identical runs: under an outer vertical
// scroller's `.contentMargins(.bottom, n, ...)` (n = 0, 40, 90, 200; `.scrollContent`, `.automatic`, `.scrollIndicators`),
// a horizontal margin, or the same written on a container above it (`C1`..`C4`), a `ScrollView(.horizontal)` in a row
// keeps its content exactly where it sits with no margin (HStack 12 and LazyHStack 0 below its 70-point strip's top
// in SwiftUI); a margin written on the strip itself applies (`C6`: an HStack's 47-point content centred in the
// 70 - 200 = -130 left, -88 in SwiftUI, -88.5 here before the pixel rounding SwiftUI's frames carry).

enum NestedMarginOuter: CaseIterable { case flex, proposal }
private enum Written { case onScroller(ContentMarginPlacement), onContainer }

private struct Strip: Component {
    let index: Int
    let lazy: Bool
    let own: Float?
    var content: some ElementGroup {
        let index = index, lazy = lazy
        if let own {
            StripScroller(index: index, lazy: lazy)
                .contentMargins(.bottom, Pixels(own), for: .scrollContent)
                .frame(maxWidth: Pixels(400)).frame(height: Pixels(70))
                .accessibilityElement(children: .contain).accessibilityIdentifier("strip-\(index)")
        } else {
            StripScroller(index: index, lazy: lazy)
                .frame(maxWidth: Pixels(400)).frame(height: Pixels(70))
                .accessibilityElement(children: .contain).accessibilityIdentifier("strip-\(index)")
        }
    }
}

/// The proxy of row 0's strip, kept to scroll it from the test.
@MainActor private var stripProxy: ScrollViewProxy?
@MainActor private func keep(_ proxy: ScrollViewProxy, _ index: Int) -> Bool? {
    if index == 0 { stripProxy = proxy }
    return nil
}

private struct StripScroller: Component {
    let index: Int
    let lazy: Bool
    var content: some ElementGroup {
        let index = index
        ScrollViewReader { proxy in
            let _: Bool? = keep(proxy, index)
            ScrollView(.horizontal) {
                if lazy {
                    LazyHStack(alignment: .top, spacing: Pixels(6)) { StripCells(index: index) }
                } else {
                    HStack(alignment: .top, spacing: Pixels(6)) { StripCells(index: index) }
                }
            }
        }
    }
}

private struct StripCells: Component {
    let index: Int
    var content: some ElementGroup {
        let index = index
        ForEach(0..<12, id: \.self) { n in
            Button {} label: { Color.blue.frame(width: Pixels(84), height: Pixels(47)) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("cell-\(index)-\(n)")
                .id("c\(n)")
        }
    }
}

private struct Rows: Component {
    let lazy: Bool
    let own: Float?
    var content: some ElementGroup {
        let lazy = lazy, own = own
        VStack(alignment: .leading, spacing: Pixels(10)) {
            ForEach(0..<3, id: \.self) { i in
                Text(verbatim: "Row \(i)").font(size: 12)
                Strip(index: i, lazy: lazy, own: own)
            }
        }
    }
}

private struct Page: Component {
    let outer: NestedMarginOuter
    let lazy: Bool
    let bottom: Float
    let horizontal: Float
    let written: Written
    let own: Float?
    var content: some ElementGroup {
        let outer = outer, lazy = lazy, own = own
        switch (outer, written) {
        case (.flex, .onScroller(let placement)):
            ScrollView { Rows(lazy: lazy, own: own) }
                .contentMargins(.bottom, Pixels(bottom), for: placement)
                .contentMargins(.horizontal, Pixels(horizontal), for: placement)
        case (.proposal, .onScroller(let placement)):
            ProposalScrollView { Rows(lazy: lazy, own: own) }
                .contentMargins(.bottom, Pixels(bottom), for: placement)
                .contentMargins(.horizontal, Pixels(horizontal), for: placement)
        case (.flex, .onContainer):
            VStack(spacing: Pixels(0)) { ScrollView { Rows(lazy: lazy, own: own) } }
                .contentMargins(.bottom, Pixels(bottom), for: .scrollContent)
                .contentMargins(.horizontal, Pixels(horizontal), for: .scrollContent)
        case (.proposal, .onContainer):
            VStack(spacing: Pixels(0)) { ProposalScrollView { Rows(lazy: lazy, own: own) } }
                .contentMargins(.bottom, Pixels(bottom), for: .scrollContent)
                .contentMargins(.horizontal, Pixels(horizontal), for: .scrollContent)
        }
    }
}

/// The first cell's offset from its strip's origin in row 0, `(dx, dy)`.
@MainActor private func offset(_ outer: NestedMarginOuter, lazy: Bool, bottom: Float = 0, horizontal: Float = 0,
                               written: Written = .onScroller(.scrollContent), own: Float? = nil,
                               scrolledTo target: Int? = nil) throws -> (Float, Float) {
    let window = try harnessWindow(size: sz(500, 700)) {
        VStack(spacing: Pixels(0)) {
            Page(outer: outer, lazy: lazy, bottom: bottom, horizontal: horizontal, written: written, own: own)
        }
    }
    window.window.setNeedsRedraw()
    for _ in 0..<8 { window.tick() }
    if let target {
        stripProxy?.scrollTo("c\(target)", anchor: .leading)
        window.window.setNeedsRedraw()
        for _ in 0..<8 { window.tick() }
    }
    let cell = try window.element(identifier: "cell-0-\(target ?? 0)").frame
    let strip = try window.element(identifier: "strip-0").frame
    return (cell.origin.x.value - strip.origin.x.value, cell.origin.y.value - strip.origin.y.value)
}

@Test(arguments: NestedMarginOuter.allCases, [false, true]) @MainActor
func aMarginOnAnOuterScrollerNeverReachesAHorizontalScrollerInARow(outer: NestedMarginOuter, lazy: Bool) throws {
    let control = try offset(outer, lazy: lazy)
    for placement in [ContentMarginPlacement.scrollContent, .automatic, .scrollIndicators] {
        for bottom in [Float(40), 90, 200] {
            let got = try offset(outer, lazy: lazy, bottom: bottom, written: .onScroller(placement))
            #expect(got == control, "\(outer) lazy \(lazy) \(placement) bottom \(bottom): \(got), without \(control)")
        }
    }
    let sideways = try offset(outer, lazy: lazy, horizontal: 30)
    #expect(sideways == control, "\(outer) lazy \(lazy) horizontal 30: \(sideways), without \(control)")
    for bottom in [Float(90), 200] {
        let container = try offset(outer, lazy: lazy, bottom: bottom, written: .onContainer)
        #expect(container == control, "\(outer) lazy \(lazy) container bottom \(bottom): \(container), without \(control)")
    }
}

@Test(arguments: NestedMarginOuter.allCases) @MainActor
func aMarginWrittenOnTheHorizontalScrollerItselfStillCentresItsContentInWhatIsLeft(outer: NestedMarginOuter) throws {
    let (dx, dy) = try offset(outer, lazy: false, own: 200)
    #expect(dx == 0)
    #expect(abs(dy - (-88.5)) < 0.51, "\(outer): \(dy)")
}

/// `ScrollViewProxy.scrollTo` measures against the strip's own viewport (`CMG-D`): a horizontal margin on the outer
/// scroller does not inset it, so a cell scrolled to `.leading` lands on the strip's leading edge.
@Test(arguments: NestedMarginOuter.allCases) @MainActor
func aScrollToInAHorizontalScrollerIgnoresAnOuterScrollersMargin(outer: NestedMarginOuter) throws {
    let control = try offset(outer, lazy: false, scrolledTo: 6)
    #expect(control.0 == 0, "the control's cell sits at the strip's leading edge, not \(control.0)")
    let margined = try offset(outer, lazy: false, horizontal: 30, scrolledTo: 6)
    #expect(margined == control, "\(outer): \(margined), without \(control)")
}
