// The richer token kinds (ruling BM-X): function, decorator, parameter, operator, self, constant, escape and string
// interpolation. A second scanner, used only when a palette names one of those styles, so a highlighter that names none
// runs `CodeScanner`'s loops as before. Same rules as there: one pass, bounded look-aheads, every scan moves forward,
// and a scan can be resumed at a line start. Unlike there, brackets are followed (32 deep) and a value inside a string
// is lexed as code. Adapted for the resume from the Bismuth phone app's lexer (same author), so both colour alike.

/// What the richer scan is asked for. Each is off when the palette has no style that would show it, and the text is
/// then cut as the plain scan cuts it.
package struct CodeRichOptions: Hashable, Sendable {
    /// Bracket and separator tokens too.
    package var punctuation: Bool
    /// A value inside a string (`{x}`, `\(x)`, `${x}`, a shell `$x`) is cut out and lexed as code.
    package var values: Bool
    /// An escape in a string is cut out.
    package var escapes: Bool
    /// A keyword or literal word after a single `.` that is not called is a member, and drawn plain.
    package var plainMembers: Bool

    package init(punctuation: Bool = false, values: Bool = false, escapes: Bool = false, plainMembers: Bool = false) {
        self.punctuation = punctuation
        self.values = values
        self.escapes = escapes
        self.plainMembers = plainMembers
    }
}

/// How the inside of a string that holds values is read.
struct CodeStringForm: Hashable, Sendable {
    enum Marks: UInt8, Sendable { case none, brace, backslash, dollar }

    var quote: UInt8
    /// Three quotes open and close it.
    var triple = false
    var escapes = true
    var marks = Marks.none
    var multiline = false
    /// Past the `:` of a Python value, up to its `}`.
    var format = false
    /// The `#`s of a Swift string.
    var hashes: Int32 = 0
}

/// What is open at a place in the code.
enum CodeLevel: Hashable, Sendable {
    case bracket(closer: UInt8)
    /// The list of a declaration; `naming` until a `:` or `=` of the current entry.
    case parameters(naming: Bool, angles: Int32)
    /// A value in a string, which goes on after it.
    case value(CodeStringForm)
}

/// Where the richer scan stands at a line start (`BM-X`), beside the plain scan's ``CodeLexState``.
package struct CodeRichState: Hashable, Sendable {
    /// A block comment, a string not cut into values, a fence, a joined shell line: the plain scan's own state.
    var plain = CodeLexState.normal
    /// Whether the string in `plain` takes escapes (a Python `r` string does not).
    var plainEscapes = false
    /// A string cut into values that runs on past the line.
    var string: CodeStringForm?
    var levels: [CodeLevel] = []
    /// Brackets open past the deepest level.
    var unseen: Int32 = 0
    /// The next name is a function being declared.
    var declaring = false
    /// The next `(` opens a declaration's list.
    var listNext = false
    /// The last byte that was not space or comment.
    var last: UInt8 = 0

    /// The state at the start of a text.
    package static let normal = CodeRichState()
}

/// The richer state at a line start the caller asked about.
package struct CodeRichCheckpoint: Hashable, Sendable {
    package var offset: Int
    package var state: CodeRichState
}

/// What a resumable richer lex answers; as ``CodeLexResult``.
package struct CodeRichResult: Sendable {
    package var tokens: [CodeToken]
    package var checkpoints: [CodeRichCheckpoint]
    package var settledThrough: Int
}

extension CodeLexer {
    /// ``lex(_:language:punctuation:from:state:checkpointsAt:)`` with the richer kinds. A token's ``CodeToken/base`` is
    /// what the plain scan calls those bytes.
    package static func lexRich(_ code: String, language: CodeLanguage, options: CodeRichOptions, from start: Int = 0,
                                state: CodeRichState = .normal, checkpointsAt splits: [Int] = []) -> CodeRichResult {
        var code = code
        return code.withUTF8 { buffer in
            let base = CodeScanner(buffer, punctuation: options.punctuation, start: start, splits: splits)
            var scanner = CodeRichScanner(base, options: options, state: state)
            switch language {
            case .swift, .python, .javascript: scanner.scanCode(language, from: start)
            case .json: scanner.scanJSON(from: start)
            case .shell: scanner.scanShell(from: start)
            case .markdown: scanner.scanMarkdown(from: start)
            }
            return CodeRichResult(tokens: scanner.base.out, checkpoints: scanner.checkpoints,
                                  settledThrough: scanner.base.settled)
        }
    }
}

