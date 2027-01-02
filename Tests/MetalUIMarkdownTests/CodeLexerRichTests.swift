import Testing
@testable import MetalUIMarkdown

// The richer token kinds (`BM-X`). The parity samples and their expected tokens are the Bismuth phone app's
// `CodeColoursTests.swift` (commit f7a894f), so both devices colour alike; each runs with every option on, as a
// palette with every new style does.

private let everything = CodeRichOptions(values: true, escapes: true, plainMembers: true)

private func rich(_ code: String, _ language: CodeLanguage, _ options: CodeRichOptions = everything) -> [String] {
    let bytes = Array(code.utf8)
    return CodeLexer.lexRich(code, language: language, options: options).tokens.map {
        "\($0.kind) \(String(decoding: bytes[$0.range], as: UTF8.self))"
    }
}

private let reverse = #"""
def reverse_string(s):
    """
    Reverses a given string.
    """
    return s[::-1]

# Example usage
if __name__ == "__main__":
    test_strings = ["hello", "python"]
    for s in test_strings:
        print(f"{s} -> {reverse_string(s)}")
"""#

private let swiftSample = #"""
@MainActor func load<T: Decodable>(_ type: T.Type, from data: Data = Data(), retries: Int = MAX_TRIES) throws -> [T] {
    let list: Array<Int> = [-1, 2]
    for i in 0..<list.count where i != 0 { self.log("\(i): \(name(of: ["a)": i]))\n") }
    return try super.decode(type, from: data)
}
"""#

private let javascriptSample = #"""
export function greet(name, { a, b } = {}, ...rest) {
  const s = `hi ${name.toUpperCase()} ${a > 0 ? `x${b}y` : "}"}\n`;
  return this.items.map((x) => x * 2);
}
class A extends B { constructor(id) { super(id); } }
"""#

private let shellSample = #"""
NAME=x && echo "hi ${NAME}, $1 $(date) \$5" | grep -v 'a' > out.txt; cat <<EOF
"""#

private let jsonSample = #"{"a\u00e9👋": [-1.5e3, "b\n"]}"#

/// Mutation: a dunder or a decorator lexed as the plain scan does it; f-string values not opened; `{{` opening one.
@Test func theUsersPythonSample() {
    let wanted = [
        "keyword def", "function reverse_string", "parameter s",
        "string \"\"\"\n    Reverses a given string.\n    \"\"\"",
        "keyword return", "operator -", "number 1",
        "comment # Example usage",
        "keyword if", "selfReference __name__", "operator ==", "string \"__main__\"",
        "operator =", "string \"hello\"", "string \"python\"",
        "keyword for", "keyword in",
        "function print", "string f\"", "interpolation {", "interpolation }", "string  -> ", "interpolation {",
        "function reverse_string", "interpolation }", "string \""]
    #expect(rich(reverse, .python) == wanted)
}

@Test func theSwiftSample() {
    #expect(rich(swiftSample, .swift) == [
        "decorator @MainActor", "keyword func", "function load", "operator <", "type Decodable", "operator >",
        "parameter type", "type Type", "parameter from", "parameter data", "type Data", "operator =",
        "type Data", "parameter retries", "type Int", "operator =", "constant MAX_TRIES", "keyword throws",
        "operator ->",
        "keyword let", "type Array", "operator <", "type Int", "operator >", "operator =", "operator -",
        "number 1", "number 2",
        "keyword for", "keyword in", "number 0", "operator ..<", "keyword where", "operator !=", "number 0",
        "selfReference self", "function log", "string \"", "interpolation \\(", "interpolation )", "string : ",
        "interpolation \\(", "function name", "string \"a)\"", "interpolation )", "escape \\n", "string \"",
        "keyword return", "keyword try", "selfReference super", "function decode"])
}

/// Mutation: `listNext` set after `.init`, angles not counted, a default value still naming.
@Test func swiftDeclarations() {
    #expect(rich("init?(_ jar: Jar)", .swift) == ["keyword init", "operator ?", "parameter jar", "type Jar"])
    #expect(rich("subscript(i: Int) -> Int", .swift)
        == ["keyword subscript", "parameter i", "type Int", "operator ->", "type Int"])
    #expect(rich("func f(\n  a: [String: Int],\n  b: Dictionary<String, Int>,\n  c: (Int, Int) = (1, 2)\n)", .swift)
        .filter { $0.hasPrefix("parameter") } == ["parameter a", "parameter b", "parameter c"])
    // A call is not a declaration.
    #expect(rich("self.init(from: x); Jar(name: y)", .swift) == ["selfReference self", "function init", "type Jar"])
    #expect(rich("if (a) { f (b) }", .swift) == ["keyword if"])
}

/// A word right after one dot is a member, whatever it is called. Mutation: the member test removed; `...` counted.
@Test func members() {
    #expect(rich("map.get(k); p.catch(f).delete(x); obj.default; a.this.null", .javascript)
        == ["function get", "function catch", "function delete"])
    #expect(rich("f(...this.a, ...new B())", .javascript)
        == ["function f", "operator ...", "selfReference this", "operator ...", "keyword new", "function B"])
    #expect(rich("x = .default; x.init(a); Jar.self; .some(y); for i in 0..<self.n {}", .swift) == [
        "operator =", "function init", "type Jar", "selfReference self", "function some", "keyword for",
        "keyword in", "number 0", "operator ..<", "selfReference self"])
    #expect(rich("a...import\nb..<in", .swift) == ["operator ...", "keyword import", "operator ..<", "keyword in"])
    #expect(rich("from . import x\nre.match(s).if_.in\nm.def f(a)\no.__doc__", .python) == [
        "keyword from", "keyword import", "function match", "function f", "selfReference __doc__"])
    #expect(rich("a.Jar.MAX_SIZE; np.int(2)", .python) == ["type Jar", "constant MAX_SIZE", "type int", "number 2"])
}

@Test func pythonNames() {
    #expect(rich("class Jar(Base):\n    def __init__(self, *args, n: int = 2, **kw) -> None:\n        cls.x = __doc__",
                 .python) == [
        "keyword class", "type Jar", "type Base", "keyword def", "function __init__", "selfReference self", "operator *",
        "parameter args", "parameter n", "type int", "operator =", "number 2", "operator **", "parameter kw",
        "operator ->", "literal None", "selfReference cls", "operator =", "selfReference __doc__"])
    #expect(rich("f(a, sep=\"\",\n  end = x)\ny, z = g(b == 1)", .python) == [
        "function f", "parameter sep", "operator =", "string \"\"", "parameter end", "operator =",
        "operator =", "function g", "operator ==", "number 1"])
    #expect(rich("a // -b ** 2 != MAX_SIZE + X", .python)
        == ["operator //", "operator -", "operator **", "number 2", "operator !=", "constant MAX_SIZE", "operator +"])
}

/// Mutation: the format colon ignored, `{{` opening a value, an r-string taking escapes.
@Test func pythonStrings() {
    #expect(rich(#"f"{{a}} {d["k}"]:>{w}.2f} \n""#, .python) == [
        "string f\"{{a}} ", "interpolation {", "string \"k}\"", "string :>", "interpolation {",
        "interpolation }", "string .2f", "interpolation }", "string  ", "escape \\n", "string \""])
    #expect(rich(#"r"\n {a}" "{a}\x41\u00e9" rf"\d{a}""#, .python) == [
        #"string r"\n {a}""#, "string \"{a}", #"escape \x41"#, #"escape \u00e9"#, "string \"",
        #"string rf"\d"#, "interpolation {", "interpolation }", "string \""])
    #expect(rich("f\"\"\"\n{ {'a': 1}\n}\"\"\"", .python)
        == ["string f\"\"\"\n", "interpolation {", "string 'a'", "number 1", "interpolation }", "string \"\"\""])
}

@Test func theJavaScriptSample() {
    #expect(rich(javascriptSample, .javascript) == [
        "keyword export", "keyword function", "function greet", "parameter name", "operator =",
        "operator ...", "parameter rest",
        "keyword const", "operator =", "string `hi ", "interpolation ${", "function toUpperCase",
        "interpolation }", "string  ", "interpolation ${", "operator >", "number 0", "operator ?",
        "string `x", "interpolation ${", "interpolation }", "string y`", "string \"}\"", "interpolation }",
        "escape \\n", "string `",
        "keyword return", "selfReference this", "function map", "operator =>", "operator *", "number 2",
        "keyword class", "keyword extends", "function constructor", "parameter id",
        "selfReference super"])
    #expect(rich("\"${a}\" obj.get(1)", .javascript) == ["string \"${a}\"", "function get", "number 1"])
}

/// Mutation: the shell string left whole; `=` no operator; `&&` cut in two.
@Test func theShellSample() {
    #expect(rich(shellSample, .shell) == [
        "property NAME", "operator =", "operator &&", "command echo", "string \"hi ", "variable ${NAME}",
        "string , ", "variable $1", "string  $(date) ", "escape \\$", "string 5\"", "operator |",
        "command grep", "property -v", "string 'a'", "operator >", "operator ;", "command cat", "operator <<"])
}

@Test func whatNeverEnds() {
    #expect(rich("f\"{a", .python) == ["string f\"", "interpolation {"])
    #expect(rich("f\"{a\nb = 1", .python) == ["string f\"", "interpolation {", "operator =", "number 1"])
    #expect(rich("\"\\(a(", .swift) == ["string \"", "interpolation \\(", "function a"])
    #expect(rich("def f(a, b", .python) == ["keyword def", "function f", "parameter a", "parameter b"])
    #expect(rich("func f(a: Int,\n b", .swift).last == "parameter b")
}

/// With `values` and `escapes` off a string is one token with the extent the plain scan gives it; with only `escapes` it
/// is cut at its escapes and nowhere else. Mutation: the value scan used with `values` off; `\(` taken for an escape.
@Test func aStringIsCutOnlyWhereAsked() {
    let none = CodeRichOptions()
    #expect(rich("f\"{d[\"k\"]}\"", .python, none) == ["string f\"{d[\"", "string \"]}\""])
    #expect(rich("\"a \\(b(\"c\")) d\"", .swift, none) == ["string \"a \\(b(\"c\")) d\""])
    #expect(rich("`x ${a} y`", .javascript, none) == ["string `x ${a} y`"])
    #expect(rich("echo \"a $x \\$\"", .shell, none) == ["command echo", "string \"a $x \\$\""])
    let escapes = CodeRichOptions(escapes: true)
    #expect(rich("\"a \\(b) \\n\"", .swift, escapes) == ["string \"a \\(b) ", "escape \\n", "string \""])
    #expect(rich("r'\\n' '\\n'", .python, escapes) == ["string r'\\n'", "string '", "escape \\n", "string '"])
    #expect(rich("echo \"$x \\$\" '\\n'", .shell, escapes)
        == ["command echo", "string \"$x ", "escape \\$", "string \"", "string '\\n'"])
    #expect(rich("#\"a \\n \\#n\"#", .swift, escapes) == ["string #\"a \\n ", "escape \\#n", "string \"#"])
    // A word after a quoted string is not at a command's place.
    for options in [none, everything] {
        #expect(rich("a 'b' c \"d\" e", .shell, options) == ["command a", "string 'b'", "string \"d\""])
    }
}

/// A reply streams in: every beginning of each sample is well formed. Mutation: a range past the text, or tokens out of
/// order.
@Test func everyBeginningOfASampleIsWellFormed() {
    let samples: [(String, CodeLanguage)] = [
        (reverse, .python), (swiftSample, .swift), (javascriptSample, .javascript), (shellSample, .shell),
        (jsonSample, .json), (##"#"a \#(b) \#n é"# f"{é:>{w}}" `é${`${"##, .swift), (#"f"{é:>{w}}" rb'\x4"#, .python)]
    for (code, language) in samples {
        var prefix = ""
        for scalar in code.unicodeScalars {
            prefix.unicodeScalars.append(scalar)
            #expect(richWellFormed(prefix, language, everything), "\(language) \(prefix.debugDescription)")
        }
    }
}

private func richWellFormed(_ code: String, _ language: CodeLanguage, _ options: CodeRichOptions) -> Bool {
    let bytes = Array(code.utf8)
    var end = 0
    for token in CodeLexer.lexRich(code, language: language, options: options).tokens {
        let r = token.range
        if r.lowerBound < end || r.upperBound > bytes.count || r.isEmpty { return false }
        if r.lowerBound < bytes.count, bytes[r.lowerBound] & 0xC0 == 0x80 { return false }
        if r.upperBound < bytes.count, bytes[r.upperBound] & 0xC0 == 0x80 { return false }
        end = r.upperBound
    }
    return true
}

private let optionSets: [CodeRichOptions] = [
    everything, CodeRichOptions(punctuation: true, values: true, escapes: true, plainMembers: true), CodeRichOptions(),
    CodeRichOptions(punctuation: true, escapes: true), CodeRichOptions(values: true)
]

/// Random text made of the marks the rich scan branches on. Mutation: a scan that does not advance, or reads past the end.
@Test func randomTextNeverBreaksTheRichScan() {
    let pieces = ["\"", "'", "`", "\\", "/*", "*/", "//", "#", "\"\"\"", "'''", "${", "$(", "{", "}", "(", ")", "[", "]",
                  "<", ">", "\n", "\r\n", " ", "a", "1", ".", "é", "😀", "=", "@", "f\"", "$", ":", ",", "def ", "func ",
                  "\\(", "self", "init", "__x__", "MAX"]
    var rng = SplitMix(state: 20_270_101)
    let languages: [CodeLanguage] = [.swift, .python, .javascript, .json, .shell, .markdown]
    for round in 0..<1500 {
        var code = ""
        for _ in 0..<Int(rng.next() % 30) { code += pieces[Int(rng.next() % UInt64(pieces.count))] }
        let language = languages[round % 6]
        for options in optionSets { #expect(richWellFormed(code, language, options), "\(language) \(code.debugDescription)") }
    }
}

/// Twenty thousand bytes made to nest without end: linear (a wall bound), and past 32 levels a mark is text while what is
/// closed again is still counted. Mutation: the depth cap removed (the level stack grows with the input), `unseen` not
/// counted.
@Test func deepNestingStaysQuickAndCapped() {
    let pieces = ["f\"{", "\"\\(", "`${", "(", "{", "[", "def f(", "func f(<", "a(b=", "#\"\\#(", "\"$x", "${",
                  ")", "}", "f'{x:{"]
    let clock = ContinuousClock()
    let started = clock.now
    for piece in pieces {
        let code = String(repeating: piece, count: 20_000 / piece.utf8.count)
        for language: CodeLanguage in [.swift, .python, .javascript, .json, .shell] {
            _ = CodeLexer.lexRich(code, language: language, options: everything)
        }
    }
    #expect(clock.now - started < .seconds(30))
    let open = String(repeating: "(\n", count: 100)
    let held = CodeLexer.lexRich(open, language: .python, options: everything, checkpointsAt: [open.utf8.count]).checkpoints
    #expect(held.first?.state.levels.count == 32 && held.first?.state.unseen == 68, "\(held)")
    let deep = String(repeating: "(", count: 100) + String(repeating: ")", count: 100) + " f\"{a}\""
    #expect(rich(deep, .python) == ["string f\"", "interpolation {", "interpolation }", "string \""])
}

// MARK: Resuming

private func checkRichResume(_ code: String, _ language: CodeLanguage, _ options: CodeRichOptions, every: Int = 1,
                             sourceLocation: SourceLocation = #_sourceLocation) {
    let starts = lineStarts(code).enumerated().filter { ($0.offset + 1).isMultiple(of: every) }.map(\.element)
    let plain = CodeLexer.lexRich(code, language: language, options: options)
    let split = CodeLexer.lexRich(code, language: language, options: options, checkpointsAt: starts)
    #expect(split.tokens.map(\.spelled) == cut(plain.tokens, at: starts).map(\.spelled),
            "\(language) split \(code.debugDescription)", sourceLocation: sourceLocation)
    #expect(split.checkpoints.map(\.offset) == starts, "\(language) checkpoints", sourceLocation: sourceLocation)
    for checkpoint in split.checkpoints {
        let resumed = CodeLexer.lexRich(code, language: language, options: options, from: checkpoint.offset,
                                        state: checkpoint.state)
        let expected = cut(plain.tokens, at: [checkpoint.offset]).filter { $0.range.lowerBound >= checkpoint.offset }
        #expect(resumed.tokens.map(\.spelled) == expected.map(\.spelled),
                "\(language) from \(checkpoint.offset) \(checkpoint.state) \(code.debugDescription)", sourceLocation: sourceLocation)
    }
}

extension CodeToken {
    fileprivate var spelled: String { "\(kind) \(base.map { "\($0)" } ?? "-") \(range)" }
}

/// Constructs of the richer scan that run over line ends. Mutation: any one field of `CodeRichState` not recorded or not
/// read back (levels, unseen, the open string's form, declaring, the list to come, the last byte, the command place)
/// reddens its row.
private let richSpanning: [(CodeLanguage, String)] = [
    (.python, "f\"\"\"a {x\n + y:>{\nw}\n} b \\n {{\n}} \"\"\"\nz = 1\n"),
    (.python, "def\nname\n(\na,\nb: int\n=\n2,\n*rest\n) -> None:\n    g(\n    k=1,\n    j\n    =2)\n"),
    (.python, "f'x \\\n {a} y' + r'\\\nraw' + 'q\\\nz'\n"),
    (.python, String(repeating: "(\n", count: 40) + "def f(a,\n" + String(repeating: ")\n", count: 40) + "x = f\"{a}\"\n"),
    (.swift, "func\nload<T:\n P>(\nfrom x: Int = (1,\n 2),\n y: [K:\n V]\n)\nlet s = \"\"\"\nv \\(a(\nb: \"\"\"\n\\(c)\n\"\"\",\nd)) \\n\n\"\"\"\nx.\ninit(\nz)\n"),
    (.swift, "let s = #\"\"\"\n\\#(a) \\n \\#n\n\"\"\"#\n/* c\n(\n */ f(x)\n"),
    (.swift, "let t = \"a \\(\n) b\"\nlet u = 2\n"),   // a value a line end closes
    (.javascript, "const t = `a ${\n  `in ${\n x\n } ner`\n + { y: 1 }\n} z\\n`\nfunction\nf(\n a,\n b = `q`\n) {}\nclass A {\n constructor(\n id\n ) {} }\n"),
    (.javascript, "x = 'a\\\nb' /* c\n d */ + \"e\\\n f\"\nm.\nthen(x)\n"),
    (.json, "{ /* note\n more */ \"a\\n\": -1,\n \"b\"\n\n : \"c\\t\" }\n"),
    (.shell, "echo \"a ${b}\n$c \\$ $(date)\n\" && echo 'd\ne' | cat \\\n  -n\nFOO=1 \\\nBAR=2 cmd\n"),
    (.shell, "sudo \\\n ls\nx=\"$y\\\nz\"\nsay \"never $closed\n"),
    (.python, "x = r'a\\\nb\\n' + 'q\\\nc\\n'\n"),   // a continued r-string takes no escape after the break
    (.shell, "echo \"a\n$b\" tail \"c\" end\necho 'd\ne' f\n"),   // a word after a string that ran over lines
    (.markdown, "```swift\nlet x = 1\n\n```\ntext *em*\n~~~\nopen\n")
]

@Test func everyLineStartOfARichConstructResumesToTheWholeScan() {
    for (language, code) in richSpanning {
        for options in optionSets { checkRichResume(code, language, options) }
    }
    // The plain scan's own spanning constructs, through the rich scanner.
    for (language, code) in spanning {
        for options in optionSets { checkRichResume(code, language, options) }
    }
}

/// The rich fuzz, resumed at every line start.
@Test func randomTextResumesTheRichScan() {
    let pieces = ["\"", "'", "`", "\\", "/*", "*/", "#", "\"\"\"", "${", "{", "}", "(", ")", "[", "]", "<", ">", "\n", "\n",
                  "\n", "\r\n", " ", "a", "1", ".", "é", "=", "@", "f\"", "$", ":", ",", "def ", "func ", "\\(", "self",
                  "init", "constructor", "|", ";", "-", "?"]
    var rng = SplitMix(state: 20_270_102)
    let languages: [CodeLanguage] = [.swift, .python, .javascript, .json, .shell, .markdown]
    for round in 0..<1200 {
        var code = ""
        for _ in 0..<Int(rng.next() % 50) { code += pieces[Int(rng.next() % UInt64(pieces.count))] }
        checkRichResume(code, languages[round % 6], optionSets[(round / 6) % optionSets.count])
    }
}
