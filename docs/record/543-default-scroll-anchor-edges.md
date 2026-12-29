# 543 — a default scroll anchor after a shrink or a short start (`fix/default-scroll-anchor-edges`)

Date 2026-12-28, master `989d2ee2`. Ruling `DSA-K`, class A, divergence 270. Bismuth gap 16. Probe `docs/probes/swiftui-default-scroll-anchor-edges.swift` (arms `E1`-`E3`, two identical runs).

## Report
Two edges of `.defaultScrollAnchor(.bottom)` in a chat transcript, read from the code, not reproduced: (1) a shrink that clamps a scrolled-up offset re-arms following; (2) content that shrinks to exactly the viewport's height is never followed again.

## What SwiftUI does
(1) The same as MetalUI: a clamp to the end follows again (rows removed, a block collapsed, the viewport grown). Not changed; pinned. (2) The exact fit is the end: what is added is followed, wherever the user had scrolled. Not so for `.sizeChanges` alone on a scroller never at its end. Also measured: content shorter than the viewport is followed only under an end alignment, where MetalUI's initial role had pinned it (`.bottom` with a `.top` alignment, or `.initialOffset` alone).

## Fix
`ScrollChrome.anchoredOffset`: `DSA-K`. One `Bool`, `ScrollAnchorMemory.reachedEnd`, in the struct's padding. No lazy container changed.

**Behaviour change for apps:** a short scroller anchored `.bottom` for `.initialOffset` only, or with a `.top` alignment, no longer jumps to the end when it first overflows.

## Tests and mutations
`DefaultScrollAnchorEdgeTests` (`MetalUITestingTests`): the probe's arms by name, the idle check and the cost. A wheel here moves exactly what is asked (SwiftUI's phased wheel moved 148 of 150). `E1i` uses an eager stack: a lazy one with no pinned end rests at the wrong offset when rows past its window are removed (record 523, carried; seen on master here, 630 for 1400). Red on master's source: `E2a`, `b`, `e`, `g`, `k`, `E3a`, `c`, `f`, `i`-`m`, `p`, `q`, `n`.

Each applied alone (one build with an environment switch, reverted), over the two default-anchor test files:

| Mutation | Reddened |
| --- | --- |
| short content not unpinned | `E2k`, `E3f`, `j`, `k`, `l`, `m`, `q`, `theSecondGrowthAfterATopAlignedOneStays` |
| no pin at the exact fit | `E2a`, `b`, `e`, `g`, `E3a`, `c`, `e`, `i`, `p` |
| the exact fit ignores `reachedEnd` | `E2g`, `E3c`, `p` |
| the exact fit pins whatever the history | `E2j`, `E3b`, `d` |
| the exact fit ignores the initial role | `E3e` |
| an allocation in the anchored path (the switch's own `String`) | `theEdgesCostNothing`, both arguments |

A sixth, unpinning short content even under an end alignment, reddened no test: the alignment pins again below, so the condition was dropped.

## Cost
Element requests and allocations (`SWIFT_DETERMINISTIC_HASHING=1`, this Mac, debug), idle and one wheel step of a 100-row lazy transcript: no anchor 32 / 3323 and 32 / 3329, `.bottom` the same. Master's sources read the same four figures. At the exact fit (10 rows): 22 requests and 2213 idle allocations with and without the anchor; a wheel there draws nothing. No pin or ceiling moved. `snappingAddsNoAllocationsAndNoElementRequestsToIdleAndScrolledFrames` reads 1482 against its 1562 pin on this Mac, as on master (record 520's list); that scroller has no anchor.

## Divergence count
270 taken; next label 278. Gap 9's branch (record 538, divergence 274) landed first, so the live count is 276 after the merge-up.

## Carried
`E3n` (divergence 270). The role cases no arm reads: an exact fit under `.initialOffset` alone or `.alignment` alone after a scroll (master's behaviour kept).