private struct CodeRichScanner {
    /// Deeper than this brackets are only counted, and a mark in a string stays text.
    static let deepest = 32

    var base: CodeScanner
    let options: CodeRichOptions
    /// The running state; recorded as it is at a checkpoint.
    var state: CodeRichState
    var checkpoints: [CodeRichCheckpoint] = []
    /// The values open in strings that end at their line.
    var lineValues = 0

    init(_ base: CodeScanner, options: CodeRichOptions, state: CodeRichState) {
        self.base = base
        self.options = options
        self.state = state
        var i = 0
        while i < state.levels.count {
            if case .value(let form) = state.levels[i], !form.multiline { lineValues += 1 }
            i += 1
        }
    }

    // MARK: Bytes and tokens

    var p: UnsafeBufferPointer<UInt8> { base.p }
    var n: Int { base.n }
    var limit: Int { base.limit }
    @inline(__always) func at(_ i: Int) -> UInt8 { base.at(i) }

    mutating func emit(_ kind: CodeTokenKind, _ from: Int, _ to: Int, base fallback: CodeTokenKind? = nil) {
        let end = min(to, n)
        if end > from { base.out.append(CodeToken(kind, from..<end, base: fallback)) }
    }

    mutating func punctuation(_ from: Int, _ to: Int) {
        if options.punctuation { emit(.punctuation, from, to) }
    }

    mutating func noteSplit(_ i: Int) {
        guard base.splitIndex < base.splits.count, i >= base.splits[base.splitIndex] else { return }
        while base.splitIndex < base.splits.count, base.splits[base.splitIndex] <= i {
            if base.splits[base.splitIndex] == i { checkpoints.append(CodeRichCheckpoint(offset: i, state: state)) }
            base.splitIndex += 1
        }
        base.limit = base.splitIndex < base.splits.count ? base.splits[base.splitIndex] : n
    }

    /// `__name__`.
    func isDunder(_ i: Int, _ j: Int) -> Bool {
        j - i > 4 && p[i] == 95 && p[i + 1] == 95 && p[j - 1] == 95 && p[j - 2] == 95
    }

    /// Two letters or more, all capitals, with digits and `_` between.
    func looksConstant(_ i: Int, _ j: Int) -> Bool {
        var letters = 0, k = i
        while k < j {
            if CodeScanner.isUpper(p[k]) { letters += 1 } else if !CodeScanner.isDigit(p[k]), p[k] != 95 { return false }
            k += 1
        }
        return letters >= 2
    }

    /// The bytes that make an operator; the other bytes the plain scan takes for punctuation are brackets and separators.
    static func isOperator(_ c: UInt8) -> Bool {
        switch c {
        case 33, 37, 38, 42, 43, 45, 47, 60, 61, 62, 63, 94, 124, 126: return true   // ! % & * + - / < = > ? ^ | ~
        default: return false
        }
    }

    // MARK: Escapes

    /// The end of the escape whose letter is at `i`, past the backslash.
    func escapeEnd(_ i: Int) -> Int {
        guard i < n else { return n }
        var j = i + 1
        switch p[i] {
        case 120: j = hexEnd(j, most: 2)   // \x41
        case 85: j = hexEnd(j, most: 8)    // \U0001F600
        case 117:                          // \u00e9, \u{e9}
            if at(j) == 123 {
                j = hexEnd(j + 1, most: 8)
                if at(j) == 125 { j += 1 }
            } else {
                j = hexEnd(j, most: 4)
            }
        default:
            while j < n, p[j] & 0xC0 == 0x80 { j += 1 }   // the rest of the scalar
        }
        return j
    }

    func hexEnd(_ i: Int, most: Int) -> Int {
        var j = i
        while j < n, j - i < most, CodeScanner.isHex(p[j]) { j += 1 }
        return j
    }

