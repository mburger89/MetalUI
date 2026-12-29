import MetalUICore
import MetalUILayout
import MetalUITextSystem

/// The geometry and the line-by-line drawing `TextEditor` and a vertical `TextField` share (`VT-A`): one
/// reading of the text's display lines, the caret's reveal and the clamped scroll, and one paint loop over
/// those lines, so the two draw, scroll and aim a press identically. Extracted from `TextEditor` without
/// changing its scene (record 255, the byte comparison of its scenes before and after).
enum MultilineText {
    struct Geometry {
        var display: String
        var displayLines: TextLineModel
        var textLines: TextLineModel
        var caretIndex: Int
        var selection: Range<Int>
        var composition: Range<Int>?
        var lineHeight: Double
        /// From one line's top to the next's: `lineHeight` plus a `TextEditor`'s `lineSpacing` (`TE-AZ`).
        var pitch: Double
        var contentX: Double
        var contentY: Double
        var scrollY: Double
        var maxScrollY: Double
        var revealed: Bool
    }

    /// `text` laid out in `bounds` (the text's own rect: a field's content rect inside its chrome).
    /// `focused: false` reads the scroll as 0 and reveals nothing: an unfocused vertical field draws from the
    /// top and keeps its stored scroll (`VT-D`); `maxScrollY` is the content's regardless.
    @MainActor
    static func geometry(text: String, bounds: Bounds<Pixels>, state: TextEditState, system: any TextSystem,
                         font: FontKey, focused: Bool = true, lineSpacing: Double = 0) -> Geometry {
        let state = state.clamped(to: text.count)
        let characters = Array(text)
        let width = Double(bounds.size.width.value), height = Double(bounds.size.height.value)
        let lineHeight = TextField.lineHeight(font: font, system: system)
        let textLines = TextEditor.lineModel(text, width: width, font: font, system: system)
        var display = text, displayLines = textLines
        var caretIndex = state.head, selection = state.selection
        var composition: Range<Int>?
        if !state.composition.text.isEmpty {
            let marked = Array(state.composition.text)
            let start = state.selection.lowerBound
            display = String(characters[..<start]) + String(marked) + String(characters[state.selection.upperBound...])
            displayLines = TextEditor.lineModel(display, width: width, font: font, system: system)
            composition = start..<(start + marked.count)
            caretIndex = start + min(state.composition.selection.upperBound, marked.count)
            selection = caretIndex..<caretIndex
        }
        let pitch = linePitch(lineHeight: lineHeight, spacing: lineSpacing)
        let contentHeight = linesHeight(displayLines.lines.count, lineHeight: lineHeight, pitch: pitch)
        let maxScrollY = max(0, contentHeight - height)
        var scrollY = focused ? min(max(state.scrollY, 0), maxScrollY) : 0
        let reveals = focused && state.revealsCaret
        if reveals {
            let top = Double(displayLines.lineIndex(of: caretIndex)) * pitch
            if top < scrollY { scrollY = top }
            if top + lineHeight > scrollY + height { scrollY = top + lineHeight - height }
            scrollY = min(max(scrollY, 0), maxScrollY)
        }
        return Geometry(display: display, displayLines: displayLines, textLines: textLines,
                        caretIndex: caretIndex, selection: selection, composition: composition,
                        lineHeight: lineHeight, pitch: pitch, contentX: Double(bounds.origin.x.value),
                        contentY: Double(bounds.origin.y.value), scrollY: scrollY, maxScrollY: maxScrollY,
                        revealed: reveals)
    }

    /// A highlight over the displayed text (`MD-AB`): `Character` offsets and resolved colours.
    struct Highlight {
        var lower: Int
        var upper: Int
        var foreground: Hsla?
        var background: Hsla?
    }

