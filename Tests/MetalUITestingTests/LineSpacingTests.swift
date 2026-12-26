import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import Observation
import Testing

// `.lineSpacing(_:)` through the public surface (`TE-AZ`, record 535; probe `docs/probes/swiftui-line-spacing.swift`):
// the spacing sits between lines only, a negative value lays a `Text` out as 0, it reaches every text below, and it
// takes effect through retention and the layout memo.

private let threeLines = "One\nTwo\nThree"

@MainActor private func height(_ window: TestWindow, _ id: String) throws -> Float {
    try window.frame(ofID: id).size.height.value
}

/// The height of one line in the harness font, read as the difference of a two-line and a one-line text.
@MainActor private func textWindow(spacing: Double?, _ make: @escaping @MainActor () -> Text) throws -> Float {
    let window = try harnessWindow {
        VStack(spacing: Pixels(0)) {
            if let spacing {
                make().id("t").lineSpacing(spacing)
            } else {
                make().id("t")
            }
        }
    }
    return try height(window, "t")
}

/// 1 — between lines only: n lines gain `(n − 1) × s`, a fraction rounds the total up, one line and a negative value
/// change nothing. **Mutation:** `TextLayoutOptions.spacing` returning 0.
@Test @MainActor func theSpacingSitsBetweenLinesOnly() throws {
    let plain = try textWindow(spacing: nil) { Text(threeLines) }
    let ten = try textWindow(spacing: 10) { Text(threeLines) }
    #expect(ten == plain + 20, "\(plain) → \(ten)")
    #expect(try textWindow(spacing: 2.5) { Text(threeLines) } == plain + 5)
    #expect(try textWindow(spacing: 2.3) { Text(threeLines) } == (plain + 4.6).rounded(.up))
    #expect(try textWindow(spacing: -4) { Text(threeLines) } == plain)
    #expect(try textWindow(spacing: 10) { Text("One") } == textWindow(spacing: nil) { Text("One") })
    // A trailing break's empty line and a blank line count (probe `P5`).
    #expect(try textWindow(spacing: 10) { Text("A\n\nB") } == textWindow(spacing: nil) { Text("A\n\nB") } + 20)
}

/// 2 — the styled path (two styles) gains the same. **Mutation:** as 1; the styled boxes keeping their tops.
@Test @MainActor func aConcatenatedTextGainsTheSameSpacing() throws {
    let make: @MainActor () -> Text = { Text("One\nTw").bold() + Text("o\nThree") }
    #expect(try textWindow(spacing: 10, make) == textWindow(spacing: nil, make) + 20)
}

/// 3 — it is an environment value: it reaches every text below a container, and the nearest writer wins.
@Test @MainActor func theSpacingReachesEveryTextAndTheNearestWriterWins() throws {
    func heights(outer: Double) throws -> (Float, Float) {
        let window = try harnessWindow {
            VStack(spacing: Pixels(0)) {
                Text(threeLines).id("a")
                Text(threeLines).id("b").lineSpacing(0)
            }
            .lineSpacing(outer)
        }
        return (try height(window, "a"), try height(window, "b"))
    }
    let plain = try heights(outer: 0), spaced = try heights(outer: 10)
    #expect(spaced.0 == plain.0 + 20)
    #expect(spaced.1 == plain.1)
}

/// 4 — a `lineLimit` keeps the spacing between the kept lines, a reserved lower bound counts none (probe `L2`), and a
/// height proposal keeps the lines that fit with their spacing. **Mutations:** the plain path's `floor(h / lineHeight)`;
/// the reserved height counting spacing.
@Test @MainActor func aLineLimitAndAHeightProposalCountTheSpacing() throws {
    let line = try textWindow(spacing: nil) { Text("One") }
    func limited(_ limit: Int, reserves: Bool, _ text: String) throws -> Float {
        let window = try harnessWindow {
            VStack(spacing: Pixels(0)) { Text(text).id("t").lineLimit(limit, reservesSpace: reserves).lineSpacing(10) }
        }
        return try height(window, "t")
    }
    #expect(try limited(2, reserves: false, threeLines) == 2 * line + 10)
    #expect(try limited(3, reserves: true, "Hi") == 3 * line)
    for styled in [false, true] {
        func boxed(_ h: Float) throws -> Float {
            let window = try harnessWindow {
                VStack(spacing: Pixels(0)) {
                    VStack(spacing: Pixels(0)) {
                        (styled ? Text("One\n").bold() + Text("Two\nThree") : Text(threeLines)).id("t")
                    }.frame(height: Pixels(h))
                }.lineSpacing(10)
            }
            return try height(window, "t")
        }
        #expect(try boxed(2 * line + 9) == line, "styled \(styled): the second line does not fit")
        #expect(try boxed(2 * line + 10) == 2 * line + 10, "styled \(styled)")
    }
}

