import Foundation
@testable import MetalUI
import MetalUIMarkdown
import MetalUITesting
import MetalUITestSupport
import Testing

// What a link costs a Markdown view and a `Text` (`BM-V`, record 547). Element requests are master's, taken at `23a24366b`,
// and exact. Allocations are compared with a control in the same process, never a literal: a frame with links read
// differently on CI's macOS than on the machine the numbers were taken on (record 547).

private let verifyNote: Comment = Comment(rawValue:
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit: the counts this test pins are not theirs to read (BM-M)")

private typealias Cost = (idleRequests: Int, idleAllocations: Int, changedRequests: Int, changedAllocations: Int)

/// A reply with a plain link in a paragraph, a list item and a table cell, among bold and code outside them.
private func linkReply(_ link: String) -> String {
    markdownReply(1, blocks: 10) + "\n\nSee \(link) and `code` and **bold** here.\n\n- \(link)\n\n"
        + "| a | b |\n|:--|:--|\n| \(link) | x |\n\nThe tail paragraph is still"
}

/// An idle redraw and a streamed token of a transcript whose second reply holds `link` three times.
@MainActor private func markdownCost(_ link: String) throws -> Cost {
    #if canImport(Darwin)
    let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: markdownReply(0)),
                                                    MarkdownDocument(parsing: linkReply(link))])
    let window = try markdownTranscript(model)
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { window.tick() })
    let idleRequests = window.lastFrameWork.elementRequests
    model.documents[1].append(" streaming")
    window.window.setNeedsRedraw()
    let changed = try #require(countAllocations { window.tick() })
    return (idleRequests, idle, window.lastFrameWork.elementRequests, changed)
    #else
    return (0, 0, 0, 0)
    #endif
}

/// A redraw of eight `Text`s with a plain link each, none retained: the link regions are registered every frame.
@MainActor private func textCost() throws -> Cost {
    #if canImport(Darwin)
    let text = try AttributedString(markdown: "see [docs](https://x.org) now")
    let window = try TestWindow(size: sz(420, 500), textSystem: harnessTextSystem) {
        VStack { ForEach(Array(0..<8), id: \.self) { _ in Text(text) } }
    }
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { window.tick() })
    let requests = window.lastFrameWork.elementRequests
    window.window.setNeedsRedraw()
    let again = try #require(countAllocations { window.tick() })
    return (requests, idle, window.lastFrameWork.elementRequests, again)
    #else
    return (0, 0, 0, 0)
    #endif
}

/// A plain link and a styled one ask master's element requests, in a Markdown view and in a `Text`.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func aLinkAsksMastersElementRequests() throws {
    #if canImport(Darwin)
    for link in ["[the docs](https://x.org)", "[the `a/b.txt` **docs**](https://x.org)"] {
        let markdown = try markdownCost(link)
        #expect(markdown.idleRequests == 1 && markdown.changedRequests == 6, "\(link) \(markdown)")
    }
    let text = try textCost()
    #expect(text.idleRequests == 8 && text.changedRequests == 8, "\(text)")
    #endif
}

/// Keeping a link's styles allocates no more than flattening it did (the flag off is master's path), for a paragraph with no
/// link and one with a plain link. Mutation: build the flattened units in the keeping branch too.
@Test @MainActor func keepingLinkStylesAllocatesNoMoreThanFlattening() throws {
    #if canImport(Darwin)
    for source in ["words with `code` and **bold** and no link", "see [the docs](https://x.org) and `code` here"] {
        func cost(_ keeping: Bool) throws -> Int {
            var least = Int.max
            for _ in 0..<5 {
                least = min(least, try #require(countAllocations {
                    _ = parseInlineMarkdown(source, keepingLinkStyles: keeping)
                }))
            }
            return least
        }
        let kept = try cost(true), flattened = try cost(false)
        #expect(kept <= flattened && kept > 0, "\(source): \(kept) against \(flattened)")
    }
    #endif
}

/// A streamed token into a paragraph of three styled links costs the same whether each grouping walk is made once or
/// seventeen times: the walk allocates nothing, and the walks ran in the measured frame. Mutations: one array per walk;
/// 1,024 arrays per walk.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func theLinkGroupingWalkAllocatesNothing() throws {
    #if canImport(Darwin)
    let source = "See [the `a/b.txt` **docs**](https://x.org), [*more* `of` it](https://y.org) and "
        + "[**one** `two` *three*](https://z.org) is still"
    func cost(walks: Int) throws -> (requests: Int, allocations: Int, steps: Int) {
        var least = (requests: 0, allocations: Int.max, steps: 0)
        for _ in 0..<3 {
            let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: source)])
            let window = try markdownTranscript(model)
            markdownSettle(window, frames: 10)
            model.documents[0].append(" streaming")
            window.window.setNeedsRedraw()
            LinkRuns.testingWalks = walks
            defer { LinkRuns.testingWalks = 1 }
            LinkRuns.testingSteps = 0
            let allocations = try #require(countAllocations { window.tick() })
            if allocations < least.allocations {
                least = (window.lastFrameWork.elementRequests, allocations, LinkRuns.testingSteps)
            }
        }
        return least
    }
    let once = try cost(walks: 1), often = try cost(walks: 17)
    #expect(once.steps > 0 && often.steps == once.steps * 17, "the walks run in the measured frame: \(once) \(often)")
    #expect(once.requests == 6 && often.requests == 6, Comment(rawValue: "\(once) \(often)"))
    print("link walk cost: \(once) \(often)")
    #expect(often.allocations == once.allocations && once.allocations > 0, "\(once) against \(often)")
    #endif
}
