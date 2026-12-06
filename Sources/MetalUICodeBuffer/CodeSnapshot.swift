/// An immutable view of a buffer's text at one version. Taking one is O(1); later edits to the buffer
/// never change it (the tree is copy-on-write), and it is `Sendable`, so a parser can read it on another
/// thread while the user keeps typing.
///
/// Offsets are UTF-8 bytes unless a name says otherwise. Every conversion is O(log n) plus one chunk.
public struct CodeSnapshot: Sendable {
    let rope: Rope
    /// The buffer's version when this snapshot was taken.
    public let version: UInt64

    init(rope: Rope, version: UInt64) {
        self.rope = rope
        self.version = version
    }

    /// The number of bytes.
    public var utf8Count: Int { rope.summary.utf8 }
    /// The number of Unicode scalars.
    public var scalarCount: Int { rope.summary.scalars }
    /// The number of UTF-16 code units.
    public var utf16Count: Int { rope.summary.utf16 }
    /// The number of lines: one more than the number of `\n`, so an empty text has one.
    public var lineCount: Int { rope.summary.newlines + 1 }
    /// The scalar count of the longest line, not counting its `\n`.
    public var longestLineScalars: Int { rope.summary.longestLine }

    /// The whole text.
    public var text: String { text(in: 0..<utf8Count) }