    /// `kind` from `from` to `to`, its escapes apart when asked for and the string takes them.
    mutating func emitString(_ kind: CodeTokenKind, _ from: Int, _ to: Int, hashes: Int = 0, escapes: Bool = true,
                             swift: Bool = false) {
        guard options.escapes, escapes else { emit(kind, from, to); return }
        let end = min(to, n)
        var part = from, j = from
        while j < end {
            guard p[j] == 92 else { j += 1; continue }
            var k = j + 1, h = 0
            while h < hashes, at(k) == 35 { h += 1; k += 1 }
            // Not an escape: too few `#`s, a line that goes on, Swift's `\(`.
            if h < hashes { j += 1; continue }
            if k >= end || at(k) == 10 || at(k) == 13 || (swift && at(k) == 40) { j = k + 1; continue }
            let after = min(escapeEnd(k), end)
            emit(kind, part, j)
            emit(.escape, j, after, base: kind)
            j = after
            part = after
        }
        emit(kind, part, end)
    }

    // MARK: Strings that are not cut into values

    /// The string token from `from` to the extent `r` the plain scan found, remembered when it runs on.
    mutating func plainString(_ from: Int, _ r: (end: Int, unfinished: CodeLexState?), hashes: Int = 0,
                              escapes: Bool = true, swift: Bool = false) -> Int {
        emitString(.string, from, r.end, hashes: hashes, escapes: escapes, swift: swift)
        state.plain = r.unfinished ?? .normal
        state.plainEscapes = r.unfinished != nil && escapes
        return r.end
    }

    /// Goes on with the comment or string `state.plain` was recorded inside, from the line start `i`.
    mutating func resumePlain(_ i: Int, nestedComments: Bool) -> Int {
        let open = state.plain
        let escapes = state.plainEscapes
        let byte = UInt8(truncatingIfNeeded: open.a)
        switch open.kind {
        case .blockComment:
            let r = base.blockCommentEnd(i, depth: Int(open.a), nested: nestedComments)
            emit(.comment, i, r.end)
            state.plain = r.unfinished ?? .normal
            return r.end
        case .swiftString:
            return plainString(i, base.swiftStringBody(i, hashes: Int(open.a), multiline: true, interpolation: Int(open.b)),
                               hashes: Int(open.a), swift: true)
        case .pythonTriple:
            return plainString(i, base.tripleEnd(i, quote: byte), escapes: escapes)
        case .quoted:
            return plainString(i, base.quotedEnd(i, quote: byte, multiline: open.b == 1, continuation: true), escapes: escapes)
        case .template:
            return plainString(i, base.templateEnd(i, depth: Int(open.a)))
        case .shellSingle:
            return plainString(i, base.shellSingleEnd(i), escapes: false)
        case .normal, .shellContinued, .markdownFence:
            state.plain = .normal
            return i
        }
    }

    // MARK: Strings that are cut into values

    var canOpenValue: Bool { state.levels.count < Self.deepest && state.unseen == 0 }

    /// The mark at `mark..<end` opens a value inside the string `form`, whose text before it starts at `part`.
    mutating func openValue(_ part: Int, _ mark: Int, _ end: Int, _ form: CodeStringForm) -> Int {
        emit(.string, part, mark)
        emit(.interpolation, mark, end, base: .string)
        state.levels.append(.value(form))
        if !form.multiline { lineValues += 1 }
        return end
    }

    /// Emits the string that goes on from `start`, its body read from `from`, up to its end, to a value inside it (which
    /// is opened) or to the next checkpoint (where the form is remembered). Returns where to read on.
    mutating func scanString(_ start: Int, body from: Int, _ formIn: CodeStringForm) -> Int {
        state.string = nil
        var form = formIn
        var part = start, j = from
        while j < limit {
            let c = p[j]
            if c == 92 {
                var k = j + 1, h = 0
                while h < Int(form.hashes), at(k) == 35 { h += 1; k += 1 }
                if h < Int(form.hashes) { j += 1; continue }
                if !form.escapes {
                    j += 2
                } else if form.marks == .backslash, at(k) == 40, canOpenValue {
                    return openValue(part, j, k + 1, form)
                } else if at(k) == 10 || at(k) == 13 {   // a line that goes on
                    if form.marks == .backslash, !form.multiline { emit(.string, part, k); return k }
                    j = k + (at(k) == 13 && at(k + 1) == 10 ? 2 : 1)
                } else if options.escapes {
                    let end = escapeEnd(k)
                    emit(.string, part, j)
                    emit(.escape, j, end, base: .string)
                    j = end
                    part = end
                } else {
                    j = escapeEnd(k)
                }
            } else if c == form.quote, !form.triple || (at(j + 1) == c && at(j + 2) == c) {
                var k = j + (form.triple ? 3 : 1), h = 0
                while h < Int(form.hashes), at(k) == 35 { h += 1; k += 1 }
                if h < Int(form.hashes) { j += 1; continue }
                emit(.string, part, k)
                return k
            } else if c == 10, !form.multiline {
                emit(.string, part, j)
                return j
            } else if form.marks == .dollar, c == 36, at(j + 1) == 123, canOpenValue {
                return openValue(part, j, j + 2, form)
            } else if form.marks == .brace, c == 123 {
                if at(j + 1) == 123, !form.format {
                    j += 2
                } else if canOpenValue {
                    return openValue(part, j, j + 1, form)
                } else {
                    j += 1
                }
            } else if form.marks == .brace, c == 125 {
                if form.format {   // the end of the value whose format this was
                    emit(.string, part, j)
                    emit(.interpolation, j, j + 1, base: .string)
                    form.format = false
                    j += 1
                    part = j
                } else {
                    j += at(j + 1) == 125 ? 2 : 1
                }
            } else {
                j += 1
            }
        }
        emit(.string, part, j)
        state.string = form
        return min(j, n)
    }

