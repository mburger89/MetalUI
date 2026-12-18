# iOS stage 2: text input — decisions

Rulings for the on-screen keyboard and `UITextInput` on iOS and iPadOS, designed in
[`specs/2026-12-17-ios-stage2-text-input.md`](specs/2026-12-17-ios-stage2-text-input.md) (plan
[`plans/2026-12-17-ios-stage2-text-input.md`](plans/2026-12-17-ios-stage2-text-input.md), record
[`../record/507-ios-stage2-text-input.md`](../record/507-ios-stage2-text-input.md)). Parent design:
[`specs/2026-12-05-ios-ipados-design.md`](specs/2026-12-05-ios-ipados-design.md) §6; stage 1's rulings are
[`2026-12-05-ios-backend-decisions.md`](2026-12-05-ios-backend-decisions.md) (`UK-`), stage 4's
[`2026-12-17-ios-voiceover-decisions.md`](2026-12-17-ios-voiceover-decisions.md) (`UV-`).

Prefix **`UT-`**, lettered. **Next unused: `UT-O`.** (`UT-A`..`UT-N` are below, in order; this line moves in the commit that appends a ruling;
read the last `## UT-` heading.) Divergence labels 1165 to 1174 are all used (`docs/rules/divergence-labels.md`); 1161 is retired and 1163
narrowed.

**Classes:** A matches SwiftUI on iOS, M is MetalUI's own mechanism with no SwiftUI counterpart, D differs (a divergence row).

**Probes** (SwiftUI and UIKit measured on the iPhone 17 simulator, iOS 27.2, Xcode 27.3, 2026-12-17, each arm run at least twice; real
touches and the real software keyboard through XCUITest; run instructions and recorded output in each header):
`docs/probes/ios/ui/p1-tap-caret` (`IOS-P1` where a tap puts the caret), `p2-tap-gestures` (`P2`), `p3-tap-outside` (`P3`),
`p4-return-single` (`P4`), `p5-return-vertical` (`P5`), `p6-keyboard-safe-area` (`P6`), `p7-reveal` (`P7`), `p8-dismiss` (`P8`),
`p9-presentations` (`P9`), `p10-traits` (`P10`), `p11-keypress` (`P11`), run by `docs/probes/ios/run-ui-probe.sh`. UIKit's call order
(`L1`..`L10`) is the spec's section 2 and is pinned by `TextInputViewTests`. Where the spec and a probe disagree, **the probe is the
authority** and the item says so.

---

## UT-A — the seam: `TextInputHosting` and `TextInputClient`

**Class M.** Spec 3.1; no probe (a structure).

**Decision.**

