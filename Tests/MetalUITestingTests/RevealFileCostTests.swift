import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// Record 521 (`AS-Y`): reading `\.revealFile` without calling it costs what reading any other environment value costs.
// A **same-process control**: the same tree of `.equatable()` rows, each declaring one `@Environment` property and
// reading it in its body, `\.revealFile` against `\.displayScale`. No absolute allocation pin: those differ by host (a
// first version pinned master's counts measured on one Mac and failed CI's macOS job). Element requests are pinned
// exactly; they do not. A row that declares no `@Environment` at all is not the control: any declared property costs
// 16 allocations a row on a skipped frame (4928 against 5408 for thirty rows), `\.displayScale` as `\.revealFile`.

@Observable @MainActor private final class CostModel { var version = 0 }

private struct RevealingRow: Component, Equatable {
    let index: Int
    let model: CostModel
    @Environment(\.revealFile) var revealFile
    var content: some ElementGroup {
        _ = revealFile
        return Text("file \(index) v\(model.version)").frame(height: Pixels(20))
    }
    nonisolated static func == (lhs: RevealingRow, rhs: RevealingRow) -> Bool {
        lhs.index == rhs.index && lhs.model === rhs.model
    }
}

private struct OtherReadingRow: Component, Equatable {
    let index: Int
    let model: CostModel
    @Environment(\.displayScale) var displayScale
    var content: some ElementGroup {
        _ = displayScale
        return Text("file \(index) v\(model.version)").frame(height: Pixels(20))
    }
    nonisolated static func == (lhs: OtherReadingRow, rhs: OtherReadingRow) -> Bool {
        lhs.index == rhs.index && lhs.model === rhs.model
    }
}

private struct RevealingLibrary: Component {
    let model: CostModel
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { RevealingRow(index: $0, model: model).equatable() } }
    }
}

private struct OtherReadingLibrary: Component {
    let model: CostModel
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { OtherReadingRow(index: $0, model: model).equatable() } }
    }
}

private struct FrameCost {
    var idleRequests = 0, idle = Int.max, changedRequests = 0, changed = Int.max
}

#if canImport(Darwin)
/// The least allocations of three fresh windows: a settled idle redraw, and the frame after an `@Observable` write.
@MainActor private func cost<Page: ElementGroup>(_ page: @escaping @MainActor (CostModel) -> Page) async throws -> FrameCost {
    var least = FrameCost()
    for _ in 0..<3 {
        let model = CostModel()
        let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: Pixels(0)) { page(model) } }
        try await w.runUntilIdle()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        w.window.setNeedsRedraw()
        least.idle = min(least.idle, try #require(countAllocations { w.tick() }))
        least.idleRequests = w.lastFrameWork.elementRequests
        model.version = 1
        w.tick()
        for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
        model.version = 2
        least.changed = min(least.changed, try #require(countAllocations { w.tick() }))
        least.changedRequests = w.lastFrameWork.elementRequests
    }
    return least
}
#endif

/// **AS-Y.** A window whose rows read the action allocates at most what one whose rows read `\.displayScale` does, idle
/// and after a write; on an idle frame both skip every row (one element request). **Mutations:** a `URLOpener` made
/// per frame (the action compares unequal every frame, so the reading rows are evaluated again), or the `Equatable`
/// conformance removed.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func readingTheRevealActionWithoutCallingItCostsNothing() async throws {
    #if canImport(Darwin)
    _ = try await cost { OtherReadingLibrary(model: $0) }  // warm the process's one-time caches
    _ = try await cost { RevealingLibrary(model: $0) }
    let control = try await cost { OtherReadingLibrary(model: $0) }
    let reading = try await cost { RevealingLibrary(model: $0) }
    print("AS-Y cost: control \(control), reading \(reading)")
    #expect(control.idleRequests == 1 && reading.idleRequests == 1, "rows skipped: \(reading)")
    #expect(control.changedRequests == 61 && reading.changedRequests == 61)
    #expect(reading.idle <= control.idle, "idle: \(reading.idle) against \(control.idle)")
    #expect(reading.changed <= control.changed, "after a write: \(reading.changed) against \(control.changed)")
    #endif
}