/// 5 — the drawn rows are a line plus the spacing apart, and the baselines a stack aligns by follow.
/// **Mutations:** the placement pitch keeping the line height; the last baseline ignoring the spacing.
@Test @MainActor func theDrawnRowsAndTheLastBaselineFollowThePitch() throws {
    for styled in [false, true] {
        func rows(_ spacing: Double) throws -> (rows: [Float], x: Float) {
            let window = try harnessWindow(size: sz(300, 200)) {
                HStack(alignment: .lastTextBaseline, spacing: Pixels(0)) {
                    Text("x").id("x")
                    (styled ? Text("o\n").foregroundStyle(Color.secondary) + Text("o\no") : Text("o\no\no"))
                        .lineSpacing(spacing)
                }
            }
            // The leftmost glyph is the `x`; the rows are the `o`s' (a set: a line break may place a glyph too).
            let glyphs = window.scene.glyphs
            let x = try #require(glyphs.min { $0.bounds.origin.x < $1.bounds.origin.x }, "no glyphs drawn")
            let ys = Set(glyphs.filter { $0.bounds.origin.x > x.bounds.origin.x + 3 }.map(\.bounds.origin.y)).sorted()
            return (ys, x.bounds.origin.y)
        }
        let plain = try rows(0), spaced = try rows(10)
        try #require(plain.rows.count == 3 && spaced.rows.count == 3, "styled \(styled): \(plain.rows)")
        // The stack centres its content, so compare distances, not positions.
        for i in 1...2 {
            #expect(spaced.rows[i] - spaced.rows[i - 1] == plain.rows[i] - plain.rows[i - 1] + 10, "styled \(styled): \(spaced.rows)")
        }
        #expect(spaced.x - spaced.rows[2] == plain.x - plain.rows[2], "styled \(styled): the x follows the last line")
    }
}

@Observable @MainActor private final class SpacingModel { var spacing = 0.0 }

private struct Panel: Component, @MainActor Equatable {
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            Text(threeLines).id("t")
            ProposalText(threeLines).id("p")
        }
    }
    static func == (l: Panel, r: Panel) -> Bool { true }
}

/// 6 — a change reaches text that was laid out before: a retained `.equatable()` occurrence, replayed while the value
/// holds, is re-laid and redrawn at the new spacing. **Mutation:** `lineSpacing` dropped from `TextLeafKey`.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying)) @MainActor func aSpacingChangeReachesARetainedOccurrence() throws {
    let model = SpacingModel()
    let window = try harnessWindow {
        VStack(spacing: Pixels(0)) { Panel().equatable().lineSpacing(model.spacing) }
    }
    for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
    try #require(window.lastFrameWork.retainedHits > 0, "the panel is replayed before the change")
    func drawn() -> Float {
        let ys = window.scene.glyphs.map(\.bounds.origin.y)
        return (ys.max() ?? 0) - (ys.min() ?? 0)
    }
    let plain = (try height(window, "t"), try height(window, "p")), rows = drawn()
    model.spacing = 10
    window.window.setNeedsRedraw(); window.tick()
    #expect(try height(window, "t") == plain.0 + 20)
    #expect(try height(window, "p") == plain.1 + 20)
    #expect(drawn() == rows + 40, "six rows: \(rows) → \(drawn())")
    // And again once the new spacing is the retained one.
    for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
    #expect(window.lastFrameWork.retainedHits > 0)
    #expect(drawn() == rows + 40)
}