1. Two `package` protocols in `Sources/MetalUIPlatform/TextInputHosting.swift`, beside `PlatformWindow` and not in it (the precedent is
   `NativeViewHosting`, record 488). `TextInputClient` is the focused text as one document in **UTF-16 offsets** (length, text of a
   range, selection, marked range, edits, caret and selection rectangles and hit testing in window points, vertical movement, the edit
   menu's commands, the keyboard traits). `TextInputHosting` is the window: take a client, hear that it changed, report the keyboard's
   height. `Window` asks `platformWindow as? any TextInputHosting` once; AppKit and SDL do not conform, the public protocol does not
   change, so no backend and no migration note moves.
2. **The document is the text as displayed.** While an input method composes, MetalUI keeps the marked text outside the field's value
   (`TextEditState.composition`); the client inserts it where it is drawn and maps offsets back.
3. **Geometry is computed when UIKit asks, from the text as edited**, not read from the last frame: UIKit asks for a caret rectangle in
   the same call that typed the letter. The client reads the font, text system and content rectangle the last prepaint recorded on the
   field's target and lays the current text out through the text system's own caches (`theCaretRectangleFollowsTheTextAsEditedBeforeAnyFrame`).
4. **A change inside a call the host made is not reported back** (`isServingHost`); the same change from the app is. After each served
   call the client refreshes its snapshot, so the next frame does not echo what UIKit itself set
   (`aChangeInsideACallTheHostMadeIsNotReportedAndTheSameChangeFromTheAppIs`, `aFrameThatShowsWhatUIKitSetReportsNothing`,
   `aRejectedEditIsReportedToTheHost`).
5. **Desktop cost:** `StateTable` gains two optional class references (`nil` unless a host or a joined selection exists) and
   `TextEditState` one optional range; `Frame`, `Handlers`, `Hitbox`, `TextInputTarget` and the environment fingerprint gain nothing. A
   window with no text host runs one optional check per hook and costs what it did (`aWindowWithoutATextHostCostsWhatItDid`,
   `aWindowThatDoesNotHostMakesNoRuntime`). `HeadlessPlatformWindow.Options.hostsTextInput` lets the harness be a host.
6. **Secure fields** offer UIKit no plaintext and no marked text (`aSecureFieldOffersNoPlaintextAndNoMarkedText`); divergence 1171 (no
   last-letter reveal).

**Rejected.** Drawing a frame inside each UIKit call (autocorrect makes three calls in one turn and each would take a drawable); public
`PlatformWindow` requirements (every conformer would carry them for nothing).

**Tests.** `TextInputSeamTests`, `TextInputDesktopCostTests`, `TextFieldClientTests`, `TextInputOffsets` through `offsetsAreUTF16AndEveryEditLandsOnGraphemes`.

## UT-B — one view, always the first responder of the focused text

**Class M.** Spec 3.2; lab arm `L7`.

**Decision.** `UIKitTextInputView` (a `UITextInput` with a `UITextInteraction`) is a subview of the host view, covers the focused text's
visible rectangle, draws no text, and stays first responder while any text is focused. A move of focus changes its **document**, inside
`textWillChange`/`selectionWillChange` and the `Did` pair (`L7`), so a block editor's Return does not drop the keyboard; focus going to
`nil` and back within one display tick does not resign. It answers hit tests only where its field is the topmost thing under the finger,
plus 22 points around a handle. Positions and ranges implement `isEqual` and `hash` (`L4`: without them UIKit underlined all text after
a correction). Its recognizers are limited to finger and pencil (`L10`), so a trackpad or mouse selects as on the Mac. The window makes
the view and the keyboard tracker with the first client.

**Rejected.** The host view adopting `UITextInput` (the recognizers would cover the window and every control's touches); one input view per
field (every move would change first responder and lazy rows would lose theirs); a `UITextView` overlay (a second text engine; the user's
decision).

**Tests.** `TextInputViewTests` (23, the recorded call sequences replayed), `aWindowMakesItsTrackerWithTheFirstTextFocusAndWakesTheCoreThroughIt`.

## UT-C — who draws what

**Class M.** Spec 3.3; lab arms `L1`, `L2`.

**Decision.** MetalUI draws the text, the selection fill (under the glyphs) and the marked-text underline. UIKit draws the caret, the
handles, the loupe, the edit menu and the correction highlight. MetalUI does not paint its own caret in the field the host has taken
(`hostDrawsCaret`; a joined client's members draw none of their own, `theJoinedClientsMembersDrawNoCaretOfTheirOwn`). The selection
interaction's highlight view is replaced by an empty view (`L2`: the handles and caret stay) because UIKit's highlight lies over the Metal
text. The caret and handles take the field's tint. The loupe magnifies the Metal text (`L1`).

## UT-D — edits: one path, and which keys reach `onKeyPress`

**Class D (divergence 1165).** Spec 3.4; probes `P4`, `P5`, `P11`, lab arms `L3`, `L5`.

**Decision.** Everything UIKit does becomes what a desktop key or input method does, through `Window.handleInput`, so bindings, undo,
`onKeyPress`, paste destinations and key bindings behave the same.

| UIKit | MetalUI |
|---|---|
| `insertText(s)` | `.textInput(s)` |
| `insertText("\n")` | a Return `keyDown`, then `keyUp` (`returnIsAKeyAndEachKindDoesWhatItDoes`) |
| `deleteBackward()` | a Backspace `keyDown`, then `keyUp`; L5's one-character selection is dropped first (`theDeleteSelectionIsDroppedBeforeTheKey`); at offset 0 the key is still sent (`aBackspaceAtOffsetZeroReachesOnKeyPress`); a selection that is not a caret's `i-1..<i` is deleted as a selection |
| `setMarkedText`, `unmarkText` | `.textComposition`; `.textInput` of the marked text on commit |
| `replace(range, text)` | one recorded edit, **one undo step** (`aCorrectionReplacesTheRangeAndIsOneUndoStep`) |
| `selectedTextRange =` | a selection write, published to a bound selection |
| Cut, Copy, Paste, Select All | the ⌘X, ⌘C, ⌘V, ⌘A key path (`theEditMenuRunsTheKeyPath`) |
| undo, redo | the ⌘Z, ⇧⌘Z key path through a bridging `UndoManager` (`UIKitTextUndoManager`) |

- **The software keyboard's Return and Backspace reach `onKeyPress`.** SwiftUI's do not (`P11`: no software key ever calls it, hardware
  keys do with `.down` then `.up`). Foil's editor splits and joins blocks there, and a second mechanism for the same keys would be
  worse. Divergence 1165.
- **Return** (`P4`, `P5`): a single-line field's Return, software or hardware, runs `onSubmit` once and ends editing unless the submit
  moved focus (and ends editing with no `onSubmit` too); `.submitLabel` changes only the key's label. A vertical `TextField`'s
  **software** Return inserts a line break, a **hardware** Return submits and resigns; a `TextEditor` breaks the line for both. The host
  marks a software Return (`isServingHost`) so the field's own mode decides (`aHostedVerticalFieldInsertsALineBreakOnReturn`,
  `aSoftwareReturnThroughTheClientBreaksALineInAVerticalFieldAndSubmitsNothing`, `aVerticalFieldsReturnDependsOnTheKey`).
- **An app that rejects or rewrites what was typed** (a controlled field) is seen at the next frame: the client compares text, selection
  and marked range with what UIKit last saw and reports a change.

**Tests.** `TextFieldClientTests` (17), `TextInputSeamTests`, `TextRevealTests` (the Return arms).

## UT-E — touch in text

**Class M** (the tap rule is class A against probe `P1`). Spec 3.5; probes `P1`, `P2`, `P3`, lab arm `L6`. Divergence 1167.

**Decision.**

1. **A finger never presses or drags text in the core on a hosting window.** A press on text is the host's until the lift; a lift within
   the slop focuses an unfocused field and puts the caret by `TextTapCaret`, the rule `P1` measured: a tap in a word's region goes to
   the word's **start** when `x <= b(ws+2) + 2.0 pt` (b the caret x of a boundary, ws the word's first offset), else to its **end**;
   a word of one or two letters starts at its start. A word's region runs from the middle of the space before it to the middle of the
   space after it. A focused field's caret and selection are UIKit's: the core sees the touch cancelled (`L6`). `P3`: a tap on anything
   outside a field leaves the focused one focused and the keyboard up; only another field takes focus.
2. **A drag that starts on text scrolls.** The enclosing scroller takes it as before. Text that scrolls itself (a `TextEditor`, a focused
   vertical `TextField`, a `CodeView`) is scrolled by the wheel events the field already takes, the content following the finger, then
   coasting with stage 1's deceleration and stopping at an end; a touch on a coasting text stops it and is no tap. **The wheel delta has
   the same sign as the finger's travel** (the plan said opposite; `ScrollChrome.wheelOffset` subtracts). A text with no room, and an
   unfocused vertical field, pass the drag to the page. No rubber band and no chaining to the page mid-gesture (divergence 1167).
3. **A long press in text is text's**: it opens no `.contextMenu` (`aLongPressInTextOpensNoMenuAndStillDoesOnAButton`).
4. A trackpad or mouse press, and a window with no host, are unchanged (`aMouseClickOnAHostedWindowIsStillMetalUIs`,
   `aWindowWithoutAHostSelectsByTouchAsBefore`).

**Not concluded.** `P2`: a double tap on a word chosen by coordinate is not stable across runs (the second tap's timing against the first
moving the caret); the stable arms (a double tap selects the word, a triple tap the line, a tap in a selection keeps it) are UIKit's own,
so the core does nothing.

**Tests.** `TextTouchTests` (13), `TextTapCaret` cases.

## UT-F — the hardware keyboard

**Class M** (class D for the repeat rate, divergence 1168). Spec 3.6; probe `P11`; lab arm `L9`.

**Decision.** While the text view is first responder, a key that types text goes to UIKit, which returns it as `insertText`: that brings
dead keys, input methods and repeat. Every other key, and every chord, goes to `handleKeyDown` first and to UIKit only if nothing claims
it. **While text is marked UIKit gets every key** (`markedTextSendsEveryKeyToUIKit`). The `.textInput` the host sends for an unclaimed
letter stays only for windows with no text focused. UIKit does not repeat a key the app claimed, so the editing keys (arrows, Backspace)
repeat on MetalUI's own timer, 0.4 s then every 0.05 s (`aClaimedArrowRepeatsAfterFourTenthsThenEveryFiftyMilliseconds`, approximated,
human check `IOST`), and any other key stops it (`onlyTheEditingKeysRepeatAndAnotherKeyStopsIt`, `aRepeatStopsWhenTheWindowStopsClaimingIt`).

