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
No element request, no allocation, no wall-clock read, nothing for an idle window. One monotonic read when a tick pauses the link and one on an input's frame, only while the window draws on input. Measured (debug, cheapest of 24), against the same window with the pair never noted: COSTS

## Tests
`InputAnimationStartTests`, 9 functions (11 cases), fake link, wall and pacing clocks. On master's source (with only the test switch added): 1–7 and 9 red; 8 (a window without immediate input reads nothing) holds there too. `TimelineInputFrameDateTests` 4 (`aPinnedOffsetDatesAnInputFrameFromItsTimestamp`) now expects the estimated timestamp.

MUTATIONS

## Full run
FULL

## Carried
A window that does not draw on input (SDL, `METALUI_IMMEDIATE_INPUT=0`, the harness): an app's own `drawFrameIfNeeded()` or a resize draw still carries the last tick's timestamp (its input draws on a tick, which is current). An input before the first tick keeps timestamp 0.
