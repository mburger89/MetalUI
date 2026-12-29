# 541 — A text field's caret and selection are drawn as SwiftUI draws them

2026-12-28, branch `fix/textfield-tint-caret`, from master `989d2ee2`. Ruling `TI-K` (the text-input spec), class A, no
divergence label.

## The gap

Bismuth: `.tint(_:)` on a `TextField` should colour its caret and selection. The selection already followed the tint;
the caret was the text colour.

## Probe

`docs/probes/swiftui-textfield-tint.swift` (driver `.sh`), its header block records the output. `TI-K` states what it
found. The key-window arms are one run with the screen unlocked; the reruns (two, identical) happened with the screen
locked, so no window was key in them. They record the non-key drawing (the `TextEditor` has no insertion indicator
there) and agree with the first run on every colour AppKit reports.

## The change

- `PaintPass.textSelectionColor()` and `showsTextCaret` (`SelectableText.swift`), used by `TextField.paintText`,
  `MultilineText.paintLines` (the vertical field and `TextEditor`) and a selectable `Text`.
- The caret is `resolve(.accentColor)`.

## What moves

Pixels, for an app that wrote nothing: an untinted caret goes from the text colour to the theme's accent; a dark
selection is lighter; a window that is not key draws no caret and a `.separator` selection. No layout, element request,
allocation, field or byte moves.

## Cost

`TextCaretTintCostTests`: a focused frame with three fields, with a caret and with a selection, asks 6 element requests
and allocated 1073, tinted and plain, the same over master's `TextField.swift`, `MultilineText.swift` and
`SelectableText.swift` (measured on this Mac under `SWIFT_DETERMINISTIC_HASHING=1`). The caret does not blink, so a
window that is not key has no wake to stop: a focused field drew no frame over 120 ticks, key and not, before and after.

## Tests

`TextCaretTintTests` (4) and `TextCaretTintCostTests` (1). Red before the change: the caret test (24 issues), the dark
selection arms (12), the non-key test; the frame-count and cost tests passed on master, as intended.

No existing test moved. Every `Tests` file naming `TextField`, `TextEditor`, `SecureField` or `textSelectionEnabled`
(compile guards aside) and `DemoFrameDeterminismTests` ran by name, 787 and 690 tests under
`SWIFT_DETERMINISTIC_HASHING=1`, the second half over the merge with record 536: no pixel or golden expectation
changed (none of them read the caret's colour, a dark selection or a non-key field's marks). The only two failures are
exact allocation pins that read low on this Mac and are untouched: `theRedoneWorkFieldsAddNothingToAnIdleFrame` (215
against 222; its byte expectation holds) and `anIdleFrameAndAWheelStepCostWhatTheyCostOnMaster` (6565 against 6625,
on record 520's list).

Mutations over the merged tree, two to a build where they redden different tests or cases, against the caret,
selection and non-key tests:

| Mutation | Reddened |
|---|---|
| `TextField`'s caret in the text colour | the caret test, 12 issues (rounded and plain) |
| dark selection takes the light branch | the selection test, 12 issues (the dark arms) |
| the vertical field's and `TextEditor`'s caret in the text colour | the caret test, 12 issues |
| no `.separator` selection when not key | the non-key test, 16 issues |
| `showsTextCaret` always true | the non-key test, 8 issues (a caret is drawn) |
| the selection ignores the tint | the selection test, 16 issues (every tinted arm) |

## Carried

The focus ring follows the tint (SwiftUI's stays the system blue). AppKit's caret is about 2 points wide, MetalUI's 1.
