# 471 - Unicode case folding and word boundaries in the code find engine (`CV-CB`)

Branch `fix/code-find-unicode`, on master `af385c0a`. Alloy found `CodeSnapshot.ranges(of:options:limit:)` disagreeing with its regex find mode on non-ASCII text: `.caseInsensitive` folded ASCII
only (`É` did not match `é`) and `.wholeWord` counted every byte of a non-ASCII scalar as a word byte. Class M (no SwiftUI counterpart), no divergence, divergence label 259 unused.

## Probe

`docs/probes/code-find-unicode.swift` (two identical runs, output recorded in it): 52 texts times four option sets through `NSRegularExpression` the way Alloy builds its pattern
(`escapedPattern(for:)`, `.caseInsensitive`, `\b...\b` for whole word), each match as a UTF-8 byte range. It found:

- Case folding is **full**, not simple: `straße`, `STRASSE`, `strasse` and `STRAẞE` all match one another, `ﬁ` matches `fi`, `ǰ` matches `J` + U+030C. The request said simple folding; simple folding
  would not match any of these, and agreement with the regex mode was the goal, so full folding.
- `σ ς Σ` fold together; Kelvin `K` matches `k` and `ſ` matches `s`; Turkish `ı` and `İ` match only themselves; no normalisation (`e` + U+0301 is not `é`).
- `\b` is ICU's `\w`: alphabetic, marks, `\p{Nd}`, `\p{Pc}`, U+200C and U+200D. Where that differs from the requested `[\p{L}\p{N}_]`: **combining marks are word scalars** (`cafe` + U+0301 is
  not the whole word `cafe`), `²` (`\p{No}`) is not, `ⅷ` (`\p{Nl}`) is, the Arabic-Indic digit is. Apostrophe and U+2019 are not word scalars; the modifier letter `ʼ` U+02BC is. Followed ICU.
- **`\b...\b` differs from "touches no word scalar" for a query whose edge is not a word scalar**: `\b😀\b` matched only the emoji between letters, `\b²\b` only `un²deux`, `\b\(foo\b` nothing.
  MetalUI keeps the old `.wholeWord` meaning there (a whole-word search for punctuation that matches only inside words is not a search anyone asks for): six of the 208 arms, listed in
  `UnicodeFindTests.nonWordEdgeCorpus` with MetalUI's ranges. For every query that begins and ends with a word scalar the two agree on all arms.

## Design