    /// `items`, which are offsets into the text, as offsets into the displayed text and in resolved colours. While an
    /// input method's marked text of `marked.1` characters replaces the `marked.0` selection, an offset past the
    /// selection moves with the text and one inside it falls to its start.
    static func displayHighlights(_ items: [ResolvedHighlight], composition marked: (Range<Int>, Int)?,
                                  resolve: (Color) -> Hsla) -> [Highlight] {
        func shift(_ offset: Int) -> Int {
            guard let (selection, count) = marked else { return offset }
            if offset <= selection.lowerBound { return offset }
            if offset >= selection.upperBound { return offset - selection.count + count }
            return selection.lowerBound
        }
        return items.compactMap { item in
            let lower = shift(item.lower), upper = shift(item.upper)
            guard lower < upper else { return nil }
            return Highlight(lower: lower, upper: upper, foreground: item.foreground.map(resolve),
                             background: item.background.map(resolve))
        }
    }

    /// The placeholder's colour (`VT-I`): `own` (a `prompt:` `Text`'s style) else ``Color/secondary``, SwiftUI's
    /// `placeholderTextColor`; resolved with no inherited style, so the field's own `foregroundStyle` never reaches it.
    /// `dim` is the disabled field's factor.
    static func placeholderColor(_ own: Color?, in environment: EnvironmentValues, dim: Float = 1) -> Hsla {
        var color = (own ?? Color.secondary).resolved(theme: environment.theme, scheme: environment.colorScheme,
                                                       tint: environment.tint, inherited: nil)
        color.a *= dim
        return color
    }

    /// The placeholder, the selection, the glyphs of each display line, the marked-text underline and the caret, clipped
    /// to `clip`; a line wholly outside `cull` is skipped. `wrapWidth` wraps the placeholder.
    @MainActor
    static func paintLines(_ g: Geometry, placeholder: String, font: FontKey, system: any TextSystem,
                           textColor: Hsla, placeholderColor: Hsla, wrapWidth: Double, clip: Bounds<Pixels>, cull: Bounds<Pixels>,
                           focused: Bool, highlights: [Highlight] = [], rightToLeft: [Int]? = nil, pass: inout PaintPass) {
        let characters = Array(g.display)
        let top = g.contentY - g.scrollY, bottom = Double(cull.origin.y.value + cull.size.height.value)
        func rect(_ x0: Double, _ x1: Double, y: Double, height: Double) -> Bounds<Pixels> {
            Bounds(origin: Point(x: Pixels(Float(g.contentX + x0)), y: Pixels(Float(y))),
                   size: Size(width: Pixels(Float(max(0, x1 - x0))), height: Pixels(Float(height))))
        }
        pass.clipped(to: clip, offsetBy: Point(x: Pixels(0), y: Pixels(0))) {
            if g.display.isEmpty {
                let color = placeholderColor
                pass.drawGlyphs(system.placeGlyphs(placeholder, font: font,
                                                   wrappingAt: max(wrapWidth, smallestWrapWidth),
                                                   options: TextLayoutOptions(lineSpacing: g.pitch - g.lineHeight),
                                                   origin: (x: g.contentX, y: top), scaleFactor: pass.scaleFactor),
                                color: color)
            }
            let selectionColor = pass.textSelectionColor()
            for (index, line) in g.displayLines.lines.enumerated() {
                let y = top + Double(index) * g.pitch
                guard y + g.lineHeight > Double(cull.origin.y.value), y < bottom else { continue }
                let highlighted = !highlights.isEmpty && highlightsTouch(highlights, line.range)
                    && !(rightToLeft.map { offsets in offsets.contains { line.range.contains($0) } }
                         ?? containsRightToLeft(characters[line.range]))
                if highlighted {
                    forEachHighlightPiece(highlights, in: line.range) { piece in
                        guard let fill = piece.background else { return }
                        pass.fill(rect(line.offsets[piece.lower - line.range.lowerBound],
                                       line.offsets[piece.upper - line.range.lowerBound], y: y, height: g.lineHeight),
                                  color: fill)
                    }
                }
                // The selection on this line; a selected line break shows as a
                // short tail past the line's end, as AppKit's text views do.
                let lower = max(g.selection.lowerBound, line.range.lowerBound)
                let upper = min(g.selection.upperBound, line.range.upperBound)
                if lower < upper || (line.endsInHardBreak && g.selection.contains(line.range.upperBound)) {
                    let x0 = line.offsets[max(lower, line.range.lowerBound) - line.range.lowerBound]
                    var x1 = line.offsets[min(max(upper, lower), line.range.upperBound) - line.range.lowerBound]
                    if line.endsInHardBreak && g.selection.contains(line.range.upperBound) { x1 += 4 }
                    pass.fill(rect(x0, x1, y: y, height: g.lineHeight), color: selectionColor)
                }
                let glyphs = system.placeGlyphs(String(characters[line.range]), font: font, wrappingAt: nil,
                                                origin: (x: g.contentX, y: y), scaleFactor: pass.scaleFactor)
                if highlighted && highlights.contains(where: { $0.foreground != nil && $0.upper > line.range.lowerBound
                                                              && $0.lower < line.range.upperBound }) {
                    drawHighlightedGlyphs(glyphs, highlights: highlights, line: line, contentX: g.contentX,
                                          textColor: textColor, pass: &pass)
                } else {
                    pass.drawGlyphs(glyphs, color: textColor)
                }
                if let marked = g.composition {
                    let a = max(marked.lowerBound, line.range.lowerBound), b = min(marked.upperBound, line.range.upperBound)
                    if a < b {
                        pass.fill(rect(line.offsets[a - line.range.lowerBound], line.offsets[b - line.range.lowerBound],
                                       y: y + g.lineHeight - 1, height: 1), color: textColor)
                    }
                }
            }
            if focused && g.selection.isEmpty && pass.showsTextCaret {
                let line = g.displayLines.lineIndex(of: g.caretIndex)
                let x = g.displayLines.x(of: g.caretIndex)
                pass.fill(rect(x, x + 1, y: top + Double(line) * g.pitch, height: g.lineHeight),
                          color: pass.resolve(.accentColor))
            }
        }
    }
}

