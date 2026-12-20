# 515 — A lazy container inside a lazy unit windows against the scroller's viewport (`perf/nested-lazy-grid-window`)

Date 2026-12-20, master `fc403b3f`. Ruling `LZ-AB` (amends `LZ-E`, `LZ-AA`; next `LZ-AC`), class M, probe `swiftui-nested-lazy-grid.swift` `N1`..`N6` (two identical runs), no new divergence (637 unchanged). Number 514 is taken in parallel by the content-type branch (`feat/content-type-movie`); 515 was chosen to avoid the clash.

## Request (Bismuth)
A `LazyVGrid` of 32 cells nested in a row of a lazy `LazyVStack` did not window against the outer scroller: every cell got `onAppear`.

## Investigation
- SwiftUI (probe): a grid far below builds and appears nothing (N3, N5b), a grid at rest shows the viewport's cells (N1, N2, N4a, N4b), N6 (a grid scrolled past) is imprecise in SwiftUI itself (44 of 60 built, none of the first eight appear): not a divergence.
- MetalUI cause: `LazyLinePlanner.plan` clamped `top = min(max(0, windowOffset - origin), max(0, total - viewport))`, copied from `List.variableWindow` where the origin is 0. A container wholly below or above the viewport realized about eight lines as if on screen; a fresh container has no stored origin (written only in prepaint), so the scroller's offset was taken for the grid's; the cold frame (`viewportExtent == 0`) realizes `coldLines` (32).
- A nested grid's own `VL-G` anchor adjustment was applied to the whole scroller even when the grid was wholly above the viewport: a double compensation (a 112 pt jump on the way up a bottom-anchored transcript).

## Choice
First version: a nested container realized nothing on its first build and on a cold frame, read the viewport's top from the enclosing container, and stored its origin like any container. Two problems, found by the coordinator's review and verify mode: it drew blank for a frame (a flicker on every new row of a chat stream), and **its stored origin was a correctness bug**. A replayed `.equatable()` row skipped the compared `LazyOrigin` write, so the next plan windowed by a stale origin and cells the viewport held were missing (measured on that commit, the anchor transcript: row 6 lines 6 and 7 at wheel steps 19 to 21); `METALUI_VERIFY_RETAINED=1` trapped `writeMissed` on exactly that entry. The cause is that the origin moves in content space whenever a row above is re-measured, and a replay keeps the screen position, so a replayed row's stored origin can be stale and nothing in the ledger key says so.

Now: the hint is the only origin a nested plan reads, and a nested container stores none (`LazyOrigin.offset` stays 0), so there is no write for a replay to skip. Every unit gets its own hint, the viewport's top in the unit, computed from the enclosing container's index; a fresh nested container is windowed by it at once (estimated or not), so it is never blank; on a cold frame the window's extent bounds the viewport.

## Change
- `ScrollContext.nest` (`ScrollView.swift`): a flag and a `Float` in the padding after `followsEnd`, so the context is no larger; in `==` (a graft that read a nested window is replayed only over the same one). `ScrollNest` is one `Double`: the viewport's top in the unit. `Frame.exchangeScrollNest` sets it in place on the top of the stack (no push, no allocation); `LazyStack`/`LazyGrid` set it per unit (per line for the grid) from `plan.localTop` less the unit's start, the start found with one `offset(of:)` and then `extent(at:)` sums. `Frame.windowExtent(along:)` is the cold-frame bound (`contentSize`).
- `LazyLinePlanner.plan` (`LazyCore.swift`): a nested container uses the viewport extent, or the window's on a cold frame, `rawTop = nest.value`, the intersection (`outside`: no line when wholly outside the viewport plus the container's own overscan, leading or trailing extent, measured extents kept), `windowTop` (viewport intersected with the container, `lead`), and `anchor = nil` unless the viewport's top is inside it. `prepaint` takes `nested:`, computes the real origin for its own decisions and does not store it. Non-nested containers take master's clamp and cold slice exactly; `plan.localTop` only feeds the hint.
- Carried: `List.variableWindow` and `prepaintVariableRows` (see `LZ-AB`).

