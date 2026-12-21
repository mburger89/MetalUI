# 522 — iOS stage 3: SwiftUI's iOS look, control by control (`UC-A`..`UC-L`, divergences 1175 to 1194)

**Renumbered four times, 508 to 519 to 520 to 521 to 522.** First when `ios/merge-master` merged master `7a56125e` on 2026-12-20 (master had published its own records 506 to 516), then master `1601c2154` (its record 517 is `517-sidebar-row-size.md`), then master `6d92a0ae6` (its record 518 is `518-terminal-musl.md`), then master `bd953c747` (its record 519 is `519-pty-deinit-close.md`); the later merge renumbers. Citations of "record 508" that mean this record now read 522; master's own record 508 keeps its number.

Branch `ios/controls-int` (every task lane merged, base `d4d9ee3f` on `mobile`). A MetalUI window whose platform reports touch traits gives its
controls SwiftUI's iPad look and measures: text styles and Dynamic Type, buttons, list rows, native `UIMenu` menus, text fields, the divider's hit
area, popovers, toggles, pickers, the slider, stepper and colour well. A desktop window runs the code it ran. Design
`docs/superpowers/specs/2026-12-17-ios-stage3-control-styles.md`, plan `docs/superpowers/plans/2026-12-17-ios-stage3-control-styles.md`, rulings
`docs/superpowers/2026-12-17-ios-control-styles-decisions.md` (`UC-A`..`UC-L`, next `UC-M`), probes `docs/probes/swiftui-ios-*.swift` and
`docs/probes/ios/`, run instructions `docs/ios.md`, human checks `docs/verification/human-checks.md` group `IOS3`.

**Closeout scope.** This record, the decisions, the divergences, the human checks, the demo page, the screenshot pass and the desktop test are Task 12
without the full run and the `CLAUDE.md` Counts line: stages 2, 3 and 4 share one Counts line and one full run, made when the three are integrated.

## What was built

| Task | Ruling | Commit | What |
|---|---|---|---|
| 1 | `UC-A` | (stage 3 base) | `PlatformInterfaceTraits` (idiom, compact width, text size) and `PlatformWindow.interfaceTraits`/`onInterfaceTraitsChange` (defaulted), `environment.usesTouchStyles`, `HeadlessPlatformWindow.Options.interfaceTraits`, `TestWindow.setInterfaceTraits(_:)`, `UIKitWindow` reporting size-class and content-size changes |
| 2 | `UC-C` | 7ae0f28b | text styles at the twelve Dynamic Type sizes from one flat table, default font `.body`, `.headline` semibold, `.system(size:)` and `.custom` fixed; retires 1162 |
| 3 | `UC-F` | 54711753, 2d9ab9c9 | `TouchButtonStyle`: automatic, bordered, prominent, plain, destructive, disabled, the control sizes, the tint; a survivor of the cost twin (rects 11) fixed |
| 4 | `UC-E` | 8582c631 | a content `List`: 52-point rows, a 20-point indent, a capsule selection inset 16, a trailing chevron cell; group state and ids kept |
| 5 | `UC-D` | c22794be | native `UIMenu`s: `PlatformMenu.anchorWidth`, `PlatformMenuItem.isDestructive`, one answer per menu, a retry for a menu that did not display |
| 6 | `UC-G` | be96ed8c | text fields: plain is bare, the bordered styles radius 5 with a half-point edge, no ring; secure and vertical fields |
| 7 | `UC-I` | 8dc321dd, 2c320561 | popovers: bubble, arrow on the anchor, 8 points from the window's edge (`IOS-P5`), the compact page sheet and its drag |
| 8 | `UC-J` | 93ee1ffd, f8b8c5c7, ed7f4209 | the switch (61 by 28, a knob that slides and settles), the button-style toggle (the bordered `Button`'s measure), a toggle in a menu is a native item |
| 9 | `UC-K` | 2d89b576, 44be08ca, ef69767b | segmented (31 tall, inset thumb) and menu pickers; `Button.prepaint` refreshes a touch body's handlers |
| 10 | `UC-H`, `UC-L` | 1a59d291, 84a37b4f | the divider's 20-point hit area, the 94 by 32 stepper, the 36-point hue-ring colour well |
| 11 | `UC-L` | 1f3a66ab, 44214590 | the 37 by 24 thumb slider that is grabbed and never jumped to |
| 12 | | this record | the demo page, the screenshots and what they found, the desktop test, the documents |

## The closeout: demo, screenshots and what they found

`METALUI_TOUCH_CONTROLS_DEMO=1` (`Sources/MetalUIDemoContent/TouchControlsDemo.swift`, wired into `MetalUIDemo` and `Examples/iOSDemo`) shows the
controls of `docs/probes/ios/swiftui-ios-control-gallery.swift`'s `controls` page in its order. `screenshot-probe.sh` photographed the gallery beside
it, light and dark, on iPad (A16) 258C480E (PNGs are not kept in the repository). **Found and fixed**, each with a test that failed first:

| Finding | Fix | Test (red before) |
|---|---|---|
| a button-style toggle's on fill drew nothing on a device (a radius-1000 `Decoration` the harness drew, the GPU path did not) | a `Capsule` background in `TouchButtonToggleBody` | `theButtonStyleFillsOnlyWhenOn` tightened to require radius equal to half the height |
| the menu `Picker`'s double chevron missing on iOS (`chevron.up.chevron.down` is not in the bundled table) | `TouchDoubleChevron`, two stroked chevrons in a 12 by 15 frame | `theChevronIsDrawnWhereSymbolsAreBundled` |
| a touch `Menu` (and any touch `Button` whose label is several elements) was as tall as the offer (250 to 576 points), pushing the rest of the page to the window's foot | the label is a centred row of its own in `TouchButtonStyle.makeBody` (a wrapper `Box` or `HStack` around it did not help: the label's own box is the one that stretched) | `aTouchMenuIsAsTallAsItsLabel` (menu 576, button 38) |