    // MARK: Swift, Python, JavaScript and TypeScript

    /// The Python string whose quote is at `q`, its prefix from `start`.
    mutating func pythonString(_ start: Int, quoteAt q: Int) -> Int {
        var form = CodeStringForm(quote: p[q])
        var k = start
        while k < q {
            if p[k] | 0x20 == 114 { form.escapes = false }   // r
            if p[k] | 0x20 == 102 { form.marks = .brace }    // f
            k += 1
        }
        if !options.values || form.marks == .none {
            return plainString(start, base.pythonStringEnd(quoteAt: q), escapes: form.escapes)
        }
        form.triple = at(q + 1) == form.quote && at(q + 2) == form.quote
        form.multiline = form.triple
        return scanString(start, body: q + (form.triple ? 3 : 1), form)
    }

    /// Opens a bracket, or only counts it past the deepest level.
    mutating func openLevel(_ level: CodeLevel) {
        if state.levels.count < Self.deepest, state.unseen == 0 { state.levels.append(level) } else { state.unseen += 1 }
    }

    /// A line end closes the values of strings that cannot cross it.
    mutating func endLine() {
        if lineValues > 0 { state.unseen = 0 }
        while lineValues > 0, let level = state.levels.popLast() {
            if case .value(let form) = level, !form.multiline { lineValues -= 1 }
        }
    }

    /// `)`, `]` or `}` at `i`: closes a bracket, or a value and reads on in its string. Returns where to read on.
    mutating func close(_ i: Int) -> Int {
        if state.unseen > 0 {
            state.unseen -= 1
        } else {
            switch state.levels.last {
            case .bracket(let closer)? where closer == p[i]:
                state.levels.removeLast()
            case .parameters? where p[i] == 41:
                state.levels.removeLast()
            case .value(let form)? where p[i] == (form.marks == .backslash ? 41 : 125):
                state.levels.removeLast()
                if !form.multiline { lineValues -= 1 }
                emit(.interpolation, i, i + 1, base: .string)
                return scanString(i + 1, body: i + 1, form)
            default:
                break
            }
        }
        punctuation(i, i + 1)
        return i + 1
    }

    /// An operator in a declaration's list: a default value ends the names, and `<` after a name opens a generic.
    mutating func noteOperator(_ i: Int, _ j: Int) {
        guard state.unseen == 0, case .parameters(var naming, var angles)? = state.levels.last else { return }
        var k = i
        while k < j {
            if p[k] == 61, angles == 0 { naming = false }
            if p[k] == 60, k > 0, CodeScanner.isIdent(p[k - 1]) { angles += 1 }
            if p[k] == 62, angles > 0, p[k - 1] != 45, p[k - 1] != 61 { angles -= 1 }
            k += 1
        }
        state.levels[state.levels.count - 1] = .parameters(naming: naming, angles: angles)
    }

    /// `,` or `:` at `i`. Returns where to read on.
    mutating func separator(_ i: Int, python: Bool) -> Int {
        let c = p[i]
        if state.unseen == 0, case .parameters(_, let angles)? = state.levels.last {
            if angles == 0 { state.levels[state.levels.count - 1] = .parameters(naming: c == 44, angles: 0) }
        } else if c == 58, python, state.unseen == 0, at(i + 1) != 61, case .value(var form)? = state.levels.last {
            // The rest of the value is how it is written out.
            state.levels.removeLast()
            if !form.multiline { lineValues -= 1 }
            form.format = true
            return scanString(i, body: i + 1, form)
        }
        punctuation(i, i + 1)
        return i + 1
    }

