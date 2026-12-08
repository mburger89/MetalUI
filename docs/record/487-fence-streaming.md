# 487 — A streaming fence costs its last chunk, not the fence (`BM-R`)

Branch `perf/fence-streaming`, from master `3b718d02` (which has `BasicCodeHighlighter`, record 486). Bismuth, a chat app on MetalUI,
streams 4-character tokens into an open Swift fence; each token is timed as one `TestWindow.tick()` through `MarkdownBlockView`
(`~/Developer/Bismuth/Tests/BismuthKitTests/FenceHighlightPerfTests.swift`, `BISMUTH_PERF=1`). Median / p95 ms in Bismuth's run:
20 KB with `BasicCodeHighlighter` 3.87 / 4.63, without 0.91 / 1.03; 100 KB with 14.8 / 20.3, without 2.79 / 4.16. Linear in the fence.

## Probe
None: class M (SwiftUI has no block Markdown), no divergence.

## The reproduction
`Tests/MetalUITestingTests/FenceStreamingPerfTests.swift` (gated on `METALUI_FENCE_PERF=1`, run with `swift test -c release`):
Bismuth's harness over a `MarkdownDocument` that `append`s 4 bytes a token to an open Swift fence prefilled with all but 100 tokens,
20 KB and 100 KB, `BasicCodeHighlighter` and none, 5 reps of 100 tokens after a warm-up, the whole of `window.tick()` timed.
`METALUI_FENCE_KB`, `_MODE` and `_REPS` pick a case for a profiler; `METALUI_FENCE_PROBE=1` prints the last frame's counters.

