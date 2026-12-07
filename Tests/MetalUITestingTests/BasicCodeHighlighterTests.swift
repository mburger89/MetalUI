import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUITestSupport
import MetalUIScene
import MetalUITesting
import Testing

// The ready-made fence highlighter (`BM-Q`, record 486): its palette mapping, its languages through the public protocol,
// and what an app that never sets one costs. The lexer's exact tokens are `MetalUIMarkdownTests/CodeLexerTests`.

private let verifyNote: Comment = Comment(rawValue:
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit: the counts this test pins are not theirs to read (BM-M)")

private func text(_ code: String, _ runs: [MarkdownCodeRun]) -> [String] {
    let bytes = Array(code.utf8)
    return runs.map { String(decoding: bytes[$0.range], as: UTF8.self) }
}

/// Mutation: `highlight` ignoring the language answers runs for `rust` (or `nil`); a case-sensitive match fails `SWIFT`.
@Test func anUnknownOrMissingLanguageAnswersPlainText() {
    let highlighter = BasicCodeHighlighter()
    let code = "let x = 1 // c"
    for language in [nil, "", "rust", "c", "swiftly"] {
        #expect(highlighter.highlight(code: code, language: language, isClosed: true).isEmpty, "\(language ?? "nil")")
    }
    for language in ["swift", "Swift", "SWIFT"] {
        #expect(text(code, highlighter.highlight(code: code, language: language, isClosed: true)) == ["let", "1", "// c"])
    }
}

/// Each kind's run carries the palette's style for that kind; a kind set to nil gives no run; punctuation is off by default and
/// costs nothing until a style is set. Mutation: the style table indexed by another kind's raw value swaps `let` and `1`.
@Test func eachKindTakesItsPalettesStyleAndNilDropsTheRun() {
    var palette = BasicCodeHighlighter.Palette()
    let kw = CodeStyle(foreground: .red), num = CodeStyle(foreground: .blue), punct = CodeStyle(foreground: .green)
    palette.keyword = kw
    palette.number = num
    palette.comment = nil
    let code = "let x = (1) // c"
    var highlighter = BasicCodeHighlighter(palette: palette)
    var runs = highlighter.highlight(code: code, language: "swift", isClosed: true)
    #expect(runs == [MarkdownCodeRun(range: 0..<3, style: kw), MarkdownCodeRun(range: 9..<10, style: num)], "\(runs)")
    palette.punctuation = punct
    highlighter = BasicCodeHighlighter(palette: palette)
    runs = highlighter.highlight(code: code, language: "swift", isClosed: true)
    #expect(text(code, runs) == ["let", "=", "(", "1", ")"], "\(text(code, runs))")
    #expect(runs.filter { $0.style == punct }.count == 3)
    #expect(highlighter.palette == palette)
    #expect(BasicCodeHighlighter().palette == .default)
    #expect(BasicCodeHighlighter.Palette.default.punctuation == nil)
}

/// Every language answers runs for its fixture, ascending and non-overlapping, in bytes of the code, with multi-byte text in
/// it, and any prefix of the code (a fence still streaming) is as well formed. Mutation: a token range in characters rather
/// than bytes breaks the multi-byte arm.
@Test func everyLanguageAnswersWellFormedRunsForEveryPrefix() {
    let fixtures: [(String, String)] = [
        ("swift", "// é\nstruct Ünï { let s = \"é€\\(1)\" /* 😀 */ }"),
        ("python", "# é\ndef f(a='é'):\n    return \"\"\"€\"\"\" + 1_0"),
        ("ts", "const s = `é ${x} 😀`; // €\nlet n: number = 0xff"),
        ("json", "{\"é\": [1, \"€\", true], \"k\": null}"),
        ("zsh", "echo \"é $HOME\" | grep '€' # 😀\nFOO=1 cmd -x"),
        ("markdown", "# é\n*em* `c` [l](u) 😀\n```\nx\n```")
    ]
    let highlighter = BasicCodeHighlighter()
    for (language, code) in fixtures {
        let bytes = Array(code.utf8)
        var prefix = ""
        var sawRuns = false
        for scalar in code.unicodeScalars {
            prefix.unicodeScalars.append(scalar)
            let runs = highlighter.highlight(code: prefix, language: language, isClosed: prefix == code)
            var end = 0
            for run in runs {
                #expect(run.range.lowerBound >= end && !run.range.isEmpty && run.range.upperBound <= prefix.utf8.count,
                        "\(language) \(prefix.debugDescription) \(run.range)")
                end = run.range.upperBound
            }
            sawRuns = sawRuns || !runs.isEmpty
        }
        #expect(sawRuns, "\(language)")
        #expect(!highlighter.highlight(code: code, language: language, isClosed: true).isEmpty, "\(language) \(bytes.count)")
    }
}

/// A transcript of fenced replies and no highlighter set: its idle frame and a streamed token cost master's element requests
/// and no more allocations (the change adds files and touches no shared path, so these are master's figures, measured on
/// this branch's tree with the new files unreferenced by the view). Mutation: a `Palette` or lexer call in the view path
/// (the highlighter built when none is set) raises the allocations over the pin.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func aMarkdownViewWithNoHighlighterCostsWhatItDid() throws {
    #if canImport(Darwin)
    let model = MarkdownTranscriptModel(documents: (0..<3).map { MarkdownDocument(parsing: markdownReply($0 == 2 ? 777 : $0)) })
    let window = try markdownTranscript(model)
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idleAllocations = try #require(countAllocations { window.tick() })
    let idleRequests = window.lastFrameWork.elementRequests
    model.documents[2].append(" streaming")
    window.window.setNeedsRedraw()
    let streamAllocations = try #require(countAllocations { window.tick() })
    let streamRequests = window.lastFrameWork.elementRequests
    // Allocation counts move by a few between runs unless hashing is deterministic: pinned only under
    // `SWIFT_DETERMINISTIC_HASHING=1`, at the values measured there (the tree's own, as master's).
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(idleAllocations <= 53_342, "idle \(idleAllocations)")
        #expect(streamAllocations <= 68_076, "streamed token \(streamAllocations)")
    }
    #expect(idleRequests == 1, "idle \(idleRequests)")
    #expect(streamRequests == 6, "streamed token \(streamRequests)")
    #endif
}
