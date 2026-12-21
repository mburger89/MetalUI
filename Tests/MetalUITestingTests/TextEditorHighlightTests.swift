import Foundation
import MetalUICore
@testable import MetalUI
import MetalUITesting
import Testing
#if canImport(Darwin)
import MetalUITestSupport
#endif

// `MD-AB` (record 510): `TextEditor.textEditorHighlights(_:)` draws app-derived ranges of the editor's text with a
// foreground and a background. Colours are told apart by hue: the foreground is red-free (green 0x00FF00 on the glyphs),
// the background blue (0x0000FF).

private let fillHex: UInt32 = 0x0000FF
private let inkHex: UInt32 = 0x00FF00

@MainActor private final class HModel {
    var text: String { didSet { redraw?() } }
    var calls = 0
    var redraw: (@MainActor () -> Void)?
    init(_ text: String) { self.text = text }
    var binding: Binding<String> { Binding(get: { self.text }, set: { self.text = $0 }) }
}

/// `{{...}}` markers of `text`.
@MainActor private func tokens(_ text: String) -> [TextEditorHighlight] {
    var found: [TextEditorHighlight] = []
    var from = text.startIndex
    while let open = text.range(of: "{{", range: from..<text.endIndex),
          let close = text.range(of: "}}", range: open.upperBound..<text.endIndex) {
        found.append(TextEditorHighlight(open.lowerBound..<close.upperBound,
                                         foreground: Color(hex: inkHex), background: Color(hex: fillHex)))
        from = close.upperBound
    }
    return found
}

@MainActor private func editor(_ model: HModel, size: Size<Pixels> = sz(300, 200),
                               highlights: (@MainActor (String) -> [TextEditorHighlight])? = nil) throws -> TestWindow {
    let provider = highlights ?? { text in model.calls += 1; return tokens(text) }
    let w = try harnessWindow(size: size, options: .init(accessibilityClientActive: false)) {
        TextEditor("Notes", text: model.binding).textEditorHighlights(provider)
    }
    model.redraw = { [weak w] in w?.window.setNeedsRedraw() }
    return w
}

private func isFill(_ rect: MUIRect) -> Bool {
    abs(rect.background.h - 2 / 3) < 0.01 && rect.background.a > 0.9
}

private func isInk(_ glyph: MUIGlyph) -> Bool {
    abs(glyph.color.h - 1 / 3) < 0.01 && glyph.color.s > 0.9
}

@MainActor private func settle(_ w: TestWindow) async throws { try await w.runUntilIdle() }

/// 1 — a token's glyphs are drawn in the foreground and a rectangle sits behind it; the other text is the editor's colour.
/// **Mutation:** `paintLines` ignoring `highlights` reddens it.
@Test @MainActor func aHighlightedRangeDrawsItsForegroundAndBackground() async throws {
    let model = HModel("ab {{tok}} cd")
    let w = try editor(model)
    try await settle(w)
    let fills = w.scene.rects.filter(isFill)
    #expect(fills.count == 1, "one background rectangle, got \(fills.count)")
    let ink = w.allGlyphs.filter(isInk), plain = w.allGlyphs.filter { !isInk($0) }
    #expect(ink.count == 7, "the seven characters of the token are green, got \(ink.count)")
    #expect(plain.count == 4, "the other four are the text colour, got \(plain.count)")
    let fill = try #require(fills.first)
    for glyph in ink {
        let centre = glyph.bounds.origin.x + glyph.bounds.size.width / 2
        #expect(centre >= fill.bounds.origin.x && centre <= fill.bounds.origin.x + fill.bounds.size.width,
                "each token glyph sits inside the rectangle: \(glyph.bounds) in \(fill.bounds)")
    }
}

