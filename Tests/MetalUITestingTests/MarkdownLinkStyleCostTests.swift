import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUITesting
import MetalUITestSupport
import Testing

// What a link costs a Markdown view and a `Text` (`BM-V`, record 547). Written against public API that exists on master, so
// the same file measures master: the pins of the plain-link arms are master's numbers, taken at `23a24366b`.

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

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

/// The least of `samples` fresh windows, field by field (record 509: a stray sample reads high, never low).
@MainActor private func least(_ samples: Int = 3, _ measure: @MainActor () throws -> Cost) throws -> Cost {
    var out = try measure()
    for _ in 1..<samples {
        let next = try measure()
        #expect(next.idleRequests == out.idleRequests && next.changedRequests == out.changedRequests, "\(next) \(out)")
        out.idleAllocations = min(out.idleAllocations, next.idleAllocations)
        out.changedAllocations = min(out.changedAllocations, next.changedAllocations)
    }
    return out
}

/// A plain link costs what it did on master, in a Markdown view and in a `Text`: element requests exact, allocations no
/// more.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func aPlainLinkCostsWhatItDid() throws {
    #if canImport(Darwin)
    let markdown = try least { try markdownCost("[the docs](https://x.org)") }
    let text = try least { try textCost() }
    #expect(markdown.idleRequests == 1 && markdown.changedRequests == 6, "\(markdown)")
    #expect(text.idleRequests == 8 && text.changedRequests == 8, "\(text)")
    if deterministic {
        #expect(markdown.idleAllocations <= 28_582 && markdown.changedAllocations <= 35_723, "\(markdown)")
        #expect(text.idleAllocations <= 13_741 && text.changedAllocations <= 13_741, "\(text)")
    }
    let styled = try least { try markdownCost("[the `a/b.txt` **docs**](https://x.org)") }
    // A styled link costs no more than the same link did flattened on master (28,714 idle, 35,960 a token).
    #expect(styled.idleRequests == 1 && styled.changedRequests == 6, "\(styled)")
    if deterministic {
        #expect(styled.idleAllocations <= 28_660 && styled.changedAllocations <= 35_945, "\(styled)")
    }
    #endif
}
