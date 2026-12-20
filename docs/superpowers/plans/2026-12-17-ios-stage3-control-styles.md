# iOS Stage 3 — iOS Control Styles — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On iOS and iPadOS, a control with no style written looks and measures as SwiftUI's does. On macOS, Linux and Windows nothing changes.

**Architecture:** `PlatformWindow.interfaceTraits` says whether a window is shown on a desktop or a touch device. `Window` stamps it into the root environment only on a touch device. Each control reads `environment.usesTouchStyles` once, where it resolves its style, and hands over to code in a new `Touch….swift` file. Menus become native `UIMenu`s through the existing `presentMenu` seam.

**Tech stack:** Swift 6.4, UIKit, Swift Testing, `TestWindow` on macOS, `Examples/iOSDemo` on the simulator.

**Spec:** `docs/superpowers/specs/2026-12-17-ios-stage3-control-styles.md`. Read §2 and the section your task names. Every number you need is there, with its probe.

Line numbers are those of `mobile` at `8826425a`. If a line has moved, find it by the quoted name.

## Task graph

```
Task 0  merge mobile (orchestrator)
   |
   +--- Task P  phone and override probes (no code; runs beside everything)
   |
Task 1  the seam (small)
   |
   +-- Task 2  text styles, Dynamic Type
   +-- Task 3  buttons, menu label
   +-- Task 4  list rows, disclosure group
   +-- Task 5  native menus ------------- Task 11 slider
   +-- Task 6  text field chrome
   +-- Task 7  popover (phone part needs Task P)
   +-- Task 8  toggle
   +-- Task 9  picker
   +-- Task 10 divider, stepper, colour well
   |
Task 12 closeout (after all)
```

- **Tasks 2 to 10 can all run at once**, each in its own worktree cut from `ios/control-styles` after Task 1. No two of them edit the same source file (see the table).
- With fewer than nine agents, start with 2, 4, 5 and 3: they matter most to Foil. Then 6, 7, 10, then 8 and 9.
- **Task 11 waits for Task 5**, because both edit `TouchInput.swift`.
- **Critical path:** 0, 1, 5, 11, 12.
- **Simulator "iPad (A16)"** is used by Tasks 1, 5, P and 12. Give it to one at a time. The other tasks need no simulator. Two devices have that name (iOS 27.2 and 27.3), as do two "iPhone 18 Pro"; pass the 27.3 one's UDID to `scripts/ios-ci.sh`. Shut it down after use.

## Files each task edits

