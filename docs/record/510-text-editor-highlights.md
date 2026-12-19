# 510 — `TextEditor.textEditorHighlights(_:)`: colour ranges over a plain String (`feat/text-editor-highlights`)

Date 2026-12-18, master `8a2a27ef`. Ruling `MD-AB` (next `MD-AC`), class M, no probe, no divergence (label 263 unused; 266 live).

## Request (MetalFlow)
An editable `TextEditor` over a `String` (`{{token}}` markers in a prompt) whose app-derived ranges draw with a foreground and/or background, recomputed on every edit. Foreground and background only; no bold, atomic tokens, click handling.

## Design
`TextEditorHighlight` (range, foreground, background) and `TextEditor.textEditorHighlights(_:)`. A stored optional closure on `TextEditor`: a closure cannot go in the environment because a retained subtree could not see it change. The closure runs in prepaint when the editor's cached text differs from the current text; the result (`Character` offsets, clamped, empties dropped) is kept in `TextEditState.highlights`, written by one compared write. A separate state slot at the editor's id does not work (the table keys by id alone, so the second type missed on every read and the closure ran every frame; found by the call-count test). `TextEditorHighlightCache` compares by text only (comparing the colours added allocations to every frame's compared writes).

Paint (`MultilineText.paintLines`, new defaulted `highlights:` parameter): per line, a background rectangle per piece, the selection fill over it, then the glyphs, split into runs only where a foreground applies. A marked text shifts the offsets after the replaced selection. Both text systems share the paint path.

## Cost (against a same-process control, `SWIFT_DETERMINISTIC_HASHING=1`, debug)
No highlights: `TextEditorInsetCostTests` unchanged (idle 0 requests, at most 560 allocations; typing at most 1480); the in-process control 538 idle, 1542 typing. A provider that finds nothing: 480 against 480 exactly.

| Case, idle frame | First version | Now | Control |
|---|---|---|---|
| one token (rect + fg) | 650 (+112) | 555 (+17) | 538 |
| a background alone | 634 (+96) | 559 (+21) | 538 |
| three tokens | 870 (+288) | 682 (+100) | 582 |
| typing, one token | 1666 (+125) | 1571 (+29) | 1542 |

**Where the first version's allocations were** (bypassing one step at a time; paint runs on every redraw, including an idle one): the pieces array per line, built twice (once for backgrounds, once for glyphs) with a generic `sort()` and array growth, about 30 allocations a line with a token (a probe measured `highlightPieces` at 55 allocations for 3 pieces; the `pass.fill` of the rectangle itself was 2, the resolve and `displayHighlights` +4); and, with a foreground, one `placeGlyphs` and `String(characters[..])` per run. Fixes: the cut points live in a stack buffer (`withUnsafeTemporaryAllocation`) and the pieces are handed to a closure, no array; the line is placed once and each run is a slice of that placement (a glyph belongs to the piece its pen falls in), which also keeps the unhighlighted line's kerning; a line no highlight touches costs nothing. **The +1 for a provider that found nothing** was `highlightProvider != nil`, an optional-closure nil test, which allocated once a frame in a debug build; a `hasHighlights` Bool is read instead, and the paint skips `clamped(to:)` unless a composition is shown.
What is left per token is the scene's: a rectangle (the fill itself about 2, its pieces and colour resolve the rest) and a leaf group per glyph run, about 13 each. The per-paint resolve of two colours is not cached (theme and scheme change it).

`everyStateWriteSiteIsClassified` gains `TextEditorHighlights.swift` (0, 1, 0, 0).

## Right-to-left and mixed lines (review item)
Tests first: a highlighted Hebrew word in a Hebrew line, a `{{token}}` inside Hebrew text and Hebrew inside a Latin token, on the portable system (`TextEditorHighlightTests`, which showed the line is placed left to right there) and on CoreText (`TextEditorHighlightBidiTests`, real bidi, system Hebrew). The pen-order assignment **failed**: CoreText placed a Hebrew line's glyphs in visual order (the first word rightmost) and the foreground landed on the wrong word (4 glyphs plain, 7 others coloured); the background's rectangle used `caretOffsets`, which are not visual positions there (a zero-width rectangle, or the whole line). Assigning by source character is not possible: `TextGlyph` carries no cluster, and a per-run placement needs the run's visual origin, which the offsets do not give. A char-extent mapping from the offsets was tried and failed the same tests. Ruling `MD-AB` item 6: a line with a right-to-left character is drawn unhighlighted, per line; the right-to-left offsets are found once with the cache (scanning the line's characters each paint cost +14 allocations a frame). Tests `aRightToLeftLineIsNeverMiscoloured` (portable) and `aRightToLeftLineIsNeverMiscolouredOnCoreText`: three lines each (a token inside Hebrew, Hebrew inside a token, a Hebrew line ending in a token), each over a second, left-to-right line `{{tok}}` that is highlighted. Mutation: the right-to-left check removed reddened both (6 issues on the portable test).

## Tests (`TextEditorHighlightTests` 10 including the bidi arm, `TextEditorHighlightBidiTests` 1)
Drawn foreground and background, closure call counts (appearance, idle, caret, selection, each edit), highlights following an edit and a broken token, invalid and overlapping ranges, a background per wrapped line, selection over a background, composition, no highlights, the cost test.

## Mutations (each reddened the named tests)
`TextEditorHighlightTests`, each mutation reverted afterwards:
1. `paintLines` given `highlights: []`: reddened the drawn-colours test, invalid/overlap, wrap, selection-over-background and composition tests.
2. Both cache checks removed (the closure on every prepaint; with one removed the other still holds): `theClosureRunsOnlyWhenTheTextChanges`, the composition test and the cost test.
3. Overlap order reversed (the earlier highlight wins): `invalidAndOverlappingRangesAreHandled`.
4. The composition offset shift removed: `compositionKeepsItsUnderlineAndTheHighlightsFollow`.
5. No cuts at highlight boundaries (one piece per line): the drawn-colours, edit, overlap, selection and composition tests.
6. Background filled after the selection: `theSelectionDrawsOverABackground`.
7. The right-to-left line check removed: `aRightToLeftLineIsNeverMiscoloured` (and the CoreText one).
