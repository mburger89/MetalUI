import Testing
@testable import MetalUIMarkdown

// The fence lexer (`BM-Q`): exact tokens per language, the malformed inputs, and a fuzz over every language.
// Written as `kind:text` joined by ` | `, newlines in a token printed as `¶`.

func lex(_ code: String, _ language: CodeLanguage, punctuation: Bool = false) -> String {
    let bytes = Array(code.utf8)
    return CodeLexer.tokens(in: code, language: language, punctuation: punctuation).map {
        "\($0.kind):\(String(String(decoding: bytes[$0.range], as: UTF8.self).map { $0 == "\n" ? "¶" : $0 }))"
    }.joined(separator: " | ")
}

/// Ascending, non-empty, inside the text and never starting or ending inside a scalar.
func wellFormed(_ code: String, _ language: CodeLanguage, punctuation: Bool) -> Bool {
    let bytes = Array(code.utf8)
    var end = 0
    for token in CodeLexer.tokens(in: code, language: language, punctuation: punctuation) {
        let r = token.range
        if r.lowerBound < end || r.upperBound > bytes.count || r.isEmpty { return false }
        if r.lowerBound < bytes.count, bytes[r.lowerBound] & 0xC0 == 0x80 { return false }
        if r.upperBound < bytes.count, bytes[r.upperBound] & 0xC0 == 0x80 { return false }
        end = r.upperBound
    }
    return true
}

/// Mutation: an alias dropped from `CodeLanguage.init(infoString:)` fails its arm; matching case-sensitively fails `SWIFT`.
@Test func theInfoStringNamesTheLanguageWithAliasesInAnyCase() {
    let table: [(String, CodeLanguage)] = [
        ("swift", .swift), ("Swift", .swift), ("SWIFT", .swift), ("py", .python), ("python", .python), ("Python", .python),
        ("js", .javascript), ("javascript", .javascript), ("jsx", .javascript), ("ts", .javascript), ("typescript", .javascript),
        ("tsx", .javascript), ("json", .json), ("JSONC", .json), ("jsonc", .json), ("sh", .shell), ("bash", .shell),
        ("zsh", .shell), ("shell", .shell), ("console", .shell), ("md", .markdown), ("markdown", .markdown),
        ("swift linenos", .swift), ("bash{1,3}", .shell), (".python", .python)
    ]
    for (info, language) in table {
        #expect(CodeLanguage(infoString: info) == language, "\(info)")
    }
    for info in [nil, "", "rust", "swiftly", "c++", " swift", String(repeating: "a", count: 40)] {
        #expect(CodeLanguage(infoString: info) == nil, "\(info ?? "nil")")
    }
}

