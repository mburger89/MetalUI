// iOS stage 2, `UT-D` (record 519): the map between a field's grapheme offsets (what `TextEditState` counts in) and the UTF-16 offsets
// of the document a `TextInputClient` shows UIKit.

/// The UTF-16 offset of every grapheme boundary of a text: `graphemeCount + 1` numbers, the first 0 and the last the text's UTF-16 length.
struct TextInputOffsets {
    private let boundaries: [Int]

    init(_ text: String) {
        var boundaries = [0]
        boundaries.reserveCapacity(text.utf8.count + 1)
        var total = 0
        for character in text {
            total += character.utf16.count
            boundaries.append(total)
        }
        self.boundaries = boundaries
    }

    /// The text's length in UTF-16 units.
    var length: Int { boundaries[boundaries.count - 1] }

    /// The number of graphemes.
    var graphemeCount: Int { boundaries.count - 1 }

    /// The UTF-16 offset of grapheme boundary `grapheme` (clamped).
    func utf16(_ grapheme: Int) -> Int { boundaries[min(max(grapheme, 0), graphemeCount)] }

    /// The grapheme boundary at or before UTF-16 offset `utf16` (clamped): a unit inside a cluster rounds down.
    func grapheme(_ utf16: Int) -> Int {
        let unit = min(max(utf16, 0), length)
        var low = 0, high = boundaries.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if boundaries[mid] <= unit { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// The grapheme boundary at or after UTF-16 offset `utf16` (clamped): a unit inside a cluster rounds up.
    func graphemeCeiling(_ utf16: Int) -> Int {
        let below = grapheme(utf16)
        return boundaries[below] == min(max(utf16, 0), length) ? below : below + 1
    }

    /// The graphemes a UTF-16 range covers whole: its start rounded down, its end up.
    func graphemes(_ range: Range<Int>) -> Range<Int> {
        let lower = grapheme(range.lowerBound)
        return lower..<max(lower, graphemeCeiling(range.upperBound))
    }

    /// The UTF-16 range of a grapheme range.
    func utf16(_ range: Range<Int>) -> Range<Int> { utf16(range.lowerBound)..<utf16(range.upperBound) }
}
