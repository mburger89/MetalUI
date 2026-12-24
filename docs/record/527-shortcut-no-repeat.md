# 527 — a shortcut that runs once per press (`feat/shortcut-no-repeat`)

Date 2026-12-24, master `60d17e26`, merged up onto records 523, 525 and 526 (master `4ee632c4`) (totals before the merge-up). Ruling `KF-AV`, class M, no divergence. Plexus: with a job queue, holding ⌘R adds one job per key repeat.

## SwiftUI
`docs/probes/swiftui-command-repeat.swift`: a held shortcut runs its action once per repeat (menu items, standard Undo, window buttons), and nothing turns that off. Not measured with a key window (screen locked) or hardware keys.

## What was built
`Button.keyboardShortcut(_:modifiers:repeats:)` and `keyboardShortcut(_:repeats:)`. The flag rides `ShortcutTarget` (in-window), `MenuNode` to `CommandShortcut` (the command stage, which the drawn menu bar uses too) and `PlatformMenuItem.ignoresKeyRepeat` (AppKit's menu). `Window.heldShortcut` claims the repeats of the press that ran ahead of every stage. `Handlers` gained nothing.

## Where a repeat is swallowed
| path | how |
|---|---|
| window (host view's `performKeyEquivalent`/`keyDown`, SDL's key events, headless) | `swallowsHeldShortcut` before the drawn alert and every key stage; else the two shortcut stages claim a repeat of a non-repeating match |
| hosted native view first responder | `dispatchNativeKeyEquivalent` asks the same first |
| AppKit's main menu (no window claimed) | `performCommand` drops a marked item's action while the current event is a repeating keyDown |
| drawn menu bar (SDL) | it adds no shortcut path (`SG-A` item 10): the window's stage |

## Cost
In a window of 33 shortcut buttons and one command item, `repeats: false` and `repeats: true` read the same, in one process: an idle frame and a press ask 100 element requests each, an idle frame allocates 10,270, a press's input dispatch 239 and the press with its frame 10,509 (the least of three fresh windows per arm; identical over 16 runs, with and without deterministic hashing). With one button the window read 484 to 488 idle and 659 to 663 a press from window to window, with the option or without, which no minimum settled; the larger window has no such spread. Ten swallowed repeats allocate 10 against 80 for ten key releases, draw no frame and evaluate no menu bar. A window not using the option asks its command table as before; the added work per key event is one test of an optional.

## Tests and mutations
`ShortcutRepeatTests` (15 functions, 16 cases). On the unfixed source (the overloads present and ignoring the flag) every behaviour test then written was red except the disabled item's, which pins unchanged behaviour (the held-Return alert test was added after; the cost test's pins were not yet set). Mutations, each reddening:

| mutation | red |
|---|---|
| command stage runs a repeat | `aWindowThatNeverSawThePressStillIgnoresItsRepeats` |
| button stage runs a repeat | `aWindowThatNeverSawThePressStillIgnoresItsRepeats` |
| no held-press check | five: removes-itself, disables-itself, held-Return alert, `onKeyPress`, swallowed-repeat cost |
| none on the hosted-view path | `aNativeKeyEquivalentsRepeatIsConsumed` |
| `performCommand` runs it | `theNativeMenuSwallowsANonRepeatingItemsRepeat` |
| the plain overload keeps the flag | `theLastShortcutWrittenDecidesWhetherItRepeats` |
| the held press never ends | `aButtonThatRemovesItselfStillOwnsItsRepeatsUntilAFreshPress` |
| the menu item unmarked | `theNativeMenuSwallowsANonRepeatingItemsRepeat` |
| the check after the drawn alert | `aHeldReturnDoesNotAnswerTheAlertItsActionPutUp` |
| one allocation per non-repeating button | `aNonRepeatingShortcutCostsNothingMore` (+33 idle and per press) |

## Full run
8313 tests (`FrameLoopTests`' 9 in their own process): red only `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` (this Mac's) and `aBarThatReadsNoFocusedValueResolvesNone`. The latter read 165 / 185 against its 166 / 186 pins, and passes at 166 / 186 on master's sources here: `PlatformMenuItem` and `MenuNode` grew by a flag and one array regrowth fewer happens. The pins were lowered.

## Not covered
Held text typed into a field the action focused (no ⌘ or ⌃; text input carries no repeat flag); a native `NSAlert`; a real held key on a key window (the AppKit tests post their own events).
