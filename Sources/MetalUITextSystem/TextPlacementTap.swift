// The harness's window onto the text a frame places (`HT-AF`, record 479). Nothing here decides anything: a text system hands
// every run it places to the sink, if one is installed, and goes on.

/// A test-only tap on the runs a ``TextSystem`` places: `MetalUITesting` installs ``sink`` for the length of one frame it draws
/// while a test asks for the text that frame drew (`TestWindow.drawnText(in:)`), and removes it after.
///
/// **Off costs one load and one branch per placed run and allocates nothing**: the run's glyphs are copied inside the sink, never
/// here, and no `String` is built or retained while ``sink`` is `nil`, which it is in every shipped app. The strings are the
/// ones the caller already passed to `placeGlyphs` and `layOut`.
package enum TextPlacementTap {
    /// Where each placed run goes: its string and its glyphs, in device pixels. `nil` outside a test's capture.
    nonisolated(unsafe) package static var sink: ((String, [TextGlyph]) -> Void)?

    /// Where a point a run is placed at now lands in the window, in device pixels, after the translation and effects open
    /// around the paint (`HT-AG`): the latest `Frame` sets it while ``sink`` is installed, and `nil` outside a capture. Answers
    /// `nil` for a point that is not drawn (a degenerate map, behind the eye).
    nonisolated(unsafe) package static var locate: ((Int, Int) -> (x: Float, y: Float)?)?

    /// Hands a plain run to the sink.
    @inline(__always)
    package static func note(_ string: String, _ glyphs: [TextGlyph]) {
        if let sink { sink(string, glyphs) }
    }

    /// Hands a styled run's string and glyphs to the sink.
    @inline(__always)
    package static func note(_ text: StyledText, _ layout: StyledTextLayout) {
        if let sink { sink(text.string, layout.glyphs.map(\.glyph)) }
    }
}
