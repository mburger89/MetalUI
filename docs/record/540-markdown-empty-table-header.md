# 540 — a Markdown table with an empty header draws no header

2026-12-28, branch `fix/markdown-empty-table-header`, from master `989d2ee2`. Ruling `BM-T` (block Markdown decisions), class M, no divergence label, no public API.

## The gap

Bismuth (gap 13): `|   |   |` over a delimiter row, which is how GFM spells a table without a header, drew an empty header band and a rule.

## Reference

SwiftUI's `Text` lays out no block tables. GitHub's renderer (`gh api markdown`, mode `gfm`) keeps the empty `<thead>`; MetalUI departs from it on purpose (`BM-T`).

## What changed

`MarkdownTable.content` (`Sources/MetalUI/Markdown/MarkdownTable.swift`): when every header cell is `""`, the first body row takes the leading `GridRow` slot at the body weight and the rows after it keep the rules between them. No view type changes, no new `MarkdownBlockView` arm.

## Tests

`MarkdownHeaderlessTableTests` (six): the first body row is drawn where a headed table's header is, with one rule between two rows and no header rule; it is not bold (by the resolved font weights: the harness font has no bold face); delimiter alignment holds; no body rows draws nothing but keeps the block spacing; a partly empty header (`&nbsp;` included) keeps it; a streamed table gains rows. `MarkdownTableCostTests` (one). `MarkdownMeterTextSystem` records resolved font weights.

Red before the fix: the band, not-bold, no-body-rows and streaming tests (7 issues); alignment and partly-empty passed on master, as they should.