/// 7 — Markdown takes it: a fence, whose 32-line chunks are spaced like its lines. With a highlighter the chunks are
/// styled leaves the layout memo keys. **Mutations:** the chunk column's spacing left at 0; `lineSpacing` dropped from
/// `RichTextLeafKey` (the highlighted arm).
@Test @MainActor func aMarkdownFenceIsSpacedAcrossItsChunks() throws {
    let code = (0..<40).map { "let v\($0) = 1" }.joined(separator: "\n")
    for highlighter in [nil, BasicCodeHighlighter()] as [(any MarkdownCodeHighlighter)?] {
        let model = SpacingModel()
        let document = MarkdownDocument(parsing: "```swift\n\(code)\n```\n")
        let window = try harnessWindow(size: sz(400, 2000)) {
            VStack(spacing: Pixels(0)) {
                MarkdownView(document).codeHighlighter(highlighter).id("m").lineSpacing(model.spacing)
            }
        }
        for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
        let plain = try height(window, "m")
        model.spacing = 10
        for _ in 0..<3 { window.window.setNeedsRedraw(); window.tick() }
        #expect(try height(window, "m") == plain + 39 * 10, "highlighted \(highlighter != nil)")
    }
}

/// 8 — a `TextField` ignores it, single-line and vertical (probe `B4`, `B5`).
@Test @MainActor func aTextFieldIgnoresLineSpacing() throws {
    func heights(_ spacing: Double) throws -> (Float, Float) {
        let window = try harnessWindow {
            VStack(spacing: Pixels(0)) {
                TextField("s", text: .constant("one")).id("s")
                TextField("v", text: .constant(threeLines), axis: .vertical).id("v")
            }.lineSpacing(spacing)
        }
        return (try height(window, "s"), try height(window, "v"))
    }
    let plain = try heights(0), spaced = try heights(10)
    #expect(plain == spaced, "\(plain) \(spaced)")
}

/// 9 — the environment reads what was written, negative included.
@Test @MainActor func theEnvironmentKeepsTheWrittenValue() {
    var values = EnvironmentValues()
    #expect(values.lineSpacing == 0)
    values.lineSpacing = -4
    #expect(values.lineSpacing == -4)
}

/// 10 — a page with the modifier asks the elements the page without it asks, one environment scope apart at most, and an
/// idle frame of it allocates no more than the same page with `.lineSpacing(0)`.
@Test @MainActor func spacingAddsNoElementRequests() throws {
    func requests(_ spacing: Double) throws -> (fresh: Int, idle: Int) {
        let window = try harnessWindow {
            VStack(spacing: Pixels(4)) {
                Text(threeLines)
                Text("a ").bold() + Text("b\nc")
                ProposalText(threeLines)
            }.lineSpacing(spacing)
        }
        let fresh = window.lastFrameWork.elementRequests
        window.window.setNeedsRedraw(); window.tick()
        return (fresh, window.lastFrameWork.elementRequests)
    }
    let zero = try requests(0), five = try requests(5)
    #expect(zero.fresh == five.fresh && zero.idle == five.idle, "\(zero) \(five)")
}

/// 11 — the seam: the portable text system adds the spacing between lines, plain and styled, lay a negative one out as 0 and
/// leave one line alone. **Mutation:** as 1.
@Test @MainActor func thePortableSystemMeasuresTheSpacingBetweenLines() throws {
    do {
        let system = harnessTextSystem()
        let font = system.resolveFont(FontDescriptor(size: 13))
        let styled = StyledText(threeLines, runs: [
            StyledTextRun(length: threeLines.utf16.count, style: TextRunStyle(font: font, kerning: 1))])
        for (spacing, added) in [(10.0, 20.0), (2.5, 5.0), (-4.0, 0.0), (.infinity, 0.0)] {
            let options = TextLayoutOptions(lineSpacing: spacing)
            let plain = system.measure(threeLines, font: font, wrappingAt: nil).totalHeight
            #expect(system.measure(threeLines, font: font, wrappingAt: nil, options: options).totalHeight == plain + added)
            let measured = system.measure(styled, wrappingAt: nil, options: options)
            #expect(measured.totalHeight == plain + added, "styled, spacing \(spacing): \(measured.totalHeight)")
            #expect(measured.lines.map(\.top) == [0, plain / 3 + max(added / 2, 0), 2 * (plain / 3 + max(added / 2, 0))])
            #expect(system.measure("One", font: font, wrappingAt: nil, options: options).totalHeight == plain / 3)
        }
    }
}
