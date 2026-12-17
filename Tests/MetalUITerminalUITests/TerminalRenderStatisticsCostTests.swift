@testable import MetalUI
import MetalUITesting
import MetalUIPlatform
import Testing
@testable import MetalUITerminalUI

// `TRM-BV` (record 497): a terminal window that never reads the statistics pays nothing for them. Each test names the
// mutation it was shown red against.

/// A mounted terminal enters the registry once, at its first draw: sixty more frames, outputs and a palette change add
/// no entry. Mutation: register on every draw (`statistics.draws == 0` dropped).
@MainActor @Test func theRegistryTakesOneEntryPerMountAndNoneAFrame() async throws {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("x")
    await rig.frame(); await rig.settle()
    let held = TerminalRenderStatisticsRegistry.count
    for i in 0..<60 {
        if i.isMultiple(of: 10) { rig.feed("line \(i)\r\n") }
        rig.window.window.setNeedsRedraw()
        await rig.frame()
    }
    var palette = TerminalPalette.xterm
    palette.background = Color(hex: 0x102030)
    rig.knobs.palette = palette
    rig.window.window.setNeedsRedraw()
    await rig.frame(); await rig.pump()
    #expect(TerminalRenderStatisticsRegistry.count == held, "\(held) then \(TerminalRenderStatisticsRegistry.count)")
}

/// A new target drawn to before the model has a glyph cache or colours is still cleared by the first draw that can
/// (`TRM-BV`): one clear, counted once, and not again on the next draw. Mutation: `isNewTarget` read directly at the
/// clear (the pending flag removed).
@MainActor @Test func aNewTargetsClearIsOwedUntilTheFirstDrawThatCanMakeIt() throws {
    let model = TerminalViewModel()
    var cleared = 0
    model.draw(into: nil, time: 0, isNewTarget: true) { _, _, _, _ in cleared += 1 }
    #expect(cleared == 0 && model.statistics.clears == 0, "no cache yet")
    model.prepare(system: portableSystem(), font: Font?.none.terminalDescriptor, scale: 1)
    model.colors = ResolvedTerminalColors(scheme: .xterm, cursor: TerminalRGB(255, 255, 255), cursorText: TerminalRGB(0, 0, 0),
                                          selection: TerminalRGB(0, 0, 255), selectionAlpha: 0.5)
    model.draw(into: nil, time: 0, isNewTarget: false) { _, _, _, _ in cleared += 1 }
    #expect(cleared == 1 && model.statistics.clears == 1, "the owed clear")
    model.draw(into: nil, time: 0, isNewTarget: false) { _, _, _, _ in cleared += 1 }
    #expect(cleared == 1 && model.statistics.clears == 1, "once")
}

#if canImport(Darwin)   // countAllocations is Darwin's malloc_logger (PA-J)
import MetalUITestSupport

/// A window whose terminal nobody reads costs master's steady frames (idle 0 requests and 545 allocations, the frame
/// after one line of output 0 and 97, measured on master `de7ae2cd` under `SWIFT_DETERMINISTIC_HASHING=1`).
/// Mutation: a registry lookup or a copy of the statistics on every draw reddens the allocations.
@MainActor @Test func aTerminalNobodyReadsCostsMastersSteadyAndOutputFrames() async throws {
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
    #expect(idleRequests == 0 && rig.window.lastFrameWork.elementRequests == 0)
    #expect(idle <= 545 && output <= 97, "idle \(idle), output \(output)")
}
#endif
