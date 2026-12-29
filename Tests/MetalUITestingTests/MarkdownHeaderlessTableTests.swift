import MetalUI
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import Testing

// A table whose header cells are all empty is drawn without a header row or header rule (`BM-T`, record 540).

/// A rule colour nothing else in these documents draws.
private let ruleGreen = Color(red: 0, green: 1, blue: 0)

private let headless = "|   |   |\n|---|---|\n| a | b |\n| c | d |\n\nafter"
private let headed = "| x | y |\n|---|---|\n| a | b |\n| c | d |\n\nafter"

@MainActor private func tableWindow(_ document: @escaping @MainActor () -> MarkdownDocument) throws -> TestWindow {
    var theme = MarkdownTheme()
    theme.tableRule = ruleGreen
    let window = try harnessWindow(size: sz(300, 400)) {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            MarkdownView(document()).markdownTheme(theme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    markdownSettle(window, frames: 3)
    return window
}

@MainActor private func tableWindow(_ source: String) throws -> TestWindow {
    let document = MarkdownDocument(parsing: source)
    return try tableWindow { document }
}

@MainActor private func cell(_ window: TestWindow, _ value: String) throws -> TestElement {
    try #require(try window.elements(role: .staticText).first { ($0.value ?? $0.label) == value }, "no text \(value)")
}

@MainActor private func top(_ window: TestWindow, _ value: String) throws -> Float {
    try cell(window, value).frame.origin.y.value
}

@MainActor private func texts(_ window: TestWindow) throws -> [String] {
    try window.elements(role: .staticText).compactMap { $0.value ?? $0.label }
}

@MainActor private func rules(_ window: TestWindow) -> [MUIRect] {
    window.allRects.filter { $0.background.s > 0.9 && $0.background.a > 0.3 && abs($0.background.h - 1.0 / 3) < 0.01 }
}

/// The first body row is drawn where a headed table draws its header (`GA7`: the leading `GridRow` with no cells, and
/// this table's slot reuse, leave no band), and the one rule is between the two body rows.
@Test @MainActor func aHeaderlessTableDrawsNoBandAndNoHeaderRule() throws {
    let bare = try tableWindow(headless), full = try tableWindow(headed)
    #expect(try top(bare, "a") == top(full, "x"), "the first body row is where a header row would be")
    #expect(try texts(bare) == ["a", "b", "c", "d", "after"], "reading order, no header cells")
    #expect(rules(full).count == 2 && rules(bare).count == 1, "\(rules(full).count) \(rules(bare).count)")
    let rule = try #require(rules(bare).first)
    // The harness draws at scale 1, so device pixels are points.
    let a = try top(bare, "a"), c = try top(bare, "c")
    #expect(rule.bounds.origin.y > a && rule.bounds.origin.y < c, "\(a) \(rule.bounds.origin.y) \(c)")
    // The whole block is one header row and one rule shorter than the headed table's.
    let bareHeight = try top(bare, "after") - top(bare, "a"), fullHeight = try top(full, "after") - top(full, "x")
    let rowStep = try top(full, "c") - top(full, "a")
    #expect(fullHeight - bareHeight == rowStep, "\(fullHeight) \(bareHeight) \(rowStep)")
}

/// The weights the fonts of a document's frames are resolved with. (The harness font has no bold face, so a cell's
/// width cannot tell.)
@MainActor private func weights(_ source: String) throws -> Set<Double> {
    let document = MarkdownDocument(parsing: source)
    let meter = MarkdownMeterTextSystem(harnessTextSystem())
    let window = try TestWindow(size: sz(300, 200), textSystem: { meter }) {
        VStack(alignment: .leading, spacing: Pixels(0)) { MarkdownView(document) }
    }
    markdownSettle(window, frames: 3)
    return meter.resolvedWeights
}

/// The first body row is not drawn as a header: it keeps the body's regular weight.
@Test @MainActor func aHeaderlessTablesFirstRowIsNotBold() throws {
    let headed = try weights("| x |\n|---|\n| cell |")
    #expect(headed.count == 2, "a header is bold, so this test can tell: \(headed)")
    #expect(try weights("|   |\n|---|\n| cell |") == weights("cell"), "body weight only")
}

@Test @MainActor func aHeaderlessTableKeepsItsDelimiterAlignment() throws {
    let window = try tableWindow("|   |   |\n|:--|--:|\n| a | b |\n| ccccc | dddddd |")
    func maxX(_ s: String) throws -> Float { let f = try cell(window, s).frame; return f.origin.x.value + f.size.width.value }
    #expect(try maxX("b") == maxX("dddddd"), "right column")
    #expect(try cell(window, "a").frame.origin.x == cell(window, "ccccc").frame.origin.x, "left column")
}

/// No body rows: nothing is drawn. The block is still there, so it keeps the block spacing around it.
@Test @MainActor func aHeaderlessTableWithNoBodyRowsDrawsNothing() throws {
    let window = try tableWindow("|   |   |\n|---|---|\n\nafter")
    let alone = try tableWindow("after")
    #expect(try texts(window) == ["after"])
    #expect(rules(window).isEmpty)
    #expect(try top(window, "after") == top(alone, "after") + MarkdownTheme().blockSpacing.value)
}

/// One non-empty header cell, a non-breaking space entity included, keeps the header row and its rule.
@Test @MainActor func aPartlyEmptyHeaderKeepsItsHeader() throws {
    let reference = try tableWindow(headed)
    for source in ["|   | y |\n|---|---|\n| a | b |\n| c | d |\n\nafter",
                   "| &nbsp; |   |\n|---|---|\n| a | b |\n| c | d |\n\nafter"] {
        let window = try tableWindow(source)
        #expect(try top(window, "a") == top(reference, "a"), "\(source)")
        #expect(rules(window).count == 2, "\(source)")
    }
}

@Test @MainActor func aStreamedHeaderlessTableGainsItsRows() throws {
    @MainActor final class Holder { var document = MarkdownDocument(parsing: "|   |   |\n|---|---|\n") }
    let holder = Holder()
    let window = try tableWindow { holder.document }
    #expect(try texts(window) == [] && rules(window).isEmpty)
    holder.document.append("| a | b |\n")
    markdownSettle(window, frames: 3)
    #expect(try texts(window) == ["a", "b"] && rules(window).isEmpty)
    holder.document.append("| c | d |\n")
    markdownSettle(window, frames: 3)
    #expect(try texts(window) == ["a", "b", "c", "d"] && rules(window).count == 1)
}
