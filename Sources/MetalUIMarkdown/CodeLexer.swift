// A small lexer for the code in Markdown fences (ruling BM-Q). One pass over UTF-8 bytes, a keyword table per
// language, no regex, no imports. The answer is a list of (kind, byte range): the colours belong to
// `BasicCodeHighlighter` in `MetalUI`. Every scan only moves forward and every loop iteration advances by at least a
// byte, so the cost is linear in the input and malformed text (an unterminated string or comment, a backslash
// last) ends at the end of the input or the end of the line instead of looping.

/// What a token is, language-neutral.
package enum CodeTokenKind: UInt8, CaseIterable, Sendable {
    case keyword, type, string, number, comment, literal, property, punctuation
    case variable, command, heading, emphasis, code, link
    // The kinds only the richer scan makes (`BM-X`): a function's name, `@name`, a declared parameter or a Python
    // argument name, an operator, `self` and its like, a name in capitals, an escape, the marks round a value in a string.
    case function, decorator, parameter, `operator`, selfReference, constant, escape, interpolation
}

/// A token: its kind and its UTF-8 byte range in the code.
package struct CodeToken: Hashable, Sendable {
    package var kind: CodeTokenKind
    /// What the plain scan calls these bytes (nil for plain text, and always nil from the plain scan): what a `kind`
    /// with no style of its own draws as (`BM-X`).
    package var base: CodeTokenKind?
    package var range: Range<Int>
    package init(_ kind: CodeTokenKind, _ range: Range<Int>, base: CodeTokenKind? = nil) {
        self.kind = kind
        self.base = base
        self.range = range
    }
}

/// The languages the lexer knows, found by a fence's info string.
package enum CodeLanguage: Sendable {
    case swift, python, javascript, json, shell, markdown

    /// The language an info string names (its first word, any case), or nil for none or an unknown one.
    package init?(infoString: String?) {
        guard let info = infoString else { return nil }
        var word: [UInt8] = []
        for byte in info.utf8 {
            if byte == 32 || byte == 9 || byte == 123 || byte == 44 || byte == 10 { break }
            word.append(byte >= 65 && byte <= 90 ? byte + 32 : byte)
            if word.count > 16 { return nil }
        }
        if word.first == 46 { word.removeFirst() }
        switch String(decoding: word, as: UTF8.self) {
        case "swift": self = .swift
        case "py", "python", "python3": self = .python
        case "js", "javascript", "jsx", "mjs", "ts", "typescript", "tsx": self = .javascript
        case "json", "jsonc": self = .json
        case "sh", "bash", "zsh", "shell", "console": self = .shell
        case "md", "markdown": self = .markdown
        default: return nil
        }
    }
}

/// Where the lexer stands at a line start inside a construct that crosses lines (or at a shell line that continues
/// the one before): enough to resume a scan there and get the tokens a scan from the start would give (`BM-R`).
/// Values are only meaningful to the language that made them.
package struct CodeLexState: Hashable, Sendable {
    package enum Kind: UInt8, Sendable {
        /// Between tokens.
        case normal
        /// Inside a block comment; `a` is the nesting depth.
        case blockComment
        /// Inside a multi-line Swift string; `a` is the `#` count, `b` the depth of an open `\(` interpolation.
        case swiftString
        /// Inside a Python triple-quoted string; `a` is the quote byte.
        case pythonTriple
        /// Inside a quoted string a backslash or the language lets run over the line end; `a` is the quote byte, `b` is 1
        /// when a bare newline does not end it (shell).
        case quoted
        /// Inside a JavaScript template literal; `a` is the `${` depth.
        case template
        /// Inside a shell single-quoted string.
        case shellSingle
        /// Between tokens on a shell line that a trailing backslash joined to the one before: not at a command position.
        case shellContinued
        /// Inside a Markdown fenced block; `a` is the fence byte, `b` the length of the opening run.
        case markdownFence
    }

    package var kind: Kind
    package var a: Int32
    package var b: Int32

    package init(_ kind: Kind, _ a: Int = 0, _ b: Int = 0) {
        self.kind = kind
        self.a = Int32(truncatingIfNeeded: a)
        self.b = Int32(truncatingIfNeeded: b)
    }

    /// The state at the start of a text.
    package static let normal = CodeLexState(.normal)
}

/// The state at a line start the caller asked about.
package struct CodeCheckpoint: Hashable, Sendable {
    package var offset: Int
    package var state: CodeLexState
}

/// What a resumable lex answers.
package struct CodeLexResult: Sendable {
    /// The tokens from the start offset on, ascending, non-overlapping, on scalar boundaries. A token that crosses a
    /// checkpoint offset is cut there into two.
    package var tokens: [CodeToken]
    /// The state at each requested offset the scan reached, ascending.
    package var checkpoints: [CodeCheckpoint]
    /// The offset before which no token depends on where the text ends: appending text leaves every token that ends
    /// before it as it is. The end of the text unless a token looked ahead for more (a JSON string reading on to a `:`).
    package var settledThrough: Int
}

