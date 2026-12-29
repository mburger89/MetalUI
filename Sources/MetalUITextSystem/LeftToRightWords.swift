// The copy of a string a text system shapes under `TextLayoutOptions.leftToRightWords` (ruling TE-BA, record 536):
// both text systems read their words and their substitutions from here, so they cannot drift.

/// What `leftToRightWords` changes about one string: the copy to shape, and which of its words hold a right-to-left
/// character. The string itself is never edited.
package struct LeftToRightWords: Equatable {
    /// The copy to shape: every bidi formatting character replaced by ``inert``, one UTF-16 unit for one, so every
    /// index into it is an index into the string.
    package let string: String
    /// The UTF-16 ranges of the words that hold a right-to-left character, in order. A word is a run of units that
    /// are not whitespace.
    package let rightToLeftWords: [Range<Int>]

    /// U+206A INHIBIT SYMMETRIC SWAPPING, deprecated and drawing nothing: bidi class BN, so it takes no part in the
    /// ordering; line break class CM, a formatting character's own; general category Cf, so graphemes and Arabic
    /// joining are what they were.
    package static let inert: UInt16 = 0x206A

    /// `nil` when `string` has no right-to-left character and no bidi formatting character: it is shaped as it is,
    /// by the same code as with the option off. The scan allocates nothing.
    package init?(_ string: String) {
        guard Self.applies(to: string) else { return nil }
        var units = Array(string.utf16)
        for index in units.indices where Self.isFormatting(units[index]) { units[index] = Self.inert }
        self.string = String(decoding: units, as: UTF16.self)
        rightToLeftWords = Self.rightToLeftWords(in: units)
    }

    /// Whether the option changes anything about `string`. Allocates nothing.
    package static func applies(to string: String) -> Bool {
        string.utf16.contains { isFormatting($0) || isRightToLeft($0) }
    }

    /// The ranges of `units`' words that hold a right-to-left character, in order.
    package static func rightToLeftWords(in units: [UInt16]) -> [Range<Int>] {
        var words: [Range<Int>] = []
        var start = 0
        var holdsRightToLeft = false
        for (index, unit) in units.enumerated() {
            if isWhitespace(unit) {
                if holdsRightToLeft { words.append(start..<index) }
                start = index + 1
                holdsRightToLeft = false
            } else if isRightToLeft(unit) {
                holdsRightToLeft = true
            }
        }
        if holdsRightToLeft { words.append(start..<units.count) }
        return words
    }

    /// UAX #9's directional formatting characters: the three marks, the embeddings and overrides with their pop,
    /// and the isolates with theirs.
    static func isFormatting(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x061C, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: true
        default: false
        }
    }

    /// Whether `unit` is in a block of right-to-left letters or Arabic numbers. A surrogate pair counts by its high
    /// half: U+10800…U+10FFF and U+1E800…U+1EFFF. Too wide an answer only embeds a word that needed none.
    static func isRightToLeft(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFC, 0xD802, 0xD803, 0xD83A, 0xD83B: true
        default: false
        }
    }

    /// Unicode's `White_Space`, all of which is in the basic plane.
    static func isWhitespace(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: true
        default: false
        }
    }
}
