import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// What a token costs a streaming code fence, and what an app that streams none pays (`BM-R`, record 487). Written against
// public API alone so the same file measures master: the numbers pinned below are master's where a `master` column says so,
// and the new ones are this branch's. The shape is Bismuth's: a `MarkdownBlockView` over a document whose open Swift fence
// grows by four bytes a token (`FenceStreamingPerfTests` times it in release).
//
// Allocation counts differ by a few between machines unless hashing is deterministic, so they are pinned (as `<=`) only
// under `SWIFT_DETERMINISTIC_HASHING=1`, the way `RowTapMenuTests` does; element requests are exact.

private let verifyNote: Comment = Comment(rawValue:
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit: the counts this test pins are not theirs to read (BM-M)")

@MainActor @Observable private final class CostModel {
    var document = MarkdownDocument()
    var ticks = 0
}

private struct CostReply: Component {
    let model: CostModel
    let highlighter: (any MarkdownCodeHighlighter)?

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            ForEach(model.document.blocks, id: \.id) { block in
                MarkdownBlockView(block).codeHighlighter(highlighter).equatable()
            }
            Text("ticks \(model.ticks)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

/// A highlighter with every richer style set (`BM-X`): the other lexer, values and escapes cut out.
func richHighlighter() -> BasicCodeHighlighter {
    var palette = BasicCodeHighlighter.Palette()
    let style = CodeStyle(foreground: .green)
    palette.function = style
    palette.decorator = style
    palette.parameter = style
    palette.operator = style
    palette.selfReference = style
    palette.constant = style
    palette.escape = style
    palette.interpolation = style
    return BasicCodeHighlighter(palette: palette)
}

/// A Swift source of at least `bytes` bytes, one line of ~45 bytes after another.
func costSwiftSource(bytes: Int) -> String {
    var out = "import Foundation\n"
    var n = 0
    while out.utf8.count < bytes {
        out += "/// Handles request \(n).\nstruct Handler\(n): Sendable { var name = \"handler-\(n)\"; let id = \(n) + 0x1F }\n"
        out += "/* a block comment\n   over two lines */\nfunc run\(n)(_ items: [String]) -> Int { items.count * \(n % 7) }\n"
        n += 1
    }
    return out
}

@MainActor private struct StreamMeasure {
    var requests: [Int]
    var allocations: [Int]
}

/// A window holding a fence of `kb` KB that is still streaming: the first measure is of the fourth token appended, the last
/// of the sixth.
@MainActor private func streamedTokens(kb: Int, highlighter: (any MarkdownCodeHighlighter)?, tokens: Int = 3) throws -> StreamMeasure {
    let model = CostModel()
    let window = try TestWindow(size: Size(width: Pixels(800), height: Pixels(600))) {
        VStack(spacing: 0) { CostReply(model: model, highlighter: highlighter) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    let source = Array(costSwiftSource(bytes: kb * 1024).utf8)
    let head = source.count - 4 * (tokens + 4)
    model.document.append("Here is the code:\n\n```swift\n" + String(decoding: source[0..<head], as: UTF8.self))
    window.tick(); window.tick(); window.tick()
    var offset = head
    var measure = StreamMeasure(requests: [], allocations: [])
    for step in 0..<(tokens + 3) {
        model.document.append(String(decoding: source[offset..<(offset + 4)], as: UTF8.self))
        offset += 4
        #if canImport(Darwin)
        let allocations = countAllocations { window.tick() } ?? -1
        #else
        window.tick()
        let allocations = -1
        #endif
        if step >= 3 {
            measure.requests.append(window.lastFrameWork.elementRequests)
            measure.allocations.append(allocations)
        }
    }
    return measure
}

/// A closed fence among paragraphs, settled, then an idle frame.
@MainActor private func idleFrame(highlighter: (any MarkdownCodeHighlighter)?) throws -> (requests: Int, allocations: Int) {
    let model = CostModel()
    let window = try TestWindow(size: Size(width: Pixels(800), height: Pixels(600))) {
        VStack(spacing: 0) { CostReply(model: model, highlighter: highlighter) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    model.document.append("Before.\n\n```swift\n" + String(costSwiftSource(bytes: 6_000)) + "```\n\nAfter the fence.\n")
    for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
    window.window.setNeedsRedraw()
    #if canImport(Darwin)
    let allocations = countAllocations { window.tick() } ?? -1
    #else
    window.tick()
    let allocations = -1
    #endif
    return (window.lastFrameWork.elementRequests, allocations)
}

/// An app with no Markdown: rich and plain texts and a counter that changes, idle and after a write.
@MainActor private func plainApp() throws -> (idleRequests: Int, idleAllocations: Int, writeRequests: Int, writeAllocations: Int) {
    let model = CostModel()
    let window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(300))) {
        VStack(alignment: .leading, spacing: Pixels(4)) {
            Text("Plain ") + Text("rich").bold() + Text(" text, with \(model.ticks) ticks")
            Text("Another line of plain text")
            Text("Mono").monospaced()
        }
    }
    for _ in 0..<4 { window.window.setNeedsRedraw(); window.tick() }
    window.window.setNeedsRedraw()
    #if canImport(Darwin)
    let idle = countAllocations { window.tick() } ?? -1
    #else
    window.tick()
    let idle = -1
    #endif
    let idleRequests = window.lastFrameWork.elementRequests
    model.ticks += 1
    window.window.setNeedsRedraw()
    #if canImport(Darwin)
    let write = countAllocations { window.tick() } ?? -1
    #else
    window.tick()
    let write = -1
    #endif
    return (idleRequests, idle, window.lastFrameWork.elementRequests, write)
}

/// Master's numbers (`3b718d02`, debug, `SWIFT_DETERMINISTIC_HASHING=1`, this test file run on it unchanged) beside this
/// branch's, the three tokens measured each, the largest taken:
///
///     streamed token            requests   master (max)   this branch (max)
///     20 KB fence, highlighted     15         138,349         72,742
///     20 KB fence, plain           15          23,314         23,296
///     100 KB fence, highlighted    15         341,421         78,023
///     100 KB fence, plain          15          60,139         60,055
///
/// (the ceilings pinned are these rounded up by at most 0.1 %, as the counts move by a few between runs and processes)
///     closed fence, idle frame     4           6,107          6,107   (highlighted: master 24,702)
///     no Markdown, idle / write    3 / 3       2,062 / 4,092  2,062 / 4,092
@Suite(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote))
@MainActor struct FenceStreamingCostTests {
    @Test func printCosts() throws {
        guard ProcessInfo.processInfo.environment["METALUI_FENCE_COST_PRINT"] == "1" else { return }
        for kb in [20, 100] {
            for (name, highlighter) in [("on", BasicCodeHighlighter() as (any MarkdownCodeHighlighter)?), ("off", nil)] {
                let m = try streamedTokens(kb: kb, highlighter: highlighter)
                print("COST stream \(kb)KB \(name): requests \(m.requests) allocations \(m.allocations)")
            }
        }
        for (name, highlighter) in [("on", BasicCodeHighlighter() as (any MarkdownCodeHighlighter)?), ("off", nil)] {
            print("COST idle closed fence \(name): \(try idleFrame(highlighter: highlighter))")
        }
        print("COST plain app: \(try plainApp())")
        for kb in [20, 100] {
            let m = try streamedTokens(kb: kb, highlighter: richHighlighter())
            print("COST stream \(kb)KB rich: requests \(m.requests) allocations \(m.allocations)")
        }
        print("COST idle closed fence rich: \(try idleFrame(highlighter: richHighlighter()))")
    }

    /// A token appended to an open Swift fence costs master's element requests and fewer allocations at 20 KB and 100 KB, with
    /// the library's highlighter (master re-lexed and re-cut the whole fence and measured every chunk again: 341,421 against
    /// 78,023 at 100 KB) and without (master's string per chunk and a copy of the code, and a comparison of every chunk by
    /// value: 60,139 against 60,034). Under `SWIFT_DETERMINISTIC_HASHING=1` the allocations are pinned at this branch's
    /// measurement. Mutation: the memo not consulted (every token cut whole) or the chunk's layout leaf unkeyed puts the
    /// highlighted rows back over their pins.
    @Test func aStreamedTokenCostsMastersRequestsAndFewerAllocations() throws {
        #if canImport(Darwin)
        let pins: [(kb: Int, highlighted: Bool, ceiling: Int, master: Int)] = [
            (20, true, 72_800, 138_349), (20, false, 23_300, 23_314), (100, true, 78_100, 341_421), (100, false, 60_100, 60_139)
        ]
        for pin in pins {
            let m = try streamedTokens(kb: pin.kb, highlighter: pin.highlighted ? BasicCodeHighlighter() : nil)
            #expect(m.requests == [15, 15, 15], "\(pin.kb) KB highlighted \(pin.highlighted): requests \(m.requests)")
            if deterministic {
                for allocations in m.allocations {
                    #expect(allocations <= pin.ceiling, "\(pin.kb) KB highlighted \(pin.highlighted): \(allocations) over \(pin.ceiling)")
                    #expect(allocations < pin.master, "\(pin.kb) KB highlighted \(pin.highlighted): \(allocations) not under master's \(pin.master)")
                }
            }
        }
        #endif
    }

    /// The same fence under every richer style (`BM-X`): the element requests of the plain palette, and its own ceilings
    /// (the rich lexer adds runs, and boxes one state per held chunk); a closed fence on an idle frame costs no more than
    /// without a highlighter. Measured `68,100...68,457` plain against `81,952...82,960` rich at 20 KB, `70,663...72,173`
    /// against `77,937...78,592` at 100 KB. Mutation: the rich path lexing the fence from its top on every token puts the rows over.
    @Test func aStreamedTokenUnderARichPaletteCostsItsPinnedAllocations() throws {
        #if canImport(Darwin)
        for (kb, ceiling) in [(20, 88_000), (100, 85_000)] {
            let m = try streamedTokens(kb: kb, highlighter: richHighlighter())
            #expect(m.requests == [15, 15, 15], "\(kb) KB: requests \(m.requests)")
            if deterministic {
                for allocations in m.allocations { #expect(allocations <= ceiling, "\(kb) KB: \(allocations) over \(ceiling)") }
            }
        }
        let idle = try idleFrame(highlighter: richHighlighter())
        #expect(idle.requests == 4, "idle requests \(idle.requests)")
        if deterministic { #expect(idle.allocations <= 6_107, "idle closed fence \(idle.allocations)") }
        #endif
    }

    /// A closed fence among paragraphs on an idle frame, and a window with no Markdown at all, cost master's element requests
    /// and no more allocations (the closed fence keeps its structure, takes no `@State` and no branch: either adds
    /// allocations to every idle frame, 33 and 22 measured). With the highlighter set master paid 24,702 here for measuring
    /// every chunk again. Mutation: `@State` on the fence, or an `if`/`else` between an open and a closed fence in the block
    /// view, puts the idle frame over 6,107.
    @Test func aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid() throws {
        #if canImport(Darwin)
        for highlighter in [BasicCodeHighlighter() as (any MarkdownCodeHighlighter)?, nil] {
            let idle = try idleFrame(highlighter: highlighter)
            #expect(idle.requests == 4, "idle requests \(idle.requests)")
            if deterministic { #expect(idle.allocations <= 6_107, "idle closed fence \(idle.allocations)") }
        }
        let app = try plainApp()
        #expect(app.idleRequests == 3 && app.writeRequests == 3, "\(app)")
        if deterministic {
            #expect(app.idleAllocations <= 2_062, "idle \(app.idleAllocations)")
            #expect(app.writeAllocations <= 4_092, "write \(app.writeAllocations)")
        }
        #endif
    }
}
