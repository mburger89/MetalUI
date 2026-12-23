# 520 — an insert at the start of a lazy stack at its top is shown (`fix/lazy-prepend-at-top`)

Date 2026-12-23, master `bd953c747`. Ruling `LZ-AC` (amends `LZ-G` and `VL-G` item 3 for lazy containers), class A, divergence 268. Probe `swiftui-lazy-prepend.swift` (two identical runs, arms `a`..`j1`, `i`..`i7`). Plexus report.

## Difference
`VL-G` (from gpui: the row on top does not move) reached the lazy containers through `LZ-G`, so an item inserted at index 0 with the scroller at offset 0 landed off screen. SwiftUI shows it. SwiftUI's eager stacks and MetalUI's already agreed.

## Fix
`LazyLinePlanner.plan`'s rebuild: with the enclosing scroller's offset along the axis at most 0.5, the index is rebuilt by id with no anchor (line 0 stays on top, shift 0), so the first frame draws the new item. Stacks and grids share it. Kept anchoring: a content or outline `List` (`keepsRowAtTop`), a `scrollPosition(id:)` binding holding an id and an end-anchored or end-following scroller (both in `ScrollContext.holdsRowAtTop`, a `Bool` in the context's padding). `beginLayout` returns whether the binding holds an id, so it is read once.

## What the probe changed
- A position binding's REPORTED id holds the row as a written one does (`k`: wheeled away and back, the binding reads id 0, SwiftUI keeps it), so the flag is "holds an id", not "the app wrote it". A clip-view scroll never writes the binding, so the wheeled arms hand the scroll view a `CGEvent`-made event directly.
- `h1`: under a header, at offset 20, SwiftUI shows the new item: it asks whether the stack is scrolled, not the scroller. The task asked for the scroller's offset; this is divergence 268 (the local-top rule would match it).
- `j1`: a released bottom anchor at offset 0 shows the new item in SwiftUI. Bottom-anchored behaviour was left alone by instruction; also divergence 268.
- A grid with ONE item inserted already showed it (no old line key survived, shift 0); the two-item arms (`i5`..`i7`) are the discriminating ones.

## Tests
`LazyPrependTests` (`MetalUITestingTests`, window harness, both axes, read from the first frame after the insert: offset, leading item, binding and its write count). `LazyPrependCostTests` against a same-process control (`lazyTopResetEnabled` off). No existing test changed: none pinned an insert at offset 0.

## Cost
Under `SWIFT_DETERMINISTIC_HASHING=1`, 150 rows, element requests / allocations; the control's numbers were also measured on a detached `origin/master` and are identical.

| Frame | master | branch |
|---|---|---|
| idle | 14 / 905 | 14 / 905 |
| wheel step | 16 / 1020 | 16 / 1020 |
| insert at the top | 15 / 3557 | 14 / 3345 |
| insert in the middle | 16 / 3621 | 16 / 3621 |
| with `scrollPosition`: idle | 14 / 1048 | 14 / 1048 |
| with `scrollPosition`: wheel step | 16 / 1181 | 16 / 1181 |
| with `scrollPosition`: insert at the top | 15 / 3709 | 14 / 3488 |
| with `scrollPosition`: insert in the middle | 16 / 3782 | 16 / 3782 |

A first version cost one allocation a frame: `unitWrapper != nil`, an optional-closure test (the trap record 510 names), replaced by `cachesFlatten`.

## Mutations
| Mutation | Reddens |
|---|---|
| threshold 0.5 to 1.5 | `anInsertPastTheTopKeepsWhatIsOnScreen` (`g`) |
| drop the binding's id from the flag (both scrollers) | `aHeldPositionKeepsItsItemAtTheTop`, `aLazyGridAtItsTopShowsTheNewItems` (`i7`), `aLegacyScrollViewAnswersTheSame` |
| drop it from `ScrollView` only | `aLegacyScrollViewAnswersTheSame` |
| drop the end anchor from the flag | `anEndAnchoredScrollerIsLeftAlone` |
| grid call keeps the row | `aLazyGridAtItsTopShowsTheNewItems` |
| local top instead of the scroller's offset | `aHeaderAboveTheStack` (`h1`) |
| content `List` no longer keeps its row | `aContentListAtItsTopStillKeepsItsRow` |
| the ruling off | `anInsertAtTheTopShowsTheNewItem`, `aHeaderAboveTheStack`, the grid, two-axis and legacy tests |

## Not done
`ScrollOffsetPixelSnapTests`, `ScrollPhaseCostTests` and `ScrollThumbCostTests` pin absolute allocation counts that fail on this machine with and without this change (1482 against 1562, 6565 against 6625), identically with `Sources` at master.