**Tests.** `TextKeyRouterTests` (7, `theDecisionTable`).

## UT-G — the keyboard's traits

**Class A.** Spec 3.7; probe `P10`.

**Decision.** `keyboardType(_:)`, `submitLabel(_:)`, `textInputAutocapitalization(_:)`, `autocorrectionDisabled(_:)` and
`scrollDismissesKeyboard(_:)` under SwiftUI's names, each a custom environment key (the retained fingerprint keeps its 38 fields),
compiling on every platform and doing nothing where no keyboard is shown. `KeyboardType` is MetalUI's own enum with `UIKeyboardType`'s
case names (the core does not import UIKit). A trait no modifier wrote is `nil`: the platform's own. Defaults are the probe of SwiftUI's
own `UITextField`:

- a plain field **capitalizes sentences**; `.textInputAutocapitalization(nil)` is the platform's default, explicit and distinct
  (`aPlainFieldCapitalizesSentencesAndTheModifierOverridesIt`, `theNearestWriterWinsAndANilCapitalizationOverridesAnOuterOne`);
- `autocorrectionDisabled(true)` is "no" and **`autocorrectionDisabled(false)` is "yes", not the default**
  (`autocorrectionDisabledFalseIsNotTheDefault`); neither touches spell checking;
- a `SecureField` is secure entry and turns off spell checking, smart quotes, smart dashes, smart insert and delete and inline
  prediction (`aSecureFieldTurnsOffTheSmartTraits`); the capitalization and correction modifiers still apply on top; a `CodeView` is
  always plain (`aSecureFieldIsSecureAndACodeViewIsPlain`);
