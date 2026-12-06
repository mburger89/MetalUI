@testable import MetalUI
import MetalUICore
import MetalUITesting
import Foundation
import Testing

// Record 477, `OG-R`: `EnvironmentValues.sidebarRowSize`. SwiftUI's side is `docs/probes/swiftui-sidebar-row-size.swift` (arms `S`, `H`,
// `X`, two identical runs): in a sidebar list `.small`, `.medium` and `.large` are 24, 32 and 40 point rows and nothing else moves (indent
// 12 per level, label x 25 / 37 / 49, chevron cell 13 wide and as tall as the row at x 12, highlight inset 10 and radius 8); unwritten it
// is the system's Sidebar icon size (medium unless `NSTableViewDefaultSizeMode` says otherwise). MetalUI's `.sidebar` look (`OG-J`) is
// the medium row. The tree is the outline probe's: A (A/B (A/B/D, A/B/E), A/C), Z, M (M/N), in a 300 x 400 window, first row 10 down.

private struct SNode: Identifiable {
    var id: String
    var kids: [SNode]?
}

private func N(_ id: String, _ kids: [SNode]? = nil) -> SNode { SNode(id: id, kids: kids) }

private func probeTree() -> [SNode] {
    [N("A", [N("A/B", [N("A/B/D"), N("A/B/E")]), N("A/C")]), N("Z"), N("M", [N("M/N")])]
}

private let sizes: [(SidebarRowSize, Float)] = [(.small, 24), (.medium, 32), (.large, 40)]

@MainActor private func settle(_ window: TestWindow) { for _ in 0..<4 { window.tick() } }

@MainActor private func texts(_ window: TestWindow) -> [String: Bounds<Pixels>] {
    var found: [String: Bounds<Pixels>] = [:]
    for element in (try? window.elements(role: .staticText)) ?? [] {
        if let value = element.value { found[value] = element.frame }
    }
    return found
}

@MainActor private func visible(_ window: TestWindow) -> [String] {
    texts(window).sorted { $0.value.origin.y.value < $1.value.origin.y.value }.map(\.key)
}

@MainActor private func rows(_ window: TestWindow) -> [TestElement] {
    ((try? window.elements(role: .row)) ?? []).sorted { $0.frame.origin.y.value < $1.frame.origin.y.value }
}

private func rowTop(_ index: Int, _ height: Float) -> Float { 10 + height * Float(index) }

@MainActor private func outlineWindow(size: SidebarRowSize?, selection: String? = nil) throws -> TestWindow {
    let tree = probeTree()
    let binding = Binding<String?>(get: { selection }, set: { _ in })
    return try harnessWindow(size: sz(300, 400)) {
        ProposalScrollView {
            switch size {
            case .none: List(tree, children: \.kids, selection: binding) { ProposalText($0.id) }
            case .some(let size):
                List(tree, children: \.kids, selection: binding) { ProposalText($0.id) }.environment(\.sidebarRowSize, size)
            }
        }
    }
}

/// Opens A, A/B and M with the chevron cells, by a click at the bottom edge of each row's cell (the cell is as tall as the row).
@MainActor private func expandAll(_ window: TestWindow, height: Float) {
    window.click(at: pt(18, rowTop(0, height) + height - 2)); settle(window)    // A
    window.click(at: pt(30, rowTop(1, height) + height - 2)); settle(window)    // A/B
    window.click(at: pt(18, rowTop(6, height) + height - 2)); settle(window)    // M
}

// MARK: - the outline List, per size

/// **Probe `S`: each size's row height, and nothing else moves.** The fully expanded tree has 8 rows of the size's height starting 10 down,
/// full width; labels at x 25 / 37 / 49 (indent 12 per level, a leaf at its sibling group's x) centred in the row; a chevron click at the
/// bottom edge of a row (the cell is as tall as the row) toggles. Mutations: `ListRowChrome.rowHeight` ignoring the environment (the small
/// and large arms fail); the unit wrapper's `minHeight` the size but the header's chevron cell 32 (the small arm's rows are 32, the large
/// arm's chevron click at the bottom edge misses); the indent scaled by the size (the x checks fail).
@Test(arguments: sizes) @MainActor func eachSizeGivesItsRowHeightAndNothingElseMoves(size: SidebarRowSize, height: Float) throws {
    let window = try outlineWindow(size: size)
    settle(window)
    expandAll(window, height: height)
    #expect(visible(window) == ["A", "A/B", "A/B/D", "A/B/E", "A/C", "Z", "M", "M/N"], "\(visible(window))")
    let labels = texts(window)
    let expectedX: [String: Float] = ["A": 25, "A/B": 37, "A/B/D": 49, "A/B/E": 49, "A/C": 37, "Z": 25, "M": 25, "M/N": 37]
    for (index, name) in ["A", "A/B", "A/B/D", "A/B/E", "A/C", "Z", "M", "M/N"].enumerated() {
        let frame = try #require(labels[name])
        #expect(frame.origin.x.value == expectedX[name], "\(name) label x \(frame.origin.x.value)")
        #expect(abs(frame.origin.y.value + frame.size.height.value / 2 - (rowTop(index, height) + height / 2)) <= 0.5,
                "\(name) centred in its \(height) point row: y \(frame.origin.y.value)")
    }
    let found = rows(window)
    #expect(found.count == 8)
    for (index, row) in found.enumerated() {
        #expect(row.frame.origin.y.value == rowTop(index, height) && row.frame.size.height.value == height, "row \(index): \(row.frame)")
        #expect(row.frame.origin.x.value == 0 && row.frame.size.width.value == 300, "row \(index) is full width: \(row.frame)")
    }
}

