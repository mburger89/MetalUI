# 501 — a focused field yields a chord an enabled command binds (`fix/field-yields-menu-chord`)

Date 2026-12-10, master `974ed103`. Ruling `KF-AR`, class A once the probe runs (**probe pending: the screen was locked**), no divergence. Probe `docs/probes/swiftui-menu-chord-field.swift` (committed, RECORDED block empty).

## Request
Alloy: a menu item "Next Repo" on ⌥⌘↓ (and "Previous Repo" on ⌥⌘↑) does nothing while the composer `TextField` is focused; the same command from the palette works. Alloy's reading: `MetalHostView.performKeyEquivalent` offers every ⌘ key to the window first and `TextEditing` takes ⌘↓, ⌥ included, as move-to-end.

## Verification of the reading (source)
Confirmed. `performKeyEquivalent` (`AppKitPlatform.swift`) hands any ⌘ keyDown to `onInput`; `Window`'s key stages run `dispatchTextKey` (field editing) before `dispatchShortcut` and `dispatchCommandShortcut`; `TextEditing.key`'s `toEdge` tests `.command` only, so ⌥⌘↓ is ⌘↓ and is handled even with the caret at the end. The command stage never saw the key.

## Design
`dispatchTextKey` returns false for a keystroke with ⌘, ⌃ or ⌥ held that an enabled command binds (`commandShortcuts?()`, `KeyboardShortcut.matches`, the lookup `dispatchKeyPress` makes for `KF-X`). The key then reaches the command stage. Plain keys and ⇧ letters never evaluate the table (the first version tested the modifiers with an array literal and cost +8 allocations a keystroke; three `contains` calls cost none). Button shortcuts keep their order. One window path, so the drawn menu bar on SDL gets the rule too.

## Probe
Written (`swiftui-menu-chord-field.swift`, `items` and `none` modes, a real `NSApp.sendEvent` into its own window), compiles, did not run: `CGSSessionScreenIsLocked = Yes`, no `onAppear`, no output. The rule is AppKit's documented order until it runs; the ruling and this record are marked pending.

## Tests (`FieldYieldsMenuChordTests`, 6 functions, 11 cases)
Alloy's ⌥⌘↓ and ⌥⌘↑ over a single-line field, a vertical field and a `TextEditor`: the item runs, the caret stays; ⌘↓ and ⌘← with no item still move (to the end, to the line start); a disabled ⌘→ item leaves the key to the field; plain ↓ and ⇧← make no table lookup (lookup counter); a real `AppKitPlatform` window's `performKeyEquivalent` runs the item with the caret unmoved and still moves for ⌘↓; the cost test (focused field under a plain arrow, typed text and a frame: 1 element request, 677 allocations, equal to master's 677).

## Mutations (each reddened the named tests)
- Remove the command check: `anOptionCommandArrowItemWinsOverAFocusedField` (3 cases), `aRealHostViewOffersAnOwnedChordToTheCommandNotTheField`.
- Decline every modified key: `aChordNoItemOwnsStillMovesTheCaret`, `aDisabledItemDoesNotTakeTheFieldsKey`, the cost test, the AppKit test.
- List a disabled item's shortcut (`Commands.swift` `number`): `aDisabledItemDoesNotTakeTheFieldsKey`.
- Look the table up for every key: `plainTypingAndArrowsNeverConsultTheCommandTable`, the cost test.

## Cost
Master measures 1 element request and 677 allocations for the cost test's step; the branch 1 and 677. No pin or ceiling moved.
