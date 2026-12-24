# 523 — an anchor's own moves write nothing to `scrollPosition(id:)` (`fix/scroll-position-bottom-append`)

Date 2026-12-23, master `22507742`, merged up onto records 522 and 524 (master `aceea13d`), then onto record 525 (master `60d17e26`), then onto record 526 (master `8f4cf5c1`) (totals before the merge-ups). Ruling `SP-S` (amends `SP-P`), class A, no divergence. Plexus report. 522 is `fix/timeline-clock-drift`'s record.

## Report and cause
`ScrollView { LazyVStack }.defaultScrollAnchor(.bottom).scrollPosition(id:anchor: .bottom)`, 200 rows of 15 points in 300x200: appends of 20 wrote 202, 222, 242, 262 with 219, 239, 259, 279 drawn last. Reproduced. On the append frame the lazy window is built around the offset before prepaint's end anchor moves it; `finishFrame` reported from those targets, and `ScrollPositionRegistry.target`'s `fresh` assumption (the content's end is covered) picked the last of them, the old end plus the overscan. The next frame built the right window at an unchanged offset, so nothing reported again.

## SwiftUI
Probe `swiftui-scroll-position.swift` arm `AP` (two runs): the binding is not written at appearance, nor by appends, a resize or a removal at a held end; a keyboard page writes it. So the expected 219 is not SwiftUI's answer: the binding stays where the last scroll left it (`nil` if there was none).

## Fix
`SP-S`: on a scroller with a position and a default anchor, a move prepaint made (the stored offset was still the last frame's) is not reported. See the ruling. Without a default anchor nothing changes.

**Behaviour change for apps:** an end-anchored list no longer writes its last row at appearance.

## Tests and mutations
`ScrollPositionAppendTests` (`MetalUITestingTests`), 8 functions, under `SWIFT_DETERMINISTIC_HASHING=1`. Red on master's sources: `appendsAtAHeldEndWriteNothing`.

| Mutation | Reddened |
|---|---|
| the anchored test ignored in `update` | every test but the cost test |
| every move of an anchored scroller silent | `aScrollReports…`, `everyOtherMove…`, `theWriteCausesNoScroll…`, `anUnanchored…` |
| compared with the new offset, not the last | `appends…`, `aResize…`, `aCentre…`, `aScrollReports…`, `everyOtherMove…` |
| no `anchors.isEmpty` guard | `anUnanchoredScrollersClampStillReports` |
| `ScrollView` not wired | `appends…`, `aResize…`, `aCentre…`, `aScrollReports…`, `everyOtherMove…`, `theWriteCauses…` |
| `ProposalScrollView` not wired | `appends…`, `aScrollReports…` |
| the offset read with `readState` | `theAnchorReadCostsNoRequestAndNoAllocation` (one allocation on a bound idle frame) |

## Cost
Element requests / allocations, `SWIFT_DETERMINISTIC_HASHING=1`, 200 rows. Control: the same process with `anchorMovesAreSilentEnabled` off; the same figures were read with master's three source files in place.

| Frame | control | branch |
|---|---|---|
| no position, no anchor: idle, append | 35 / 4569, 35 / 8221 | the same |
| no position, anchored: idle, append | 35 / 4748, 41 / 10781 | the same |
| bound, anchored: idle | 35 / 4916 | 35 / 4916 |
| bound, anchored: append | 41 / 11127 | 41 / 10976 |

The rows are framed 15 points high, so every text system lays out the same list (Linux and Windows CI compile these tests).

## Full run
2026-12-23, split into six processes (the single process hung in `App(device:)`'s pipeline join, fixed since, record 524): 8288 tests, two failures, neither this change: `theSeamForcesTheBundledRouteOnMacOSAndNothingElsewhere` (this Mac's SF-symbol metrics) and `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` (4096 allocations against 4092; 4096 with master's sources in place too).

## Carried
See `SP-S`: SwiftUI's lazy stack not following after a keyboard page back to the end; an unanchored lazy list whose rows past the window are removed rests at the wrong offset (475 for 1300), unmeasured against SwiftUI, found while writing the clamp test.
