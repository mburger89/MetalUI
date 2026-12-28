# 536 — `.leftToRightWords` on `Text`

2026-12-26, branch `feat/text-word-isolation`, from master `f1e4a69a`. Ruling `TE-BA` (text semantics decisions), class M, no divergence.

## The gap

Bismuth gap 10: a command an agent asks to run, `rm א /b ב 12`, draws with `12` and `ב` swapped, in either layout
direction. The user approves what they read, so words must draw in string order. Bismuth asked for each word as if in
LRI…PDI, without changing the string, copy, selection, wrapping or accessibility text.

## Probe

`docs/probes/swiftui-text-word-isolation.swift`, two identical runs. SwiftUI draws the same wrong order, its writing
direction options do not change it, and only isolate characters in the string do. So this is MetalUI's own (class M).

## Why not isolate characters

Isolates in the string fix the order but moved CoreText's line breaks at 49 widths and change the string's indices; a
string's own unclosed FSI or lone PDF also leaks past them. The mechanism instead: a shaped copy, one unit for one unit,
with every directional formatting character replaced by U+206A; a left-to-right base direction; and each word with a
right-to-left letter as its own right-to-left run (CoreText's writing-direction embedding; the portable path resolves the
word as its own SheenBidi paragraph at level 0 outside it and applies L2 itself). U+206A was chosen over U+200C, which
breaks Arabic joining (`م‌ل` 22.8622 against 23.4259) and merges graphemes.

The probe first read 13 system-font widths where wrapping differed: the plain string's unterminated U+202E reverses all
that follows and so changes its measured width. Against the same text holding a lone U+202C the widths differ nowhere.

## What changed

- `ElementGroup.leftToRightWords(_:)`, `EnvironmentValues.leftToRightWords` (an internal custom key, so no idle bytes).
- `TextLayoutOptions.leftToRightWords`; `TextSystem.caretOffsets(_:font:options:)` (defaulted), used by text selection.
- `LeftToRightWords` (`MetalUITextSystem`): the shaped copy and the right-to-left words; nil for a string with no
  right-to-left and no formatting character, which then takes the unset path.
- CoreText: `LeftToRightAttributes.swift`, both shaping paths, truncation, caret offsets. Portable: `Bidi.swift`,
  `LineBreaking.swift`, `Truncation.swift`, caret offsets.
- `TextLeafKey`, `RichTextLeafKey`, `ResolvedTextStyle`.

## Carried (found, not fixed)

- A selection ending inside a right-to-left word highlights the wrong width (a lone `א` gets a zero-width highlight),
  on master too.
- Truncation is each system's own: CoreText's middle truncation gives its ellipsis the level of a removed
  right-to-left character, so the two right-to-left words beside it can draw swapped (attributes and marks on the token
  are ignored; not fixed). On both systems the ellipsis can draw on the far side of a right-to-left word it touches.
- Within one word the Unicode order applies: `א/12` can reorder.
- `TextField`, `TextEditor`, `CodeView`, menus and alerts do not take the option.

## Cost

Measured on this Mac with master's sources in the same build folder and then the branch's (`SWIFT_DETERMINISTIC_HASHING=1`,
a page of five texts): element requests 5 and 5, first frame 31,216 allocations, idle 6,281, after a click 6,286, the same
on both. With `.leftToRightWords()` written over that page, which has no right-to-left text: 5 requests, 31,219 / 6,284 /
6,289, exactly the `.leftToRightWords(false)` control's, so the three extra are the environment write. A CoreText shape
miss over left-to-right text allocates no more with the option on. `theRedoneWorkFieldsAddNothingToAnIdleFrame` keeps
master's idle bytes; its allocation pin reads 215 against 222 on this Mac, on master too.

## Tests and mutations

16 tests: `LeftToRightWordsTests` (portable package, 9: both text systems), `LeftToRightWordsTests` (window, 4),
`LeftToRightWordsLeafKeyTests` 1, and two cost tests. Each mutation was applied alone, rebuilt and restored:

| mutation | red tests |
|---|---|
| CoreText: no word embedding | `theWordsDrawLeftToRightInStringOrder` and 4 more |
| portable: words not resolved | `aRightToLeftWordStillReadsRightToLeft`, `theLineBreaksAreTheSameWithAndWithoutTheOption` |
| formatting characters not substituted | `theShapedCopyKeepsIndicesAndGraphemes`, `theWordsDrawLeftToRightInStringOrder` |
| the option applies to any string | `aLeftToRightStringIsLaidOutAsWithoutTheOption`, both cost tests |
| substitute U+200B | `theLineBreaksAreTheSameWithAndWithoutTheOption` |
| portable truncation without the option | `aTruncatedLineKeepsStringOrder` |
| CoreText carets without the option | `theCaretOffsetsFollowTheDrawnWords`, `theSelectionGeometryFollowsTheDrawnWords` |
| the style drops the environment value | `theValueReachesEveryTextAndAChangeRedraws`, `theSelectionGeometryFollowsTheDrawnWords` |
| plain text does not pass it | `theValueReachesEveryTextAndAChangeRedraws` |
| styled text does not pass it | `theValueReachesEveryTextAndAChangeRedraws` |
| `TextLeafKey` without it | `aLeafIsMeasuredAgainWhenTheWordOrderChanges` |
| `RichTextLeafKey` without it | `aLeafIsMeasuredAgainWhenTheWordOrderChanges` |
| the shaping cache keeps the option over left-to-right text | `aLeftToRightShapeMissCostsTheSameWithTheOptionOn` |
| selection measures without it | `theSelectionGeometryFollowsTheDrawnWords` |

Copy (a drag over three ranges and select all), the selection indices and the accessibility tree are the same bytes with
the option on and off. Line breaks are the same at every whole width from 8 to 600 on both systems. No full root run
locally; CI's is the full run.