- `.characters` is all characters; a change while focused sends the traits again (`aChangeWhileFocusedSendsTraits`).
- `UIKitTextInputView` maps the five flags and the correction tri-state onto UIKit (`theSecureFlagsAndTheCorrectionTriStateMapOntoUIKit`).

**Not offered** (divergence 1170): `textContentType` and AutoFill, inline predictions, Writing Tools, Scribble into an unfocused field.

**Tests.** `TextInputTraitTests`, `TextInputTraitCompileTests`, `aTreeWithTheModifiersAsksTheSameElementRequestsAsOneWithout` (cost).

## UT-H — the keyboard as a safe area

**Class A** for the layout (probes `P6`, `P9`); class D for the steps (divergence 1166). Spec 3.8. Retires divergence 1161 and the keyboard
half of 1163.

**Decision.**

1. The platform reports the keyboard's overlap with the window from the bottom, sampled each tick while it moves (`L8`:
   `UIKitKeyboardTracker` reads a 1-point probe view pinned to the keyboard layout guide's **presentation layer**, from the announcement
   until model and presentation agree). While it exceeds the bottom inset the root layout's bottom line is `max(inset, keyboard)`,
   **never the sum** (`theKeyboardAndTheBottomInsetAreNotAdded`); the overlap rides a custom environment key stamped only while it
   exceeds the inset, so a desktop frame writes nothing and a window with no host ignores it.
2. `P6` (the stack ends at the keyboard's top and a bottom-pinned marker sits 40 points above it in every case; MetalUI's `541.3` against
   SwiftUI's `546` is the simulators' keyboard heights, 332.67 and 328): `ignoresSafeArea` takes the regions apart. **`.container` grows
   to the keyboard's line** (not under it), **`.keyboard` grows to the container's line** (the child still sees the 34-point inset),
   `.all` to the window's edge; with no keyboard every frame is as before (`theRegionsAreIgnoredApart`, `withoutAKeyboardTheRegionsAreAsBefore`,
   `theInsetsAScopeSeesFollowTheRegions`). `safeAreaInset` bars sit on the keyboard, scrollers draw under it (`aBottomBarSitsOnTheKeyboard`).
3. **Presentations** (`P9`): a sheet, popover, overlay and suggestion list are placed in the window less the keyboard, a tall sheet capped
   to the room (`aSheetIsCentredAboveTheKeyboard`). **The drawn alert is placed from the top and does not move** (`aDrawnAlertStaysWhereItWas`).
