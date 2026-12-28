# 542 — the Markdown copy button has help, and its feedback timer draws no frames (`BM-U`)

Branch `feat/code-copy-feedback`, on master `989d2ee2`. Bismuth gap 15.

**Already there (`BM-L`, record 248).** "Copied" feedback for 1.5 s (checkmark glyph and accessibility label) and
`MarkdownTheme.codeCopyButtonIdentifierPrefix` (`copy-code-<block>` is a matter of setting it).

**Missing.** `.help`. The button now has `.help("Copy code")`, "Copied" while the feedback shows. **"Copied" is shown by the
glyph and the accessibility label; the tooltip rarely shows it**, because the press spends the tooltip until the pointer
leaves and comes back.

**Found.** The `BM-L` timer was a `phaseAnimator`; its hold is an active animation, so the window drew every tick for 1.5 s
(`theFeedbackWaitDrawsNoFrame` red on master's sources). It is now `MarkdownCopyFeedback`: one `noteDeadline` wake, a
retention taint while it shows, a record in the animation store that a button built afresh adopts silently.

**Cost** (`anUnclickedCopyButtonCostsWhatItDid`: a bottom-anchored transcript of three fenced replies, six tokens moving the
earlier rows; debug, `SWIFT_DETERMINISTIC_HASHING=1`, least of three windows; master's numbers by the same test on its sources):

| | master requests / allocations | here |
|---|---|---|
COSTROWS

**Tests** (`MarkdownCopyFeedbackTests.swift`): help and tooltip, "Copied" help, no frame between the press frames and the
deadline then one, an unrelated redraw keeping the deadline, the record, the cost. `MarkdownCopyButtonTests` unchanged.

**Mutations.** MUTATIONS