/// **Probe `S` (highlight): the selection is inset 10 from each side and the row's full height, with 8 point corners, at every size.**
/// Z is the second row. Mutation: the radius scaled by the size; the inset scaled.
@Test(arguments: sizes) @MainActor func theHighlightIsInsetTenAndRoundedEightAtEverySize(size: SidebarRowSize, height: Float) throws {
    let window = try outlineWindow(size: size, selection: "Z")
    settle(window)
    let highlights = window.allRects.filter { $0.bounds.size.height == height && $0.bounds.size.width == 280 }
    let one = try #require(highlights.first, "a 280 x \(height) highlight: \(window.allRects.map { $0.bounds })")
    #expect(highlights.count == 1)
    #expect(one.bounds.origin.x == 10 && one.bounds.origin.y == rowTop(1, height), "Z is the second row: \(one.bounds)")
    #expect(one.cornerRadii.topLeft == 8 && one.cornerRadii.bottomRight == 8, "radius 8: \(one.cornerRadii)")
}

/// **No `sidebarRowSize` is `.medium` on a machine whose Sidebar icon size is unset, as `OG-J` measured, and `.medium` written is the same.**
/// The rows are 32 and the environment reads `.medium`. Mutation: the unwritten default `.small`.
@Test @MainActor func unwrittenIsTheMediumRowAndTheEnvironmentReadsMedium() throws {
    let window = try outlineWindow(size: nil)
    settle(window)
    #expect(rows(window).map { $0.frame.size.height.value } == [32, 32, 32], "\(rows(window).map(\.frame))")
    #expect(EnvironmentValues().sidebarRowSize == .medium)
    let written = try outlineWindow(size: .medium)
    settle(written)
    #expect(rows(written).map { $0.frame }.map { [$0.origin.y.value, $0.size.height.value] }
            == rows(window).map { $0.frame }.map { [$0.origin.y.value, $0.size.height.value] })
}

