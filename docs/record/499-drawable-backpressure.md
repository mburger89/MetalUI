# 499 — the main thread no longer blocks in `nextDrawable()` under GPU load (`perf/drawable-backpressure`)

Date 2026-12-08, master `973ecce1`. Ruling `FP-X`, class M, no divergence, no SwiftUI probe (frame pacing has no SwiftUI counterpart; the matched behaviour is that AppKit and SwiftUI apps stay responsive under GPU load).

## Bug
Bismuth, with ComfyUI holding the GPU at 97 to 100 %: every over-budget frame was a stall inside `CAMetalLayer.nextDrawable()` (`MetalLayerSurface.nextFrame`, from `MetalWindowRenderer.beginFrame()`), 10 to 301 ms, at multiples of 16.7 ms plus about 4; build was 2 to 3 ms p50. No input, layout or timer runs while the main thread sits there.

## Fix
`MetalWindowRenderer` keeps the command buffers of the last three committed frames in a fixed array (`recordCommitted`, called by `finishFrame` after `commit()`; no allocation). `beginFrame()` answers `nil`, counting `drawableSkips`, without calling `nextFrame()` when the buffer committed `maxFramesInFlight` (default 2) frames ago has a status below `.completed` (a failed buffer does not gate). `Window` takes its ordinary no-drawable path: dirty (`dirty=platform`), link ticking, retry. `WindowRenderer.drawableSkips` (public, defaulted 0) and `FrameTimingSample.drawableSkips` (the skips since the previous recorded sample, carried over abandoned attempts like `FP-Q`'s dirty fields), a ` skips=<n>` trace field, `docs/frame-timing.md`. The headless renderer's `isBackpressured` stands in for a busy GPU. Late acquisition (`FP-L`, `FP-M`) was not resurrected. The overlay surface needs no gate of its own (the base frame's gate covers the one command buffer that presents both).

## Measurement (`docs/probes/gpu-load.swift`, `AppKitDrawableBackpressureTests`, `METALUI_BACKPRESSURE_PERF=1 METALUI_GPU_LOAD=<compiled gpu-load>`)
A real `AppKitPlatform` window **ordered on screen** (an unordered window never shows the stall: nothing holds its drawables), 60 ticks a second for 5 s per arm, a second process keeping two 50 ms compute buffers queued, debug build, one 1x display. Time is the main thread's time inside `drawFrameIfNeeded` (which is `beginFrame()` plus a 0.3 ms build):

| Arm (loaded) | ticks drawn / skipped | p95 ms | max ms |
|---|---|---|---|
| gate off (master) | 216 of 300 ticks in 5 s / 0 | 25.3 | **1,024.9** |
| limit 3, completed | 300 / 0 | 17.8 | 24.2 |
| **limit 2, completed (default)** | 286 / 14 | 0.2 | **7.6** |
| limit 2, scheduled | 132 / 122 | 9.2 | 1,021.0 |
| limit 1, completed | 199 / 101 | 0.3 | 0.4 |

(Another round of the same arms: gate off max 529 ms in the `scheduled` arm and no stall at all in the others; the stall is intermittent, which is why each arm runs 5 s, and a quiet round shows 0 skips with the gate on. Unloaded: 120 of 120 drawn, 0 skips, max 1.3 ms with the gate on or off.) `.scheduled` is no better than off (a scheduled frame still holds its drawable); limit 3 equals the layer's pool and still blocks; limit 1 never blocks but skips a third of the frames. Limit 2 on `.completed`: the 1 s stall becomes at most one frame's remainder, for 5 % of ticks.

## CI failure and the fix (surface-scoped gate)
The first version gated every `RenderSurface`. CI's virtual GPU is slow, so the buffer committed two frames earlier was not complete when tests drew back to back, and hundreds of tests (`twoWindowsOnOneRendererDoNotReuploadEachOthersImages`, `ButtonTests`, focus and animation suites) saw `beginFrame()` answer `nil`. Now `RenderSurface.limitsFramesInFlight` (defaulted `false`) decides: only `MetalLayerSurface` gates, and only for a platform made by `AppKitPlatform`'s public initializers (`gatesFrames`, what `App` uses; the internal test initializer's windows never gate, and `AppKitPlatform.openWindow` orders every window in, tests' too, so visibility cannot tell them apart). Offscreen, texture, fake and probe surfaces never gate; SDL does not use this renderer. The live-resize draw (`Window.drawNativeResizeFrame`) bypasses the gate (`NativeViewHosting.setBypassesBackpressure`); no other call site must draw now. `METALUI_FORCE_IN_FLIGHT=1` reproduces a slow GPU: the full suite run under it passes but for the machine's SF-symbol tests. New: `anOffscreenSurfaceNeverGatesAndTheResizeDrawBypassesIt` (mutations: surface check removed, bypass ignored) and a bypass arm in `theSyncedFlagFollowsTheFrameThatMovedAHostedView` (mutation: the call removed from `drawNativeResizeFrame`).

## Cost (master `973ecce1`, same window and frame measured on a detached worktree)
An unloaded steady redraw of an AppKit window: master 168 allocations and 1 element request; with the gate 168 and 1 (`theGateAddsNoRequestAndNoAllocationToADrawnFrame` pins `<= 168`, 1 request, and equality with a gate-off control window in the same process). An idle window draws nothing and no link wake is added. No pin or ceiling moved.

## Tests
`DrawableBackpressureRendererTests` 3 (real `Renderer`, a counting surface; in-flight stand-ins are buffers never committed), `DrawableBackpressureTests` 2 (headless window), `AppKitDrawableBackpressureTests` 1 cost test and 1 gated measurement.

## Mutations (each reverted)
1. Gate removed (`if false`): reddens `aFrameBehindABusyGPUIsSkippedWithoutAskingForADrawable`, `theLimitChoosesHowManyFramesMayBeInFlight`.
2. Skip not counted: `aFrameBehindABusyGPUIsSkippedWithoutAskingForADrawable`.
3. Status compared the wrong way: `aFrameBehindABusy...`, `theLimitChooses...`, `theGateAddsNoRequestAndNoAllocationToADrawnFrame`.
4. Ring index off by one: `aFrameBehindABusy...`, `theLimitChooses...`.
5. `finishFrame` not recording its buffer: `aFinishedFrameRecordsItsBufferAndOnceItIsDoneTheGateOpens`.
6. The skip path pausing the link: `aSkippedFrameStaysDirtyKeepsTheLinkTickingAndDrawsWhenTheGPUCatchesUp`.
7. Skip count not reset after a sample; 8. the abandoned attempt's count dropped; 9. total used instead of change; 10. trailer dropped: each reddens `skipsLandOnTheNextRecordedSampleOnce`.
11. An array made per frame inside the gate: `theGateAddsNoRequestAndNoAllocationToADrawnFrame`.
