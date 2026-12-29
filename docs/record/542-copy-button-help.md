# 542 — the Markdown copy button has help, and its feedback timer draws no frames (`BM-U`)

Branch `feat/code-copy-feedback`, on master `989d2ee2`, merged up onto record 536 (master `fd5882f8`) before measuring. Bismuth gap 15.

**Already there (`BM-L`, record 248).** "Copied" feedback for 1.5 s (checkmark glyph and accessibility label) and
`MarkdownTheme.codeCopyButtonIdentifierPrefix` (`copy-code-<block>` is a matter of setting it).

**Missing.** Help. The button now has the help "Copy code" (accessibility hint and tooltip over the whole button), "Copied" while the feedback shows. **"Copied" is shown by the
glyph and the accessibility label; the tooltip rarely shows it**, because the press spends the tooltip until the pointer
leaves and comes back.

**Found.** The `BM-L` timer was a `phaseAnimator`; its hold is an active animation, so the window drew every tick for 1.5 s
(`theFeedbackWaitDrawsNoFrame` red on master's sources). It is now `MarkdownCopyFeedback`: one `noteDeadline` wake, a
retention taint while it shows, a record in the animation store that a button built afresh adopts silently.

**Cost** (`anUnclickedCopyButtonCostsWhatItDid`: a bottom-anchored transcript of three fenced replies, 12 buttons, six tokens
moving the earlier rows; debug, `SWIFT_DETERMINISTIC_HASHING=1`, least of three windows; master `fd5882f8` by the same test on
its copy of the one changed source file). Element requests are 1 idle and 6 a token in every arm.

| Arm | button off idle / token | button on idle / token |
|---|---|---|
| master | 52,164 / 93,996 | 54,543 / 96,559 |
| `.help` alone (animator kept) | 52,164 / 93,996 | 55,108 / 97,182 (+565 / +623, about 47 a button) |
| one deadline wake alone (no help) | 52,164 / 93,996 | 54,543 / 96,559 (+0) |
| wake and `.help` | 52,164 / 93,996 | 55,108 / 97,182 |
| **landed: wake, help on the tap's registration** | 52,164 / 93,996 | **54,567 / 96,615 (+24 / +56, about 2 and 5 a button)** |

`.help` on the proposal path wraps the button in a `ContextualModifier`, one more element with its own identity, hitbox and
accessibility registration. The tap gesture already registers a hitbox over the same bounds, so the tooltip rides it
(`GestureModifier.contextual`, the tab menu's field, `TBS-Q`) and the hint is written by `.accessibilityHint`.

The absolute counts differ by toolchain (CI's macOS: off 53,331 / 112,977, on 55,770 / 115,904), so the test pins what the
twelve buttons add in the same process: at most 2,700 idle and 3,050 a token (here 2,403 / 2,619, CI 2,439 / 2,927, `.help`
2,944 / 3,186).

**A button never pressed keeps no record.** CI failed `theChatsStepsAllocateNoMoreThanMastersInAFixedSeedChild` (record 443): the
transcript stream's retaining-minus-retention-off count was 1861 against the pin 1856. That fixture draws fenced code, so it draws copy
buttons. One CI run per variant: master `e1eb8a82` 1853, the branch 1861, the branch with master's `MarkdownCodeBlock.swift` 1853. The
feedback read and wrote its store entry on every build, and every retained record of the row carried those touches. Now a button with no
press touches the store not at all, and the press itself writes the record (the count before it) that the next build compares with, so a
button back after being culled still shows nothing. On the Mac used here: master -957, before -949, after -975. The pin did not move.

**Retention off macOS.** Taint in layout alone let a prepaint and paint record hold the "copied" look. On macOS the two SF
Symbols differ in size, so the revert refused that record anyway; the bundled Lucide icons of Linux and Windows are one size,
and the button stayed "Copied" after its deadline whenever a frame had been built while it showed (CI caught it). The taint is
now in all three phases; `theFeedbackRevertsWithTheBundledIcons` runs it on macOS through `SymbolRoute.forcesBundled`.
The feedback tests also set `testingDisablesLinkTime`: a press's frame is otherwise dated by the real time since the last tick
(`AN-AL`).

**Tests** (`MarkdownCopyFeedbackTests.swift`): help and tooltip, "Copied" help, no frame between the press frames and the
deadline then one, an unrelated redraw keeping the deadline, the record, the cost. `MarkdownCopyButtonTests` unchanged.

**Mutations** (one mutant build, each switched on alone; every one reddened):

| Mutation | Reddened |
|---|---|
| record 534's old refusal (`contextual != nil` refuses a move) | the cost test: 556 element requests a token against 6 |
| no help on the tap's registration | `theCopyButtonHasHelp` |
| an animation as the timer | `theFeedbackWaitDrawsNoFrame` |
| no deadline noted | `theFeedbackWaitDrawsNoFrame`, `anUnrelatedRedrawKeepsTheDeadline`, `aPressShows…`, `aSecondPress…`, the "Copied" help |
| no retention taint | `anUnrelatedRedrawKeepsTheDeadline`, `aSecondPressRestartsTheWindow` |
| a fresh record starts the look | the cost, record, help and press tests |
| a second press keeps the first end | `aSecondPressRestartsTheWindow`, the record test |
| help text fixed | `theHelpReadsCopiedWhileTheFeedbackShows` |
| no hint | `theCopyButtonHasHelp`, the "Copied" help |

Run afterwards, each alone: the retention taint in layout only reddens `theFeedbackRevertsWithTheBundledIcons`; a press that leaves no record (`notePress` dropped) reddens `theAccessibilityActionAlsoShowsFeedback`, `theHelpReadsCopiedWhileTheFeedbackShows`, `theFeedbackWaitDrawsNoFrame` and `anUnrelatedRedrawKeepsTheDeadline` (9 issues).
