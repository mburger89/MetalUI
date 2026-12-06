/// Unicode tables for the find engine (`CV-CB`), from the standard library's scalar properties only, so a search
/// behaves the same on every platform.
enum CodeFolding {
    /// Whether `value` is a word scalar for `CodeFindOptions.wholeWord`: the scalars ICU's `\w` matches, which is
    /// what `NSRegularExpression`'s `\b` uses. A letter or other alphabetic scalar, a mark (a combining accent is
    /// part of its word), a decimal digit, a connector such as `_`, and the zero-width joiners. `²` and `½`
    /// (other numbers), emoji, spaces and punctuation are not.
    static func isWord(_ value: UInt32) -> Bool {
        if value < 0x80 {
            return (value >= 0x30 && value <= 0x39) || (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A) || value == 0x5F
        }
        guard let scalar = Unicode.Scalar(value) else { return false }
        let properties = scalar.properties
        if properties.isAlphabetic { return true }
        switch properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .connectorPunctuation: return true
        default: return value == 0x200C || value == 0x200D
        }
    }

    /// The full case folding of `value`, one to three scalars: `ß` gives `s`, `s`, `ς` gives `σ`, `K` (Kelvin) gives
    /// `k`. Full folding is what ICU's case-insensitive matching does. It is the lower case of the upper case of the
    /// scalar, except that `ı` (dotless i, which has no folding) stays and `ẞ` (capital sharp s, which has no upper
    /// case) folds to `ss`.
    static func fold(_ value: UInt32) -> Folded {
        if value < 0x80 { return Folded(value >= 0x41 && value <= 0x5A ? value | 0x20 : value) }
        guard let scalar = Unicode.Scalar(value), scalar.properties.changesWhenCaseMapped, value != 0x131 else { return Folded(value) }
        if value == 0x1E9E { return Folded(0x73, 0x73) }
        var out = Folded()
        for upper in scalar.properties.uppercaseMapping.unicodeScalars {
            for lower in upper.properties.lowercaseMapping.unicodeScalars { out.append(lower.value) }
        }
        return out
    }

    /// Calls `body` with each scalar of the folding of `value`.
    static func fold(_ value: UInt32, _ body: (UInt32) -> Void) {
        let folded = fold(value)
        for index in 0..<folded.count { body(folded[index]) }
    }

    /// Up to three folded scalars, in place.
    struct Folded {
        private var first: UInt32, second: UInt32 = 0, third: UInt32 = 0
        private(set) var count = 1

        fileprivate init() { first = 0; count = 0 }
        init(_ a: UInt32) { first = a }
        init(_ a: UInt32, _ b: UInt32) { first = a; second = b; count = 2 }

        fileprivate mutating func append(_ value: UInt32) {
            switch count {
            case 0: first = value
            case 1: second = value
            default: third = value
            }
            count += 1
        }

        subscript(_ index: Int) -> UInt32 { index == 0 ? first : index == 1 ? second : third }
    }
}

/// A 256-slot direct-mapped memo of `CodeFolding.fold(_:)` for one scan (`CV-CB`): a cased
/// scalar costs the standard library a case mapping that allocates its `String`, and real text repeats a few
/// hundred of them. Two arrays made with the scan, never grown, gone with it.
struct FoldMemo {
    private var keys = [UInt32](repeating: 0, count: 256)
    private var values = [CodeFolding.Folded](repeating: CodeFolding.Folded(0), count: 256)

    /// The folding of the non-ASCII scalar `value`.
    mutating func fold(_ value: UInt32) -> CodeFolding.Folded {
        let slot = Int((value ^ value >> 8 ^ value >> 16) & 0xFF)
        if keys[slot] == value { return values[slot] }
        let folded = CodeFolding.fold(value)
        keys[slot] = value
        values[slot] = folded
        return folded
    }
}

/// The Knuth-Morris-Pratt state of a folded search (`CV-CB`): the query's folded scalars, their failure links and a
/// ring of the start offsets of the last `q.count` folded scalars, so a match knows where it began and whether it
/// began on the first folded scalar of a text scalar.
struct ScalarMatcher {
    private let q: [UInt32]
    private var fail: [Int]
    private var ring: [Int]
    private var ringPosition = 0
    private var state = 0

    init(_ q: [UInt32]) {
        self.q = q
        fail = [Int](repeating: 0, count: q.count)
        ring = [Int](repeating: 0, count: q.count)
        var k = 0
        for i in 1..<max(q.count, 1) where i < q.count {
            while k > 0 && q[i] != q[k] { k = fail[k - 1] }
            if q[i] == q[k] { k += 1 }
            fail[i] = k
        }
    }

    /// Takes one folded scalar of the text scalar that starts at byte `start` (`first` and `last` mark its place in
    /// that scalar's folding) and returns the byte offset a match ending here begins at, or -1. A match that does not
    /// begin on a first or end on a last folded scalar is not one. The state stays at the full length until
    /// ``reset()`` or the next scalar, like the byte scan's, so a rejected match lets a shorter overlap continue.
    mutating func feed(_ element: UInt32, at start: Int, first: Bool, last: Bool) -> Int {
        ring[ringPosition] = start << 1 | (first ? 0 : 1)
        ringPosition += 1
        if ringPosition == q.count { ringPosition = 0 }
        while state > 0 && (state == q.count || q[state] != element) { state = fail[state - 1] }
        if q[state] == element { state += 1 }
        if state == q.count && last {
            let entry = ring[ringPosition]
            if entry & 1 == 0 { return entry >> 1 }
        }
        return -1
    }

    /// Starts the next match from nothing, after one was taken.
    mutating func reset() { state = 0 }
}
