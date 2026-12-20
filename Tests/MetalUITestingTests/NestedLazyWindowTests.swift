import Foundation
import MetalUI
import MetalUITesting
import Testing

// A lazy container inside a lazy unit windows against the scroller's viewport (record 515, `LZ-AB`; probe
// `docs/probes/swiftui-nested-lazy-grid.swift` N1..N6, two identical runs). Before it a nested grid or stack took its
// own top for the viewport's: every cell of a 32-cell grid appeared in a row the outer overscan pulled in, and in a
// row built for the first time (no stored origin) the cells at the wrong end appeared. The tests read the cells that EVER
// appeared (an `onAppear` is not undone by the `onDisappear` after it), cold first frame included, not only the window at rest.
// A nested container on a cold frame is windowed by the enclosing container's estimates, which can be wrong, and by the window's
// height as the viewport (`LZ-AB`): it draws, never blank, and what it wrongly realizes is bounded by one viewport's lines plus the
// overscan, `coldBound`, and gone on the next frame.

/// What the cells of the grids and stacks did.
@MainActor final class NestedSeen {
    var appeared = Set<Int>()
    var visible = Set<Int>()
    var log: [String] = []
    func reset() { appeared = []; visible = [] }
}

private let fourColumns = Array(repeating: GridItem(.fixed(Pixels(40)), spacing: Pixels(0)), count: 4)

/// A 40 x 40 cell; `base` keeps the cells of two grids apart.
@MainActor private func cell(_ i: Int, _ seen: NestedSeen) -> some Element {
    Color(.accent).frame(width: Pixels(40), height: Pixels(40))
        .onAppear { seen.appeared.insert(i); seen.visible.insert(i) }
        .onDisappear { seen.visible.remove(i) }
}

@MainActor private func grid(_ seen: NestedSeen, cells: Int = 60) -> some Element {
    LazyVGrid(columns: fourColumns, spacing: Pixels(0)) { ForEach(0..<cells, id: \.self) { cell($0, seen) } }
}

@MainActor private func column(_ seen: NestedSeen) -> some Element {
    LazyVStack(spacing: Pixels(0)) { ForEach(0..<60, id: \.self) { cell($0, seen) } }
}

@MainActor private func tall(_ n: Int) -> some ProposalElementGroup {
    ForEach(0..<n, id: \.self) { _ in Color(.accent).frame(width: Pixels(40), height: Pixels(300)) }
}

/// The most lines a nested container may realize on a cold frame: a 200-point viewport of the fallback 24-point estimate and the
/// overscan each side.
private let coldBound = Int((200.0 / 24.0).rounded(.up)) + 1 + 2 * 2

@MainActor private func settle(_ w: TestWindow, _ frames: Int = 6) {
    for _ in 0..<frames { w.window.setNeedsRedraw(); w.tick() }
}

/// The wheel, `steps` times 100 points down, with a frame to settle after each.
@MainActor private func scrollDown(_ w: TestWindow, steps: Int, after: () -> Void = {}) throws {
    for _ in 0..<steps {
        w.scroll(at: pt(20, 100), byDeltaX: 0, deltaY: -100)
        settle(w, 3)
        after()
    }
}

@MainActor private func scroller<Content: ProposalElementGroup>(@ProposalContentBuilder _ content: () -> Content) -> some Element {
    ProposalScrollView { LazyVStack(spacing: Pixels(0)) { content() } }
}

// MARK: - The grid and the stack far below, near the top, and the windows at rest

