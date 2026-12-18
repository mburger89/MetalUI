# 508 — A lazy stack stays lazy across `if`, `if`/`else` and `switch` at its own level (`fix/lazy-stack-mixed-content`)

Date 2026-12-18, master `90fa8285`. Ruling `LZ-AA` (amends `LZ-B`), class A (SwiftUI builds only the window in every shape), divergence 636 narrowed, no new label (265 unused).

## Symptom
MetalFlow's inbox (`QueueView`): a `LazyVStack` holding a header, rows, an "EARLIER" label and more rows built every row (a test saw 150), so it went through one `ForEach` over an enum of items.

## Diagnosis
Tuples and several `ForEach` blocks were already windowed (`Pair`/`TupleGroup` are `LazyFlattenable`); the failing member was the conditional: `lazyFlattenMember` returns false for an `OptionalGroup`/`EitherGroup` (`switch` is an `EitherGroup`), so `lazyFlattenRoot` returned nil and `LazyStackEngine` took its eager fallback (`LZ-B`, divergence 636). `LazyTree.swift` could already read `if`/`else` as units with the eager path's slot ids, but only for content whose TYPE holds a `DisclosureGroup`. Master, 150 rows in a 200-point scroller: header + two `ForEach` blocks and two `Section`s 13 built (windowed); `if` + `ForEach` 152 built, `if`/`else` 151, `switch` 150, `if` beside `Section`s 153, `if` inside a `Section` 152; 4,537 to 4,628 allocations against 1,018 to 1,080.

## Probe
`docs/probes/swiftui-lazy-mixed-content.swift` `M0`..`M5`, two identical runs: SwiftUI builds 10 rows in all six shapes, an `if` inside a `Section` included.

## Fix
`lazyLevelCapableType` (`LazyTree.swift`): true for `OptionalGroup`, `EitherGroup` and a `Pair`, tuple or `LegacyContent` holding one; `lazyFlattenRoot` and `lazyFlattenTree` take the tree reading when it or `lazyTreeCapableType` holds. It does not look into a `ForEach` or a `Component`, so a `ForEach` whose elements hold an `if` keeps `LazyForEachSource`'s `O(1)` reading (the tree reading would evaluate every element's content per frame, breaking the 100k-row property) and content with no conditional at its own level takes the old path with one cached lookup. Still eager: a `for` loop (`ArrayGroup`), an `if` inside a `Section` (`Section.lazyFlatten` has no pass), and the grids (they call `lazyFlatten` directly): carried in divergence 636 (the grid and `Section` cases a named follow-up, a `Section` tree reading).

## Cost (`--build-system native`, `SWIFT_DETERMINISTIC_HASHING=1`, least of 8 frames; master measured on a detached worktree of `90fa8285` with the same test file)
- Single `ForEach` stack, 150 rows: 14 element requests idle and 16 a wheel step, 1,022 and 1,174 allocations, master's exactly (two runs each); header + blocks tuple 14 and 1,032, master's.
- Mixed shapes after: `if` 13 built, 14 requests; `if`/`else` 13; `switch` 13; `if` beside `Section`s 13 (before 152, 151, 150, 153 built; 153 to 154 requests). Allocations 1,089 / 1,201 / 1,195 / 1,098 (before 4,590 / 4,568 / 4,537 / 4,628).
Without `SWIFT_DETERMINISTIC_HASHING` the same code reads 1,010 to 1,064 idle: pins are `<=` master's under it.

## Tests
`LazyStackMixedContentTests` (6: windowing of 7 shapes, the first rows in order, an `if` flipping, the unchanged single-`ForEach` cost, the mixed cost, an `if` inside a `Section` still eager); `anIfMemberMakesTheContainerEagerAndCounted` and `anIfMemberBesideAForEachRealizesEveryRowInAScroller` flipped (`LazyStackFrameTests`); `anEagerLazyStackLaysItsSectionsOutInSequenceAndPinsNothing` now makes its stack eager with an `if` inside the `Section`. Mutations: the root level check removed reddens `anIfMemberBesideAForEachRealizesOnlyTheWindowInAScroller`, `aMixedLazyStackBuildsOnlyItsWindow`, `anIfFlippingKeepsTheStackWindowed`, `aMixedStackCostsAWindowNotEveryRow`; `EitherGroup` not level-capable reddens `aMixedLazyStackBuildsOnlyItsWindow` and `aMixedStackCostsAWindowNotEveryRow` (if/else and switch cases).

## Verification
Lazy, list, outline, table, section, retained and pinned suites (940 tests) under `METALUI_VERIFY_RETAINED=1` and `METALUI_VERIFY_LAYOUT_MEMO=1`: no trap, only the allocation and count pins verify mode's double build moves (the known Table "beside a redrawing sibling" pins and kin). `METALUI_RUN_100K_LIST_TEST=1` `aListsWorkIsTheSameFor100kRowsAsFor500` and `anOutlinesWorkIsTheSameFor100kPathsAsFor500` pass. `LazyHStack` shares `LazyStackEngine`; a content `List` shares it too (`cachesFlatten`). Lint, inventory and undocumented checks print nothing.
