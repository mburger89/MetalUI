import Foundation
@testable import MetalUI
import MetalUICore
import MetalUIPlatform
import MetalUITesting
#if canImport(Darwin)
import MetalUITestSupport
#endif
import Testing

// The code fence copy button's help and feedback timer (`BM-U`, record 542).

private let verifyNote: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the counts are not its to read"

@MainActor private func feedbackWindow(_ source: String) throws -> TestWindow {
    var theme = MarkdownTheme()
    theme.showsCodeCopyButton = true
    let document = MarkdownDocument(parsing: source)
    let window = try TestWindow(size: sz(300, 600), textSystem: { harnessTextSystem() }) {
        VStack(alignment: .leading, spacing: Pixels(0)) { MarkdownView(document).markdownTheme(theme) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    markdownSettle(window, frames: 3)
    return window
}

@MainActor private func button(_ window: TestWindow) throws -> TestElement {
    try #require(try window.elements(where: { $0.label == "Copy code" || $0.label == "Copied" }).first)
}

/// Hovers `element` and lets the tooltip's delay pass.
@MainActor private func rest(_ window: TestWindow, on element: TestElement) {
    window.hover(at: Point(x: Pixels(element.frame.origin.x.value + element.frame.size.width.value / 2),
                           y: Pixels(element.frame.origin.y.value + element.frame.size.height.value / 2)))
    window.advance(by: 0.1)
    window.advance(by: TooltipPlacement.delay)
}

/// **BM-U, test 1.** The button's help is "Copy code" (accessibility hint and tooltip).
/// Mutation: no `.help`.
@Test @MainActor func theCopyButtonHasHelp() throws {
    let window = try feedbackWindow("```\ncode\n```")
    #expect(try button(window).hint == "Copy code")
    rest(window, on: try button(window))
    #expect(window.window.visibleTooltip?.text == "Copy code")
}

/// **BM-U, test 2.** After a press the help is "Copied", and "Copy code" again after 1.5 s.
/// Mutation: the help text fixed.
@Test @MainActor func theHelpReadsCopiedWhileTheFeedbackShows() throws {
    let window = try feedbackWindow("```\ncode\n```")
    try window.click(try button(window))
    window.advanceFrames(2)
    #expect(try button(window).hint == "Copied")
    window.advance(by: 1.6)
    window.advanceFrames(2)
    #expect(try button(window).hint == "Copy code")
}

/// **BM-U, test 3.** The wait draws nothing: after the press's frames, no frame until the deadline, then exactly one.
/// Mutation: an animation as the timer (`noteActiveAnimation`); no deadline noted (the last count is 0).
@Test @MainActor func theFeedbackWaitDrawsNoFrame() throws {
    let window = try feedbackWindow("```\ncode\n```")
    try window.click(try button(window))
    window.advanceFrames(3)
    #expect(try button(window).label == "Copied")
    let pressed = window.framesDrawn
    window.advanceFrames(60)   // 1 s of ticks, inside the 1.5 s
    window.advance(by: 0.3)
    #expect(window.framesDrawn == pressed, "drew \(window.framesDrawn - pressed) frames while waiting")
    window.advance(by: 0.3)
    #expect(window.framesDrawn == pressed + 1, "drew \(window.framesDrawn - pressed) at the deadline")
    window.advanceFrames(30)
    #expect(window.framesDrawn == pressed + 1, "drew \(window.framesDrawn - pressed) after it")
    #expect(try button(window).label == "Copy code")
}

/// **BM-U, test 6.** The record: a fresh one adopts the count and shows nothing (a button back after being culled must not
/// say "Copied" again), a new count starts the look, a second restarts it, and it ends at 1.5 s. Mutations: a fresh record
/// that starts the look; `until` not moved by a second press.
@Test func theCopyRecordStartsOnlyOnANewPress() {
    let fresh = MarkdownCopyRecord.next(nil, presses: 3, now: 10)
    #expect(fresh == MarkdownCopyRecord(presses: 3, until: nil))
    let pressed = MarkdownCopyRecord.next(fresh, presses: 4, now: 11)
    #expect(pressed.until == 12.5)
    #expect(MarkdownCopyRecord.next(pressed, presses: 4, now: 12.4).until == 12.5)
    #expect(MarkdownCopyRecord.next(pressed, presses: 5, now: 12).until == 13.5)
    #expect(MarkdownCopyRecord.next(pressed, presses: 4, now: 12.5).until == nil)
}

/// **BM-U, test 4.** A frame drawn inside the wait for another reason keeps the deadline: the revert still comes at 1.5 s
/// with nothing else asking. Mutation: no retention taint (the replayed fence drops the wake).
@Test @MainActor func anUnrelatedRedrawKeepsTheDeadline() throws {
    let window = try feedbackWindow("```\ncode\n```")
    try window.click(try button(window))
    window.advanceFrames(3)
    window.window.setNeedsRedraw()
    window.advanceFrames(1)
    window.window.setNeedsRedraw()
    window.advanceFrames(1)
    let before = window.framesDrawn
    window.advance(by: 1.6)
    #expect(window.framesDrawn == before + 1)
    #expect(try button(window).label == "Copy code")
}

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
    // Master (`989d2ee2`), measured by this test on its sources under `SWIFT_DETERMINISTIC_HASHING=1`.
    #expect(off.idleRequests == 1 && on.idleRequests == 1, "\(off); \(on)")
    #expect(off.tokenRequests == 6 && on.tokenRequests == 6, "\(off); \(on)")
    #expect(on.buttons == 12)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(off.idleAllocations <= 52_164 && off.tokenAllocations <= 93_996, "off \(off)")
        #expect(on.idleAllocations <= 54_543 && on.tokenAllocations <= 96_559, "on \(on)")
    }
}
#endif
