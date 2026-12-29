import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 544 (`MN-BA`): what the tooltip's wait costs. Element requests are pinned at master `989d2ee2`'s; allocations
// are compared with a same-process control. No absolute allocation pin: those differ by host.

private struct PlainRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(4)) {
            ForEach(0..<12, id: \.self) { Button("Row \($0)") {} }
        }
    }
}

private struct HelpRows: Component {
    var content: some ElementGroup {
        VStack(spacing: Pixels(4)) {
            ForEach(0..<12, id: \.self) { Button("Row \($0)") {}.help("Help \($0)") }
        }
    }
}

private struct WaitCost: CustomStringConvertible {
    var redrawRequests = 0, redraw = Int.max, waitFrames = 0, wait = Int.max, pending = false
    var description: String { "redraw \(redrawRequests) requests \(redraw) allocations, wait \(waitFrames) frames \(wait) allocations" }
}

#if canImport(Darwin)
/// The least allocations of three fresh windows: a redraw at rest, and thirty ticks after a pointer move onto a row.
@MainActor private func cost<Page: ElementGroup>(_ page: @escaping @MainActor () -> Page) async throws -> WaitCost {
    var least = WaitCost()
    for _ in 0..<3 {
        let w = try harnessWindow(size: sz(300, 500)) { VStack(spacing: Pixels(0)) { page() } }
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        w.window.setNeedsRedraw()
        least.redraw = min(least.redraw, try #require(countAllocations { w.tick() }))
        least.redrawRequests = w.lastFrameWork.elementRequests
        let row = try #require(w.window.lastHitboxes.first { $0.handlers.onClick != nil }?.bounds)
        w.hover(at: pt(row.origin.x.value + row.size.width.value / 2, row.origin.y.value + row.size.height.value / 2))
        w.advance(by: 1.0 / 60)
        let drawn = w.framesDrawn
        least.wait = min(least.wait, try #require(countAllocations { w.advanceFrames(30) }))
        least.waitFrames = w.framesDrawn - drawn
        least.pending = w.window.tooltipTracker.isPending
    }
    return least
}
#endif

/// A window with no `.help` costs what it did, and a tooltip's thirty waiting ticks allocate what thirty ticks of that
/// idle window do, drawing nothing. **Mutation:** the early return for `awaitsADeadline` removed, or a wait drawing a frame.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aTooltipsWaitCostsWhatAnIdleWindowDoes() async throws {
    #if canImport(Darwin)
    _ = try await cost { HelpRows() }  // warm the process's one-time caches
    _ = try await cost { PlainRows() }
    let plain = try await cost { PlainRows() }
    let control = try await cost { PlainRows() }
    let help = try await cost { HelpRows() }
    print("MN-BA cost: plain \(plain), control \(control), help \(help)")
    #expect(help.pending && !plain.pending, "the move landed on a help row: \(help)")
    #expect(plain.redrawRequests == masterRequests && help.redrawRequests == masterRequests, "\(plain) \(help)")
    #expect(plain.redraw <= control.redraw, "redraw: \(plain.redraw) against \(control.redraw)")
    #expect(plain.waitFrames == 0 && help.waitFrames == 0, "\(plain) \(help)")
    #expect(help.wait <= plain.wait, "waiting ticks: \(help.wait) against \(plain.wait)")
    #endif
}

private let masterRequests = 37