extension MultilineText {
    /// The line pitch under `spacing` (`TE-AZ`): a negative spacing tightens the lines, never below one point.
    static func linePitch(lineHeight: Double, spacing: Double) -> Double {
        spacing != 0 && spacing.isFinite ? max(lineHeight + spacing, 1) : lineHeight
    }

    /// `count` lines' height: the last has no spacing under it.
    static func linesHeight(_ count: Int, lineHeight: Double, pitch: Double) -> Double {
        Double(count - 1) * pitch + lineHeight
    }

    /// Whether any highlight touches `line`.
    static func highlightsTouch(_ highlights: [Highlight], _ line: Range<Int>) -> Bool {
        for item in highlights where item.upper > line.lowerBound && item.lower < line.upperBound { return true }
        return false
    }

    /// Calls `body` with each piece of `line` the highlights split it into, in order: a run with one foreground and one
    /// background, the later highlight winning for each colour it sets (`MD-AB`). The pieces tile the line. Nothing is
    /// allocated for a handful of highlights: the cut points sit in a temporary buffer, which is the stack's up to a
    /// kilobyte. (An array of pieces cost about 30 allocations a line in a debug build, where a generic `sort` and the
    /// array's growth allocate.)
    static func forEachHighlightPiece(_ highlights: [Highlight], in line: Range<Int>, _ body: (Highlight) -> Void) {
        withUnsafeTemporaryAllocation(of: Int.self, capacity: 2 + 2 * highlights.count) { cuts in
            var count = 0
            cuts[count] = line.lowerBound; count += 1
            cuts[count] = line.upperBound; count += 1
            for item in highlights where item.upper > line.lowerBound && item.lower < line.upperBound {
                if item.lower > line.lowerBound { cuts[count] = item.lower; count += 1 }
                if item.upper < line.upperBound { cuts[count] = item.upper; count += 1 }
            }
            for i in 1..<count {   // insertion sort: the cuts are a handful
                var j = i
                while j > 0 && cuts[j - 1] > cuts[j] { cuts.swapAt(j - 1, j); j -= 1 }
            }
            for index in 1..<count where cuts[index - 1] < cuts[index] {
                var piece = Highlight(lower: cuts[index - 1], upper: cuts[index], foreground: nil, background: nil)
                for item in highlights where item.lower <= piece.lower && item.upper >= piece.upper {
                    if let foreground = item.foreground { piece.foreground = foreground }
                    if let background = item.background { piece.background = background }
                }
                body(piece)
            }
        }
    }