    /// Whether `=`, and not `==`, follows at `i` inside a call.
    func isArgumentName(_ i: Int) -> Bool {
        guard state.unseen == 0, case .bracket(41)? = state.levels.last else { return false }
        var k = i
        while k < n, CodeScanner.isSpace(p[k]) { k += 1 }
        return at(k) == 61 && at(k + 1) != 61
    }

    /// `@name` and the names joined to it by dots. The plain scan colours the first as a keyword (in Swift only when a
    /// letter follows `@`; in Python all of the dotted name).
    mutating func decorator(_ i: Int, _ language: CodeLanguage, keywords: [String: CodeTokenKind]) -> Int {
        let python = language == .python
        var j = base.identEnd(i + 1)
        if !python { emit(.decorator, i, j, base: language != .swift || CodeScanner.isLetter(at(i + 1)) ? .keyword : nil) }
        while at(j) == 46, CodeScanner.isIdentStart(at(j + 1)) {
            let end = base.identEnd(j + 1)
            if !python {
                emit(.decorator, j, j + 1, base: options.punctuation ? .punctuation : nil)
                let plain = base.lookUp(j + 1, end, keywords) ?? (base.looksLikeType(j + 1, end) ? .type : nil)
                emit(.decorator, j + 1, end, base: plain)
            }
            j = end
        }
        if python { emit(.decorator, i, j, base: .keyword) }
        return j
    }

    /// The word at `start..<end`: a keyword or a literal, or what its place says it is.
    mutating func identifier(_ start: Int, _ end: Int, _ language: CodeLanguage, keywords: [String: CodeTokenKind]) {
        let swift = language == .swift, python = language == .python, javascript = language == .javascript
        let next = at(end)
        let known = base.lookUp(start, end, keywords)
        let type = base.looksLikeType(start, end)
        // What the plain scan calls it, which a kind with no style of its own draws as.
        let plain = known ?? (type ? .type : nil)
        // Only a short word can be one of the names asked about (a string of 15 bytes or less is not allocated).
        let name = end - start <= 11 ? String(decoding: UnsafeBufferPointer(rebasing: p[start..<end]), as: UTF8.self) : ""
        // Right after one dot: never a keyword or a literal, and `self` alone stays itself.
        let member = start > 0 && p[start - 1] == 46 && at(start - 2) != 46
        let selves = swift ? name == "self" || name == "super"
            : python ? name == "self" || name == "cls" || name == "super" : name == "this" || name == "super"
        if state.declaring {
            state.declaring = false
            emit(.function, start, end, base: plain)
        } else if selves, !member || name == "self" {
            emit(.selfReference, start, end, base: plain)
        } else if let kind = known, !member || kind == .type || (!options.plainMembers && next != 40) {
            emit(kind, start, end)
            if !member, name == (swift ? "func" : python ? "def" : "function") {
                state.declaring = true
                state.listNext = true
            } else if swift, name == "init" || name == "subscript", state.last != 46 {
                state.listNext = true
            }
        } else if javascript, name == "constructor", next == 40, state.last != 46 {
            state.listNext = true
            emit(.function, start, end, base: plain)
        } else if next != 40, isDunder(start, end) {
            emit(.selfReference, start, end, base: plain)
        } else if case .parameters(true, 0)? = state.levels.last, state.unseen == 0, name != "_", !type {
            emit(.parameter, start, end, base: plain)
        } else if python, state.last == 40 || state.last == 44, isArgumentName(end) {
            emit(.parameter, start, end, base: plain)
        } else if type {
            emit(.type, start, end)
        } else if next == 40 {
            emit(.function, start, end, base: plain)
        } else if looksConstant(start, end) {
            emit(.constant, start, end, base: plain)
        }
    }

