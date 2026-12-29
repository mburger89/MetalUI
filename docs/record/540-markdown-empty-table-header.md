# 540 — a Markdown table with an empty header draws no header

2026-12-28, branch `fix/markdown-empty-table-header`, from master `989d2ee2`, merged up onto master `6e2dd32d` before the PR. Ruling `BM-T` (block Markdown decisions), class M, no divergence label, no public API.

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

`aMarkdownTableCostsWhatItDidAgainstMastersView` draws a four-row, three-column headed `MarkdownTable` and, in the same process, `MasterMarkdownTable` (the body copied from master, no empty-header path). Element requests and allocations are equal, idle and on the token frame (on this Mac 35 / 2,727 and 35 / 15,824 both, `SWIFT_DETERMINISTIC_HASHING=1`, least of three windows). `aMarkdownTableCostsWhatItDid` pins the same table through `MarkdownView` at master's element requests (1 idle, 39 a token); a headerless table asks 32 a token and allocates less than the headed one.

- **No absolute allocation pin.** The first version pinned counts measured here and CI's macOS failed all four (headed token 15,859 against 13,851; headerless 13,503 against 11,791).
- **The first version cost 2 allocations more.** `header.contains { !$0.isEmpty }` allocated twice on every evaluation of the body in a debug build (generic standard-library code is not specialised there); a `while` loop costs nothing. Four other shapes tried before the in-process control had not found it.
- Master's numbers through `MarkdownView`, measured with `origin/master`'s file: headed 1 / 39 requests, 2,638 / 13,848 allocations; headerless 1 / 39, 2,473 / 12,671.

## Mutations

Each reddened named tests (builds with an environment switch, not committed). One allocation added to the body's path reddened both assertions of the cost test against master's view (idle 2,728 against 2,727, token 15,825 against 15,824). The others: the header always drawn (the band, no-body-rows and streaming tests); the first body row bold (not-bold); the first body row also drawn again (band, streaming); any empty cell making the table headerless (partly-empty); alignment dropped without a header (alignment).

## Verification

Filtered runs only (`--build-system native`, `--no-parallel`); CI's is the full run.
