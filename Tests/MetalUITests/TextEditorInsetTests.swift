import Testing
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIText
import MetalUITextSystem
@testable import MetalUI

// `MD-AA` (record 468; probe `docs/probes/swiftui-text-editor-inset.swift`): a `TextEditor`'s text sits inside the text
// view's 5-point line fragment padding on each side and at the frame's top, and `contentMargins` does not move it.

@MainActor
private func window(_ text: String, size: Int = 200, _ make: @escaping @MainActor (TextEditor) -> TextEditor = { $0 })
    throws -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice())
    return try makeFakeWindow(device: device, size: size) {
        Box { make(TextEditor("Notes", text: .constant(text))) }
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

/// 1 — the first glyph's pen is 5 points in from the left edge and at the top edge (probe `E0`: `firstRect` and the first
/// ink pixel at (5, 0)); a `.plain` editor places it the same. **Mutation:** `linePadding = 0` reddens the x arm.
@Test @MainActor func theFirstGlyphSitsFivePointsInAndAtTheTop() throws {
    for style in [TextEditorStyle.automatic, .plain] {
        let (w, _) = try window("Hello") { $0.textEditorStyle(style) }
        w.drawFrameIfNeeded()
        let (bounds, t) = try target(w)
        #expect(t.originX == Double(bounds.origin.x.value) + 5, "\(style): the text's x")
        #expect(t.originY == Double(bounds.origin.y.value), "\(style): the text's y, no vertical inset")
        let first = try #require(w.lastScene.glyphs.min { $0.bounds.origin.x < $1.bounds.origin.x })
        #expect(Double(first.bounds.origin.x) >= Double(bounds.origin.x.value) + 5 - 0.01
                && Double(first.bounds.origin.x) < Double(bounds.origin.x.value) + 9, "\(style): the glyph is drawn there")
    }
}

/// 2 — an empty editor's caret is at the padding (probe `C0`: (5, 0)). **Mutation:** as 1.
@Test @MainActor func anEmptyEditorsCaretSitsAtTheLinePadding() throws {
    let (w, platform) = try window("")
    w.drawFrameIfNeeded()
    let (bounds, _) = try target(w)
    platform.simulateInput(down(bounds.origin.x.value + 100, bounds.origin.y.value + 100))
    w.drawFrameIfNeeded()
    let caret = try #require(platform.textInputAreas.last ?? nil)
    #expect(caret.origin.x.value == bounds.origin.x.value + 5 && caret.origin.y.value == bounds.origin.y.value)
}

/// 3 — wrapping uses the width inside both paddings: the lines equal those of a text laid out `width - 10` wide and, for a
/// text chosen so the two differ, not those at `width`. **Mutation:** wrap at the full width (`textBounds` keeping the width).
@Test @MainActor func wrappingUsesTheWidthInsideThePadding() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let system = CoreTextTextSystem()
    let font = TextEditor(text: .constant("x")).resolvedFont(in: EnvironmentValues(), system: system)
    // A width at which the first line's break moves by one word between W and W - 10.
    var chosen: (text: String, width: Int)?
    let words = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu"
    for width in 80...200 {
        let a = TextEditor.lineModel(words, width: Double(width), font: font, system: system).lines.map(\.range)
        let b = TextEditor.lineModel(words, width: Double(width - 10), font: font, system: system).lines.map(\.range)
        if a != b { chosen = (words, width); break }
    }
    let pick = try #require(chosen)
    let (w, _) = try window(pick.text, size: pick.width)
    w.drawFrameIfNeeded()
    let (bounds, t) = try target(w)
    #expect(Int(bounds.size.width.value) == pick.width)
    let inside = TextEditor.lineModel(pick.text, width: Double(pick.width - 10), font: font, system: system).lines.map(\.range)
    #expect(t.lines?.lines.map(\.range) == inside)
}