    mutating func scanCode(_ language: CodeLanguage, from first: Int) {
        let python = language == .python, swift = language == .swift, javascript = language == .javascript
        let keywords = swift ? CodeKeywords.swift : python ? CodeKeywords.python : CodeKeywords.javascript
        var i = first
        while true {
            noteSplit(i)
            if i >= n { break }
            if state.plain.kind != .normal {
                let comment = state.plain.kind == .blockComment
                i = resumePlain(i, nestedComments: swift)
                if !comment, state.plain.kind == .normal { state.last = at(i - 1) }
                continue
            }
            if let form = state.string {
                i = scanString(i, body: i, form)
                if state.string == nil { state.last = at(i - 1) }
                continue
            }
            let start = i, c = p[i]
            if c == 10 {
                endLine()
                i += 1
                continue
            }
            if CodeScanner.isSpace(c) { i += 1; continue }
            if python ? c == 35 : c == 47 && at(i + 1) == 47 {
                i = base.lineEnd(i)
                emit(.comment, start, i)
                continue
            }
            if !python, c == 47, at(i + 1) == 42 {
                let r = base.blockCommentEnd(i + 2, nested: swift)
                i = r.end
                emit(.comment, start, i)
                state.plain = r.unfinished ?? .normal
                continue
            }
            // A Swift string opens with `"`, `"""`, or either behind `#`s.
            var quote = i
            if swift { while at(quote) == 35 { quote += 1 } }
            let hashes = quote - i
            if swift, at(quote) == 34 {
                let triple = at(quote + 1) == 34 && at(quote + 2) == 34
                let body = quote + (triple ? 3 : 1)
                if options.values {
                    let form = CodeStringForm(quote: 34, triple: triple, marks: .backslash, multiline: triple,
                                              hashes: Int32(truncatingIfNeeded: hashes))
                    i = scanString(start, body: body, form)
                } else {
                    i = plainString(start, base.swiftStringBody(body, hashes: hashes, multiline: triple, interpolation: 0),
                                    hashes: hashes, swift: true)
                }
            } else if hashes > 1 {
                i += hashes - 1   // all but the last at once, so that a long run is read once
                continue
            } else if python, c == 34 || c == 39 {
                i = pythonString(start, quoteAt: i)
            } else if javascript, c == 34 || c == 39 {
                i = plainString(start, base.quotedEnd(i + 1, quote: c, multiline: false, continuation: true))
            } else if javascript, c == 96 {
                if options.values {
                    i = scanString(start, body: i + 1, CodeStringForm(quote: c, marks: .dollar, multiline: true))
                } else {
                    i = plainString(start, base.templateEnd(i + 1))
                }
            } else if c == 64, CodeScanner.isIdentStart(at(i + 1)) {
                i = decorator(i, language, keywords: keywords)
            } else if c == 35, CodeScanner.isLetter(at(i + 1)) {   // #if, #available
                i = base.identEnd(i + 1)
                emit(.keyword, start, i)
            } else if CodeScanner.isDigit(c) || (!swift && c == 46 && CodeScanner.isDigit(at(i + 1))) {
                i = base.numberEnd(i, bigIntSuffix: javascript)
                if python, at(i) == 106 || at(i) == 74 { i += 1 }
                emit(.number, start, i)
            } else if CodeScanner.isIdentStart(c) {
                i = base.identEnd(i)
                let next = at(i)
                if python, next == 34 || next == 39, i - start <= 2, base.isStringPrefix(start, i) {
                    i = pythonString(start, quoteAt: i)
                } else {
                    identifier(start, i, language, keywords: keywords)
                }
            } else if c == 46, at(i + 1) == 46 {   // ..., ..<
                while at(i) == 46 { i += 1 }
                if at(i) == 60 { i += 1 }
                emit(.operator, start, i, base: .punctuation)
            } else if Self.isOperator(c) {
                i += 1
                while i < n, Self.isOperator(p[i]), python || !(p[i] == 47 && (at(i + 1) == 47 || at(i + 1) == 42)) { i += 1 }
                emit(.operator, start, i, base: .punctuation)
                noteOperator(start, i)
            } else if c == 40 {
                punctuation(i, i + 1)
                openLevel(state.listNext ? .parameters(naming: true, angles: 0) : .bracket(closer: 41))
                state.listNext = false
                state.declaring = false
                i += 1
            } else if c == 91 || c == 123 {
                punctuation(i, i + 1)
                if c == 123 { state.listNext = false; state.declaring = false }
                openLevel(.bracket(closer: c == 91 ? 93 : 125))
                i += 1
            } else if c == 41 || c == 93 || c == 125 {
                i = close(i)
            } else if c == 44 || c == 58 {
                i = separator(i, python: python)
            } else {
                if CodeScanner.isOperator(c) { punctuation(i, i + 1) }   // `.`, `;`, `@`
                i += 1
            }
            if i == start { i += 1 }
            state.last = at(i - 1)
        }
    }

