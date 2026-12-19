import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Testing

// What a Markdown view with no image provider set costs, with and without images in the text (`BM-S`, record 503). Written
// against public API that exists on master, so the same file measures master: the pins are master's numbers.

private let verifyNote: Comment = Comment(rawValue:
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit: the counts this test pins are not theirs to read (BM-M)")

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

/// A reply with `images` image-only paragraphs among its text, an inline image in a sentence, and a last paragraph a token
/// can be appended to.
func markdownImageReply(images: Bool, rules: Bool = false) -> String {
    var out = markdownReply(1, blocks: 10)
    if rules {
        out += "\n\n---\n\nA paragraph between rules.\n\n***\n\nAnother one.\n\n___\n\nThe tail paragraph is still"
    } else if images {
        out += "\n\n![A chart of requests](https://example.com/chart.png \"Requests\")\n\n"
        out += "Here is an inline ![icon](https://example.com/i.png) image in a sentence.\n\n"
        out += "![](https://example.com/plain.png)\n\nThe tail paragraph is still"
    } else {
        out += "\n\nThe tail paragraph is still"
    }
    return out
}

/// The least of `samples` fresh-window measurements, field by field, each sample's element requests required to be equal.
/// CI's counts miss a pin by exactly +2 on one sample now and then (never down, never twice in a run): a real regression
/// raises every sample, so the minimum drops the stray without loosening any pin (record 509).
@MainActor private func leastCost(images: Bool, rules: Bool = false, samples: Int = 3) throws
    -> (idleRequests: Int, idleAllocations: Int, tokenRequests: Int, tokenAllocations: Int) {
    var least = try measureCost(images: images, rules: rules)
    for _ in 1..<samples {
        let next = try measureCost(images: images, rules: rules)
        #expect(next.idleRequests == least.idleRequests && next.tokenRequests == least.tokenRequests, "\(next) \(least)")
        least.idleAllocations = min(least.idleAllocations, next.idleAllocations)
        least.tokenAllocations = min(least.tokenAllocations, next.tokenAllocations)
    }
    return least
}

@MainActor private func measureCost(images: Bool, rules: Bool = false) throws -> (idleRequests: Int, idleAllocations: Int, tokenRequests: Int, tokenAllocations: Int) {
    #if canImport(Darwin)
    let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: markdownReply(0)),
                                                    MarkdownDocument(parsing: markdownImageReply(images: images, rules: rules))])
    let window = try markdownTranscript(model)
    markdownSettle(window, frames: 10)
    window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { window.tick() })
    let idleRequests = window.lastFrameWork.elementRequests
    model.documents[1].append(" streaming")
    window.window.setNeedsRedraw()
    let token = try #require(countAllocations { window.tick() })
    return (idleRequests, idle, window.lastFrameWork.elementRequests, token)
    #else
    return (0, 0, 0, 0)
    #endif
}

/// A transcript of two replies with no provider set, the second with and without image paragraphs: its idle frame and a
/// streamed token cost master's element requests (exact) and no more allocations than the pins. The pins are the counts
/// since record 509 took out the lazy stack's `Set<AnyHashable>` boxing (nine fewer a frame than master's 24,091, 27,406 and
/// 27,702 idle), under `SWIFT_DETERMINISTIC_HASHING=1`: before it a hash collision between two unit keys in that set made
/// `AnyHashable.==` box both keys, two allocations a comparison, and where the keys collided followed the set's address,
/// so CI read two more than the pin on some samples. Each configuration is the least of three fresh windows (`leastCost`):
/// the first window of a process pays a one-off 47 allocations on a streamed token. Mutations: an eighth arm in
/// `MarkdownBlockView`'s switch (idle +90, which moves the common blocks one `EitherGroup` level down); a stored
/// `MarkdownView` field beside `hooks` (idle +2); `LazyStackEngine`'s `seen` as a `Set<AnyHashable>` again (idle +9).
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func aMarkdownViewWithNoImageProviderCostsWhatItDid() throws {
    #if canImport(Darwin)
    let plain = try leastCost(images: false)
    let withImages = try leastCost(images: true)
    let withRules = try leastCost(images: false, rules: true)
    #expect(plain.idleRequests == 1 && plain.tokenRequests == 6, "\(plain)")
    #expect(withImages.idleRequests == 1 && withImages.tokenRequests == 6, "\(withImages)")
    #expect(withRules.idleRequests == 1 && withRules.tokenRequests == 6, "\(withRules)")
    if deterministic {
        #expect(plain.idleAllocations <= 24_082, "idle \(plain.idleAllocations)")
        #expect(plain.tokenAllocations <= 32_411, "token \(plain.tokenAllocations)")
        #expect(withImages.idleAllocations <= 27_397, "idle with images \(withImages.idleAllocations)")
        #expect(withImages.tokenAllocations <= 36_549, "token with images \(withImages.tokenAllocations)")
        // Three thematic breaks: master's were 27,636 / 37,057. The image shares the rule's `switch` arm, so a rule sits one
        // `EitherGroup` level deeper (about 22 allocations a rule a frame); the user accepted that on 2026-12-11 (BM-S item 4).
        #expect(withRules.idleAllocations <= 27_693, "idle with rules \(withRules.idleAllocations)")
        #expect(withRules.tokenAllocations <= 37_162, "token with rules \(withRules.tokenAllocations)")
    }
    #endif
}
