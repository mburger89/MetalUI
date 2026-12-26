# 533 — A tinted segmented picker, and the checkmark's colour on a light accent

2026-12-25, branch `feat/control-accent-tint`, from master `ffde1707`. Rulings `SD-F` (segmented-dark decisions) and `BY-R` (styles decisions).

## The report

Bismuth: (a) a segmented `Picker`'s selected segment cannot take the accent colour; (b) the on checkbox draws its
checkmark white, 2.4:1 on a light accent such as `#BD93F9`.

## Probe

`docs/probes/swiftui-control-tint.swift` (driver `swiftui-control-tint.sh`), two identical runs, default rows and a sweep
of 26 tints, light and dark, key and not key. SwiftUI fills the selected segment with the tint (the system accent with
none; `.accentColor` does not reach it) and draws label and checkmark white up to a relative luminance of 0.469, black
from 0.515. So SwiftUI's own lilac mark is white: part (b) needed an app-side override as well as the rule.

## What changed

- `SD-F` (class A): a tinted picker in the key window fills the selected segment with the tint, no edge; the label takes
  the ink below unless a `foregroundStyle` is set on or above it. Untinted and not-key pickers are unchanged
  (divergence 273).
- `BY-R` (1, class A): the key-window checkmark is black above a luminance of 0.49 (`prefersDarkMark(on:)`, shared with
  the label). (2, class M): `.controlAccentForeground(_:)`, a custom environment key.

## Cost

- Untinted picker: 11 element requests, 1818 allocations an idle frame in `aTintedPickerCostsItsPinnedAllocations`,
  and the same test run over master's `Picker.swift` and `Toggle.swift` reads 11 and 1818: exactly master's (the checkbox
  and `SegmentHelp` pins hold over both).
- Tinted picker: the same 11 requests and 1807 allocations, 11 fewer than the untinted control (no hairline edge to
  draw, less the one environment push round the label). Pinned as at most the control's.
- Checkbox: record 466's pins hold (60 requests; at most 8337 / 8908 / 491).
- `prefersDarkMark` allocates nothing; the mark cache stays at most 16 textures.

## Tests

`ControlAccentTintTests` (11 functions): the probe's 26 tints as table cases, no allocation, the fill and label (both
layout directions), the override and its nearest-writer rule, a caller's label colour, untinted and not-key, selection
change and disabled, the checkmark's rule and override, the default accents, not-key and disabled marks, the cache
bound, and the cost.

## Mutations

Each applied, run and restored:

- the label ink pushed over an inherited foreground → `aLabelColourTheCallerSetStillWins`;
- the key-window condition dropped from the picker → `anUntintedOrNonKeyPickerKeepsTheNeutralPill`;
- the hairline edge kept on a tinted segment → `aTintedSelectedSegmentFillsWithTheTint`, `aTintedPickerCostsItsPinnedAllocations`;
- the checkmark ignoring `controlAccentForeground` → `theCheckmarkFollowsTheRuleAndTheAccentForeground`, `manyAccentForegroundsKeepTheMarkCacheBounded`;
- the threshold moved to 0.52 → `theMarkColourFollowsTheProbeOnEveryTint` (`#D0B0FF`, dark `.teal`);
- the tinted segment left on the neutral pill → `aTintedSelectedSegmentFillsWithTheTint`, `theSelectedLabelFollowsTheRuleAndTheAccentForeground`,
  `aLabelColourTheCallerSetStillWins`, `theTintFollowsTheSelectionAndADisabledPickerStaysTinted`, `anUntintedOrNonKeyPickerKeepsTheNeutralPill`;
- the checkmark always white → `theCheckmarkFollowsTheRuleAndTheAccentForeground`, `manyAccentForegroundsKeepTheMarkCacheBounded`.

## Found, not fixed

- A `.borderedProminent` button's label stays white on a light tint; SwiftUI's was not measured.
- SwiftUI's captured pixels are in the display's colour space, so its fill was not compared byte for byte.
- The disabled tinted picker was not probed; it keeps the tint inside the control's 0.5 scope.
