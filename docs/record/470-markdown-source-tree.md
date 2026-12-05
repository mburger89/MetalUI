# 470 — The Markdown source tree and public inline runs (`BM-N`..`BM-P`)

Branch `feat/markdown-source-tree`, on master `2176702f`. Class `M`; no divergence added (live count and next label unchanged).
Consumer: Foil, a notes app that must save an untouched Markdown page byte for byte, so it needs each block's exact byte
range, its list items as nodes and its task boxes, and the inline runs without importing `MetalUI`.

## What changed

- `MarkdownDocument.sourceTree(parsing:) -> [MarkdownSourceNode]` (`Sources/MetalUIMarkdown/MarkdownSourceTree.swift`):
  `kind`, `range` (UTF-8 bytes, whole lines with terminators), `children`; list items are `.listItem(task:)` nodes.
  `BlockParser` records an end per node only while `records` is set (`noteLine` after each line: every block from the line's
  deepest container up to the document, unless the line is only spaces and tabs). A table split from its paragraph moves
  the header line out of the paragraph's range. The streaming path leaves `records` false: one extra test per line, no
  allocation, `MarkdownParseStats` for the `BM-C` append sequences identical to master (383 bytes scanned for twenty blocks
  and a tail, run on master's tree and on this one).
- `MarkdownInline.swift` moved from `MetalUI` to `MetalUIMarkdown` (it imports nothing; the URL normalisation is
  hand-written). Its entry points are `package` (with an explicit `MarkdownRun` initialiser), so `MetalUI`, `Text`,
  `LocalizedStringKey` and the oracle tests are unchanged. `markdownInlineRuns(_:)` and `MarkdownInlineRun` are the public
  surface, in `MetalUIMarkdown` (`BM-O`).
- GFM task items (a box followed by a space, a tab or the end of the text, so `- [ ]` is an empty task) are read by the tree only (`BM-P`); `MarkdownBlock` and `.blocks` still read the box as paragraph text.

## Tests (`MarkdownSourceTreeTests`, nine) and the mutation that reddens each

| Test | Mutation |
|---|---|
| `theTreeEqualsTheBlocks`, `aListsChildrenAreItsItemsAndAnItemsAreItsBlocks` | the list node's `start` reported as `start + 1` |
| `rangesAreWholeLinesAscendingAndNested`, `rangesAreTheLinesABlockOccupies` | the line terminator left out of the end offset |
| `everyByteOutsideARangeIsBlankLineWhitespace` | a closing fence line no longer extends its fence |
| `taskItemsAreRead` | `[X]` no longer accepted; or the box left in the paragraph text (two mutations) |
| `aTaskBoxIsReadOnlyWhereTheSpecSaysAndTheBlocksStillSeeItAsText` | the rule that a box ends the item or is followed by a space or a tab dropped (`end >= 4` back: `- [ ]` is text again) |
| `theStreamingPathCostsWhatItDid` | `append` no longer drops the bytes before the last block |
| `inlineRunsEqualWhatTextParses` | the wrapper drops `link` |

## Not changed

No pin moved, no golden re-recorded, no ceiling raised. Allocation and element-request pins for `Text` and the Markdown
views are untouched because the parser's code is the same, only its module differs.
