@testable import MetalUI
import Foundation
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// A fence that streams in re-cuts and re-colours its last chunk, not the fence (`BM-R`, record 487): after every token the
// chunks equal a fresh cut of the same code, however the code was split into tokens; an edit that is not an append takes
// the whole path; the memo holds the fence's chunks and no more. The costs are `FenceStreamingCostTests`.

private struct SplitMix {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

/// The incremental highlighter of the library, counting how it is asked.
private final class SpyHighlighter: MarkdownIncrementalCodeHighlighter {
    let base = BasicCodeHighlighter()
    var wholeCalls = 0
    var resumes: [Int] = []
    var withheldCheckpoints = false
    var lyingSettled: Int?

    func highlight(code: String, language: String?, isClosed: Bool) -> [MarkdownCodeRun] {
        wholeCalls += 1
        return base.highlight(code: code, language: language, isClosed: isClosed)
    }

    func highlight(code: String, language: String?, isClosed: Bool, from start: Int, state: MarkdownCodeResumeState?,
                   checkpointsAt offsets: [Int]) -> MarkdownIncrementalRuns {
        resumes.append(start)
        var answer = base.highlight(code: code, language: language, isClosed: isClosed, from: start, state: state,
                                    checkpointsAt: offsets)
        if withheldCheckpoints { answer.checkpoints = [] }
        if let lyingSettled { answer.settledThrough = lyingSettled }
        return answer
    }
}

/// A highlighter that knows only the whole-fence call.
private final class WholeOnlyHighlighter: MarkdownCodeHighlighter {
    let base = BasicCodeHighlighter()
    var calls = 0
    func highlight(code: String, language: String?, isClosed: Bool) -> [MarkdownCodeRun] {
        calls += 1
        return base.highlight(code: code, language: language, isClosed: isClosed)
    }
}

/// The chunks a fresh cut makes: the whole-fence call, then `MarkdownCodeSlicing.chunks`.
private func fresh(_ code: String, _ language: String?, _ highlighter: (any MarkdownCodeHighlighter)?, closed: Bool = false)
    -> [MarkdownCodeSlicing.Chunk] {
    MarkdownCodeSlicing.chunks(code: code, runs: highlighter?.highlight(code: code, language: language, isClosed: closed) ?? [])
}

/// Code of one language with constructs that run over many lines, among short lines, of about `lines` lines.
private func fenceText(_ language: String, lines: Int, seed: UInt64) -> String {
    var rng = SplitMix(state: seed)
    func block(_ open: String, _ close: String, body: Int) -> String {
        open + "\n" + (0..<body).map { "  inner line \($0) of \(open.count)" }.joined(separator: "\n") + "\n" + close + "\n"
    }
    let short: [String]
    let long: [(Int) -> String]
    switch language {
    case "swift":
        short = ["let x = 1 // note\n", "func f(_ a: Int) -> String { \"v\\(a)\" }\n", "struct S: P { var s = \"é€\" }\n", "@MainActor final class C {}\n"]
        long = [{ block("/* open /* nested", "*/ still */ let a = 1", body: $0) }, { block("let s = \"\"\"", "\"\"\" + \"x\"", body: $0) },
                { block("let r = #\"\"\"", "\"\"\"#", body: $0) }, { block("let i = \"\"\"\n a \\(f(", "x)) b\n\"\"\"", body: $0) }]
    case "python":
        short = ["x = 1  # c\n", "def f(a): return 'é'\n", "class C: pass\n", "y = rb'a\\'b' + f\"{x}\"\n"]
        long = [{ block("s = '''doc", "''' + 1", body: $0) }, { block("t = \"\"\"", "\"\"\"", body: $0) }, { block("u = 'a\\", "b'", body: $0) }]
    case "ts":
        short = ["const a = 1; // c\n", "let s: string = 'é';\n", "function f(x: number) { return x * 2 }\n", "const t = `a ${b}`;\n"]
        long = [{ block("/* open", "*/ let a", body: $0) }, { block("const t = `a ${ {x: 1}", "} b` + 1", body: $0) }, { block("let s = 'a\\", "b'", body: $0) }]
    case "json":
        short = ["{\"a\": 1, \"b\": [true, null]},\n", "\"key\": \"value\",\n", "[1, 2.5e3, -4],\n"]
        long = [{ block("/* c", "*/ \"k\": 1,", body: $0) }, { block("\"key\"", "  : 2,", body: $0) }]
    case "bash":
        short = ["echo \"hi $USER\" | grep x\n", "FOO=1 cmd -x --long\n", "# comment\n", "if [ -f a ]; then ls; fi\n"]
        long = [{ block("echo \"open", "close\" && ls", body: $0) }, { block("echo 'single", "end' | cat", body: $0) }, { block("sudo \\", "ls", body: $0) }]
    default:   // markdown
        short = ["# Heading\n", "*em* and `code` and [l](u)\n", "- item **bold**\n", "> quote\n"]
        long = [{ block("```swift", "```", body: $0) }, { block("~~~~", "~~~~", body: $0) }]
    }
    var out = ""
    var count = 0
    while count < lines {
        if rng.below(5) == 0 {
            let body = 30 + rng.below(45)
            out += long[rng.below(long.count)](body)
            count += body + 2
        } else {
            out += short[rng.below(short.count)]
            count += 1
        }
    }
    return out
}

/// `text` as tokens of 1 to `most` scalars.
private func tokens(of text: String, most: Int, _ rng: inout SplitMix) -> [String] {
    var out: [String] = []
    var current = String.UnicodeScalarView()
    var size = 1 + rng.below(most)
    for scalar in text.unicodeScalars {
        current.append(scalar)
        if current.count >= size {
            out.append(String(current))
            current = String.UnicodeScalarView()
            size = 1 + rng.below(most)
        }
    }
    if !current.isEmpty { out.append(String(current)) }
    return out
}

private let languages = ["swift", "python", "ts", "json", "bash", "markdown"]

/// Every language, three seeded texts of 100 to 160 lines with constructs over a chunk boundary, fed in random token
/// splits: after each token the chunks equal a fresh cut, for the incremental highlighter, one that knows only the
/// whole-fence call, and none; the incremental one is asked from the last chunk's start and never for the whole fence.
/// Mutation: a chunk reused when its bytes match but not the whole old code (a JSON key waiting on its colon), a resume
/// state taken from the wrong chunk, or the `settled` cap removed, reddens the row of the language.
@Test @MainActor func aStreamedFenceEqualsAFreshCutAfterEveryToken() {
    var steps = 0
    for language in languages {
        for seed in 0..<3 {
            let text = fenceText(language, lines: 100 + 30 * seed, seed: UInt64(1000 * seed + language.utf8.count))
            var rng = SplitMix(state: UInt64(7 + seed))
            let parts = tokens(of: text, most: 40, &rng)
            for variant in 0..<3 {
                let spy = SpyHighlighter(), whole = WholeOnlyHighlighter()
                let highlighter: (any MarkdownCodeHighlighter)? = [spy, whole, nil][variant]
                let slices = MarkdownFenceSlices()
                let oracle = BasicCodeHighlighter()
                var code = ""
                for part in parts {
                    code += part
                    let got = slices.chunks(code: code, language: language, highlighter: highlighter)
                    let want = fresh(code, language, variant == 2 ? nil : oracle)
                    steps += 1
                    if got != want {
                        let at = (0..<min(got.count, want.count)).first { got[$0] != want[$0] }
                        #expect(Bool(false), "\(language) seed \(seed) variant \(variant) at \(code.utf8.count) bytes: chunk \(String(describing: at)) of \(got.count)/\(want.count)")
                        break
                    }
                }
                if variant == 0 {
                    #expect(spy.wholeCalls == 0, "\(language) \(seed): the incremental highlighter was asked for the whole fence")
                    #expect(spy.resumes.filter { $0 > 0 }.count > spy.resumes.count / 2, "\(language) \(seed) resumes \(spy.resumes.count)")
                }
                if variant == 1 { #expect(whole.calls == parts.count, "\(language) \(seed): one whole-fence call per token") }
            }
        }
    }
    #expect(steps > 3_000, "\(steps)")
}

/// An edit that is not an append takes the whole path and is right: an earlier byte changed, the code shortened, the last
/// chunk edited, another language, `isClosed` flipped, another highlighter. Then growth resumes again. Mutation: the prefix
/// check comparing only the old chunks before the last, or not the separators, or ignoring `isClosed` or the language,
/// reddens an arm.
@Test @MainActor func anEditThatIsNotAnAppendTakesTheWholePathAndIsRight() {
    let spy = SpyHighlighter(), other = SpyHighlighter()
    let slices = MarkdownFenceSlices()
    var code = fenceText("swift", lines: 110, seed: 5)
    func check(_ what: String, _ highlighter: SpyHighlighter, language: String? = "swift", expectFrom: Int? = nil) {
        let before = highlighter.resumes.count
        let got = slices.chunks(code: code, language: language, highlighter: highlighter)
        #expect(got == fresh(code, language, highlighter.base), "\(what)")
        if let expectFrom {
            #expect(highlighter.resumes.count == before + 1 && highlighter.resumes.last == expectFrom,
                    "\(what): resumed from \(highlighter.resumes.suffix(1)) not \(expectFrom)")
        }
    }
    check("first", spy, expectFrom: 0)
    code += "let more = 1\n"
    check("append", spy)
    #expect((spy.resumes.last ?? 0) > 0, "an append resumes after the first chunk: \(spy.resumes)")
    var bytes = Array(code.utf8)
    bytes[40] = bytes[40] == 120 ? 121 : 120   // a byte in the first chunk
    code = String(decoding: bytes, as: UTF8.self)
    check("an earlier byte changed", spy, expectFrom: 0)
    code += "let again = 2\n"
    check("append after the edit", spy)
    code = String(code.dropLast(300))
    check("shortened", spy, expectFrom: 0)
    code += "// back\n"
    check("append after the shrink", spy)
    var lines = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    lines[lines.count - 3] = "let edited = 3 // longer than the line it replaced"
    code = lines.joined(separator: "\n") + "\nlet more = 3\n"
    check("the last chunk edited and the code longer", spy, expectFrom: 0)
    #expect(fresh(code, "swift", spy.base) != fresh(code, "python", spy.base), "the language arm needs code the two read differently")
    check("another language", spy, language: "python", expectFrom: 0)
    check("back to swift", spy, expectFrom: 0)
    check("another highlighter", other, expectFrom: 0)
    code += "x"
    check("append to the other", other)
    #expect((other.resumes.last ?? 0) > 0)
}

/// A JSON key at the end of one chunk reads on to its colon at the start of the next (`settledThrough`): editing that colon away
/// while the code grows must not leave the key a property. The old chunk before the last agrees byte for byte, so only a check
/// of the whole old code (the last chunk too) sees the edit. Mutation: comparing only the chunks before the last reddens it.
@Test @MainActor func aKeyWhoseColonIsEditedAwayInTheLastChunkIsReadAgain() {
    let spy = SpyHighlighter()
    let slices = MarkdownFenceSlices()
    var lines = (0..<31).map { "\"k\($0)\": \($0)," }
    lines.append("\"key\"")        // line 31, the last of chunk 0
    lines.append("  : 2,")          // line 32, the first of chunk 1
    lines.append("\"tail\": 3")
    var code = lines.joined(separator: "\n")
    #expect(slices.chunks(code: code, language: "json", highlighter: spy) == fresh(code, "json", spy.base))
    lines[32] = "  , 2, 3, 4"        // longer, no colon: the key is a string now
    code = lines.joined(separator: "\n")
    let got = slices.chunks(code: code, language: "json", highlighter: spy)
    #expect(got == fresh(code, "json", spy.base))
    #expect(spy.resumes.last == 0, "an edit of the last chunk is not an append: \(spy.resumes)")
}

/// Asking twice for the same code answers the held chunks and asks the highlighter nothing; a closed fence is held
/// not at all. Mutation: the same code answered by re-highlighting reddens the call counts.
@Test @MainActor func theSameCodeAnswersTheHeldChunks() {
    let spy = SpyHighlighter()
    let slices = MarkdownFenceSlices()
    let code = fenceText("swift", lines: 90, seed: 9)
    let first = slices.chunks(code: code, language: "swift", highlighter: spy)
    let calls = spy.resumes.count
    #expect(slices.chunks(code: code, language: "swift", highlighter: spy) == first)
    #expect(spy.resumes.count == calls && spy.wholeCalls == 0)
}

/// A highlighter that answers no checkpoints, or claims runs are final only to a point, costs a longer re-highlight and
/// never a wrong chunk. Mutation: trusting a missing state as normal reddens the first; ignoring `settledThrough` the second.
@Test @MainActor func aMissingCheckpointOrAnEarlySettleOffsetIsStillRight() {
    for variant in 0..<2 {
        let spy = SpyHighlighter()
        spy.withheldCheckpoints = variant == 0
        spy.lyingSettled = variant == 1 ? 0 : nil
        let slices = MarkdownFenceSlices()
        var rng = SplitMix(state: 3)
        var code = ""
        for part in tokens(of: fenceText("swift", lines: 120, seed: 21), most: 60, &rng) {
            code += part
            #expect(slices.chunks(code: code, language: "swift", highlighter: spy) == fresh(code, "swift", spy.base), "variant \(variant)")
        }
        #expect(spy.resumes.allSatisfy { $0 == 0 }, "variant \(variant): resumed past what it could trust \(spy.resumes.filter { $0 > 0 }.count) times")
    }
}

/// The chunks before the last one are the same values after a token as before, not equal copies: their text is the same
/// storage. Mutation: rebuilding every chunk reddens it.
@Test @MainActor func theChunksBeforeTheLastAreTheSameValues() {
    let slices = MarkdownFenceSlices()
    let spy = SpyHighlighter()
    let code = fenceText("swift", lines: 140, seed: 33)
    let before = slices.chunks(code: code, language: "swift", highlighter: spy)
    let after = slices.chunks(code: code + "let t = 1", language: "swift", highlighter: spy)
    #expect(before.count == after.count && before.count > 3)
    func address(_ chunk: MarkdownCodeSlicing.Chunk) -> UnsafePointer<UInt8>? {
        chunk.text.utf8.withContiguousStorageIfAvailable { $0.baseAddress }.flatMap { $0 }
    }
    for index in 0..<(before.count - 1) where before[index].text.utf8.count > 15 {
        #expect(address(before[index]) == address(after[index]), "chunk \(index)")
    }
    #expect(before.last != after.last)
    // a highlighter that knows only the whole-fence call is cut whole each token and still hands back the same chunk values
    let whole = WholeOnlyHighlighter()
    let held = MarkdownFenceSlices()
    let first = held.chunks(code: code, language: "swift", highlighter: whole)
    let second = held.chunks(code: code + "let t = 1", language: "swift", highlighter: whole)
    #expect(whole.calls == 2 && first.count == second.count)
    for index in 0..<(first.count - 1) where first[index].text.utf8.count > 15 {
        #expect(address(first[index]) == address(second[index]), "whole-fence chunk \(index)")
    }
}

/// The memo holds the fence's own chunks, one start and at most one state per chunk, then nothing once closed.
/// Mutation: a state kept per line, or the memo kept after the fence closes, reddens it.
@Test @MainActor func theMemoHoldsOnlyTheFencesChunksAndOneStateEach() {
    let slices = MarkdownFenceSlices()
    let spy = SpyHighlighter()
    var rng = SplitMix(state: 1)
    var code = ""
    for part in tokens(of: fenceText("swift", lines: 200, seed: 77), most: 80, &rng) {
        code += part
        let chunks = slices.chunks(code: code, language: "swift", highlighter: spy)
        #expect(slices.heldChunkCount == chunks.count && slices.heldStateCount <= chunks.count)
    }
    #expect(slices.heldChunkCount >= 6)
}

/// The store that finds a fence's memo: a streaming fence keeps one and is cut from it, a closed fence is cut whole with the
/// whole-fence call and drops it, the store holds at most `capacity` fences (the least recently asked goes), and two
/// fences that share a key (a block ordinal in a list and at the top) answer rightly and cost only a whole cut. Mutation: no
/// drop on close, no bound, or the memo trusted without the byte check reddens an arm.
@Test @MainActor func theStoreIsBoundedDropsAClosedFenceAndSurvivesACollision() {
    MarkdownFenceMemos.removeAll()
    defer { MarkdownFenceMemos.removeAll() }
    let spy = SpyHighlighter()
    let code = fenceText("swift", lines: 100, seed: 41)
    func key(_ block: Int) -> MarkdownFenceMemos.Key { .init(block: block, codeIndex: 0, highlighter: ObjectIdentifier(spy)) }
    func chunks(_ block: Int, _ code: String, closed: Bool = false) -> [MarkdownCodeSlicing.Chunk] {
        MarkdownFenceMemos.chunks(key: key(block), code: code, language: "swift", isClosed: closed, highlighter: spy)
    }
    #expect(chunks(1, code) == fresh(code, "swift", spy.base))
    #expect(MarkdownFenceMemos.count == 1 && spy.resumes == [0])
    #expect(chunks(1, code + "x") == fresh(code + "x", "swift", spy.base))
    #expect(spy.resumes.count == 2 && spy.resumes[1] > 0, "the second call resumed: \(spy.resumes)")
    // a collision: another fence, same key
    let other = fenceText("swift", lines: 100, seed: 42)
    #expect(chunks(1, other) == fresh(other, "swift", spy.base))
    #expect(spy.resumes.last == 0, "a different code is cut whole")
    // closed: whole call, memo dropped
    #expect(chunks(1, other, closed: true) == fresh(other, "swift", spy.base, closed: true))
    #expect(spy.wholeCalls == 1 && MarkdownFenceMemos.isEmpty)
    // the bound
    for block in 0..<(MarkdownFenceMemos.capacity + 3) { _ = chunks(block, code) }
    #expect(MarkdownFenceMemos.count == MarkdownFenceMemos.capacity)
    let calls = spy.resumes.count
    _ = chunks(MarkdownFenceMemos.capacity + 2, code + "y")   // the newest is still held
    #expect(spy.resumes.count == calls + 1 && (spy.resumes.last ?? 0) > 0)
    _ = chunks(0, code + "y")   // the oldest is gone: cut whole again
    #expect(spy.resumes.last == 0)
}

@MainActor @Observable private final class FenceModel {
    var document = MarkdownDocument()
}

private struct FenceReply: Component {
    let model: FenceModel
    let highlighter: (any MarkdownCodeHighlighter)?
    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            ForEach(model.document.blocks, id: \.id) { block in
                MarkdownBlockView(block).codeHighlighter(highlighter).equatable()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor private func fenceWindow(_ model: FenceModel, highlighter: (any MarkdownCodeHighlighter)?) throws -> TestWindow {
    try TestWindow(size: Size(width: Pixels(700), height: Pixels(500)), textSystem: harnessTextSystem) {
        VStack(spacing: 0) { FenceReply(model: model, highlighter: highlighter) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Through the real view: a Swift fence with a block comment and multi-line strings across chunk boundaries, streamed in
/// tokens and then closed, draws the glyph colours a window built with the whole text draws. Mutation: a chunk's runs not
/// re-cut after a token that opens a comment in the one before reddens the colours.
@Test @MainActor func aStreamedFenceDrawsWhatTheWholeFenceDraws() throws {
    let highlighter = BasicCodeHighlighter()
    let code = fenceText("swift", lines: 110, seed: 11)
    let streamed = FenceModel()
    let window = try fenceWindow(streamed, highlighter: highlighter)
    var rng = SplitMix(state: 4)
    streamed.document.append("```swift\n")
    for part in tokens(of: code, most: 200, &rng) {
        streamed.document.append(part)
        window.window.setNeedsRedraw()   // off Apple an `@Observable` write does not dirty the window by itself
        window.tick()
    }
    streamed.document.append("```\n")
    for _ in 0..<2 { window.window.setNeedsRedraw(); window.tick() }
    let whole = FenceModel()
    whole.document.append("```swift\n" + code + "```\n")
    let reference = try fenceWindow(whole, highlighter: highlighter)
    for _ in 0..<2 { reference.window.setNeedsRedraw(); reference.tick() }
    let a = window.scene.glyphs.map { [$0.color.h, $0.color.s, $0.color.l, $0.color.a] }
    let b = reference.scene.glyphs.map { [$0.color.h, $0.color.s, $0.color.l, $0.color.a] }
    #expect(a.count == b.count && a.count > 300, "\(a.count) \(b.count)")
    #expect(a == b)
    #expect(Set(a).count > 3, "the fence is coloured")
}

/// A token appended to a highlighted fence measures the one leaf that changed: the chunks before it are matched by the
/// layout memo through their key (`RichTextLeafKey`), as plain chunks were. Mutation: no key on the chunk's text (the
/// leaf unkeyed) measures every chunk, reddening the call count.
@Test(.enabled(if: !layoutMemoVerifying)) @MainActor func aStreamedTokenMeasuresOneChunkNotTheFence() throws {
    let model = FenceModel()
    let window = try fenceWindow(model, highlighter: BasicCodeHighlighter())
    model.document.append("```swift\n" + fenceText("swift", lines: 150, seed: 15))
    for _ in 0..<3 { window.tick() }
    var measured: [Int] = []
    for token in ["le", "t ", "x ", "= "] {
        model.document.append(token)
        window.tick()
        measured.append(window.lastFrameWork.layoutMeasureCalls)
    }
    #expect(measured.allSatisfy { $0 <= 12 }, "measure calls a token \(measured)")
}

private struct KnobText: Component {
    let knobs: Knobs
    var content: some ElementGroup {
        let content = TextContent.runs([TextRunRequest(string: knobs.word, foreground: knobs.colour),
                                        TextRunRequest(string: " tail", kerning: knobs.kerning)])
        let text = knobs.keyed ? ProposalText(content: content).keyingRichLayout() : ProposalText(content: content)
        return VStack(alignment: .leading, spacing: Pixels(0)) { text.font(size: knobs.size) }
    }
}

@MainActor @Observable private final class Knobs {
    var colour = Color.red
    var word = "one"
    var size = 13.0
    var keyed = true
    var kerning = 0.0
}

/// A keyed styled leaf is reused across frames exactly while what measurement reads is equal: a colour change measures
/// nothing, a changed word, font or kerning measures again; an unkeyed one measures every frame. Mutation: the key leaving
/// out a run's style or the font reddens the row it covers; no key reddens the first.
@Test(.enabled(if: !layoutMemoVerifying)) @MainActor func aKeyedStyledLeafIsMeasuredAgainOnlyWhenMeasurementReadsADifference() throws {
    let knobs = Knobs()
    let window = try TestWindow(size: Size(width: Pixels(300), height: Pixels(100)), textSystem: harnessTextSystem) {
        VStack(spacing: 0) { KnobText(knobs: knobs) }
    }
    func measures(after change: () -> Void) -> Int {
        change()
        window.window.setNeedsRedraw()
        window.tick()
        return window.lastFrameWork.layoutMeasureCalls
    }
    window.tick(); window.tick()
    #expect(measures(after: { knobs.colour = .blue }) == 0, "a colour")
    #expect(measures(after: { knobs.word = "two" }) > 0, "a word")
    #expect(measures(after: { knobs.size = 17 }) > 0, "a font size")
    #expect(measures(after: { knobs.kerning = 2 }) > 0, "kerning")
    _ = measures(after: { knobs.keyed = false })
    #expect(measures(after: { knobs.colour = .green }) > 0, "an unkeyed leaf measures every frame")
}