**Found and recorded as divergences** (the fix is bigger than a closeout or costs the desktop): 1175 the accent is the theme's, not systemBlue (the
page behind is the theme's surface); 1192 an SF symbol outside the bundled table draws nothing on iOS (`chevron.left`, `folder`); 1193 a `ColorPicker`
row is as wide as its contents, not the offer; 1194 a `Stepper` at the end of its range keeps both marks. **Carried, no label left** (the block of
twenty is used): the secure field's bullets draw small against SwiftUI's discs. Close in the screenshots, light and dark: toggles (on, off, disabled),
every button look and size, the segmented control, the slider, the stepper, the three field styles, the colour well's ring, the destructive reds.

## The desktop test

`touchStylesNeverReachADesktopWindow` (`Tests/MetalUITestingTests/TouchStylesNeverReachADesktopWindowTests.swift`): the page in a desktop window
(820 by 900, scale 1) draws the **53 rectangles** it drew at `d4d9ee3f`, measured on a detached worktree of that commit with the page copied in (the
page uses API the base has; the worktree and its `.build` are removed); the same page in a touch window draws others, so the comparison can fail.
The base and the branch gave the same 53 rects line for line.

## Costs (desktop twins: the base's numbers, measured at `d4d9ee3f` or the lane's base commit)

| Twin | Base | Pin |
|---|---|---|
| buttons `theDesktopButtonsCostWhatTheyDid` | 31 requests, 4194 allocations, 11 rects | at most 4194, rects 11 |
| list `theDesktopListCostsWhatItDid` | 28 idle / 29 scroll step, 17,588 / 35,631 | at most those |
| text `theDesktopTextCostsWhatItDid` | 6 requests, 967 | at most 967 |
| fields `theDesktopFieldsCostWhatTheyDid` | 5 requests, 4 rects, 1135 idle; focused 1186, 1174, 1185, 1185, 1190 (rects 6, 5, 6, 6, 6) | at most those |
| pickers `theDesktopPickersCostWhatTheyDid` | 41 requests, 6780, 11 rects | at most 6780 |
| popover `aDesktopPopoverCostsWhatItDid` | none 7 / 492, closed 7 / 498, open 12 / 851 | equal |
| slider `aDesktopSliderCostsWhatItDid` | 2 requests, 282 idle, 698 click, height 16, thumb 20 | at most those |
| toggles `theThreeLooksCostTheDesktopWhatItDid` | 10 requests, 1346 (measured here on the base) | 1344 (tighter than the base) |
| small controls `theSmallControlsCostTheDesktopWhatItDid` | 23 requests, 2435 (measured here on the base) | 2435; the touch page also 23 |