/// **N3, N5b.** A grid (400 cells) and a stack in the row after three 300-point rows (y 900 in a 200-point viewport): on the cold
/// first frame the rows before them are unmeasured, so they are hinted at 72 and draw up to `coldBound` lines; after it nothing is
/// visible and, scrolling toward them, no cell appears while they are far. Mutations: the intersection removed from
/// `LazyLinePlanner.plan` (cells appear while scrolling); the cold bound removed (more than `coldBound` lines on the first frame).
@Test @MainActor func aNestedContainerFarBelowTheViewportNeverAppears() throws {
    let gridSeen = NestedSeen(), stackSeen = NestedSeen()
    let g = try harnessWindow(size: sz(200, 200)) { scroller { tall(3); grid(gridSeen, cells: 400); tall(3) } }
    settle(g)
    #expect(gridSeen.appeared.count <= coldBound * 4, "grid cells on the cold frame: \(gridSeen.appeared.count)")
    #expect(gridSeen.visible.isEmpty, "grid cells visible at rest: \(gridSeen.visible.sorted())")
    gridSeen.reset(); settle(g)
    #expect(gridSeen.appeared.isEmpty, "grid cells appeared at rest: \(gridSeen.appeared.sorted())")
    let s = try harnessWindow(size: sz(200, 200)) { scroller { tall(3); column(stackSeen); tall(3) } }
    settle(s)
    #expect(stackSeen.appeared.count <= coldBound, "stack rows on the cold frame: \(stackSeen.appeared.count)")
    #expect(stackSeen.visible.isEmpty, "stack rows visible at rest: \(stackSeen.visible.sorted())")
    stackSeen.reset(); settle(s)
    #expect(stackSeen.appeared.isEmpty, "stack rows appeared at rest: \(stackSeen.appeared.sorted())")
}

/// **N1, N2, N5a.** At rest a grid in the scroller's content keeps master's window (32 cells, 8 lines: five in the viewport and
/// the overscan), a grid in the second row shows at least the five lines of the viewport left by a 30-point row and never a
/// cell of the far lines, and a stack in a row shows the rows the viewport holds and a few more.
@Test @MainActor func nestedWindowsAtRestAreTheViewportsAndNeverFarCells() throws {
    let direct = NestedSeen(), nested = NestedSeen(), stack = NestedSeen()
    let a = try harnessWindow(size: sz(200, 200)) { scroller { grid(direct) } }
    settle(a)
    #expect(direct.visible == Set(0..<32), "N1 window: \(direct.visible.sorted())")
    let b = try harnessWindow(size: sz(200, 200)) { scroller { Color(.accent).frame(width: Pixels(40), height: Pixels(30)); grid(nested); tall(5) } }
    settle(b)
    #expect(Set(0..<20).isSubset(of: nested.visible) && nested.visible.isSubset(of: Set(0..<40)), "N2 window: \(nested.visible.sorted())")
    #expect(nested.appeared.isSubset(of: Set(0..<40)), "N2 ever: \(nested.appeared.sorted())")
    let c = try harnessWindow(size: sz(200, 200)) { scroller { Color(.accent).frame(width: Pixels(40), height: Pixels(30)); column(stack); tall(5) } }
    settle(c)
    #expect(Set(0..<4).isSubset(of: stack.visible) && stack.appeared.isSubset(of: Set(0..<12)), "N5a window: \(stack.visible.sorted()), ever \(stack.appeared.sorted())")
}

/// **N4.** Scrolled so the grid is half visible (the grid at y 30 scrolled to 330, and at y 900 scrolled to 1200), the cells the viewport
/// holds (28...51 in both) are visible and the window at rest is no wider than the overscan allows.
@Test @MainActor func aNestedGridHalfScrolledIntoViewHoldsTheCellsTheViewportHolds() throws {
    let near = NestedSeen(), far = NestedSeen()
    let a = try harnessWindow(size: sz(200, 200)) { scroller { Color(.accent).frame(width: Pixels(40), height: Pixels(30)); grid(near); tall(5) } }
    settle(a)
    try scrollDown(a, steps: 3)
    a.scroll(at: pt(20, 100), byDeltaX: 0, deltaY: -30); settle(a)
    #expect(Set(28..<52).isSubset(of: near.visible) && near.visible.isSubset(of: Set(16..<60)), "N4a: \(near.visible.sorted())")
    let b = try harnessWindow(size: sz(200, 200)) { scroller { tall(3); grid(far); tall(3) } }
    settle(b)
    try scrollDown(b, steps: 12)
    #expect(Set(28..<52).isSubset(of: far.visible) && far.visible.isSubset(of: Set(16..<60)), "N4b: \(far.visible.sorted())")
}

// MARK: - The two ways a nested container used to realize far cells

