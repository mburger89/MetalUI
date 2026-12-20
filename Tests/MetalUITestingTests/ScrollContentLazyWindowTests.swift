import Foundation
import MetalUI
import MetalUITesting
import Testing

// `LZ-AB` also windows a lazy container that is NOT nested but sits in a scroller's content away from its top (record 515): in
// `ScrollView { VStack { header; LazyVStack; footer } }` the container is wholly below the viewport at the top of the content and
// wholly above it at the bottom, and realizes no line there, as SwiftUI does (probe N3). Master realized the viewport's lines plus the
// overscan from the clamped scroller offset in both places.

@MainActor private final class ContentSeen {
    var appeared = Set<Int>()
    var visible = Set<Int>()
    func reset() { appeared = []; visible = [] }
}

private enum Shape { case stack, grid, eagerStack, eagerGrid }

@MainActor private func item(_ i: Int, _ seen: ContentSeen) -> some Element {
    Color(.accent).frame(width: Pixels(40), height: Pixels(40))
        .onAppear { seen.appeared.insert(i); seen.visible.insert(i) }
        .onDisappear { seen.visible.remove(i) }
}

private let fourColumns = Array(repeating: GridItem(.fixed(Pixels(40)), spacing: Pixels(0)), count: 4)

/// A 500-point header, the 60 rows (or 240 grid cells) and a 500-point footer in a plain `VStack`, each end carrying a label.
@MainActor private func page(_ shape: Shape, _ seen: ContentSeen) throws -> TestWindow {
    try harnessWindow(size: sz(200, 200)) {
        ProposalScrollView {
            VStack(alignment: .leading, spacing: Pixels(0)) {
                ProposalText("header").frame(height: Pixels(500), alignment: .top)
                switch shape {
                case .stack:
                    LazyVStack(spacing: Pixels(0)) { ForEach(0..<60, id: \.self) { item($0, seen) } }
                case .grid:
                    LazyVGrid(columns: fourColumns, spacing: Pixels(0)) { ForEach(0..<240, id: \.self) { item($0, seen) } }
                case .eagerStack:
                    ForEach(0..<60, id: \.self) { item($0, seen) }
                case .eagerGrid:
                    Grid(horizontalSpacing: Pixels(0), verticalSpacing: Pixels(0)) {
                        ForEach(0..<60, id: \.self) { row in
                            GridRow { ForEach(0..<4, id: \.self) { item(row * 4 + $0, seen) } }
                        }
                    }
                }
                ProposalText("footer").frame(height: Pixels(500), alignment: .top)
            }
        }
    }
}

@MainActor private func settle(_ w: TestWindow, _ frames: Int = 5) {
    for _ in 0..<frames { w.window.setNeedsRedraw(); w.tick() }
}

@MainActor private func wheel(_ w: TestWindow, _ delta: Float) {
    w.scroll(at: pt(20, 100), byDeltaX: 0, deltaY: delta)
    settle(w, 3)
}

/// The top of the `header` and `footer` labels in the viewport, or `-` for one that is not in the tree.
@MainActor private func ends(_ w: TestWindow) -> String {
    let texts = (try? w.elements(role: .staticText)) ?? []
    func y(_ name: String) -> String {
        guard let e = texts.first(where: { ($0.value ?? $0.label) == name }) else { return "-" }
        return String(Int(e.frame.origin.y.value.rounded()))
    }
    return "header \(y("header")) footer \(y("footer"))"
}

/// The unit's index of the first and last line a viewport at `offset` holds in a 500-point-header page of `line`-point lines.
private func linesHeld(offset: Double, line: Double, perLine: Int) -> ClosedRange<Int> {
    let first = Int(((offset - 500) / line).rounded(.down)), last = Int(((offset + 200 - 500) / line).rounded(.down))
    return (Swift.max(0, first) * perLine)...(Swift.max(0, last) * perLine + perLine - 1)
}

