# 504 — a command item waits out an input method's composition (`fix/menu-chord-waits-for-composition`)

Date 2026-12-11, master `32c45a14`. Ruling `KF-AS` (amends `KF-AR`), class D, divergence 262. Probe `docs/probes/swiftui-menu-chord-composition.swift` (two identical runs).

## Request
Alloy: record 501 / `KF-AR` (PR #519) made a focused field yield any chord a command item binds, also while it holds marked text. Two Alloy tests failed: `CommandPaletteTests.doesNotOpenDuringCompositionInATextField` (⌘⇧P opened the palette over a composition) and `TabsTests.globalKeysWaitOutIMEComposition` (⌘P opened quick-open, moved focus, `commitMarkedText()` returned false).

## Why the field kept the key before #519
`TextEditing.key` returns `KeyOutcome(handled: true)` at once when `state.composition.text` is non-empty ("an input method owns the keys while it composes", `TextEditing.swift` ~150), so `dispatchTextKey` claimed every key, ⌘⇧P included, and the command stage never saw it. A code session is gated the same way (`CodeEditSession.isComposing`). `KF-AR`'s yield sat before that line and so looked the command table up first.

## Probe (macOS 27.2, screen unlocked; no real input method, `KF-AB`'s limit)
A `CommandMenu` item on ⌘⇧P and one on ⌥⌘↓, a `TextField` and a `TextEditor` whose field editor holds marked text (`setMarkedText`): the item RUNS in both chords and both fields; the TextField's marked text survived. So SwiftUI differs from the fix, which is made anyway (a command acting on half-composed text is what Alloy's tests prevent): divergence 262.

## Design
`Window.dispatchTextKey`: `if Self.mayBeAMenuChord(key), !isComposing(target, id), commandItemOwns?(key) == true`. Order: modifier test (free), composition test (`codeSession.isComposing` else `editState(id).composition.text`, the test `dispatchTypedKeyPress` uses), lookup. Plain typing is unchanged and costs nothing; `FieldYieldsMenuChordTests`' cost tests hold unchanged (control 1667 / 1667 allocations, 1 element request).

## Tests
`aCommandItemWaitsOutAnInputMethodsComposition` (3 cases: single-line, vertical, `TextEditor`) in `FieldYieldsMenuChordTests`: with marked text ⌘⇧P and ⌥⌘↓ run no item and the marked text is intact; after the commit the same chords run their items. The shared `addCommands` gained a ⌘⇧P "Palette" item. A `CodeView` session was not given its own test (its gate is the same `isComposing` read).

## Mutation
Remove `!isComposing(target, id)` from the gate: the new test goes red in all three cases (items run mid-composition; the post-commit expectation also fails because the composition was disturbed).
