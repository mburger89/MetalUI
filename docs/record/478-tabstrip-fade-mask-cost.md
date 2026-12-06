# 478 — The tab strip's fade mask costs the opaque fade's allocations (`TBS-U`, `CM-K`)

Branch `perf/tabstrip-fade-mask-cost`, on master `0e0e81cc`. Amends record 473 (`TBS-T`) and `CM-A`. Class M, no divergence (no label used).
Alloy: the clear-bar fade of record 473 was +4,579 allocations (+27 %) a painted frame over the opaque fade. Target: within +5 % of it.

## Where the 4.6k allocations were

An allocation counter read between the phases of one frame (14 tabs at tab 7, both ends clipped, 188 leaves, debug build; the
instrumentation is not committed):

| phase | extra allocations |
| --- | --- |
| each leaf walked through `insertThroughScopes` / `processScopes` into the scope's captures (a `[leaf]`, a tuple array, an `Array(repeating:)` of depths per leaf) | about 1,100 |
| the mask mark inserted on every capture (`groups.insert(mark, at: 0)`), then `Array(primitives[i..<j])` and `removeFirst` per leaf in `insertLeaves` | about 1,130 |
| the group's `paintedBounds` (`for` over six arrays; 428 for 188 leaves) | 428 |
| the group scene's `finalize` sort (850 more than the main scene's: 1,367 for 188 entries, 29 rects and 159 glyphs, against 453 for 221 in the main scene) | about 850 |
| the mask scene (13 rects, built and finalized) | about 106 |
| the rest (`noteCaptured`, the backdrop scan, the scope itself) | about 400 |

The ramp was never the cost (record 473 cut it to one strip and saved 143). The cost was per leaf, so general.

## What changed (all general, `CM-K`; the strip's code is untouched)

1. `Frame.capturesAtCompositeTop`: a leaf (a primitive or a text draw's glyphs) emitted while the innermost paint scope is a composite
   one, with no recorder open, the scope not suspended and no backdrop in the leaf, is appended to the scope's captures and depths
   directly. The walk did exactly that and stopped. Every other leaf takes the old road.
2. `Frame.closeMaskScope`: with no scope outside it, no `retainLog` and no final tap, the masked group is made by
   `insertMaskedGroup(captures, mask:)`; the mark inserted on each leaf and removed by `insertLeaves` was the same call by another road.
   A backdrop in the scope, an outer scope or a recorder takes the old road (the backdrop branch is the old fallback, line for line).
3. `Scene.paintedBounds` reads its arrays with `while` loops (`CV-R`): 428 to 2.
4. `Scene.finalize` merges its six per-kind runs by hand (`Scene.mergedByKind`) when each is in draw order and the scene holds under
   1,024 entries; otherwise `merged.sort` as before (the sort's scratch block of a large scene is `G52`'s, so the large path and its
   large-allocation pins are untouched). Keys are unique per scene (the insertion sequence), so the order is the sort's. Sort cost
   at 188 entries: 1,367 to 18; at 221 entries in the main scene: 453 to 18. This one lowers every painted frame, not only a masked one.

## Cost (requests / allocations; a forced redraw, then one scroll step; 14 tabs at tab 7, both ends clipped)

| strip | record 473 (master) | now |
| --- | --- | --- |
| opaque bar, colour strips | 292 / 17,137 and 294 / 25,088 | 292 / 16,702 and 294 / 24,379 |
| clear bar, mask | 290 / 21,716 and 292 / 29,476 | 290 / 17,572 and 292 / 25,260 |
| opaque, no modifier | 280 / 16,662 and 282 / 24,145 | 280 / 15,401 and 282 / 22,850 |
| clear, no modifier | 279 / 16,670 and 281 / 24,154 | 279 / 15,355 and 281 / 22,803 |

The clear bar: -4,144 idle (-19 %), -4,216 a scroll step; +2.5 % idle and +0.7 % a scroll step over master's opaque fade (target +5 %,
18,000 and 26,300), +5.2 % idle over the opaque fade as it now is. Requests unchanged. Run-to-run drift on this machine is a few
hundred allocations (the opaque scroll row read 24,379 and 24,655), so the pins are master's numbers for the three unchanged rows
and the brief's +5 % for the clear bar. The remaining +870 over the opaque fade: the 13-rect mask scene built and finalized (about 110),
the leaves' capture and the group (about 520 in the scope), the group box and quad.

Other masks: 40 rows of text and swatches under `clipShape(Ellipse())` cost 9,646 allocations plain and 10,684 masked now (idle frame, 160 and 161
element requests); with the capture fast path off the masked frame reads 11,344, with the direct group off 12,987.

## Not taken

- A smooth gradient mask or a mask cached per (size, ends): the mask is about 110 allocations of the frame, so a cache saves nothing
  that matters and costs a bounded table; the ramp stays 12 strips (the carried "stepped" look is unchanged).
- Fade at composite time with no group: the group is what multiplies alpha without a field on the hottest structs (record 473).

## Tests

`Tests/MetalUITests/MaskScopeCostTests.swift` (new, 2): `aSceneOfTwoInterleavedKindsFinalizesWithoutSortingAllocations` (32 rects and
156 glyphs interleaved: finalize at most 150 allocations, both kinds in order) and `aMaskScopeCostsItsLeavesNoWalkAndNoMark` (40 rows of
text and swatches under an ellipse clip: one group, one extra element request, allocations at most plain + 1,100). The merge's output
equality with the sort is held by `SceneFinalizeMergeOrderTests` (seeded random scenes of all six kinds: 200 and 1,023
entries on the merge path, 1,100 and an out-of-order run on the fallback sort; `SceneFinalizeIdentityTests` no longer exists). `aClearBarsFadeCostsWhatIsPinnedWhenPaintedAndNothingAtRest`'s pins moved down (above).

| mutation (applied alone, then restored) | red |
| --- | --- |
| `capturesAtCompositeTop` returns `false` | `aMaskScopeCostsItsLeavesNoWalkAndNoMark` (11,344 against 9,646 + 1,100) |
| the direct masked group disabled (mark road) | `aMaskScopeCostsItsLeavesNoWalkAndNoMark` (12,987), `aClearBarsFadeCostsWhatIsPinnedWhenPaintedAndNothingAtRest` (clear 19,455 / 27,163) |
| the hand merge disabled (always `sort`) | `aSceneOfTwoInterleavedKindsFinalizesWithoutSortingAllocations`, the clear-bar cost pin (18,947 / 26,675) |
| `mergedByKind` picks the later key instead of the earliest | `SceneFinalizeMergeOrderTests` 200- and 1,023-entry arms (the 1,100 and out-of-order arms sort, so stay green) |
| `mergedByKind` prefers the higher run index on an equal key | none: keys are unique per scene (`nextSequence`), so a tie never happens (an equivalent mutant) |
| `counts` with the rect and glyph counts swapped | none: the runs then fail the in-order check, `mergedByKind` returns `nil` and the sort gives the same order (an equivalent mutant) |

`SceneFinalizeMergeOrderTests` (`Tests/MetalUIRenderTests/SceneFinalizeMergeOrderTests.swift`, new): a seeded SplitMix64 inserts all six kinds in random kind order with layers 0..<3 and orders 0..<4, finalizes, and compares each per-kind array and `drawList` with one sort by (layer, order, sequence). Arms: 200 entries (merge), 1,023 (merge), 1,100 (sort), 200 with one kind's run reversed, each kind in turn (sort). The scene does not say which path ran, so each arm asserts the order only.

`paintedBounds`'s `while` loops are not mutated alone: the 428 are inside the clear-bar and mask-scope pins, which they help to hold.
