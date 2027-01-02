import Testing
@testable import MetalUIMarkdown

// Resuming the fence lexer at a line start (`BM-R`, record 487): the state a scan recorded at a line start, handed back with
// the text, gives the tokens a scan from the top gives from there on, for every language, line start and kind of construct
// that runs over a line end. A token that crosses a requested line start is cut there, so every comparison cuts the plain
// scan's tokens at the same offsets.

private let languages: [CodeLanguage] = [.swift, .python, .javascript, .json, .shell, .markdown]

/// `tokens` with every token that crosses one of `offsets` cut there.
func cut(_ tokens: [CodeToken], at offsets: [Int]) -> [CodeToken] {
    var out: [CodeToken] = []
    for token in tokens {
        var from = token.range.lowerBound
        for offset in offsets where offset > from && offset < token.range.upperBound {
            out.append(CodeToken(token.kind, from..<offset, base: token.base))
            from = offset
        }
        out.append(CodeToken(token.kind, from..<token.range.upperBound, base: token.base))
    }
    return out
}

/// The line starts of `code`: the offset after each newline.
func lineStarts(_ code: String) -> [Int] {
    var starts: [Int] = []
    for (offset, byte) in code.utf8.enumerated() where byte == 10 { starts.append(offset + 1) }
    return starts
}

/// Every language on `code`: the scan with a checkpoint at every line start is the plain scan cut there, and every
/// checkpoint resumes to the plain scan's tokens from its offset on.
private func checkResume(_ code: String, _ language: CodeLanguage, punctuation: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
    let starts = lineStarts(code)
    let plain = CodeLexer.lex(code, language: language, punctuation: punctuation)
    let split = CodeLexer.lex(code, language: language, punctuation: punctuation, checkpointsAt: starts)
    #expect(split.tokens == cut(plain.tokens, at: starts), "\(language) split \(code.debugDescription)", sourceLocation: sourceLocation)
    #expect(split.checkpoints.map(\.offset) == starts, "\(language) checkpoints \(code.debugDescription)", sourceLocation: sourceLocation)
    #expect(split.settledThrough == plain.settledThrough, "\(language) settled \(code.debugDescription)", sourceLocation: sourceLocation)
    for checkpoint in split.checkpoints {
        let resumed = CodeLexer.lex(code, language: language, punctuation: punctuation, from: checkpoint.offset, state: checkpoint.state)
        let expected = cut(plain.tokens, at: [checkpoint.offset]).filter { $0.range.lowerBound >= checkpoint.offset }
        #expect(resumed.tokens == expected, "\(language) from \(checkpoint.offset) \(checkpoint.state) \(code.debugDescription)",
                sourceLocation: sourceLocation)
        #expect(resumed.settledThrough == plain.settledThrough || resumed.settledThrough >= checkpoint.offset,
                "\(language) settled from \(checkpoint.offset)", sourceLocation: sourceLocation)
    }
}

/// Text with a construct open across many lines, per language: a block comment (nested in Swift), a multi-line string
/// (Swift with `#` and an interpolation over a line end, Python triple quotes, a continued single-quoted string, a
/// template literal with `${` over lines, shell quotes and a trailing backslash), a Markdown fence. Mutation: any one
/// state kind not recorded (a `nil` for it) or not read back reddens its row.
let spanning: [(CodeLanguage, String)] = [
    (.swift, "let a = 1 /* open\nstill /* nested\nboth */ one */ let b = 2\n// done\n"),
    (.swift, "let s = \"\"\"\nline \\(f(\n  x,\n  y)) end\n\"quoted\" and \\n\n\"\"\"\nlet t = #\"\"\"\nraw \"\"\" \\#(a\n)\n\"\"\"#\nfin"),
    (.swift, "let s = \"\"\"\nA \\(g(\n  \"\"\",\n  1))\nB\n\"\"\"\nlet t = 1\n"),   // quotes inside an interpolation that runs over lines
    (.swift, "let s = #\"\"\"\nA \\#(g(\n  \"\"\"#,\n  1))\n\"\"\"#\nlet t = 1\n"),
    (.swift, "/* never closed\nstill\n"),
    (.swift, "let s = \"\"\"\nnever closed \\(x\n"),
    (.python, "def f():\n    s = '''doc\n    more \\''' still\n    '''\n    t = \"abc\\\nstill the string\" + 'x'\n    return 1\n"),
    (.python, "x = rb'''open\nforever\n"),
    (.javascript, "const t = `a ${ {x: 1}\n.x } b\nc` + 1\n/* c\nd */ let s = 'ab\\\ncd';\nlet u = \"q\\\n"),
    (.javascript, "const t = `a ${\n  `inner`\n} z` + 1\nlet u = 2\n"),   // a template inside an interpolation that runs over lines
    (.javascript, "x = `open ${a\n  b"),
    (.json, "{\n  /* note\n  more */ \"a\": 1,\n  \"b\"\n\n  : 2,\n  \"c\": \"d\\\n\"\n}\n"),
    (.shell, "echo \"a\nb $x\nc\" && echo 'single\nover\nlines' | cat \\\n  -n\nFOO=1 \\\nBAR=2 cmd\n# done\n"),
    (.shell, "sudo \\\n  ls\nif x; then \\\n echo hi; fi\nsay \"never closed\n"),
    (.markdown, "# Title\n\n```swift\nlet x = 1\n\n```\ntext *em* `c`\n~~~~\ntilde\n~~~\n~~~~\nafter\n"),
    (.markdown, "intro\n```\nopen forever\nstill\n"),
    (.markdown, "```\n\n\n```\n- item `code`\n> quote [l](u)\n```")
]