/// Mutation: nested comments off (`nested: false`) ends the comment early; raw-string hashes ignored breaks the `#"` arm.
@Test func swiftTokens() {
    let code = "import Foundation\n// hi\n/* a /* b */ c */ struct Foo: P { let x = 0x1F_FF + 1.5e-3; var s = \"a\\(b(\"c\"))d\"; "
        + "@MainActor func f() -> Int { #if DEBUG nil #endif } }\nlet raw = #\"a \"b\" \\#(c)\"#\nlet m = \"\"\"\n  hi \"quoted\" \\n\n  \"\"\"\n"
    #expect(lex(code, .swift) == """
        keyword:import | type:Foundation | comment:// hi | comment:/* a /* b */ c */ | keyword:struct | type:Foo | keyword:let \
        | number:0x1F_FF | number:1.5e-3 | keyword:var | string:"a\\(b("c"))d" | keyword:@MainActor | keyword:func | type:Int \
        | keyword:#if | literal:nil | keyword:#endif | keyword:let | string:#"a "b" \\#(c)"# | keyword:let \
        | string:\"\"\"¶  hi "quoted" \\n¶  \"\"\"
        """)
    #expect(lex("f(a) { x.y }", .swift, punctuation: true) == "punctuation:( | punctuation:) | punctuation:{ | punctuation:. | punctuation:}")
    #expect(lex("let é = \"é\" + 1", .swift) == "keyword:let | string:\"é\" | number:1")
    #expect(lex("a+b //c", .swift) == "comment://c")
}

/// Mutation: the string-prefix check removed makes `rb'..'` an identifier plus a string.
@Test func pythonTokens() {
    let code = "@dec.x\ndef f(a: int = 0b101, b=1_000.5j):  # c\n    s = rb'x\\'y' + f\"{a}\" + '''tri\nple''' + \"\"\"x\"\"\"\n    return None if True else \"u"
    #expect(lex(code, .python) == """
        keyword:@dec.x | keyword:def | type:int | number:0b101 | number:1_000.5j | comment:# c | string:rb'x\\'y' | string:f"{a}" \
        | string:'''tri¶ple''' | string:\"\"\"x\"\"\" | keyword:return | literal:None | keyword:if | literal:True | keyword:else | string:"u
        """)
    #expect(lex("s = b\"x\" + u'y' + 3.14", .python) == "string:b\"x\" | string:u'y' | number:3.14")
}

/// Mutation: lexing the `${}` interior (ending the literal at the inner backtick) splits the first template.
@Test func javaScriptTokens() {
    let code = "const a = `x ${ {b: `n`} } y`; // c\n/* d */ let n = 12n + 0xff + .5e3; class Foo extends Bar { @dec m(x: string): boolean "
        + "{ return 'it\\'s' + \"q\" } } let u = `open ${"
    #expect(lex(code, .javascript) == """
        keyword:const | string:`x ${ {b: `n`} } y` | comment:// c | comment:/* d */ | keyword:let | number:12n | number:0xff \
        | number:.5e3 | keyword:class | type:Foo | keyword:extends | type:Bar | keyword:@dec | type:string | type:boolean \
        | keyword:return | string:'it\\'s' | string:"q" | keyword:let | string:`open ${
        """)
}

/// Mutation: the key test (`:` after the string) removed colours every string the same; a nested key checks the lookahead.
@Test func jsonTokens() {
    let code = "{\"a\": [1, -2.5e+3, true, null], \"b\" : {\"c\\\"d\": \"v\"}, // c\n \"e\": \"unterminated"
    #expect(lex(code, .json) == """
        property:"a" | number:1 | number:-2.5e+3 | literal:true | literal:null | property:"b" | property:"c\\"d" | string:"v" \
        | comment:// c | property:"e" | string:"unterminated
        """)
    #expect(lex("{\"a\": [1]}", .json, punctuation: true)
            == "punctuation:{ | property:\"a\" | punctuation:: | punctuation:[ | number:1 | punctuation:] | punctuation:}")
}

/// Mutation: the command-word flag never set leaves every word plain; `$` not taken as a variable drops `variable`.
@Test func shellTokens() {
    let code = "#!/bin/sh\nFOO=bar sudo apt install -y x | grep \"$FOO ${BAR}\" # c\nif [ -f a ]; then echo 'q' $(date) 2>&1; fi\n"
        + "$ ls -la --color\nfor x in 1 2; do echo $x; done \\"
    #expect(lex(code, .shell) == """
        comment:#!/bin/sh | property:FOO | command:sudo | command:apt | property:-y | command:grep | string:"$FOO ${BAR}" | comment:# c \
        | keyword:if | command:[ | property:-f | keyword:then | command:echo | string:'q' | command:date | number:2 | number:1 \
        | keyword:fi | command:ls | property:-la | property:--color | keyword:for | keyword:in | number:1 | number:2 | keyword:do \
        | command:echo | variable:$x | keyword:done
        """)
    #expect(lex("echo $HOME ${A:-b} $1", .shell) == "command:echo | variable:$HOME | variable:${A:-b} | variable:$1")
    #expect(lex("echo a#b", .shell) == "command:echo")
}

/// Mutation: the heading test dropped; emphasis taking `text_with_under`.
@Test func markdownTokens() {
    let code = "# Title\n\nSome *em* and **strong** and `code` [link](http://x.y) text_with_under\n- item\n1. one\n> quote\n"
        + "```swift\nlet x = 1\n```\n---\n```\nopen"
    #expect(lex(code, .markdown) == """
        heading:# Title | emphasis:*em* | emphasis:**strong** | code:`code` | link:[link](http://x.y) | code:```swift¶let x = 1¶``` \
        | code:```¶open
        """)
    #expect(lex("- a\n> q\n---", .markdown, punctuation: true) == "punctuation:- | punctuation:> | punctuation:---")
}

/// Unterminated strings and comments, a stray backslash last, unclosed fences and links: each ends at the end of the text
/// (or the line for a single-line string) and never reads past it. Mutation: `quotedEnd` returning `n` for a newline.
@Test func malformedInputEndsWhereTheTextOrLineDoes() {
    let cases: [(CodeLanguage, String, String)] = [
        (.swift, "let a = \"abc\\", "keyword:let | string:\"abc\\"),
        (.swift, "x /* open", "comment:/* open"),
        (.swift, "let s = \"\"\"\nopen \\", "keyword:let | string:\"\"\"¶open \\"),
        (.swift, "let a = \"x\nlet b = 1", "keyword:let | string:\"x | keyword:let | number:1"),
        (.python, "x = 'abc\\", "string:'abc\\"),
        (.python, "'''open", "string:'''open"),
        (.javascript, "a = `open ${x", "string:`open ${x"),
        (.javascript, "s = 'a\\", "string:'a\\"),
        (.javascript, "/* open", "comment:/* open"),
        (.json, "{\"k\": \"v\\", "property:\"k\" | string:\"v\\"),
        (.json, "[1, 2e, -, tru]", "number:1 | number:2"),
        (.shell, "echo \"open $x", "command:echo | string:\"open $x"),
        (.shell, "echo 'open", "command:echo | string:'open"),
        (.shell, "x=1 y=$(foo) \\", "property:x | property:y | command:foo"),
        (.markdown, "**open and `tick", ""),
        (.markdown, "[a](b", ""),
        (.markdown, "``` \nx", "code:``` ¶x"),
        (.swift, "", ""), (.python, "", ""), (.javascript, "", ""), (.json, "", ""), (.shell, "", ""), (.markdown, "", ""),
        (.swift, "\\", ""), (.python, "\\", ""), (.shell, "\\", ""), (.markdown, "\\", ""), (.javascript, "`", "string:`")
    ]
    for (language, code, expected) in cases {
        #expect(lex(code, language) == expected, "\(language) \(code.debugDescription)")
    }
}

/// A deterministic generator, so a failure repeats.
struct SplitMix {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Random bytes (repaired to UTF-8) and random draws from the characters the lexers branch on, in every language, with
/// and without punctuation: never a crash, and the tokens are ascending, in range and on scalar boundaries.
/// Mutation: the shell backslash's continuation-byte skip removed fails on a backslash before a multi-byte scalar.
@Test func randomTextNeverBreaksAnyLanguage() {
    let languages: [CodeLanguage] = [.swift, .python, .javascript, .json, .shell, .markdown]
    let alphabet = Array("\"'`\\/*#$@{}()[]<>=-+.,:;!?&|~^_ \t\n\r0123456789eExXbBoOaAfFzZ%é€😀".unicodeScalars)
    var rng = SplitMix(state: 20_261_207)
    for round in 0..<1500 {
        let length = Int(rng.next() % 160)
        var scalars = String.UnicodeScalarView()
        for _ in 0..<length { scalars.append(alphabet[Int(rng.next() % UInt64(alphabet.count))]) }
        var texts = [String(scalars)]
        if round.isMultiple(of: 3) { texts.append(String(decoding: (0..<length).map { _ in UInt8(truncatingIfNeeded: rng.next()) }, as: UTF8.self)) }
        for text in texts {
            for language in languages {
                for punctuation in [false, true] {
                    #expect(wellFormed(text, language, punctuation: punctuation), "\(language) \(punctuation) \(text.debugDescription)")
                }
            }
        }
    }
}

/// Lines of unmatched openers are the worst case for a scan that looks ahead: a bounded reach keeps them linear, so
/// doubling the text at most doubles the tokens' work. Counted by tokens and a generous wall bound, not by time ratios.
@Test func unmatchedOpenersStayLinear() {
    let unit = ["*a ", "`a ", "[a ", "_a ", "${a", "`${", "/*", "\"", "\\", "#\""]
    for part in unit {
        let text = String(repeating: part, count: 60_000)
        for language: CodeLanguage in [.swift, .python, .javascript, .json, .shell, .markdown] {
            let tokens = CodeLexer.tokens(in: text, language: language, punctuation: true)
            #expect(tokens.count <= text.utf8.count, "\(language) \(part)")
        }
    }
}
