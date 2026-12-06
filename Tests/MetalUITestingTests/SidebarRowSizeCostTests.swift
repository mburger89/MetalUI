import Foundation
@testable import MetalUI
import MetalUICore
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 477 (feat/sidebar-list-style), `OG-R`: `EnvironmentValues.sidebarRowSize`. SwiftUI's side is
// `docs/probes/swiftui-sidebar-row-size.swift`. An outline `List` whose app never writes the size must cost what it cost on
// master (`f5070e66`, measured with this fixture before the change), and one that writes `.medium` the same. Allocations are
// Darwin only (`countAllocations`).

private let srVerifyingNote: Comment =
    "METALUI_VERIFY_RETAINED=1 builds a replayed frame twice: the allocation counts are not its to read"

private struct CostNode: Identifiable {
    var id: Int
    var kids: [CostNode]?
}

private func costTree() -> [CostNode] {
    (0..<40).map { a in CostNode(id: a * 100, kids: (1...5).map { b in CostNode(id: a * 100 + b, kids: nil) }) }
}

private enum CostSize { case unset, medium, small }

@MainActor private func costWindow(_ size: CostSize) throws -> TestWindow {
    let tree = costTree()
    @MainActor func list() -> some ElementGroup {
        List(tree, children: \.kids) { node in ProposalText("n\(node.id)") }
    }
    let w: TestWindow
    switch size {
    case .unset: w = try harnessWindow(size: sz(300, 400)) { ProposalScrollView { list() } }
    case .medium: w = try harnessWindow(size: sz(300, 400)) { ProposalScrollView { list().environment(\.sidebarRowSize, .medium) } }
    case .small: w = try harnessWindow(size: sz(300, 400)) { ProposalScrollView { list().environment(\.sidebarRowSize, .small) } }
    }
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    return w
}

@MainActor private func measure(_ w: TestWindow, _ body: () -> Void) throws -> (requests: Int, allocations: Int) {
    var allocations = 0
    #if canImport(Darwin)
    allocations = try #require(countAllocations { body() })
    #else
    body()
    #endif
    return (w.lastFrameWork.elementRequests, allocations)
}

@MainActor private func numbers(_ size: CostSize) throws -> (idle: (requests: Int, allocations: Int), step: (requests: Int, allocations: Int)) {
    _ = try costWindow(size)   // warms the process-wide caches
    let w = try costWindow(size)
    let idle = try measure(w) { w.window.setNeedsRedraw(); w.tick() }
    let step = try measure(w) { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -64); w.tick() }
    return (idle, step)
}

/// **An outline `List` that never writes `sidebarRowSize` costs what it cost on master** (`f5070e66`, this fixture measured before the
/// change, `SWIFT_DETERMINISTIC_HASHING=1`: 76 element requests and 10,779 allocations for an idle frame, 86 and 28,565 for a wheel step;
/// the branch measured the same four numbers exactly, and without deterministic hashing the allocations wander by about 16, so the
/// ceilings leave 40). The size is read once per list in `requestLayout`, never per row. Mutation: the size read per row inside
/// `unitWrapper` (the idle frame's allocations exceed the ceiling by hundreds), or an `@Environment` field on the header.
@Test(.enabled(if: !rsVerifying, srVerifyingNote)) @MainActor func anOutlineWithNoSizeCostsWhatItCostOnMaster() throws {
    let unset = try numbers(.unset)
    #expect(unset.idle.requests == 76, "idle requests \(unset.idle.requests)")
    #expect(unset.step.requests == 86, "step requests \(unset.step.requests)")
    #if canImport(Darwin)
    #expect(unset.idle.allocations <= 10_779 + 40, "idle allocations \(unset.idle.allocations)")
    #expect(unset.step.allocations <= 28_565 + 40, "step allocations \(unset.step.allocations)")
    #endif
}

/// **Writing `.medium` costs what writing nothing does** (the same rows, the same requests; the environment scope itself adds a handful of
/// allocations, measured 4 idle and none on a step), and `.small` costs no more requests either. Mutation: the key read through a
/// dictionary walk per row.
@Test(.enabled(if: !rsVerifying, srVerifyingNote)) @MainActor func writingMediumCostsWhatWritingNothingDoes() throws {
    let unset = try numbers(.unset), medium = try numbers(.medium), small = try numbers(.small)
    #expect(medium.idle.requests == unset.idle.requests && medium.step.requests == unset.step.requests,
            "medium \(medium) against \(unset)")
    #expect(small.idle.requests >= unset.idle.requests - 20 && small.idle.requests <= unset.idle.requests + 20,
            "small shows more rows but the same kind of work: \(small)")
    #if canImport(Darwin)
    #expect(medium.idle.allocations <= unset.idle.allocations + 60, "idle \(medium.idle) against \(unset.idle)")
    #expect(medium.step.allocations <= unset.step.allocations + 60, "step \(medium.step) against \(unset.step)")
    #endif
}
