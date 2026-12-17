# 495 — a palette's new background clears the surface (`fix/terminal-palette-clear`)

Date 2026-12-07, master `f50e85f5`. Ruling `TRM-BU`, class M, no divergence, no probe (no SwiftUI counterpart).

## Bug
Alloy: switching a terminal from Dracula to Alloy Light left a dark strip right of the last column and below the last row. `TerminalViewModel.draw` cleared the surface to the scheme background only when `isNewTarget`; a palette change set `needsFull`, which repaints rows and leaves the margin no row covers. Alloy worked around it by putting the background into the view's `.id`.

## Fix
`draw` clears when `isNewTarget || drawnColors.scheme.background != scheme.background` (`drawnColors` is nil on the first draw, which `isNewTarget` already clears). The clear is the same call as before and sits before the row repaint; the surface keeps its contents between draws and the clear is a load-clear pass, so the rows painted after it cover the rest. `Statistics.clears` counts clears (tests).

Chosen: a background change only. Foreground, cursor, selection and ANSI changes are covered by the full repaint of every row, so clearing for them would be a wasted pass.

## Tests (`TerminalPaletteClearTests`)
- `aChangedBackgroundClearsAndRedrawsEveryRow`: one clear and one full redraw for a new background, one more going back.
- `aPaletteChangeThatKeepsTheBackgroundRedrawsWithoutClearing`: a new foreground redraws every row, no clear.
- `steadyAndOutputFramesClearNothing`: the first draw clears once, steady redraws and an output frame none.

## Mutations (each reverted after)
1. Clear only on `isNewTarget` (master): reddens `aChangedBackgroundClearsAndRedrawsEveryRow`.
2. Clear on any palette change: reddens `aPaletteChangeThatKeepsTheBackgroundRedrawsWithoutClearing`.
3. Clear on every draw: reddens `aPaletteChangeThatKeepsTheBackgroundRedrawsWithoutClearing` and `steadyAndOutputFramesClearNothing`.

## Cost
`TerminalFallbackCostTests` unchanged: idle redraw 0 element requests and 545 allocations, the frame after output 0 and 97 (master's). The added work is one colour compare on a frame that already compares the palette.

## Run
Root 7988 tests in 87 suites, full run (`--build-system native`, `--no-parallel`): green but the known symbol-metric tests of this machine (`SymbolImageTests` x4 functions, `RetainedSymbolImageTests.anImageScaleChangeAboveAnEquatablePanelRemeasuresIt`, `PortableIconTests.theSeamForcesTheBundledRouteOnMacOSAndNothingElsewhere`) and `theStackMeterMeasuresOnlyInsideAMeasurement`, which failed once in the full process and passed alone. Lint, inventory and undocumented checks print nothing.