/// **N7.** A grid at y 900 is built for the row the outer overscan pulled in, as soon as the viewport is within two 300-point rows
/// of it. Until the viewport is within the grid's own overscan of it no cell appears; with its first 100 points in view only the
/// first lines do. Mutation: the intersection removed (cells appeared at offset 100).
@Test @MainActor func aGridInARowTheOverscanPulledInAppearsNothingUntilTheViewportReachesIt() throws {
    let seen = NestedSeen()
    let w = try harnessWindow(size: sz(200, 200)) { scroller { tall(3); grid(seen, cells: 400); tall(3) } }
    settle(w)
    seen.reset()   // the cold frame's hinted lines are `aNestedContainerFarBelowTheViewportNeverAppears`'s
    for step in 1...6 {
        try scrollDown(w, steps: 1)
        #expect(seen.appeared.isEmpty, "offset \(step * 100): cells \(seen.appeared.sorted())")
    }
    try scrollDown(w, steps: 2)   // 800: the viewport holds 100 points of the grid
    #expect(!seen.appeared.isEmpty && seen.appeared.isSubset(of: Set(0..<28)), "offset 800: cells \(seen.appeared.sorted())")
}

@MainActor private final class Toggle {
    var on = false
}

/// **N8.** A grid built for the first time (no stored origin) while scrolled, in a unit of fixed height so the toggle moves nothing:
/// far from the viewport none of its cells appears in the build or after; at the viewport only the cells of the lines the viewport
/// holds and the overscan do (the first build is hinted by the enclosing container's own offsets, measured here), never the whole
/// grid. Mutations: the hint removed (the grid took the scroller's offset for its own); the intersection removed.
@Test @MainActor func aNestedGridBuiltForTheFirstTimeWhileScrolledAppearsOnlyNearTheViewport() throws {
    for (offsetSteps, near) in [(2, false), (8, true)] {
        let seen = NestedSeen(), toggle = Toggle()
        let w = try harnessWindow(size: sz(200, 200)) {
            scroller {
                tall(3)
                if toggle.on {
                    grid(seen, cells: 400).frame(height: Pixels(600), alignment: .top)
                } else {
                    Color(.accent).frame(width: Pixels(40), height: Pixels(600))
                }
                tall(3)
            }
        }
        settle(w)
        try scrollDown(w, steps: offsetSteps)
        seen.reset()
        toggle.on = true
        for frame in 1...6 {
            w.window.setNeedsRedraw(); w.tick()
            if near {
                #expect(seen.appeared.count <= coldBound * 4 && seen.appeared.contains(0), "offset \(offsetSteps * 100), frame \(frame): cells \(seen.appeared.count)")
            } else {
                #expect(seen.appeared.isEmpty, "offset \(offsetSteps * 100), frame \(frame): cells \(seen.appeared.sorted())")
            }
        }
        if near { #expect(Set(0..<12).isSubset(of: seen.appeared), "the grid at the viewport shows: \(seen.appeared.sorted())") }
    }
}

// MARK: - A Bismuth-shaped transcript

/// A row of the transcript: a label and either filler or the grid. A `Component` held with `.equatable()`, as Bismuth's rows are.
private struct TranscriptRow: Component, @MainActor Equatable {
    let id: Int
    let gridRow: Int
    let seen: NestedSeen
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            ProposalText("row \(id)").frame(height: Pixels(20))
            if id == gridRow { grid(seen, cells: 32) } else { Color(.accent).frame(width: Pixels(40), height: Pixels(100)) }
        }
    }
    static func == (l: TranscriptRow, r: TranscriptRow) -> Bool { l.id == r.id && l.gridRow == r.gridRow && l.seen === r.seen }
}

@MainActor private func transcript(gridRow: Int, rows: Int = 30, seen: NestedSeen) throws -> TestWindow {
    try harnessWindow(size: sz(200, 200)) {
        ProposalScrollView {
            LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                ForEach(0..<rows, id: \.self) { TranscriptRow(id: $0, gridRow: gridRow, seen: seen).equatable() }
            }
            .padding(.vertical, Pixels(12))
        }
        .defaultScrollAnchor(.bottom)
        .contentMargins(.bottom, Pixels(40), for: .scrollContent)
    }
}

