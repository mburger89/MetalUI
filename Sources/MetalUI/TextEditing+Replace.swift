// iOS stage 2, `UT-D` (record 519): the one edit UIKit makes that no key stands for, replacing a range with text (a correction, a
// committed suggestion), as pure functions beside `TextEditing`'s others.

extension TextEditing {
    /// `range` (grapheme offsets, clamped) of `text` replaced by `inserted`, as one undo step: a group of its own, the caret after the
    /// inserted text, any composition ended. `multiline` keeps line breaks, otherwise they become spaces, as a paste does.
    static func replace(_ range: Range<Int>, with inserted: String, text: String, state: TextEditState,
                        multiline: Bool) -> (String, TextEditState) {
        var characters = Array(text)
        var state = synced(state.clamped(to: characters.count), with: text)
        let lower = min(max(range.lowerBound, 0), characters.count)
        let upper = min(max(range.upperBound, lower), characters.count)
        let insertedCharacters = Array(multiline ? lineBreaksNormalized(inserted) : singleLine(inserted))
        characters.replaceSubrange(lower..<upper, with: insertedCharacters)
        let newText = String(characters)
        // Count graphemes in the result, not the pieces: an insertion can merge with a neighbour.
        let caret = min(String(characters[..<(lower + insertedCharacters.count)]).count, newText.count)
        let before = state
        state.anchor = caret
        state.head = caret
        state.composition = .none
        state.goalX = nil
        state.revealsCaret = true
        return (newText, recording(.other, from: text, before, to: newText, state))
    }
}