    // MARK: JSON

    mutating func scanJSON(from first: Int) {
        var i = first
        while true {
            noteSplit(i)
            if i >= n { break }
            if state.plain.kind != .normal {
                i = resumePlain(i, nestedComments: false)
                continue
            }
            let start = i, c = p[i]
            if c == 47, at(i + 1) == 47 {
                i = base.lineEnd(i)
                emit(.comment, start, i)
            } else if c == 47, at(i + 1) == 42 {
                let r = base.blockCommentEnd(i + 2, nested: false)
                i = r.end
                emit(.comment, start, i)
                state.plain = r.unfinished ?? .normal
            } else if c == 34 {
                i = base.quotedEnd(i + 1, quote: 34, multiline: false, continuation: false).end
                var k = i
                while k < n, CodeScanner.isSpace(p[k]) || p[k] == 10 { k += 1 }
                if k >= n { base.settled = min(base.settled, start) }   // a `:` appended later would make this a key
                emitString(at(k) == 58 && at(i - 1) == 34 ? .property : .string, start, i)
            } else if c == 45, CodeScanner.isDigit(at(i + 1)) {
                i += 1
                emit(.operator, start, i, base: .number)
            } else if CodeScanner.isDigit(c) {
                i = base.numberEnd(i)
                emit(.number, start, i)
            } else if CodeScanner.isLetter(c) {
                i = base.identEnd(i)
                if let kind = base.lookUp(start, i, CodeKeywords.json) { emit(kind, start, i) }
            } else {
                i += 1
                if c == 123 || c == 125 || c == 91 || c == 93 || c == 44 || c == 58 { punctuation(start, i) }
            }
            if i == start { i += 1 }
        }
    }

    // MARK: Shell

    var shellCommandNext: Bool { state.plain.kind != .shellContinued }

    mutating func setShellCommandNext(_ next: Bool) {
        state.plain = next ? .normal : CodeLexState(.shellContinued)
    }

    /// A double-quoted string that goes on from `start`, read from `from`, its variables and escapes apart.
    mutating func shellString(_ start: Int, body from: Int) -> Int {
        state.string = nil
        var part = start, j = from
        while j < limit {
            let c = p[j]
            if c == 34 {
                emit(.string, part, j + 1)
                return j + 1
            }
            var kind = CodeTokenKind.variable, end = j
            if c == 36, options.values, at(j + 1) != 40 {
                end = base.variableEnd(j)
            } else if c == 92 {
                let next = at(j + 1)
                if options.escapes, next == 34 || next == 36 || next == 92 || next == 96 {
                    kind = .escape
                    end = j + 2
                } else {
                    j += 2
                    continue
                }
            }
            if end - j > 1 {
                emit(.string, part, j)
                emit(kind, j, end, base: .string)
                j = end
                part = end
            } else {
                j += 1
            }
        }
        emit(.string, part, j)
        state.string = CodeStringForm(quote: 34, multiline: true)
        return min(j, n)
    }

