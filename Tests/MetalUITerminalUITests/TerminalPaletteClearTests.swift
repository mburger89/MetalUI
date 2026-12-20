import MetalUITesting
import Testing
@testable import MetalUI
@testable import MetalUITerminalUI

// `TRM-BU` (record 495): a palette whose background changed clears the surface before the full repaint, so the strips
// past the last column and row do not keep the old theme's colour. Each test names the mutation it was shown red against.

@MainActor private func settled() async throws -> TermRig {
    let rig = try TermRig()
    await rig.settle()
    rig.feed("x")
    await rig.frame(); await rig.settle()
    return rig
}

@MainActor private func apply(_ palette: TerminalPalette, _ rig: TermRig) async {
    rig.knobs.palette = palette
    rig.window.window.setNeedsRedraw()
    await rig.frame()
    await rig.pump()
}

/// A new background clears once, to the new colour, in the same draw as the full redraw. Mutation: the clear only on
/// `isNewTarget` (the master code).
@MainActor @Test func aChangedBackgroundClearsAndRedrawsEveryRow() async throws {
    let rig = try await settled()
    let clears = rig.model.statistics.clears, full = rig.model.statistics.fullRedraws
    var palette = TerminalPalette.xterm
    palette.background = Color(hex: 0x102030)
    await apply(palette, rig)
    #expect(rig.model.statistics.clears == clears + 1)
    #expect(rig.model.statistics.fullRedraws == full + 1)
    // and back again clears once more
    await apply(.xterm, rig)
    #expect(rig.model.statistics.clears == clears + 2)
}

/// A palette change that keeps the background repaints the rows and does not clear: the rows cover every cell the
/// foreground and cursor colours touch. Mutation: clear on any palette change.
@MainActor @Test func aPaletteChangeThatKeepsTheBackgroundRedrawsWithoutClearing() async throws {
    let rig = try await settled()
    let clears = rig.model.statistics.clears, full = rig.model.statistics.fullRedraws
    var palette = TerminalPalette.xterm
    palette.foreground = Color(hex: 0x00FF00)
    await apply(palette, rig)
    #expect(rig.model.statistics.fullRedraws == full + 1)
    #expect(rig.model.statistics.clears == clears)
}

/// A steady frame and an output frame clear nothing, and the first draw clears once (a new target). Mutation: clear on
/// every draw.
@MainActor @Test func steadyAndOutputFramesClearNothing() async throws {
    let fresh = try TermRig()
    await fresh.settle()
    await fresh.frame()
    #expect(fresh.model.statistics.clears == 1, "\(fresh.model.statistics.clears)")
    let rig = try await settled()
    let clears = rig.model.statistics.clears
    for _ in 0..<3 { rig.window.window.setNeedsRedraw(); await rig.frame() }
    rig.feed("more\r\n")
    await rig.frame(); await rig.pump()
    #expect(rig.model.statistics.clears == clears)
}
