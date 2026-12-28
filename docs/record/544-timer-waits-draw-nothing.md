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

NEWTESTS

Changed, each pinning the per-tick frames this record removes (the coordinator accepted the tooltip one):
`thePendingTooltipKeepsTheLinkAwakeOnlyWhilePending` `[1,1,1,0,0]` to `[1,0,1,0,0]`;
`aPendingGestureKeepsFramesComingOnlyWhilePending` `[1,1,1,1,0,0,0]` to `[1,0,0,1,0,0,0]`; two `ScrollPhaseTests` assertions
on the removed property (one now reads `awaitsADeadline`, one is covered by the deadline cost test);
`FrameTimingWhyTests` 1.4 pinned `why=timer`, now an immediate draw with no `why=`.

## Mutations

MUTATIONS

## Cost

COST

## Carried

- The display link still ticks during a wait (no platform one-shot timer: `SP-R`'s reason), without drawing.
- Each pointer move inside a `.help` region still asks for a frame, though nothing visible changes
  (`pointerEventChangesNothing` requires an idle tooltip).