/// **Divergence 259: SwiftUI scales the row's label font with the size (a 14, 16 and 19 point line for 11, 13 and 15 point text, probe `S`
/// `titleH`), MetalUI changes the row's height only: the label keeps the height it has.** Pinned so the divergence stays true: if the font
/// ever scales, this fails and the row of `docs/divergences.md` is to be removed. Mutation: scale the label's font by the size.
@Test @MainActor func theLabelKeepsItsFontAtEverySizeDivergence259() throws {
    var heights: [Float] = []
    for (size, _) in sizes {
        let window = try outlineWindow(size: size)
        settle(window)
        heights.append(try #require(texts(window)["A"]).size.height.value)
    }
    #expect(Set(heights).count == 1, "label heights at small, medium, large: \(heights)")
}

// MARK: - the content List

/// **The content `List(selection:)` takes the size on its flat rows and its disclosure headers.** Three rows and a group: rows of the size's
/// height from y 10, labels of a flat list at x 16, the group's chevron cell as tall as the row. Mutation: the header's chevron cell
/// fixed at 32 (the small arm's group row is 32 high).
@Test(arguments: sizes) @MainActor func theContentListTakesTheSizeOnFlatRowsAndHeaders(size: SidebarRowSize, height: Float) throws {
    let names = ["one", "two", "three"]
    let flat = try harnessWindow(size: sz(300, 400)) {
        ProposalScrollView {
            List { ForEach(names, id: \.self) { ProposalText($0) } }.environment(\.sidebarRowSize, size)
        }
    }
    settle(flat)
    #expect(visible(flat) == names)
    for (index, name) in names.enumerated() {
        let frame = try #require(texts(flat)[name])
        #expect(frame.origin.x.value == 16, "\(name): \(frame.origin.x.value)")
        #expect(abs(frame.origin.y.value + frame.size.height.value / 2 - (rowTop(index, height) + height / 2)) <= 0.5)
    }
    let grouped = try harnessWindow(size: sz(300, 400)) {
        ProposalScrollView {
            List {
                DisclosureGroup("G") { ProposalText("child") }
                ProposalText("after")
            }.environment(\.sidebarRowSize, size)
        }
    }
    settle(grouped)
    grouped.click(at: pt(18, rowTop(0, height) + height - 2))
    settle(grouped)
    #expect(visible(grouped) == ["G", "child", "after"], "the chevron cell at the row's bottom edge toggled: \(visible(grouped))")
    #expect(rows(grouped).map { $0.frame.size.height.value } == [height, height, height], "\(rows(grouped).map(\.frame))")
}

// MARK: - the environment

private struct SidebarComponent: Component {
    var content: some ElementGroup {
        List(probeTree(), children: \.kids) { ProposalText($0.id) }
    }
}

/// **The value propagates through a `Component` and a container, the nearest writer wins** (`EV-A`). A list in a `Component` under a `.small`
/// writer on a `VStack` has 24 point rows; an inner `.large` writer over the component wins. Mutation: the key carried in a `Frame` field
/// that a `Component` does not forward (the first arm falls back to 32).
@Test @MainActor func theSizePropagatesThroughAComponentAndTheNearestWriterWins() throws {
    func heights(_ build: @escaping @MainActor () -> some Element) throws -> [Float] {
        let w = try harnessWindow(size: sz(300, 400)) { build() }
        settle(w)
        return rows(w).map { $0.frame.size.height.value }
    }
    let outer = try heights { VStack(spacing: 0) { ProposalScrollView { SidebarComponent() } }.environment(\.sidebarRowSize, .small) }
    #expect(outer == [24, 24, 24], "\(outer)")
    let inner = try heights {
        VStack(spacing: 0) { ProposalScrollView { SidebarComponent().environment(\.sidebarRowSize, .large) } }
            .environment(\.sidebarRowSize, .small)
    }
    #expect(inner == [40, 40, 40], "\(inner)")
}

/// **A size that changes between frames moves the rows** (the flatten cache of `OG-O` does not keep the old header height): the same
/// window at `.medium`, then `.small`, then `.large`, redrawn. Mutation: the header's chevron cell cached at the first size (the header
/// rows keep 32 while the unit wrapper's minimum changes).
@Test @MainActor func aSizeWrittenLaterRelaysTheRowsOut() throws {
    nonisolated(unsafe) var size = SidebarRowSize.medium
    let tree = probeTree()
    let window = try harnessWindow(size: sz(300, 400)) {
        ProposalScrollView { List(tree, children: \.kids) { ProposalText($0.id) }.environment(\.sidebarRowSize, size) }
    }
    settle(window)
    for (next, height) in [(SidebarRowSize.small, Float(24)), (.large, 40), (.medium, 32)] {
        size = next
        for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
        #expect(rows(window).map { $0.frame.size.height.value } == [height, height, height], "\(next): \(rows(window).map(\.frame))")
    }
}

#if os(macOS)
/// **Unwritten, the size follows the system's Sidebar icon size** (probe `S` with `-NSTableViewDefaultSizeMode` 1 and 3: 24 and 40, an
/// explicit `.medium` still 32). The test puts the value in the argument domain, as the probe's argument did. Mutation: the system value
/// never read (always medium).
@Test(arguments: [(1, Float(24)), (3, Float(40)), (2, Float(32))]) @MainActor func unwrittenFollowsTheSystemSidebarIconSize(mode: Int, height: Float) throws {
    let domain = UserDefaults.argumentDomain
    let saved = UserDefaults.standard.volatileDomain(forName: domain)
    var merged = saved
    merged["NSTableViewDefaultSizeMode"] = mode
    UserDefaults.standard.setVolatileDomain(merged, forName: domain)
    SidebarRowSizeSystem.refresh()
    defer {
        UserDefaults.standard.setVolatileDomain(saved, forName: domain)
        SidebarRowSizeSystem.refresh()
    }
    let window = try outlineWindow(size: nil)
    settle(window)
    #expect(rows(window).map { $0.frame.size.height.value } == [height, height, height], "\(rows(window).map(\.frame))")
    let pinned = try outlineWindow(size: .medium)
    settle(pinned)
    #expect(rows(pinned).map { $0.frame.size.height.value } == [32, 32, 32], "an explicit medium ignores the setting")
}
#endif

// MARK: - windowing

/// **Windowing stays O(visible): a list of 5 000 rows at `.small` realises the rows a viewport holds, as one of 500 does.** The row height is
/// uniform and read once per list, so a scroll step of the same distance asks the same number of element requests in both. Mutation: the
/// height read per row from a fresh environment lookup that walks (not measurable here), or a sized estimate that realises every row
/// (the 5 000 arm's requests exceed the 500's).
@Test @MainActor func windowingIsTheSameForALongListAtASmallSize() throws {
    func step(count: Int) throws -> Int {
        let w = try harnessWindow(size: sz(300, 400)) {
            ProposalScrollView {
                List { ForEach(0..<count, id: \.self) { ProposalText("row \($0)") } }.environment(\.sidebarRowSize, .small)
            }
        }
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -96)
        w.tick()
        return w.lastFrameWork.elementRequests
    }
    let short = try step(count: 500), long = try step(count: 5_000)
    #expect(short == long, "500 rows \(short) requests, 5000 rows \(long)")
    func realised(count: Int) throws -> Int {
        let w = try harnessWindow(size: sz(300, 400)) {
            ProposalScrollView { List { ForEach(0..<count, id: \.self) { ProposalText("row \($0)") } }.environment(\.sidebarRowSize, .small) }
        }
        settle(w)
        return texts(w).count
    }
    let few = try realised(count: 500), many = try realised(count: 5_000)
    #expect(few == many && many < 60, "rows realised: \(few) of 500, \(many) of 5000")
}