- `CodeFolding.fold` (full case folding from the standard library's `uppercaseMapping` and `lowercaseMapping`: lower of upper, `ı` kept, `ẞ` to `ss`) and `CodeFolding.isWord`, standard library
  properties only, so macOS, Linux and Windows agree. No Foundation, no `NSRegularExpression` in the shipping path.
- `scan` has two paths. **Bytes** (the old loop) for exact matching and for any search of all-ASCII text (the rope summary's `scalarCount == utf8Count`, no scan); the query is folded to ASCII
  first, and a query that folds to a non-ASCII scalar matches nothing there. **Scalars** (`scanScalars`, `ScalarMatcher`, `FoldMemo`) for a case-insensitive search of text with a non-ASCII scalar:
  the query and text become streams of folded scalars, a ring of start offsets tells where a match began and that it began on the first folded scalar of a text scalar, and it must end on the last.
- A whole-word check reads the byte beside the match (an ASCII neighbour is one `rope.byte`) and decodes a scalar only for a non-ASCII byte.
- `wordRange(at:)` (used only by the selection helpers, `CV-BJ`) takes the same rule so the word ⌘D selects is one its whole-word search recognises; **double-click selection is the view's and untouched**,
  and the probe shows no need. `isWordByte` is removed (package, no other user). Visible change for ⌘D: the caret in `foo’bar` selects `foo`; at an emoji it selects nothing.
- `firstRange`'s wrap window is 12 bytes per query scalar when folding (a folded match can be longer than the query in bytes).

## Cost

Allocations (Darwin, debug, a 20,000-line ASCII text, no-match queries so the results array does not enter; then a limit of 5), master `af385c0a` and this branch, equal: `foo_baz` folded 8,
`QUACK` folded and whole 6, `zz` whole 3, `Foo_baz` exact 8, `foo_bar` folded limit 5 12, `QUICK` folded and whole limit 5 10, `x` whole limit 5 6 (pinned `<=` master in
`anASCIISearchOfASCIITextAllocatesWhatItDid`). The scalar path over mixed text: 15 allocations whether the text has 6 or 12 non-ASCII scalars (`aFoldedSearchOfMixedTextAllocatesNothingPerByte`;
a first version allocated one per decoded non-ASCII scalar, from a `for` loop over the folded scalars, and the `String` of a case mapping, now memoised in 256 slots per scan).

Release build (`swiftc -O` of the target's sources, a 5.0 MB all-ASCII text and a 4.8 MB text of which one line in four holds `é ï über Straße 日本語`; best of 5, three runs, ms):

| search | ASCII text master | ASCII text branch | mixed text master | mixed text branch |
|---|---|---|---|---|
| exact `Foo_bar` | 3.8 | 3.9 | 3.9 | 4.0 |
| folded `foo_bar` | 3.8 | 3.9 | 3.8 | 12.5 |
| whole `x` | 27.9 | 29.1 | 23.9 | 23.5 |
| folded + whole `QUICK` | 14.0 | 13.8 | 11.7 | 21.1 |
| folded `ÜBER` (non-ASCII query) | 3.5 (0 matches) | 0.0 (0, rejected up front) | 3.6 (0 matches) | 12.3 (16,097) |
| folded `STRASSE` | 3.6 (0) | 3.6 (0) | 3.7 (0) | 12.0 (16,097) |

All-ASCII text keeps master's speed; a folded search of text holding a non-ASCII scalar is 3 to 4 times slower (about 12 ms for 5 MB, no per-byte allocation). First version: the neighbour read
as a scalar cost ASCII whole word 38 to 56 ms (extra `rope.byte` calls); the byte read first fixed it.

## Tests and mutations

`UnicodeFindTests` (8 functions, 226 cases) in `MetalUICodeBufferTests`: `theRangesAreTheRegularExpressionsOnTheProbeCorpus` (202 arms, ranges hard-coded from the probe, `NSRegularExpression` never called),
`aMatchThatTouchesNoWordScalarIsWholeWhateverItsEdgesAre` (the six edge arms), `theLimitCapsAFoldedSearch`, `foldedMatchesAcrossChunkBoundariesAgreeWithAReference` (24,000 random scalars over
many rope chunks against a reference that tries every scalar boundary), `aFoldedMatchStraddlingTheStartOfTheSearchIsFoundOnTheWrap`, `aMatchNeverCutsAFoldedScalar`,
`theWordAtAScalarIsTheFindEnginesWord` (13), `theSelectionHelpersTakeUnicodeWords`. `rangesMatchANaiveSearchAcrossChunkBoundaries` keeps its fixture and its naive search now decodes neighbours.
`CodeFindUnicodeCostTests` (2, `MetalUITestingTests`, Darwin only): `anASCIISearchOfASCIITextAllocatesWhatItDid`, `aFoldedSearchOfMixedTextAllocatesNothingPerByte`.

Mutations, each reverted and each reddening the named tests:
- `isWord` true for every non-ASCII scalar: the six edge arms, the probe corpus, `theWordAt...`, `theSelectionHelpersTakeUnicodeWords`.
- case mapping without the uppercase step (`ß` no longer `ss`): the probe corpus, `aMatchNeverCutsAFoldedScalar`, `aFoldedMatchStraddling...`.
- no non-ASCII folding at all: the probe corpus, `theLimitCapsAFoldedSearch`, `aMatchNeverCutsAFoldedScalar`, `aFoldedMatchStraddling...`.
- the `ı` exception removed: the probe corpus. `ẞ` special case removed: the probe corpus and `aFoldedMatchStraddling...`. Marks not word scalars: the probe corpus and `theWordAt...`.
- the wrap window back to the query's byte length: `aFoldedMatchStraddlingTheStartOfTheSearchIsFoundOnTheWrap`.
- the matcher rebuilt at each slice: `foldedMatchesAcrossChunkBoundariesAgreeWithAReference` and `rangesMatchANaiveSearchAcrossChunkBoundaries`.
- `visit`'s stop ignored in the scalar scan: `theLimitCapsAFoldedSearch` and `rangesMatchANaiveSearchAcrossChunkBoundaries`.
- the first-folded-scalar check removed: `aMatchNeverCutsAFoldedScalar`. The whole-word check dropped in the scalar scan: the probe corpus, the edge arms, the reference test, the naive test.
- `wordRange(at:)` on "any high byte": `theWordAt...` and `theSelectionHelpersTakeUnicodeWords`.
- `isASCII` forced false: `anASCIISearchOfASCIITextAllocatesWhatItDid`. The per-scalar `for` loop restored: `aFoldedSearchOfMixedTextAllocatesNothingPerByte`.

## Carried

No normalisation (decomposed and precomposed `é` differ, as `NSRegularExpression`). Turkish locale folding is not offered. The Unicode version of the standard library's case data may differ from the
system ICU's on a given OS (new scalars); the probe corpus is old scalars. A non-word-edged whole-word query keeps MetalUI's meaning (above); Alloy's regex mode keeps ICU's.
