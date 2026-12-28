import Foundation
import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// What `.leftToRightWords` costs (ruling TE-BA, record 536): nothing when unwritten, and nothing over left-to-right
// text when written. Element requests are pinned at master's; allocations are compared with a
// `.leftToRightWords(false)` control in the same process, since absolute counts differ between machines.

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

private let counted: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit"

@MainActor private func column() -> some Element {
    VStack(alignment: .leading, spacing: Pixels(4)) {
        Text("A first paragraph long enough to wrap onto a second and a third line in this narrow column, surely.")
        Text("rm -rf /usr/local/bin --force && echo 12").lineLimit(1)
        Text("Bold ").bold() + Text("and plain, wrapping onto another line so that the styled path runs too.")
        ProposalText("A proposal text that also wraps at the width it is offered here, twice over.")
        Text("Selectable, été 漢字.").textSelection(.enabled)
    }
}

private enum Written: String { case nothing, off, on }

@MainActor private func page(_ written: Written) throws -> TestWindow {
    switch written {
    case .nothing: try harnessWindow(size: sz(300, 500), recordsLayout: false) { column() }
    case .off: try harnessWindow(size: sz(300, 500), recordsLayout: false) { column().leftToRightWords(false) }
    case .on: try harnessWindow(size: sz(300, 500), recordsLayout: false) { column().leftToRightWords() }
    }
}

#if canImport(Darwin)
/// The least of three windows' first frame, idle frame and frame after a click, and the requests of the drawn ones.
@MainActor private func cost(_ written: Written) throws -> (requests: [Int], first: Int, idle: Int, redraw: Int) {
    var least = (first: Int.max, idle: Int.max, redraw: Int.max)
    var requests: [Int] = []
    for _ in 0..<3 {
        var made: TestWindow?
        least.first = min(least.first, try #require(countAllocations { made = try? page(written) }))
        let window = try #require(made)
        requests = [window.lastFrameWork.elementRequests]
        for _ in 0..<6 { window.window.setNeedsRedraw(); window.tick() }
        window.window.setNeedsRedraw()
        least.idle = min(least.idle, try #require(countAllocations { window.tick() }))
        requests.append(window.lastFrameWork.elementRequests)
        window.click(at: pt(10, 300))
        window.window.setNeedsRedraw()
        least.redraw = min(least.redraw, try #require(countAllocations { window.tick() }))
    }
    return (requests, least.first, least.idle, least.redraw)
}
#endif

@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, counted)) @MainActor
func aPageWithNoLeftToRightWordsOrNoRightToLeftTextCostsWhatItDid() throws {
    #if canImport(Darwin)
    _ = try cost(.off)   // warm the process: fonts and tables made once
    let plain = try cost(.nothing), control = try cost(.off), on = try cost(.on)
    print("LTRWORDS-COST nothing=\(plain) off=\(control) on=\(on) deterministic=\(deterministic)")
    #expect(plain.requests == [5, 5], "\(plain.requests)")
    #expect(control.requests == plain.requests, "\(control.requests)")
    #expect(on.requests == plain.requests, "\(on.requests)")
    if deterministic {
        #expect(plain.idle <= control.idle, "idle \(plain.idle) against \(control.idle)")
        #expect(plain.redraw <= control.redraw, "after a click \(plain.redraw) against \(control.redraw)")
        #expect(on.idle <= control.idle, "idle \(on.idle) against \(control.idle)")
        #expect(on.redraw <= control.redraw, "after a click \(on.redraw) against \(control.redraw)")
        #expect(on.first <= control.first, "first frame \(on.first) against \(control.first)")
    }
    #endif
}
