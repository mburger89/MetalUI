import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// Record 520 (`AS-Y`): a window that never reveals a file costs what it cost on master `bd953c74`. The numbers are
// master's, measured in a detached worktree of it with this file (a debug build, `--build-system native`, the harness
// text system, `SWIFT_DETERMINISTIC_HASHING=1`): thirty text rows, settled, then one idle redraw and one frame after
// an `@Observable` write. The file names nothing of `AS-Y`, so it builds on master unchanged. **No controls, clicks or
// element queries**: a first version with them counted 20 and 452 allocations more on CI's macOS than on the Mac that
// wrote it (element requests equal); this shape is `CMG-H`'s, whose numbers agree on both.

@Observable @MainActor private final class CostModel { var version = 0 }

private struct CostLibrary: Component {
    let model: CostModel
    var content: some ElementGroup {
        VStack(spacing: Pixels(0)) {
            ForEach(0..<30, id: \.self) { Text("file \($0) v\(model.version)").frame(height: Pixels(20)) }
        }
    }
}

/// **AS-Y.** Element requests exactly, allocations at most (under `SWIFT_DETERMINISTIC_HASHING=1`).
/// **Mutation:** a `URLOpener` made per frame instead of the window's one raises both counts by one.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"))
@MainActor func aWindowThatNeverRevealsAFileCostsWhatItDid() async throws {
    #if canImport(Darwin)
    let model = CostModel()
    let w = try harnessWindow(size: sz(200, 200)) { VStack(spacing: Pixels(0)) { CostLibrary(model: model) } }
    try await w.runUntilIdle()
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    w.window.setNeedsRedraw()
    let idle = try #require(countAllocations { w.tick() })
    let idleRequests = w.lastFrameWork.elementRequests
    model.version = 1
    w.tick()
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    model.version = 2
    let changed = try #require(countAllocations { w.tick() })
    let changedRequests = w.lastFrameWork.elementRequests
    print("AS-Y cost: idle \(idleRequests) requests \(idle) allocations, after a write \(changedRequests) requests \(changed) allocations")
    #expect(idleRequests == 61 && changedRequests == 61)
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(idle <= 7753 && changed <= 20501)
    }
    #endif
}