    /// The text in `range`, clamped to the text. Both ends must be on scalar boundaries.
    public func text(in range: Range<Int>) -> String {
        let lo = max(0, min(range.lowerBound, utf8Count))
        let hi = max(lo, min(range.upperBound, utf8Count))
        var bytes = [UInt8]()
        bytes.reserveCapacity(hi - lo)
        rope.forEachSlice(lo, hi) { bytes.append(contentsOf: $0); return true }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The bytes of `range`, clamped to the text.
    public func utf8(in range: Range<Int>) -> [UInt8] {
        let lo = max(0, min(range.lowerBound, utf8Count))
        let hi = max(lo, min(range.upperBound, utf8Count))
        var bytes = [UInt8]()
        bytes.reserveCapacity(hi - lo)
        rope.forEachSlice(lo, hi) { bytes.append(contentsOf: $0); return true }
        return bytes
    }

    /// The bytes of line `row` without its terminator: the `\n`, and the `\r` before it when the line ends
    /// in CRLF. Empty when `row` is out of range.
    public func lineRange(_ row: Int) -> Range<Int> {
        guard row >= 0, row < lineCount else { return utf8Count..<utf8Count }
        return lineRanges(rows: row..<(row + 1))[0]
    }

    /// ``lineRange(_:)`` of every row in `rows` (clamped to the text's rows), in order: one seek to the first
    /// row and a forward scan, so a window of N rows costs O(depth + N) rope nodes, not N seeks (`CV-AH`).
    package func lineRanges(rows: Range<Int>) -> [Range<Int>] {
        let lo = max(0, rows.lowerBound), hi = min(lineCount, rows.upperBound)
        guard lo < hi else { return [] }
        let wanted = hi - lo
        var result = [Range<Int>]()
        result.reserveCapacity(wanted)
        var position = rope.lineStart(row: lo)
        var rowStart = position
        var previousWasCR = false
        rope.forEachSlice(position, utf8Count) { bytes in
            for byte in bytes {
                if byte == 0x0A {
                    result.append(rowStart..<(previousWasCR ? position - 1 : position))
                    if result.count == wanted { return false }
                    rowStart = position + 1
                    previousWasCR = false
                } else {
                    previousWasCR = byte == 0x0D
                }
                position += 1
            }
            return true
        }
        if result.count < wanted { result.append(rowStart..<utf8Count) }   // the last row has no terminator
        return result
    }

    /// The text of line `row` without its terminator; empty when `row` is out of range.
    public func line(_ row: Int) -> String { text(in: lineRange(row)) }

    /// The byte offset of `point`. A row past the last is clamped to it, a column past the end of its row
    /// to the row's end (before the `\n`).
    public func offset(of point: CodePoint) -> Int {
        let row = max(0, min(point.row, lineCount - 1))
        let start = rope.lineStart(row: row)
        var end = utf8Count
        if row + 1 < lineCount {   // up to the row's `\n`, one forward scan from its start
            var position = start
            rope.forEachSlice(start, utf8Count) { bytes in
                for byte in bytes {
                    if byte == 0x0A { end = position; return false }
                    position += 1
                }
                return true
            }
        }
        return start + max(0, min(point.column, end - start))
    }

    /// The row and byte column of `offset`, clamped to the text.
    public func point(at offset: Int) -> CodePoint {
        let s = rope.prefix(utf8: max(0, min(offset, utf8Count)))
        return CodePoint(row: s.newlines, column: s.lastLineBytes)
    }

    /// The number of scalars before byte `offset`.
    public func scalarOffset(ofUTF8 offset: Int) -> Int { rope.prefix(utf8: max(0, min(offset, utf8Count))).scalars }
    /// The byte offset of scalar `scalar`.
    public func utf8Offset(ofScalar scalar: Int) -> Int { rope.utf8Offset(ofScalar: min(scalar, scalarCount)) }
    /// The number of UTF-16 code units before byte `offset`.
    public func utf16Offset(ofUTF8 offset: Int) -> Int { rope.prefix(utf8: max(0, min(offset, utf8Count))).utf16 }
    /// The byte offset of UTF-16 unit `unit`; a unit inside a surrogate pair rounds down to the scalar.
    public func utf8Offset(ofUTF16 unit: Int) -> Int { rope.utf8Offset(ofUTF16: min(unit, utf16Count)) }

    /// The byte at `offset`, which must be below `utf8Count`.
    public func byte(at offset: Int) -> UInt8 { rope.byte(at: offset) }

    /// Whether `offset` is between scalars (not inside a multi-byte one).
    public func isScalarBoundary(_ offset: Int) -> Bool {
        offset == 0 || offset == utf8Count || (offset > 0 && offset < utf8Count && !isContinuation(rope.byte(at: offset)))
    }

    /// The ranges `query` matches, left to right and not overlapping, at most `limit` of them (`CV-H`).
    /// O(n) per call: run it when the query changes, never per frame. Matching is bytewise, so a match
    /// always starts and ends on a scalar boundary.
    public func ranges(of query: String, options: CodeFindOptions = [], limit: Int? = nil) -> [Range<Int>] {
        if (limit ?? 1) <= 0 { return [] }
        var results: [Range<Int>] = []
        scan(query, options: options, in: 0..<utf8Count) { match in
            results.append(match)
            if let limit, results.count >= limit { return true }
            return false
        }
        return results
    }

    /// The first match of `query` that starts at or after `offset`, wrapping to the text's start, for which
    /// `accept` is true (`CV-BJ`); `nil` when there is none. One forward scan of the text after `offset`, then of
    /// the text before it (a match may straddle `offset` only on the wrapped pass), so O(n) and never per frame.
    package func firstRange(of query: String, options: CodeFindOptions = [], from offset: Int,
                            accept: (Range<Int>) -> Bool = { _ in true }) -> Range<Int>? {
        let from = max(0, min(offset, utf8Count))
        // A folded match can be longer than the query in bytes (`ss` matches `ẞ`), at most 12 per query scalar.
        let longest = options.contains(.caseInsensitive) ? 12 * query.unicodeScalars.count : query.utf8.count
        let wrapEnd = min(utf8Count, from + longest - 1)
        var found: Range<Int>?
        for window in [from..<utf8Count, 0..<wrapEnd] where found == nil && window.lowerBound < window.upperBound {
            scan(query, options: options, in: window) { match in
                if accept(match) { found = match; return true }
                return false
            }
        }
        return found
    }

    /// Whether the text is all ASCII, which the rope's summary answers without a scan.
    private var isASCII: Bool { scalarCount == utf8Count }

    /// Calls `visit` with each match inside `window`, left to right and not overlapping, until it returns true.
    /// A whole-word check reads the scalars just outside the window. Exact matching, and any matching over
    /// all-ASCII text, compares bytes (UTF-8 is self-synchronising, and ASCII folds to ASCII); only a folded search
    /// of text with a non-ASCII scalar decodes scalars (`CV-CB`).
    private func scan(_ query: String, options: CodeFindOptions, in window: Range<Int>, visit: (Range<Int>) -> Bool) {
        let fold = options.contains(.caseInsensitive)
        @inline(__always) func f(_ b: UInt8) -> UInt8 { fold && b >= 0x41 && b <= 0x5A ? b | 0x20 : b }
        var asciiQuery = true
        for byte in query.utf8 where byte >= 0x80 { asciiQuery = false }
        let q: [UInt8]
        if !fold || (isASCII && asciiQuery) {
            q = query.utf8.map(f)
        } else {
            var elements: [UInt32] = []
            for scalar in query.unicodeScalars { CodeFolding.fold(scalar.value) { elements.append($0) } }
            guard isASCII else { return scanScalars(elements, options: options, in: window, visit: visit) }
            // ASCII text folds to ASCII only, so a query that folds to anything else matches nothing.
            guard elements.allSatisfy({ $0 < 0x80 }) else { return }
            q = elements.map { UInt8($0) }
        }
        if q.isEmpty { return }
        var fail = [Int](repeating: 0, count: q.count)
        var k = 0
        for i in 1..<max(q.count, 1) where i < q.count {
            while k > 0 && q[i] != q[k] { k = fail[k - 1] }
            if q[i] == q[k] { k += 1 }
            fail[i] = k
        }
        let whole = options.contains(.wholeWord)
        var state = 0
        var pos = window.lowerBound
        rope.forEachSlice(window.lowerBound, window.upperBound) { buffer in
            for raw in buffer {
                let c = f(raw)
                while state > 0 && (state == q.count || q[state] != c) { state = fail[state - 1] }
                if q[state] == c { state += 1 }
                pos += 1
                if state == q.count {
                    let start = pos - q.count
                    if !whole || isWordBoundary(start, pos) {
                        state = 0
                        if visit(start..<pos) { return false }
                    }
                }
            }
            return true
        }
    }

    /// The scalar-folding scan (`CV-CB`): `q` is the query's full case folded scalars (`ß` is `ss`, `ﬁ` is `fi`,
    /// `ς` is `σ`), compared with the text's as one stream; a match must start on the first and end on the last
    /// folded scalar of a text scalar. One decoder step per byte, nothing allocated per byte.
    private func scanScalars(_ q: [UInt32], options: CodeFindOptions, in window: Range<Int>, visit: (Range<Int>) -> Bool) {
        if q.isEmpty { return }
        let whole = options.contains(.wholeWord)
        var matcher = ScalarMatcher(q)
        var memo = FoldMemo()
        var value: UInt32 = 0, need = 0, scalarStart = 0, pos = window.lowerBound
        rope.forEachSlice(window.lowerBound, window.upperBound) { buffer in
            for raw in buffer {
                pos += 1
                var start = -1
                if need == 0 && raw < 0x80 {
                    start = matcher.feed(UInt32(raw >= 0x41 && raw <= 0x5A ? raw | 0x20 : raw), at: pos - 1, first: true, last: true)
                } else {
                    if need == 0 {
                        guard raw >= 0xC0 else { continue }  // a continuation of a scalar that began before the window
                        need = raw >= 0xF0 ? 3 : raw >= 0xE0 ? 2 : 1
                        value = UInt32(raw) & (raw >= 0xF0 ? 0x07 : raw >= 0xE0 ? 0x0F : 0x1F)
                        scalarStart = pos - 1
                        continue
                    }
                    value = value << 6 | UInt32(raw & 0x3F)
                    need -= 1
                    if need > 0 { continue }
                    let folded = memo.fold(value)
                    start = matcher.feed(folded[0], at: scalarStart, first: true, last: folded.count == 1)
                    if folded.count > 1 {
                        start = max(start, matcher.feed(folded[1], at: scalarStart, first: false, last: folded.count == 2))
                    }
                    if folded.count > 2 {
                        start = max(start, matcher.feed(folded[2], at: scalarStart, first: false, last: true))
                    }
                }
                if start >= 0 && (!whole || isWordBoundary(start, pos)) {
                    matcher.reset()
                    if visit(start..<pos) { return false }
                }
            }
            return true
        }
    }

    /// Whether the scalars just outside `start..<end` are not word scalars (`CV-CB`); an ASCII neighbour is one byte
    /// read.
    private func isWordBoundary(_ start: Int, _ end: Int) -> Bool {
        if start > 0 {
            let b = rope.byte(at: start - 1)
            if CodeFolding.isWord(b < 0x80 ? UInt32(b) : scalar(endingAt: start)) { return false }
        }
        if end < utf8Count {
            let b = rope.byte(at: end)
            if CodeFolding.isWord(b < 0x80 ? UInt32(b) : scalar(at: end)) { return false }
        }
        return true
    }

    /// The scalar starting at byte `offset`, which must be below `utf8Count`.
    private func scalar(at offset: Int) -> UInt32 {
        let lead = rope.byte(at: offset)
        if lead < 0x80 { return UInt32(lead) }
        let extra = lead >= 0xF0 ? 3 : lead >= 0xE0 ? 2 : lead >= 0xC0 ? 1 : 0
        var value = UInt32(lead) & (lead >= 0xF0 ? 0x07 : lead >= 0xE0 ? 0x0F : 0x1F)
        var i = 0
        while i < extra, offset + 1 + i < utf8Count {
            value = value << 6 | UInt32(rope.byte(at: offset + 1 + i) & 0x3F)
            i += 1
        }
        return value
    }

    /// The scalar ending at byte `offset`, which must be above 0.
    private func scalar(endingAt offset: Int) -> UInt32 {
        var lo = offset - 1
        while lo > 0, offset - lo < 4, isContinuation(rope.byte(at: lo)) { lo -= 1 }
        return scalar(at: lo)
    }

    /// The bytes of the word touching `offset` (a run of word scalars ending at or starting at it), or `nil`. A word
    /// scalar is the find engine's (`CodeFindOptions.wholeWord`, `CV-CB`), so the word ⌘D selects is a word its
    /// whole-word search recognises.
    package func wordRange(at offset: Int) -> Range<Int>? {
        let o = max(0, min(offset, utf8Count))
        var lo = o, hi = o
        while lo > 0 {
            var start = lo - 1
            while start > 0, lo - start < 4, isContinuation(rope.byte(at: start)) { start -= 1 }
            guard CodeFolding.isWord(scalar(at: start)) else { break }
            lo = start
        }
        while hi < utf8Count, CodeFolding.isWord(scalar(at: hi)) {
            hi += 1
            while hi < utf8Count, isContinuation(rope.byte(at: hi)) { hi += 1 }
        }
        return lo < hi ? lo..<hi : nil
    }
}
