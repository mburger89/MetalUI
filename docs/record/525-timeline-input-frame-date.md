# 525 — a timeline on a frame drawn for input shows the current date (`fix/timeline-input-frame-date`)

Date 2026-12-24, master `aceea13d`. Ruling `KF-AU` (amends `KF-K` item 4 and `KF-AT` item 3), class A, no divergence. Found while fixing record 522; Bismuth's shape (Return reveals an elapsed-time row) is one of the tests. No probe: an idle display link cannot be probed headlessly.

## The bug
A frame drawn at once for input at an idle window (`FP-M`) carries the last tick's timestamp, as old as the link has been paused. A `TimelineView` appearing on it got that old date: a `.periodic` row showed it until its (already past) wake drew another frame, and a paused `.animation` timeline kept it while paused. With no offset taken yet, that frame also took one from the old timestamp, so the next tick took it again and drew an extra frame.

## Fix
`TimelineStore.frameDate(at:)` is what a timeline's context reads. A tick's frame (`drawsFromTick`, set around the tick closure's draw) and a pinned offset date from the timestamp as before. Any other build is dated `max(wallClock(), timestamp + offset)` and takes no offset. `date(at:)`, deadlines and `Frame.timestamp` are unchanged (`KF-AU` item 5).

## Cost
No element request and no allocation added. One `Date()` per timeline built outside a tick; none on a tick beyond `KF-AT`'s, none with no timeline. Measured before the fix (master's source) and after, identical (debug, cheapest of 24):

| window | idle tick | ticked frame | input frame |
|---|---|---|---|
| no timeline | 0 requests, 0 allocations | 2, 136 | 2, 146 |
| one periodic timeline | 0, 0 | 4, 202 | 4, 212 |

The tests compare allocations with the same window with the offset pinned (or the clock moved), never with these numbers.

## Tests
`TimelineInputFrameDateTests`, 7 functions (8 cases), fake wall and pacing clocks, a recording scheduler. On master's source: the key reveal, the draw outside a tick, the anchored Return arm and the periodic cost (wall reads) were red. Mutations, each reddening (with `TimelineClockDriftTests` run beside):

| Mutation | Red tests |
|---|---|
| no wall-clock arm | key reveal, draw outside a tick, Return row, periodic cost |
| `drawsFromTick` never reset | the same four |
| `drawsFromTick` never set | never before the last tick's, Return row, periodic cost, and drift's jitter, set back, stepped animation, pending wake, periodic steady cost |
| no `max` | never before the last tick's |
| no pinned guard | pinned offset, periodic cost |
| a frame outside a tick anchors the offset | Return row (`anchored: false`) |
| wall clock read every frame | pinned offset, both no-timeline costs, both periodic costs |
| an array allocated in the arm | periodic cost |

## Found, not fixed
`Frame.timestamp` is still the old tick's on such a frame, so an animation started by that key starts in the past: a scratch test (idle window, key runs `withAnimation(.linear(duration: 1))`, clocks moved an hour) read widths 10 then 100, nothing between. Same on master's path; outside this record.

## Full run
`--build-system native`, `--no-parallel`, `SWIFT_DETERMINISTIC_HASHING=1`, in two processes: `FrameLoopTests` alone (9 tests, green) and the rest (8289 tests in 94 suites), green except `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` (its write-allocation pin, this machine's known failure, the same on master).
