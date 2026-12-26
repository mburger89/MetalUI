# 535 — `.lineSpacing` on text, editors and Markdown

2026-12-25, branch `feat/line-spacing`, from master `ffde1707`. Ruling `TE-AZ` (text semantics decisions), class A, no divergence.

## The gap

Bismuth: `Text` and `MarkdownView` had no `.lineSpacing`. Its design is 14 pt text on 22 pt lines; MetalUI drew 17 pt lines
(`.lineSpacing(5)` now).

## Probe

`docs/probes/swiftui-line-spacing.swift`, two identical runs. `TE-AZ` states what it found.

## What changed

- `ElementGroup.lineSpacing(_:)`, `EnvironmentValues.lineSpacing` (an internal custom key; a stored field cost 16 idle bytes a frame).
- `TextLayoutOptions.lineSpacing`; CoreText (`ShapedText`, `PlacedGlyph`, `StyledShaping`) and portable (`PortableTextSystem`,
  `LineEmission`, `StyledLayout`) lines a pitch apart, the total rounded up to whole points when there is spacing.
- `TextStyleResolution` and `TextRuns`: line counts, the height cap and the last baseline use the pitch.
- `TextLeafKey`, `RichTextLeafKey`: the spacing.
- `TextEditor` (`MultilineText`): pitch for placement, caret, hit test, scroll limit, ideal height and the page keys. The
  key model's `lineHeight` holds the pitch and its visible height the spacing on top, so it has no new field.
- `MarkdownChunkColumn`: a fence's chunks spaced by the value.

## Cost

A tree that writes no `lineSpacing`, measured on this Mac with master's sources in the same build folder and then the
branch's (`SWIFT_DETERMINISTIC_HASHING=1`): the test page asks 7 element requests and allocates 7,123 idle and 7,169
after a click on both. `theRedoneWorkFieldsAddNothingToAnIdleFrame` reads 5 requests, 215 allocations and 19,098 bytes
on both (its 222 pin reads low on this Mac, on master too). The first version stored the value in `EnvironmentValues`
and the fingerprint and cost 16 idle bytes (19,114), so it became a custom key. `aPageWithNoLineSpacingCostsWhatItDid`
pins the requests and compares allocations with a `.lineSpacing(0)` control in the same process (7,126 / 7,172). The
Markdown highlighter, image-provider and fence cost pins hold unchanged.

## Tests and mutations

19 new tests: `LineSpacingTests` 11 (portable, public API), `LineSpacingLeafKeyTests` 1, `LineSpacingCostTests` 1,
`LineSpacingEditorTests` 6 (`TextEditor`, selection, CoreText). Each mutation was applied alone, rebuilt and restored;
the tests it turned red:

| mutation | red tests |
|---|---|
| the seam's spacing always 0 | 11, among them `theSpacingSitsBetweenLinesOnly` |
| `TextLeafKey` without it | `aSpacingChangeReachesARetainedOccurrence` |
| `RichTextLeafKey` without it | `aKeyedStyledLeafIsMeasuredAgainWhenTheSpacingChanges` |
| plain height cap ignoring it | `aLineLimitAndAHeightProposalCountTheSpacing` |
| styled height cap ignoring it | `aLineLimitAndAHeightProposalCountTheSpacing` |
| last baseline ignoring it | `theDrawnRowsAndTheLastBaselineFollowThePitch` |
| reserved lines counting it | `aLineLimitAndAHeightProposalCountTheSpacing` |
| editor negatives clamped to 0 | `anEditorsLinesAreAPitchApart` |
| editor pitch = line height | 4 `LineSpacingEditorTests` |
| placeholder placed without it | `aWrappedPlaceholderTakesTheSpacing` |
| fence chunk column spacing 0 | `aMarkdownFenceIsSpacedAcrossItsChunks` |

The `RichTextLeafKey` mutation was first run without the last test and nothing failed: the fence test does not
show that key.

Run locally (`--build-system native`, `--no-parallel`, `SWIFT_DETERMINISTIC_HASHING=1`, the new tests and the text,
editor and Markdown suites by name): 119 tests, one issue, the 222 allocation pin reading 215 as master does here.
No full root run locally; CI's is the full run.

## Carried

- SwiftUI's drawn pitch in `ImageRenderer` (about 15.5 + s against a layout of 16 + s) is not followed: human check `LSP1`.
- SwiftUI's selection fill over the gaps is unmeasured: `LSP2`.
- The explicit `.body` / `.leading(.loose)` one-point shortfall is not reproduced.
- SwiftUI's `NSTextView` line rects at −4 read 0, 12, 28 (pitches 12 then 16); MetalUI's editor pitch is uniform.
