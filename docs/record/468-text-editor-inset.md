# 468 — TextEditor line fragment padding (`MD-AA`)

Branch `feat/text-editor-inset`, on master `b8fc6144`. Alloy's gap: its commit-message `TextEditor` drew its text flush
against its border; it asked for an inset, `contentMargins`, or AppKit's default padding.

## Probe (`docs/probes/swiftui-text-editor-inset.swift`, two identical runs)

For a 260x140 `TextEditor`: the first glyph is at **(5, 0)** in the editor's frame (`firstRect` and the first ink pixel
agree); an empty editor's caret is at (5, 0); text container inset 0x0, line fragment padding 5, font 12. So SwiftUI
pads 5 points left and right and **nothing above**. `.contentMargins` in every placement (`.scrollContent`,
automatic, `.scrollIndicators`, per edge) leaves the glyph, text frame and container width exactly as without it (only the
scroll view's `scrollerInsets` change), so SwiftUI's `TextEditor` does not honour it for placement; nothing to adopt.
`.scrollContentBackground(.hidden)`, `.textEditorStyle(.plain)` and `.font` change no placement. `.padding` outside the frame
moves the whole editor. The font is 12 (MetalUI 13: divergence 133, now only that).

## Design

`TextEditor.textBounds(_:)` is the bounds inset by `linePadding` = 5 left and right. `geometry(bounds:...)` and the paint's
wrap width use it, so the wrapping width, caret, selection fill, press hit-testing (`originX`), the input method's caret
rect, scrolling and the page height all agree with the drawn text; the fill, the clip and the hitbox stay the bounds.
`requestLayout`'s ideal width is the natural width + 10 and its ideal height wraps at the width - 10. `contentMargins` is
not read. Ruling `MD-AA` (next `MD-AB`); divergence 133 narrowed to the font, no new label (259 unused; live count 246, next
label 256 unchanged by this branch).

## Pins that moved

| Test | Before | After | Why |
|---|---|---|---|
| `theGreedyControlsAnswerAnInfiniteProposalWithInfinity` (`GreedyControlSizingTests`) | `TextEditor` ideal and `h200` width 31.95 | 41.95 | the ideal width includes the 10 points of padding |
| `everyControlAnswersInSwiftUIsClassInsideAProposalContainer` (`ProposalControlsTests`, `TextEditor(Hello)` row) | ideal and h200 31.95 | 41.95 | the same |

No glyph-origin, caret, selection or hit-test test moved: the existing tests either compare the editor with a twin
(`theTextEditorDrawsAnOpaqueFillAndPlainDrawsNone`), click a few points inside (a 5-point press still lands in the line), or
read `t.originX` relative to the target. No golden moved (no demo frame draws a `TextEditor` at a recorded hash). The full run
before the new tests: 7788 tests, only these two failed; after: 7796 tests in 83 suites, green (the cost test's allocation
pins are `<=` master's, 1479 once in the full run against 1480 alone).

## Cost

An app with no `TextEditor` runs no changed code. `TextEditorInsetCostTests` pins an editor's idle and typing frames at master's
numbers, measured by running the same test body on the unchanged `TextEditor.swift`: idle 0 requests, 1 prepaint, 0 paints, 560
allocations; typing 0 requests, 1 prepaint, 1 build, 1480 allocations. Identical on both.

## Tests (`TextEditorInsetTests` 7, `TextEditorInsetCostTests` 1) and mutations

| Mutation (each reverted after its run) | Reddened |
|---|---|
| `linePadding = 0` | `theFirstGlyphSitsFivePointsInAndAtTheTop`, `anEmptyEditorsCaretSitsAtTheLinePadding`, `wrappingUsesTheWidthInsideThePadding`, `aPressIsAimedAtTheTextWhereItIsDrawn`, `theSelectionFillStartsAtTheFirstGlyph`, `anIdealHeightIsWrappedInsideThePadding` (10 issues) |
| `textBounds` keeps the full width | `wrappingUsesTheWidthInsideThePadding` |
| the ideal height wraps at the full width | `anIdealHeightIsWrappedInsideThePadding` |
| an array allocated in `textBounds` | `anEditorsIdleAndTypingFramesCostWhatTheyDid` |
| `textBounds` also insets the top by 5 | the cost test and `theFirstGlyphSitsFivePointsInAndAtTheTop`, `anEmptyEditorsCaretSitsAtTheLinePadding` |
| `prepaint` shifts the text by the environment's `contentMargins.scrollContent.leading` | `contentMarginsDoNotMoveTheText` |

## Reading for the app

SwiftUI has no vertical inset for a `TextEditor` and no `contentMargins` effect on its text. An app that wants room above the
text draws its own background (`.textEditorStyle(.plain)`) and pads inside it, or pads outside the editor and accepts the
fill ending at the editor's frame.
