# 521 — iOS stage 2: text input (`UT-A`..`UT-N`, class A, M and D with divergences 1165 to 1174)

**Renumbered four times, 507 to 518 to 519 to 520 to 521.** First when `ios/merge-master` merged master `7a56125e` on 2026-12-20 (master had published its own records 506 to 516), then master `1601c2154` (its record 517 is `517-sidebar-row-size.md`), then master `6d92a0ae6` (its record 518 is `518-terminal-musl.md`), then master `bd953c747` (its record 519 is `519-pty-deinit-close.md`); the later merge renumbers. Citations of "record 507" that mean this record now read 521; master's own record 507 keeps its number.

Branch `ios/text-int` (the integration of `ios/text-input` tasks 1 to 12, `ios/text-reveal` and `ios/text-ui`, merged with `mobile`
`b32c4a78`, so with stage 4). MetalUI's own text fields work with the iOS keyboard on iPhone and iPad: autocorrect, marked text,
dictation, the system caret, handles, loupe and edit menu, SwiftUI's keyboard modifiers, avoidance of the keyboard through stage 1's
safe-area plumbing, the hardware keyboard through the same path, and Foil's one-field-per-block editor with one selection across fields.
Design `docs/superpowers/specs/2026-12-17-ios-stage2-text-input.md`, plan `docs/superpowers/plans/2026-12-17-ios-stage2-text-input.md`,
rulings `docs/superpowers/2026-12-17-ios-text-input-decisions.md` (`UT-A`..`UT-N`, next `UT-O`), probes `docs/probes/ios/ui/` (`IOS-P1`..`P11`),
human checks group `IOST`, run instructions `docs/ios.md`.

**Closeout scope.** This record, the decisions, the divergences, the human checks, `docs/ios.md` and the rule shards are Task 14 without
the full root run and the `CLAUDE.md` Counts line: stages 2, 3 and 4 share one Counts line and one full run, made when the three are
integrated.

## What was built

| Task | Ruling | What |
|---|---|---|
| 1 | `UT-A` | the seam (`TextInputHosting`, `TextInputClient`, `TextInputTraits`), the runtime and sync in `Window`, thirteen one-line hooks, two optional references on `StateTable`, the hosted target extras, the UIKit and headless skeletons, the guard rows; the desktop cost pinned before the seam (`TextInputDesktopCostTests`) |
| 2 | probes | `docs/probes/ios/ui/p1`..`p11` and the harness (`run-ui-probe.sh`): real touches and the real software keyboard through XCUITest, SwiftUI's own side |
| 3 | `UT-B`, `UT-C` | `UIKitTextInputView` (`UITextInput` with `UITextInteraction`), positions with `isEqual` and `hash`, an empty highlight, finger and pencil recognizers only, client switching inside the will and did calls, the resign rules |
| 4 | `UT-F`, `UT-H` | `UIKitTextKeyRouter` (text keys to UIKit, the rest to the host first, repeat of claimed editing keys on a timer) and `UIKitKeyboardTracker` (the keyboard's overlap from a probe view on the layout guide's presentation layer) |
| 5 | `UT-A`, `UT-D` | `TextFieldClient` for `TextField`, vertical `TextField`, `TextEditor` and `SecureField`: UTF-16 offsets over grapheme state, marked text in the document, rectangles from the painter's own geometry, L5's Backspace restored to the key, Return as a key, replace as one undo step |
| 6 | `UT-L` | `CodeTextClient` over the rope, `ExternalTextClient` for the terminal |
| 7 | `UT-E` | touch in text: a finger never presses text in the core, `TextTapCaret` (probe `P1`), editors, focused vertical fields and code views scroll by touch with stage 1's coast, no long-press menu on text |
| 8 | `UT-G` | `keyboardType`, `submitLabel`, `textInputAutocapitalization`, `autocorrectionDisabled`, `scrollDismissesKeyboard` as custom environment keys |
| 9 | `UT-H` | the keyboard as a safe area: `max(inset, keyboard)`, `ignoresSafeArea` taking the regions apart, presentations placed above the keyboard |
| 10 | `UT-I`, `UT-G` amended | reveal (112 points above the keyboard), Return and submit, `scrollDismissesKeyboard`, the trait defaults of probe `P10` |
| 11 | `UT-J` | `joinedTextSelection`, `joinedTextField`, `JoinedTextSource`: one selection across the fields of a lazy stack |
| 12 | `UT-K` | `JoinedTextClient`: one UIKit document of the shown members, anchors, one-replace edits, the 0.1 s hold, a held handle scrolling every frame |
| 13 | `UT-M` | integration on the simulator: the reveal against the keyboard safe area, a software Return through the real client, the joined caret, UIKit's trait mapping; the block-editor demo (`METALUI_BLOCK_EDITOR_DEMO`) and flow demos; XCUITest flows; the editing trait; a loopback terminal |
| 14 | | the decisions, this record, divergences 1165 to 1174, human checks `IOST`, `docs/ios.md`, the rule shards, the owed mutation |