    mutating func scanShell(from first: Int) {
        var i = first
        while true {
            noteSplit(i)
            if i >= n { break }
            if state.string != nil {
                i = shellString(i, body: i)
                if state.string == nil { setShellCommandNext(false) }
                continue
            }
            if state.plain.kind != .normal, state.plain.kind != .shellContinued {
                i = resumePlain(i, nestedComments: false)
                if state.plain.kind == .normal { setShellCommandNext(false) }
                continue
            }
            let start = i, c = p[i]
            switch c {
            case 10:
                setShellCommandNext(true)
                i += 1
            case 35 where start == 0 || CodeScanner.isSpace(p[start - 1]) || p[start - 1] == 10 || p[start - 1] == 59
                || p[start - 1] == 40:
                i = base.lineEnd(i)
                emit(.comment, start, i)
            case 39:
                i = plainString(start, base.shellSingleEnd(i + 1), escapes: false)
                leaveCommandPlace()
            case 34:
                if options.values || options.escapes {
                    i = shellString(start, body: i + 1)
                    if state.string == nil { setShellCommandNext(false) }
                } else {
                    i = plainString(start, base.quotedEnd(i + 1, quote: 34, multiline: true, continuation: true))
                    leaveCommandPlace()
                }
            case 36:
                if start == 0 || p[start - 1] == 10, CodeScanner.isSpace(at(i + 1)) {   // a console prompt
                    i += 1
                    punctuation(start, i)
                } else if at(i + 1) == 40 {   // $(
                    i += 2
                    punctuation(start, i)
                    setShellCommandNext(true)
                } else {
                    i = base.variableEnd(i)
                    if i - start > 1 { emit(.variable, start, i) } else { punctuation(start, i) }
                    setShellCommandNext(false)
                }
            case 59, 124, 38, 60, 62:   // ; | & < >
                while i < n, p[i] == 59 || p[i] == 124 || p[i] == 38 || p[i] == 60 || p[i] == 62 {
                    let redirect = p[i] == 38 && i > 0 && (p[i - 1] == 62 || p[i - 1] == 60)   // 2>&1
                    if p[i] != 60, p[i] != 62, !redirect { setShellCommandNext(true) }
                    i += 1
                }
                emit(.operator, start, i, base: .punctuation)
            case 96, 40, 123:   // ` ( {
                i += 1
                punctuation(start, i)
                let group = c != 123 || CodeScanner.isSpace(at(i)) || at(i) == 10   // {a,b} is not a group
                if group { setShellCommandNext(true) }
            case 92:
                i = min(i + 2, n)
                while i < n, p[i] & 0xC0 == 0x80 { i += 1 }   // the escaped scalar's remaining bytes
            case 32, 9, 13:
                i += 1
            default:
                if CodeScanner.isWordByte(c) {
                    i = shellWord(start)
                } else {
                    i += 1
                    if CodeScanner.isOperator(c) { punctuation(start, i) }
                }
            }
            if i == start { i += 1 }
        }
    }

    /// After a quoted string: one still open keeps its own state; a closed one leaves the command place.
    mutating func leaveCommandPlace() {
        if state.plain.kind == .normal { setShellCommandNext(false) }
    }

    /// A shell word at `i`: a command, a keyword, an assignment name, a flag, a number or a test operator.
    mutating func shellWord(_ i: Int) -> Int {
        var j = i
        while j < n, CodeScanner.isWordByte(p[j]) { j += 1 }
        let keywords = CodeKeywords.shell
        func text(_ end: Int) -> String { String(decoding: UnsafeBufferPointer(rebasing: base.p[i..<end]), as: UTF8.self) }
        if shellCommandNext, p[i] != 45 {
            var k = i
            while k < j, CodeScanner.isIdent(p[k]) { k += 1 }
            if k < j, k > i, p[k] == 61, CodeScanner.isIdentStart(p[i]) {
                emit(.property, i, k)
                emit(.operator, k, k + 1, base: .punctuation)
                var v = k + 1
                while v < j, CodeScanner.isWordByte(p[v]) { v += 1 }
                return v
            }
            if let kind = base.lookUp(i, j, keywords) {
                emit(kind, i, j)
                setShellCommandNext(CodeKeywords.shellKeepsCommand.contains(text(j)))
                return j
            }
            emit(.command, i, j)
            setShellCommandNext(j - i <= 8 && CodeKeywords.shellWrappers.contains(text(j)))
            return j
        }
        let sign = j - i <= 2 ? text(j) : ""
        if sign == "=" || sign == "==" || sign == "!=" || sign == "!" {
            emit(.operator, i, j)
        } else if p[i] == 45, j - i > 1 {
            emit(.property, i, j)
        } else if CodeScanner.isDigit(p[i]) {
            var k = i
            while k < j, CodeScanner.isDigit(p[k]) { k += 1 }
            if k == j { emit(.number, i, j) }
        } else if let kind = base.lookUp(i, j, keywords), kind == .keyword, j - i <= 8 {
            emit(.keyword, i, j)
            setShellCommandNext(CodeKeywords.shellKeepsCommand.contains(text(j)))
            return j
        }
        setShellCommandNext(false)
        return j
    }

    // MARK: Markdown

    /// Markdown has none of the richer kinds: the plain scan, its state carried in `state.plain`.
    mutating func scanMarkdown(from first: Int) {
        base.scanMarkdown(from: first, unfinished: state.plain.kind == .markdownFence ? state.plain : nil)
        var k = 0
        while k < base.checkpoints.count {
            var at = CodeRichState()
            at.plain = base.checkpoints[k].state
            checkpoints.append(CodeRichCheckpoint(offset: base.checkpoints[k].offset, state: at))
            k += 1
        }
    }
}
