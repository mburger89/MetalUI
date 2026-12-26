# 530 — a tooltip for keyboard focus, opt-in (`feat/help-keyboard-focus`)

Date 2026-12-25, master `ffde1707`. Ruling `MN-AY`, class M, no divergence. Requested by Bismuth.

## Gap
`.help(_:)`'s tooltip is the pointer's (`MN-P`): a keyboard-only user cannot read it, and Bismuth's settings explanations live there.

## SwiftUI
`docs/probes/swiftui-help-keyboard-focus.swift`: no tooltip window for keyboard focus. The `fields` arm (a `TextField` with `.help` reached by Tab) is two identical runs, with a forced `NSToolTipPanel` seen before and after as the instrument's control. **The `.focusable()` arm has only one valid run** (the second never became the active app). `Button` and `Toggle` are not reached by Tab with Keyboard Navigation off (not changed), so are not measured. So the behaviour is MetalUI's own and opt-in.

## What landed
`ElementGroup.helpOnKeyboardFocus(_:)`: `MN-AY` is the rule. `ContextualAttachment` carries the anchor on an opted-in region (no `Hitbox` field), `TooltipTracker.keyboard` holds the pending or shown tooltip, `Window.moveFocusInTabOrder` is the one place that schedules it and `focusedElement`'s `didSet` hides it. The wait is kept out of `awaitsATimer`: the link ticks for it, as for a scroll phase's deadline, and draws nothing. `validateKeyboardTooltip` runs after each build and drops a tooltip whose element went, moved or changed its text.

## Merged with record 534 (`RK-AW`)
A help region now moves with its retained row. The first version stored the region's window rect in the attachment at registration and read it inside a render effect, so by reading the code a row moved by replay under one would have shown it at the old place (outside effects the moved hitbox's own rect was already read). The moved-row test writes the expected window position out (y 76, scaled 81.6), since comparing only with a fresh window did not catch a wrong mapping. **The stale place was not reproduced**: with the old code the moved-row test's scaled arm also showed the tooltip at the right place (under the effect the rows were requested again, which registers them afresh). No window position is stored now: the anchor is read from the current hitbox at show time, mapped out through its effect's transform when it has one. That is exact after any move, and `RK-AW`'s premise (help holds no window position) holds again. A shown tooltip is still hidden when its element moves, so a streamed delta that moves the focused row hides it.

## Tests
`HelpOnKeyboardFocusTests`, `HelpOnKeyboardFocusMovedTests` and `HelpOnKeyboardFocusCostTests` (`MetalUITestingTests`, headless, portable; the allocation arm runs on Apple platforms).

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
| the region's transform ignored at show time | `theTooltipFollowsARowThatMovedByReplay` (scaled arm: the written-out window position, y 81.6) |
| the opt-in's copy made twice | `HelpOnKeyboardFocusCostTests` (both opted-in allocation bounds) |

A test found one gap in the first version: a menu opened from code left the tooltip up (no input, and no frame follows a native menu's open).

## Cost
Twelve buttons with `.help`, debug build, `SWIFT_DETERMINISTIC_HASHING=1`, idle redraw / a cycle of twelve Tabs; allocations are this Mac's and are compared in one process.

| tree | element requests | allocations |
| --- | --- | --- |
| master `ffde1707` | 37 / 37 | 5279 / 65138 |
| branch, no modifier | 37 / 37 | 5279 / 65138 |
| branch, opted in | 37 / 37 | 5300 / 66038 |

Opting in is bounded too, over the tree without the modifier in the same process: at most +21 idle and +900 across the twelve Tabs. The copy at registration stays because `.help` builds its attachment when the modifier is applied to the value, before any environment exists.

The control the test compares with (`help { _ in }` and `accessibilityHint`) read 5303 / 65426. A first version's `contains(where:)` over the hitboxes cost 48 allocations a Tab cycle in a debug build; the scan is by index. `theRedoneWorkFieldsAddNothingToAnIdleFrame` reads lower than its pin on this Mac with these sources (215 against 222), as on master.

## Found, not fixed
- **A pending hover tooltip draws a frame on every display-link tick** for its whole 1.0 s wait (`awaitsATimer`, `HT-Z`), though nothing on screen changes until it shows. Left as it is here.
- While a hosted native view is first responder, plain keys go to it and do not reach the window, so they do not hide a tooltip that view's element shows; a focus change still does.
- `.help` on a `.menu` Picker or a segment explains the pointer's segment, not the focused Picker, unless the Picker itself has `help`.
- A tooltip over an element scrolled wholly out of view when its delay runs out is not shown later.
- **A filtered test run recursed (cause unknown).** `swift test --skip-build --build-system native --no-parallel --filter 'HelpOnKeyboardFocus|TooltipTests|HelpProvider|theRedoneWorkFields|everyReader|everyStateWrite|everyFrameChannel|FocusState|FocusTraversal|Tab|Menu|Alert|Sheet'`, Swift 6.4.2 toolchain, macOS. The filter matches the exit test `SurfaceTargetTableTests.twoRequestsForOneSurfaceTrap` (`Tab` in `Table`), and its children ran the filtered suite again, one under another, about 740 deep, until killed. The same filter without `Menu|Alert|Sheet` had run to the end earlier the same day; those three words match no exit test.