## What the probes changed in the spec

- **Tap rule (`P1`):** a tap in a word goes to its **start** when `x <= b(ws+2) + 2.0 pt`, else to its end; the spec's S1 knew only the end.
  The agreeing runs matched a fixed 2.0-point offset, not the third character's midpoint (sweep resolution 0.5 pt). A double tap by
  coordinate is not stable (`P2`); triple tap selects the line.
- **Return (`P4`, `P5`):** single-line software and hardware Return are the same (submit, then resign, with or without `onSubmit`); a
  vertical field's software Return breaks the line, its hardware Return submits and resigns (the spec said "whether it differs is probe
  arm P5": it does).
- **`onKeyPress` (`P11`):** no software key calls it (spec S4 confirmed); hardware keys call it with `.down` then `.up`, no `.repeat`.
- **Reveal (`P7`):** a row behind the keyboard lands **112 points** above its top, not "just above".
- **Dismissal (`P8`):** `.interactively` dismisses only when the drag ends over the keyboard; `.automatic` is `.interactively` in a
  `TextEditor` and nothing in a `ScrollView`, `List` and `Form`.
- **Traits (`P10`):** a plain field capitalizes sentences; `autocorrectionDisabled(false)` is "yes", not the default; `SecureField` turns off
  five smart traits.
- **Wheel sign:** the wheel delta for a text scrolled by touch has the **same** sign as the finger's travel (the plan said opposite).

## Divergences

Ten new rows 1165 to 1174 (software Return and Backspace reach `onKeyPress`; `onGeometryChange` hears each of the keyboard's steps; an
editor scrolled by touch does not bounce or chain to the page; the repeat rate of claimed keys; `.interactively` is a threshold at the lift;
no inline predictions, Writing Tools, `textContentType` or Scribble into an unfocused field; no last-letter reveal in `SecureField`;
UIKit's document is the shown run only; the reveal's 112 points and 0.25 s glide; `scrollDismissesKeyboard` for touch drags only).
**1161 is retired** (the keyboard is a safe area now) and **1163 is narrowed** to the safe-area half (the keyboard half retires). 284 live
before this stage, 293 after it alone (284 + 10 - 1), next label 263 (the iOS blocks 1155 to 1204 are accounted in
`docs/rules/divergence-labels.md`; the next block starts at 1205). The other stages' rows add to the count at the integration.

## P1 and P6 against the probes

- **P1 (tap to caret): matches in shape.** `TextTapCaret` implements the rule above and `aTapOnAnUnfocusedFieldPutsTheCaretByUIKitsRule`
  pins it. The simulator's real tap on every character of "hello wonderful world" lands at a word's start or end as the probe's table;
  **the exact threshold was not checked against the `b(ws+2)+2.0` table** (the iPad flips from 15 to 16 one tap later than the iPhone).
- **P6 (the keyboard as a safe area): matches SwiftUI.** In the real demo's `plain`, `containerBottom`, `keyboard` and `container` cases the
  stack ends at the keyboard's top and the bottom-pinned marker sits 40 points above it. In the container case SwiftUI's stack bottom is
  546 = the keyboard's top and its marker 506 = 546 - 40; MetalUI's stack bottom is 541.3 = 874 - 332.67 and its marker 501.3. The
  numbers differ **only** because the two simulators' keyboards differ (328 and 332.67).

## Costs

- **A desktop window pays nothing.** No field was added to `Frame`, `Handlers`, `Hitbox`, `TextInputTarget` or the environment fingerprint
  (38 fields); `theRedoneWorkFieldsAddNothingToAnIdleFrame` (19,378), `handlersGainsOneReferenceMember`, the 736-byte `Hitbox` stride and
  `TouchRoutingCostTests` hold; no pin or ceiling moved. `TextInputDesktopCostTests` pins an idle frame and a typed letter in a field
  on a window with no host at master's counts, `aTreeWithTheModifiersAsksTheSameElementRequestsAsOneWithout` the modifiers, and
  `JoinedTextCostTests` that a window with no joined selection holds no registry. The joined client adds about 965 to 969 allocations
  to a scroll step, 114 element requests equal, flat from 50 to 5,000 members.
- **The keyboard's animation re-lays the window out** at each sample (about 25 frames). FrameTiming on the iPhone Air simulator
  (`FlowDemos`, `TimingFlows`; build start to commit, since iOS has no presentation time in the sample):

| Flow | Frames | Median | Worst | Skipped |
|---|---|---|---|---|
| keyboard rise over the 200-block editor (Task 13 run) | 28 | 5.0 ms | 129 ms | 0 |
| the same, this closeout's re-run | 28 | 4.76 ms | 114.7 ms | 0 |
| a field at the bottom of the screen (Task 13 / re-run) | 28 | - / 0.94 ms | 132 / 123.0 ms | 0 |
| refocus (Task 13 / re-run) | 6 | - | 5 / 5.57 ms | 0 |

  The worst frame is the cold first rise, one frame of about 130 ms in every run, with pointer input in it; the next worst is about
  16 ms. Layout is 9 to 10 ms in the first frames after focus and under 1 ms steady. The iPad is similar. Zero drawable skips. Nothing
  was optimised; the cold first rise is carried (human check `IOST`).

