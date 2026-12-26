import Testing
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIText
import MetalUITextSystem
@testable import MetalUI

// `.lineSpacing` in a `TextEditor` and in a selectable `Text` (`TE-AZ`): the editor's lines, caret, hit test and scroll
// limit are a line pitch apart, negative values tightening it; a selection fills each line's own box.

@MainActor
private func window(_ text: String, spacing: Double, height: Float = 200)
    throws -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice())
    return try makeFakeWindow(device: device, size: 200) {
        Box { TextEditor("Notes", text: .constant(text)).frame(height: Pixels(height)).lineSpacing(spacing) }
    }
}

@MainActor
private func target(_ window: Window) throws -> (bounds: Bounds<Pixels>, target: TextInputTarget) {
    let hitbox = try #require(window.lastHitboxes.first { $0.handlers.textInput != nil })
    return (hitbox.bounds, try #require(hitbox.handlers.textInput))
}

private func down(_ x: Float, _ y: Float) -> InputEvent {
    .mouseDown(MouseEvent(position: Point(x: Pixels(x), y: Pixels(y)), clickCount: 1))
}

@MainActor private func editorLineHeight() -> Double {
    let system = CoreTextTextSystem()
    let font = TextEditor(text: .constant("x")).resolvedFont(in: EnvironmentValues(), system: system)
    return TextField.lineHeight(font: font, system: system)
}

/// 1 — the caret of a press on the second line sits one pitch down, for a positive and a negative spacing, and a very
/// negative one keeps the pitch at a point. **Mutations:** the pitch keeping the line height; negatives clamped to 0.
@Test @MainActor func anEditorsLinesAreAPitchApart() throws {
    let lh = editorLineHeight()
    for spacing in [10.0, -4.0, -100.0] {
        let pitch = max(lh + spacing, 1)
        let (w, platform) = try window("aaa\nbbb\nccc", spacing: spacing)
        w.drawFrameIfNeeded()
        let (bounds, t) = try target(w)
        let y = Double(bounds.origin.y.value)
        // Aimed at the middle of the second line's pitch.
        platform.simulateInput(down(bounds.origin.x.value + 6, Float(y + pitch * 1.5)))
        w.drawFrameIfNeeded()
        let caret = try #require(platform.textInputAreas.last ?? nil)
        #expect(abs(Double(caret.origin.y.value) - (y + pitch)) < 0.01, "spacing \(spacing): \(caret.origin.y.value)")
        #expect(Double(caret.size.height.value) == lh, "the caret is one line tall")
        #expect(t.lineHeight == pitch)
    }
}

/// 2 — the scroll limit is the content's height less the field's: `(n − 1) × pitch + lineHeight`, no spacing under the
/// last line, and the key model's page keeps "the field less one line". **Mutations:** `n × pitch`; the visible height
/// written without the spacing.
@Test @MainActor func anEditorScrollsToTheEndOfItsLastLine() throws {
    let lh = editorLineHeight()
    let text = (0..<20).map { "line \($0)" }.joined(separator: "\n")
    for spacing in [0.0, 10.0] {
        let (w, _) = try window(text, spacing: spacing, height: 100)
        w.drawFrameIfNeeded()
        let (_, t) = try target(w)
        let pitch = lh + spacing
        #expect(t.maxScrollY == 19 * pitch + lh - 100, "spacing \(spacing): \(t.maxScrollY)")
        let lines = try #require(t.lines)
        #expect(lines.maxScrollY == t.maxScrollY)
        #expect(lines.pageHeight == max(pitch, 100 - lh))
    }
}

/// 3 — an editor offered no height takes its lines' height with the spacing between them.
@Test @MainActor func anEditorsIdealHeightCountsTheSpacing() throws {
    let system = CoreTextTextSystem()
    let font = TextEditor(text: .constant("x")).resolvedFont(in: EnvironmentValues(), system: system)
    let lh = editorLineHeight()
    #expect(TextEditor.contentHeight("a\nb\nc", width: nil, font: font, system: system) == 3 * lh)
    #expect(TextEditor.contentHeight("a\nb\nc", width: nil, font: font, system: system, lineSpacing: 10) == 3 * lh + 20)
}

/// 4 — a selectable text's lines are a pitch apart and each selection rect is one line box tall (the gap between lines
/// is not filled), and a point in the gap hits the line above it.
@Test @MainActor func aSelectionFillsEachLineBoxAndTheGapBelongsToTheLineAbove() throws {
    let system = CoreTextTextSystem()
    var environment = EnvironmentValues()
    environment.lineSpacing = 10
    let resolved = resolveRichText(.plain("abc\ndef"), own: TextStyleRequest(), rich: TextRichFields(),
                                   in: environment, system: system)
    let index = SelectableTextIndex("abc\ndef")
    let geometry = SelectableTextGeometry.make(resolved, index: index, wrappingAt: 100, height: 100, system: system)
    try #require(geometry.lines.count == 2)
    let first = geometry.lines[0], second = geometry.lines[1]
    #expect(second.top == first.height + 10)
    let rects = geometry.rects(for: 0..<7)
    try #require(rects.count == 2)
    #expect(Double(rects[0].size.height.value) == first.height)
    #expect(Double(rects[1].origin.y.value) == second.top)
    let gap = geometry.boundary(at: Point(x: Pixels(100), y: Pixels(Float(first.height + 5))))
    #expect(gap == first.range.upperBound)
}

/// 5 — CoreText's seam: heights add the spacing between lines only (a fraction rounding the total up), a negative one lays
/// out as 0, and the glyph rows, plain and styled, are a line plus the spacing apart. **Mutation:** as
/// `theSpacingSitsBetweenLinesOnly`; `placedGlyphs` or the styled box tops keeping the line height.
@Test @MainActor func coreTextPlacesLinesAPitchApart() throws {
    let system = CoreTextTextSystem()
    let font = system.resolveFont(FontDescriptor(size: 13))
    let text = "o\no\no"
    let styled = StyledText(text, runs: [StyledTextRun(length: text.utf16.count, style: TextRunStyle(font: font, kerning: 1))])
    let plain = system.measure(text, font: font, wrappingAt: nil).totalHeight
    func rows(_ glyphs: [TextGlyph]) -> [Int] { glyphs.map(\.baselineY) }
    let base = rows(system.placeGlyphs(text, font: font, wrappingAt: nil, origin: (x: 0, y: 0), scaleFactor: 1))
    for (spacing, added) in [(10.0, 20.0), (2.5, 5.0), (-4.0, 0.0)] {
        let options = TextLayoutOptions(lineSpacing: spacing)
        #expect(system.measure(text, font: font, wrappingAt: nil, options: options).totalHeight == plain + added)
        #expect(system.measure(styled, wrappingAt: nil, options: options).totalHeight == plain + added)
        let step = max(spacing, 0)
        // CoreText places the line breaks' glyphs too, so count lines by row, not by glyph.
        let lines = Set(base).sorted()
        let expected = base.map { row in row + Int((Double(lines.firstIndex(of: row) ?? 0) * step).rounded()) }
        let placed = rows(system.placeGlyphs(text, font: font, wrappingAt: nil, options: options,
                                             origin: (x: 0, y: 0), scaleFactor: 1))
        let laid = system.layOut(styled, wrappingAt: nil, options: options, origin: (x: 0, y: 0), scaleFactor: 1)
        #expect(zip(placed, expected).allSatisfy { abs($0 - $1) <= 1 } && placed.count == base.count, "\(spacing): \(placed) \(expected)")
        #expect(lines.count == 3 && Set(placed).count == 3, "\(spacing): \(placed)")
        #expect(laid.glyphs.map(\.glyph.baselineY) == placed, "\(spacing)")
    }
}

/// 6 — a wrapped placeholder is drawn at the editor's pitch. **Mutation:** the placeholder placed with default options.
@Test @MainActor func aWrappedPlaceholderTakesTheSpacing() throws {
    func rows(_ spacing: Double) throws -> [Float] {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let (w, _) = try makeFakeWindow(device: device, size: 120) {
            Box { TextEditor("alpha beta gamma delta epsilon zeta", text: .constant("")).lineSpacing(spacing) }
        }
        w.drawFrameIfNeeded()
        return Set(w.lastScene.glyphs.map(\.bounds.origin.y)).sorted()
    }
    let plain = try rows(0), spaced = try rows(10)
    // Glyph tops differ within a line; compare the extents.
    let lines = Int((try #require(plain.last) - plain[0]) / Float(editorLineHeight()))
    try #require(lines >= 1, "\(plain)")
    #expect(try #require(spaced.last) - spaced[0] == (try #require(plain.last) - plain[0]) + Float(10 * lines), "\(plain) \(spaced)")
}
