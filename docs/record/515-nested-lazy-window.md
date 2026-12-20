# 515 — A lazy container inside a lazy unit windows against the scroller's viewport (`perf/nested-lazy-grid-window`)

Date 2026-12-20, master `fc403b3f`. Ruling `LZ-AB` (amends `LZ-E`, `LZ-AA`; next `LZ-AC`), class M, probe `swiftui-nested-lazy-grid.swift` `N1`..`N6` (two identical runs), no new divergence (637 unchanged). Number 514 is taken in parallel by the content-type branch (`feat/content-type-movie`); 515 was chosen to avoid the clash.

## Request (Bismuth)
A `LazyVGrid` of 32 cells nested in a row of a lazy `LazyVStack` did not window against the outer scroller: every cell got `onAppear`.

## Investigation
- SwiftUI (probe): a grid far below builds and appears nothing (N3, N5b), a grid at rest shows the viewport's cells (N1, N2, N4a, N4b), N6 (a grid scrolled past) is imprecise in SwiftUI itself (44 of 60 built, none of the first eight appear): not a divergence.
- MetalUI cause: `LazyLinePlanner.plan` clamped `top = min(max(0, windowOffset - origin), max(0, total - viewport))`, copied from `List.variableWindow` where the origin is 0. A container wholly below or above the viewport realized about eight lines as if on screen; a fresh container has no stored origin (written only in prepaint), so the scroller's offset was taken for the grid's; the cold frame (`viewportExtent == 0`) realizes `coldLines` (32).
- A nested grid's own `VL-G` anchor adjustment was applied to the whole scroller even when the grid was wholly above the viewport: a double compensation (a 112 pt jump on the way up a bottom-anchored transcript).

## Choice
The plan's "origin hint used when `stored == nil`" was dropped: the first warm build of a nested container used the enclosing container's estimates (a last row estimated 24 pt against a real 340), so any hint was wrong exactly then. A nested container realizes nothing on its first build and on a cold frame instead (one frame later than master's), and measures one line only when none is measured. The hint carries only the viewport's top.

## Change
- `ScrollContext.nest` (`ScrollView.swift`): a flag and a `Float` in the padding after `followsEnd`, so the context is no larger; in `==` (a first version left it out and verify mode trapped `writeMissed`: a graft replayed a nested window over a moved viewport). `ScrollNest` is one `Double`. `Frame.exchangeScrollNest` sets it in place on the top of the stack (no push, no allocation); `LazyStack`/`LazyGrid` set it around their unit loops, and for an end-pinned scroller per unit (the gap after the unit).
- `LazyLinePlanner.plan` (`LazyCore.swift`): the cold/fresh bound, the intersection (`outside`: no line when wholly outside the viewport plus the container's own overscan, leading or trailing extent, measured extents kept), `windowTop` (viewport intersected with the container, `lead`), the first-line probe (`RowExtentIndex.measuredRowCount`), and `anchor = nil` unless the viewport's top is inside the container. `prepaint` takes `nested:` and does the same. Non-nested containers keep master's clamp exactly.
- Carried: `List.variableWindow` and `prepaintVariableRows` (see `LZ-AB`).

## Numbers (`SWIFT_DETERMINISTIC_HASHING=1`; master `fc403b3f` measured by the same bodies in a detached worktree)
| | master | here |
|---|---|---|
| stack idle / wheel: requests, allocations | 27 / 1320, 27 / 2698 | same |
| grid | 65 / 3180, 65 / 6418 | same |
| stack bottom-anchored | 25 / 1231, 29 / 2876 | same |
| grid bottom-anchored | 57 / 2816, 65 / 6405 | same |
| nested anchored transcript (4 grids in 12 rows) | 1 / 3639, 1 / 9592; 128 cells ever appeared | 1 / 2490, 1 / 6226 |
| nested grid in row 1 | 72 / 3548, 72 / 7154 | 64 / 3188, 64 / 6068 |
The 40-step anchor trace (labels in view after each 25 pt wheel step up) equals master's literally. A first version added +15 to +70 allocations to non-nested containers (a larger `ScrollContext`, a mutation through an optional chain); packing the hint into the context's padding and copying the context out and back removed all of it. No pin or ceiling moved.

## Tests
`NestedLazyWindowTests` (cells that EVER appeared, cold frame included): far below (N3, N5b), at rest (N1, N2, N5a), half scrolled in (N4a, N4b), the overscan row (N7), built while scrolled (N8), a Bismuth-shaped bottom-anchored transcript with padding and a content margin, a nested `LazyVStack`. `NestedLazyAnchorTests`: the 40-step trace against master's literal, and the cost pins (non-nested requests equal and allocations at most master's; nested at most master's).

## Mutations (each reddened named tests)
Hint removed (7 tests, 33 issues), intersection removed (N7, N8, the stack: 17 issues), cold/fresh bound removed (6 tests, 27), above-case extent collapsed (the anchor trace and N8). Dropping only the above-case `at` index changes no layout (the total is the same) and reddened nothing.

## Limits
A fresh nested container shows a frame later; a nested container reordered while wholly outside keeps its stale index until the viewport returns; a graft does not re-read the nest.

## Verify mode (`METALUI_VERIFY_RETAINED=1`)
Over the lazy, scroll, retained, outline, table, list-selection and code-view suites (1253 tests) the only issues are the known count and allocation pins (the four `TableRetained` "beside a redrawing sibling" tests, `equatableCellsReplayTranslatedOnAScrollStep`, `aScrollerWithNoContainerIdentifierCostsWhatItDid`: verify builds twice). **One trap, in this record's own anchor test:** `scrollingUpThroughGridRowsMovesNothingButByTheWheel` (a bottom-anchored transcript of `.equatable()` Components, each holding a nested grid) traps `writeMissed: a fresh run wrote a compared state the replay skipped` on the nested grid's `LazyOrigin` entry; master passes the same body. Putting `nest` into `ScrollContext.==` did not clear it. Unresolved and carried: a replayed row skips the nested grid's origin write that a fresh run makes once the rows above it have been realized at a different estimate.
