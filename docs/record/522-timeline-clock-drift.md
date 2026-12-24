# 522 — the timeline clock follows the wall clock after a sleep (`fix/timeline-clock-drift`)

Date 2026-12-23, master `7309e327`. Ruling `KF-AT` (amends `KF-K` item 4), class A, no divergence. Reported by Bismuth from reading the source. Merged up onto record 521 (master `22507742`, reveal-file), then onto record 524 (master `e70c9402`, pipeline-join-thread), docs only.

## Difference
SwiftUI's `TimelineView` context date is the wall clock. MetalUI's was `timestamp + offset`, the offset taken once, and the display link's clock does not advance while the Mac sleeps (nor does SDL's tick clock) or follow a change of the time. No probe: a sleep cannot be probed headlessly.

## What happened before the fix
Confirmed with the re-anchor removed (`TimelineClockDriftTests`, the first test): after the wall clock moved an hour ahead of the link, a `.periodic(by: 1)` timeline showed a date an hour old and **drew on every tick, 300 of 300 in five seconds**: the next entry was past on the wall clock the wake sleeps on, so the wake fired at once and the frame it drew scheduled the same entry again. A deadline (`noteDeadline`, a code view's caret) was likewise due at once.

## Fix
`TimelineStore.reanchorIfDrifted(at:)`, called by the display-link tick before its frame: more than 0.5 s between the wall clock and `timestamp + offset` takes the offset again. A set offset (tests, the simulated clock) is pinned. With a timeline or deadline live, cursors ahead of the new time are dropped, the pending wake is cancelled and one frame is asked for. `wallClock` is a `package` closure on the store, for tests. Limits: `KF-AT` item 6.

The brief's plan checked inside `date(at:)`. It is on the tick instead: a frame drawn for an input event carries the last tick's timestamp, however old, and a deadline is ahead of its frame; either would have moved the offset.

## Other users of the offset
`Window`'s surface-redraw clock reads `date(at:)` only on a simulated clock (pinned). `noteDeadline` converts through the offset, which the tick has checked. `testingTimelineClockOffset`, `useSimulatedClock` pin it; `testingAnchorTimelineOnWallClock` clears it. `SurfaceRedrawState`'s own deadlines are wall-clock dates (carried, item 6).

## Cost
No element request and no allocation added. The check is one `Date()` a tick, only once an offset exists; a window with no timeline or deadline never takes one and never reads the clock. Same-window controls (minimum of 24 drawn ticks, debug): no timeline 2 requests / 132 allocations, unchanged with the clock moved an hour; a periodic timeline 2 / 138 with the check running and with the offset pinned (the control).

## Tests
`TimelineClockDriftTests`, 9, against a fake wall clock and a recording scheduler (no sleeps, no real clock). Mutations, each reddening:

| Mutation | Red tests |
|---|---|
| no re-anchor | forward jump, set back, stepped animation, pending wake, deadline, periodic cost (wall reads) |
| threshold infinite | forward jump, set back, stepped animation, pending wake, deadline |
| threshold 0 | forward jump, set back, pending wake, jitter |
| pinned guard removed | never re-anchored, periodic cost (wall reads) |
| cursors kept | set back, stepped animation |
| pending wake kept | pending wake |
| no frame asked for | set back, pending wake |
| offset taken when there was none | no-timeline cost (wall reads) |
| an array allocated in the check | periodic cost (139 against 138) |

## Full run
8282 tests (8273 and these 9), `--build-system native`, `--no-parallel`, `SWIFT_DETERMINISTIC_HASHING=1`, screen locked. A single process hung at `windowDrawsOnlyWhenDirty` after about 5440 tests: 65 threads were blocked in AppKit's `-[NSAnimation _runBlocking]`, so `BackgroundPipelines.join()`'s block never got a thread (no code of this branch is on those stacks; not tried on master). Run as seven processes by name, all passed except 12 SF-symbol size and raster issues (this machine's known ones) and `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` (4096 write allocations against its 4092 pin, the same 4096 with master's `TimelineStore.swift` and `Window.swift`).