/// 2 — the closure runs on first appearance and on a text change only: not on idle frames, a caret move, a selection change.
/// **Mutation:** running the closure in `paintContent` (every frame) or dropping the cache comparison reddens it.
@Test @MainActor func theClosureRunsOnlyWhenTheTextChanges() async throws {
    let model = HModel("ab {{tok}} cd")
    let w = try editor(model)
    try await settle(w)
    #expect(model.calls == 1, "first appearance: \(model.calls)")
    for _ in 0..<4 { w.window.setNeedsRedraw(); try await settle(w) }
    #expect(model.calls == 1, "idle frames: \(model.calls)")
    w.click(at: Point(x: Pixels(40), y: Pixels(10)))
    try await settle(w)
    w.typeKey(.leftArrow); try await settle(w)
    w.typeKey(.leftArrow, modifierFlags: .shift); try await settle(w)
    w.typeKey(.rightArrow, modifierFlags: .shift); try await settle(w)
    #expect(model.calls == 1, "a caret move and a selection change: \(model.calls)")
    w.typeText("x")
    try await settle(w)
    #expect(model.calls == 2, "typing: \(model.calls)")
    w.typeText("y"); try await settle(w)
    w.typeText("z"); try await settle(w)
    #expect(model.calls == 4, "two more edits: \(model.calls)")
}

/// 3 — the highlights apply to the current text: typing inside a token keeps its range on the edited token, deleting a brace
/// drops it. **Mutation:** applying the previous text's offsets (a cache refreshed one edit late) reddens the second arm.
@Test @MainActor func highlightsFollowEachEdit() async throws {
    let model = HModel("{{a}} b")
    let w = try editor(model)
    try await settle(w)
    #expect(w.allGlyphs.filter(isInk).count == 5)
    w.click(at: Point(x: Pixels(18), y: Pixels(10)))   // inside the token
    try await settle(w)
    w.typeText("Q")
    try await settle(w)
    #expect(model.text.contains("Q"))
    #expect(w.allGlyphs.filter(isInk).count == 6, "the typed letter is inside the token")
    // Delete the closing brace's partner: the token no longer closes and loses its highlight.
    model.text = "{{a} b"
    try await settle(w)
    #expect(!w.scene.rects.contains(where: isFill) && !w.allGlyphs.contains(where: isInk), "the broken token is plain")
}

/// 4 — bad input never traps: a range from a longer string, an empty range, a range past the end, and overlapping
/// ranges (the later wins each colour it sets). **Mutation:** removing the clamp traps; reversing the overlap order reddens
/// the last two expectations.
@Test @MainActor func invalidAndOverlappingRangesAreHandled() async throws {
    let model = HModel("0123456789")
    let other = "a much longer string than the editor's text"
    let w = try editor(model) { text in
        let i = text.index(text.startIndex, offsetBy: 2), j = text.index(text.startIndex, offsetBy: 6)
        return [
            TextEditorHighlight(other.index(other.startIndex, offsetBy: 30)..<other.endIndex, background: Color(hex: fillHex)),
            TextEditorHighlight(i..<i, background: Color(hex: fillHex)),
            TextEditorHighlight(text.endIndex..<other.endIndex, foreground: Color(hex: inkHex)),
            TextEditorHighlight(i..<j),
            TextEditorHighlight(i..<j, foreground: Color(hex: inkHex)),
            TextEditorHighlight(text.index(text.startIndex, offsetBy: 4)..<text.endIndex, foreground: Color(hex: 0xFF00FF))
        ]
    }
    try await settle(w)
    #expect(!w.scene.rects.contains(where: isFill), "out-of-range and empty backgrounds draw nothing")
    #expect(w.allGlyphs.filter(isInk).count == 2, "0x00FF00 holds on offsets 2 and 3 only: the later magenta wins from 4")
    let magenta = w.allGlyphs.filter { abs($0.color.h - 5 / 6) < 0.01 }
    #expect(magenta.count == 6, "the later range wins offsets 4...9")
}

/// 5 — a background across a wrap fills each line's part. **Mutation:** one rectangle for the whole range (not per line) reddens it.
@Test @MainActor func aBackgroundAcrossAWrapFillsEachLine() async throws {
    let model = HModel("start {{one two three four five six seven eight nine ten}} end")
    let w = try editor(model, size: sz(120, 200))
    try await settle(w)
    let fills = w.scene.rects.filter(isFill)
    #expect(fills.count >= 2, "the token wraps over lines: \(fills.count) rectangles")
    #expect(Set(fills.map { $0.bounds.origin.y }).count == fills.count, "one rectangle per line")
}

