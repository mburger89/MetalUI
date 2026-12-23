# 520 — an insert at the start of a lazy stack that is not scrolled into is shown (`fix/lazy-prepend-at-top`)

Date 2026-12-23, master `bd953c747`. Ruling `LZ-AC` (amends `LZ-G` and `VL-G` item 3 for lazy containers), class A, divergence 268. Probe `swiftui-lazy-prepend.swift` (two identical runs, arms `a`..`j1`, `i`..`i7`, `n1`..`n4`). Plexus report.

## Difference
`VL-G` (from gpui: the row on top does not move) reached the lazy containers through `LZ-G`, so an item inserted at index 0 with the scroller at offset 0 landed off screen. SwiftUI shows it. SwiftUI's eager stacks and MetalUI's already agreed.

## Fix
`LazyLinePlanner.plan`'s rebuild: with the viewport's top within 0.5 of the container's leading edge or before it (`rawTop`: the offset less the stored origin, the nest's value for a nested container), the index is rebuilt by id with no anchor (line 0 stays on top, shift 0), so the first frame draws the new item. Stacks and grids share it. Kept anchoring: a content or outline `List` (`keepsRowAtTop`), a `scrollPosition(id:)` binding holding an id, a following scroller and an end-anchored one still at its end or with nothing to scroll (`ScrollContext.holdsRowAtTop`, per axis through `ScrollAxisContext`; `beginLayout` returns whether the binding holds an id, so it is read once).

The first version asked for the SCROLLER's top (the brief's wording) and held every end-anchored scroller, leaving `h1` and `j1` as differences; both were then decided for SwiftUI.

## What the probe changed
- A position binding's REPORTED id holds the row as a written one does (`k`: wheeled away and back, the binding reads id 0, SwiftUI keeps it), so the flag is "holds an id", not "the app wrote it". A clip-view scroll never writes the binding, so the wheeled arms hand the scroll view a `CGEvent`-made event directly.
- `h1`: under a header, at offset 20, SwiftUI shows the new item: it asks whether the stack is scrolled, not the scroller.
- `j1`: a released bottom anchor at offset 0 shows the new item.
- `n1`..`n4`: nested in a lazy stack the answer is the same, header in its own unit or in the stack's. `n3` is the one MetalUI does not match (divergence 268): a nested container stores no origin and knows only its unit's.
- A grid with ONE item inserted already showed it (no old line key survived, shift 0); the two-item arms (`i5`..`i7`) are the discriminating ones.

## Tests
`LazyPrependTests` (`MetalUITestingTests`, window harness, both axes, read from the first frame after the insert: offset, leading item, binding and its write count). `LazyPrependCostTests` against a same-process control (`lazyTopResetEnabled` off). No test on master changed: none pinned an insert at offset 0.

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
| the scroller's offset instead of the container's top | `aHeaderAboveTheStack` (`h1`), `aNestedStackAsksWhetherItIsScrolledInto` |
| every end-anchored scroller holds (the `j1` exemption back) | `anEndAnchoredScrollerHoldsOnlyAtItsEnd` |
| no end-anchored scroller holds unless following | `anEndAnchoredScrollerHoldsOnlyAtItsEnd` (at the end, not following) |
| the horizontal slot takes the primary axis's flag | `aTwoAxisScrollersBottomDoesNotHoldItsHorizontalStack` |
| drop the binding's id from the flag (both scrollers) | `aHeldPositionKeepsItsItemAtTheTop`, `aLazyGridAtItsTopShowsTheNewItems` (`i7`), `aLegacyScrollViewAnswersTheSame` |
| drop it from `ScrollView` only | `aLegacyScrollViewAnswersTheSame` |
| grid call keeps the row | `aLazyGridAtItsTopShowsTheNewItems` |
| content `List` no longer keeps its row | `aContentListAtItsTopStillKeepsItsRow` |
| the ruling off | `anInsertAtTheTopShowsTheNewItem`, `aHeaderAboveTheStack`, the grid, two-axis and legacy tests |

## Full run and verify mode
Root 8273 tests in 94 suites (`--build-system native`, `--no-parallel`, `SWIFT_DETERMINISTIC_HASHING=1`): 8 issues, all in the seven pins under "Not done". `METALUI_VERIFY_RETAINED=1` over 708 lazy, scroll, nested and position tests: no trap; 13 issues, all allocation or table count pins. No test on master was changed.

A version of the fix asked `ScrollChrome` for the end-anchor answer and cost five allocations a frame: `chrome` is a computed property and each build of it allocates in the debug build, so `holdsEnd` is on `DefaultScrollAnchors`.

## Not done
Seven exact allocation pins fail on this machine: `aNonAnimatableComponentAllocatesWhatItDid`, `aTerminalWithNoFallbackFontCostsMastersSteadyAndOutputFrames`, `theMaskCountersAddNothingToAnIdleFrame`, `theRedoneWorkFieldsAddNothingToAnIdleFrame`, `snappingAddsNoAllocationsAndNoElementRequestsToIdleAndScrolledFrames` (`ScrollOffsetPixelSnapTests`), `aScrollerWithoutTheModifierCostsWhatItCostOnMaster` (`ScrollPhaseCostTests`) and `anIdleFrameAndAWheelStepCostWhatTheyCostOnMaster` (`ScrollThumbCostTests`). They fail the same way with master's `Sources` on this machine, all reading lower than pinned, and pass on CI. Nothing was re-pinned.
