# 489 — the frame's work counters on its sample and trace line, and a frame index on the retained trace (`FP-W`)

Branch `feat/frame-timing-work`, from master `9d5b51e4`. Bismuth saw a single 27 ms build-phase frame in a shipped release app and could not attribute it: `FrameWork` was readable only through `MetalUITesting`, and the `METALUI_TRACE_RETAINED=1` lines had no frame number to join to a latency line. Class M, no divergence (250 live, next label 260).

## Design
- `FrameTimingSample.work: FrameTimingWork` (public, `Sources/MetalUI/FrameTimingWork.swift`): 66 integer counters under `FrameWork`'s names and meanings, summed over the frame's builds, filled in `Window.buildAndAdoptFrame` only while a `FrameTiming` is installed. `Window.buildWork(of:)` makes the `BuildWork` for both the harness observer and the timing, so they read the same package counters.
- `FrameWork` is not moved into `MetalUI`: a public type's module-qualified name would change, and it holds two dictionaries and the renderer's scene counts that a flat, allocation-free sample must not. Its stride and `theRedoneWorkFieldsAddNothingToAnIdleFrame` are untouched. The sample grows 528 bytes (about 0.3 MB for the default 512-slot ring, only when a timing exists).
- The latency line appends the nonzero counters as ` name=value` after `why=` and `dirty=`; every earlier field keeps its place; the header has no version field and is unchanged.
- Every retained-trace line starts `frame=<index> ` (`FrameTimingSample.frameIndex`, set by `FrameTiming.beginFrame` into the package static `RetainedTrace.frameIndex`; `frame=- ` with no timing). Fourteen test matches of `hasPrefix("retained ...")` became `contains(" retained ...")`.

## Tests (`FrameTimingWorkTests`, 6)
Counters equal the harness `FrameWork` frame for frame (all 66 fields); a line carries the counters after the old fields and leaves zeros out; the retained trace carries the latency trace's frame index and `-` with no timing; a window with no timing records nothing and `FrameTimingWork` is 528 bytes; every counter takes its own `BuildWork` field (distinct values); cost.

## Mutations
`noteBuild` not called (the equality test and the line test, and the index test); frame index not set in `beginFrame` (the index test); prefix dropped (the index test); `layoutCacheHits` read from `measureCalls` (survived the fixture, which leaves both at 0, and reddened `everyCounterTakesItsOwnBuildWorkField`); zeros written (the line test); `buildWork` called twice (the equality test); the static not cleared with no timing (the index test and the no-timing test).

## Cost
The double-miss fixture's steady frame, master `9d5b51e4` and this branch alike: 1 element request and 4496 allocations (the same under `SWIFT_DETERMINISTIC_HASHING=1`); with a timing installed no more allocations than without (`BuildWork` is a copy of counters, `add` writes integers in place). A window with no timing pays one static read per frame and one optional check per build.
