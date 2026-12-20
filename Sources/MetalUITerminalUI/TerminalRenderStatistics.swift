import MetalUI
import MetalUIPlatform

/// What a ``TerminalView``'s surface has drawn since it was mounted, read-only, for tests (`TRM-BV`).
///
/// Another package's test can assert that a change reached the pixels: for example that a palette whose background
/// differs clears the surface (``clears`` goes up by one), and one that keeps the background does not. Read it with
/// ``TerminalView/renderStatistics(of:)``.
public struct TerminalRenderStatistics: Equatable, Sendable {
    /// Draws run: every surface frame the view painted, whatever it recorded.
    public var draws: Int
    /// Draws that redrew every row (a new or resized target, a palette, font or scale change, a reflow).
    public var fullRedraws: Int
    /// Draws that cleared the surface to the palette's background: the first draw of a target and a draw whose
    /// background differs from the last draw's (`TRM-BU`). A palette change that keeps the background does not.
    public var clears: Int
    /// Rows recorded over all draws.
    public var rowsDrawn: Int
    /// Snapshots taken from the snapshot source.
    public var snapshotsTaken: Int
    /// Cursor records over all draws.
    public var cursorsDrawn: Int
    /// Rows drawn with an input method's marked text laid over them, over all draws.
    public var markedDraws: Int
}

/// The live models of mounted terminals, held weakly, so a test finds the one behind an accessibility node. A model
/// enters once, at its first draw (once per mount, nothing per frame); dead entries leave when the next one enters.
@MainActor
enum TerminalRenderStatisticsRegistry {
    private struct Entry { weak var model: TerminalViewModel? }
    private static var entries: [Entry] = []

    /// Entries held, live or not (tests).
    static var count: Int { entries.count }

    static func register(_ model: TerminalViewModel) {
        entries.removeAll { $0.model == nil }
        entries.append(Entry(model: model))
    }

    static func model(for node: AccessibilityNodeID) -> TerminalViewModel? {
        entries.reversed().lazy.compactMap(\.model).first { $0.surfaceID.map { AccessibilityNodeID($0) } == node }
    }
}

extension TerminalView {
    /// The render statistics of the terminal whose accessibility node is `node`, or nil when no mounted terminal
    /// has that node (a stale id, another element, a terminal that was never drawn). Node ids repeat across windows
    /// that mount the same tree, so when several such windows are alive the terminal mounted last answers.
    ///
    /// The node exists while an accessibility client is present, so a test window is made with
    /// `accessibilityClientActive: true`; find the node with `TestWindow.element(label:)` (a terminal's label is its
    /// `accessibilityLabel`, "Terminal" by default) and pass its `id`. Counters only grow; compare before and after (a `TestWindow` whose `runsSurfaceDraws` is turned on after its
    /// first frame has already spent its first target, so that first draw does not clear):
    ///
    /// ```swift
    /// let node = try window.element(label: "Terminal").id
    /// let before = try #require(TerminalView.renderStatistics(of: node)).clears
    /// // ... change the palette, draw a frame ...
    /// #expect(try #require(TerminalView.renderStatistics(of: node)).clears == before + 1)
    /// ```
    @MainActor
    public static func renderStatistics(of node: AccessibilityNodeID) -> TerminalRenderStatistics? {
        guard let s = TerminalRenderStatisticsRegistry.model(for: node)?.statistics else { return nil }
        return TerminalRenderStatistics(draws: s.draws, fullRedraws: s.fullRedraws, clears: s.clears,
                                        rowsDrawn: s.rowsDrawn, snapshotsTaken: s.snapshotsTaken,
                                        cursorsDrawn: s.cursorsDrawn, markedDraws: s.markedDraws)
    }
}