/// **A Bismuth-shaped transcript, 30 rows, bottom-anchored, padded, content margin 40, a 32-cell grid in one row.** The grid's row is
/// far from the bottom: none of its cells appears, at the first frame or after. The grid's row is the last: the cold frame hints it
/// by the enclosing container's estimates and draws at most `coldBound` lines (here all eight); at rest the cells the viewport holds
/// (the last 160 points of the 320, above the margin) are visible and the first lines are not.
/// Mutations: the cold bound removed; the hint removed (the end-pinned scroller's `windowOffset` took every nested grid's end).
@Test @MainActor func aBottomAnchoredTranscriptRealizesOnlyTheGridCellsNearTheViewport() throws {
    let far = NestedSeen()
    let a = try transcript(gridRow: 10, seen: far)
    settle(a)
    #expect(far.appeared.isEmpty, "a grid 19 rows from the bottom: \(far.appeared.sorted())")
    let near = NestedSeen()
    let b = try transcript(gridRow: 29, seen: near)
    settle(b)
    #expect(!near.appeared.isEmpty && near.appeared.count <= coldBound * 4, "the last row's grid: ever \(near.appeared.sorted())")
    #expect(near.visible.isSubset(of: Set(4..<32)) && Set(16..<32).isSubset(of: near.visible), "the last row's grid at rest: \(near.visible.sorted())")
}

// MARK: - No blank frame

/// **A row appended at the bottom of an anchored transcript with a grid draws its cells on the frame that adds it.** The row's grid is
/// hinted from the enclosing container's offsets; the cells it draws first may be the wrong lines (the new unit is still an estimate)
/// but it is not blank, and at rest the viewport's cells are visible.
@Test @MainActor func aRowAppendedToAnAnchoredTranscriptDrawsItsGridOnTheFrameThatAddsIt() throws {
    let seen = NestedSeen(), rows = Toggle()
    let w = try harnessWindow(size: sz(200, 200)) {
        ProposalScrollView {
            LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                ForEach(0..<(rows.on ? 21 : 20), id: \.self) { TranscriptRow(id: $0, gridRow: 20, seen: seen).equatable() }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
    settle(w)
    #expect(seen.appeared.isEmpty)
    rows.on = true
    w.window.setNeedsRedraw(); w.tick()
    #expect(!seen.appeared.isEmpty && seen.appeared.count <= coldBound * 4, "the frame that adds the row: \(seen.appeared.sorted())")
    settle(w)
    #expect(Set(16..<32).isSubset(of: seen.visible), "at rest: \(seen.visible.sorted())")
}

/// **A window opened with a nested grid in view draws its cells on the first frame.** The viewport is not yet known on that frame; the
/// window's height bounds the grid.
@Test @MainActor func aWindowOpenedWithANestedGridInViewDrawsItOnItsFirstFrame() throws {
    let seen = NestedSeen()
    let w = try harnessWindow(size: sz(200, 200)) { scroller { Color(.accent).frame(width: Pixels(40), height: Pixels(30)); grid(seen, cells: 400); tall(2) } }
    #expect(!seen.appeared.isEmpty, "cells on the window's first frame: \(seen.appeared.sorted())")
    #expect(seen.appeared.count <= coldBound * 4, "at most a viewport and the overscan: \(seen.appeared.count)")
    settle(w)
    #expect(Set(0..<16).isSubset(of: seen.visible), "at rest: \(seen.visible.sorted())")
}

// MARK: - A nested LazyVStack, the same arms

/// **N7 and N8 for a nested `LazyVStack`.** A stack in the row after three 300-point rows shows nothing while the viewport is far
/// above it, nothing built for the first time while scrolled far from it, and only the rows near the viewport when it is there.
/// Mutations: the intersection removed; the fresh-container bound removed.
@Test @MainActor func aNestedStackWindowsLikeTheNestedGrid() throws {
    let seen = NestedSeen()
    let w = try harnessWindow(size: sz(200, 200)) { scroller { tall(3); column(seen); tall(3) } }
    settle(w)
    seen.reset()
    for step in 1...6 {
        try scrollDown(w, steps: 1)
        #expect(seen.appeared.isEmpty, "stack rows appeared at offset \(step * 100): \(seen.appeared.sorted())")
    }
    try scrollDown(w, steps: 4)
    #expect(!seen.visible.isEmpty && seen.visible.isSubset(of: Set(0..<20)), "the stack at the viewport shows: \(seen.visible.sorted())")
    #expect(seen.appeared.isSubset(of: Set(0..<24)), "rows ever: \(seen.appeared.sorted())")
}
