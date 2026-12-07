# 483 — A tap on a row's label no longer hides the row's menu; `.equatable()` takes gestures (`DD-AL`)

Branch `fix/row-tap-menu-equatable-gesture`, from master `ff82735c` (after record 480). Alloy adopted `DD-AK` and found two gaps.

## Probe
`docs/probes/swiftui-tap-contextmenu.swift` (SDK, two identical runs, `NSHostingView.menu(for:)` of a right mouse down):
`.onTapGesture`, `.simultaneousGesture(TapGesture())` and `.highPriorityGesture(TapGesture())` on a view inside a container
`.contextMenu` leave the container's menu reachable; a view's own `.contextMenu` beside `.onTapGesture` still wins. A List row
could not be driven headlessly (record 480).

## Change
- `Handlers.passesContextualPress` and `GestureNode.takesSecondaryButton`; `Window.contextualTarget` skips a hitbox that has
  only primary-button gestures (no `onClick`, text input, value track or non-primary drag). An exclusive `onTapGesture` passes
  too. Tooltips share the query.
- `EquatableComponent`: `onTapGesture` (two spellings), `gesture`, `simultaneousGesture`, `highPriorityGesture`, each a
  `GestureModifier<LegacyContent<Self>>` (GestureModifiers.swift). Public, documented; the inventory checks print nothing.
- Alloy's `HStack` wrapper symptoms (a) and (b) did not reproduce: wrapped, direct and bare run the same labels on a selection
  change (A and Z only) and all read `.increased` for the selected row. No fix needed; ruling item 3.

## Tests (`RowTapMenuTests`, 7)
Menu: `aSecondaryPressOnALabelWithASimultaneousTapOpensTheRowsMenu` (direct and wrapped, row as the selection, no tap fired),
`aPlainRowAndEmptySpaceKeepTheirMenus`, `onlyAGestureForTheSecondaryButtonOrAClickCoversAMenu` (unit, three arms). Gesture:
`aSimultaneousTapOnAnEquatableLabelFiresAndTheRowSelects`, `aSelectionChangeRunsOnlyTheOldAndTheNewLabelWithTheTapAttached`
(component evaluations: bare, direct and wrapped all `{A: 1, Z: 1}`), `theSelectedRowsEquatableLabelReadsIncreasedWithTheTapAttached`,
and `aLabelListWithNoGestureCostsWhatItDid`: idle 12 element requests and 0 allocations, a row click 12 and 3672, a secondary
press 12 and 3611 under `SWIFT_DETERMINISTIC_HASHING=1`, master's exactly (measured with the `contextualTarget` change reverted,
the test alone; the allocation pins are `<=` and meaningful when the test runs alone).

Mutations (each reverted): `contextualTarget` back to `$0.opaque || isRegion($0)` reddens the first test, RTM-2's first arm and the
unit test's tap arm; `takesSecondaryButton` false reddens the unit test's drag arm; the predicate ignoring `onClick` reddens
its click arm; the extension's `simultaneousGesture` at `.normal` priority reddens the three selection tests; `EquatableComponent`
evaluating `content` every frame reddens the count test; the selected unit built without `withIncreasedProminence` reddens the
prominence test and the count test; an array built in the predicate (`(0..<8).map`) reddens the cost test.
