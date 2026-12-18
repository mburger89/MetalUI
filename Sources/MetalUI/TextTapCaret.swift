import MetalUICore

// iOS stage 2, Task 7 (`UT-E`): where a tap on an unfocused field puts the caret. UIKit's rule, measured by probe `IOS-P1`: the caret
// goes to a word's end, except when the tap is near the word's start. A focused field's caret is UIKit's own.

/// The caret a tap puts in text, by `IOS-P1`.
enum TextTapCaret {
    /// How far right of the third boundary of a word a tap still gives the word's start, in points (`IOS-P1`: 2.0, resolution 0.5).
    static let startThreshold = 2.0

    /// The boundary (a grapheme index within `range`) a tap at window x `x` puts the caret at. `caretX(i)` is the window x of
    /// boundary `i`. A word is letters and digits, an apostrophe between letters and a full stop between digits inside it. A word's
    /// region runs from the middle of the first space after the previous word to the middle of the first space after it (a tie goes
    /// to the later word); a tap in it gives the word's start when `x <= caretX(start + 2) + 2.0`, else its end; before the first
    /// word is the first word's start, past the last is the end of the range. Unmeasured: wide scripts, emoji and right-to-left.
    static func boundary(in text: [Character], range: Range<Int>, atX x: Double, caretX: (Int) -> Double) -> Int {
        let words = Self.words(in: text, range: range)
        guard !words.isEmpty else { return range.upperBound }
        for word in words {
            let end = word.upperBound
            let regionEnd = end < range.upperBound ? (caretX(end) + caretX(end + 1)) / 2 : Double.infinity
            guard x < regionEnd else { continue }
            let third = caretX(min(word.lowerBound + 2, range.upperBound))
            return x <= third + startThreshold ? word.lowerBound : word.upperBound
        }
        return range.upperBound
    }

    /// The words of `text[range]`, as grapheme ranges.
    static func words(in text: [Character], range: Range<Int>) -> [Range<Int>] {
        func isWord(_ index: Int) -> Bool { text[index].isLetter || text[index].isNumber }
        func joins(_ index: Int, start: Int) -> Bool {
            guard index > start, index + 1 < range.upperBound else { return false }
            let c = text[index]
            if c == "'" || c == "\u{2019}" { return text[index - 1].isLetter && text[index + 1].isLetter }
            if c == "." { return text[index - 1].isNumber && text[index + 1].isNumber }
            return false
        }
        var words: [Range<Int>] = []
        var i = range.lowerBound
        while i < range.upperBound {
            guard isWord(i) else { i += 1; continue }
            let start = i
            i += 1
            while i < range.upperBound, isWord(i) || joins(i, start: start) { i += 1 }
            words.append(start..<i)
        }
        return words
    }
}

extension TextInputTarget {
    /// The boundary a finger's tap at a window point puts the caret at (`TextTapCaret`): on the line under `y` for several lines. A
    /// secure field's text is masked, so it takes the nearest boundary.
    func tapBoundary(atWindowX x: Double, y: Double) -> Int {
        guard !secure else { return boundary(atWindowX: x, y: y) }
        let characters = Array(text)
        if let lines, lineHeight > 0 {
            let index = min(max(Int(((y - originY) / lineHeight).rounded(.down)), 0), lines.lines.count - 1)
            let line = lines.lines[index]
            let upper = min(line.range.upperBound, characters.count)
            guard line.range.lowerBound <= upper else { return boundary(atWindowX: x, y: y) }
            let found = TextTapCaret.boundary(in: characters, range: line.range.lowerBound..<upper, atX: x) { boundary in
                originX + line.offsets[min(max(boundary - line.range.lowerBound, 0), line.offsets.count - 1)]
            }
            return min(found, lines.visibleEnd(ofLine: index))
        }
        guard !caretOffsets.isEmpty else { return 0 }
        return TextTapCaret.boundary(in: characters, range: 0..<characters.count, atX: x) { boundary in
            originX + caretOffsets[min(max(boundary, 0), caretOffsets.count - 1)]
        }
    }
}
