import Foundation
import MetalUI
import MetalUICore
import MetalUITesting
#if canImport(Darwin)
import MetalUITestSupport
#endif
import Testing

// What the code fence copy button costs (`BM-U`, record 542).

private let verifyNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the counts are not its to read"

#if canImport(Darwin)
private struct CopyCost: Equatable, CustomStringConvertible {
    var idleRequests: Int, idleAllocations: Int, tokenRequests: Int, tokenAllocations: Int, buttons: Int
    var description: String {
        "idle \(idleRequests) req / \(idleAllocations) alloc, token \(tokenRequests) req / \(tokenAllocations) alloc, \(buttons) buttons"
    }
}

/// A bottom-anchored transcript of three fenced replies; six tokens grow the last one, so the earlier rows move.
/// Requests are the most any token asked, allocations the least of three fresh windows.
@MainActor private func copyCost(button: Bool) throws -> CopyCost {
    var best: CopyCost?
    for _ in 0..<3 {
        let model = MarkdownTranscriptModel(documents: (0..<3).map { MarkdownDocument(parsing: markdownReply($0 == 2 ? 777 : $0)) })
        model.theme.showsCodeCopyButton = button
        let window = try markdownTranscript(model)
        markdownSettle(window, frames: 10)
        window.window.setNeedsRedraw()
        let idle = try #require(countAllocations { window.tick() })
        let idleRequests = window.lastFrameWork.elementRequests
        var token = 0, tokenRequests = 0
        for step in 0..<6 {
            model.documents[2].append(" streaming some more words so that the paragraph wraps")
            window.window.setNeedsRedraw()
            let count = try #require(countAllocations { window.tick() })
            if step == 5 { token = count }
            tokenRequests = max(tokenRequests, window.lastFrameWork.elementRequests + window.lastFrameWork.redoneElementRequests)
        }
        let buttons = try window.elements(where: { $0.label == "Copy code" }).count
        var cost = CopyCost(idleRequests: idleRequests, idleAllocations: idle, tokenRequests: tokenRequests,
                            tokenAllocations: token, buttons: buttons)
        if let best {
            cost.idleAllocations = min(cost.idleAllocations, best.idleAllocations)
            cost.tokenAllocations = min(cost.tokenAllocations, best.tokenAllocations)
        }
        best = cost
    }
    return try #require(best)
}

/// **BM-U, test 5.** The cost of a transcript whose buttons are never clicked, against master's measured numbers.
@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, verifyNote)) @MainActor func anUnclickedCopyButtonCostsWhatItDid() throws {
    let off = try copyCost(button: false)
    let on = try copyCost(button: true)
    print("COPYCOST off: \(off)")
    print("COPYCOST on: \(on)")
    // Element requests are master's (`fd5882f8`). Allocations are pinned as what the twelve buttons add to the same
    // transcript in the same process, because the counts differ by toolchain (idle 52,164 off here, 53,331 on CI's macOS).
    // Added idle / a token: master 2,379 / 2,563; this button 2,403 / 2,619 here and 2,439 / 2,927 on CI; with `.help`'s
    // wrapper element 2,944 / 3,186 here. Measured under `SWIFT_DETERMINISTIC_HASHING=1`.
    #expect(off.idleRequests == 1 && on.idleRequests == 1, "\(off); \(on)")
    #expect(off.tokenRequests == 6 && on.tokenRequests == 6, "\(off); \(on)")
    #expect(on.buttons == 12)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(on.idleAllocations - off.idleAllocations <= 2_700, "off \(off); on \(on)")
        #expect(on.tokenAllocations - off.tokenAllocations <= 3_050, "off \(off); on \(on)")
    }
}
#endif