/// **A lazy container in a scroller's content away from its top realizes only what the viewport reaches** (`LZ-AB`, SwiftUI's N3).
/// The cold first frame realizes master's slice (the viewport is not known, `coldLines`: a container that is not nested keeps master's
/// cold frame) and it is gone at rest; at rest and while
/// scrolling toward the container nothing appears until the viewport is within its overscan; scrolled into it the rows the viewport
/// holds are visible; scrolled on into the footer the rows disappear and only near rows ever appeared on the way. Mutation: the
/// non-nested intersection removed from `LazyLinePlanner.plan` (rows appeared while the viewport was in the header).
@Test @MainActor func aLazyContainerBelowATallHeaderRealizesOnlyWhatTheViewportReaches() throws {
    for (shape, perLine, line) in [(Shape.stack, 1, 40.0), (Shape.grid, 4, 40.0)] {
        let seen = ContentSeen()
        let w = try page(shape, seen)
        let cold = seen.appeared.count
        #expect(cold <= 32 * perLine, "\(shape): the cold frame realized \(cold)")
        settle(w)
        #expect(seen.visible.isEmpty, "\(shape): visible at rest above the container: \(seen.visible.sorted())")
        seen.reset(); settle(w)
        #expect(seen.appeared.isEmpty, "\(shape): appeared at rest: \(seen.appeared.sorted())")
        for step in 1...2 {   // offsets 100, 200: more than the overscan above the container
            wheel(w, -100)
            #expect(seen.appeared.isEmpty, "\(shape): offset \(step * 100): \(seen.appeared.sorted())")
        }
        // Scroll through the container and out the bottom into the footer, a step at a time.
        var offset = 300.0
        var far = false
        while offset < 3200 {
            wheel(w, -100); offset += 100
            let held = linesHeld(offset: offset, line: line, perLine: perLine)
            let slack = 6 * perLine
            let allowed = Swift.max(0, held.lowerBound - slack)...(held.upperBound + slack)
            #expect(seen.appeared.allSatisfy { allowed.contains($0) || offset >= 3200 }, "\(shape): offset \(offset): \(seen.appeared.sorted())")
            if offset > 600 && offset < 2800 {
                #expect(!seen.visible.isEmpty && seen.visible.isSubset(of: allowed), "\(shape): offset \(offset) visible \(seen.visible.sorted())")
            }
            if offset >= 3200 { far = true }
            seen.appeared = []
        }
        #expect(far && seen.visible.isEmpty, "\(shape): the footer reached with rows visible: \(seen.visible.sorted())")
    }
}

/// **Back up through the container nothing jumps.** From the bottom of the page (offset 3200) 32 wheel steps of 100 up: after step `k`
/// the header's top stands at `-(3200 - 100k)` and the footer's at `2900 - (3200 - 100k)`, exactly where a page of plain views puts
/// them, whatever estimate the lazy container's unmeasured rows carry (this passes on master's window too: it pins that the empty
/// window above or below the viewport shifts nothing).
@Test @MainActor func scrollingBackThroughALazyContainerMovesNothingButByTheWheel() throws {
    for shape in [Shape.stack, Shape.grid] {
        let w = try page(shape, ContentSeen())
        settle(w)
        for _ in 0..<34 { wheel(w, -100) }
        #expect(ends(w) == "header -3200 footer -300", "\(shape): at the bottom \(ends(w))")
        var wrong: [String] = []
        for k in 1...32 {
            wheel(w, 100)
            let offset = 3200 - 100 * k
            let expected = "header \(-offset) footer \(2900 - offset)"
            let got = ends(w)
            // The labels leave the tree when they are far outside the viewport; a label in the tree stands where the wheel put it.
            func fits(_ want: String, _ have: String) -> Bool { have == "-" || have == want }
            let parts = got.split(separator: " ").map(String.init), want = expected.split(separator: " ").map(String.init)
            if !(fits(want[1], parts[1]) && fits(want[3], parts[3])) { wrong.append("step \(k): \(got), expected \(expected)") }
        }
        #expect(wrong.isEmpty, "\(shape): \(wrong.prefix(5))")
    }
}
