# 530 — a tooltip for keyboard focus, opt-in (`feat/help-keyboard-focus`)

Date 2026-12-25, master `ffde1707`. Ruling `MN-AY`, class M, no divergence. Requested by Bismuth.

## Gap
`.help(_:)`'s tooltip is the pointer's (`MN-P`): a keyboard-only user cannot read it, and Bismuth's settings explanations live there.

## SwiftUI
`docs/probes/swiftui-help-keyboard-focus.swift`: no tooltip window for keyboard focus. The `fields` arm (a `TextField` with `.help` reached by Tab) is two identical runs, with a forced `NSToolTipPanel` seen before and after as the instrument's control. **The `.focusable()` arm has only one valid run** (the second never became the active app). `Button` and `Toggle` are not reached by Tab with Keyboard Navigation off (not changed), so are not measured. So the behaviour is MetalUI's own and opt-in.

## What landed
`ElementGroup.helpOnKeyboardFocus(_:)`: `MN-AY` is the rule. `ContextualAttachment` carries the anchor on an opted-in region (no `Hitbox` field), `TooltipTracker.keyboard` holds the pending or shown tooltip, `Window.moveFocusInTabOrder` is the one place that schedules it and `focusedElement`'s `didSet` hides it. The wait is kept out of `awaitsATimer`: the link ticks for it, as for a scroll phase's deadline, and draws nothing. `validateKeyboardTooltip` runs after each build and drops a tooltip whose element went, moved or changed its text.

## Tests
`HelpOnKeyboardFocusTests` and `HelpOnKeyboardFocusCostTests` (`MetalUITestingTests`, headless, portable).

## Mutations
Each was made alone or in one batch of mutations with distinct failures, on a clean tree, and reverted:

| mutation | reddened |
| --- | --- |
| `focusedElement`'s `didSet` keeps the tooltip | `eachHideTriggerHidesTheTooltip` (`focus(nil)`, `focus(other)`) |
| the pointer entering a help region keeps it | `pointerMovesKeepItUntilTheyEnterAHelpRegion` |
| no right-to-left mirroring | `theAnchorIsBelowTheElementAndFlips` |
| no deadline branch for the display link | `theWaitDrawsNoFrameAndTheShownWindowPausesTheLink` |
| the region copied without the opt-in | `withoutTheModifierOrUnderFalseTabShowsNothing`, `theNearestHelpAndTheNearestWriterDecide`, `focusThatDidNotComeByKeyboardShowsNothing` |
| input events keep it | `eachHideTriggerHidesTheTooltip`, `aHideTriggerDuringTheWaitCancelsIt` |
| `hideTooltip` keeps it | `eachHideTriggerHidesTheTooltip` (`resign`), `aHideTriggerDuringTheWaitCancelsIt` |
| no validation after a build | `aFocusedElementThatChangedHidesIt` |
| the wait in `awaitsATimer` | `theWaitDrawsNoFrameAndTheShownWindowPausesTheLink` |
| `focus(_:)` schedules it | `focusThatDidNotComeByKeyboardShowsNothing`, `eachHideTriggerHidesTheTooltip` (`focus(other)`) |
| `@FocusState` schedules it | `focusStateMovingFocusShowsNothing` |
| only opted-in regions compete for "nearest" | `theNearestHelpAndTheNearestWriterDecide` |
| no delay | `tabShowsTheFocusedControlsHelpAfterTheDelay`, `theWaitDrawsNoFrameAndTheShownWindowPausesTheLink` |
| `menuSession`'s `didSet` keeps it | `aMenuOrAlertOpenedByCodeHidesTheTooltip` (both menu arms) |

A test found one gap in the first version: a menu opened from code left the tooltip up (no input, and no frame follows a native menu's open).

## Cost
COST

## Found, not fixed
- **A pending hover tooltip draws a frame on every display-link tick** for its whole 1.0 s wait (`awaitsATimer`, `HT-Z`), though nothing on screen changes until it shows. Left as it is here.
- While a hosted native view is first responder, plain keys go to it and do not reach the window, so they do not hide a tooltip that view's element shows; a focus change still does.
- `.help` on a `.menu` Picker or a segment explains the pointer's segment, not the focused Picker, unless the Picker itself has `help`.
- A tooltip over an element scrolled wholly out of view when its delay runs out is not shown later.
- **A filtered test run recursed (cause unknown).** `swift test --skip-build --build-system native --no-parallel --filter 'HelpOnKeyboardFocus|TooltipTests|HelpProvider|theRedoneWorkFields|everyReader|everyStateWrite|everyFrameChannel|FocusState|FocusTraversal|Tab|Menu|Alert|Sheet'`, Swift 6.4.2 toolchain, macOS. The filter matches the exit test `SurfaceTargetTableTests.twoRequestsForOneSurfaceTrap` (`Tab` in `Table`), and its children ran the filtered suite again, one under another, about 740 deep, until killed. The same filter without `Menu|Alert|Sheet` had run to the end earlier the same day; those three words match no exit test.
