// Recorded on macOS (arm64, HarfBuzz 14.5.0, FreeType 2.14.3) by running
// `METALUI_PORTABLE_RECORD=1 swift test` in this package and pasting the
// printed table; see TruncationDeterminismTests.swift. Rows are in
// `truncationCorpus` order. Do not re-record from a platform where the
// assertions fail — a difference between platforms is the finding.
//
// Rows 0–2 re-recorded 2026-11-29 by `fix/baseline-device-ascent` (`TE-AW`,
// record 449): glyphs are placed at `round(ascent)`, the baseline layout
// reports. Noto Sans 13 pt has ascent 13.897, so at origin y 7.6 the baseline
// moves from `round(7.6 + 13.897)` = 21 to `7.6 + 14` = 21.6 -> 22: every glyph
// rect of those three rows is one device row lower (a glyph-by-glyph diff:
// y +1, x, width and height unchanged; the 15 pt and scale-2 rows move by 0).
// The `rects` were 0xe8f95433b10dab5d, 0x3d00e05bc323b1af and
// 0x8794db9cbe9efe8d; glyph counts, advance, dirty rect and coverage did not
// move. CI measured the new values identically on Linux x86_64, Linux aarch64
// and Windows x64.

let expectedTruncations: [PinnedEmit] = [
    PinnedEmit(glyphs: 20, rects: 0x5bd17f62310f9e59, advance: 0x4042000000000000, dirty: [0, 0, 160, 14], coverage: 0xad8c1d6052e0704a),  // 13.0pt ×1.0 w=100.0 maxLines=2 tail leading "Alpha beta gamma delta epsilon zeta eta theta"
    PinnedEmit(glyphs: 22, rects: 0xbb8da6b236764af7, advance: 0x4042000000000000, dirty: [0, 0, 135, 14], coverage: 0xb25518715a43bcb7),  // 13.0pt ×1.0 w=100.0 maxLines=2 head leading "Alpha beta gamma delta epsilon zeta eta theta"
    PinnedEmit(glyphs: 20, rects: 0xe0665680e7fd75ab, advance: 0x4042000000000000, dirty: [0, 0, 166, 14], coverage: 0x5353726480312c6b),  // 13.0pt ×1.0 w=100.0 maxLines=2 middle leading "Alpha beta gamma delta epsilon zeta eta theta"
    PinnedEmit(glyphs: 19, rects: 0xf7aaea8b9279d5aa, advance: 0x4045000000000000, dirty: [0, 0, 170, 18], coverage: 0x9c90967c1644ed36),  // 15.0pt ×1.0 w=100.0 maxLines=2 tail center "The quick brown fox jumps over the lazy dog, twice over."
    PinnedEmit(glyphs: 27, rects: 0xce58d4dfaeccf85a, advance: 0x404f800000000000, dirty: [0, 0, 408, 33], coverage: 0xb6fa51ce62e43fa4),  // 15.0pt ×2.0 w=100.0 maxLines=3 middle trailing "The quick brown fox jumps over the lazy dog, twice over."
    PinnedEmit(glyphs: 9, rects: 0x4010643f19e0197c, advance: 0x4042000000000000, dirty: [0, 0, 124, 23], coverage: 0x7f9a3e79baa91043)  // 13.0pt ×2.0 w=100.0 maxLines=2 tail center "Ready\nSet\nGo"
]