    /// Whether `characters` hold a right-to-left character (Hebrew, Arabic and the other right-to-left blocks, or an
    /// explicit right-to-left control). A line with one is drawn unhighlighted (`MD-AB` item 6): the text systems place its
    /// glyphs in visual order and name no source character for a glyph, and the caret offsets of such a line are not its
    /// visual positions (`TextSystem.caretOffsets`), so neither a glyph's colour nor a rectangle could be told for a
    /// logical range without guessing.
    static func containsRightToLeft(_ characters: ArraySlice<Character>) -> Bool {
        characters.contains { isRightToLeft($0) }
    }

    /// Whether `character` is, or holds, a right-to-left scalar.
    static func isRightToLeft(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            switch scalar.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF,
                 0x200F, 0x202B, 0x202E, 0x2067:
                return true
            default: continue
            }
        }
        return false
    }

    /// `glyphs` (one placement of the whole line) drawn in the pieces' colours: each glyph belongs to the piece its pen
    /// falls in, so the placement, kerning included, is the unhighlighted line's, and each run is a slice, not a copy
    /// (`MD-AB`). Glyphs are in pen order for left-to-right text.
    @MainActor
    static func drawHighlightedGlyphs(_ glyphs: [TextGlyph], highlights: [Highlight], line: TextLineModel.Line,
                                      contentX: Double, textColor: Hsla, pass: inout PaintPass) {
        let scale = Double(pass.scaleFactor)
        var index = 0
        forEachHighlightPiece(highlights, in: line.range) { piece in
            let start = index
            if piece.upper < line.range.upperBound {
                // The device pen column the piece ends at, less half a pixel for the glyph placement's rounding.
                let end = Int(((contentX + line.offsets[piece.upper - line.range.lowerBound]) * scale - 0.5).rounded(.down))
                while index < glyphs.count && glyphs[index].pixelX < end { index += 1 }
            } else {
                index = glyphs.count
            }
            if start < index { pass.drawGlyphs(glyphs[start..<index], color: piece.foreground ?? textColor) }
        }
    }
}

/// A vertical `TextField`'s height, one pure function of what SwiftUI's answer depends on (`VT-B`, probe
/// `swiftui-vertical-text-field.swift` arm S): the display lines, the line height, the chrome's vertical inset,
/// the `lineLimit` bounds and the height proposal.
enum VerticalFieldMetrics {
    /// The number of display lines the field's text takes at `width` (the field's whole width; `nil` or
    /// infinite is unwrapped): the placeholder's lines while the text is empty, and one more after a trailing
    /// line break, counted by the same `lineRanges` a `TextEditor` wraps with.
    @MainActor
    static func displayLines(text: String, placeholder: String, width: Double?, horizontalInset: Double,
                             font: FontKey, system: any TextSystem) -> Int {
        let source = text.isEmpty ? placeholder : text
        let wrap = width.flatMap { $0.isFinite ? max($0 - 2 * horizontalInset, smallestWrapWidth) : nil }
        var count = system.lineRanges(source, font: font, wrappingAt: wrap).count
        if source.last?.isNewline == true { count += 1 }
        return max(count, 1)
    }

    /// The field's height. The content is the shown lines (`displayLines` held between the lower bound, 1 without one,
    /// and the upper bound) times the line height plus both vertical insets; a nil or infinite `proposal` is answered with
    /// it, any other with the proposal clamped to the content above and, only when there is a lower bound, to that bound's
    /// height below. A bound under 1 reads as 1.
    static func height(displayLines: Int, lineHeight: Double, verticalInset: Double, limit: TextLineLimit,
                       proposal: Double?) -> Double {
        let lower = limit.min.map { max($0, 1) }, upper = limit.max.map { max($0, 1) }
        var shown = max(displayLines, lower ?? 1)
        if let upper { shown = min(shown, upper) }
        let content = Double(shown) * lineHeight + 2 * verticalInset
        guard let proposal, proposal.isFinite else { return content }
        let floor = lower.map { Double(min($0, upper ?? $0)) * lineHeight + 2 * verticalInset } ?? 0
        return max(floor, min(proposal, content))
    }
}