| Task | New files | Existing files, smallest edit |
|---|---|---|
| 1 | `MetalUIPlatform/InterfaceTraits.swift`, `MetalUI/InterfaceTraitsEnvironment.swift`, `MetalUI/TouchPalette.swift`, the decisions doc | `Platform.swift` (two requirements, two defaults), `Window.swift` (a property, its initial read, its handler, one stamp line), `HeadlessPlatformWindow.swift` (an option, a simulate function), `TestWindow.swift` (one verb), `UIKitWindow.swift` (the property, the trait list) |
| 2 | `MetalUI/TouchTextStyles.swift` | `TextStyleResolution.swift` (one line in `resolveTextStyle`) |
| 3 | `MetalUI/TouchButtonStyle.swift` | `Button.swift` (the `.look` case of `requestLayout`, the fade in `paint`), `ButtonStyle.swift` (`.automatic`), `MenuIndicator.swift` (one getter) |
| 4 | `MetalUI/TouchListRows.swift` | `ListContent.swift` (`ListRowChrome`'s numbers through a value), `DisclosureGroup.swift` (a flag, a branch in `header`), `LazyTree.swift` (pass the flag) |
| 5 | `MetalUIUIKit/UIKitMenu.swift` | `Menus.swift` (two fields), `MenuContent.swift` (one field), `MenuSession.swift` (`number`, `MenuFlipAnchor`, the `PlatformMenu` made in `openContextMenu`), `TouchInput.swift` (the `.menu` case of a move), `UIKitWindow.swift` (delete the `presentMenu` stub), `UIKitServiceState.swift` (one property, one line in `dismissPresentation`), `UIKitHostView.swift` (one callback when the last touch ends) |
| 6 | none | `TextField.swift` (`resolvedStyle`, `chromeInsets`, the `paintFieldChrome` call), `ControlLook.swift` (`FieldChrome`, `paintFieldChrome`) |
| 7 | `MetalUI/TouchPopover.swift` | `Popover.swift` (the `.popover` arm of `layOutPopover`), `AnchoredPresentation.swift` (`paintPanel`, `PopoverPlacement`) |
| 8 | `MetalUI/TouchToggleStyle.swift` | `Toggle.swift` (the `.look` case of `requestLayout`, the fade), `ToggleStyle.swift` (`.automatic`) |
| 9 | `MetalUI/TouchPicker.swift` | `Picker.swift`, `PickerMenu.swift` |
| 10 | `MetalUI/TouchSmallControls.swift` | `SplitView.swift` (`hit`), `Stepper.swift`, `ColorPicker.swift` |
| 11 | none | `Slider.swift`, `Window.swift` (`dispatchValueTrack`), `TouchInput.swift` (`blocksScroll`) |
| 12 | a demo page | the documents |

**Other branches.** `ios/text-input` is likely to edit `TextField.swift`, `TextEditor.swift`, `UIKitHostView.swift` and `UIKitWindow.swift`; `ios/voiceover` edits `UIKitHostView.swift` and `UIKitWindow.swift`. So Task 6 stays inside the three places named, and Tasks 1 and 5 put everything they can in their own files.

## Global constraints

- **No desktop number moves.** No existing test may change a literal: element requests, allocations, `theRedoneWorkFieldsAddNothingToAnIdleFrame` (19,378 bytes), `Handlers` (480 bytes), the 38-field fingerprint, goldens. If one moves, your change is wrong; do not edit the test.
- **No `#if os(iOS)` in `Sources/MetalUI`.** Read `environment.usesTouchStyles`.
- **Each control task owes a desktop twin test:** the control in a window without touch traits asks the same element requests and allocates the same as before the change. Measure the literals on your base commit first, with `countAllocations` after five redraws, as `Tests/MetalUITests/SheetCostTests.swift` does.
- Every new test is reddened by a mutation that you then revert (`docs/practices/verifying-tests-can-fail.md`). The mutation is named in the test's comment.
- Rulings: Task 1 writes the decisions doc with one headed section per ruling. **Fill in only your own section.** Do not touch `docs/divergences.md`, `docs/rules/`, the record or `CLAUDE.md`: list in your section the divergences, rules and human checks you owe, and Task 12 places them.
- New public declarations need a `///` comment and a row in `docs/probes/closeout-inventory-map.tsv`. Only Tasks 1 and 5 add any.
- Before each commit: `swift build --build-system native --build-tests`, your filters with `--no-parallel`, and `swiftlint lint --strict --baseline .swiftlint-baseline.json` printing nothing. Tasks 1 and 5 also build `Backends/SDL`. The full suite runs once, in Task 12.
- Do not push, do not use `git stash`, and stop background processes you started.
- Commit messages end with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_0195iKYnVfr3fhm1D6HC47hR
  ```

## Review focus

1. **A desktop window is unchanged** in every control: the twin tests.
2. **An explicit style still wins on touch.** `.buttonStyle(.bordered)`, `.toggleStyle(.checkbox)`, `.textFieldStyle(.roundedBorder)` and custom styles are not replaced by the automatic one.
3. **A caller's own background, border and radius** on a button survive on touch.
4. **A native menu ends its session whatever closes it**: a choice, a tap outside, its button leaving the tree, the app going to the background. After it, the next tap works. Task 5.
5. **A list scrolls when the drag starts on a slider's track.** Task 11.

---

### Task 0: Merge `mobile` (orchestrator)

`ios/control-styles` was cut before master was merged into `mobile`. Merge `mobile` (at `8826425a` or later) into it, and check that `swift build --build-system native --build-tests` passes. Only documents should conflict.

### Task P: The remaining probes

No code and no dependency. It may run beside Task 1.

- [ ] Run `swiftui-ios-controls.swift` and `swiftui-ios-list-popover.swift` twice on "iPhone 18 Pro". Record in their headers what differs from the iPad: row height, insets, and arms `IOS-P1` to `P5`, which show what a popover becomes in compact width.
- [ ] New `docs/probes/swiftui-ios-popover-compact.swift`: on the phone, the presented sheet's frame, corner radius, detents and grabber for 120 by 60 and 300 by 900 content. Task 7 needs it.
- [ ] New `docs/probes/swiftui-ios-label-colours.swift`, reading drawn pixels as `IOS-K` does. Which colour wins for a button's label when `.foregroundStyle(.red)` is written on the label, on the button and on a container, for automatic, bordered and prominent? The same for `.font(.system(size: 13))` on a container round a `.mini` bordered button, and for `.tint` on a `Menu` and a menu `Picker`. Task 3 needs it.
- [ ] Each probe carries its findings and its output from two identical runs, as the committed ones do. Commit, and shut the simulators down.

### Task 1: The seam

**Files:** see the table.

**Provides** (everything else builds on these names):

```swift
// MetalUIPlatform/InterfaceTraits.swift
public struct PlatformInterfaceTraits: Equatable, Sendable {
    public enum Idiom: Sendable, Hashable { case desktop, touch }
    public enum TextSize: Sendable, Hashable, CaseIterable {
        case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge
        case accessibility1, accessibility2, accessibility3, accessibility4, accessibility5 }
    public var idiom: Idiom
    public var isHorizontallyCompact: Bool
    public var textSize: TextSize
    public init(idiom: Idiom = .desktop, isHorizontallyCompact: Bool = false, textSize: TextSize = .large)
    public static let desktop: PlatformInterfaceTraits
    public static let touch: PlatformInterfaceTraits      // an iPad at the default text size
}
// PlatformWindow (defaults: .desktop, and a setter that ignores its value)
var interfaceTraits: PlatformInterfaceTraits { get }
var onInterfaceTraitsChange: ((PlatformInterfaceTraits) -> Void)? { get set }

// MetalUI/InterfaceTraitsEnvironment.swift (internal)
struct InterfaceTraitsKey: EnvironmentKey { static let defaultValue = PlatformInterfaceTraits.desktop }
extension EnvironmentValues {
    var interfaceTraits: PlatformInterfaceTraits { get set }
    var usesTouchStyles: Bool { interfaceTraits.idiom == .touch }
    mutating func stampInterfaceTraits(_ traits: PlatformInterfaceTraits)   // the key, and dynamicTypeSize when it is .large
}

// MetalUI/TouchPalette.swift (internal): the table in spec §2.5
enum TouchPalette {
    static let controlFill, trackFill, sliderTrack, switchOff, switchOn, disabledLabel, selectedSegment, destructive: Color
    static func tintedFill(_ tint: Color) -> Color        // opacity 0.18
    /// A bordered control's padding and whether its label is the small one (spec §3.4); Tasks 3 and 8 share it.
    static func borderedMetrics(_ size: ControlSize) -> (horizontal: Float, vertical: Float, smallLabel: Bool)
}

// MetalUITesting
HeadlessPlatformWindow.Options(…, interfaceTraits: PlatformInterfaceTraits = .desktop)
HeadlessPlatformWindow.simulateInterfaceTraits(_:)      TestWindow.setInterfaceTraits(_:)
```

- [ ] Copy `scenePhase`'s path exactly: `Platform.swift:68-73` and `:883-890`, `Window.swift:264` (a guarded `didSet`), `:1136`, `:1206`, and one line after `:2532`: `if interfaceTraits != .desktop { rootEnvironment.stampInterfaceTraits(interfaceTraits) }`.
- [ ] `UIKitWindow`: idiom `.touch`; compact from `traitCollection.horizontalSizeClass`; text size from `preferredContentSizeCategory`. Add `UITraitHorizontalSizeClass` and `UITraitPreferredContentSizeCategory` to the list in `observeTraits()` (`:44-52`) and report a change.
- [ ] Create `docs/superpowers/2026-12-17-ios-control-styles-decisions.md` with `UC-A` (the seam) and `UC-B` (colours) written, and empty headed sections `UC-C` to `UC-L` (spec §3 gives each its letter).

**Tests** (`Tests/MetalUITestingTests/InterfaceTraitsTests.swift`):

| Test | Mutation that reddens it |
|---|---|
| `aDesktopWindowHasDesktopTraits` | the key's default is `.touch` |
| `touchTraitsReachTheEnvironment` | drop the stamp line |
| `aTraitChangeRedrawsOnceAndARepeatDoesNot` | drop the `didSet` guard |
| `theSystemTextSizeIsTheDynamicTypeSizeUnlessTheAppSetOne` | stamp it always |
| `theStampReachesARetainedSubtree`: a trait change rebuilds an `.equatable()` component | `setCustom` with a constant reading |
| `aDesktopFrameCostsWhatItDid`: requests, allocations and frame bytes of a ten-control window | stamp without the condition |

In `iOSBackendTests`: `theWindowReportsTouchTraits`, `aSizeClassChangeIsReported`, `aTextSizeChangeIsReported` (through `traitOverrides`).

**Verify:** the filters, `cd Backends/SDL && swift build`, and `IOS_SIMULATOR=<udid> scripts/ios-ci.sh`.

### Task 2: Text styles and Dynamic Type (`UC-C`, spec §3.1)

**Needs:** Task 1. **Provides:** `func touchFont(_ font: Font, in environment: EnvironmentValues) -> Font`.

- [ ] `TouchTextStyles.swift`: the 12 by 11 table of `IOS-F1` as one flat static array; a lookup must not allocate.
- [ ] `touchFont` turns `.textStyle(s)` into a system font of the table's size, keeping design, weight and italic, with `.semibold` for a `.headline` that names no weight (`caption2` is regular). Other bases come back unchanged.
- [ ] In `resolveTextStyle`, after `font` is chosen: on touch, the default font is `.body` whatever the `controlSize`, and the result goes through `touchFont`.

**Tests** (`TouchTextStyleTests.swift`): `everyStyleAtEverySizeIsTheMeasuredTable` (132 values written out; mutation: swap two columns); `theDefaultFontIsBodyAtEveryControlSize` (mutation: call `defaultFont`); `anExplicitSizeDoesNotScale`; `aHeadlineIsSemiboldAndItsOwnWeightWins`; `aSymbolFollowsTheTextStyle`; `aTextSizeChangeRelaysOutRetainedText`; `theDesktopTableIsUntouched` (`FontTests` stays green, and a desktop window ignores `dynamicTypeSize`); the cost twin.

**Owes:** retire divergence 1162; 1176, 1177. Text drawn with `EnvironmentValues()` (`MenuPanel.swift:73`, `AlertPanel.swift:54`) keeps the desktop font. Say so in the ruling: both are native on iOS.

### Task 3: Buttons (`UC-F`, spec §3.4)

**Needs:** Task 1. Task P's label colours are in: spec §3.4 has the rules (nearest writer wins; role, tint, disabled).
**Provides:** `struct TouchButtonStyle: ButtonStyle { let look: ButtonLook }`, internal, also used by `Menu`, `PasteButton` and `PickerMenuButton`, which are built on `Button`.

- [ ] `ButtonLook` gains `.automatic`. `DefaultButtonStyle.look` and `ResolvedButtonStyle.automatic` become it. Give it `.bordered`'s answers in the enum's properties, so that a reader that does not resolve it is still right.
- [ ] `Button.requestLayout`, `.look(let look)` case: on touch, unless the look is glass, `return requestCustomLayout(id, style: TouchButtonStyle(look: look == .automatic ? .borderless : look), environment: environment, pass: &pass)`; else resolve `.automatic` to `.bordered` and go on as today.
- [ ] `TouchButtonStyle.makeBody`: the padding and label font from `TouchPalette.borderedMetrics`, the fill, the shape through `buttonBorderShape` (capsule when automatic), the label colour by role, look and `isEnabled`. The caller's decoration is already outside it (`layOutCustom`, `Button.swift:252`).
- [ ] `paint`'s custom arm fades a disabled button by half. On touch it must not, for a `TouchButtonStyle` only; a caller's custom style still fades.
- [ ] `menuIndicatorText` is empty on touch.

**Tests** (`TouchButtonTests.swift`): `anAutomaticButtonIsItsLabel` (its size is the label's; mutation: resolve to `.bordered`); `theBorderedSizesAreMeasured` for five control sizes (41.5 by 20.5 of label plus the padding; compare the padding, not the text's own width); `theShapeIsACapsuleUnlessTold`; `aDestructiveButtonIsRedAndAPlainOneIsNot`, with the prominent one's fill red and label white; `theNearestForegroundStyleWins` over label, button and container, over a tint and a role; `aDisabledExplicitColourKeepsOrDims` (automatic full, bordered and prominent 0.75); `aCallersFontKeepsThePadding`; `aTintColoursTheFillAndTheLabel`; `aDisabledButtonKeepsItsFillAndDoesNotFade`; `anExplicitStyleWins`; `aCallersBackgroundSurvives`; `aTapPressesAndFires`, `spaceAndReturnStillActivate`, `theShortcutStillFires` (the custom path keeps the handlers); `aMenuLabelHasNoIndicator`; the cost twin, with a button of every look.

**Owes:** 1175 (with Task 1), 1179 and its human check.

### Task 4: List rows and disclosure groups (`UC-E`, spec §3.3)

**Needs:** Task 1. **Provides:** `struct ListRowMetrics { static let desktop, touch }`.

- [ ] `ListRowMetrics` holds `rowHeight, topInset, indentPerLevel, hierarchicalLeading, flatLeading, chevronCell, highlightInset, highlightRadius, isChevronTrailing`. `ListRowChrome`'s static numbers become `.desktop`. `topInset` stays 10 on both.
- [ ] The engine reads the environment once, in `ListContentEngine.requestLayout` (`ListContent.swift:283`), and captures the value in its closures. `whileActive` also sets it, so `listHeader` can read it.
- [ ] `listHeader` on touch: label, `Spacer`, then a chevron in a 44-point cell. A press on the cell toggles; with no selection, a press on the whole row does. The chevron stays the disclosure control that accessibility sees.
- [ ] Standalone groups: `DisclosureGroupBody` gains `var isTouch = false`, set in `DisclosureGroup.requestGroupLayout` and in `lazyTreeFlattenBody` (`LazyTree.swift:253`), both of which have the pass. `DisclosureSlot.ordinal` is found by name, so a new property does not move it; pin that.

**Tests** (`TouchListTests.swift`): `rowsAre52AndLabelsIndentBy20` (x 32, 52, 72; mutation: the desktop indent); `theSelectionIsACapsuleInset16`; `aTapOnTheChevronTogglesAndOnTheRowSelects`; `aTapOnAGroupRowWithNoSelectionToggles`; `aRowGrowsWithItsText`; `theChevronIsTrailingUnderRightToLeftToo` (it mirrors); `aStandaloneGroupFillsTheWidthWithItsChevronAtTheEnd`; `aGroupKeepsItsStateAndItsIdsOnTouch`; `aRetainedRowIsRebuiltWhenTheTraitsChange`; the cost twin, with 100 rows and a scroll step.

### Task 5: Native menus (`UC-D`, spec §3.2)

**Needs:** Task 1 (merged first, since both edit `UIKitWindow.swift`).

```swift
// Menus.swift
PlatformMenu.anchorWidth: Float?          // the pull-down button's width; nil for a menu at a point
PlatformMenuItem.isDestructive: Bool      // default false; only UIKit draws it
// MenuContent.swift: MenuNode.isDestructive, from Button.role == .destructive
// UIKitMenu.swift
extension UIKitWindow { func presentMenu(_ menu: PlatformMenu, at position: Point<Pixels>) -> Bool }
final class UIKitMenuAnchor: UIButton      // willDisplay and willEnd overrides, as in docs/probes/uikit-ios-menu.swift
func makeUIMenu(_ menu: PlatformMenu, choose: @escaping (Int) -> Void) -> UIMenu   // pure, so it can be tested
```

- [ ] `makeUIMenu`: separators split the items into `.displayInline` groups; submenus nest; `isOn`, `isEnabled`, `image` (an SF Symbol, with its tint), `accessibilityIdentifier`, and `help` as `subtitle` are carried. A `standardAction` item is disabled, as iOS has no such commands.
- [ ] `presentMenu`: the anchor is `(position.x, anchorTop, anchorWidth, position.y - anchorTop)`, or 1 by 1 at the point. It is added to the host view hidden and taking no touches, with `.fixed` order, and opened with `performPrimaryAction()`. Answer `true`.
- [ ] The outcome: a choice answers `.menuAction` with the item's id. `willEnd` with no choice answers it with `nil`, after a choice has had its turn to arrive, and never both. Remove the anchor. Deliver through the run loop as `answerPresentation` does.
- [ ] A menu that has not displayed when the last touch ends is presented once more then. If it does not display the second time, answer `nil`, so the session cannot stay open for ever.
- [ ] `dismissPresentation(token:)` and a scene going to the background close it. `PullDownMenu.swift:170` calls it with the **menu's** token, which is counted apart from alerts' and dialogs' tokens: keep the open menu in its own property, and look there first.
- [ ] A dismissal asked for by the core is still answered by nothing (`isSuppressed`'s rule).
- [ ] A light `UIImpactFeedbackGenerator` tap when a context menu opens during a touch.
- [ ] `TouchInput.swift`, a move in state `.menu`: do nothing when `menuSession?.isNative == true`. The lift still sends `.rightMouseUp`, which clears `menuClaimsRelease`.

**Tests, macOS** (`TouchMenuTests.swift`; headless windows present natively by default and record the menu): `aPullDownSendsItsButtonsWidth`; `aContextMenuHasNoAnchorWidth`; `aDestructiveButtonIsMarked`, with the AppKit and drawn menus unchanged; `aLongPressOpensOneNativeMenuAndTheLiftClicksNothing`; `afterADismissalTheNextTapWorks` (mutation: leave the touch session in `.menu`); `aFingerMovingUnderANativeMenuSendsNoMove`.

**Tests, simulator** (`UIKitMenuTests.swift`): the pure `makeUIMenu` (groups, nesting, state, destructive, order); `presentingDisplaysAMenu`; `aChoiceAnswersOnceWithItsItem`; `aDismissalAnswersNil`; `removingTheWindowAnswersNil`; `dismissPresentationSuppressesTheAnswer`; `aMenuThatDoesNotDisplayAnswersNil`.

**Verify:** SDL builds; `scripts/ios-ci.sh`; on the simulator, the menus demo (`METALUI_MENUS_DEMO=1`) opens a menu. **Human check:** long-press a row and keep the finger down; the menu should appear under it.

**Owes:** 1178, which replaces 1156.

### Task 6: Text field chrome (`UC-G`, spec §3.5)

**Needs:** Task 1. Stage 2 edits `TextField.swift` too: touch only the three places named.

- [ ] `TextField.resolvedStyle(in:)` (`:322`): on touch, `.automatic` becomes `.plain`.
- [ ] `chromeInsets(in:)` (`:328`): on touch, a bordered style is `(7, 6.75)` at every control size.
- [ ] `paintFieldChrome` reads the environment for the radius (5), the border (0.5 wide, colour from `IOS-K13`) and leaves out the ring on touch. `FieldChrome.cornerRadius` stays the desktop's.
- [ ] Follow every caller of `resolvedStyle`: a plain field also draws disabled text differently (`TextField.swift:596`).

**Tests** (`TouchTextFieldTests.swift`): `anAutomaticFieldHasNoChromeAndNoInsets`; `aRoundedBorderFieldIs34TallAtBody`; `itsRadiusIsFiveAndItsTextIsInsetSeven`; `aFocusedFieldDrawsNoRing`, where a desktop one does; `aSecureFieldMatches`; `aVerticalFieldGrowsWithoutChrome`; `aCallersBorderSurvives`; `aTapAtTheDrawnTextPutsTheCaretThere`; the cost twin.

**Owes:** 1180, 1181.

### Task 7: Popovers (`UC-I`, spec §3.7)

**Needs:** Task 1. Task P's compact numbers are in spec §3.7. Do the iPad part first.

- [ ] `PopoverLook { radius, padding, minimumHeight, gap, margin, arrow: Float }` in the new file, with `.desktop` (the current constants) and `.touch` (34, 0, 68, 13, 20, 13). `layOutPopover` chooses it; `AnchoredPresentation` and `PopoverPlacement` carry it.
- [ ] Placement on touch: the size is limited to the room on the chosen side, after the flip rule, instead of being clamped over the anchor. Use the safe area's bottom inset for the margin there.
- [ ] The arrow: a triangle 13 tall and 26 wide with a rounded tip, its tip on the anchor's edge at the anchor's centre, kept clear of the corners when the panel has been pushed sideways. Fill the panel and arrow under one shadow, so no seam shows. All four edges.
- [ ] Compact width: the page sheet of spec §3.7, from the top safe inset to the bottom of the window whatever the content's size, the content centred at its own size. It closes by a tap outside, as the popover does, so keep `isModal` false, and by a downward drag (spec §3.7), which goes through the touch routing that scrollers use, so a scroller in the content keeps its drag.

**Tests** (`TouchPopoverTests.swift`): `theArrowTouchesTheAnchorOnEachEdge`; `aShortPopoverIs68Tall`; `aTallPopoverStopsAtTheAnchor` (mutation: the desktop clamp); `thePanelNearAnEdgeKeepsItsArrowOnTheAnchor`; `aTapOutsideClosesItAndATapOnTheArrowDoesNot`; `aCompactPopoverIsAPageSheet` (the same frame for 120 by 60 and 300 by 900 content, the content centred); `draggingTheSheetDownClosesItAndAShortDragSpringsBack`; `aScrollerInTheSheetKeepsItsDrag`; `unfoldingTurnsTheSheetIntoAPopover`, with the content's state kept; the cost twin, open and closed.

**Owes:** 1182.

### Task 8: Toggle (`UC-J`, spec §3.8)

**Needs:** Task 1. **Provides:** `TouchSwitchStyle`, `TouchButtonToggleStyle` (internal `ToggleStyle`s).

- [ ] `ToggleLook` gains `.automatic`; `DefaultToggleStyle.look` and `ResolvedToggleStyle.automatic` become it.
- [ ] `Toggle.requestLayout`, `.look` case: on touch, `.automatic` and `.switch` go to `requestCustomLayout(id, style: TouchSwitchStyle(), …)`, `.button` to `TouchButtonToggleStyle()`, `.checkbox` stays. On the desktop, `.automatic` is `.checkbox`.
- [ ] `TouchSwitchStyle.makeBody`: the label, a gap of at least 8, and a switch element (a leaf of 61 by 28 that paints the track and knob), as wide as the offer. Under `labelsHidden` only the switch. The knob reuses `Toggle.knobSpring` and `animatedNumbers`, as `paintKnob` does.
- [ ] `requestCustomLayout` composes its handlers without `labelHidden`, so a hidden label would lose its accessibility label: pass it for these styles. The fade covers the switch only.

**Tests** (`TouchToggleTests.swift`): `anAutomaticToggleIsASwitchAtTheTrailingEdge` (mutation: resolve to the checkbox); `theKnobSlidesAndSettles`; `aTapOnTheLabelFlipsIt`; `theTintColoursTheTrack`; `aHiddenLabelIsStillRead`; `aDisabledToggleKeepsItsLabel`; `theButtonStyleFillsOnlyWhenOn`; `anExplicitCheckboxStays`; `theSwitchMirrorsUnderRightToLeft`; `aToggleInAMenuIsUnchanged`; the cost twin, for the three looks.

### Task 9: Picker (`UC-K`, spec §3.9)

**Needs:** Task 1. The menu picker's button is right only once Task 3 is merged; test its title and chevron here and its colour in Task 12.

- [ ] `struct SegmentMetrics { height, inset, trackRadius, thumbRadius: Float; labelSize: Double? }` with `.desktop` (24, 0, 6, 5, nil; check them against `segmentRadii`, `Picker.swift:209`) and touch values. The control is 31 tall in layout; the track is drawn 32. `PickerScope` carries it; `segmentHeight` and `segmentRadii` read it. On touch the track is `trackFill`, the thumb `selectedSegment` with no border, and the selected label is medium.
- [ ] The greedy width: `PickerTitleLayout` and the option row give the control the whole offer on touch.
- [ ] Menu picker on touch: no title row, with the title kept as the accessibility label; a double chevron, drawn in the space after the selected title.

**Tests** (`TouchPickerTests.swift`): `aSegmentedPickerIs31TallAndFillsTheWidth`; `theThumbIsInsetTwo`; `theSelectedLabelIsMedium`; `aTapSelectsASegment`; `segmentedPickerShapeStillWins`; `aMenuPickerShowsItsValueAndNoTitle`; `itsTitleIsStillRead`; `choosingFromTheNativeMenuWrites`; the cost twin, for both styles.

### Task 10: Divider, stepper, colour well (`UC-H`, part of `UC-L`)

**Needs:** Task 1.

- [ ] `SplitDivider` takes its hit extent as a value: 6, or 20 on touch. The split view reads the environment where it reads `splitDividerStyle`. `splitViewDivider(thickness:)` still widens it.
- [ ] `Stepper` on touch: the same boxes with other styles, so its public `Layout` type does not change. The control is a 94 by 32 `rowReverse` (the increment is the first child), the halves 47 wide, a hairline between them, `trackFill`, a capsule. The label leads and the control trails. A direction that cannot step draws its mark in `disabledLabel`, which needs to know the bound; if that needs a new stored property, leave it out and list it.
- [ ] `ColorWell` on touch: 36 by 36, a 3-point ring of hues and a 26-point swatch; in compact width 28 by 28 and an 18-point swatch.

**Tests** (`TouchSmallControlsTests.swift`): `aDividerIsTakenTenPointsAway` and not eleven; `aRowBesideTheDividerStillTakesItsTap`; `aStepperIs94By32WithMinusFirst`; `tappingEachHalfSteps`; `theColourWellIs36RoundAnd28InCompactWidth`; `itStillOpensThePanel`; the cost twins.

**Owes:** 1183.

### Task 11: Slider (part of `UC-L`)

**Needs:** Tasks 1 and 5.

- [ ] `ValueTrackTarget` gains `var thumbOnly = false`. Declare it after `step`, where it sits in padding: `Handlers` must stay at 480 bytes.
- [ ] `Slider` on touch: 31 tall, the thumb 37 wide, the new drawing, `thumbOnly: true`.
- [ ] `func takesPress(atWindowX x: Double, value: Double) -> Bool` on the target: within 22 points of the thumb's centre, or anywhere when not `thumbOnly`. The target needs the value for this: pass a closure only if the size allows it, or store the thumb's centre.
- [ ] `dispatchValueTrack`: a press that is not taken returns `false`. A press that is taken on touch begins the edit, writes nothing and remembers the distance to the thumb's centre; a drag writes the value under the finger less that distance.
- [ ] `TouchInput.swift:237`: `blocksScroll` only when the press is taken.

**Tests** (`TouchSliderTests.swift`): `aPressOnTheTrackDoesNothing`; `aPressOnTheThumbDoesNotMoveIt`; `theThumbKeepsItsDistanceToTheFinger`; `aDragOnTheTrackScrollsTheList` (mutation: `blocksScroll` from `valueTrack` alone); `theEditCallbacksPairUp`; `aStepSnaps`; `handlersKeepTheirSize`; `aDesktopPressStillJumps`; the cost twin.

### Task 12: Closeout

**Needs:** all the others, merged.

- [ ] A demo page, `METALUI_TOUCH_CONTROLS_DEMO=1`, with the same controls in the same order as the gallery's `controls` page.
- [ ] Screenshots of it beside the gallery (`docs/probes/ios/screenshot-probe.sh`), light and dark, on iPad (A16). Fix what differs or list it as a divergence.
- [ ] `touchStylesNeverReachADesktopWindow`: the demo page in a desktop window against its rectangles before this stage.
- [ ] Documents, from each task's section: divergences 1175 to 1184 and any new ones up to 1194, the label and prefix lists, the rules shards (one or two sentences each), `docs/verification/human-checks.md`'s group `IOS3`, `docs/ios.md`, `docs/migration.md` (the two defaulted `PlatformWindow` requirements, the new menu fields), the inventory, record 521, and the Counts line in `CLAUDE.md`, then `cp CLAUDE.md AGENTS.md`.
- [ ] The full suite (`swift test --build-system native --no-parallel`), `METALUI_VERIFY_RETAINED=1` over the list, button, toggle and popover suites, `Backends/SDL`, `scripts/ios-ci.sh`, swiftlint, and the two inventory scripts.
- [ ] Shut the simulators down.

**Human checks:** pressed buttons beside SwiftUI's; a menu under a held finger, and its haptic; dragging a slider's thumb and a split divider; the whole page at the largest accessibility text size.
