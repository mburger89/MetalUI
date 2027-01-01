import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUITesting
#if canImport(Darwin)
import MetalUITestSupport
#endif
import Testing

// What `MarkdownTheme.codeCaptionForeground` costs (`BM-W`, record 551).

private let verifyNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the counts are not its to read"

#if canImport(Darwin)
private struct CaptionCost: Equatable, CustomStringConvertible {
    var idleRequests: Int, idleAllocations: Int, tokenRequests: Int, tokenAllocations: Int
    var description: String {
        "idle \(idleRequests) req / \(idleAllocations) alloc, token \(tokenRequests) req / \(tokenAllocations) alloc"
    }
}

/// A bottom-anchored transcript of three fenced replies with copy buttons, the last ending in an open fence; six tokens
/// grow that fence, so each rebuilds its caption and button. Requests are the most any token asked, allocations the
/// least of three fresh windows.
@MainActor private func captionCost(colour: Color?) throws -> CaptionCost {
    var best: CaptionCost?
    for _ in 0..<3 {
        let model = MarkdownTranscriptModel(documents: (0..<3).map {
            MarkdownDocument(parsing: markdownReply($0) + ($0 == 2 ? "\n\n```swift\nlet tail = 1" : ""))
        })
        model.theme.showsCodeCopyButton = true
        model.theme.codeCaptionForeground = colour
        let window = try markdownTranscript(model)
        markdownSettle(window, frames: 10)
        window.window.setNeedsRedraw()
        let idle = try #require(countAllocations { window.tick() })
        let idleRequests = window.lastFrameWork.elementRequests
        var token = 0, tokenRequests = 0
        for step in 0..<6 {
            model.documents[2].append("\nlet more = \(step)")
            window.window.setNeedsRedraw()
            let count = try #require(countAllocations { window.tick() })
            if step == 5 { token = count }
            tokenRequests = max(tokenRequests, window.lastFrameWork.elementRequests + window.lastFrameWork.redoneElementRequests)
        }
        var cost = CaptionCost(idleRequests: idleRequests, idleAllocations: idle, tokenRequests: tokenRequests, tokenAllocations: token)
        if let best {
            cost.idleAllocations = min(cost.idleAllocations, best.idleAllocations)
            cost.tokenAllocations = min(cost.tokenAllocations, best.tokenAllocations)
        }
        best = cost
    }
    return try #require(best)
}

/// **BM-W, test 5.** A set colour asks the elements of an unset one and allocates no more, on an idle frame and on a token
/// that rebuilds a fence. Unset measured against master's sources by this test is in record 551; in the suite it is held by
/// `aMarkdownViewWithNoImageProviderCostsWhatItDid` and `anUnclickedCopyButtonCostsWhatItDid`, whose pins did not move.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func theCaptionColourCostsNothingOverSecondary() throws {
    let unset = try captionCost(colour: nil)
    let set = try captionCost(colour: Color(red: 0.6, green: 0.6, blue: 0.7))
    print("CAPTIONCOST unset: \(unset)")
    print("CAPTIONCOST set: \(set)")
    #expect(unset.idleRequests == set.idleRequests && unset.tokenRequests == set.tokenRequests, "\(unset); \(set)")
    #expect(unset.idleRequests == 1, "\(unset)")
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(set.idleAllocations <= unset.idleAllocations, "unset \(unset); set \(set)")
        #expect(set.tokenAllocations <= unset.tokenAllocations, "unset \(unset); set \(set)")
    }
}
#endif
