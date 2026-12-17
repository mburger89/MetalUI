# Frame timing and signposts

Opt-in instrumentation for a benchmark harness or a profiling session: when did the input arrive, how long did layout, prepaint and paint take, when was the frame committed, and (on macOS) when did it reach the screen. MetalUI-only (SwiftUI has no equivalent); rulings `FP-A`..`FP-P` in [`superpowers/2026-11-07-frame-timing-decisions.md`](superpowers/2026-11-07-frame-timing-decisions.md). Off by default and free when off: one optional check per input event and per frame, no clock read, no allocation.

## Turn it on

```text
window.frameTiming = FrameTiming()                         // record, no signposts
window.frameTiming = FrameTiming(capacity: 2048, emitsSignposts: true)
METALUI_LATENCY_TRACE=1 swift run MyApp                    // per-stage input-to-screen lines on stderr (or =<path>), see FP-I; applies to any FrameTiming, also one you assign (FP-J)
frameTiming.enableTrace(destination: "/tmp/latency.txt")    // or turn the trace on from code (FP-J)
frameTiming.writeTraceSummary()                            // write the summary line now (FP-K); also every 100 presentation reports
METALUI_SIGNPOSTS=1 swift run MyApp                        // every window: record + signposts
window.frameTiming = nil                                   // stop
```

`Window` is the one `App.openWindow` returned (or `TestWindow.window` in a test). The ring keeps the last `capacity` frames (default 512).

## Read it

```text
let timing = FrameTiming()
window.frameTiming = timing
// ... drive the app ...
for s in timing.samples {                  // oldest first
    if let latency = s.inputToCommit { record(s.inputKind, latency, s.frameDuration) }
}
timing.onFrame = { sample in ... }         // after each frame, outside every phase
timing.onPresented = { sample in ... }     // when the platform reports presentation (macOS)
```

`samples` allocates its array; `last`, `framesRecorded` and `removeAll()` do not. A callback may write state: it schedules the next frame like input does, it is never "stale".

## What each time means

All values are `UInt64` nanoseconds on `FrameTiming.now()`: the system's monotonic uptime (`mach_absolute_time` on Apple platforms, `CLOCK_MONOTONIC` elsewhere). On Apple platforms that is also the clock of `NSEvent.timestamp`, `CACurrentMediaTime()` and `MTLDrawable.presentedTime`, so they compare directly.