4. MetalUI re-lays the window out on each step of the animation (`theLayoutFollowsEveryStepOfTheKeyboard`); SwiftUI lays out once and
   animates the render (`P6`). The picture is the same; `onGeometryChange` hears one value per host sample. Divergence 1166.

**Rejected.** Animating from the notification's duration and curve (the curve, 7, is private and an interactive dismissal has none).

**Tests.** `KeyboardSafeAreaTests` (10), `KeyboardTrackerTests` (6).

## UT-I — reveal, Return and dismissal; trait defaults

**Class A** for the reveal's destination, Return and dismissal (probes `P4`, `P5`, `P7`, `P8`); class D for the constants and the pointer
(divergences 1169, 1173, 1174). Spec 3.9. Amends UT-G's defaults (probe `P10`, above).

**Decision.**

1. **Reveal.** After focus moves, after the caret moves and while the keyboard rises, the **innermost vertical scroller** around the
   focused text scrolls: a field already in view moves nothing (`P7`); a field above the viewport lands at the top; a field behind the
   keyboard lands **112 points above the keyboard's top** (`P7`: 242 of scroll put a 50-point row at 384..434, 546 - 112 = 434, the
   same in both runs; a `TextEditor` taller than the room keeps the **caret line** visible) in a 0.25 s ease-in-out glide (not measured,
   divergence 1173); at the end of the content it stops where the content ends. While the keyboard moves the offset follows it directly,
   with no glide. A finger on the scroller cancels it until the next edit or focus change. It reads the keyboard through the safe area,
   so a scroller that ignores the keyboard region reveals the same (`aRevealLandsOneHundredTwelveAboveTheKeyboardWhetherOrNotTheScrollerIgnoresIt`);
   a settled reveal draws no frame; an unhosted window reveals nothing.
2. **Return** is UT-D's; a single-line field ends editing after submit unless the submit moved focus (`endEditingAfterSubmit`); a `TextEditor`
   never does.
3. **`scrollDismissesKeyboard`** (`P8`, the four containers measured, iPhone only): `.never` nothing; `.immediately` ends editing when a
   touch drag begins; `.interactively` ends it when the finger **lifts over the keyboard** (UIKit's real tracking exists only for
   `UIScrollView.keyboardDismissMode`, divergence 1169); `.automatic` does nothing in a `ScrollView`, `List` and `Form` and is
   `.interactively` in a `TextEditor`. The decision is read from the scroller's last prepaint. **Touch drags only**: a pointer or trackpad
   scroll never dismisses (divergence 1174). The iPad's hide key ends editing.

**Tests.** `TextRevealTests` (20), `aScrollerDismissesTheKeyboardAsTheProbeSays`, `aTextEditorDismissesTheKeyboardAsTheProbeSays`.

## UT-J — selection across fields: the core

**Class M** (opt-in, MetalUI-only API on every platform). Spec 3.10; Foil's `docs/spikes/2026-11-28-block-stack-findings.md`.

**Decision.** `joinedTextSelection(_:source:)` and `joinedTextField(_:)`: one selection binding names a selection across the text fields
of a lazy stack, and an app-owned `JoinedTextSource` (how many fields, which comes where, the text of one, `replace(range, with:)`
returning the caret after it) orders and edits them. **The app owns the text, the undo history and what joining two blocks means.**

- The binding is the truth. After each frame the window puts the focus on the one member that shows the selection, else on the
  container, and each shown member draws its part (`TextEditState.joinedSelection`, written **compared and only where it changed**:
  `aPartIsWrittenOnlyToMembersWhoseDrawnPartChanged`). **Writing the binding moves the focus**, also to a field the same update created
  (`writingTheBindingToACaretFocusesThatMembersFieldAndSetsItsState`). The container also holds the focus while the caret's field is
  scrolled out of a lazy stack.
- A pointer drag, Shift-click, arrows, Shift-arrows (the x position kept), ⌘A, typing, Return, Backspace, cut, copy, paste and marked text
  across fields go through the container. A spanning edit is **one** `replace` call (`typingOverASpanningSelectionCallsReplaceOnceAndPutsTheCaretWhereItAnswers`);
  marked text over a spanning selection removes the range first, then composes in the caret's member
  (`markedTextOverASpanningSelectionRemovesTheRangeThenComposesInTheCaretsMember`); copy is the app's handler, else the members' text
  joined by line breaks.