/// The lexer's entry point.
package enum CodeLexer {
    /// The tokens of `code` from the line start `start` on, given the `state` a scan stood in there, with the state
    /// at each of `splits` (ascending line starts after `start`, at most the length of the code) and the tokens cut
    /// there. From 0 with `.normal` it is ``tokens(in:language:punctuation:)`` plus checkpoints.
    package static func lex(_ code: String, language: CodeLanguage, punctuation: Bool = false, from start: Int = 0,
                            state: CodeLexState = .normal, checkpointsAt splits: [Int] = []) -> CodeLexResult {
        var code = code
        return code.withUTF8 { buffer in
            var scanner = CodeScanner(buffer, punctuation: punctuation, start: start, splits: splits)
            let unfinished: CodeLexState? = state.kind == .normal || state.kind == .shellContinued ? nil : state
            switch language {
            case .swift: scanner.scanSwift(from: start, unfinished: unfinished)
            case .python: scanner.scanPython(from: start, unfinished: unfinished)
            case .javascript: scanner.scanJavaScript(from: start, unfinished: unfinished)
            case .json: scanner.scanJSON(from: start, unfinished: unfinished)
            case .shell: scanner.scanShell(from: start, unfinished: unfinished, expectsCommand: state.kind != .shellContinued)
            case .markdown: scanner.scanMarkdown(from: start, unfinished: unfinished)
            }
            return CodeLexResult(tokens: scanner.out, checkpoints: scanner.checkpoints, settledThrough: scanner.settled)
        }
    }

    /// The tokens of `code` in `language`, ascending, non-overlapping, on scalar boundaries. `punctuation` asks for
    /// operator and bracket tokens too (they are many; leave it off when the colours would not show them).
    package static func tokens(in code: String, language: CodeLanguage, punctuation: Bool = false) -> [CodeToken] {
        lex(code, language: language, punctuation: punctuation).tokens
    }
}

// MARK: Keyword tables

enum CodeKeywords {
    static func table(_ keywords: String, literals: String = "", types: String = "") -> [String: CodeTokenKind] {
        var table: [String: CodeTokenKind] = [:]
        for word in keywords.split(separator: " ") { table[String(word)] = .keyword }
        for word in literals.split(separator: " ") { table[String(word)] = .literal }
        for word in types.split(separator: " ") { table[String(word)] = .type }
        return table
    }

    static let longest = 16

    static let swift = table("""
        associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private \
        precedencegroup protocol public rethrows static struct subscript typealias var break case catch continue default \
        defer do else fallthrough for guard if in repeat return throw switch where while Any as await is some actor async \
        self super throws try get set willSet didSet override final lazy mutating nonmutating required convenience \
        dynamic indirect weak unowned nonisolated
        """, literals: "true false nil")

    static let python = table("""
        and as assert async await break class continue def del elif else except finally for from global if import in is \
        lambda nonlocal not or pass raise return try while with yield self cls
        """, literals: "True False None", types: "int str float bool list dict set tuple bytes object")

    static let javascript = table("""
        break case catch class const continue debugger default delete do else enum export extends finally for function \
        if import in instanceof let new of return static super switch this throw try typeof var void while with yield \
        async await get interface implements namespace declare abstract readonly public private protected as keyof
        """, literals: "true false null undefined NaN Infinity",
        types: "string number boolean any unknown never object symbol bigint")

    static let json = table("", literals: "true false null")

    static let shell = table("""
        if then elif else fi for while until do done case esac in function select time coproc
        """)

    /// Shell keywords after which the next word is a command again.
    static let shellKeepsCommand: Set<String> = ["if", "then", "elif", "else", "while", "until", "do", "time", "coproc"]

    /// Commands that take another command.
    static let shellWrappers: Set<String> = ["sudo", "env", "xargs", "exec", "nohup", "time", "command", "nice", "watch"]
}

// MARK: The scanner

struct CodeScanner {
    let p: UnsafeBufferPointer<UInt8>
    let n: Int
    let punctuation: Bool
    var out: [CodeToken] = []
    /// The line starts to answer the state at, ascending, after the scan's start and within the text.
    let splits: [Int]
    var splitIndex = 0
    /// The next split, or the end of the text: no construct runs on past it (it pauses there and the scan records the
    /// state), so every scan loop below stops at `limit`, not `n`.
    var limit: Int
    var checkpoints: [CodeCheckpoint] = []
    var settled: Int

    init(_ buffer: UnsafeBufferPointer<UInt8>, punctuation: Bool, start: Int = 0, splits requested: [Int] = []) {
        p = buffer
        n = buffer.count
        self.punctuation = punctuation
        let first = requested.firstIndex { $0 > start } ?? requested.count
        let last = requested.lastIndex { $0 <= buffer.count }.map { $0 + 1 } ?? first
        splits = first < last ? Array(requested[first..<last]) : []
        limit = splits.first ?? buffer.count
        settled = buffer.count
    }

    /// Records the state at `i` when it is a requested line start, and moves `limit` on.
    @inline(__always) mutating func noteSplit(_ i: Int, _ state: @autoclosure () -> CodeLexState) {
        guard splitIndex < splits.count, i >= splits[splitIndex] else { return }
        recordSplits(i, state())
    }

    mutating func recordSplits(_ i: Int, _ state: CodeLexState) {
        while splitIndex < splits.count, splits[splitIndex] <= i {
            if splits[splitIndex] == i { checkpoints.append(CodeCheckpoint(offset: i, state: state)) }
            splitIndex += 1
        }
        limit = splitIndex < splits.count ? splits[splitIndex] : n
    }