/// 4 — a press in the left padding puts the caret at the line's start, and a press over the third character puts it after
/// the second, where the glyphs are drawn. **Mutation:** hit-test from the frame's edge (`originX` without the padding).
@Test @MainActor func aPressIsAimedAtTheTextWhereItIsDrawn() throws {
    let (w, platform) = try window("abcdef")
    w.drawFrameIfNeeded()
    let (bounds, t) = try target(w)
    let offsets = try #require(t.lines?.lines.first?.offsets)
    platform.simulateInput(down(bounds.origin.x.value + 2, bounds.origin.y.value + 2))
    w.drawFrameIfNeeded()
    #expect(try #require(platform.textInputAreas.last ?? nil).origin.x.value == bounds.origin.x.value + 5, "the padding is the start")
    let x = Float(5 + (offsets[2] + offsets[3]) / 2 - 0.5)
    platform.simulateInput(down(bounds.origin.x.value + x, bounds.origin.y.value + 2))
    w.drawFrameIfNeeded()
    #expect(abs(Double(try #require(platform.textInputAreas.last ?? nil).origin.x.value)
                - (Double(bounds.origin.x.value) + 5 + offsets[2])) < 0.01, "a press just left of the middle of c lands before c")
}

/// 5 — a selection is filled from the padding's edge, over the glyphs. **Mutation:** as 4.
@Test @MainActor func theSelectionFillStartsAtTheFirstGlyph() throws {
    let (w, platform) = try window("abc")
    w.drawFrameIfNeeded()
    let (bounds, t) = try target(w)
    platform.simulateInput(down(bounds.origin.x.value + 100, bounds.origin.y.value + 2))
    platform.simulateInput(.keyDown(KeyEvent(charactersIgnoringModifiers: "a", characters: "a", modifiers: .command, timestamp: 0)))
    w.drawFrameIfNeeded()
    let fill = try #require(w.lastScene.rects.first { Double($0.bounds.size.height) == t.lineHeight && $0.bounds.size.width > 1
                                                      && $0.background.a < 0.5 && $0.background.a > 0 })
    #expect(Double(fill.bounds.origin.x) == Double(bounds.origin.x.value) + 5)
}

/// 6 — the offered height of an editor in a vertical scroller counts the wrapped lines at the width inside the padding.
/// **Mutation:** measure at the full width.
@Test @MainActor func anIdealHeightIsWrappedInsideThePadding() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let system = CoreTextTextSystem()
    let font = TextEditor(text: .constant("x")).resolvedFont(in: EnvironmentValues(), system: system)
    let words = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu"
    var width: Int?
    for candidate in 80...200 {
        let a = TextEditor.lineModel(words, width: Double(candidate), font: font, system: system).lines.count
        let b = TextEditor.lineModel(words, width: Double(candidate - 10), font: font, system: system).lines.count
        if a != b { width = candidate; break }
    }
    let size = try #require(width)
    let (w, _) = try makeFakeWindow(device: device, size: 400) {
        Box { ScrollView(.vertical) { TextEditor(text: .constant(words)) }.frame(width: Pixels(Float(size))) }
    }
    w.drawFrameIfNeeded()
    let (bounds, t) = try target(w)
    let lines = TextEditor.lineModel(words, width: Double(size - 10), font: font, system: system).lines.count
    #expect(abs(Double(bounds.size.height.value) - Double(lines) * t.lineHeight) < 0.01, "\(bounds.size.height.value) for \(lines) lines at \(size), lh \(t.lineHeight), model \(String(describing: t.lines?.lines.count))")
}

/// 7 — `contentMargins` moves nothing (probe `E1`..`E5`, `C1`: `firstRect`, the text frame and the container width are
/// those of `E0`). **Mutation:** read `contentMargins(for: .scrollContent)` into the text rect (the editor moves by 10).
@Test @MainActor func contentMarginsDoNotMoveTheText() throws {
    let device = try #require(MTLCreateSystemDefaultDevice())
    func place<R: Element>(_ make: @escaping @MainActor () -> R) throws -> [Double] {
        let (w, _) = try makeFakeWindow(device: device, size: 200, content: make)
        w.drawFrameIfNeeded()
        let (bounds, t) = try target(w)
        return [Double(bounds.origin.x.value), Double(bounds.origin.y.value), Double(bounds.size.width.value),
                Double(bounds.size.height.value), t.originX, t.originY]
    }
    func editor() -> TextEditor { TextEditor(text: .constant("Hello")) }
    let reference = try place { Box { editor() } }
    #expect(try place { Box { editor() }.contentMargins(10, for: .scrollContent) } == reference)
    #expect(try place { Box { editor() }.contentMargins(10) } == reference)
    #expect(try place { Box { editor() }.contentMargins(.horizontal, 20, for: .scrollContent) } == reference)
    #expect(try place { Box { editor() }.contentMargins(.vertical, 7, for: .scrollContent) } == reference)
}