- **Cost:** a window with no joined selection holds no registry and its fields record nothing; a keystroke at member 25 of 50 and
  member 2,500 of 5,000 add the same (`aKeystrokeAndAnArrowAddTheSameAtMember25Of50AndMember2500Of5000`; the noise bound is 250 allocations).

**Tests.** `JoinedTextTests` (25), `JoinedTextCostTests` (3); `BlockEditorDemoTests` (7) over a real model.

## UT-K — selection across fields: the UIKit client

**Class M, divergence 1172.** Spec 3.10, risk 2.

**Decision.** `JoinedTextClient` serves UIKit one document of the **shown members joined by `\n`**, so the handles and the loupe work across
blocks.

- Offsets are UTF-16 by a prefix sum over the shown run (`offsetsRunAcrossMembersInUTF16WithTheLineBreaksCounted`); a keystroke in a
  5,000-block page costs what it costs in a 50-block page (about 965 to 969 allocations per scroll step, flat from 50 to 5,000 members; the
  element requests equal).
- **The client is keyed by the container**, kind `.joined`, so moving between members does not make UIKit a new document
  (`movingBetweenMembersKeepsTheSameClient`). A selection end whose member is scrolled out is **clamped for UIKit and kept in the binding**
  unless UIKit moves that end (`aClampedEndIsNotWrittenBack`).
- **Positions are anchors `(member, offset)`**, never plain numbers, so a position UIKit holds across a scroll that changes the run
  resolves or is clamped and never points elsewhere (`aHeldAnchorResolvesAfterTheRunChanges`).
- An edit inside one member is that member's field client's own (autocorrect in one block is one undo step,
  `aCorrectionInOneMemberIsTheFieldsOwnEdit`); **an edit across members is one `source.replace`** (`anEditAcrossMembersIsOneSourceReplace`).
  Backspace at a member's start is the key, not a join (`aBackspaceAtTheStartOfAMemberIsTheKeyAndNotAJoin`; the app's `onKeyPress(.delete)`
  decides): over a spanning selection it is two binding writes. A composition over a spanning selection removes it and lands in the
  caret's member. Line movement crosses members at the starting x.
- **A hold of 0.1 s** on the host's text and selection notices while the run changes or text is marked, so a scrolling run reports once
  when it stops (`aScrollingRunReportsOnceWhenItStops`, `aRunChangeIsNotReportedWhileTextIsMarked`).
- **A handle held past the edge** scrolls every frame until the scroller cannot move, UIKit moves the handle back inside, another client
  call arrives, or a touch **ends or is cancelled** (`aHandleHeldBelowTheEdgeKeepsScrollingEveryFrame`, `aLiftedFingerStopsAHeldHandlesScroll`;
  two fingers: lifting the second stops it and moving the handle re-arms).

**Departures.** `owns(_:)` approximates the gap between members; undo, redo and select are `false` on a container selection.

**Tests.** `JoinedTextClientTests` (19).

## UT-L — the code view and the terminal

**Class M.** Spec 3.11.

**Decision.** `CodeTextClient` serves a `CodeView` over its `CodeEditSession`: UTF-16 offsets by the rope's own counts (a 5 MB buffer is
never read whole, `aFiveMegabyteBufferIsNeverReadWhole`), marked text where it is drawn, rectangles from the frame's plan with rows
outside it placed above or below the visible bounds, a correction as **one** undo step, a read-only view refusing edits, and a report of a
buffer edit the snapshot's text window cannot see (`aFarEditThatKeepsTheLengthIsReportedAndTheHostsOwnIsNot`). UIKit sees the primary
selection; the other carets stay MetalUI's. `ExternalTextClient` gives the terminal (`ExternalTextInput`) the keyboard and marked text only:
no document, no interaction, no autocorrect (`theTerminalCommitsAndComposes`).

**Tests.** `CodeTextClientTests` (9), `ExternalTextClientTests` (2).

## UT-M — the focused text element says it is editing

