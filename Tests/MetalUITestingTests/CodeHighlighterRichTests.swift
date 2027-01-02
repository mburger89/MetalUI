import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUITestSupport
import Testing

// `BasicCodeHighlighter`'s richer palette fields (`BM-X`): what each one alone changes, the resume through the public
// protocol, and what a checkpoint's boxed state costs. The lexer's tokens are `MetalUIMarkdownTests/CodeLexerRichTests`.

private enum Field: CaseIterable {
    case function, decorator, parameter, `operator`, selfReference, constant, escape, interpolation
}

private let mark = CodeStyle(foreground: .green)

private func only(_ field: Field) -> BasicCodeHighlighter.Palette {
    var palette = BasicCodeHighlighter.Palette()
    switch field {
    case .function: palette.function = mark
    case .decorator: palette.decorator = mark
    case .parameter: palette.parameter = mark
    case .operator: palette.operator = mark
    case .selfReference: palette.selfReference = mark
    case .constant: palette.constant = mark
    case .escape: palette.escape = mark
    case .interpolation: palette.interpolation = mark
    }
    return palette
}

/// Each byte's style.
private func painted(_ code: String, _ language: String, _ palette: BasicCodeHighlighter.Palette) -> [CodeStyle?] {
    var out = [CodeStyle?](repeating: nil, count: code.utf8.count)
    for run in BasicCodeHighlighter(palette: palette).highlight(code: code, language: language, isClosed: true) {
        for i in run.range { out[i] = run.style }
    }
    return out
}

private func name(_ style: CodeStyle?) -> String {
    let p = BasicCodeHighlighter.Palette.default
    let named: [(CodeStyle?, String)] = [
        (mark, "new"), (p.keyword, "keyword"), (p.string, "string"), (p.number, "number"), (p.variable, "variable"),
        (p.type, "type"), (p.property, "property"), (p.command, "command"), (p.comment, "comment")
    ]
    guard let style else { return "plain" }
    return named.first { $0.0 == style }?.1 ?? "other"
}

/// The stretches whose colour differs from the default palette's, as `text:was>is`.
private func changes(_ code: String, _ language: String, _ field: Field) -> [String] {
    let before = painted(code, language, .default), after = painted(code, language, only(field))
    let bytes = Array(code.utf8)
    var out: [String] = []
    var i = 0
    while i < bytes.count {
        if before[i] == after[i] { i += 1; continue }
        var j = i + 1
        while j < bytes.count, before[j] == before[i], after[j] == after[i] { j += 1 }
        out.append("\(String(decoding: bytes[i..<j], as: UTF8.self)):\(name(before[i]))>\(name(after[i]))")
        i = j
    }
    return out
}

/// A new style changes its own kind and nothing else; every other byte is drawn as the default palette draws it, its own
/// kind's bytes included where the style is nil. Mutation: a fallback dropped (`base` not read) turns `self`, `@name` or
/// an operator plain under another field's palette; `values` on without `interpolation` splits a string.
@Test func eachNewStyleAloneChangesOnlyItsKind() {
    let python = "@a.b\ndef f(k, v=1):\n    self.x = super().y(__doc__, MAX_N) + f\"{k}\\n\"\n"
    #expect(changes(python, "py", .function) == ["f:plain>new", "y:plain>new"])
    #expect(changes(python, "py", .decorator) == ["@a.b:keyword>new"])
    #expect(changes(python, "py", .parameter) == ["k:plain>new", "v:plain>new"])
    #expect(changes(python, "py", .operator) == ["=:plain>new", "=:plain>new", "+:plain>new"])
    #expect(changes(python, "py", .selfReference) == ["self:keyword>new", "super:plain>new", "__doc__:plain>new"])
    #expect(changes(python, "py", .constant) == ["MAX_N:plain>new"])
    #expect(changes(python, "py", .escape) == ["\\n:string>new"])
    #expect(changes(python, "py", .interpolation) == ["{:string>new", "k:string>plain", "}:string>new"])
    #expect(changes("echo \"a $x\"", "sh", .interpolation) == ["$x:string>variable"])
    #expect(changes("x.default(); y.catch; a.null", "js", .function)
        == ["default:keyword>new", "catch:keyword>plain", "null:number>plain"])
}

/// Setting any richer style draws a fence that streams in as the whole-fence call does, from every checkpoint; a state that
/// came from the plain lexer is ignored and the text read from the top. Mutation: the rich state not boxed in the
/// checkpoint, or `from` kept for a foreign state.
@Test func aRichPaletteResumesThroughThePublicProtocol() {
    var palette = BasicCodeHighlighter.Palette()
    palette.interpolation = mark
    palette.function = mark
    let highlighter = BasicCodeHighlighter(palette: palette)
    let code = (0..<12).map { "x\($0) = f\"\"\"a {g(\n\($0))} b\"\"\"\n" }.joined()
    let starts = code.utf8.enumerated().filter { $0.element == 10 }.map { $0.offset + 1 }.enumerated()
        .filter { $0.offset.isMultiple(of: 3) }.map(\.element)
    let whole = highlighter.highlight(code: code, language: "py", isClosed: false)
    let first = highlighter.highlight(code: code, language: "py", isClosed: false, from: 0, state: nil, checkpointsAt: starts)
    #expect(first.checkpoints.map(\.offset) == starts)
    for checkpoint in first.checkpoints {
        let tail = highlighter.highlight(code: code, language: "py", isClosed: false, from: checkpoint.offset,
                                         state: checkpoint.state, checkpointsAt: [])
        let expected = first.runs.filter { $0.range.lowerBound >= checkpoint.offset }
        #expect(tail.runs == expected, "from \(checkpoint.offset)")
    }
    #expect(!whole.isEmpty)
    let foreign = BasicCodeHighlighter().highlight(code: code, language: "py", isClosed: false, from: 0, state: nil,
                                                   checkpointsAt: starts).checkpoints[2]
    let read = highlighter.highlight(code: code, language: "py", isClosed: false, from: foreign.offset, state: foreign.state,
                                     checkpointsAt: [])
    #expect(read.runs == whole)
}

/// The rich state is larger than an existential's inline buffer, so each checkpoint a rich palette hands back costs one
/// box more than a plain one. Compared with the plain state in the same process: CI's macOS reads one more allocation for
/// each of both than a local run (`100` and `200` against `0` and `100`). Mutation: the rich state boxed twice; the
/// plain state's size is pinned so it stays inline.
@Test func aRichCheckpointBoxesOnceAndAPlainOneNotAtAll() {
    #if canImport(Darwin)
    var held: [MarkdownCodeResumeState] = []
    held.reserveCapacity(200)
    let plain = countAllocations { for _ in 0..<100 { held.append(MarkdownCodeResumeState(CodeLexState.normal)) } }
    let rich = countAllocations { for _ in 0..<100 { held.append(MarkdownCodeResumeState(CodeRichState.normal)) } }
    if let plain, let rich { #expect(rich - plain == 100, "plain \(plain), rich \(rich)") }
    #expect(MemoryLayout<CodeLexState>.size == 12)
    #endif
}
