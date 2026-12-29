# 537 — Lazy rows that only move keep their place

2026-12-26, branch `perf/lazy-row-fraction-redo`, from master `f1e4a69a`. Ruling `FS-AC` (finer retention scopes decisions),
class M, no divergence. Gap 18 from Bismuth.

## The gap

A long `LazyVStack` following its end, its rows `.equatable()`, with a row of fractional height. Each streamed word redid
the frame (`ledgerKey.rects, .interior, .shapeInterior, .ambient.offset`) and quarantined the moved rows for 8 builds.

## Cause

Layout places with the **unrounded** sizes and rounds every stored rect to whole points afterwards. The line index
recorded the **rounded** height (`pass.bounds`). Two effects:

- With every row measured (20 rows), moving the anchor line changed the sum of the rounded heights but not of the real
  ones: the kept rows moved by -0.3 pt, rounded differently, and one row changed by 1 pt.
- With unmeasured rows (2000), the running mean of rounded heights depended on where the rows stood, and the unmeasured
  share carried its fraction into every offset. `anchorOffset` alternated by 61.5 pt (estimate 107.4688 / 107.4375).

The second also drew for ever: after a stream, a 2000-row stack drew **30 frames in 30 idle ticks** (25 and 30 words;
11 words and every 20-row arm drew 0). That is an idle-CPU bug of its own, fixed here.

A replay was never at fault: the rows really would have drawn a different pixel row, so the replay check is unchanged.

## Probe

`docs/probes/swiftui-lazy-fraction-rows.swift`, two identical runs at 1x: SwiftUI's `LazyVStack` and `VStack` put 10.3 pt
rows at the same unrounded tops (0, 10.3, 20.6, ...), far down a 300-row list too. So the fix keeps MetalUI's lazy stack
in agreement with its eager `VStack`; whole-point row steps were rejected.

## What changed

- `LazyUnitBox.placed`: a unit's extent along the line axis as layout placed it, unrounded. `LazyStackLayout` and
  `LazyGridLayout` note it in `placeSubviews`; the engines record it in the line index (the rounded bounds only if no
  placement ran). Stacks and grids, so content `List` too.
- `RowExtentIndex.wholeUnmeasured`, set by the lazy containers only: the unmeasured rows' share of an offset is a whole
  number of points, so a change of the mean moves a row by whole points and its fraction is that of the measured extents.
- `List(_:rowContent:)` is unchanged.

No snap of extents to 1/1024 was added (the phase-2 plan had one): sizes come from `Float` and already sum exactly in
`Double`, and a snap breaks eager agreement at ties (five 10.3 pt rows sum to 51.5000010, rounding to 52; snapped, 51).

## Numbers

Element requests a streamed word, `SWIFT_DETERMINISTIC_HASHING=1`, 400 x 600 at scale 1:

| arm | master | now |
|---|---|---|
| whole rows, 20 and 2000 | 5.0, 0 redos | 5.0, 0 redos |
| fractional rows, 20 | 11.2, 5 redos | 7.0, 0 redos |
| fractional rows, 2000 | 22.85, 5 redos | 7.0, 0 redos |

Whole-point lazy containers, 2000 rows, requests / allocations for first frame, idle, wheel step, append, both measured
on this Mac: stack 38 / 30,243, 38 / 4,972, 44 / 6,134, 44 / 37,509 on master, now 38 / 26,825, 38 / 4,937, 44 / 6,093,
44 / 37,468; grid 74 / 50,787, 74 / 9,781, 86 / 12,088, 86 / 11,342 on master, now 74 / 50,588, 74 / 9,710, 86 / 12,005,
86 / 11,259. CI's macOS (27.0.1) reads the branch higher (stack idle 5,025, wheel 6,260; grid 9,890, 12,343), so the test
pins requests exactly and, of the allocations, only idle and wheel as ceilings at CI's numbers; master was not measured
on CI.

## Pins

One moved: `aCrossingUnderAnOuterScopeStillRefusesByName` (both scales) — element requests 1,389 to 712 and translated
records 150 to 165 over 40 steps, redos 7 as before, and `maskCrossingChanged` refusals 5 to 6 (one more record is kept
in place long enough to be offered a move and is refused there). Every frame still equals a retention-off window's, deep.
No element-request or allocation ceiling rose.

Five pins read off on this Mac with master's sources and with these, the same numbers both (record 520's list):
`theRedoneWorkFieldsAddNothingToAnIdleFrame` 215, `anIdleFrameAndAWheelStepCostWhatTheyCostOnMaster` 6,565,
`aScrollerWithoutTheModifierCostsWhatItCostOnMaster`, `snappingAddsNoAllocationsAndNoElementRequestsToIdleAndScrolledFrames`.

## Tests

`LazyRowFractionTests` (streaming stack and grid, idle stack and grid, eager agreement at the end and wheeled), `LazyRowFractionCostTests`
(whole-row cost) and `LazyRowExtentShareTests` (the index's whole-point share). The lazy, scroll, retained, translation and related
suites (1,029 tests, 14 suites) pass but for the pins above; under `METALUI_VERIFY_RETAINED=1` no trap, 17 issues, all
allocation or byte pins (verify mode builds a replayed frame twice).

## Mutations

Each is one edit to the sources, reverted after its run of the five new behaviour tests.

| mutation | reddened |
|---|---|
| M1 stack records the rounded bounds | eager agreement, streamed stack |
| M2 grid records the rounded bounds | eager agreement, streamed grid |
| M3 the unmeasured share keeps its fraction | share test, streamed stack and grid |
| M4 the plan's index is a plain one | streamed stack and grid |
| M5 the prepaint's fallback index is a plain one | **none**: the plan always hands its own index over, so the fallback is not reached |
| M6 the line lookup uses a plain sum, the offset does not | share test |
| M7 the stack's record drops the spacing | eager agreement (its wheeled steps and thumb, added for this) |
| M1 and M3 together (master's behaviour) | all five, the idle test among them |

The idle test reddens only with both M1 and M3: either change alone stops the endless frames.

## Found, not fixed

`List(_:rowContent:)` (`prepaintVariableRows`) still records rounded heights with a fractional unmeasured share, so the
same cause is possible there. A throwaway 2000-row variable list with 10.3 pt rectangles drew 0 idle frames at 12 wheel
positions; streaming into its last row was not tried. Scrolling up into never-measured rows can still re-round rows once,
when their real heights first enter the index.