`Handlers` stays 480 bytes and `theRedoneWorkFieldsAddNothingToAnIdleFrame` holds at 19,378; no pin or ceiling was raised. The closeout's three fixes
are touch-only code paths and moved no desktop number.

## Mutations

Every stage 3 test names a mutation in its doc comment, and each was run alone and reddened the test (the lanes' evidence is in their commits). The
three closeout tests: the chevron test red with `TouchPicker.swift` reverted to `ed7f4209`; the toggle fill red with the radius-1000 decoration back;
`aTouchMenuIsAsTallAsItsLabel` red with `TouchButtonStyle.swift` reverted (menu 576); the desktop test red with `usesTouchStyles` true for every window
(`interfaceTraits.idiom == .touch || true`, 2 issues). `UIKitMenuTests` (in `Examples/iOSDemo`) carry their mutations as comments in the lane's report.

| File | Test | Mutation |
|---|---|---|
| Button | `anAutomaticButtonIsItsLabel` | resolve `.automatic` to `.bordered` on touch. |
| Button | `theBorderedSizesAreMeasured` | `TouchPalette.borderedMetrics` gives `.regular` a vertical 8. |
| Button | `theShapeIsACapsuleUnlessTold` | draw a rounded rectangle of radius 5. |
| Button | `aDestructiveButtonIsRedAndAPlainOneIsNot` | ignore the role. |
| Button | `theNearestForegroundStyleWins` | the style's colour is written over the label whatever the environment says. |
| Button | `aDisabledExplicitColourKeepsOrDims` | dim by 0.5. |
| Button | `aCallersFontKeepsThePadding` | set the small font whatever the environment. |
| Button | `aTintColoursTheFillAndTheLabel` | ignore the tint in `fill`. |
| Button | `aDisabledButtonKeepsItsFillAndDoesNotFade` | fade every custom body. |
| Button | `anExplicitStyleWins` | resolve every look to the touch automatic. |
| Button | `aCallersBackgroundSurvives` | drop the button's decoration in `layOutCustom`'s touch arm. |
| Button | `aTapPressesAndFires` | register no click in `composedHandlers` for the touch path. |
| Button | `aMenuLabelHasNoIndicator` | leave `menuIndicatorText` alone. |
| Button | `glassIsUnchanged` | send glass to the touch style. |
| List | `rowsAre52AndLabelsIndentBy20` | the desktop's 12-point indent in `ListRowMetrics.touch`. |
| List | `theSelectionIsACapsuleInset16` | the desktop's inset 10; `highlightIsCapsule` false (a fixed radius). A fixed radius 8 alone changes nothing, the capsule overwriting it. |
| List | `aTapOnTheChevronTogglesAndOnTheRowSelects` | the chevron cell takes no click (or the row takes every click). |
| List | `aTapOnAGroupRowWithNoSelectionToggles` | no whole-row click. |
| List | `aRowGrowsWithItsText` | a fixed 52 height. |
| List | `theChevronIsTrailingUnderRightToLeftToo` | place the cell before the label whatever the direction. |
| List | `aGroupKeepsItsStateAndItsIdsOnTouch` | add a stored property before `local` in the body. |
| List | `aRetainedRowIsRebuiltWhenTheTraitsChange` | read the idiom outside the layout (a stale engine value). |
| Menu | `aPullDownSendsItsButtonsWidth` | the anchor's `width` left `nil` in `openContextMenu(of:_:)`. |
| Menu | `aContextMenuHasNoAnchorWidth` | the width given to every menu. |
| Menu | `aDestructiveButtonIsMarked` | `isDestructive: false` in `Button._menuNodes`. |
| Menu | `aLongPressOpensOneNativeMenuAndTheLiftClicksNothing` | the lift in `.menu` sent as `mouseUp`. |
| Menu | `afterADismissalTheNextTapWorks` | the touch session left in `.menu` at the lift. |
| Menu | `aFingerMovingUnderANativeMenuSendsNoMove` | the `isNative` return in the `.menu` case of `touchMoved`. |
| Menu | `aTouchMenuIsAsTallAsItsLabel` | the label back into the box without its own row (`configuration.label` for `label` in `TouchButtonStyle.makeBody`). |
| Picker | `aSegmentedPickerIs31TallAndFillsTheWidth` | the desktop's 24 on a touch window (height); `fillsOffer` left false (width, which is then the segments' natural widths). |
| Picker | `theThumbIsInsetTwo` | `inset` 0 on a touch window (thumb rect); the desktop's `surfaceSecondary` track; the thumb's border left on; the touch track drawn on a desktop wi... |
| Picker | `theSelectedLabelIsMedium` | the selected label left regular; the labels left at the body font (both arms). |
| Picker | `aTapSelectsASegment` | `fillsOffer` left false (the third segment's centre is then past the last segment). |
| Picker | `segmentedPickerShapeStillWins` | `segmentRadii` answering the automatic radii for every shape on touch. |
| Picker | `aSegmentedPickerShowsNoTitleButIsStillLabelled` | the title row left on for a segmented picker on touch. |
| Picker | `aMenuPickerShowsItsValueAndNoTitle` | the title row left on (the drawn text); the chevron's 12 by 15 frame removed (the width); the padding removed (width and height). |
| Picker | `theChevronIsDrawnWhereSymbolsAreBundled` | the picker's chevron back to the symbol (no quad there). |
| Picker | `itsTitleIsStillRead` | `labelHidden` dropping the label on touch. |
| Picker | `theTitleIsTheAccentATintRecoloursItAndAForegroundStyleDoesNot` | the explicit colour dropped from the title (a written foreground then recolours it); `environment.tint` left out of the look. |
| Picker | `aBorderedMenuPickerIsThePlainLabelOnTheFill` | the accent kept under `.bordered`; the picker's own padding kept as well as the button's (the bordered picker grows by 24 by 14). |
| Picker | `choosingFromTheNativeMenuWrites` | the option's `run` writing nothing (`PickerMenuOptions`). |
| Popover | `theArrowTouchesTheAnchorOnEachEdge` | the touch look's gap is 8 (the desktop's). |
| Popover | `aShortPopoverIs68Tall` | the touch look's minimum is 0. |
| Popover | `aTallPopoverStopsAtTheAnchor` | the desktop's clamp (the panel clamped inside the window over the anchor). |
| Popover | `aPopoverKeepsClearOfTheBottomSafeArea` | drop the bottom inset from the limit (the panel then ends 8 points above a 40-point inset only by luck: the test uses 40). |
| Popover | `aTallPopoversBottomIsEightPointsFromTheWindow` | `PopoverLook.touch.margin` back to 20 (the panel ends at 780). |
| Popover | `thePanelNearAnEdgeKeepsItsArrowOnTheAnchor` | the inset is `radius + half the base`. |
| Popover | `aTapOutsideClosesItAndATapOnTheArrowDoesNot` | the open entry's `arrow` is left `nil`. |
| Popover | `aDesktopPopoverKeepsItsLook` | the look is the touch look whatever the traits. |
| Popover | `aCompactPopoverIsAPageSheet` | lay it out as the bubble (drop the `.compactSheet` placement). |
| Popover | `aTapAboveTheCompactSheetClosesIt` | the sheet is modal. |
| Popover | `fixture` | `releaseCompactSheetDrag` never closes (the first two fail) or always closes (the last fails). |
| Popover | `aScrollerInTheSheetKeepsItsDrag` | ask the sheet before the scroller (`beginCompactSheetDrag` ahead of `beginTouchScroll`). |
| Popover | `aDragGestureInTheSheetKeepsItsDrag` | drop the `dragMinimum` guard. |
| Popover | `unfoldingTurnsTheSheetIntoAPopover` | key the sheet's content apart from the bubble's. |
| Popover | `aDesktopPopoverCostsWhatItDid` | a lookup of the traits for a closed popover too. |
| PrepaintHandler | `aTouchMenuKeepsItsModifiersAndItsOwnHandlers` | `Button.prepaint` not refreshing a touch body's handlers (the identifier is lost, the role is a plain button, a tap opens nothing). |
| PrepaintHandler | `aTouchDisclosureHeaderStillToggles` | the header button's action not running (`toggle()` dropped from `DisclosureGroupBody.header`). |
| Slider | `aTouchSliderIsThirtyOneTallWithAThirtySevenThumb` | the touch height and thumb constants left at the desktop's 16 and 20. |
| Slider | `aPressOnTheTrackDoesNothing` | `takesPress` always true. |
| Slider | `aPressOnTheThumbDoesNotMoveIt` | the press writes the value under the finger. |
| Slider | `theThumbKeepsItsDistanceToTheFinger` | the drag writes the value under the finger, without the distance. |
| Slider | `aDragOnTheTrackScrollsTheList` | `blocksScroll` from `valueTrack` alone. |
| Slider | `aDragFromTheThumbDoesNotScrollTheList` | `blocksScroll` never set. |
| Slider | `theEditCallbacksPairUp` | the window's end of the edit not kept for a touch press. |
| Slider | `aStepSnaps` | the step dropped from the touch target. |
| Slider | `handlersKeepTheirSize` | a stored `Double` on `ValueTrackTarget`. |
| Slider | `aDesktopPressStillJumps` | `thumbOnly` set on the desktop's target. |
| Slider | `aDesktopSliderCostsWhatItDid` | the touch branch read without the `usesTouchStyles` condition (`let touch = true` in `requestLayout`, `prepaint` and `paint`): the two counts stay ... |
| SmallControls | `aDividerIsTakenTenPointsAway` | the area stays 6 (the first arm moves nothing) or becomes 24 (the eleven-point arm moves it). |
| SmallControls | `aDesktopDividerKeepsItsSixPoints` | the 20 is written whatever the traits. |
| SmallControls | `aRowBesideTheDividerStillTakesItsTap` | the hit area ignores the layer order (the divider takes the press everywhere in 20 points of the right pane). |
| SmallControls | `aStepperIs94By32AtTheTrailingEdge` | the touch look is skipped (the control is the desktop's 20 by 24). |
| SmallControls | `tappingEachHalfSteps` | the halves swap (the right one decrements). |
| SmallControls | `aHiddenTitleLeavesOnlyTheControl` | the title is kept. |
| SmallControls | `aMissingDirectionIsDrawnDisabled` | both marks take the label colour. |
| SmallControls | `theColourWellIs36RoundAnd28InCompactWidth` | the size ignores the width class, or the swatch is the desktop's inset rectangle. |
| SmallControls | `itStillOpensThePanel` | the touch well has no click. |
| SmallControls | `aDesktopWellKeepsItsSize` | the touch look is written whatever the traits. |
| SmallControls | `theSmallControlsCostTheDesktopWhatItDid` | read the traits without the touch test (the desktop allocates differently). |
| TouchStylesNeverReachADesktopWindow | `touchStylesNeverReachADesktopWindow` | `usesTouchStyles` true for every window (`interfaceTraits.idiom == .touch // true`): the first arm names the first rect that moved. |
| TextField | `anAutomaticFieldHasNoChromeAndNoInsets` | `resolvedStyle` leaves `.automatic` alone on touch. |
| TextField | `aRoundedBorderFieldIs34TallAtBody` | touch insets of 4 vertically (the desktop's). |
| TextField | `itsRadiusIsFiveAndItsTextIsInsetSeven` | the desktop's radius 6, the 1-point border, or an inset of 6. |
| TextField | `ringRects` | draw the ring whatever the idiom. |
| TextField | `aSecureFieldMatches` | resolve the secure field's style from the environment alone. |
| TextField | `aVerticalFieldGrowsWithoutChrome` | leave `.automatic` bordered on touch. |
| TextField | `aCallersBorderSurvives` | `paintFieldChrome` called for a touch automatic field. |
| TextField | `aTapAtTheDrawnTextPutsTheCaretThere` | hit-test with insets of 0. |
| TextStyle | `everyStyleAtEverySizeIsTheMeasuredTable` | swap two columns of `TouchTextStyles.sizes` (the footnote and caption columns) and 12 rows go red. |
| TextStyle | `theDefaultFontIsBodyAtEveryControlSize` | call `defaultFont(for:)` on touch. |
| TextStyle | `anExplicitSizeDoesNotScale` | scale a system font by the body column. |
| TextStyle | `aHeadlineIsSemiboldAndItsOwnWeightWins` | leave the macOS `.bold` on `.headline`. |
| TextStyle | `theDesktopTableIsUntouched` | resolve the touch font whatever the idiom. |
| TextStyle | `aTouchTextIsLaidOutAtTheTableSize` | the layout path resolves with the desktop default font. |
| TextStyle | `aTextSizeChangeRelaysOutRetainedText` | `touchFont` reads `.large` instead of the environment's size. |
| Toggle | `anAutomaticToggleIsASwitchAtTheTrailingEdge` | resolve `.automatic` to the checkbox on a touch window (no 61 by 28 track). |
| Toggle | `theKnobSlidesAndSettles` | the knob jumps (no animation: the mid-flight arm fails) or stops short (the settled arm fails). |
| Toggle | `aTapOnTheLabelFlipsIt` | the label is not part of the click target. |
| Toggle | `trackColour` | the track ignores the tint. |
| Toggle | `aHiddenLabelIsStillRead` | the hidden label is laid out anyway. |
| Toggle | `state` | the fade covers the whole row (the label dims too). |
| Toggle | `fills` | the off state fills; the fill's corner radius 1000 (`Decoration(cornerRadius:)`, the screenshot finding: nothing drawn on a device) instead of the ... |
| Toggle | `theButtonStyleIsTheBorderedButtonsLook` | change one copy's padding (the toggle's `horizontal` by a point) and the on frame, the label frame and the off label frame all move. |
| Toggle | `aToggleInAMenuIsUnchanged` | the touch branch of the item reports `isOn: false` (the native arm reddens). |
| Toggle | `aToggleInATappedMenuIsUnchanged` | `Toggle._menuNodes` reports `isOn: false`. |
| Toggle | `anExplicitCheckboxStays` | the touch branch takes every look. |
| Toggle | `theSwitchMirrorsUnderRightToLeft` | the knob ignores the layout direction. |
| Toggle | `aDesktopToggleKeepsItsLooks` | the touch look is written whatever the traits. |
| Toggle | `theThreeLooksCostTheDesktopWhatItDid` | the desktop resolves `.automatic` through the touch branch. |

## Departures from the plan

- Task 5's `UIKitMenuTests` and Task 1's `InterfaceTraitsTests` run in `Examples/iOSDemo`'s `iOSBackendTests`, not the root package.
- `UC-E`: a standalone `DisclosureGroup` and an `OutlineGroup` in a touch `List` keep the desktop row (divergence 1187): every way of choosing the row
  inside `DisclosureGroupBody` moved the desktop list's allocation pin or the outline identity tests.
- `UC-I`: the 8-point popover margin was applied on every edge when the probe measured the bottom only (the correction of `2c320561`, divergence 1182).
- `UC-J`: a toggle in a tapped `Menu` is a native item and a button-style toggle measures as the bordered `Button` (`f8b8c5c7`, `ed7f4209`).
- The twenty labels of the block were all used (1175 to 1194) and 1156 and 1162 retired: 276 live became 276 + 20 - 2 = **294 live**, next label 263.

## Fix after closeout: `aDesktopFrameCostsWhatItDid` was 66 bytes over

The pin (`<= 584_002` bytes, 5339 allocations, 37 requests) read 584,068 at `0a8c85ab`, allocations and requests equal. A first-parent
bisect over `ff52f99a^..0a8c85ab` (detached worktree, only this test) found it at the merge `781f0544` (`ios/controls-menus`); the menus
lane (`c22794be`) and the slider lane (`1f3a66ab`) pass alone, so the cause is the pickers commit `2d89b576` (touch pickers, `UC-K`).
Nothing was allocated more often; four stored fields made desktop allocations bigger, each measured by stubbing it out:

- `PickerScope.metrics` (a 20-byte `SegmentMetrics`): now `touchSize: ControlSize?` (one byte beside `kind`), `metrics` derived. -24.
- `PickerMenuLabel.LayoutState` became an enum whose second case held an `AnyElement`: the tag grew the desktop state. The touch case has
  no payload now and the label is held by `PickerTitleWidths`. -8.
- `TaggedElement.touchLabel` (one byte on every option): derived from the chrome (centred row, has a fill) in the phases. -18.
- A second field on `PickerTitleWidths` (one is made per frame): the touch labels share `touched`, now `[GlobalElementID: TouchLabelHolder?]`. -8.

Result: 584,002 bytes, 5339 allocations, 37 requests, the pin as it was. Mutation: with the four changes reverted the test reads 584,068
and fails. Not the cause (measured, no change): `ValueTrackTarget`, `MenuNode.isDestructive`, `PlatformMenuItem.isDestructive`,
`OptionRow.fillsOffer`, the `PrepaintState` enum.

## Fix after integration: `UIKitMenuTests` timed out on one iPad simulator

Five or six `UIKitMenuTests` (`aDismissalAnswersNil`, `anEndWhoseAnimationNeverCompletesStillAnswersNil`, `removingTheWindowAnswersNil`,
`aMenuThatDoesNotDisplayAnswersNil`, `theRetryWaitsForTheTouchToEnd`, sometimes `aChoiceAnswersOnceWithItsItem`) failed on every full
`iOSBackendTests` run on iPad (A16) `C234D2BD` and passed on iPad (A16) `258C480E` and iPhone 17e. Not a setting: the two iPads' accessibility,
keyboard and UIKit preferences match (C234D2BD only has the keys VoiceOver work wrote, all `false` or 0) and `UIKitMenuTests` alone passes on
C234D2BD. Not a menu bug: a log in `presentMenu`, `onDisplay`, `menuWillEnd` and `answerMenu` showed every menu displayed and ended, then the main
thread silent for 20 s (a `sample` of the process: `AccessibilityEndToEndTests.theDemoIsReadableEndToEnd` building the whole demo's first frame
synchronously, 8.6 s on 258C480E, 12.3 s on C234D2BD, both in isolation), and each answer logged at once when it ended. The suites run in
parallel but one main actor serialises their synchronous work, so the test's `waitUntil` 10 s wall-clock budget ran out while the main actor
was held. Fix: `waitUntil` adds to its deadline any poll that came back more than a second late (it counts only time the main actor was free);
nothing asserted changed. Mutation: with the old `waitUntil` the six tests fail on C234D2BD (before and after the change, 134 tests in 19 suites,
all three simulators green). The core's answer path was right.

## Fix after integration (CI, second run)

`TouchPopoverTests` (`UC-I`) built its `TestWindow`s without a text system, which off Apple platforms throws `HT-J` ("a text system is required off Apple platforms"): Linux failed every test. Both window makers now pass `textSystem: harnessTextSystem` like every other cross-platform harness test; macOS is unchanged (the 49 tests of this file and its neighbours pass). Not run on Linux (disk full, Docker down); whether the numbers hold under the portable text system is for the next CI run.

### CI, third run

`touchStylesNeverReachADesktopWindow` failed on Linux and Windows at rects 21 to 30: the two chevron buttons (`Image(systemName: "chevron.left")`) are 24 wide with the portable icon metrics and 34 with SF Symbols, and the row they centre moves 10 points; the base's literal was measured on macOS. No touch style reaches the desktop window (the rest of the page is equal rect for rect). Off Apple (`!(canImport(AppKit) || canImport(UIKit))`) the expected rects are the macOS literal with those ten entries replaced by the values CI measured, identical on Linux and Windows; the comparison is exact everywhere. Not run on Linux; the macOS arm is unchanged and passes, and its documented mutation still applies.

## Gap closeout 2

The secure field's bullets, carried with no label left, are divergence 1203 (the UV block's spare; the block line in `docs/rules/divergence-labels.md` and the counts say so, 312 live and next label 263 when it was written, 315 and 268 after the merges of master). The dark screenshots of the touch controls page (iPad (A16), light and dark) show the page background as the theme's surface (about #171B2E) and the prominent button's blue lighter than iOS's #0A84FF; both are covered by divergence 1175 ("the accent is `.tint`, else the theme's `.accent` token ... and the page behind is the theme's surface, not `systemBackground`").
