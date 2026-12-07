import Testing
import MetalUI
import MetalUIScene
import MetalUITesting
import MetalUITestSupport

// The current find match's border (`CV-CC`, record 482), class M: `CodeTheme.currentFindMatchBorder`. The border is a
// transparent rect with a 1 pt border over the fill's rect, so the scene's rects tell it apart by its border colour.

private let borderAlpha: Float = 0.77
private let borderColor = Color(red: 1, green: 0, blue: 0).opacity(Double(borderAlpha))
private let fillAlpha: Float = 0.31, currentAlpha: Float = 0.43, selectionAlpha: Float = 0.57
private let sample = "foo bar foo\nbaz foo qux\nfoo\nnone\n"

@MainActor private func theme(border: Color?) -> CodeTheme {
    var theme = CodeTheme()
    theme.findMatch = Color(red: 1, green: 1, blue: 0).opacity(Double(fillAlpha))
    theme.currentFindMatch = Color(red: 1, green: 0.5, blue: 0).opacity(Double(currentAlpha))
    theme.selection = Color(red: 0, green: 0, blue: 1).opacity(Double(selectionAlpha))
    theme.inactiveSelection = theme.selection
    theme.currentFindMatchBorder = border
    return theme
}

@MainActor private func setUp(_ text: String = sample, query: String = "foo", current: Int = 1, border: Color? = borderColor,
                              scale: Float = 1) throws -> (TestWindow, CodeBuffer, CodeDecorations) {
    let buffer = CodeBuffer(text)
    let decorations = CodeDecorations(buffer: buffer)
    decorations.theme = theme(border: border)
    decorations.findMatches = buffer.snapshot().ranges(of: query)
    decorations.currentMatch = current
    let window = try codeWindow(buffer: buffer, decorations: decorations, scale: scale, numbers: false)
    redraw(window)
    return (window, buffer, decorations)
}

@MainActor private func redraw(_ window: TestWindow) { window.window.setNeedsRedraw(); window.tick() }

@MainActor private func borders(_ window: TestWindow) -> [MUIRect] {
    window.scene.rects.filter { abs($0.borderColor.a - borderAlpha) < 0.001 }
}

@MainActor private func work(_ window: TestWindow, _ body: () -> Void) -> FrameWork {
    window.resetFrameWork(); body(); return totalWork(window)
}

private func same(_ a: MUIBounds, _ b: MUIBounds) -> Bool {
    a.origin.x == b.origin.x && a.origin.y == b.origin.y && a.size.width == b.size.width && a.size.height == b.size.height
}

/// 1 — the current match, and only it, gets one stroke: the fill's own rect (so the stroke's pixels are inside it), square
/// like the fill, 1 pt wide on every edge (1 and 2 device pixels at scales 1 and 2), in the border colour over no fill.
/// **Mutation:** the border drawn for every match (current test dropped) reddens the count; the width taken in device
/// pixels reddens scale 2; an outset rect reddens the equal-bounds check.
@Test(arguments: [Float(1), Float(2)]) @MainActor func theCurrentMatchAloneIsStrokedInsideItsFill(scale: Float) throws {
    let (window, _, _) = try setUp(scale: scale)
    let stroke = try #require(borders(window).first)
    #expect(borders(window).count == 1, "three matches, one current: \(borders(window).count) borders")
    let fill = try #require(window.scene.rects.first { abs($0.background.a - currentAlpha) < 0.001 })
    #expect(same(stroke.bounds, fill.bounds), "stroke \(stroke.bounds) against fill \(fill.bounds)")
    let e = stroke.borderWidths
    #expect(e.top == scale && e.right == scale && e.bottom == scale && e.left == scale, "1 pt: \(e)")
    #expect(stroke.background.a == 0, "no fill of its own")
    let c = stroke.cornerRadii, f = fill.cornerRadii
    #expect(c.topLeft == f.topLeft && c.topRight == f.topRight && c.bottomLeft == f.bottomLeft && c.bottomRight == f.bottomRight,
            "the fill's corner radius")
    let hsla = stroke.borderColor   // pure red: hue 0, saturation 1, lightness 0.5
    #expect(abs(hsla.h) < 0.001 && abs(hsla.s - 1) < 0.001 && abs(hsla.l - 0.5) < 0.001, "colour \(hsla)")
}

/// 2 — `nil` (the default) draws nothing and the scene is the bordered one without its stroke: same rects, same order.
/// **Mutation:** the stroke drawn whatever the theme says reddens the count.
@Test @MainActor func nilDrawsNothingAndLeavesTheSceneAsItWas() throws {
    let (off, _, _) = try setUp(border: nil)
    let (on, _, _) = try setUp()
    #expect(borders(off).isEmpty)
    #expect(CodeTheme().currentFindMatchBorder == nil)
    let plain = on.scene.rects.filter { abs($0.borderColor.a - borderAlpha) >= 0.001 }
    #expect(plain.count == off.scene.rects.count && zip(plain, off.scene.rects).allSatisfy { same($0.bounds, $1.bounds) && $0.background.a == $1.background.a },
            "the other rects are the unbordered scene's")
}