## Flows and what they could not do

`Examples/iOSDemo/UITests` (`run-flows.sh <UDID>`, xcodegen into a temporary project, developer-only, never CI) drives the real software
keyboard on the iPhone Air (30 of 30) and an iPad (A16, 31 cases): typing (`typeText`, an autocorrection, keys and Backspace), tap and double tap, the loupe during a long-press drag, the edit menu
(copy, select all, paste), a secure field, a code view and a loopback terminal, the block editor (Return splits, Backspace joins, focus moves
with the keyboard up), a bottom field and bar, a sheet with a field, rotation and backgrounding with the keyboard up, FrameTiming, and the
probe arms `P1` and `P6`. After this
closeout's re-compile of the last lint edit (`app.keyboards.firstMatch.exists`) the iPhone Air run exits 0.

**Weakened flows** (documented in the flows themselves): a handle drag (XCUITest cannot grab the knob, four variants tried); "select
across blocks and type" (the system menu offers one Select All, which selects the focused block, as the desktop's `joinedMemberKey`; the
three-block replace is covered headlessly by `aSelectionAcrossThreeBlocksIsReplacedByTypedText`); a cold double tap on an unfocused field
(the first keyboard rise swallows the second tap: recorded, not asserted).

**Gaps.** The simulator cannot show Pinyin or Kana marked text, dictation, a hardware keyboard's repeat, Scribble or the iPad's floating and
split keyboards (all `IOST`); `Backends/SDL` cannot build on the machine of this closeout (`SDL3.h` missing). The terminal's element did not
report keyboard focus, so `typeText` failed there (the flows use a loopback terminal; `TerminalDemoSession` is `#if !os(iOS)`): **closed
by `UT-N`** below. The count of six tests is reconciled below.

## Defect found by the flows

