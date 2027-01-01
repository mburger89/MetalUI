import Foundation
import MetalUI
import Testing

// A palette that sets none of the `BM-X` token styles draws master's runs, byte for byte (`BM-X`). The literals below were
// recorded by running this file on master (`959bfd4e`) before the lexer changed: per fixture, the run count and an
// FNV-1a hash of every run (field, byte range) of every prefix of the code, once with every master field its own colour
// (`punctuation` included) and once with the default palette.

private let goldenFixtures: [(String, String)] = [
    ("swift", "import Foundation\n// hi\n/* a /* b */ c */ struct Foo: P { let x = 0x1F_FF + 1.5e-3; var s = \"a\\(b(\"c\"))d\"; @MainActor func f() -> Int { #if DEBUG nil #endif } }\nlet raw = #\"a \"b\" \\#(c)\"#\nlet m = \"\"\"\n  hi \"quoted\" \\n\n  \"\"\"\n"),
    ("swift", "// é\nstruct Ünï { let s = \"é€\\(1)\" /* 😀 */ }\nfunc Foo(self: Int) { x.default(); a.self; .init(); self.x.catch }\n@a.b var MAX_SIZE = super.y"),
    ("swift", "@MainActor func load<T: Decodable>(_ type: T.Type, from data: Data = Data(), retries: Int = MAX_TRIES) throws -> [T] {\n    let list: Array<Int> = [-1, 2]\n    for i in 0..<list.count where i != 0 { self.log(\"\\(i): \\(name(of: [\"a)\": i]))\\n\") }\n    return try super.decode(type, from: data)\n}"),
    ("python", "@dec.x\ndef f(a: int = 0b101, b=1_000.5j):  # c\n    s = rb'x\\'y' + f\"{a}\" + '''tri\nple''' + \"\"\"x\"\"\"\n    return None if True else \"u"),
    ("python", "def reverse_string(s):\n    \"\"\"\n    Reverses a given string.\n    \"\"\"\n    return s[::-1]\n\n# Example usage\nif __name__ == \"__main__\":\n    test_strings = [\"hello\", \"python\"]\n    for s in test_strings:\n        print(f\"{s} -> {reverse_string(s)}\")"),
    ("python", "f\"{{a}} {d[\"k}\"]:>{w}.2f} \\n\" r\"\\n {a}\" \"{a}\\x41\\u00e9\" rf\"\\d{a}\"\nf\"\"\"\n{ {'a': 1}\n}\"\"\"\nclass Jar(Base):\n    def __init__(self, *args, n: int = 2, **kw) -> None:\n        cls.x = __doc__; super().y\n"),
    ("ts", "const a = `x ${ {b: `n`} } y`; // c\n/* d */ let n = 12n + 0xff + .5e3; class Foo extends Bar { @dec m(x: string): boolean { return 'it\\'s' + \"q\" } } let u = `open ${"),
    ("js", "export function greet(name, { a, b } = {}, ...rest) {\n  const s = `hi ${name.toUpperCase()} ${a > 0 ? `x${b}y` : \"}\"}\\n`;\n  return this.items.map((x) => x * 2);\n}\nclass A extends B { constructor(id) { super(id); } }\nmap.get(k); p.catch(f).delete(x); obj.default; a.this.null"),
    ("json", "{\"a\": [1, -2.5e+3, true, null], \"b\" : {\"c\\\"d\": \"v\"}, // c\n \"e\\n\": \"unterminated"),
    ("shell", "#!/bin/sh\nFOO=bar sudo apt install -y x | grep \"$FOO ${BAR}\" # c\nif [ -f a ]; then echo 'q' $(date) 2>&1; fi\n$ ls -la --color\nfor x in 1 2; do echo $x; done \\"),
    ("zsh", "NAME=x && echo \"hi ${NAME}, $1 $(date) \\$5\" | grep -v 'a' > out.txt; cat <<EOF\necho \"a\nb $x\nc\" \\\n -n"),
    ("markdown", "# Title\n\nSome *em* and **strong** and `code` [link](http://x.y) text_with_under\n- item\n1. one\n> quote\n```swift\nlet x = 1\n```\n---\n```\nopen")
]

