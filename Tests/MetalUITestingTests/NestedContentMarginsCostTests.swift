import Foundation
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// Record 516 (`CMG-H`): a scroller's content runs with no inherited content margins, written in place only when some are
// set. A margined scroller with no scroller inside it, and an unmargined one, cost what they cost on master `fc403b3f`.
// The numbers are master's, measured in a detached worktree of it with this file (a debug build, `--build-system native`,
// the harness text system, `SWIFT_DETERMINISTIC_HASHING=1`): the fixture is a 30-row scroller in 200 x 200, settled by six
// redrawn frames, an idle frame and one wheel step of -40.

enum NestedMarginCostKind: CaseIterable { case flexMargined, proposalMargined, flexPlain, proposalPlain }

private struct CostPage: Component {
    let kind: NestedMarginCostKind
    var content: some ElementGroup {
        switch kind {
        case .flexMargined:
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)) } } }
                .contentMargins(.bottom, Pixels(60), for: .scrollContent)
        case .proposalMargined:
            ProposalScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)) } } }
                .contentMargins(.bottom, Pixels(60), for: .scrollContent)
        case .flexPlain:
            ScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)) } } }
        case .proposalPlain:
            ProposalScrollView { VStack(spacing: Pixels(0)) { ForEach(0..<30, id: \.self) { Text("row \($0)").frame(height: Pixels(20)) } } }
        }
    }
}

@MainActor private func costWindow(_ kind: NestedMarginCostKind) throws -> TestWindow {
    try harnessWindow(size: sz(200, 200)) { VStack(spacing: Pixels(0)) { CostPage(kind: kind) } }
}

/// (idle requests, idle allocations, wheel requests, wheel allocations).
@MainActor private func measure(_ kind: NestedMarginCostKind) async throws -> [Int]? {
    #if canImport(Darwin)
    let w = try costWindow(kind)
    try await w.runUntilIdle()
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    w.window.setNeedsRedraw()
    let idle = try #require(countAllocations { w.tick() })
    let idleRequests = w.lastFrameWork.elementRequests
    w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -5)
    for _ in 0..<6 { w.window.setNeedsRedraw(); w.tick() }
    let wheel = try #require(countAllocations { w.scroll(at: pt(100, 100), byDeltaX: 0, deltaY: -40) })
    return [idleRequests, idle, w.lastFrameWork.elementRequests, wheel]
    #else
    return nil
    #endif
}

/// **CMG-H.** Master's numbers per kind: element requests exactly, allocations at most (under `SWIFT_DETERMINISTIC_HASHING=1`).
/// **Mutation:** `withoutContentMargins` writing the margins unconditionally or going through `withEnvironment` (a copy of
/// the whole values) raises the margined allocations; a margin-check dropped from the guard makes the plain kinds pay.
@Test(.enabled(if: !rsVerifying, "METALUI_VERIFY_RETAINED=1 compares every hit with a fresh run: the allocation count is not its to read"),
      arguments: NestedMarginCostKind.allCases)
@MainActor func aScrollerWithNoScrollerInsideCostsWhatItDid(kind: NestedMarginCostKind) async throws {
    #if canImport(Darwin)
    let got = try #require(try await measure(kind))
    let master: [NestedMarginCostKind: [Int]] = [
        .flexMargined: [62, 6679, 62, 6723], .proposalMargined: [62, 6593, 62, 6637],
        .flexPlain: [62, 6660, 62, 6704], .proposalPlain: [62, 6574, 62, 6618]
    ]
    print("CMG-H cost \(kind): \(got)")
    let expected = try #require(master[kind])
    #expect(got[0] == expected[0] && got[2] == expected[2], "\(kind) element requests \(got) against master's \(expected)")
    if ProcessInfo.processInfo.environment["SWIFT_DETERMINISTIC_HASHING"] == "1" {
        #expect(got[1] <= expected[1] && got[3] <= expected[3], "\(kind) allocations \(got) against master's \(expected)")
    }
    #endif
}