**Class M** (UIKit's own text views say the same). Found in Task 13 with XCUITest; spec section 4 provided the node, not this.

**Decision.** `UIKitAccessibilityElement` adds `UIAccessibilityTraitIsEditing` (`0x0020_0000`) to a text-entry or text-area element **only
while it is the tree's focused node**. XCUITest's `typeText` looks for the element with keyboard focus; before this trait it found none
and failed (stage 4's known issue in `docs/ios.md`). With it, `typeText` types into a MetalUI field. The terminal's element did not report
keyboard focus and `typeText` still failed there (closed by `UT-N`).

**Tests.** `theFocusedTextFieldCarriesTheEditingTrait`; mutations: `focused != nil` for the focused test (reddened), the insert removed
(reddened, Task 14).

## UT-N — a focused terminal is the tree's focus on a text host

**Class M.** Found by the stage 2 gap review: after `UT-M` `typeText` still failed into a `TerminalView`.

**Cause (measured).** The terminal's focus is held by its `.focusable()` layer, one level above the leaf that declares the text area node
(`TerminalBridge.terminalDeclareAccessibility`), so `focusedElement` named an id with no node and the builder published `tree.focused ==
nil`. The element had the `.textArea` trait, but `UT-M` adds the editing trait only to the tree's focused node. Probe: a headless
`TermRig` focused by a press, the node's id chain one component longer than the focus's.

**Decision.** `Window.adoptFocusedChildNode(into:)` runs after the tree is built and **only on a window that hosts text input** (`stateTable.textInput != nil`: iOS):
when the focused element has no node and **exactly one** node sits directly under it, that node is the tree's `focused` (with two or more, a dictionary's order would pick one and the focus would flip between builds, so none is adopted: `focused` stays nil, as before `UT-N`). A published focus is never
replaced; every other window (AppKit, SDL, an unhosted headless window) keeps `focused == nil` for a terminal as before, so desktop
behaviour is unchanged. `UT-M`'s trait and the bridge then follow with no iOS change: the terminal's element is editing while it has the
focus, and XCUITest's `typeText` types into it (the flows' loopback terminal, the iPhone Air and iPad (A16) runs). The terminal is not vended as the
`UITextInput` view (`vendedTextView` needs the client's element id to equal the node's; the terminal's client is `.external`, no document).
The cost is one `Bool` read per accessibility build on a window with no text host, and a scan of the nodes only while a text host's focus has no node.

**Tests.** `aFocusedTerminalIsTheTreesFocusOnATextHostOnly` (root, `TerminalAccessibilityTests`: hosted and unhosted, unfocused and
focused), `aFocusedTerminalCarriesTheEditingTrait` (`iOSBackendTests`, a real `UIKitWindow`), the flow `testTerminalLoopback` now types with
`typeText`. Mutations: the call removed (both tests red), the host guard removed (the unhosted arm of the root test red).

---

## Carried

1. **Styled text in an editable field** and **a public caret rectangle on `TextField`** (Foil's slash menu): spec 9; `TextInputClient` does not
   block either.
2. **Selectable `Text` by touch** (`.textSelection(.enabled)`): no touch selection.
3. **`textContentType`, AutoFill, inline predictions, Writing Tools, Scribble into an unfocused field**: divergence 1170.
4. **Unmeasured probe arms:** P1's CJK, emoji and unknown words, and its exact threshold against the `b(ws+2)+2.0` table (iPad flips from
   15 to 16 one tap later than iPhone); `P2`'s double tap by coordinate; a fling, a drag that begins on the keyboard, landscape and iPad
   for `P8`; the reveal's animation duration and a drag during it; `P9` on an iPad.
5. **The 0.25 s reveal glide, the 112-point margin's dependence on the keyboard's height, the 0.4 s and 0.05 s repeat, the 0.1 s hold:**
   approximations; human checks `IOST`.
6. **Joined text:** cross-start Backspace gives two binding writes; `owns(_:)` approximates the gap; autoscroll while a held finger stays
   still (sent to the Task 12 agent; the held handle scrolls every frame).
7. **The terminal on iOS:** no pty (`TerminalDemoSession` is `#if !os(iOS)`); the flows use a loopback terminal. Its element reports
   keyboard focus since `UT-N`, so `typeText` works there.
8. **The simulator cannot check:** marked text from a real Pinyin or Kana keyboard, dictation, a hardware keyboard's repeat, Scribble,
   the iPad's floating and split keyboards, the handles' feel; all in group `IOST`.
9. **Stage 4's Task 8 (`UV-F`, text navigation by character, word and line)** may now build on `TextInputClient.elementID`,
   `Window.textInputClient(for:)` and `UIKitWindow.textInputView`; it needs this stage's merge.
10. **A fast scroll with the keyboard up** posts no churn of notices (the hold) but was not measured against VoiceOver.