private func fields(_ palette: inout BasicCodeHighlighter.Palette) -> [CodeStyle] {
    var styles: [CodeStyle] = []
    for value in 1...14 { styles.append(CodeStyle(foreground: Color(hex: UInt32(value)))) }
    palette.keyword = styles[0]; palette.type = styles[1]; palette.string = styles[2]; palette.number = styles[3]
    palette.comment = styles[4]; palette.literal = styles[5]; palette.property = styles[6]; palette.punctuation = styles[7]
    palette.variable = styles[8]; palette.command = styles[9]; palette.heading = styles[10]; palette.emphasis = styles[11]
    palette.inlineCode = styles[12]; palette.link = styles[13]
    return styles
}

private struct Digest: CustomStringConvertible {
    var runs = 0
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    var description: String { "(\(runs), 0x\(String(hash, radix: 16)))" }
    mutating func mix(_ value: Int) { hash = (hash ^ UInt64(truncatingIfNeeded: value)) &* 0x100_0000_01b3 }
}

/// Every prefix of `code` through `highlighter`; `styles` names a run's field by its position.
private func digest(_ code: String, _ language: String, _ highlighter: BasicCodeHighlighter, styles: [CodeStyle]) -> Digest {
    var out = Digest()
    var prefix = ""
    for scalar in code.unicodeScalars {
        prefix.unicodeScalars.append(scalar)
        let runs = highlighter.highlight(code: prefix, language: language, isClosed: false)
        out.runs += runs.count
        out.mix(runs.count)
        for run in runs {
            out.mix(styles.firstIndex(of: run.style) ?? -1)
            out.mix(run.range.lowerBound)
            out.mix(run.range.upperBound)
        }
    }
    return out
}

private func goldenDigests() -> [(Digest, Digest)] {
    var marked = BasicCodeHighlighter.Palette()
    let styles = fields(&marked)
    let all = BasicCodeHighlighter(palette: marked), standard = BasicCodeHighlighter()
    let p = BasicCodeHighlighter.Palette.default
    let standardStyles = [p.keyword, p.type, p.string, p.number, p.comment, p.literal, p.property, p.punctuation, p.variable,
                          p.command, p.heading, p.emphasis, p.inlineCode, p.link].map { $0 ?? CodeStyle(foreground: .clear) }
    return goldenFixtures.map { language, code in
        (digest(code, language, all, styles: styles), digest(code, language, standard, styles: standardStyles))
    }
}

private let masterDigests: [(Int, UInt64, Int, UInt64)] = [
    (4140, 0x43d06c079c5312a1, 2613, 0xbc04b7cee9451bd9),
    (2361, 0x2be96342a7152d3b, 1226, 0x71b2057fd6c6db86),
    (8774, 0x3c3d90a9491bf3cc, 3492, 0x729a2f02c9851019),
    (1841, 0x6635ee210dc19674, 959, 0xc015edebdb2adede),
    (2926, 0x37d859d5c1dcbfb7, 1510, 0xb4771517d8fb2030),
    (2669, 0xf16f1ab26be0dec0, 1604, 0x718209f4fef7c4c4),
    (2718, 0xc71d89098e06224e, 1630, 0xba676df90debae87),
    (6472, 0x6b1cc9a169ef9bd5, 1770, 0x20a4ac6d2f251601),
    (1208, 0x83c3c4ee87184163, 503, 0x3b7e1f5f30c92ca8),
    (2746, 0x4449bb3f5263d4b5, 2030, 0xce1060c60a838f91),
    (957, 0xbc34e1bbb87f3e20, 492, 0x399670ff632410d1),
    (727, 0x63527cd4ca8dfcc0, 570, 0x4383382e8dfa07ac)
]

/// Mutation: any new style defaulting to non-nil, or the plain path taking one rich rule (a member word left plain, a
/// `super` in Python coloured, a shell variable split out of its string), moves a hash.
@Test func aPaletteWithNoNewStyleDrawsMastersRuns() {
    let digests = goldenDigests()
    if ProcessInfo.processInfo.environment["METALUI_GOLDEN_PRINT"] == "1" {
        for (a, b) in digests { print("GOLDEN (\(a.runs), 0x\(String(a.hash, radix: 16)), \(b.runs), 0x\(String(b.hash, radix: 16))),") }
        return
    }
    #expect(digests.count == masterDigests.count)
    for (index, ((all, standard), master)) in zip(digests, masterDigests).enumerated() {
        #expect(all.runs == master.0 && all.hash == master.1, "fixture \(index) every field: \(all)")
        #expect(standard.runs == master.2 && standard.hash == master.3, "fixture \(index) default palette: \(standard)")
    }
}
