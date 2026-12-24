# 526 — an animation started by input in an idle window runs its full duration (`fix/input-animation-start`)

Date 2026-12-24, master `60d17e265`. Ruling `AN-AL` (amends `KF-AU` items 4 and 5), class A, no divergence. Found while fixing record 525. No probe: an idle display link cannot be probed headlessly.

## The bug
A key or click at an idle window draws its frame at once (`FP-M`), and that frame carried the last tick's timestamp, as old as the link had been paused. An animation started there was timestamped in the past and finished at the next tick: a bar read 10 then 100. Clicks, `.animation(_:value:)`, `.transition` on an `if` and springs did the same.

## Fix
`Window.frameTimestamp()`: a tick's frame takes `lastTick`; a frame built outside a tick takes a noted tick's timestamp plus the pacing clock's run since. The pair is noted on a tick's committed frame (the pacing read already made) and on a tick that pauses the link (one monotonic read). `Window.lastTick`, tick frames, deadline semantics and `TimelineStore` are unchanged.

## Readers of `Frame.timestamp` on a non-tick frame
All read the one value, so all now read now. None needed the old one.

| Reader | Before, on an input's frame |
|---|---|
| `animated` (legacy fields), `animatedColor`, `animatedNumbers`, `animatedVector` | started in the past |
| `TransitionStore` insertion, removal, default fade, ghost paint | the same |
| `MatchedGeometryStore` flights, `SpliceStore` | the same |
| `PhaseAnimator`, `KeyframeAnimator` | the same |
| scroll glide start and `ScrollChrome.layoutOffset` (`ScrollView`, `ProposalScrollView`) | an animated `scrollTo` jumped |
| `ScrollChrome` indicator age | negative, against the event's timestamp |
| code view blink epoch, drag autoscroll, hover delay and grace, `noteDeadline` | caret phase arbitrary; deadlines already past (`KF-AU` item 5) |
| `ProgressView` spinner phase | an old step for one frame |
| `TimelineView` (`frameDate(at:)`) | already dated by the wall clock (`KF-AU`), unchanged |
| `PaintPass.timestamp` (public), custom elements | old |

Not `Frame.timestamp`, unchanged: `surfaceRedraw`'s `at: lastTick`, gesture and thumb stamps (`event.timestamp ?? lastTick`), synthesized events.

## Cost
No element request, no allocation, no wall-clock read, nothing for an idle window. One monotonic read when a tick pauses the link and one on an input's frame, only while the window draws on input. Measured (debug, cheapest of 24), against the same window with the pair never noted:

| frame | requests | allocations | pacing reads (control) |
|---|---|---|---|
| idle tick | 0 | 0 | 1 (0), the fake link never pauses; a real one stops after it |
| ticked | 2 | 140 | 1 (1) |
| input, no animation | 2 | 205 | 3 (2) |
| input, starting an animation | 2 | 159 | 3 (2) |

## Tests
`InputAnimationStartTests`, 10 functions (12 cases), fake link, wall and pacing clocks. On master's source (with only the test switch added; 10 was written after the mutation run found the pausing tick's note unpinned by behaviour): 1–7 and 9 red; 8 (a window without immediate input reads nothing) holds there too. `TimelineInputFrameDateTests` 4 (`aPinnedOffsetDatesAnInputFrameFromItsTimestamp`) now expects the estimated timestamp.

| Mutation | Red tests |
|---|---|
| every frame takes `lastTick` | 1–7, 9, `KF-AU` 4 |
| a tick's commit notes nothing | 5 (the link that stopped) |
| every commit notes, an input's too | 2, 6, 7 |
| the pausing tick notes nothing | 10 (fresh window), 9, `KF-AU` 4 |
| the pausing tick notes without immediate input | 8 |
| the pacing clock read on a tick frame | 8, 9 |
| an allocation in the estimate | 9 |

## Full run
`--build-system native`, `--no-parallel`, `SWIFT_DETERMINISTIC_HASHING=1`, in two processes: `FrameLoopTests` alone (9 tests, green) and the rest (8299 tests in 94 suites), green except `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` (its write-allocation pin, this machine's known failure, the same on master).

## Carried
A window that does not draw on input (SDL, `METALUI_IMMEDIATE_INPUT=0`, the harness): an app's own `drawFrameIfNeeded()` or a resize draw still carries the last tick's timestamp (its input draws on a tick, which is current). An input before the first tick keeps timestamp 0.
