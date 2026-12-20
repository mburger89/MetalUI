import Foundation
import MetalUI
import MetalUITestSupport
import MetalUITesting
import Testing

// `LZ-AB` (record 515): what the nested window does to a bottom-anchored transcript the user scrolls up through, and what it costs.
// Both files' numbers were measured on master `fc403b3f` by the same bodies in a detached worktree; the numbers of rows that hold no
// nested container are master's exactly.

@MainActor private final class AnchorSeen {
    var cells = Set<Int>()
    var visible = Set<Int>()
}

private struct AnchorRow: Component, @MainActor Equatable {
    let id: Int
    let seen: AnchorSeen
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            ProposalText("row \(id)").frame(height: Pixels(20))
            if id.isMultiple(of: 3) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Pixels(40)), spacing: Pixels(0)), count: 4), spacing: Pixels(0)) {
                    ForEach(0..<32, id: \.self) { cell in
                        Color(.accent).frame(width: Pixels(40), height: Pixels(40)).onAppear { seen.cells.insert(id * 100 + cell); seen.visible.insert(id * 100 + cell) }
                            .onDisappear { seen.visible.remove(id * 100 + cell) }
                    }
                }
            } else {
                Color(.accent).frame(width: Pixels(40), height: Pixels(100))
            }
        }
    }
    static func == (l: AnchorRow, r: AnchorRow) -> Bool { l.id == r.id && l.seen === r.seen }
}

@MainActor private func anchored(rows: Int = 12, seen: AnchorSeen = AnchorSeen()) throws -> TestWindow {
    try harnessWindow(size: sz(200, 200)) {
        ProposalScrollView {
            LazyVStack(alignment: .leading, spacing: Pixels(0)) {
                ForEach(0..<rows, id: \.self) { AnchorRow(id: $0, seen: seen).equatable() }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
}

/// `id@top` of every `row n` label inside the 200-point viewport, in id order.
@MainActor private func labels(_ w: TestWindow) -> String {
    let found = ((try? w.elements(role: .staticText)) ?? []).compactMap { e -> (Int, Float)? in
        guard let text = e.value ?? e.label, text.hasPrefix("row "), let n = Int(text.dropFirst(4)) else { return nil }
        let y = e.frame.origin.y.value
        return (y + e.frame.size.height.value > 0 && y < 200) ? (n, y) : nil
    }
    return found.sorted { $0.0 < $1.0 }.map { "\($0.0)@\(Int($0.1.rounded()))" }.joined(separator: " ")
}

/// **The anchor holds as the user scrolls up.** From the bottom of a 12-row transcript (rows 0, 3, 6 and 9 hold a 32-cell grid, 340
/// points; the others 120), 40 wheel steps of 25 points up: each step's labels are printed and compared with master's, step by step.
/// A nested grid that is not yet near the viewport is measured at its line estimate, so a row above the viewport can be shorter than
/// its real height; what this pins is that nothing in view moves other than by the wheel. Mutation: the above-side extent dropped
/// (`atOffset` of an empty window taken as 0).
@Test @MainActor func scrollingUpThroughGridRowsMovesNothingButByTheWheel() throws {
    let seen = AnchorSeen()
    let w = try anchored(seen: seen)
    for _ in 0..<8 { w.window.setNeedsRedraw(); w.tick() }
    var steps: [String] = [labels(w)]
    for _ in 0..<40 {
        w.scroll(at: pt(20, 100), byDeltaX: 0, deltaY: 25)
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        steps.append(labels(w))
    }
    #expect(steps == masterSteps, "steps that differ from master's: \(zip(steps, masterSteps).enumerated().filter { $0.element.0 != $0.element.1 }.map { "\($0.offset): \($0.element.0) (master \($0.element.1))" })")
    // Master realized every cell of the four grids (128); a cell that never appeared is a cell nobody saw.
    #expect(seen.cells.count <= 128)
}

/// Master `fc403b3f`'s labels in view at the bottom and after each of 40 wheel steps of 25 points up.
private let masterSteps: [String] = [
    "11@81",
    "10@-14 11@106",
    "10@11 11@131",
    "10@36 11@156",
    "10@61 11@181",
    "10@86",
    "10@111",
    "10@136",
    "10@161",
    "10@186",
    "",
    "",
    "",
    "",
    "",
    "9@-4",
    "9@21",
    "9@46",
    "9@71",
    "9@96",
    "8@1 9@121",
    "8@26 9@146",
    "8@51 9@171",
    "8@76 9@196",
    "8@101",
    "7@6 8@126",
    "7@31 8@151",
    "7@56 8@176",
    "7@81",
    "7@106",
    "7@131",
    "7@156",
    "7@181",
    "",
    "",
    "",
    "",
    "",
    "6@-9",
    "6@16",
    "6@41"
]

/// **A replayed `.equatable()` row's nested grid holds every cell the viewport holds, after every wheel step** (the same transcript).
/// The rows' grids are windowed by what their enclosing container says about the viewport; a version that stored the grid's origin
/// in a compared state a replay skipped (verify mode: `writeMissed`) drew holes here. The 40 steps are read from the labels' real
/// positions: each grid line the viewport intersects has its four cells live.
@Test @MainActor func aReplayedRowsNestedGridHoldsEveryCellTheViewportHolds() throws {
    let seen = AnchorSeen()
    let w = try anchored(seen: seen)
    for _ in 0..<8 { w.window.setNeedsRedraw(); w.tick() }
    var holes: [String] = []
    for step in 0..<40 {
        w.scroll(at: pt(20, 100), byDeltaX: 0, deltaY: 25)
        for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
        for e in (try? w.elements(role: .staticText)) ?? [] {
            guard let text = e.value ?? e.label, text.hasPrefix("row "), let id = Int(text.dropFirst(4)), id.isMultiple(of: 3) else { continue }
            let gridTop = Double(e.frame.origin.y.value) + 20
            for line in 0..<8 where gridTop + Double(line) * 40 + 40 > 0 && gridTop + Double(line) * 40 < 200 {
                let missing = (0..<4).map { id * 100 + line * 4 + $0 }.filter { !seen.visible.contains($0) }
                if !missing.isEmpty { holes.append("step \(step) row \(id) line \(line): \(missing)") }
            }
        }
    }
    #expect(holes.isEmpty, "cells missing in view: \(holes.prefix(8))")
}

// MARK: - Cost

#if canImport(Darwin)   // `countAllocations` is libmalloc's (`PA-J`)

private struct Cost: Equatable, CustomStringConvertible {
    var requests = 0, allocations = 0
    var description: String { "requests \(requests), allocations \(allocations)" }
}

/// An idle frame, then one wheel step and its frame: element requests of the last frame and allocations of the whole step.
@MainActor private func costs(_ w: TestWindow) throws -> (idle: Cost, wheel: Cost) {
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    let idleAllocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
    let idle = Cost(requests: w.lastFrameWork.elementRequests, allocations: idleAllocations)
    let wheelAllocations = try #require(countAllocations {
        w.scroll(at: pt(20, 100), byDeltaX: 0, deltaY: 25)
        w.window.setNeedsRedraw(); w.tick()
    })
    return (idle, Cost(requests: w.lastFrameWork.elementRequests, allocations: wheelAllocations))
}

@MainActor private func plain(_ kind: Int, bottom: Bool) throws -> TestWindow {
    try harnessWindow(size: sz(200, 200)) {
        let scroller = ProposalScrollView {
            if kind == 0 {
                LazyVStack(spacing: Pixels(0)) { ForEach(0..<150, id: \.self) { _ in Color(.accent).frame(width: Pixels(40), height: Pixels(20)) } }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Pixels(40)), spacing: Pixels(0)), count: 4), spacing: Pixels(0)) {
                    ForEach(0..<1000, id: \.self) { _ in Color(.accent).frame(width: Pixels(40), height: Pixels(40)) }
                }
            }
        }
        return bottom ? scroller.defaultScrollAnchor(.bottom) : scroller
    }
}