/// 6 — the selection is drawn over a background, behind the glyphs. **Mutation:** filling the background after the selection reddens it.
@Test @MainActor func theSelectionDrawsOverABackground() async throws {
    let model = HModel("ab {{tok}} cd")
    let w = try editor(model)
    try await settle(w)
    w.click(at: Point(x: Pixels(40), y: Pixels(10)))
    w.typeKey(.init("a"), modifierFlags: TextEditing.platform == .mac ? .command : .control)   // select all
    try await settle(w)
    let rects = w.scene.rects
    let fill = try #require(rects.firstIndex(where: isFill))
    let selection = try #require(rects.lastIndex { abs($0.background.a - 0.3) < 0.02 })
    #expect(fill < selection, "the background is below the selection in paint order")
}

/// 7 — marked text keeps its underline and the highlights shift with the text around it. **Mutation:** not shifting offsets past the
/// marked text moves the token's rectangle off its glyphs.
@Test @MainActor func compositionKeepsItsUnderlineAndTheHighlightsFollow() async throws {
    let model = HModel("ab {{tok}} cd")
    let w = try editor(model)
    try await settle(w)
    w.click(at: Point(x: Pixels(10), y: Pixels(10)))
    w.typeKey(.leftArrow, modifierFlags: .command)   // caret at 0
    try await settle(w)
    #expect(w.setMarkedText("你好"))
    try await settle(w)
    let ink = w.allGlyphs.filter(isInk)
    #expect(ink.count == 7, "the token is still the green glyphs, got \(ink.count)")
    let fill = try #require(w.scene.rects.first(where: isFill))
    for glyph in ink {
        let centre = glyph.bounds.origin.x + glyph.bounds.size.width / 2
        #expect(centre >= fill.bounds.origin.x && centre <= fill.bounds.origin.x + fill.bounds.size.width)
    }
    #expect(w.scene.rects.contains { $0.bounds.size.height == 1 }, "the marked text's underline is drawn")
    #expect(model.calls == 1, "composition does not change the text")
}

/// 8 — an editor without the modifier draws what it did and an empty result draws nothing extra.
@Test @MainActor func noHighlightsDrawNoRectangles() async throws {
    let model = HModel("ab {{tok}} cd")
    let w = try editor(model) { _ in [] }
    try await settle(w)
    #expect(!w.scene.rects.contains(where: isFill) && !w.allGlyphs.contains(where: isInk))
}

/// 9 — right-to-left lines draw unhighlighted, line by line (`MD-AB` item 6): the text systems place a right-to-left line's
/// glyphs in visual order and name no source character for a glyph, so a highlight there could colour the wrong glyphs; the
/// other lines of the same text are highlighted as always, and the closure still sees the whole text.
/// **Mutation:** colouring a right-to-left line by pen order (the first version) colours the other words' glyphs and reddens
/// the first arm; drawing the line check off for every line reddens the second.
@Test(arguments: [
    "\u{5E9}\u{5DC}\u{5D5}\u{5DD} {{tok}} \u{5E2}\u{5D5}\u{5DC}\u{5DD}",
    "abc {{\u{5E9}\u{5DC}\u{5D5}\u{5DD}}} def",
    "\u{5E9}\u{5DC}\u{5D5}\u{5DD} \u{5E2}\u{5D5}\u{5DC}\u{5DD} {{x}}"
])
@MainActor func aRightToLeftLineIsNeverMiscoloured(line: String) async throws {
    let model = HModel(line + "\n{{tok}}")
    let w = try editor(model, size: sz(300, 200))
    try await settle(w)
    // Only the second line, `{{tok}}`, is highlighted: its seven glyphs and one rectangle.
    #expect(w.allGlyphs.filter(isInk).count == 7, "the left-to-right line is highlighted, got \(w.allGlyphs.filter(isInk).count)")
    #expect(w.scene.rects.filter(isFill).count == 1)
    let fill = try #require(w.scene.rects.first(where: isFill))
    #expect(w.allGlyphs.filter(isInk).allSatisfy { $0.bounds.origin.y >= fill.bounds.origin.y - 1 }, "the ink is on the second line")
    #expect(model.calls == 1)
}