## The profile, before (master, release, this machine)
Median / p95 ms, master and this branch alternated back to back (the machine's load moves a run by up to 30 %, so the pair, not the first run, is the figure): master 20 KB with 1.96 / 2.61 and 1.70 / 2.08, without 0.54 / 0.75 and 0.50 / 0.66; 100 KB with 6.75 / 8.35 and 6.18 / 8.05, without 1.57 / 3.26 and 1.83 / 2.19.
Temporary `ContinuousClock` probes in `MarkdownCodeFence.content` (removed), per token, 100 KB with the highlighter (the probes add
their own overhead: the ticks of that run were 6.4 to 12.8 ms):

| part | ms a token |
|---|---|
| `highlight` (the whole fence, `CodeLexer` and the run array) | 0.34 to 0.61 |
| `normalized` (the sort and the clip) | 0.10 to 0.19 |
| chunk building (`Array(code.utf8)`, the cut, 70 strings) | 0.15 to 0.28 |
| chunk `==` (the `ForEach`'s comparison, 70 chunks) | 0.18 to 0.41 |
| layout: 232 measure calls and 257 cache misses (4 and 29 without the highlighter) | see below |
| everything else | see below |

A `sample` of the release process on the one case, 100 KB with the highlighter (`METALUI_FENCE_KB=100 METALUI_FENCE_MODE=on`, 8 s, inclusive counts under
`TestWindow.tick`, 5,171 samples, so of a 6.2 ms token): layout (`computeRootLayout`) 2,950, **57 %, 3.5 ms**, under `richTextMeasurement` of the unkeyed styled leaf
(`CoreTextTextSystem.measure`, `ShapingCache.styled` hashing every chunk's `StyledText`: `Hasher._combine` is the top of stack after the idle wait); paint 1,008, 19.5 %,
1.2 ms; asking the elements (`requestLayout`, the `ForEach`) 774, 15 %, 0.9 ms; prepaint 157, 3 %; of the fence's own `content` 405, 7.8 %, 0.5 ms: the lexer 215
(4.2 %), the cut `MarkdownCodeSlicing.chunks` 179 (3.5 %), `normalized` 71 (1.4 %); the chunk `==` 108 (2.1 %). So the highlighter, the sort, the strings and the
comparisons were about 11 % of a 100 KB token, and the rest of the highlighted cost over the plain one was layout. Cause: `ProposalText.requestProposalLayout`'s styled path
registered an **unkeyed** leaf, so the layout memo (`IV-E`) could not match it or any ancestor, and every chunk's text was measured again every frame
whatever skipped. The plain path is keyed (`TextLeafKey`), which is why the same fence without the highlighter had 4 measure calls.

## Design (as built; differences from the brief marked)
- `MarkdownIncrementalCodeHighlighter` (public, class M): `highlight(code:language:isClosed:from:state:checkpointsAt:) -> MarkdownIncrementalRuns`,
  with `MarkdownCodeResumeState` (opaque, `Sendable`), `MarkdownCodeCheckpoint` and `MarkdownIncrementalRuns` (`runs`, `checkpoints`, `settledThrough`).
- `CodeLexer.lex(_:language:punctuation:from:state:checkpointsAt:)` (`package`): resumable at a line start. `CodeLexState` is a kind and two
  numbers; every multi-line construct's scan (`blockCommentEnd`, `quotedEnd`, `tripleEnd`, `templateEnd`, `swiftStringBody`, `shellSingleEnd`,
  `fenceEnd`) stops at `limit`, the next requested line start, and returns where it stopped and the state; the main loops record the state there
  (`noteSplit`) and carry on from it; a token crossing a requested line start is cut there (the pieces of a scan with checkpoints are the plain scan's
  tokens cut at them). Shell carries `expectsCommand` across a trailing backslash; a Markdown fence resumes at its closing-line search. JSON's one
  look-ahead past a line end (a string reading on to a `:`) lowers `settledThrough` to the string's start when it reaches the end of the text.
  `open` is spelled `unfinished` in the scanner: the public-API census reads `open =` as an access modifier.
- `BasicCodeHighlighter` conforms. Unknown language: no runs, no checkpoints.
- `MarkdownFenceSlices` (the memo) and `MarkdownFenceMemos` (the store that finds it), `MarkdownCodeSlicing.chunks(in:starts:firstIndex:normal:reusing:)`,
  `chunkStarts`, `normalized(_:in:from:)`. **Differs from the brief: the memo is not the fence's `@State`.** Measured on an idle frame (20 equatable
  occurrences): a `@State` class memo costs +33 allocations an occurrence even while the occurrence is skipped, and an `if`/`else` on the path
  +22 (and 11 for each further nested layer), so a closed static fence with either (`@State` on the fence; an open/closed branch in
  `MarkdownBlockView`; a branch inside the fence's column) read 6,126 to 6,151 idle allocations against master's 6,107. The store is a main-actor
  dictionary of the last 8 streaming fences keyed by block ordinal, `codeIndex` and highlighter; the fence is master's code and structure.
  Every memo answer is checked against the code asked for (the held chunks are compared with the start of the code, the separators too, the last
  chunk's bytes too: an edit in it is not an append), so sharing, eviction or rollback costs a whole cut and never a wrong chunk.
- `ProposalText.keyingRichLayout()` and `RichTextLeafKey` (`LayoutLeafKeys.swift`): the styled leaf of a code chunk is keyed (`IV-E`'s rule: the key covers
  what `richTextMeasurement` reads). Opt-in, so no other rich text changes.
- Not built: the settled chunks as one equatable group. It lowers a 100 KB plain token's allocations by 8 % but needs a branch between open and closed
  fences (the +22 above), so the brief's idle pin forbids it.
- `MarkdownCodeFence` reads `\.clipboard` as master's does (a first version moved the read into the copy button and saved 22 allocations a streamed token, but
  moved `theChatsStepsAllocateNoMoreThanMastersInAFixedSeedChild`'s stream count 1,856 to 1,895: the button is in every fence of that chat).

## After (this branch, release)
Median / p95 ms, alternated with master as above (second pair; the first pair 0.72 / 1.06, 0.52 / 0.72, 2.15 / 3.59, 1.57 / 2.29): 20 KB with 0.71 / 1.01 (master 1.70 / 2.08),
without 0.52 / 0.71 (0.50 / 0.66); 100 KB with 2.11 / 3.55 (6.18 / 8.05), without 1.44 / 2.02 (1.83 / 2.19). A highlighted 100 KB token is now within 0.7 ms of the plain
one; both are what the framework spends on 70 skipped chunk occurrences (each a comparison, an identity, a layout record, a paint replay). Last frame: 14 element
requests, 4 layout measure calls, 29 cache misses with or without the highlighter (232 and 257). The same `sample` after (3,789 samples, a 2.1 ms token): layout 986,
26 %, 0.55 ms; paint 1,670, 44 %, 0.9 ms (the remaining linear term: the replayed paint of 70 chunks, about what it was); asking the elements 424, 11 %, 0.23 ms;
prepaint 240, 6 %; `MarkdownFenceSlices` and `Memos` 21 (0.6 %), the lexer 4, the fence's `content` 28 (0.7 %).

## Tests (+19: 7,956 to 7,975)
- `CodeLexerResumeTests` 4 (every line start of every language over fourteen spanning-construct texts and a 500-round fuzz, resumed to the plain scan's tokens cut
  at the offset; constructs longer than a chunk; the JSON key not settled).
- `FenceStreamingTests` 11: a seeded token stream of every language (swift, python, ts, json, bash, markdown; three texts of 100 to 160 lines with constructs over
  chunk boundaries; random 1 to 40 scalar tokens) equals a fresh cut after every token for the incremental highlighter, one that knows only the whole-fence call
  and none (3,000+ steps); an edit that is not an append (an earlier byte, a shrink, the last chunk edited with the code longer, another language or highlighter)
  is cut whole and right; a JSON key whose colon is edited away in the last chunk; the same code answers the held chunks; a missing checkpoint or an early
  `settledThrough` is a longer re-highlight; the chunks before the last are the same values (also for a whole-fence highlighter); the memo holds only chunks and
  states; the store is bounded, drops a closed fence and survives a collision; a streamed fence draws what the whole fence draws through the view; a streamed
  token measures at most 12 leaves; a keyed styled leaf is measured again only when measurement reads a difference.
- `FenceStreamingCostTests` 3 (one prints), `FenceStreamingPerfTests` 1 (gated).
- Mutations, each reddening the test named (`git checkout` of the file after): lexer: block comment depth fixed at 1 (`everyLineStart…`, `aConstruct…`), fence token
  trimmed at a checkpoint (`everyLineStart…` markdown rows), JSON look-ahead not recorded (`aJSONKey…`), shell continuation state dropped (shell and fuzz rows), quoted
  state's newline flag inverted (shell, python, JS rows), Swift interpolation depth dropped (the two interpolation rows), Python triple quote byte fixed (python rows),
  template depth reset (the template row). Memo: last chunk not compared (`aKeyWhoseColon…`, `anEditThat…`), settled cap removed (`aMissingCheckpoint…`), state of the
  previous chunk (`aStreamedFence…`), same code re-cut (`theSameCode…`), no bound (`theStore…`), closed not dropped (`theStore…`), chunk values never reused
  (`theChunksBefore…`), language ignored (`anEditThat…`), the memo never consulted (`aStreamedTokenCosts…`, `theStore…`). Layout: no key on the chunk (`aStreamedTokenMeasuresOneChunk…`,
  the highlighted cost rows, the idle row with the highlighter: master's 24,721), key of the string only (`aKeyedStyledLeaf…`), `@State` on the fence (`aClosedFenceAndAnApp…`).
  A first version of `anEditThat…`'s language arm and `theChunksBefore…` did not redden under their mutation; the arms were added.
- `METALUI_VERIFY_LAYOUT_MEMO=1` and `METALUI_VERIFY_RETAINED=1` over the Markdown, highlighter and new suites (98 tests): no trap.

## Cost (debug, `SWIFT_DETERMINISTIC_HASHING=1`; master measured in a detached worktree with the same test file)
Streamed token, largest of three, requests 15 both: 20 KB with 138,349 to 72,742, without 23,314 to 23,296; 100 KB with 341,421 to 78,023, without 60,139 to 60,055.
Idle closed fence 4 requests, 6,107 allocations both (with the highlighter 24,702 to 6,107). No Markdown: 3 / 2,062 idle, 3 / 4,092 after a write, both.
`aMarkdownViewWithNoHighlighterCostsWhatItDid` (53,342 / 68,076) and the other existing pins hold unchanged. A debug-build note for the next reader: `for … in` over an
array or range allocates once an iteration in this debug build (a `while` does not), which the pins read, so the memo's loops are `while`.

## Full run
`swift build --build-system native --build-tests && swift test --build-system native --no-parallel`: 7,975 tests in 89 suites, green except the machine's known
SF-symbol failures (`theSeamForcesTheBundledRouteOnMacOSAndNothingElsewhere`, `anImageScaleChangeAboveAnEquatablePanelRemeasuresIt`, `SymbolImageTests` x4) and
`theStackMeterMeasuresOnlyInsideAMeasurement` (a load flake, passes alone); 13 issues, all in those.
