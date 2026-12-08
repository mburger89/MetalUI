import Foundation
import MetalUI
import MetalUIPlatform
import MetalUITerminal
import MetalUITerminalUI
import MetalUITesting
import Observation
import Testing

// `TRM-BV` (record 497): `TerminalView.renderStatistics(of:)` from the PUBLIC surface only. This file imports no
// `@testable` module, so it proves what another package's test can do (Alloy: a theme change clears the surface).
// Each test names the mutation it was shown red against.

@MainActor @Observable private final class Themes {
    var first = TerminalPalette.xterm
    var second = TerminalPalette.xterm
}

@MainActor private func twoTerminals(_ themes: Themes, _ sources: [TerminalSnapshotSource]) -> some Element {
        VStack(spacing: 0) {
            TerminalView(snapshotSource: sources[0], theme: themes.first, accessibilityLabel: "One",
                         onInput: { _ in }, onResize: { _ in }, onLink: { _ in nil })
                .frame(width: Pixels(400), height: Pixels(190))
            TerminalView(snapshotSource: sources[1], theme: themes.second, accessibilityLabel: "Two",
                         onInput: { _ in }, onResize: { _ in }, onLink: { _ in nil })
                .frame(width: Pixels(400), height: Pixels(190))
        }
}

@MainActor private struct Rig {
    let window: TestWindow
    let themes = Themes()
    let sources: [TerminalSnapshotSource]

    init() throws {
        let sources = [TerminalSnapshotSource(emulator: TerminalEmulator(cols: 80, rows: 24), queue: .main),
                       TerminalSnapshotSource(emulator: TerminalEmulator(cols: 80, rows: 24), queue: .main)]
        self.sources = sources
        let themes = themes
        window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(440)),
                                options: .init(accessibilityClientActive: true), textSystem: { portableSystem() }) {
            twoTerminals(themes, sources)
        }
        window.runsSurfaceDraws = true
        window.resize(to: Size(width: Pixels(400), height: Pixels(400)))   // a new target once the glyph cache exists, as the terminal tests' rig
    }

    /// Lets the first layout land, then writes one character to each terminal so each draws (the first frame has no
    /// glyph cache yet).
    func start() async {
        await settle()
        for source in sources { Array("x".utf8).withUnsafeBytes { source.feed($0) } }
        for _ in 0..<4 { await settle() }
    }

    func settle() async {
        for _ in 0..<4 {
            for _ in 0..<20 { await Task.yield() }
            window.advance(by: 0.05)
            for _ in 0..<20 { await Task.yield() }
            window.tick()
        }
    }

    func stats(_ label: String) throws -> TerminalRenderStatistics {
        let node = try window.element(label: label).id
        return try #require(TerminalView.renderStatistics(of: node))
    }
}

@MainActor private func withBackground(_ hex: UInt32) -> TerminalPalette {
    var palette = TerminalPalette.xterm
    palette.background = Color(hex: hex)
    return palette
}

/// The Alloy scenario: a background change clears the surface once; a palette change that keeps the background does
/// not; steady frames add nothing. Mutation: `renderStatistics` reads `fullRedraws` as `clears`, and (separately) the
/// `TRM-BU` clear on any palette change.
@MainActor @Test func aThemeChangeClearsTheSurfaceAndASteadyFrameDoesNot() async throws {
    let rig = try Rig()
    await rig.start()
    let start = try rig.stats("One")
    #expect(start.draws >= 2 && start.snapshotsTaken >= 1, "\(start)")
    for _ in 0..<3 { await rig.settle() }
    #expect(try rig.stats("One").clears == start.clears)

    rig.themes.first = withBackground(0xF5F5F5)
    await rig.settle()
    let light = try rig.stats("One")
    #expect(light.clears == start.clears + 1 && light.fullRedraws == start.fullRedraws + 1, "\(light)")

    var keepsBackground = rig.themes.first
    keepsBackground.foreground = Color(hex: 0x00FF00)
    rig.themes.first = keepsBackground
    await rig.settle()
    let kept = try rig.stats("One")
    #expect(kept.clears == light.clears && kept.fullRedraws == light.fullRedraws + 1, "\(kept)")
}

/// Two terminals in one window are read separately. Mutation: the lookup returns the first registered model.
@MainActor @Test func twoTerminalsInOneWindowAreReadSeparately() async throws {
    let rig = try Rig()
    await rig.start()
    let two = try rig.stats("Two")
    let one = try rig.stats("One")
    rig.themes.first = withBackground(0x202020)
    await rig.settle()
    #expect(try rig.stats("One").clears == one.clears + 1)
    #expect(try rig.stats("Two") == two)
    #expect(two.draws >= 2, "the second terminal is painted: \(two)")
    rig.themes.second = withBackground(0x303030)
    await rig.settle()
    let twoAfter = try rig.stats("Two")
    #expect(twoAfter.clears == two.clears + 1, "\(two) \(twoAfter)")
}

/// Output counts snapshots and rows. Mutation: `snapshotsTaken` not copied.
@MainActor @Test func outputCountsSnapshotsAndRows() async throws {
    let rig = try Rig()
    await rig.start()
    let before = try rig.stats("One")
    Array("hello\r\n".utf8).withUnsafeBytes { rig.sources[0].feed($0) }
    await rig.settle()
    let after = try rig.stats("One")
    #expect(after.snapshotsTaken > before.snapshotsTaken && after.rowsDrawn > before.rowsDrawn && after.clears == before.clears, "\(before) \(after)")
}

/// An id that is not a terminal answers nil. Mutation: the lookup falls back to the latest model.
@MainActor @Test func anUnknownNodeAnswersNil() async throws {
    let rig = try Rig()
    await rig.start()
    #expect(TerminalView.renderStatistics(of: AccessibilityNodeID("not a terminal")) == nil)
}

/// Two windows mounting the same tree share node ids; the terminal mounted last answers. Mutation: the lookup walks the
/// registry oldest first.
@MainActor @Test func aLaterWindowsTerminalAnswersForARepeatedNode() async throws {
    let older = try Rig()
    await older.start()
    let baseline = try older.stats("One").clears
    let newer = try Rig()
    await newer.start()
    newer.themes.first = withBackground(0xF5F5F5)
    await newer.settle()
    let node = try newer.window.element(label: "One").id
    let read = try #require(TerminalView.renderStatistics(of: node))
    #expect(read.clears == baseline + 1, "the newer window's terminal answers: \(read)")
}