/// **Lazy containers with no nested container cost master's** (`SWIFT_DETERMINISTIC_HASHING=1`): a stack and a grid, plain and
/// bottom-anchored, an idle frame and a wheel step. Master's `fc403b3f` figures are the literals.
@Test @MainActor func lazyContainersWithNoNestedContainerCostWhatTheyDid() throws {
    // (idle requests, idle allocations, wheel requests, wheel allocations) on master.
    let master: [(String, Int, Bool, [Int])] = [
        ("stack", 0, false, [27, 1320, 27, 2698]), ("grid", 1, false, [65, 3180, 65, 6418]),
        ("stack bottom", 0, true, [25, 1231, 29, 2876]), ("grid bottom", 1, true, [57, 2816, 65, 6405])
    ]
    for (name, kind, bottom, m) in master {
        let c = try costs(try plain(kind, bottom: bottom))
        #expect(c.idle.requests == m[0] && c.wheel.requests == m[2], "\(name): requests \(c.idle.requests) / \(c.wheel.requests), master \(m[0]) / \(m[2])")
        #expect(c.idle.allocations <= m[1] && c.wheel.allocations <= m[3], "\(name): allocations \(c.idle.allocations) / \(c.wheel.allocations), master \(m[1]) / \(m[3])")
    }
}

/// A row with a grid near the top of a scroller, and the bottom-anchored transcript: the nested cases.
@Test @MainActor func nestedGridCosts() throws {
    let seen = AnchorSeen()
    let a = try anchored(seen: seen)
    let c = try costs(a)
    // Master: idle 1 / 3639, wheel 1 / 9592 (a window of 4 grids realized in full).
    #expect(c.idle.requests == 1 && c.idle.allocations <= 3639 && c.wheel.allocations <= 9592, "nested transcript: \(c.idle), \(c.wheel)")
    let b = try harnessWindow(size: sz(200, 200)) {
        ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                Color(.accent).frame(width: Pixels(40), height: Pixels(30))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Pixels(40)), spacing: Pixels(0)), count: 4), spacing: Pixels(0)) {
                    ForEach(0..<60, id: \.self) { _ in Color(.accent).frame(width: Pixels(40), height: Pixels(40)) }
                }
                ForEach(0..<5, id: \.self) { _ in Color(.accent).frame(width: Pixels(40), height: Pixels(300)) }
            }
        }
    }
    let d = try costs(b)
    // Master: idle 72 / 3548, wheel 72 / 7154.
    #expect(d.idle.requests <= 72 && d.idle.allocations <= 3548 && d.wheel.requests <= 72 && d.wheel.allocations <= 7154, "nested grid in row 1: \(d.idle), \(d.wheel)")
}
#endif