/// Mutation: `noteSplit` recording the state before the construct's pause, or `resume` ignoring the depth, string hashes,
/// quote byte or template depth, fails the row of the construct.
@Test func everyLineStartOfASpanningConstructResumesToThePlainScan() {
    for (language, code) in spanning {
        for punctuation in [false, true] { checkResume(code, language, punctuation: punctuation) }
    }
}

/// The constructs again with a long run of lines inside, as a fence that streams in has, so a checkpoint every 32nd line
/// falls in the middle of one. Mutation: a pause that rescans from the token start (not the line start) reddens the
/// second half of each.
@Test func aConstructLongerThanAChunkResumesInTheMiddle() {
    let body = (0..<70).map { "line \($0) with some text" }.joined(separator: "\n")
    let texts: [(CodeLanguage, String)] = [
        (.swift, "let a = 1 /* \(body)\n */ let b = \"\"\"\n\(body)\n\"\"\" // end\n"),
        (.python, "x = '''\(body)\n''' + 1\n"),
        (.javascript, "x = `\(body)\n` + 1 /* \(body)\n*/\n"),
        (.json, "{ /* \(body)\n*/ \"k\": 1 }\n"),
        (.shell, "echo \"\(body)\n\" 'a\n\(body)\n'\n"),
        (.markdown, "```\n\(body)\n```\ntail *em*\n")
    ]
    for (language, code) in texts {
        let plain = CodeLexer.lex(code, language: language)
        let starts = lineStarts(code).enumerated().filter { ($0.offset + 1).isMultiple(of: 32) }.map(\.element)
        let split = CodeLexer.lex(code, language: language, checkpointsAt: starts)
        #expect(split.tokens == cut(plain.tokens, at: starts), "\(language)")
        #expect(split.checkpoints.count == starts.count, "\(language)")
        for checkpoint in split.checkpoints {
            let resumed = CodeLexer.lex(code, language: language, from: checkpoint.offset, state: checkpoint.state).tokens
            #expect(resumed == cut(plain.tokens, at: [checkpoint.offset]).filter { $0.range.lowerBound >= checkpoint.offset },
                    "\(language) \(checkpoint.offset)")
        }
    }
}

/// The fuzz corpus of `randomTextNeverBreaksAnyLanguage`, every language, with and without punctuation, resumed at every
/// line start. Mutation: the shell state not carrying `expectsCommand` across a trailing backslash reddens shell rows;
/// the markdown fence state dropped reddens markdown rows.
@Test func randomTextResumesAtEveryLineStart() {
    let alphabet = Array("\"'`\\/*#$@{}()[]<>=-+.,:;!?&|~^_ \t\n\n\n\r0123456789eExXbBoOaAfFzZ%é€😀".unicodeScalars)
    var rng = SplitMix(state: 20_261_208)
    for round in 0..<500 {
        let length = Int(rng.next() % 200)
        var scalars = String.UnicodeScalarView()
        for _ in 0..<length { scalars.append(alphabet[Int(rng.next() % UInt64(alphabet.count))]) }
        let code = String(scalars)
        for language in languages {
            checkResume(code, language, punctuation: round.isMultiple(of: 2))
        }
    }
}

/// A text that ends in the middle of a construct or a JSON key waiting for its colon: the plain scan's `settledThrough` is
/// where a token looked ahead to the end, and nothing else. Mutation: the JSON lookahead not recording it fails the first
/// row; recording it for every string fails the second.
@Test func aJSONKeyWaitingForItsColonIsNotSettled() {
    let waiting = CodeLexer.lex("{\"a\": 1,\n \"b\"\n  ", language: .json)
    #expect(waiting.settledThrough == 10, "\(waiting.settledThrough)")
    let settled = CodeLexer.lex("{\"a\": 1,\n \"b\": 2", language: .json)
    #expect(settled.settledThrough == "{\"a\": 1,\n \"b\": 2".utf8.count)
    for language in languages where language != .json {
        #expect(CodeLexer.lex("a \"b\"\n  ", language: language).settledThrough == 8, "\(language)")
    }
}