## Numbers (`SWIFT_DETERMINISTIC_HASHING=1`; master `fc403b3f` measured by the same bodies in a detached worktree)
| | master | here |
|---|---|---|
| stack idle / wheel: requests, allocations | 27 / 1320, 27 / 2698 | same |
| grid | 65 / 3180, 65 / 6418 | same |
| stack bottom-anchored | 25 / 1231, 29 / 2876 | same |
| grid bottom-anchored | 57 / 2816, 65 / 6405 | same |
| nested anchored transcript (4 grids in 12 rows) | 1 / 3639, 1 / 9592; 128 cells ever appeared | at most those (pinned `<=`) |
| nested grid in row 1 | 72 / 3548, 72 / 7154 | at most those (pinned `<=`) |
The 40-step anchor trace (labels in view after each 25 pt wheel step up) equals master's literally. No pin or ceiling moved.

## Tests
`NestedLazyWindowTests` (cells that EVER appeared, cold frame included; the cold frame may draw at most `coldBound` lines, a 200-point viewport of the 24-point fallback estimate plus the overscan each side, and nothing wrong stays): far below (N3, N5b), at rest (N1, N2, N5a), half scrolled in (N4a, N4b), the overscan row (N7), built while scrolled in a fixed-height unit (N8), a Bismuth-shaped bottom-anchored transcript, a row appended at the bottom of an anchored transcript draws its grid on the frame that adds it, a window opened with a nested grid in view draws it on its first frame, a nested `LazyVStack`. `NestedLazyAnchorTests`: the 40-step trace against master's literal, **`aReplayedRowsNestedGridHoldsEveryCellTheViewportHolds`** (every grid line the viewport intersects has its four cells live after each step: red on the first version of this record, with the holes above, green now) and the cost pins (non-nested requests equal and allocations at most master's).

## Mutations (each reddened named tests)
Hint removed: 8 tests (N3/N5b, N7, N8, the Bismuth and first-frame tests, the nested stack at rest). Intersection removed: 4 tests (N7, N8, the nested stack, the Bismuth far row). Cold bound removed: 5 tests (N3/N5b, the first frame, N1/N2/N5a, the Bismuth far row). Above-case extent collapsed: `aReplayedRowsNestedGridHoldsEveryCellTheViewportHolds`. Storing the nested origin again reddened nothing under verify mode: with the hint as the plan's only input the trap's window dynamics do not recur, so verify mode is a check on this record, not a test of it.

## Verify mode (`METALUI_VERIFY_RETAINED=1`)
The new suites trap nowhere (only their allocation pins, which verify's double build moves). The retained, lazy, scroll, outline, table, list-selection and code-view suites: only the known count and allocation pins.

## A container that is the scroller's content but not at its top
`outside()` also applies to a non-nested container with a stored origin that is not end-pinned, so `ScrollView { VStack { header; LazyVStack; footer } }` realizes no row while the viewport is wholly above or below the stack (and its overscan), where master realized the viewport's lines from the clamped offset (SwiftUI builds none: probe `N3`). `ScrollContentLazyWindowTests`: a 500-point header, 60 rows (or 240 grid cells), a 500-point footer in a 200-point window. The cold frame realizes master's slice (at most 32 lines; a non-nested container's cold frame is unchanged) and it is gone at rest; nothing appears at rest or while the viewport is more than the overscan above the stack; scrolled through, only rows near the viewport appear, the visible rows are the viewport's plus the overscan, and past the end into the footer none is visible; scrolling back up from the bottom puts the header and footer labels exactly where the wheel puts them. Master-like (this intersection off) the stack and grid realize rows at the bottom of the footer and fail the visibility checks. Element requests over the same 32 wheel steps (3 frames each): stack 2268 to 2088, grid 7398 to 6678, the most in one frame unchanged (26, 86): never more.

## Limits
A nested container reordered while wholly outside keeps its stale index until the viewport returns. On a cold frame or first build the hint is only as good as the enclosing container's estimates, so the first lines can be drawn where the last are in view for a frame (bounded as above).
