import Foundation
import MetalUI
import MetalUIScene
import MetalUITesting
import Testing

// Gap 18 (Bismuth): rows of a long bottom-anchored `LazyVStack` that only move while the last row streams. Counts only.

private let lrfVerifyNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and presents the second: the counts this test pins are not its to read"

struct LRFItem: Equatable { let id: Int; let text: String }

func lrfText(_ id: Int) -> String { "row \(id) has some words in it, enough to wrap over a line or two in a column of three hundred points" }

struct LRFRow: Component, @MainActor Equatable {
    let item: LRFItem
    let fraction: Bool
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: 0) {
            Text(item.text).lineSpacing(5)
            if item.id.isMultiple(of: 3) { Text("a second line \(item.id)").font(.system(size: 11)) }
            if fraction { Rectangle().frame(width: Pixels(10), height: Pixels(10.3)) }
        }
        .frame(width: Pixels(300), alignment: .leading)
        .padding(Edges(all: Pixels(10)))
    }
}

struct LRFRoot: Component {
    let side: RPSide
    let rows: Int
    let fraction: Bool
    var grid = false
    var content: some ElementGroup {
        let words = Int(side.inputs.offset)
        let items = (0..<rows).map { i in
            LRFItem(id: i, text: i == rows - 1 ? "streaming" + (0..<words).map { " w\($0)" }.joined() : lrfText(i))
        }
        ScrollView {
            if grid {
                LazyVGrid(columns: [GridItem(.flexible())]) {
                    ForEach(items, id: \.id) { LRFRow(item: $0, fraction: fraction).equatable() }
                }
            } else {
                LazyVStack {
                    ForEach(items, id: \.id) { LRFRow(item: $0, fraction: fraction).equatable() }
                }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
}

struct LRFCounts: CustomStringConvertible {
    var requests = 0, redos = 0, translated = 0, steps = 0
    var description: String { "requests/word \(Double(requests) / Double(max(steps, 1))) redos \(redos) translated \(translated)" }
}

@MainActor func lrfRun(rows: Int, fraction: Bool, words: Int, scale: Float, compare: Bool, grid: Bool = false) async throws -> LRFCounts {
    let pair = try RPPair(size: sz(400, 600), scale: scale, warm: 8, accessibility: false) { side in
        VStack(spacing: 0) { LRFRoot(side: side, rows: rows, fraction: fraction, grid: grid) }
    }
    var out = LRFCounts()
    for step in 0..<words {
        pair.onSide.inputs.offset += 1; pair.offSide.inputs.offset += 1
        pair.on.resetFrameWork()
        await rsSettle()
        pair.redraw()
        for f in pair.on.frameWork {
            out.requests += f.elementRequests; out.redos += f.retainedRedos; out.translated += f.retainedTranslated
        }
        out.steps += 1
        if compare { try pair.compare("word \(step)") }
    }
    return out
}

/// Gap 18 (record 537): 200 words (60 at 2000 rows) appended to the last row, one a frame. No row is redone, and a
/// word costs the streaming row's own requests: 5, and 7 with its 10.3 pt rectangle. Master: 5 redos in every fraction
/// arm, 11.2 (20 rows) and 22.85 (2000 rows) requests a word.
@Test(.enabled(if: !rsVerifying, lrfVerifyNote), arguments: [false, true], [20, 2000]) @MainActor
func aStreamedWordRedoesNothingInALongLazyStack(fraction: Bool, rows: Int) async throws {
    let words = rows > 100 ? 60 : 200
    let out = try await lrfRun(rows: rows, fraction: fraction, words: words, scale: 1, compare: rows <= 100)
    #expect(out.redos == 0, "\(out)")
    #expect(out.requests == words * (fraction ? 7 : 5), "\(out)")
}

/// The same for a `LazyVGrid`'s lines.
@Test(.enabled(if: !rsVerifying, lrfVerifyNote), arguments: [20, 2000]) @MainActor
func aStreamedWordRedoesNothingInALongLazyGrid(rows: Int) async throws {
    let words = rows > 100 ? 60 : 200
    let out = try await lrfRun(rows: rows, fraction: true, words: words, scale: 1, compare: rows <= 100, grid: true)
    #expect(out.redos == 0, "\(out)")
    #expect(out.requests == words * 7, "\(out)")
}

/// The frames an idle window draws after a stream: 30 ticks with no input.
@MainActor func lrfIdle(rows: Int, words: Int, grid: Bool) async throws -> Int {
    let side = RPSide()
    let window = try TestWindow(size: sz(400, 600), textSystem: harnessTextSystem) {
        VStack(spacing: 0) { LRFRoot(side: side, rows: rows, fraction: true, grid: grid) }
    }
    for _ in 0..<8 { window.window.setNeedsRedraw(); window.tick() }
    for _ in 0..<words {
        side.inputs.offset += 1
        await rsSettle()
        window.tick()
    }
    window.tick(); window.tick()
    window.resetFrameWork()
    for _ in 0..<30 {
        await rsSettle()
        window.tick()
    }
    return window.frameWork.count
}

/// An idle window draws nothing. Master: at 2000 rows the recorded (rounded) heights moved the mean, the mean moved the
/// rows and their rounding, and the window drew 30 frames in 30 ticks for ever (25 and 30 words).
@Test(arguments: [20, 2000], [11, 25, 30]) @MainActor
func anIdleLazyStackDrawsNothingAfterStreaming(rows: Int, words: Int) async throws {
    for grid in [false, true] {
        let idle = try await lrfIdle(rows: rows, words: words, grid: grid)
        #expect(idle == 0, "grid \(grid): \(idle) frames at rest")
    }
}

/// `FS-AC`: a lazy stack whose rows were all measured (30, under the cold frame's 32) puts its window's rows where the eager `VStack` does, at fractional heights
/// too (probe `swiftui-lazy-fraction-rows.swift`: SwiftUI's lazy and eager tops agree).
@Test(arguments: [false, true]) @MainActor func aLazyStacksFractionalRowsSitWhereTheEagerStacksDo(grid: Bool) async throws {
    func window(lazy: Bool) throws -> TestWindow {
        let window = try TestWindow(size: sz(400, 600), textSystem: harnessTextSystem) {
            VStack(spacing: 0) { LRFTops(lazy: lazy, grid: grid) }
        }
        for _ in 0..<8 { window.window.setNeedsRedraw(); window.tick() }
        return window
    }
    // The 100-point rectangles are the rows; anything else is the scroll thumb, whose size and place follow the content's extent.
    func rectangles(_ window: TestWindow, rows: Bool) -> [String] {
        window.allRects.filter { ($0.bounds.size.width == 100) == rows }.map { "\($0.bounds.origin.y) \($0.bounds.size.height)" }
    }
    let lazy = try window(lazy: true), eager = try window(lazy: false)
    // At the end, then wheeled up twice: the anchor line changes, so the offsets the index holds place the window.
    for delta: Float in [0, 250, 190] {
        if delta != 0 {
            for side in [lazy, eager] {
                side.scroll(at: pt(200, 300), byDeltaX: 0, deltaY: delta)
                for _ in 0..<4 { side.window.setNeedsRedraw(); side.tick() }
            }
        }
        let some = rectangles(lazy, rows: true), all = rectangles(eager, rows: true)
        #expect(rectangles(lazy, rows: false) == rectangles(eager, rows: false), "the thumb, wheeled \(delta)")
        #expect(some.count < all.count, "the lazy stack realised a window")
        let start = all.firstIndex(of: some.first ?? "")
        #expect(start.map { Array(all.dropFirst($0).prefix(some.count)) } == some, "wheeled \(delta): \(some) in \(all)")
    }
}

struct LRFTops: Component {
    let lazy: Bool
    let grid: Bool
    var content: some ElementGroup {
        ScrollView {
            if grid {
                if lazy {
                    LazyVGrid(columns: [GridItem(.flexible())], spacing: Pixels(8)) { rows }
                } else {
                    VStack(spacing: Pixels(8)) { rows }
                }
            } else if lazy {
                LazyVStack(spacing: Pixels(8)) { rows }
            } else {
                VStack(spacing: Pixels(8)) { rows }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
    var rows: some ElementGroup {
        ForEach(0..<30, id: \.self) { i in Rectangle().frame(width: Pixels(100), height: Pixels(10.3 + Float(i % 3) * 20.45)) }
    }
}