/// 3 — a match across lines is stroked per row, with the pieces the fill draws (CodeView does not wrap; a match across
/// a line break is its multi-row case). **Mutation:** the stroke drawn once for the whole range reddens the count.
@Test @MainActor func aMatchAcrossRowsIsStrokedPerRowPiece() throws {
    let (window, _, _) = try setUp(query: "foo\nbaz", current: 0)
    let fills = window.scene.rects.filter { abs($0.background.a - currentAlpha) < 0.001 }
    let strokes = borders(window)
    #expect(fills.count == 2 && strokes.count == 2, "fills \(fills.count), strokes \(strokes.count)")
    for fill in fills { #expect(strokes.contains { same($0.bounds, fill.bounds) }, "a stroke for \(fill.bounds)") }
}

/// 4 — a selection over the current match leaves the stroke on top: its rect comes after the selection's in the scene.
/// **Mutation:** the stroke moved before the selection fill reddens the order check.
@Test @MainActor func theStrokeSitsOnTopOfTheSelection() throws {
    let (window, buffer, decorations) = try setUp()
    let match = decorations.findMatches[1]
    buffer.selections = [CodeSelection(anchor: match.lowerBound, head: match.upperBound)]
    redraw(window)
    let rects = window.scene.rects
    let selection = try #require(rects.firstIndex { abs($0.background.a - selectionAlpha) < 0.001 })
    let stroke = try #require(rects.firstIndex { abs($0.borderColor.a - borderAlpha) < 0.001 })
    let fill = try #require(rects.firstIndex { abs($0.background.a - currentAlpha) < 0.001 })
    #expect(stroke > selection && stroke > fill, "stroke \(stroke), selection \(selection), fill \(fill)")
}

/// 5 — moving the current match moves the stroke, an idle frame stays idle, and a theme change redraws. **Mutation:** the
/// stroke taken from the wrong match (the whole-range mutation of record 482) reddens the follow check.
@Test @MainActor func theStrokeFollowsTheCurrentMatchAndAnIdleFrameStaysIdle() throws {
    let (window, _, decorations) = try setUp()
    let before = try #require(borders(window).first).bounds
    #expect(work(window) { redraw(window) }.elementRequests == 0)
    decorations.currentMatch = 3
    redraw(window)
    let after = try #require(borders(window).first).bounds
    #expect(borders(window).count == 1 && !same(before, after))
    let fill = try #require(window.scene.rects.first { abs($0.background.a - currentAlpha) < 0.001 })
    #expect(same(after, fill.bounds))
    decorations.theme = theme(border: nil)
    redraw(window)
    #expect(borders(window).isEmpty, "removing the border redraws")
    decorations.theme = theme(border: borderColor)
    redraw(window)
    #expect(borders(window).count == 1)
    #expect(theme(border: nil) != theme(border: borderColor), "the field is part of the theme's equality")
    decorations.currentMatch = nil
    redraw(window)
    #expect(borders(window).isEmpty, "no current match, no stroke")
}

#if canImport(Darwin)
/// 6 — cost. Master's numbers on this fixture (measured before the change): idle frame 0 element requests, 283
/// allocations; a frame moving the current match 0 and 289; 6 rects. A theme with no border costs exactly those; with a
/// border the frames cost the same requests and one more rect, the allocations pinned at the measured 288 and 295 (the stroke is one more rect).
/// **Mutation:** resolving the border colour or looking the match up when the border is `nil` raises the nil counts.
@Test @MainActor func aThemeWithNoBorderCostsWhatItDidAndABorderOneStrokePerRow() throws {
    func measure(border: Color?) throws -> (idle: (Int, Int), move: (Int, Int), rects: Int) {
        let (window, _, decorations) = try setUp(border: border)
        redraw(window)
        let idleAlloc = try #require(countAllocations { redraw(window) })
        let idle = work(window) { redraw(window) }.elementRequests
        var next = 2
        let moveAlloc = try #require(countAllocations { decorations.currentMatch = next; redraw(window) })
        next = 3
        let move = work(window) { decorations.currentMatch = next; redraw(window) }.elementRequests
        return ((idle, idleAlloc), (move, moveAlloc), window.scene.rects.count)
    }
    let off = try measure(border: nil)
    #expect(off.idle.0 == 0 && off.move.0 == 0 && off.rects == 6)
    #expect(off.idle.1 <= 283 && off.move.1 <= 289, "nil: idle \(off.idle.1), move \(off.move.1)")
    let on = try measure(border: borderColor)
    #expect(on.idle.0 == 0 && on.move.0 == 0 && on.rects == 7)
    #expect(on.idle.1 <= 288 && on.move.1 <= 295, "border: idle \(on.idle.1), move \(on.move.1)")
}
#endif