#if canImport(Darwin)
/// `MD-AB` cost: an editor with the modifier against a same-process control without it. Requests exact; the closure not called on
/// idle or caret frames; allocations at most the control's on an idle frame and a bounded delta when typing.
/// **Mutation:** running the closure per frame or resolving highlights per paint raises the idle count over the control.
@Test @MainActor func highlightsCostNothingOnAnIdleFrame() async throws {
    func measure(_ highlighted: Bool, _ initial: String = "alpha {{beta}}\ngamma",
                 provider: (@MainActor (String) -> [TextEditorHighlight])? = nil)
        async throws -> (idle: FrameWork, idleAllocations: Int, typing: FrameWork, typingAllocations: Int, calls: Int) {
        let model = HModel(initial)
        let w = highlighted ? try editor(model, highlights: provider) : try harnessWindow(size: sz(300, 200), options: .init(accessibilityClientActive: false)) {
            TextEditor("Notes", text: model.binding)
        }
        model.redraw = { [weak w] in w?.window.setNeedsRedraw() }
        try await w.runUntilIdle()
        w.click(at: Point(x: Pixels(50), y: Pixels(20)))
        try await w.runUntilIdle()
        for _ in 0..<3 { w.window.setNeedsRedraw(); try await w.runUntilIdle() }
        let callsBefore = model.calls
        w.resetFrameWork()
        w.window.setNeedsRedraw()
        try await w.runUntilIdle()
        let idle = totalWork(w)
        let idleAllocations = try #require(countAllocations { w.window.setNeedsRedraw(); w.tick() })
        w.click(at: Point(x: Pixels(60), y: Pixels(20)))
        try await w.runUntilIdle()
        #expect(model.calls == callsBefore, "idle and caret frames call the closure \(model.calls - callsBefore) times")
        w.resetFrameWork()
        w.typeText("x")
        try await w.runUntilIdle()
        let typing = totalWork(w)
        let typingAllocations = try #require(countAllocations { w.typeText("y"); w.tick() })
        return (idle, idleAllocations, typing, typingAllocations, model.calls)
    }
    let control = try await measure(false), with = try await measure(true)
    #expect(with.idle.elementRequests == 0 && with.idle.elementRequests == control.idle.elementRequests)
    #expect(with.idle.elementPrepaints == control.idle.elementPrepaints && with.idle.elementPaints == control.idle.elementPaints)
    #expect(with.typing.elementRequests == control.typing.elementRequests && with.typing.builds == control.typing.builds,
            "typing requests \(with.typing.elementRequests) against \(control.typing.elementRequests)")
    // A provider that finds nothing costs its control exactly (480 against 480). Nothing on the frame tests the optional
    // closure for nil: `hasHighlights` is read instead, because that test allocated once a frame in a debug build.
    let none = try await measure(true, "alpha beta\ngamma"), noneControl = try await measure(false, "alpha beta\ngamma")
    #expect(none.idleAllocations <= noneControl.idleAllocations, "no match: idle \(none.idleAllocations) against \(noneControl.idleAllocations)")
    // What a token adds to a frame is the scene's: a background rectangle and a glyph run for each side of the token
    // (a leaf group each), plus resolving its two colours. Measured: one token +17 (555 against 538), a background alone
    // +21 (559), three tokens +100 (682 against 582) and, typing, +29 (1571 against 1542). The pieces are cut with no
    // allocation and the glyphs are slices of the line's single placement. (The first version built arrays of pieces and
    // placed each run: +112, +96 a background, +288 for three tokens, +125 typing.)
    let three = try await measure(true, "{{a}} {{b}} {{c}}\ngamma"), threeControl = try await measure(false, "{{a}} {{b}} {{c}}\ngamma")
    let bgOnly = try await measure(true, provider: { text in tokens(text).map { TextEditorHighlight($0.range, background: $0.background) } })
    #expect(with.idleAllocations <= control.idleAllocations + 25, "one token: idle \(with.idleAllocations) against \(control.idleAllocations)")
    #expect(bgOnly.idleAllocations <= control.idleAllocations + 30, "a background alone: \(bgOnly.idleAllocations) against \(control.idleAllocations)")
    #expect(three.idleAllocations <= threeControl.idleAllocations + 115, "three tokens: idle \(three.idleAllocations) against \(threeControl.idleAllocations)")
    #expect(with.typingAllocations <= control.typingAllocations + 45,
            "typing \(with.typingAllocations) against \(control.typingAllocations)")
}
#endif
