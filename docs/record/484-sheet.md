# 484 — `.sheet(isPresented:onDismiss:content:)` and `.sheet(item:onDismiss:content:)` (`SV-AU`..`SV-BC`)

Branch `feat/sheet`, from master `4694a3f5`. Bismuth (a local-LLM chat app) needed a modal sheet attached to its window and was
using a popover as a stopgap.

## Probe
`docs/probes/swiftui-sheet.swift` (SA-O; two identical runs, 82 lines; macOS 27.2). SwiftUI's sheet is a separate `NSWindow`
attached to the parent: content size at proposal 470 x nil, at least 100 x 80, centred in the parent frame, parent dimmed to
0.8 and blocked for mouse and key equivalents; a `.cancelAction` button takes Escape, otherwise `cancelOperation:` closes it
(not under `interactiveDismissDisabled()`); `onDismiss` runs after the binding is written; `item:` keeps the content's identity
and `@State` across items; first text field is first responder; `dismiss` works; sheets nest. **Unmeasured** (windows never key
headless): the physical Escape key reaching `cancelOperation:`, and Tab containment — human check `SHT1`.
**Escape does not close a sheet that has a cancel button except through that button, and a bare Escape key event did nothing in
the probe; the closing is the `cancelOperation:` command's.** MetalUI closes on Escape when there is no cancel button (what
AppKit's key binding gives) and runs the button when there is one.

## Design (decided against the precedent)
Drawn, not an `NSWindow` sheet: popovers and the colour panel are drawn presentation layers on every platform, a sheet's content
is an arbitrary element tree (state, focus, nested sheets), and SDL has no sheet. `PopoverKind.sheet` over
`AnchoredPresentation` (new `PresentationPlacement.sheet`, `SheetFrame`, `SheetPlacement`): an opaque whole-window hitbox below
the panel's, a 0.2 black wash, `OpenPopover.isModal/contentRoot/onDismiss`. `dispatchPopovers` consumes outside presses and
stops its pop loop at a modal entry; Escape passes to a `.cancelAction` shortcut or dismisses. `Window` restricts its
`lastFocusRegistry` to the topmost sheet's content (`FocusRegistry.restrict(toDescendantsOf:)`) so Tab, shortcuts, key
handlers and text input behind it are silent, and `reconcileSheets()` (after the frame, `LC-E`'s place) runs `onDismiss` and seats
focus on the first text field. `DismissAction` / `EnvironmentValues.dismiss` (new, public) and `AccessibilityRole.sheet` (new,
public; `AXSheet`, AccessKit `DIALOG`) via `AXRoleHint.sheet` and the `.isModal` trait.

## Tests (18: `SheetTests` 16 functions, `SheetCostTests` 1, `SheetCompileGuards` 1)
Cost: a window with no sheet, 6 element requests, idle 476 and after an unclaimed Escape and click 1741 allocations, master's
(`4694a3f5`, measured by the same bodies in a detached worktree); a mutation that restricts the registry unconditionally reads
481. Divergence 260 (259 is #503's: drawn, window-capped proposal, no `interactiveDismissDisabled`, a larger fixed content overflows
from the top-left corner). Focus: `OpenSheet.restoreTo` gives back the element focused at presentation (`SV-BC`).

## Mutations (each reverted; named tests reddened)
| # | Mutation | Reddened |
|---|---|---|
| 1 | `SheetPlacement.origin` x to 0 | `aSheetIsItsContentsSizeCentredInTheWindow`, `aSheetIsAtLeast100By80AndNeverStartsPastTheWindowsCorner` |
| 2 | `SheetFrame` drops the minimum | `aSheetIsAtLeast100By80AndNeverStartsPastTheWindowsCorner` |
| 3 | pop loop without `!top.isModal` (outside press dismisses) | `aSheetTakesEveryPressOutsideItAndKeepsItsOwn`, `aPressOutsideASheetIsConsumedByTheStage` |
| 4 | modal layer's hitbox removed | `theWindowBehindASheetIsNotHovered`, `aSheetTakesEveryPressOutsideItAndKeepsItsOwn` |
| 5 | stage's outside-press consumption removed | `aPressOutsideASheetIsConsumedByTheStage` |
| 6 | Escape ignores a `.cancelAction` shortcut | `escapeRunsTheCancelActionButtonInsteadOfClosingTheSheet` |
| 7 | no focus seat | `focusStartsInTheSheetAndTabStaysInIt`, `aPressOutsideASheetIsConsumedByTheStage` |
| 8 | `dismiss` is `DismissAction(nil)` | `theDismissActionClosesTheSheetThenRunsOnDismiss` |
| 9 | no `.isModal` trait | `aSheetPublishesASheetNodeAndIsolatesTheTree` |
| 10 | no `.sheet` role hint | `aSheetPublishesASheetNodeAndIsolatesTheTree` |
| 11 | no registry restriction | `theKeyboardIsTheSheetsWhileItIsUp`, `focusStartsInTheSheetAndTabStaysInIt` |
| 12 | `onDismiss` never run | `escapeClosesASheetWithNoCancelButton`, `escapeRunsTheCancelActionButtonInsteadOfClosingTheSheet`, `onDismissRunsOnceAfterTheSheetIsGone`, `theDismissActionClosesTheSheetThenRunsOnDismiss`, `aNewItemKeepsTheSheetAndItsState` |
| 13 | `item:` content named by the item's id | `aNewItemKeepsTheSheetAndItsState` |
| 14 | registry restriction run on every frame | `aWindowWithNoSheetCostsWhatMasterCosts` |
| 16 | no focus restore when a sheet closes | `focusIsGivenBackAfterASheetWithATextFieldCloses`, `focusIsGivenBackAfterASheetWithNoTextFieldCloses` |
| 16 | no focus restore when a sheet closes | `focusIsGivenBackAfterASheetWithNoTextFieldCloses` (the with-field case is also restored by the restoring scope, `KF-AM`, so it stays green) |
| 15 | the proposal-path `sheet(isPresented:)` overload removed | `theSheetSpellingsCompileFromAPlainImport` |

## Full run
7958 tests in 87 suites; failures only the SF-symbol size tests (12 issues, this machine, master's too) and
`theStackMeterMeasuresOnlyInsideAMeasurement` (full run only; passes alone here and on master). `swiftlint --strict` prints
nothing; both inventory scripts print nothing. Not built here: `Backends/SDL` (one `case .popover, .sheet:` added to a role switch).
