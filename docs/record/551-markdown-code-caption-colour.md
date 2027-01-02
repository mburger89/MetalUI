# 551 — `MarkdownTheme.codeCaptionForeground` (`BM-W`)

Branch `feat/markdown-code-caption-colour`, on master `959bfd4eb`. A Bismuth request: a fence's language caption and copy
button icon were hard-coded `Color.secondary`, 1.87:1 on a Dracula block that stays dark in light mode. Class `M`, so no
probe and no divergence.

**Added.** `MarkdownTheme.codeCaptionForeground: Color?`, nil (default) is `.secondary`; used by `MarkdownCodeFence`'s caption
and `MarkdownCopyButton`'s icon (a stored `foreground` on the button, which is not equatable and has one writer).

**Tests** (+5). `MarkdownCaptionColourTests`: the caption of a top-level fence, one in a list and one in a quote; the icon
and the checkmark of all three; nil draws what `.secondary` draws; a colour changed on a drawn transcript redraws.
`MarkdownCaptionColourCostTests`: a set colour asks the requests of an unset one and allocates no more.
Red first with the field declared and unused (7 issues in the four colour tests).

**Cost** (`anUnclickedCopyButtonCostsWhatItDid`'s transcript, 12 buttons, debug, `SWIFT_DETERMINISTIC_HASHING=1`). Requests 1
idle, 6 a token in every arm.

| Arm | idle / token allocations |
|---|---|
| master `959bfd4eb`, button on | 53,197 / 95,229 |
| unset | 53,197 / 95,229 |
| set | 53,197 / 95,229 |
| master, button off | 50,938 / 92,770 (unchanged) |

No pin or ceiling moved. `theRedoneWorkFieldsAddNothingToAnIdleFrame`'s 222-allocation pin reads low on this Mac, as with
master's sources (records 532, 535).

**Mutations** (each reddened the named tests).

- M1 the caption ignores the field: tests 1, 3, 4.
- M2 the button is passed `.secondary`: tests 2, 3, 4.
- M3 the icon hard-codes `Color.secondary`: tests 2, 3, 4.
- M4 an unset caption is `.primary`: test 3.
- M5 an unset icon is `.primary`: test 3.
- M6 a quote drops the colour: tests 1, 2, 4.
- M7 a list drops the colour: tests 1, 2, 4.
- M8 the field left out of the theme's `==`: test 4.
- M9 a set colour allocates per fence build: the cost test. It survived the first cost test, whose token streamed a
  paragraph and rebuilt no fence; the test now streams into an open fence.

**The fence-rebuilding frame** (the new cost test, master's sources measured by it with the colour line removed):

| Arm | idle / token allocations |
|---|---|
| master `959bfd4eb` | 53,677 / 72,791 |
| unset | 53,677 / 72,791 |
| set | 53,677 / 72,791 |

Requests 1 idle and 19 a token.
