#if canImport(Darwin)   // countAllocations is Darwin's malloc_logger (PA-J)
import MetalUITestSupport
import Testing
@testable import MetalUITerminalUI

/// The steady frames of a `TerminalView` with no fallback fonts (`TRM-BS`): an idle redraw and the frame after ASCII
/// output cost master's element requests and allocations exactly (measured on master `108a3e86`, record 464: a focused idle redraw 0 element requests and 545 allocations, the frame after one line of ASCII output 0 and 97, under `SWIFT_DETERMINISTIC_HASHING=1`). A first version stored the list on `TerminalView` and cost 547: one allocation per added stored property per view type.
@MainActor private func measure() async throws -> (idleRequests: Int, idleAllocations: Int, outputRequests: Int, outputAllocations: Int) {
    let rig = try TermRig()
    await rig.settle()
    await rig.focusTerminal()
    for _ in 0..<3 { rig.window.window.setNeedsRedraw(); rig.window.tick() }
    rig.window.window.setNeedsRedraw()
    let idle = try #require(countAllocations { rig.window.tick() })
    let idleRequests = rig.window.lastFrameWork.elementRequests
    for i in 0..<3 { rig.feed("warm \(i)\r\n"); await rig.frame() }
    rig.feed("hello world, plain ASCII output\r\n")
    await rig.pump()
    let output = try #require(countAllocations { rig.window.advance(by: 0.05) })
    return (idleRequests, idle, rig.window.lastFrameWork.elementRequests, output)
}

@MainActor @Test func aTerminalWithNoFallbackFontCostsMastersSteadyAndOutputFrames() async throws {
    let first = try await measure()
    let second = try await measure()
    #expect(first.idleRequests == second.idleRequests && first.outputRequests == second.outputRequests)
    #expect(first.idleRequests == 0 && first.outputRequests == 0, "element requests: \(first)")
    #expect(second.idleAllocations == 545 && second.outputAllocations == 97, "allocations: \(second)")
}
#endif
