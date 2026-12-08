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

Found while testing: node ids repeat across windows that mount the same tree (a first version returned an earlier window's model), so the newest entry answers. A terminal's first draw before the glyph cache exists spends `isNewTarget` without a clear, so tests compare differences.

## Tests
`TerminalRenderStatisticsTests` 5 (public imports only: the Alloy scenario, two terminals read separately, output counters, an unknown node, a later window) and `TerminalRenderStatisticsCostTests` 2.

## Mutations
- lookup oldest first: `twoTerminalsInOneWindowAreReadSeparately`, `outputCountsSnapshotsAndRows`, `aLaterWindowsTerminalAnswersForARepeatedNode` red.
- register on every draw: `theRegistryTakesOneEntryPerMountAndNoneAFrame` and `aTerminalNobodyReadsCostsMastersSteadyAndOutputFrames` red.
- `clears` read from `fullRedraws`: `aThemeChangeClearsTheSurfaceAndASteadyFrameDoesNot` red.
- `snapshotsTaken` zero: `aThemeChange...` and `outputCountsSnapshotsAndRows` red.
- lookup ignoring the node: five tests incl. `anUnknownNodeAnswersNil` red.
