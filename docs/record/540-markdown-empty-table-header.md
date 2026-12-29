# 540 — a Markdown table with an empty header draws no header

2026-12-28, branch `fix/markdown-empty-table-header`, from master `989d2ee2`, merged up onto origin/master (record 539) before the PR. Ruling `BM-T` (block Markdown decisions), class M, no divergence label, no public API.

## The gap

Bismuth (gap 13): `|   |   |` over a delimiter row, which is how GFM spells a table without a header, drew an empty header band and a rule.

## Reference

SwiftUI's `Text` lays out no block tables. GitHub's renderer (`gh api markdown`, mode `gfm`) keeps the empty `<thead>`; MetalUI departs from it on purpose (`BM-T`).

## What changed

`MarkdownTable.content` (`Sources/MetalUI/Markdown/MarkdownTable.swift`): when every header cell is `""`, the first body row takes the leading `GridRow` slot at the body weight and the rows after it keep the rules between them. No view type changes, no new `MarkdownBlockView` arm.

## Tests

`MarkdownHeaderlessTableTests` (six): the first body row is drawn where a headed table's header is, with one rule between two rows and no header rule; it is not bold (by the resolved font weights: the harness font has no bold face); delimiter alignment holds; no body rows draws nothing but keeps the block spacing; a partly empty header (`&nbsp;` included) keeps it; a streamed table gains rows. `MarkdownTableCostTests` (one). `MarkdownMeterTextSystem` records resolved font weights.

Red before the fix: the band, not-bold, no-body-rows and streaming tests (7 issues); alignment and partly-empty passed on master, as they should.

## Cost

`aMarkdownTableCostsWhatItDid` (a four-row, three-column table, `SWIFT_DETERMINISTIC_HASHING=1`, least of three windows), measured with `origin/master`'s `MarkdownTable.swift` and then the branch's in one build folder:

| | element requests idle / token | allocations idle / token |
| --- | --- | --- |
| headed, master | 1 / 39 | 2,638 / 13,848 |
| headed, branch | 1 / 39 | 2,638 / 13,850 (13,851 in a larger filtered run) |
| headerless, master | 1 / 39 | 2,473 / 12,671 |
| headerless, branch | 1 / 32 | 2,215 / 11,791 |

**The headed table is not exactly master's**: the token frame that rebuilds it allocates 2 or 3 more (debug build). Idle frames and element requests are exact. Four other shapes were tried and none read 13,848: only a weight local added to master 13,849, the header and rows normalised in an `init` 13,850, no weight local 13,850, the cells and weight as one tuple local 13,851. The cause was not found. Pinned at 13,851. `aMarkdownViewWithNoImageProviderCostsWhatItDid`, `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` and `aMarkdownViewWithNoHighlighterCostsWhatItDid` pass.

## Mutations

Each reddened named tests (one build with an environment switch, not committed): the header always drawn (the band, no-body-rows and streaming tests); the first body row bold (not-bold); the first body row also drawn again (band, streaming); any empty cell making the table headerless (partly-empty); alignment dropped without a header (alignment).

## Verification

Filtered runs only (`--build-system native`, `--no-parallel`); CI's is the full run.
