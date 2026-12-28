# 539 — A trough colour the app sets, and a white slider knob in dark

2026-12-28, branch `feat/control-chrome-colours`, from master `989d2ee2`. Rulings `SD-G` (segmented-dark decisions) and `DD-AM` (data-and-scrolling decisions, which hold `Slider`'s `DD-W`).

## The report

Bismuth: (11) in light a segmented control's trough is nearly the card's colour, so the unselected choices read as loose text; (12) in dark slider knobs are dark with an edge, drawn white.

## Probe

`docs/probes/swiftui-control-chrome.swift` (driver `swiftui-control-chrome.sh`), two identical runs, macOS 27.3, light and dark, over five backgrounds. The app was refused activation, so every capture is a **not-key** window (record 533 showed the trough is the same key and not key; the knob in a key window is unmeasured, human check `CCH1`).

- Trough: translucent, about black 0.075 in light and white 0.075 in dark. MetalUI's opaque `surfaceSecondary` matches it closely on the theme's own surfaces (`#E4E7EC` against `#ECECEC` on white; `#27304A` against `#282D3E` on `#161C2E`), so the default did not change; being opaque, it vanishes on a card of the token's own colour.
- Knob: `#FFFFFF` in both schemes, no edge, 20 by 16. **MetalUI's dark knob was `surface` (`#161C2E`) with an edge: a default mismatch**, fixed rather than made settable.

## What changed

- `SD-G` (class M): `.segmentedControlTrough(_:)`, a custom environment key; unset is `surfaceSecondary` as before; the toolbar's native control ignores it.
- `DD-AM` (class A): in a dark scheme the knob is white with no edge; light is unchanged (`surface` with a `separator` edge, standing for SwiftUI's shadow). No edge in dark: white on the dark track (`#3A4260`) is about 9.8 to 1.

## Cost

A segmented picker and a slider with no colour set: 9 element requests and 1679 allocations an idle frame, the same over master's sources (measured before the change) and after. With the trough set: 9 requests and 1686 allocations (the one environment write).

## Tests

`ControlChromeColourTests` (6): the set trough (fill, place, radius, selected segment unchanged), the default and the nearest writer, the light knob, the dark knob, and the two cost tests. Red before the change: both trough colour tests and the dark knob.

**Pixel and golden tests that moved: none** (filtered run: the new tests and the slider, segment, picker, control-look, shape-style and controls-demo tests, 198 green; CI's is the full run).

## Mutations

Each applied, run over the six tests and restored from a copy:

- the trough read ignored (`.surfaceSecondary` again) → `aSetTroughColourFillsTheTrough`, `theTroughDefaultsToSurfaceSecondaryAndTheNearestWriterWins`;
- the dark branch always taken (`dark: true`) → `theLightSliderKnobKeepsItsSurfaceAndEdge`;
- the edge kept in dark (`borderWidths` 1 always) → `theDarkSliderKnobIsWhiteWithNoEdge`.

## Carried, not fixed

- SwiftUI's slider track is 6 points tall (MetalUI's 4); its unfilled part is `#E6E6E6` on white and `#393837` on the dark window (MetalUI: the theme's `separator`, `#C8CDD6` in light).
- SwiftUI's light knob has a soft shadow and no edge.
