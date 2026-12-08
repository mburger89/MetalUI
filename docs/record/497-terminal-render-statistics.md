# 497 — a terminal's render statistics, public and read-only (`feat/terminal-render-statistics`)

Date 2026-12-08, master `de7ae2cd`. Ruling `TRM-BV`, class M, no divergence, no probe (a MetalUI-only testing readback; SwiftUI has no terminal).

## Request
Alloy (a code editor on MetalUI) wants to assert from its own package that a theme change clears a `TerminalView`'s surface (`TRM-BU`, record 495). The counters were internal on `TerminalViewModel.Statistics`.

## Design
`TerminalRenderStatistics` (seven counters) and `TerminalView.renderStatistics(of: AccessibilityNodeID)`, found by the node a test reads with `TestWindow.element(label:).id` (needs `accessibilityClientActive: true`). Usage:

```swift
let node = try window.element(label: "Terminal").id
let before = try #require(TerminalView.renderStatistics(of: node)).clears
// switch the palette, draw
#expect(try #require(TerminalView.renderStatistics(of: node)).clears == before + 1)
```

Cost: `TerminalViewModel.surfaceID` (a model field, set at prepaint) and a weak registry (`TerminalRenderStatisticsRegistry`) entered once at a model's first draw. Nothing on `TerminalView`, no per-frame work: `TerminalFallbackCostTests` unchanged (idle 0 requests and 545 allocations, after output 0 and 97) and `aTerminalNobodyReadsCostsMastersSteadyAndOutputFrames` pins the same.

Found while testing: node ids repeat across windows that mount the same tree (a first version returned an earlier window's model), so the newest entry answers. Follow-up: `draw` returned at `guard let cache, let colors` after `isNewTarget` was passed, which would lose `TRM-BU`'s new-target clear. Measured: that guard is never hit in the headless harness (cache and colours exist at the first draw; the first target is spent by `TestWindow.init`'s frame, drawn with `runsSurfaceDraws` off, so the first real draw is not new), and a real AppKit or SDL window builds (making the cache in `prepare`) before it paints and draws, so it is a safety net there only. `pendingClear` is set by `isNewTarget` before the guard and consumed by the first clear, a `Bool`, no allocation. `aNewTargetsClearIsOwedUntilTheFirstDrawThatCanMakeIt` (a model with no cache, then one that can draw: `clears == 1`, once) goes red with the fix reverted to `isNewTarget` at the clear. Tests still compare differences.

## Tests
`TerminalRenderStatisticsTests` 5 (public imports only: the Alloy scenario, two terminals read separately, output counters, an unknown node, a later window) and `TerminalRenderStatisticsCostTests` 3.

## Mutations
- clear read from `isNewTarget` again: `aNewTargetsClearIsOwedUntilTheFirstDrawThatCanMakeIt` red.
- lookup oldest first: `twoTerminalsInOneWindowAreReadSeparately`, `outputCountsSnapshotsAndRows`, `aLaterWindowsTerminalAnswersForARepeatedNode` red.
- register on every draw: `theRegistryTakesOneEntryPerMountAndNoneAFrame` and `aTerminalNobodyReadsCostsMastersSteadyAndOutputFrames` red.
- `clears` read from `fullRedraws`: `aThemeChangeClearsTheSurfaceAndASteadyFrameDoesNot` red.
- `snapshotsTaken` zero: `aThemeChange...` and `outputCountsSnapshotsAndRows` red.
- lookup ignoring the node: five tests incl. `anUnknownNodeAnswersNil` red.
