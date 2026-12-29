import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUITesting
import MetalUITestSupport
import Testing

// What a Markdown table costs (`BM-T`, record 540). Written against public API that exists on master, so the same file
// measured master. With `origin/master`'s sources: headed 1 / 39 element requests and 2,638 / 13,848 allocations idle /
// token; headerless (the empty band drawn) 1 / 39 and 2,473 / 12,671. `BM-T` leaves the headed table's requests and idle
// allocations at master's and adds 2 or 3 allocations (13,850 or 13,851 by run) to the token frame that rebuilds the table:
// debug-build allocations of the body's added locals, not reduced by any of four shapes tried (record 540).

private let verifyNote: Comment = Comment(rawValue:
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit: the counts this test pins are not theirs to read (BM-M)")

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

private typealias Cost = (idleRequests: Int, idleAllocations: Int, tokenRequests: Int, tokenAllocations: Int)

private func reply(headed: Bool) -> String {
    let header = headed ? "| name | n | note |" : "|   |   |   |"
    return header + "\n|:--|--:|:-:|\n| r1 | 1 | one |\n| r2 | 2 | two |\n| r3 | 3 | three |\n| r4 | 4 | still"
}

@MainActor private func measureCost(headed: Bool) throws -> Cost {
    #if canImport(Darwin)
    let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: reply(headed: headed))])
    let window = try markdownTranscript(model)
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { window.tick() })
    let idleRequests = window.lastFrameWork.elementRequests
    model.documents[0].append(" streaming")
    window.window.setNeedsRedraw()
    let token = try #require(countAllocations { window.tick() })
    return (idleRequests, idle, window.lastFrameWork.elementRequests, token)
    #else
    return (0, 0, 0, 0)
    #endif
}

/// The least of three fresh windows, field by field (record 509).
@MainActor private func leastCost(headed: Bool) throws -> Cost {
    var least = try measureCost(headed: headed)
    for _ in 1..<3 {
        let next = try measureCost(headed: headed)
        #expect(next.idleRequests == least.idleRequests && next.tokenRequests == least.tokenRequests, "\(next) \(least)")
        least.idleAllocations = min(least.idleAllocations, next.idleAllocations)
        least.tokenAllocations = min(least.tokenAllocations, next.tokenAllocations)
    }
    return least
}

/// A four-row, three-column table: its idle frame and a token streamed into its last cell. A headed table costs master's
/// element requests and idle allocations and at most 3 more on the token frame; a headerless one is pinned at its own.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func aMarkdownTableCostsWhatItDid() throws {
    #if canImport(Darwin)
    let full = try leastCost(headed: true)
    let bare = try leastCost(headed: false)
    #expect(bare.idleRequests == 1 && bare.tokenRequests == 32, "\(bare)")
    #expect(full.idleRequests == 1 && full.tokenRequests == 39, "\(full)")
    if deterministic {
        #expect(full.idleAllocations <= 2_638, "idle \(full.idleAllocations)")
        #expect(full.tokenAllocations <= 13_851, "token \(full.tokenAllocations)")
        #expect(bare.idleAllocations <= 2_215, "headless idle \(bare.idleAllocations)")
        #expect(bare.tokenAllocations <= 11_791, "headless token \(bare.tokenAllocations)")
    }
    #endif
}
