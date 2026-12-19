# 510 — `TextEditor.textEditorHighlights(_:)`: colour ranges over a plain String (`feat/text-editor-highlights`)

Date 2026-12-18, master `8a2a27ef`. Ruling `MD-AB` (next `MD-AC`), class M, no probe, no divergence (label 263 unused; 266 live).

## Request (MetalFlow)
An editable `TextEditor` over a `String` (`{{token}}` markers in a prompt) whose app-derived ranges draw with a foreground and/or background, recomputed on every edit. Foreground and background only; no bold, atomic tokens, click handling.

## Design
`TextEditorHighlight` (range, foreground, background) and `TextEditor.textEditorHighlights(_:)`. A stored optional closure on `TextEditor`: a closure cannot go in the environment because a retained subtree could not see it change. The closure runs in prepaint when the editor's cached text differs from the current text; the result (`Character` offsets, clamped, empties dropped) is kept in `TextEditState.highlights`, written by one compared write. A separate state slot at the editor's id does not work (the table keys by id alone, so the second type missed on every read and the closure ran every frame; found by the call-count test). `TextEditorHighlightCache` compares by text only (comparing the colours added allocations to every frame's compared writes).

Paint (`MultilineText.paintLines`, new defaulted `highlights:` parameter): per line, a background rectangle per piece, the selection fill over it, then the glyphs, split into runs only where a foreground applies. A marked text shifts the offsets after the replaced selection. Both text systems share the paint path.

## Cost (against a same-process control, `SWIFT_DETERMINISTIC_HASHING=1`)
No highlights: `TextEditorInsetCostTests` unchanged (idle 0 requests, at most 560 allocations; typing at most 1480); the in-process control 538 idle, 1541 typing. With one token: requests equal, idle 650 against 538, typing 1666 against 1541; a background alone 634; three tokens 870 against 582 (the replayed scene's extra rectangle, about 96 each); a provider that finds nothing 481 against 480. The closure is not called on idle frames, a caret move or a selection change. `everyStateWriteSiteIsClassified` gains `TextEditorHighlights.swift` (0, 1, 0, 0).

## Tests (`TextEditorHighlightTests`, 9)
Drawn foreground and background, closure call counts (appearance, idle, caret, selection, each edit), highlights following an edit and a broken token, invalid and overlapping ranges, a background per wrapped line, selection over a background, composition, no highlights, the cost test.

## Mutations (each reddened the named tests)
`TextEditorHighlightTests`, each mutation reverted afterwards:
1. `paintLines` given `highlights: []`: reddened the drawn-colours test, invalid/overlap, wrap, selection-over-background and composition tests.
2. The cache check removed (the closure on every prepaint): `theClosureRunsOnlyWhenTheTextChanges`, the composition test and the cost test.
3. Overlap order reversed (the earlier highlight wins): `invalidAndOverlappingRangesAreHandled`.
4. The composition offset shift removed: `compositionKeepsItsUnderlineAndTheHighlightsFollow`.
5. No cuts at highlight boundaries (one piece per line): the drawn-colours, edit, overlap, selection and composition tests.
6. Background filled after the selection: `theSelectionDrawsOverABackground`.
