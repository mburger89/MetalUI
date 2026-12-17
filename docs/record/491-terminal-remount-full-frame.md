# 491 — a remounted terminal paints its rows (`fix/terminal-remount-full-frame`)

Date 2026-12-07, master `9d5b51e4`. Ruling `TRM-BT`, class M, no divergence, no probe (no SwiftUI counterpart).

## Bug
Alloy: hiding and re-showing the terminal pane left it blank until PTY output arrived. `TerminalViewModel.bind()` resets `snapshot` and `rows` and asked the source for one wake with `perform { _ in }`. The previous view had already consumed `needsFullFrame` and the dirty rows (`publishSnapshot`), so the publish held `damagedRows == []` and `isFullFrame == false`; `draw()` saw `lastSize == nil`, set every row nil and filled none.

## Fix
`TerminalSnapshotSource.requestFullFrame()` (`package`): `perform { $0.needsFullFrame = true }`. `bind()` calls it instead of the empty `perform`. A fresh source is full already, so its first bind is unchanged. Cost: one queued closure per mount.

## Tests and mutations
- `SnapshotSourceTests.aFullFrameRequestAfterATakeRepublishesEveryRow` and `aFullFrameRequestOnAFreshSourceIsTheFirstFrame`.
- `TerminalViewTests.aRemountedTerminalPaintsItsRowsWithNoNewOutput` (a real `TerminalView` in a `TestWindow`, hidden and shown).
- `TerminalFallbackCostTests` unchanged (idle 0 requests and 545 allocations, output 0 and 97).

## Mutations (each reverted after)
1. `bind()` back to `source.perform { _ in }`: reddens `aRemountedTerminalPaintsItsRowsWithNoNewOutput` (its first version asserted `lastRows`, which lists blank rows too, and stayed green; it now reads `model.rows`).
2. `requestFullFrame()` a plain `perform { _ in }`: reddens `aFullFrameRequestAfterATakeRepublishesEveryRow`. `aFullFrameRequestOnAFreshSourceIsTheFirstFrame` stays green by design: it pins that a fresh source's first bind is unchanged (the emulator starts full).

## Cost
`TerminalFallbackCostTests` unchanged: idle redraw 0 element requests and 545 allocations, the frame after output 0 and 97 (master's). The mount adds one queued closure.

## Run
Root 7967 tests in 87 suites, full run (`--build-system native`, `--no-parallel`): green but 12 issues in the known SF-symbol size tests (`SymbolImageTests`, `RetainedSymbolImageTests.anImageScaleChangeAboveAnEquatablePanelRemeasuresIt`, `PortableIconTests.theSeamForcesTheBundledRouteOnMacOSAndNothingElsewhere`), which read this machine's symbol metrics and touch nothing here. Lint, inventory and undocumented checks print nothing.
