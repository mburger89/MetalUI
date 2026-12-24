# 528 — Writing `AXValue` on a text field changes the text

2026-12-24, branch `fix/text-field-ax-value`, from master `8f4cf5c19`, merged up onto record 523 (master `4ee632c4`), then onto record 527 (master `bcfce5a2`). Ruling `AB-AI` (accessibility bridge decisions).

## The report

Bismuth: in its message box (a vertical `TextField`), setting `AXValue` through accessibility reported success and the
text did not change; key input worked. Assistive tools and dictation helpers that write the value fail that way.

## Cause

`AppKitAccessibilityElement` overrode `setAccessibilityValue(_:)` for the split divider (`HS-K`), and its selector gate
answered `nil` (the superclass's default) for every other node. An overridden setter is allowed by default, so every
element claimed a settable `AXValue` and dropped a string.

## Probe

`docs/probes/swiftui-text-field-ax-value.swift`, two identical runs, in process on a locked screen (an out-of-process
client found no window there). Its header holds the read; the choices that follow are `AB-AI`, divergence 269.

## What changed

- `AccessibilityActions.setText`; `AccessibilityRequest.setText`, `.replaceSelectedText`, `.setSelectedTextRange`
  (migration in `docs/migration.md`).
- The tree builder advertises `.setText` for a registered text input target that is neither a terminal's nor a
  `CodeView`'s, and asks `Window` for the selection (a `TextEditor` always, a field while focused).
- `Window` writes through `TextEditing.write` and the field's own `applyEdit`: binding, `onChange`, one undo group,
  caret at the end, no `onSubmit`, focus unmoved, no undo copy of an unfocused secure field.
- AppKit: the value, selected text and selected range setters, and `false` wherever they would do nothing.
- AccessKit (`Backends/SDL`): `SET_VALUE` with a string, `REPLACE_SELECTED_TEXT`; strings copied out of the request.
  `SET_TEXT_SELECTION` needs text runs, not published.
- `TestElement`: `TestWindow.setAccessibilityValue(_:on:)` with a `String`.

## Tests

`TextFieldAccessibilityWriteTests` (root) and `AccessKitTextWriteTests` (SDL). `AccessibilityAuditTests` rows for the
fields and editor gained `.setText`; `everyReaderOfTheFocusedElementIsNamed` gained `WindowAccessibility.swift`;
`AccessKitSplitterTests` no longer expects a string `SET_VALUE` to be ignored.

Cost (`SWIFT_DETERMINISTIC_HASHING=1`, a focused vertical field, button and text), against the same window with the
selection skipped: without a client idle 1071 allocations and a typed key 971, both equal; with one, 1243 and 1143,
both equal; 5 element requests in all eight.

Mutations, each reddening named tests: nothing advertised and AppKit's old file (unfixed behaviour, 8 tests);
`applyEdit` dropped; the write recorded as typing; secure history kept; selection requests allowed with no published
selection; UTF-16 units counted as characters; a range past the end accepted; the selection not published to the
binding; an unfocused field publishing a selection; a `CodeView` advertised; AppKit's default setter answer; AppKit
ignoring the string; the selection allocating. One mutation stayed green, advertising a disabled field: a disabled field
registers no input target, so that condition was redundant and was removed.

Full run on the tree merged with record 527: 8344 tests in 94 suites, eight issues in seven exact allocation pins that
read lower than pinned on this Mac (record 520's list), nothing else; the cost lines there read 1065, 965, 1237, 1137,
each equal to its control.

## Carried

No selected-text-changed notification on a caret move; `CodeView` and `TerminalView` text not writable; AccessKit
publishes no selection; a `TextEditor` never edited has its caret at the start (SwiftUI's reports the end).