    // MARK: Bytes

    @inline(__always) func at(_ i: Int) -> UInt8 { i >= 0 && i < n ? p[i] : 0 }

    @inline(__always) static func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
    @inline(__always) static func isLetter(_ c: UInt8) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }
    @inline(__always) static func isUpper(_ c: UInt8) -> Bool { c >= 65 && c <= 90 }
    @inline(__always) static func isLower(_ c: UInt8) -> Bool { c >= 97 && c <= 122 }
    @inline(__always) static func isHex(_ c: UInt8) -> Bool {
        isDigit(c) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
    }
    @inline(__always) static func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 13 }
    /// Identifier bytes: letters, digits, `_`, `$`, and every byte of a non-ASCII scalar (so a token never ends inside one).
    @inline(__always) static func isIdentStart(_ c: UInt8) -> Bool { isLetter(c) || c == 95 || c == 36 || c >= 0x80 }
    @inline(__always) static func isIdent(_ c: UInt8) -> Bool { isIdentStart(c) || isDigit(c) }

    /// `x`, `b`, `o` in either case: the second byte of `0x`, `0b`, `0o`.
    @inline(__always) static func isRadixLetter(_ c: UInt8) -> Bool {
        let lower = c | 0x20
        return lower == 120 || lower == 98 || lower == 111
    }

    mutating func emit(_ kind: CodeTokenKind, _ from: Int, _ to: Int) {
        let end = min(to, n)
        if end > from { out.append(CodeToken(kind, from..<end)) }
    }

    /// An operator or bracket byte run: one token for a run of the bytes `isPunctuation` accepts.
    mutating func emitPunctuation(from i: Int, to j: Int) {
        if punctuation { emit(.punctuation, i, j) }
    }

    static func isOperator(_ c: UInt8) -> Bool {
        switch c {
        case 33, 37, 38, 42, 43, 45, 46, 47, 58, 59, 60, 61, 62, 63, 64, 94, 124, 126: return true   // ! % & * + - . / : ; < = > ? @ ^ | ~
        case 40, 41, 44, 91, 93, 123, 125: return true   // ( ) , [ ] { }
        default: return false
        }
    }

    func identEnd(_ from: Int) -> Int {
        var j = from
        while j < n, Self.isIdent(p[j]) { j += 1 }
        return j
    }

    func lineEnd(_ from: Int) -> Int {
        var j = from
        while j < n, p[j] != 10 { j += 1 }
        return j
    }

    /// The identifier at `i...j` looked up in `table` (nil when too long to be a keyword).
    func lookUp(_ i: Int, _ j: Int, _ table: [String: CodeTokenKind]) -> CodeTokenKind? {
        if j - i > CodeKeywords.longest || table.isEmpty { return nil }
        return table[String(decoding: UnsafeBufferPointer(rebasing: p[i..<j]), as: UTF8.self)]
    }

    /// A capitalised name with a lowercase letter in it (`String`, `HTTPClient`, not `MAX`).
    func looksLikeType(_ i: Int, _ j: Int) -> Bool {
        guard Self.isUpper(p[i]) else { return false }
        var k = i + 1
        while k < j { if Self.isLower(p[k]) { return true }; k += 1 }
        return false
    }

    // MARK: Shared scans

    /// The end of a number starting at `i` (a digit, or a `.` before one): hex, binary and octal prefixes, `_`
    /// separators, a fraction and an exponent.
    func numberEnd(_ i: Int, bigIntSuffix: Bool = false) -> Int {
        var j = i
        if at(j) == 48, Self.isRadixLetter(at(j + 1)), Self.isHex(at(j + 2)) || at(j + 2) == 95 {
            j += 2
            while j < n, Self.isHex(p[j]) || p[j] == 95 { j += 1 }
        } else {
            while j < n, Self.isDigit(p[j]) || p[j] == 95 { j += 1 }
            if at(j) == 46, Self.isDigit(at(j + 1)) {
                j += 1
                while j < n, Self.isDigit(p[j]) || p[j] == 95 { j += 1 }
            }
            if at(j) == 101 || at(j) == 69 {
                var k = j + 1
                if at(k) == 43 || at(k) == 45 { k += 1 }
                if Self.isDigit(at(k)) {
                    j = k
                    while j < n, Self.isDigit(p[j]) || p[j] == 95 { j += 1 }
                }
            }
        }
        if bigIntSuffix, at(j) == 110 { j += 1 }
        return j
    }

    /// The end of a block comment whose body starts at `i` at nesting `depth`; `nested` counts inner `/*`. The state is
    /// nil when it closed, else where it stopped (`limit` or the end of the text).
    func blockCommentEnd(_ i: Int, depth depthIn: Int = 1, nested: Bool) -> (end: Int, unfinished: CodeLexState?) {
        var j = i, depth = depthIn
        while j < limit {
            if p[j] == 42, at(j + 1) == 47 {
                depth -= 1
                j += 2
                if depth == 0 { return (j, nil) }
            } else if nested, p[j] == 47, at(j + 1) == 42 {
                depth += 1
                j += 2
            } else {
                j += 1
            }
        }
        return (min(j, n), CodeLexState(.blockComment, depth))
    }

    /// The end of a string whose body starts at `i`, closed by `quote`. A backslash skips the next byte; a newline
    /// ends an unterminated single-line string (`continuation`: not when a backslash is just before it).
    func quotedEnd(_ i: Int, quote: UInt8, multiline: Bool, continuation: Bool) -> (end: Int, unfinished: CodeLexState?) {
        var j = i
        while j < limit {
            let c = p[j]
            if c == 92 {
                if j + 1 < n, p[j + 1] == 10, !continuation, !multiline { return (j + 1, nil) }
                j += 2
            } else if c == quote {
                return (j + 1, nil)
            } else if c == 10, !multiline {
                return (j, nil)
            } else {
                j += 1
            }
        }
        return (min(j, n), multiline || continuation ? CodeLexState(.quoted, Int(quote), multiline ? 1 : 0) : nil)
    }

    /// The end of a triple-quoted string whose body starts at `i`.
    func tripleEnd(_ i: Int, quote: UInt8, escapes: Bool = true) -> (end: Int, unfinished: CodeLexState?) {
        var j = i
        while j < limit {
            if escapes, p[j] == 92 { j += 2 } else if p[j] == quote, at(j + 1) == quote, at(j + 2) == quote { return (j + 3, nil) } else { j += 1 }
        }
        return (min(j, n), CodeLexState(.pythonTriple, Int(quote)))
    }

    /// Continues the construct `state` was recorded inside, from the line start `i`: emits its token (the part from `i`) and
    /// answers where it ended and whether it is still open (a shell string, a fence and the rest are the callers').
    mutating func resume(_ state: CodeLexState, at i: Int, nestedComments: Bool) -> (end: Int, unfinished: CodeLexState?) {
        let r: (end: Int, unfinished: CodeLexState?)
        let kind: CodeTokenKind
        switch state.kind {
        case .blockComment:
            r = blockCommentEnd(i, depth: Int(state.a), nested: nestedComments)
            kind = .comment
        case .swiftString:
            r = swiftStringBody(i, hashes: Int(state.a), multiline: true, interpolation: Int(state.b))
            kind = .string
        case .pythonTriple:
            r = tripleEnd(i, quote: UInt8(truncatingIfNeeded: state.a))
            kind = .string
        case .quoted:
            r = quotedEnd(i, quote: UInt8(truncatingIfNeeded: state.a), multiline: state.b == 1, continuation: true)
            kind = .string
        case .template:
            r = templateEnd(i, depth: Int(state.a))
            kind = .string
        case .shellSingle:
            r = shellSingleEnd(i)
            kind = .string
        case .normal, .shellContinued, .markdownFence:
            return (i, nil)
        }
        emit(kind, i, r.end)
        return r
    }

    // MARK: Swift

    /// The end of a Swift string literal starting at `i` (`"`, `"""`, or either behind `#`s), nil when `i` is not one.
    func swiftString(at i: Int) -> (end: Int, unfinished: CodeLexState?)? {
        var j = i, hashes = 0
        while at(j) == 35 { hashes += 1; j += 1 }
        guard at(j) == 34 else { return nil }
        let multiline = at(j + 1) == 34 && at(j + 2) == 34
        j += multiline ? 3 : 1
        return swiftStringBody(j, hashes: hashes, multiline: multiline, interpolation: 0)
    }

    /// The end of a Swift string whose body (or, at `interpolation` above 0, an interpolation's parentheses) starts at `j`.
    /// Only a multi-line string is open at a line end.
    func swiftStringBody(_ from: Int, hashes: Int, multiline: Bool, interpolation depthIn: Int) -> (end: Int, unfinished: CodeLexState?) {
        var j = from, interpolation = depthIn
        while j < limit {
            let c = p[j]
            if interpolation > 0 {   // inside `\(`: skip to its closing parenthesis
                if c == 40 { interpolation += 1 } else if c == 41 { interpolation -= 1 } else if c == 10, !multiline { return (j, nil) }
                j += 1
            } else if c == 92 {
                var k = j + 1, h = 0
                while h < hashes, at(k) == 35 { h += 1; k += 1 }
                if h < hashes { j += 1; continue }
                if at(k) == 40 {
                    interpolation = 1
                    j = k + 1
                } else if at(k) == 10, !multiline {
                    return (k, nil)
                } else {
                    j = k + 1
                }
            } else if c == 34 {
                let closing = multiline ? at(j + 1) == 34 && at(j + 2) == 34 : true
                var k = j + (multiline ? 3 : 1), h = 0
                while closing, h < hashes, at(k) == 35 { h += 1; k += 1 }
                if closing, h == hashes { return (k, nil) }
                j += 1
            } else if c == 10, !multiline {
                return (j, nil)
            } else {
                j += 1
            }
        }
        return (min(j, n), multiline ? CodeLexState(.swiftString, hashes, interpolation) : nil)
    }

    mutating func scanSwift(from first: Int, unfinished openIn: CodeLexState?) {
        let keywords = CodeKeywords.swift
        var i = first
        var unfinished = openIn
        while true {
            noteSplit(i, unfinished ?? .normal)
            if i >= n { break }
            if let state = unfinished {
                (i, unfinished) = resume(state, at: i, nestedComments: true)
                continue
            }
            let start = i, c = p[i]
            if c == 47, at(i + 1) == 47 {
                i = lineEnd(i)
                emit(.comment, start, i)
            } else if c == 47, at(i + 1) == 42 {
                (i, unfinished) = blockCommentEnd(i + 2, nested: true)
                emit(.comment, start, i)
            } else if c == 34 || c == 35, let r = swiftString(at: i) {
                (i, unfinished) = r
                emit(.string, start, i)
            } else if c == 35 || c == 64, Self.isLetter(at(i + 1)) {   // #if, @available
                i = identEnd(i + 1)
                emit(.keyword, start, i)
            } else if Self.isDigit(c) {
                i = numberEnd(i)
                emit(.number, start, i)
            } else if Self.isIdentStart(c) {
                i = identEnd(i)
                if let kind = lookUp(start, i, keywords) { emit(kind, start, i) } else if looksLikeType(start, i) { emit(.type, start, i) }
            } else if Self.isOperator(c) {
                i = operatorEnd(i)
                emitPunctuation(from: start, to: i)
            } else {
                i += 1
            }
            if i == start { i += 1 }
        }
    }

    /// A run of operator bytes that does not swallow the start of a comment.
    func operatorEnd(_ i: Int) -> Int {
        var j = i + 1
        while j < n, Self.isOperator(p[j]), !(p[j] == 47 && (at(j + 1) == 47 || at(j + 1) == 42)) { j += 1 }
        return j
    }

    // MARK: Python

    mutating func scanPython(from first: Int, unfinished openIn: CodeLexState?) {
        let keywords = CodeKeywords.python
        var i = first
        var unfinished = openIn
        while true {
            noteSplit(i, unfinished ?? .normal)
            if i >= n { break }
            if let state = unfinished {
                (i, unfinished) = resume(state, at: i, nestedComments: false)
                continue
            }
            let start = i, c = p[i]
            if c == 35 {
                i = lineEnd(i)
                emit(.comment, start, i)
            } else if c == 34 || c == 39 {
                (i, unfinished) = pythonStringEnd(quoteAt: i)
                emit(.string, start, i)
            } else if Self.isDigit(c) || (c == 46 && Self.isDigit(at(i + 1))) {
                i = numberEnd(i)
                if at(i) == 106 || at(i) == 74 { i += 1 }
                emit(.number, start, i)
            } else if c == 64, Self.isIdentStart(at(i + 1)) {
                i = identEnd(i + 1)
                while at(i) == 46, Self.isIdentStart(at(i + 1)) { i = identEnd(i + 1) }
                emit(.keyword, start, i)
            } else if Self.isIdentStart(c) {
                i = identEnd(i)
                let q = at(i)
                if q == 34 || q == 39, i - start <= 2, isStringPrefix(start, i) {
                    (i, unfinished) = pythonStringEnd(quoteAt: i)
                    emit(.string, start, i)
                } else if let kind = lookUp(start, i, keywords) {
                    emit(kind, start, i)
                } else if looksLikeType(start, i) {
                    emit(.type, start, i)
                }
            } else if Self.isOperator(c) {
                i = operatorEnd(i)
                emitPunctuation(from: start, to: i)
            } else {
                i += 1
            }
            if i == start { i += 1 }
        }
    }

    func isStringPrefix(_ i: Int, _ j: Int) -> Bool {
        var k = i
        while k < j {
            switch p[k] | 0x20 {
            case 114, 98, 102, 117: k += 1   // r b f u
            default: return false
            }
        }
        return true
    }

    func pythonStringEnd(quoteAt q: Int) -> (end: Int, unfinished: CodeLexState?) {
        let quote = p[q]
        if at(q + 1) == quote, at(q + 2) == quote { return tripleEnd(q + 3, quote: quote) }
        return quotedEnd(q + 1, quote: quote, multiline: false, continuation: true)
    }

    // MARK: JavaScript and TypeScript

    mutating func scanJavaScript(from first: Int, unfinished openIn: CodeLexState?) {
        let keywords = CodeKeywords.javascript
        var i = first
        var unfinished = openIn
        while true {
            noteSplit(i, unfinished ?? .normal)
            if i >= n { break }
            if let state = unfinished {
                (i, unfinished) = resume(state, at: i, nestedComments: false)
                continue
            }
            let start = i, c = p[i]
            if c == 47, at(i + 1) == 47 {
                i = lineEnd(i)
                emit(.comment, start, i)
            } else if c == 47, at(i + 1) == 42 {
                (i, unfinished) = blockCommentEnd(i + 2, nested: false)
                emit(.comment, start, i)
            } else if c == 34 || c == 39 {
                (i, unfinished) = quotedEnd(i + 1, quote: c, multiline: false, continuation: true)
                emit(.string, start, i)
            } else if c == 96 {
                (i, unfinished) = templateEnd(i + 1)
                emit(.string, start, i)
            } else if Self.isDigit(c) || (c == 46 && Self.isDigit(at(i + 1))) {
                i = numberEnd(i, bigIntSuffix: true)
                emit(.number, start, i)
            } else if c == 64, Self.isIdentStart(at(i + 1)) {
                i = identEnd(i + 1)
                emit(.keyword, start, i)
            } else if Self.isIdentStart(c) {
                i = identEnd(i)
                if let kind = lookUp(start, i, keywords) { emit(kind, start, i) } else if looksLikeType(start, i) { emit(.type, start, i) }
            } else if Self.isOperator(c) {
                i = operatorEnd(i)
                emitPunctuation(from: start, to: i)
            } else {
                i += 1
            }
            if i == start { i += 1 }
        }
    }

    /// The end of a template literal whose body starts at `i`: a `${` interior is skipped by brace depth, not lexed.
    func templateEnd(_ i: Int, depth depthIn: Int = 0) -> (end: Int, unfinished: CodeLexState?) {
        var j = i, depth = depthIn
        while j < limit {
            let c = p[j]
            if c == 92 {
                j += 2
            } else if depth == 0, c == 96 {
                return (j + 1, nil)
            } else if depth == 0, c == 36, at(j + 1) == 123 {
                depth = 1
                j += 2
            } else if depth > 0, c == 123 {
                depth += 1
                j += 1
            } else if depth > 0, c == 125 {
                depth -= 1
                j += 1
            } else {
                j += 1
            }
        }
        return (min(j, n), CodeLexState(.template, depth))
    }

    // MARK: JSON

    mutating func scanJSON(from first: Int, unfinished openIn: CodeLexState?) {
        let keywords = CodeKeywords.json
        var i = first
        var unfinished = openIn
        while true {
            noteSplit(i, unfinished ?? .normal)
            if i >= n { break }
            if let state = unfinished {
                (i, unfinished) = resume(state, at: i, nestedComments: false)
                continue
            }
            let start = i, c = p[i]
            if c == 47, at(i + 1) == 47 {
                i = lineEnd(i)
                emit(.comment, start, i)
            } else if c == 47, at(i + 1) == 42 {
                (i, unfinished) = blockCommentEnd(i + 2, nested: false)
                emit(.comment, start, i)
            } else if c == 34 {
                i = quotedEnd(i + 1, quote: 34, multiline: false, continuation: false).end
                var k = i
                while k < n, Self.isSpace(p[k]) || p[k] == 10 { k += 1 }
                if k >= n { settled = min(settled, start) }   // a `:` appended later would make this a key
                emit(at(k) == 58 && at(i - 1) == 34 ? .property : .string, start, i)
            } else if Self.isDigit(c) || (c == 45 && Self.isDigit(at(i + 1))) {
                i = numberEnd(c == 45 ? i + 1 : i)
                emit(.number, start, i)
            } else if Self.isLetter(c) {
                i = identEnd(i)
                if let kind = lookUp(start, i, keywords) { emit(kind, start, i) }
            } else if c == 123 || c == 125 || c == 91 || c == 93 || c == 44 || c == 58 {
                i += 1
                emitPunctuation(from: start, to: i)
            } else {
                i += 1
            }
            if i == start { i += 1 }
        }
    }

    // MARK: Shell

    static func isWordByte(_ c: UInt8) -> Bool {
        if isIdent(c) && c != 36 { return true }
        switch c {
        case 45, 46, 47, 126, 43, 58, 64, 37, 44, 61, 33, 42, 63, 91, 93, 94: return true   // - . / ~ + : @ % , = ! * ? [ ] ^
        default: return false
        }
    }

    mutating func scanShell(from first: Int, unfinished openIn: CodeLexState?, expectsCommand expectsIn: Bool) {
        let keywords = CodeKeywords.shell
        var i = first
        var unfinished = openIn
        var expectsCommand = expectsIn
        while true {
            noteSplit(i, unfinished ?? (expectsCommand ? .normal : CodeLexState(.shellContinued)))
            if i >= n { break }
            if let state = unfinished {
                (i, unfinished) = resume(state, at: i, nestedComments: false)
                if unfinished == nil { expectsCommand = false }
                continue
            }
            let start = i, c = p[i]
            switch c {
            case 10:
                expectsCommand = true
                i += 1
            case 35 where start == 0 || Self.isSpace(p[start - 1]) || p[start - 1] == 10 || p[start - 1] == 59 || p[start - 1] == 40:
                i = lineEnd(i)
                emit(.comment, start, i)
            case 39:
                (i, unfinished) = shellSingleEnd(i + 1)
                emit(.string, start, i)
                if unfinished == nil { expectsCommand = false }
            case 34:
                (i, unfinished) = quotedEnd(i + 1, quote: 34, multiline: true, continuation: true)
                emit(.string, start, i)
                if unfinished == nil { expectsCommand = false }
            case 36:
                if start == 0 || p[start - 1] == 10, Self.isSpace(at(i + 1)) {   // a console prompt
                    i += 1
                    emitPunctuation(from: start, to: i)
                } else {
                    i = variableEnd(i)
                    if at(start + 1) == 40 {   // $(
                        i = start + 2
                        emitPunctuation(from: start, to: i)
                        expectsCommand = true
                    } else if i - start > 1 {
                        emit(.variable, start, i)
                        expectsCommand = false
                    } else {
                        emitPunctuation(from: start, to: i)
                        expectsCommand = false
                    }
                }
            case 96, 59, 124, 38, 40, 123:   // ` ; | & ( {
                i += 1
                emitPunctuation(from: start, to: i)
                let redirect = c == 38 && start > 0 && (p[start - 1] == 62 || p[start - 1] == 60)   // 2>&1
                let brace = c == 123 && !(Self.isSpace(at(i)) || at(i) == 10)   // {a,b} is not a group
                if !redirect, !brace { expectsCommand = true }
            case 92:
                i = min(i + 2, n)
                while i < n, p[i] & 0xC0 == 0x80 { i += 1 }   // the escaped scalar's remaining bytes
            case 32, 9, 13:
                i += 1
            default:
                if Self.isWordByte(c) {
                    i = scanShellWord(start, expectsCommand: &expectsCommand, keywords: keywords)
                } else {
                    i += 1
                    emitPunctuation(from: start, to: i)
                }
            }
            if i == start { i += 1 }
        }
    }

    /// The end of a single-quoted shell string whose body starts at `i`.
    func shellSingleEnd(_ i: Int) -> (end: Int, unfinished: CodeLexState?) {
        var j = i
        while j < limit, p[j] != 39 { j += 1 }
        if j < limit { return (j + 1, nil) }
        return (min(j, n), CodeLexState(.shellSingle))
    }

    /// `$x`, `${x}`, `$1`, `$@`; `$(` is left to the caller (it returns just the `$`).
    func variableEnd(_ i: Int) -> Int {
        let c = at(i + 1)
        if c == 123 {
            var j = i + 2
            let limit = min(n, i + Self.inlineReach)
            while j < limit, p[j] != 125, p[j] != 10 { j += 1 }
            return j < limit && p[j] == 125 ? j + 1 : i + 1
        }
        if Self.isLetter(c) || c == 95 { return identEnd(i + 1) }
        if Self.isDigit(c) || c == 64 || c == 42 || c == 35 || c == 63 || c == 33 || c == 36 || c == 45 { return i + 2 }
        return i + 1
    }

    /// A shell word at `i`: a command, a keyword, an assignment name, a flag or a number. Returns the end.
    mutating func scanShellWord(_ i: Int, expectsCommand: inout Bool, keywords: [String: CodeTokenKind]) -> Int {
        var j = i
        while j < n, Self.isWordByte(p[j]) { j += 1 }
        if expectsCommand, p[i] != 45 {
            // NAME=value: the name is a property and the value is scanned as the words that follow
            var k = i
            while k < j, Self.isIdent(p[k]) { k += 1 }
            if k < j, k > i, p[k] == 61, Self.isIdentStart(p[i]) {
                emit(.property, i, k)
                emitPunctuation(from: k, to: k + 1)
                var v = k + 1
                while v < j, Self.isWordByte(p[v]) { v += 1 }
                return v
            }
            if let kind = lookUp(i, j, keywords) {
                emit(kind, i, j)
                let word = String(decoding: UnsafeBufferPointer(rebasing: p[i..<j]), as: UTF8.self)
                expectsCommand = CodeKeywords.shellKeepsCommand.contains(word)
                return j
            }
            emit(.command, i, j)
            let isWrapper = j - i <= 8 && CodeKeywords.shellWrappers.contains(String(decoding: UnsafeBufferPointer(rebasing: p[i..<j]), as: UTF8.self))
            expectsCommand = isWrapper
            return j
        }
        if p[i] == 45, j - i > 1 {
            emit(.property, i, j)
        } else if Self.isDigit(p[i]) {
            var k = i
            while k < j, Self.isDigit(p[k]) { k += 1 }
            if k == j { emit(.number, i, j) }
        } else if let kind = lookUp(i, j, keywords), kind == .keyword, j - i <= 8 {
            emit(.keyword, i, j)
            let word = String(decoding: UnsafeBufferPointer(rebasing: p[i..<j]), as: UTF8.self)
            expectsCommand = CodeKeywords.shellKeepsCommand.contains(word)
            return j
        }
        expectsCommand = false
        return j
    }

    // MARK: Markdown

    /// A fenced block's token from `from` to `end`. At the end of the text it leaves out the line break the text ends in; at a
    /// checkpoint it does not, so the pieces are the whole token cut at the checkpoint.
    mutating func emitFence(_ from: Int, _ end: Int) {
        emit(.code, from, end == n && end > 0 && p[end - 1] == 10 ? end - 1 : end)
    }

    mutating func scanMarkdown(from first: Int, unfinished openIn: CodeLexState?) {
        var i = first
        var unfinished = openIn
        while true {
            noteSplit(i, unfinished ?? .normal)
            if i >= n { break }
            if let state = unfinished {   // inside a fenced block: the rest of it, to its closing line or the next checkpoint
                let r = fenceEnd(from: i, opener: UInt8(truncatingIfNeeded: state.a), count: Int(state.b))
                emitFence(i, r.end)
                unfinished = r.unfinished
                i = max(r.end, i + 1)
                continue
            }
            let start = i, end = lineEnd(i)
            var s = i
            while s < end, s - start < 3, p[s] == 32 { s += 1 }
            let c = at(s)
            var next = min(end + 1, n)
            if end >= n { next = n }
            if c == 96 || c == 126, runLength(s, c) >= 3 {
                let r = fenceEnd(from: next, opener: c, count: runLength(s, c))
                next = r.end
                unfinished = r.unfinished
                emitFence(s, next)
            } else if c == 35, let level = headingLevel(s), level > 0 {
                emit(.heading, s, end)
            } else if isThematicBreak(s, end) {
                emitPunctuation(from: s, to: end)
            } else if c == 62 {
                emitPunctuation(from: s, to: s + 1)
                scanMarkdownInline(s + 1, end)
            } else if let marker = listMarkerEnd(s, end) {
                emitPunctuation(from: s, to: marker - 1)
                scanMarkdownInline(marker, end)
            } else {
                scanMarkdownInline(s, end)
            }
            i = max(next, start + 1)
        }
    }

    func runLength(_ i: Int, _ c: UInt8) -> Int {
        var j = i
        while j < n, p[j] == c { j += 1 }
        return j - i
    }

    /// 1...6 for `#` runs followed by a space or the end of the line, else nil.
    func headingLevel(_ s: Int) -> Int? {
        let hashes = runLength(s, 35)
        guard hashes <= 6, at(s + hashes) == 32 || at(s + hashes) == 9 || at(s + hashes) == 10 || s + hashes >= n else { return nil }
        return hashes
    }

    func isThematicBreak(_ s: Int, _ end: Int) -> Bool {
        let c = at(s)
        guard c == 45 || c == 42 || c == 95 else { return false }
        var count = 0, j = s
        while j < end {
            if p[j] == c { count += 1 } else if !Self.isSpace(p[j]) { return false }
            j += 1
        }
        return count >= 3
    }

    /// Where the text after a list marker (`-`, `*`, `+`, `1.`, `1)` and one space) starts, nil when `s` has none.
    func listMarkerEnd(_ s: Int, _ end: Int) -> Int? {
        let c = at(s)
        if c == 45 || c == 42 || c == 43, at(s + 1) == 32 { return s + 2 }
        var j = s
        while j < end, Self.isDigit(p[j]), j - s < 9 { j += 1 }
        if j > s, j < end, p[j] == 46 || p[j] == 41, at(j + 1) == 32 { return j + 2 }
        return nil
    }

    /// The offset after the fence that closes one opened with `count` of `opener` (the end of the input if none), and the
    /// fence's state when it has not closed by the next checkpoint or the end of the input.
    func fenceEnd(from lineStart: Int, opener: UInt8, count: Int) -> (end: Int, unfinished: CodeLexState?) {
        var i = lineStart
        while i < limit {
            let end = lineEnd(i)
            var s = i
            while s < end, s - i < 3, p[s] == 32 { s += 1 }
            if at(s) == opener, runLength(s, opener) >= count {
                var k = s + runLength(s, opener)
                while k < end, Self.isSpace(p[k]) { k += 1 }
                if k == end { return (end, nil) }
            }
            i = min(end + 1, n)
        }
        return (min(i, n), CodeLexState(.markdownFence, Int(opener), count))
    }

    static let inlineReach = 400

    /// Inline spans on one line: code, emphasis and links, found within a bounded reach so a line of unmatched
    /// markers stays linear.
    mutating func scanMarkdownInline(_ from: Int, _ end: Int) {
        var j = from
        while j < end {
            let start = j, c = p[j]
            if c == 92 {
                j += 2
            } else if c == 96 {
                let ticks = runLength(j, 96)
                if let close = closingTicks(after: j + ticks, ticks: ticks, end: end) {
                    emit(.code, start, close)
                    j = close
                } else {
                    j += ticks
                }
            } else if c == 42 || c == 95 {
                let run = min(runLength(j, c), 3)
                if let close = emphasisEnd(j, run: run, marker: c, end: end) {
                    emit(.emphasis, start, close)
                    j = close
                } else {
                    j += max(runLength(j, c), 1)
                }
            } else if c == 91 || (c == 33 && at(j + 1) == 91) {
                if let close = linkEnd(j + (c == 33 ? 2 : 1), end: end) {
                    emit(.link, start, close)
                    j = close
                } else {
                    j += 1
                }
            } else {
                j += 1
            }
        }
    }

    func closingTicks(after i: Int, ticks: Int, end: Int) -> Int? {
        var j = i
        let limit = min(end, i + Self.inlineReach)
        while j < limit {
            if p[j] == 96 {
                let run = runLength(j, 96)
                if run == ticks { return j + run }
                j += run
            } else {
                j += 1
            }
        }
        return nil
    }

    func emphasisEnd(_ i: Int, run: Int, marker: UInt8, end: Int) -> Int? {
        let after = i + run
        if after >= end || Self.isSpace(p[after]) { return nil }
        if marker == 95, i > 0, Self.isIdent(p[i - 1]) { return nil }
        var j = after
        let limit = min(end, after + Self.inlineReach)
        while j < limit {
            if p[j] == marker {
                let closeRun = runLength(j, marker)
                if closeRun >= run, !Self.isSpace(p[j - 1]) {
                    if marker != 95 || !Self.isIdent(at(j + run)) { return j + run }
                }
                j += closeRun
            } else if p[j] == 92 {
                j += 2
            } else {
                j += 1
            }
        }
        return nil
    }

    /// The end of `[text](destination)` whose text starts at `i` (after the `[`), nil when it is not a link.
    func linkEnd(_ i: Int, end: Int) -> Int? {
        var j = i
        let limit = min(end, i + Self.inlineReach)
        while j < limit, p[j] != 93 { j += p[j] == 92 ? 2 : 1 }
        guard j < limit, at(j + 1) == 40 else { return nil }
        var k = j + 2
        let closeLimit = min(end, k + Self.inlineReach)
        while k < closeLimit, p[k] != 41 { k += 1 }
        return k < closeLimit ? k + 1 : nil
    }
}
