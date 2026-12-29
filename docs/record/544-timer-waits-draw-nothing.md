# 544 — A wait draws no frame: tooltip, gesture timers, held track press

2026-12-28, branch `perf/tooltip-wait-idle`, from master `989d2ee2`. Ruling `MN-BA` (menus, popovers, tooltips decisions),
class M, no API, no divergence, no probe (nothing SwiftUI-visible changes: what draws, not what is drawn).

## The gap

While the pointer rested on an element with `.help`, the pending tooltip drew a full frame on every display-link tick for its
1.0 s delay. A pending long press or tap sequence and a held scroll-track press did the same. The user's rule: an idle frame
costs zero CPU; a wait must not draw.

## Cause

`Window.awaitsATimer` (`HT-Z` item 2) named all three, and `drawFrameIfNeeded`'s guard drew a frame whenever it was true. The
keyboard tooltip (`MN-AY`) and the scroll phase's deadline (`SP-R`) already waited the other way: return early, draw nothing,
keep the link running.

## What landed

`awaitsATimer` is gone. The three waits joined the early return (`Window.awaitsADeadline`). Each already asked for its own
frame when something happens: `advanceTooltip` when it shows, `advanceGestures` when a callback runs, `advanceScrollThumb`
when it pages. No stamp, delay or cadence moved, so each fires on the tick it did. A tap sequence that lapses with nothing to
run, and a track press that has nothing left to page, now draw nothing at all.

One behaviour change: immediate input (`FP-M`) no longer declines during these waits (the trace's `why=timer` is gone), so a
key or button event draws at once. Its timestamp is the link's time now (`AN-AL`).

## Tests

Written first and red on master's sources (9 tests, 69 issues; the cost test's red is mutation B, its first version having
hovered empty space):

- `TooltipWaitTests` (3): the wait draws no frame and leaves the link running, one frame shows the tooltip at the same
  time and place; a key event half way through draws at once on the link's time (`AN-AL`) and the tooltip still shows on
  time; an in-window menu row's tooltip.
- `GestureTests` +2: a deferred tap's wait draws nothing and fires on the same tick; a lapsed tap sequence draws nothing.
- `ScrollThumbTests` +1: a held track press draws exactly the frames that page it, first repeat at 0.35 s, then 0.05 s.
- `TooltipWaitCostTests` (1): below.

Changed, each pinning the per-tick frames this record removes (the coordinator accepted the tooltip one):
`thePendingTooltipKeepsTheLinkAwakeOnlyWhilePending` `[1,1,1,0,0]` to `[1,0,1,0,0]`;
`aPendingGestureKeepsFramesComingOnlyWhilePending` `[1,1,1,1,0,0,0]` to `[1,0,0,1,0,0,0]`; two `ScrollPhaseTests` assertions
on the removed property (one now reads `awaitsADeadline`, one is covered by the deadline cost test);
`FrameTimingWhyTests` 1.4 pinned `why=timer`, now an immediate draw with no `why=`.

## Mutations

MUTATIONS

## Cost

A window with no `.help`, gesture timer or held press: a redraw asks 37 element requests and 5,175 allocations, master's
and a same-process control's; thirty ticks after a hover draw nothing (2 allocations). With `.help` on 12 rows: 37
requests, 5,236 allocations (master's), and the thirty waiting ticks draw 0 frames and allocate no more than the plain
window's (0). No new stored property. Locally `ScrollThumbCostTests` and `ScrollPhaseCostTests` read their idle pin
low (6,565 against 6,625), as with master's sources on this Mac (record 520); CI is the judge.

## Carried

- The display link still ticks during a wait (no platform one-shot timer: `SP-R`'s reason), without drawing.
- Each pointer move inside a `.help` region still asks for a frame, though nothing visible changes
  (`pointerEventChangesNothing` requires an idle tooltip).

## Mutations

Each run over the new and changed tests (20 run):

- the three waits dropped from `awaitsADeadline` (the link pauses on them): `theTooltipsWaitDrawsNoFrameAndOneShowsIt`,
  `aDeferredTapsWaitDrawsNoFrame`;
- master's behaviour (the three draw per tick and decline an immediate draw): 10 tests red, the seven new ones that wait
  among them, 3.24, the pending-gesture pin and `aKeyWhileATooltipIsPendingIsDrawnAtOnce`;
- what fires asks for no frame, and an immediate draw takes the last noted tick's time: 8 tests red.

