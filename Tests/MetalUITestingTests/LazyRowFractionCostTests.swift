import Foundation
import MetalUI
#if canImport(Darwin)
import MetalUITestSupport
#endif
import MetalUITesting
import Testing

// `FS-AC`, record 537: what a lazy stack and grid of **whole-point** rows cost. Element requests are master's
// (f1e4a69a), exactly. Allocations of an idle redraw and a wheel step are ceilings at what CI's macOS full run reads;
// this Mac reads lower, and against master's sources here they did not rise (record 537). The first frame's and an
// append's allocations move with what ran before them, so they are not pinned. Darwin only (`countAllocations`).

private func lfcAllocations(_ body: () -> Void) -> Int {
    #if canImport(Darwin)
    return countAllocations(body) ?? 0
    #else
    body()
    return 0
    #endif
}

private struct LFCRoot: Component {
    let side: RPSide
    let grid: Bool
    var content: some ElementGroup {
        let extra = Int(side.inputs.offset)
        ScrollView {
            if grid {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) { rows(extra) }
            } else {
                LazyVStack { rows(extra) }
            }
        }
        .defaultScrollAnchor(.bottom)
    }
    func rows(_ extra: Int) -> some ElementGroup {
        ForEach(0..<(2000 + extra), id: \.self) { i in Text("row \(i)").frame(height: Pixels(30)) }
    }
}

/// Element requests and allocations of the first frame, an idle redraw, a wheel step and an append (each the second of
/// its kind, so no table grows inside a measurement).
@MainActor private func costs(grid: Bool) async throws -> [(requests: Int, allocations: Int)] {
    let side = RPSide()
    var out: [(Int, Int)] = []
    var made: TestWindow?
    let first = lfcAllocations {
        made = try? TestWindow(size: sz(400, 600), textSystem: harnessTextSystem) {
            VStack(spacing: 0) { LFCRoot(side: side, grid: grid) }
        }
        made?.window.setNeedsRedraw(); made?.tick()
    }
    let window = try #require(made)
    out.append((window.lastFrameWork.elementRequests, first))
    for _ in 0..<6 { window.window.setNeedsRedraw(); window.tick() }
    func measure(_ body: () -> Void) {
        body()
        window.window.setNeedsRedraw(); window.tick()
        let allocations = lfcAllocations { body() }
        out.append((window.lastFrameWork.elementRequests, allocations))
        window.window.setNeedsRedraw(); window.tick()
    }
    measure { window.window.setNeedsRedraw(); window.tick() }
    measure { window.scroll(at: pt(200, 300), byDeltaX: 0, deltaY: 40) }
    measure { side.inputs.offset += 1; window.window.setNeedsRedraw(); window.tick() }
    return out
}

@Test(.enabled(if: !rsVerifying, "verify mode builds a replayed frame twice: its counts are not this test's to read"), arguments: [false, true]) @MainActor func aWholeRowLazyContainerCostsWhatItDid(grid: Bool) async throws {
    let cost = try await costs(grid: grid)
    // In order: first frame, idle, wheel step, append.
    let requests = grid ? [74, 74, 86, 86] : [38, 38, 44, 44]
    let ceilings = grid ? [1: 9_890, 2: 12_343] : [1: 5_025, 2: 6_260]
    #expect(cost.map(\.requests) == requests)
    guard ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" else { return }
    for (index, ceiling) in ceilings { #expect(cost[index].allocations <= ceiling, "arm \(index): \(cost[index].allocations)") }
}
