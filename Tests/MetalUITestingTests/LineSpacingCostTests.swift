import Foundation
import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// What a page of text with NO `.lineSpacing` costs (`TE-AZ`, record 535). Element requests are pinned at master's;
// allocations are compared with the same page under `.lineSpacing(0)` in the same process, since absolute counts
// differ between machines (master's and the branch's were equal where measured: 7123 idle, 7169 after a click).

private let deterministic = ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1"

private let counted: Comment = "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice and METALUI_VERIFY_LAYOUT_MEMO=1 recomputes every layout hit"

@MainActor private func column() -> some Element {
    VStack(alignment: .leading, spacing: Pixels(4)) {
        Text("A first paragraph long enough to wrap onto a second and a third line in this narrow column, surely.")
        Text("One\nTwo\nThree").lineLimit(2)
        Text("Bold ").bold() + Text("and plain, wrapping onto another line so that the styled path runs too.")
        ProposalText("A proposal text that also wraps at the width it is offered here, twice over.")
        TextEditor(text: .constant("an editor\nwith two lines")).frame(height: Pixels(60))
        TextField("vertical", text: .constant("a vertical field that wraps at its width"), axis: .vertical)
    }
}

@MainActor private func page(written: Bool) throws -> TestWindow {
    written
        ? try harnessWindow(size: sz(300, 500), recordsLayout: false) { column().lineSpacing(0) }
        : try harnessWindow(size: sz(300, 500), recordsLayout: false) { column() }
}

#if canImport(Darwin)
/// The least of three windows' idle frame and frame after a click, and the requests of each.
@MainActor private func cost(written: Bool) throws -> (requests: [Int], idle: Int, redraw: Int) {
    var least = (idle: Int.max, redraw: Int.max)
    var requests: [Int] = []
    for _ in 0..<3 {
        let window = try page(written: written)
        requests = [window.lastFrameWork.elementRequests]
        for _ in 0..<6 { window.window.setNeedsRedraw(); window.tick() }
        window.window.setNeedsRedraw()
        least.idle = min(least.idle, try #require(countAllocations { window.tick() }))
        requests.append(window.lastFrameWork.elementRequests)
        window.click(at: pt(10, 300))
        window.window.setNeedsRedraw()
        least.redraw = min(least.redraw, try #require(countAllocations { window.tick() }))
    }
    return (requests, least.idle, least.redraw)
}
#endif

@Test(.enabled(if: !rsVerifying && !layoutMemoVerifying, counted)) @MainActor
func aPageWithNoLineSpacingCostsWhatItDid() throws {
    #if canImport(Darwin)
    let plain = try cost(written: false), control = try cost(written: true)
    print("LINESPACING-COST plain=\(plain) control=\(control) deterministic=\(deterministic)")
    #expect(plain.requests == [7, 7], "\(plain.requests)")
    #expect(control.requests == plain.requests, "\(control.requests)")
    if deterministic {
        #expect(plain.idle <= control.idle, "idle \(plain.idle) against \(control.idle)")
        #expect(plain.redraw <= control.redraw, "after a click \(plain.redraw) against \(control.redraw)")
    }
    #endif
}
