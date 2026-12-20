# 480 — A simultaneous tap on a List row's child fires on every click and the row still selects (`DD-AK`)

Branch `feat/list-row-click-toggle`, merged up onto master. Alloy's file tree is a content `List` with `DisclosureGroup` rows and
`.contextMenu(forSelectionType:menu:primaryAction:)`. It wants a click on a folder's label to select it and toggle it, and a
second click on the selected folder to toggle again. Any gesture on the label took the click from the row (`IX-D` item 2).

## What SwiftUI does: not measured
**The SwiftUI side of this record is Alloy's report plus the commonly reported macOS behaviour (`simultaneousGesture` keeps a
row's selection; a single-count `onTapGesture` takes the click), not a measurement.** The probe could not be run: synthetic
NSEvents (window `sendEvent`, posted, hit-view, outline `mouseDown`, `CGEvent.postToPid`, an HID post) never reach a tap
gesture on a List cell's label, though a plain `NSHostingView` outside a List does fire it, and a first-mouse swizzle was
needed even to select. The headless probe was deleted (it records nothing). `docs/probes/swiftui-list-row-click-app.swift` is
the instrument for human check `LRC` (`docs/verification/human-checks.md`); its results are not recorded. The user's decision:
build to Alloy's report, no new API.

## Change
- `GestureArena.leavesRowSelectionToTheRow` (`Gesture.swift`): `holdsMultiClickTap`, or a live simultaneous tap with no live
  exclusive gesture. `Window.owedRowSelection` asks it, so the row's click runs at the release with the press's modifiers and
  click count (selection, ⌘/⇧, and `primaryAction` on the second click).
- `owedRowSelection` falls back to geometry (the selectable hitbox registered before the target, same layer, holding the
  point) for a content `List`, whose row content is not under the row's id. This also makes `DD-AJ`'s count-2 tap select in a
  content `List`, which it did not.
- A single-count `onTapGesture` is unchanged (takes the click). No public API, no divergence.

## Tests
`ListRowSimultaneousTapTests` (MetalUITestingTests, content `List`, Alloy's shape): `aSimultaneousTapSelectsAndFiresOnEveryClick`,
`aDoubleClickWithASimultaneousTapStillRunsThePrimaryAction`, `commandAndShiftClicksStillExtendTheSelectionUnderASimultaneousTap`,
`aSingleCountOnTapGestureStillTakesTheClickAndACountTwoOneDoesNot` (with the G39 count-2 arm), `aRowWithNoGestureSelectsAndTogglesNothing`
(control), `theChevronAloneStillTogglesWithoutSelectingOrTapping` (control, stays green under every mutation below),
`aListWithNoGestureCostsWhatItDid`; `ListSelectionTests.aSimultaneousTapOnARowChildFiresOnEveryClickAndTheRowSelects` (data form).

Cost (gesture-free content `List`, master measured with this branch's `Sources` reverted): idle frame 12 element requests,
0 allocations; a row click 12 requests and 3083 allocations with `SWIFT_DETERMINISTIC_HASHING=1` (3025 to 3171 without); equal
on both. The allocation pins apply only under deterministic hashing.

Mutations (each reverted): `leavesRowSelectionToTheRow` returns false for the simultaneous case reddens the four
simultaneous tests and the data-form test; any live tap leaves selection to the row reddens
`aSingleCountOnTapGestureStillTakesTheClickAndACountTwoOneDoesNot`; the geometry fallback removed reddens the content-form tests
and the count-2 arm; an array built in `owedRowSelection` before its guard (3091 allocations against 3083) reddens
`aListWithNoGestureCostsWhatItDid`.
