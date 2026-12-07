# 482 - A border on the current find match (`CV-CC`)

Branch `feat/code-current-match-border`, on master `3e659053`. Alloy's hands-on pass: in dim-text themes (One Dark, Solarized Dark) the current find match is hard to tell from the others, because `CodeTheme` gives only fills and no fill can sit 1.6:1 from the other-match fill and keep the text at 4.5:1. VS Code and Zed draw a border on the current match. Class M (no SwiftUI counterpart, so no probe), no divergence, labels unchanged.

## Design

- `CodeTheme.currentFindMatchBorder: Color?` (default `nil`), last parameter of the memberwise init. `CodeTheme` is `Equatable` by synthesis, so the field is part of equality.
- `CodeViewPlan.paintContent` step 4b: after the selection, before the glyphs, `pass.fill` of the fill's rect with a transparent colour and a 1 pt `borderWidths` in the border colour, once per row piece of `decorations.match(at: currentMatch)` (a match across a line break is two pieces, as its fill). The find fill is a square rect, so the radius is 0, the fill's.
- The colour and the match range are resolved once per frame, and only when a border and a current match exist.

## Cost (fixture: four rows, three matches, current 1, scale 1; idle frame and a frame moving the current match)

| | element requests | allocations idle | allocations moving | rects |
|---|---|---|---|---|
| master | 0 / 0 | 283 | 289 | 6 |
| `nil` border | 0 / 0 | 282 | 289 | 6 |
| border set | 0 / 0 | 288 | 295 | 7 |

## Tests (`CodeFindBorderTests`) and mutations

Each mutation was applied to `CodeViewPlan.swift` and reverted.

- Stroke rect outset by 2 px: `theCurrentMatchAloneIsStrokedInsideItsFill`, `aMatchAcrossRowsIsStrokedPerRowPiece`, `theStrokeFollowsTheCurrentMatchAndAnIdleFrameStaysIdle` red.
- Width in device pixels (`1 / scale`): `theCurrentMatchAloneIsStrokedInsideItsFill` at scale 2 red.
- Stroke drawn with a fallback colour when the theme has none: `nilDrawsNothingAndLeavesTheSceneAsItWas` and the cost test red.
- Only the row holding the match's start: `aMatchAcrossRowsIsStrokedPerRowPiece` red.
- Every match (a range covering the text): the stroke, multi-row, follow and cost tests red.
- Stroke before the selection: `theStrokeSitsOnTopOfTheSelection` red.

## Verify mode

`METALUI_VERIFY_RETAINED=1` over the code-view suites (384 tests): no trap; only allocation pins fail (verify mode builds twice), mine and `colourOnlyHighlightsCostWhatMasterCosts`.