`typeText` into a MetalUI field failed (stage 4's known issue): XCUITest looks for the element with keyboard focus and the text element
did not claim it. The focused text element now carries `UIAccessibilityTraitIsEditing` (`UT-M`, `UIKitAccessibilityElement.swift`).
`theFocusedTextFieldCarriesTheEditingTrait` was reddened by a first mutation (`focused != nil`) in Task 13 and, at this closeout, by the
**owed** one: removing `result.insert(Self.isEditingTrait)` fails the expectation at `AccessibilityElementTests.swift:223`; restored, green.

## Mutations

Each new test was reddened by a reverted mutation (the doc comment of each test names it; the table below is generated from those comments,
108 named tests). Task 14's own run is the owed trait mutation above. The two mutations the review notes left open were run alone in the gap closeout (below).

**TextInputSeamTests** (6 named)

| Test | Mutation that reddened it |
|---|---|
| `focusingATextSetsOneClientOnce` | drop H4 (`syncTextInputClient()` in `updateTextInputArea`): the host is never given a client. |
| `movingFocusSetsTheNextClientWithNoNilBetween` | clear the client before making the next one (an unconditional `setTextInputClient(nil)` on a change of id). |
| `aBlurSetsNil` | drop the `nil` branch of `syncTextInputClient`: the keyboard's client outlives the focus. |
| `aChangeInsideACallTheHostMadeIsNotReportedAndTheSameChangeFromTheAppIs` | report while `isServingHost` (drop its guard in `syncTextInputClient`): the first half goes red. |
| `aWindowThatDoesNotHostMakesNoRuntime` | make the runtime for any window (drop `host.hostsTextInput` from `installTextInputHost`). |
| `aHostedVerticalFieldInsertsALineBreakOnReturn` | a hosted window keeps the vertical field's own return mode for the software key (drop `textKeyIsFromTheSoftwareKeyboard` from H9). |

**TextInputDesktopCostTests** (1 named)

| Test | Mutation that reddened it |
|---|---|
| `aWindowWithoutATextHostCostsWhatItDid` | a stub that allocates before its `stateTable.textInput` guard (an array or closure built), or a hook that does work on a window with no host, raises an allocation count; an element request added to a field's path raises a literal. |

**TextFieldClientTests** (16 named)

| Test | Mutation that reddened it |
|---|---|
| `aCorrectionReplacesTheRangeAndIsOneUndoStep` | record the replace as typing (`.typing` in `TextEditing.replace`): the two undos then leave "te". |
| `theCaretRectangleFollowsTheTextAsEditedBeforeAnyFrame` | lay the text out from `target.text` (the last frame's) in `TextFieldClient.now`. |
| `offsetsAreUTF16AndEveryEditLandsOnGraphemes` | return grapheme offsets as UTF-16 (`TextInputOffsets.utf16(_:)` answers its argument). |
| `theDeleteSelectionIsDroppedBeforeTheKey` | do not restore the caret (leave the one-grapheme selection standing in `deleteBackward`). |
| `aSelectionThatIsNotACaretsBackspaceIsDeletedAsASelection` | drop the `selection == (caret - 1)..<caret` check in `deleteBackward`. |
| `aBackspaceAtOffsetZeroReachesOnKeyPress` | send nothing from `deleteBackward` when nothing is deletable. |
| `returnIsAKeyAndEachKindDoesWhatItDoes` | insert the line break without sending Return (`insertText` sends `.textInput("\n")`). |
| `aSoftwareReturnThroughTheClientBreaksALineInAVerticalFieldAndSubmitsNothing` | clear the flag before the key (`isServingHost = false` at the top of `send`): the client's Return submits and inserts nothing. |
| `aRejectedEditIsReportedToTheHost` | compare nothing in `syncTextInputClient` for text (drop `.text` from the snapshot's change), or send no report. |
| `aFrameThatShowsWhatUIKitSetReportsNothing` | leave the snapshot as it was before the call (drop the `reported` update at the end of `serve`). |
| `aReplaceOverMarkedTextCommitsInPlaceOfIt` | replace in the document's offsets while composing (skip the map to the field's text). |
| `selectionRectanglesAreThePaintedOnes` | build the rectangles from the line's offsets minus one (`LiveTextLayout.rects`). |
| `aPointInAScaledFieldHitsTheRightBoundary` | map a point through the identity (skip the hitbox's inverse in `boundary(at:)`). |
| `upAndDownMoveWholeLinesAtTheStartingX` | treat up and down as left and right in `offset(from:moving:by:)`. |
| `aSecureFieldOffersNoPlaintextAndNoMarkedText` | return the real text from `text(in:)` of a secure field (use `target.text` for `display`). |
| `theEditMenuRunsTheKeyPath` | `perform(.paste)` sends no key. |

**CodeTextClientTests** (8 named)

| Test | Mutation that reddened it |
|---|---|
| `aFiveMegabyteBufferIsNeverReadWhole` | read the whole snapshot in `Now.text(buffer:)` (`snap.text` sliced), or count UTF-16 units over the whole text. |
| `nonASCIIOffsetsAreUTF16` | use UTF-8 offsets for UTF-16 (`Now.utf8(floor:)` answers its argument). |
| `rowsThatAreNotShownGetARectangleAboveOrBelow` | answer the first row's rectangle for every byte the plan has no row for. |
| `aCorrectionIsOneUndoStep` | two undo groups: replace by deleting the range and then inserting (`CodeTextClient.replace`). |
| `aSoftwareBackspaceRemovesTheCharacterAndAReturnKeepsTheIndent` | `insertText` sends the line break as typed text (`.textInput("\n")`): the new line has no indent (red, recorded). |
| `aReadOnlyViewRefusesEdits` | edit without the view's `isEditable` check in `replace`. |
| `markedTextIsInTheDocumentUntilItIsCommitted` | leave the marked text out of `length`. |
| `aFarEditThatKeepsTheLengthIsReportedAndTheHostsOwnIsNot` | never arm the buffer observation (drop `watch(buffer)` in `init`), or report the host's own edit. |

**ExternalTextClientTests** (1 named)

| Test | Mutation that reddened it |
|---|---|
| `theTerminalCommitsAndComposes` | commit marked text without ending the composition (`insertText` sends `.textInput` only after `compose(.none)` is dropped), or send `.textComposition` for `insertText`. |

**TextTouchTests** (13 named)

| Test | Mutation that reddened it |
|---|---|
| `aTapOnAnUnfocusedFieldPutsTheCaretByUIKitsRule` | drop `textHostOwnsPress` (the core presses: the nearest boundary), or the rule for `TextTapCaret.boundary` (the nearest). |
| `aFingerDownOnTextFocusesNothingUntilItLifts` | drop `textHostOwnsPress` (the core's press focuses at the down). |
| `aTapOnAFocusedFieldLeavesItsCaretToUIKit` | drop the `focusedElement != id` guard of `textTapped`. |
| `aMouseClickOnAHostedWindowIsStillMetalUIs` | let `textHostOwnsPress` ignore `inputSource`. |
| `aWindowWithoutAHostSelectsByTouchAsBefore` | make `textHostOwnsPress` and `textHostOwnsDrag` ignore the runtime's absence. |
| `aTapOnAButtonBesideAFieldPressesTheButton` | `textHostOwnsPress` answering `true` for every target. |
| `aLongPressInTextOpensNoMenuAndStillDoesOnAButton` | drop `!session.onText` from the long press's arming. |
| `aDragInAnEditorWithRoomScrollsTheEditor` | flip the sign of the event's delta (the editor scrolls the other way). |
| `aDragInAnEditorWithoutRoomScrollsThePage` | `beginTextTouchScroll` taking text that has no room. |
| `aDragOnAFocusedFieldScrollsItsScroller` | drop `textHostOwnsDrag` (the drag selects). |
| `aFlickCoastsAndStopsAtTheEnd` | send the coast with the glide's offset instead of the difference. |
| `aTouchOnACoastingTextStopsItAndIsNoTap` | `catchTextScroll` answering `false`. |
| `anUnfocusedVerticalFieldPassesTheDragOn` | drop the focus test of `textScrollRoom`. |

**KeyboardSafeAreaTests** (10 named)

| Test | Mutation that reddened it |
|---|---|
| `aRootViewEndsAtTheKeyboardsTop` | `SafeAreaRootLayout` takes the bottom inset alone. |
| `theKeyboardAndTheBottomInsetAreNotAdded` | `max(insets.bottom, keyboard)` becomes their sum. |
| `theRegionsAreIgnoredApart` | `.container` grows to the window's bottom under the keyboard. |
| `withoutAKeyboardTheRegionsAreAsBefore` | `.keyboard` grows with no keyboard up. |
| `theInsetsAScopeSeesFollowTheRegions` | the ignoring node does not record the container's line for its child. |
| `aBottomBarSitsOnTheKeyboard` | the root layout's line stays at the container's. |
| `theLayoutFollowsEveryStepOfTheKeyboard` | the overlap is read once: the notice reads it only while the runtime's is 0 and the tick does not read it (four of five steps red); the notice's read alone removed is red too. |
| `aWindowWithoutAHostIgnoresTheKeyboard` | `installTextInputHost` ignores `hostsTextInput`, so an unhosted window gets a runtime and stamps the keyboard. |
| `aSheetIsCentredAboveTheKeyboard` | `SheetPlacement` ignores the keyboard. |
| `aDrawnAlertStaysWhereItWas` | the alert's window is narrowed by the keyboard and its panel moves. |

**TextRevealTests** (18 named)

| Test | Mutation that reddened it |
|---|---|
| `aFieldBehindTheKeyboardLandsOneHundredTwelvePointsAboveItsTop` | reveal the caret only (`revealDelta` with the field branch removed: the caret, 15 points into the row, lands at the keyboard's top, 112 points off), or drop `marginAboveKeyboard`. |
| `aRevealLandsOneHundredTwelveAboveTheKeyboardWhetherOrNotTheScrollerIgnoresIt` | `viewBottom` ignores the keyboard (the `min` in `revealDelta` is dropped: the ignoring scroller reveals nothing), or `keyboardTop` is taken from the scroller's own bottom less the overlap (the margin doubles for the scroller that ends at the keyboard). |
| `aFieldAlreadyAboveTheKeyboardScrollsNothing` | serve every request (drop the `return 0` for a visible field, so the field is moved to the line). |
| `aFieldAboveTheViewportLandsAtItsTop` | always align to the keyboard. |
| `aFieldAtTheEndOfTheContentStopsWhereItEnds` | drop the "moved nothing" check (the request never settles). |
| `aSettledRevealDrawsNoFrames` | `setNeedsRedraw()` in the settled branch of `advanceTextReveal`. |
| `theOffsetFollowsAMovingKeyboardWithoutAGlide` | always glide. |
| `theInnermostScrollerRevealsTheField` | take the outermost. |
| `aFieldTallerThanTheRoomRevealsTheCaret` | always take the field. |
| `aFingerOnTheScrollerCancelsTheReveal` | keep fighting the finger (drop the cancel in `advanceTextReveal`). |
| `anUnhostedWindowRevealsNothing` | drop the `textInput` guard of `noteTextReveal` (a runtime-less window would crash or write). |
| `returnInASingleLineFieldSubmitsOnceAndResigns` | drop H10's call (`endEditingAfterSubmit`), or run `onSubmit` twice. |
| `returnWithNoOnSubmitStillResignsAHostedField` | return early for a missing `onSubmit` on a hosted window too. |
| `anOnSubmitThatMovesFocusKeepsIt` | clear a focus `onSubmit` moved (drop the `focusedElement == focusBefore` guard of `endEditingAfterSubmit`). |
| `aVerticalFieldsReturnDependsOnTheKey` | the mode ignores the host call (`.editor` for both, or `.verticalField` for both). |
| `aTextEditorTakesBothReturnsAsLineBreaks` | `endEditingAfterSubmit` for an editor. |
| `aDesktopVerticalFieldStillSubmitsOnReturn` | take the host check out of `textKeyIsFromTheSoftwareKeyboard` (nothing here changes) and make it true off a host. |
| `aDragWithNoKeyboardOrNoHostDismissesNothing` | drop the `keyboardTop != nil` guard. |

**TextInputTraitTests** (5 named)

| Test | Mutation that reddened it |
|---|---|
| `eachModifierReachesTheFieldsTraits` | drop one key from the join in `textInputTraits(secure:plain:)` (each of the four reddens its own line below). |
| `aChangeWhileFocusedSendsTraits` | the fake client's snapshot ignores `traits` (drop `.traits` from `TextInputSnapshot.changes`), or the join ignores the key. |
| `aPlainFieldCapitalizesSentencesAndTheModifierOverridesIt` | the key's default back to `nil`. |
| `autocorrectionDisabledFalseIsNotTheDefault` | write `nil` for `false` in `textInputTraits`. |
| `aSecureFieldTurnsOffTheSmartTraits` | drop one of the five from the secure branch (each of the five lines below reddens). |

**JoinedTextTests** (7 named)

| Test | Mutation that reddened it |
|---|---|
| `writingTheBindingToACaretFocusesThatMembersFieldAndSetsItsState` | settle the focus before the frame (call `settleJoinedFocus()` ahead of the draw): a member produced in the same update is not found. |
| `aSpanningSelectionPutsTheFocusOnTheContainerAndEachShownMemberDrawsItsPart` | write the focus to the container for every selection (drop the single-member branch of `applyJoinedSelection`). |
| `aPartIsWrittenOnlyToMembersWhoseDrawnPartChanged` | write `joinedSelection` uncompared (always `setEditState`): the idle frame writes and the version count moves. |
| `typingOverASpanningSelectionCallsReplaceOnceAndPutsTheCaretWhereItAnswers` | walk `replace` once per member (call the source for every field of the range). |
| `aReturnThatInsertsABlockPutsTheCaretInItWithNoFrameWhereNothingHasFocus` | a Return that inserts a block clears the focus before the new member is shown (focus `nil` at the end of `replaceJoined`). |
| `markedTextOverASpanningSelectionRemovesTheRangeThenComposesInTheCaretsMember` | compose over the container without removing the range first (drop the `replaceJoined(..., "")` in `.textComposition`). |
| `aWindowWithNoJoinedSelectionHasNoRegistryAndItsFieldsRecordNoMember` | a stub that does work before its `stateTable.joinedText` guard. |

**JoinedTextClientTests** (17 named)

| Test | Mutation that reddened it |
|---|---|
| `offsetsRunAcrossMembersInUTF16WithTheLineBreaksCounted` | count a member's offsets in Characters and not in UTF-16 units, or leave the "\n" out of the prefix sum (`base += piece.length`). |
| `movingALineDownCrossesIntoTheNextMemberAtTheSameX` | take the neighbour's boundary at x 0. |
| `draggingAHandleIntoTheNextMemberSpansThem` | write a spanning range to the focused member's state and not the binding. |
| `aClampedEndIsNotWrittenBack` | write the clamped end (anchor `position(at: lower)` whatever UIKit left unmoved). |
| `aCorrectionInOneMemberIsTheFieldsOwnEdit` | send every edit through the source. |
| `anEditAcrossMembersIsOneSourceReplace` | replace member by member. |
| `aBackspaceAtTheStartOfAMemberIsTheKeyAndNotAJoin` | treat the delete as an edit of the spanning selection. |
| `aBackspaceInsideAMemberIsTheFields` | the joined client deletes by `replace`. |
| `aCompositionOverASpanningSelectionRemovesItAndLandsInTheCaretsMember` | hand the composition to the container (drop `handleInput(.textComposition)` for the pending path). |
| `movingBetweenMembersKeepsTheSameClient` | key the client by the focused element. |
| `aHeldAnchorResolvesAfterTheRunChanges` | anchors as plain offsets (`offset(of:)` returns the anchor's number), which is what a plain document's anchors are. |
| `aScrollingRunReportsOnceWhenItStops` | drop the hold from the sync. |
| `aRunChangeIsNotReportedWhileTextIsMarked` | drop the marked test in `holdsReport`. |
| `aPointBelongsToTheNearerMember` | the first member for every point. |
| `aHandleHeldBelowTheEdgeKeepsScrollingEveryFrame` | tick once only (`held = nil` after the first `advanceAutoscroll`). |
| `aLiftedFingerStopsAHeldHandlesScroll` | the hook does nothing (`touchesLifted` empty). |
| `theJoinedClientsMembersDrawNoCaretOfTheirOwn` | `hostDrawsCaret(for:)` answers false for a joined client (drop its `.joined` line): the hosted window then draws the member's caret as well as the host's. |

**JoinedTextCostTests** (2 named)

| Test | Mutation that reddened it |
|---|---|
| `aKeystrokeAndAnArrowAddTheSameAtMember25Of50AndMember2500Of5000` | walk every member per key (a loop over `hooks.count()` calling `hooks.text` in `dispatchJoinedKey`). |
| `aDragOverOneMoreMemberRebuildsThatMemberOnly` | write every shown member's part on every change (drop the comparison in `updateJoinedParts`). |

**BlockEditorDemoTests** (3 named)

| Test | Mutation that reddened it |
|---|---|
| `returnSplitsTheBlockAtTheCaretAndTheCaretMovesToTheNewOne` | split at the end of the block instead of the caret (`offset: text.count` in `splitAtCaret`'s start). |
| `backspaceAtOffsetZeroJoinsTheBlockToTheOneBefore` | join without removing the line break (make `backspaceAtCaret` return `false` at offset 0). |
| `undoRestoresASplitAndAJoinInOrder` | make `undo()` restore the blocks but not `nextID` (or not pop the stack). |

**TextInputViewTests** (1 named)

| Test | Mutation that reddened it |
|---|---|
| `theSecureFlagsAndTheCorrectionTriStateMapOntoUIKit` | drop any one of the five lines in `apply` (each reddens its own expectation); map `autocorrectionDisabled == false` to `.default`. |

## Fix after integration (CI)

PR #524's Linux, Windows and replay jobs failed to compile `Sources/MetalUIDemoContent/BlockEditorDemo.swift` (`unknown attribute 'Observable'`): Apple's SDK imports Observation through Foundation, the Linux and Windows toolchains do not. The file now has `import Observation`; no other changed portable source needed one (checked: every `@Observable` file of the branch's diff). A Linux `swift build --build-tests` of the root package (swift:6.4-noble, aarch64, Docker) then also found four test files that called the libmalloc-only `countAllocations` unguarded (`TouchPopoverTests`, `TouchSliderTests`, `JoinedTextCostTests`, `JoinedTextClientTests`) and `SafeAreaTests.anInsetWindowCostsWhatItCosts`; each is under `#if canImport(Darwin)` (the popover and slider helpers keep measuring element requests off Darwin and read 0 allocations). The same build is green after.

`theDesktopListCostsWhatItDid` and `aMarkdownViewWithNoImageProviderCostsWhatItDid` failed CI's full run by 27 and 2 allocations. Measured alone, on the branch and on `origin/master` (90fa8285, the list test copied in), 17,588 / 35,631 and 24,091 pass with `SWIFT_DETERMINISTIC_HASHING=1` and the list fails the same way on master without it, and the whole `MetalUITests` module passes on both under the variable: the counts are hash-seed noise, not a desktop cost. The cause in the full run is `fgChildMeasures` (`FocusGraftFixture.swift`), which set the variable for its child and never put it back, so every later test gated on `== "1"` pinned allocations in a process whose own seed was random. It restores the variable now, and `TouchListCostTests` gates its allocation literals on the variable like the other cost pins (requests stay exact). No pin moved. Mutation: `ListContent.swift:322` handed the touch metrics to every list (`true ?`) reddens `step.requests == 29` (24).

## Gap closeout (branch `ios/stage2-gaps`, on `mobile` `79fc87b9`)

**1. The overlap read once.** The overlap is read at two places in `TextInputSync.swift`: the host's notice (`onKeyboardOverlapChange`) and
the display tick while `isMoving` (`advanceTextInput`). Run alone, each against `theLayoutFollowsEveryStepOfTheKeyboard`,
`aRootViewEndsAtTheKeyboardsTop`, `aBottomBarSitsOnTheKeyboard` and `aWindowWithoutAHostIgnoresTheKeyboard`:
the notice's read removed: red (5 issues in the step test, 2 in the bar test); the notice reading only while the runtime's height is 0
(read once): red in `aRootViewEndsAtTheKeyboardsTop` but **green in the step test**, because the tick's read covered it; both reads gone
after the first: red (four steps). The tick's read removed alone was **green in all four**: a headless window announces every step, so
no test could see the tick. Strengthened: `HeadlessPlatformWindow.moveKeyboardOverlapWithoutNotice` (`package`, a keyboard animation
between two notices) and `aMovingKeyboardIsFollowedByTheTickAlone` (a moving height of 100 announced, 220 moving and 328 resting
reached by the tick alone): red with the tick's read removed (two issues), green restored.

**2. The no-host guard.** `guard let runtime = stateTable.textInput` cannot be mutated, but the guard that makes `textInput` nil on a
window with no host can: `installTextInputHost` without `host.hostsTextInput` (the headless window conforms to `TextInputHosting`
whether or not it hosts text). Run alone: `aWindowWithoutAHostIgnoresTheKeyboard` red (the frame is 62 high short, the keyboard was
stamped), the other three green; restored green.

**3. The six tests.** The first count (1175 against 1168 plus one) was taken on a tree that no longer exists, so its six cannot be
replayed. The same filter (`Text|Input|Touch|Joined|Marked|Keyboard|AccessibilityDemoMap`, root package, `--build-system native
--no-parallel`, `SWIFT_DETERMINISTIC_HASHING=1`) on this branch: **1521 test functions ran and passed, 9 were skipped, 0 failed, 364 further
lines are parameter cases of those functions**; the runner's summary is "1529 tests in 28 suites passed". The 9 skips are all
`.enabled(if:)` gates: eight `ApplePathOracleTests` and `BidiOracleTests` measurement probes (`theMeasuredDifferences`,
`measureBidiDifferences`, `measureContentSizeDifferences`, `measureFallbackDifferences`, `measureWrapDifferences`,
`measureLineEmissionDifferences`, `measurePatchedFaceMetrics`, `measureTruncationDifferences`, each behind a `METALUI_*_MEASURE`
variable) and `aSyntaxErrorThrowsCompileFailedWithDXCsText` (needs `METALUI_SHADERCROSS_LIB`); a skipped test prints no "started" line,
which is why a count of started tests falls short of a count of listed ones. 1521 + 9 = 1530 functions, one more than the runner's 1529
because `anEmptyTextHasNoVerticalEdge` is defined in two suites (counted twice by name, once by the runner's summary). Nothing is
unaccounted for: the gap between a listed and a run count is the nine gated probes, the shared name and the parameter cases, and the
old six is within the nine.

**4. The terminal (`UT-N`).** Measured first: a focused `TerminalView` on a text-hosting window had `focusedElement` set and
`AccessibilityTree.focused == nil`, because the focus is the `.focusable()` layer's id and the node is declared by the leaf one component
below it. `Window.adoptFocusedChildNode(into:)` (`TextInputSync.swift`, called from `Window.swift` after the tree is built) makes that node the
tree's focus when it is the only node directly under the focus (several adopt none) on a window that hosts text input only; `UT-M`'s trait follows. Tests: `aFocusedElementWithSeveralChildNodesAdoptsNone` (a hand-built node set under a focus: none, one, one with strangers, two, three and eight children; mutation "first match wins" reddens the two-, three- and eight-child arms), `aFocusedTerminalIsTheTreesFocusOnATextHostOnly` (root:
hosted and not, before and after a press), `aFocusedTerminalCarriesTheEditingTrait` (`iOSBackendTests`, a real `UIKitWindow` with a
`TerminalView`; `iOSBackendTests` now depends on `MetalUITerminal` and `MetalUITerminalUI`); the flow `testTerminalLoopback` types with
`typeText("ls\n")` instead of tapping keys and asserts the bytes `6c 73 0d`. Mutations: the call removed (root test red on the hosted arm;
the iOS test red), the host guard removed (root test red on the unhosted arm). Desktop is unchanged by construction (a window with no text host
runs one nil check); no frame path changed, no pin moved. Runs: `iOSBackendTests` 135 tests in 20 suites on iPhone Air and iPad (A16), the flows
30 of 30 on iPhone Air and on iPad (A16). Left for a human: nothing new; the terminal's VoiceOver reading is stage 4's `IOSVO` group.

## Fix after integration (CI, second run)

Linux's root job failed three things of this stage. `JoinedTextTests` typed `⌘A`, `⌘X`, `⌘C` and `⌘V` with `.command`; the editing keys are `⌃` off macOS (`TextEditing.key`'s `shortcut`), so the tests now send `Modifiers.primary` (the same key on macOS, so no macOS mutation can redden the change; on Linux the old `.command` is what failed, the clipboard stayed nil and the second `A` selected nothing more). `TextInputDesktopCostTests.aWindowWithoutATextHostCostsWhatItDid` case `.code` read `(0, 2, 0, 2)` on Linux against the pinned `(0, 1, 0, 1)`: off Darwin a `CodeView`'s typed key marks the window dirty through a `Task` hop to the main actor, so the keystroke spans two frames (the same hop `aKeystrokeFrameCostsWhatItDidWithOneCaretWhateverTheCaretCount` already documents); the Darwin pin is unchanged and off Darwin the test asserts per frame the same cost (no request, no paint, one prepaint and one build a frame, at most two frames for the code view, one for the fields). Not run on Linux here: the machine's disk was full and Docker (OrbStack) down for the whole session, so the Linux expectations rest on CI's log (`.code typing (requests: 0, prepaints: 2, paints: 0, builds: 2)`), the Task-hop precedent and a macOS run of the Darwin arm.

### CI, third run

`JoinedText.joinedMemberKey` took the member's second select-all only for `key.modifiers == .command`, so on Linux and Windows (where the shortcut modifier is Ctrl, `Modifiers.primary`) the second Ctrl+A did nothing; it now reads `.primary`. This is a source bug, not a test one: `commandASelectsTheMemberAndASecondOneAll` (typing `.primary`) reddens on Linux and Windows with the literal `.command` and passes with the fix. On macOS `.primary == .command`, so no macOS mutation can show it; the test ran green there, and it was not run on Linux (Docker was down).

## Gap closeout 2

Audit of every iOS-stage allocation pin (21 tests, each alone, three runs with `SWIFT_DETERMINISTIC_HASHING=1` and three without): all hold in both modes except `TextInputDesktopCostTests.aWindowWithoutATextHostCostsWhatItDid`, which failed about two runs in three with and without the seed, also on the base without this branch's change. The typing frame of a `.verticalField` read 1397 against its ceiling 1396 and an `.editor` 1388 against 1387 (a field 1191 against 1190): a process-wide lazy first use costs the kind the runner happens to start with one allocation (measured by splitting the count: the whole of it is in `typeText`, the trailing `tick()` costs 0). The test now discards a first measurement of its kind and counts the second: 15 of 15 runs green with the seed and 15 of 15 without, ceilings unchanged (two attempts first, extra keystrokes in the measured text, moved the state the ceilings were measured on and read 1287 / 1542, and were dropped). Tests with exact `==` pins (luck-prone only if the machine's allocator changes): `aDesktopFrameCostsWhatItDid` (5339), `aDesktopWindowCostsWhatItDidWithTouchRouting` (1943 / 2106), `aDesktopScrollerCostsWhatItDid` (2729 / 2779).
