# 473 — Tab strip overflow fade as an alpha mask (`TBS-T`)

Branch `feat/tabstrip-fade-mask`, on master `b70544ee`. Amends record 467 (`TBS-S`). Class M, no divergence (label 259 not used).
Alloy's tab strips sit on glass islands with a `.clear` bar: `TBS-S`'s 12 colour strips have no colour to fade to, so only the
"More tabs" button showed. Alloy asked for the tabs themselves to fade by alpha at a clipped end.

## Probe

`docs/probes/swiftui-mask-edge-fade.swift` (run twice, identical): a SwiftUI `.mask` with a clear-to-black ramp over a red backdrop
multiplies the content's alpha, so a blue strip dissolves into the backdrop (blue 73 at the edge rising monotonically to 255 at
24 points, red 252 at x = 0; a neighbour outside the mask is untouched). That is the semantic built.

## Design and what was weighed

- **When.** `ScrollEdgeFade.color` is the bar's colour or `nil`. At paint it is *opaque* when it resolves with alpha 1; then the
  `TBS-S` strips run unchanged (same primitives, same costs). `.clear`, `.material` and a `.color` with alpha below 1 take the
  mask. Judged at paint from the resolved colour, so themes work.
- **Mask scope (taken).** `ProposalScrollView.paint` opens `Frame.openMaskScope` (`CM-A`) round its content, outside its own clip,
  and closes it after: one offscreen group multiplied by `dst *= mask.a`, the existing destination-in pass. The mask is a white rect
  over the viewport less the ramps, plus 12 strips of rising alpha per clipped end; `PaintScope.extraMask` (empty for every other
  scope) carries the rects after the first into `GroupMark.mask`, which was already an array. Opened only for a clipped end over a
  non-opaque bar: a strip that fits, an opaque bar, and a frame that is not drawn cost nothing extra.
- **Per-primitive ramp (not taken).** A ramp in the rect and glyph records needs a new field on the hottest structs; every stride
  pin (`Hitbox` 736, `CapturedPrimitive`, the idle-frame fields) would move for one strip.
- **Gradient image as the mask (not taken).** A `RasterCache` entry per size and a new kind of mask element; the 12-step ramp is the
  same ramp `TBS-S` draws and needs no cache.
- **`CM-D`/`CM-H`.** The bar's fill and material live in the strip's `.background`, outside the scroller, so a material **bar** is not
  in the scope and is not bounding-boxed (`aMaterialBarIsNotCutToABoundingBox`). A material *inside* the scope (a selected tab filled
  with one) falls back by name (`masksFlattenedBackdrop`, divergence 224): the scope is not built and the tab ink is clipped, not
  faded. Pinned in the same test.
- Hit testing and accessibility are unchanged (`CM-E`); the "More tabs" button is a sibling of the scroller and never faded.

## Cost (requests / allocations; a forced redraw, then one scroll step; 14 tabs at tab 7, both ends clipped)

| strip | idle | scroll step |
| --- | --- | --- |
| clear bar, no modifier (master's path) | 279 / 16,670 | 281 / 24,154 |
| opaque bar, no modifier | 280 / 16,662 | 282 / 24,145 |
| opaque bar, indicator (colour strips) | 292 / 17,137 | 294 / 25,088 |
| clear bar, indicator (mask) | 290 / 21,716 | 292 / 29,476 |

The mask is +4,579 allocations (+27 %) on a frame that is drawn and no more element requests than the opaque fade (it has no bar
rectangle); an undrawn window costs zero (`needsRedraw` and `hasActiveAnimations` false at rest, pinned). Cutting the ramp to one
strip saved only 143 allocations, so the cost is the offscreen group's per-leaf work, the same for any `CM-A` mask. Pins are
`<=` the numbers above, requests exact; the strips without the modifier and the fitting strips are the existing `TabStripOverflowTests`
and `TabSplitSteadyCostTests` pins, unchanged and green. `METALUI_VERIFY_RETAINED=1` over the new file, `TabStripOverflowTests` and
`TabSplitSteadyCostTests`: no trap (only the allocation pins read over, as verify mode builds twice).

## Tests

`Tests/MetalUITests/TabStripFadeMaskTests.swift`, 9 tests, rendered through Metal over a red backdrop with a blue selected tab:
the start ramp is monotonic and spans 24 points; the finish ramp likewise and an unclipped finish is whole; an unclipped start is
whole and a fitting strip opens no scope; right-to-left; an opaque bar keeps the strips and no group while a translucent one takes
the mask; a material bar is not cut; the button's group box ends at the button; a click at x = 10 selects the tab under it; cost.
`TabStripOverflowTests` test 8 now pins `TabStrip.edgeFade(for:)`.

| mutation (applied alone or in a run, then restored) | red |
| --- | --- |
| the mask alphas reversed | the start, finish and RTL ramp tests |
| the opacity test removed (colour kept whatever its alpha) | `anOpaqueBarKeepsTheColourStripsAndATranslucentOneTakesTheMask`, `theFadeUsesTheBarsColourAndNoneOnAClearBar` |
| a material bar gets the colour strips | `aMaterialBarIsNotCutToABoundingBox` |
| both ends always ramp | `anEndThatIsNotClippedIsNotFaded`, the finish test, `aScrolledStripFadesEachClippedEndOnly` |
| an ellipse clip round the whole `HStack` | `theMoreTabsButtonIsNotFaded` |
| the ramp's side ignores `mirrored` | `underRightToLeftTheRampSitsOnThePhysicallyClippedEnd` |
| `allowsHitTesting(false)` on the scroller | `aClickInTheFadedRegionReachesTheTab` |
| a second nested mask scope | the cost test, `anEndThatIsNotClippedIsNotFaded` and others |

## Carried

A selected tab filled with a material shows no fade (the scope cannot hold a backdrop); the ramp is stepped (12 strips of 2 points)
as `TBS-S`'s is, not a smooth gradient; no human check ran (the look over a real glass island is for a person to judge).
