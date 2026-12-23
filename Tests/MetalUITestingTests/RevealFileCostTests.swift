import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 520 (`AS-Y`): a window that never reveals a file costs what it cost on master `bd953c74`. The numbers are
// master's, measured in a detached worktree of it with this file (a debug build, `--build-system native`, the harness
// text system, `SWIFT_DETERMINISTIC_HASHING=1`): ten rows of a label and a button, settled, then one idle redraw and
// one frame after a `@State` write. The file names nothing of `AS-Y`, so it builds on master unchanged.

private struct CostRow: Component {
    let index: Int
    @State var presses = 0
    var content: some ElementGroup {
        HStack {
            Text("file \(index): \(presses)")
            Button("Open \(index)") { presses += 1 }
        }
    }
}

private struct CostLibrary: Component {
    var content: some ElementGroup {
        VStack { ForEach(0..<10, id: \.self) { CostRow(index: $0) } }
    }
}

/// **AS-Y.** Element requests exactly, allocations at most (under `SWIFT_DETERMINISTIC_HASHING=1`).
/// **Mutation:** a per-window stamp or a per-frame object for the action raises the allocations.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aWindowThatNeverRevealsAFileCostsWhatItDid() async throws {
    #if canImport(Darwin)
    let w = try harnessWindow { VStack { CostLibrary() } }
    try await w.runUntilIdle()
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    w.window.setNeedsRedraw()
    let idle = try #require(countAllocations { w.tick() })
    let idleRequests = w.lastFrameWork.elementRequests
    let button = try w.element(label: "Open 3")
    try w.click(button)
    try await w.runUntilIdle()
    try w.click(button)
    try await w.runUntilIdle()
    let changed = try #require(countAllocations { try? w.click(button) })
    let changedRequests = w.lastFrameWork.elementRequests
    _ = try w.element(label: "file 3: 3")
    print("AS-Y cost: idle \(idleRequests) requests \(idle) allocations, after a write \(changedRequests) requests \(changed) allocations")
    #expect(idleRequests == 51 && changedRequests == 51)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(idle <= 6930 && changed <= 13220)
    }
    #endif
}