| Field | Meaning |
| --- | --- |
| `frameIndex` | 0 for the first frame the timing recorded; consecutive. |
| `inputKind` | `.key`, `.text`, `.pointer`, `.wheel` or `.other` for the earliest input that dirtied the window since the previous frame; `nil` for a frame no input caused (animation, timer, a task's write). |
| `inputTimestamp` | When that event occurred: the platform's own timestamp if it is on our clock (AppKit), else `inputReceived`. |
| `inputReceived` | When `Window` received it. Always on our clock. |
| `inputCount` | How many dirtying inputs this frame covers. |
| `buildStart` | Start of the frame function, before the drawable is acquired. |
| `layoutEnd`, `prepaintEnd`, `paintEnd` | End of each phase. A frame that builds more than once keeps the last build's. |
| `commit` | `finishFrame` returned: Metal's command buffer is committed, SDL's frame submitted. Not the time pixels changed. |
| `drawableSkips` | Frame attempts skipped since the previous recorded sample because the GPU was too far behind (`FP-X`): Metal's `beginFrame()` declined to wait in `nextDrawable()`, the window stayed dirty and tried again on the next tick. 0 when none; a skipped attempt records no sample, so its count lands on the frame that finally drew. The trace line appends ` skips=<n>` when nonzero. SDL and headless: always 0. |
| `gpuNanos` | Metal: the frame's command buffer GPU time, `gpuEndTime - gpuStartTime` (`FP-P`); one command buffer per window frame, so nothing is summed. Read on the completion handler's thread and delivered to the main actor into the same ring slot, so it is `nil` until then; `nil` for a GPU failure. SDL and headless: always `nil` (no cheap SDL_GPU timing; a test scripts it). Measured only while a `FrameTiming` is on: no completion handler is added otherwise. |
| `presented` | Metal: the drawable's `presentedTime`, delivered later into the same ring slot, `nil` if the frame was dropped. SDL: always `nil` (SDL_GPU reports none). Headless: `nil` unless a test scripts it. |

Derived: `inputToCommit` (keystroke to submit), `inputToPresented` (keystroke to screen, where reported), `frameDuration` (`buildStart` to `commit`).

To split a latency between the app and MetalUI: `inputReceived - inputTimestamp` is the event queue; time the app's own handler with your own clock (the `Input→Frame` interval begins after the handler returns, so the handler is the gap before it); `buildStart...paintEnd` is MetalUI plus the app's `body`/`content` evaluation (they run inside layout), `commit - paintEnd` is encoding and submission.

## Signposts (macOS)

With `emitsSignposts: true` or `METALUI_SIGNPOSTS=1`, subsystem `com.metalui`, category `Frame`:

| Name | Kind | Spans |
| --- | --- | --- |
| `Input→Frame` | interval | an input event that dirtied the window is settled, to the commit of the frame that draws it (message: the kind) |
| `Frame` | interval | frame start to commit (message: the frame index) |
| `Layout`, `Prepaint`, `Paint` | event | the end of that phase, inside `Frame` |
| `Present` | event | the platform reported the frame on screen |

```sh
xctrace record --template 'Time Profiler' --instrument 'os_signpost' --launch -- ./MyApp
xctrace export --input trace.trace --xpath '/trace-toc/run/data/table[@schema="os-signpost"]' | grep com.metalui
log stream --predicate 'subsystem == "com.metalui"' --signpost   # live
```

In Instruments add the Points of Interest or os_signpost instrument and filter on `com.metalui`.

## Limits

- `inputTimestamp` is the event's creation on AppKit; SDL and simulated events carry timestamps on other clocks, so there it equals `inputReceived`.
- Only an event that left the window dirty is an input: a hover over nothing never becomes a later frame's cause.
- `commit` is submission. For display latency use `presented` (macOS) or an external camera/probe.
- `presented` arrives a frame or two after the frame and fills the sample in place; read it after the fact, or in `onPresented`. A ring that wrapped meanwhile drops it.
- A timing belongs to one window.
- Recording is a few clock reads per frame (about 40 ns each); signposts add the OS's own cost, so do not leave them on when measuring the last microsecond.

## The trace summary (`FP-K`)

While a trace is on, a line `metalui-latency-summary written=N presentedNoInput=N dropped=N settledClean=N` is written on `writeTraceSummary()` and after every 100 presentation reports, so a run explains itself. The field order is stable; new fields are appended. `written` data lines so far; `presentedNoInput` presented frames no input caused; `dropped` frames the platform reported with no presentation time (never shown, or on macOS every frame; their input lines are written and counted in `written` too); `settledClean` inputs whose handler left the window clean (dropped: they caused no frame). `written=0` with no summary line means no presentation report reached the timing.

## Immediate input (`FP-M`)

A key, text (IME composition included) or button event arriving at an idle window draws its frame at the end of its handler instead of at the next display-link tick. Measured on the Alloy editor (release, 60 Hz, screen-capture keystroke to visible): median 37.6-39.0 ms without it, 16.2-16.4 ms with it (p95 48-51 ms to 23.7-23.8 ms). It is the default on macOS (AppKit); on SDL it is off until measured there. `METALUI_IMMEDIATE_INPUT=1` forces it on, `METALUI_IMMEDIATE_INPUT=0` forces it off; the trace header ends `immediate=default|on|off`.

Quality rules: at most one immediate frame per refresh interval (an event inside the interval waits for the tick, which draws a burst as one frame); never inside a frame; never for a move, drag or scroll; not while an animation or a gesture or tooltip timer is pending; no double draw (the tick after an immediate frame finds the window clean and pauses the link); no new timers. Such a frame has no `tickStart` (`recv>tick` is `-`). The harness (`TestWindow`) stays tick-driven. The drawable-count, late-drawable and transaction experiments of `FP-L` gave no gain (within 1-2 ms of baseline) and were removed.

`est>screen` (a trace column) is MetalUI's own estimate, commit to the first vsync at or after it, from the display link's tick targets; it is `-` without a known refresh interval or with a phase over a second from the commit (`FP-O`: a later tick is stepped back to the first vsync after the commit), and is never mixed into `commit>screen`, which is the platform's `presentedTime`. On a window where the platform reports `presentedTime` 0 for every frame (seen on macOS in a real window, cause unconfirmed), each input frame still gets a line (`FP-M`): `commit>screen` and `total` are `-`, `est>screen` is filled, and the summary shows `dropped` equal to the frames drawn and `written` counting those lines too; use `est>screen` and an external probe.


## The `gpu` column (`FP-P`)

The trace line's last stage column, `gpu`, is the frame's GPU execution time in milliseconds (`FrameTimingSample.gpuNanos`), `-` where the renderer reports none (SDL, headless) or the GPU failed the frame. Line: `metalui-latency idx kind n | ms: ev>recv recv>tick tick>build drawable build encode commit>screen est>screen gpu | total frames`. It is not part of the latency chain: it overlaps `commit>screen` (the GPU runs between the commit and the presentation). A line is written when the frame is presented; if the GPU time comes later, the line waits for it and is written then, still in frame order; if a later frame is presented first, the older line is written with `gpu` `-` and counted in the summary's `gpuMissing=N` (appended after `settledClean`). Use it to compare scenes: the GPU time of a frame with a backdrop blur against the same frame without.


## Why a frame was late, and what asked for it (`FP-Q`)

Two trailing fields follow `total frames` on a trace line, after every column the line always had:

- `why=<reason>`: the input was not drawn immediately. One of `drawing`, `needsRedraw`, `animations`, `timer`, or `pacing(<ms>ms)` (the time since the last commit, under one refresh interval), the first that applied, in that order. Absent on an immediate frame.
- `dirty=<source>/<count>`: the first thing that marked the window dirty since the previous frame began, and how many times. Sources: `observation` (an `@Observable`/state change the last frame read), `input`, `animation` (`wantsAnotherFrame`), `timer` (a gesture or tooltip maturing), `presentation`, `platform` (no drawable, a failed encode), `state` (a `@State` write, `FP-R`), `atlas` (the glyph atlas asking for one more frame after a drop), `explicit` (a bare `setNeedsRedraw()`). An `explicit` dirtying names its call site, `dirty=explicit@Window.swift:143/1` (the first such call since the previous frame; `FP-R`): read it to find what keeps asking for frames. The site costs nothing with the trace off. A `state` dirtying names the written property the same way, `dirty=state@Editor.height/1` (`Editor#2` when the property's label is unknown; `TimelineSchedule` and `FocusReconcile` for MetalUI's own writers; `FP-S`): the type that declares the `@State` and the property, so an `onGeometryChange` action that writes a `@State` every frame names itself.

## What the frame did (`FP-W`)

`FrameTimingSample.work` is a `FrameTimingWork`: the frame's `FrameWork` counters (element requests, prepaints and paints, layout measure calls and cache hits and misses, the `retained*` hits, misses, redos and grafts, the `redone*` work of abandoned attempts, mask scopes, lazy, outline, code and table work, raster and blur pixels), summed over every build of the frame, so a slow frame can be read beside what it did without `MetalUITesting`. It is filled only while a `FrameTiming` is installed. The renderer's scene counts (rects, glyphs, images, atlas and texture uploads) stay in `FrameWork`.

The trace line appends the nonzero counters after `why=` and `dirty=`, ` name=value` in `FrameTimingWork`'s declaration order (`builds=1 elementRequests=59 elementPrepaints=59 ...`); a zero counter is left out, and new counters are appended. Parse a line by its first `|`-separated columns and read the rest as `key=value` words.

`METALUI_TRACE_RETAINED=1` lines start `frame=<index> `, the same number as the latency line's `idx` column (`FrameTimingSample.frameIndex`), so the two traces join on it; `frame=- ` means the window has no `FrameTiming` (set `METALUI_LATENCY_TRACE` or `METALUI_SIGNPOSTS=1`, or assign `Window.frameTiming`). A retained line printed between frames carries the last frame begun. The first fire from each writer site symbolicates the stack to name the writer (`cause:`), and later fires from the same stack read a bounded cache, so timings taken with the trace on include that first cost (`RK-AV`).

`METALUI_LATENCY_TRACE_ALL=1` also writes the frames no input caused, kind `tick` (a display-link tick drove it) or `frame`, so the follow-up frames after a key (`dirty=observation` is the usual one) are visible. Read a paced key as `why=pacing(...)` after a `tick` line a few ms earlier: the follow-up frame set the pacing clock. Everything is off with the trace.

## GPU backpressure (`FP-X`)

Under a busy GPU `CAMetalLayer.nextDrawable()` blocks the main thread (the `drawable` column, `drawableWait`, grew to hundreds of milliseconds) until a drawable frees. The Metal renderer no longer waits: when the frame committed two frames ago has not completed it skips the attempt, the window stays dirty and the next display-link tick builds the latest state. `drawableSkips` counts them. A run with `skips=` on a line and a small `drawable` column is the gate working; a large `drawable` column with no skips means the stall is not GPU backpressure (the gate is off, `maxFramesInFlight == 0`, or the surface is not Metal).

