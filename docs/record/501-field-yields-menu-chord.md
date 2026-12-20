# 501 — a focused field yields a chord an enabled command binds (`fix/field-yields-menu-chord`)

Date 2026-12-10, master `974ed103`. Ruling `KF-AR`, class A, divergence 261 (a plain key's item). Probe `docs/probes/swiftui-menu-chord-field.swift` (`MODE=items` / `MODE=none`, two identical runs each).

## Request
Alloy: a menu item "Next Repo" on ⌥⌘↓ (and "Previous Repo" on ⌥⌘↑) does nothing while the composer `TextField` is focused; the same command from the palette works. Alloy's reading: `MetalHostView.performKeyEquivalent` offers every ⌘ key to the window first and `TextEditing` takes ⌘↓, ⌥ included, as move-to-end.

## Verification of the reading (source)
Confirmed. `performKeyEquivalent` (`AppKitPlatform.swift`) hands any ⌘ keyDown to `onInput`; `Window`'s key stages run `dispatchTextKey` (field editing) before `dispatchShortcut` and `dispatchCommandShortcut`; `TextEditing.key`'s `toEdge` tests `.command` only, so ⌥⌘↓ is ⌘↓ and is handled even with the caret at the end. The command stage never saw the key.

## Probe findings (macOS 27.2, full text in the probe header)
A menu item wins in every arm, in a `TextField` and a `TextEditor`: ⌥⌘↓, ⌘↓, ⌥⌘↑, a plain ↓ and ⌘← each ran their item and moved no caret. A disabled item takes its key too (⌘→: nothing ran, no caret move). With no item: ⌘↓ to the end, ↓ down a line, ⌘← to the start, ⌘→ to the line end, and ⌥⌘↓/⌥⌘↑ do nothing. The probe first printed nothing: a positional `items` argument is taken by AppKit as a file to open and no window opens; the mode is an environment variable now.

## Design
`dispatchTextKey` returns false for a keystroke that any command item binds, enabled or disabled, when ⌘ or ⌃ is held or ⌥ is held on a non-text key (`Window.mayBeAMenuChord`) (`Window.commandItemOwns`, set by `App.openWindow`: `App.commandItemOwns` evaluates the menu bar once and checks `MenuBarModel.shortcuts` and the new `disabledShortcuts`). The key then reaches the command stage, which runs an enabled item; a disabled item's key stays unclaimed so AppKit's main menu swallows it. `TextEditing.key` treats ⌥⌘↑/↓ as unhandled on macOS (not move-to-edge). Plain keys never ask (a first version tested the modifiers with an array literal and cost +8 allocations a keystroke; three `contains` calls cost none). Button shortcuts keep their order (not probed). One window path, so the drawn menu bar on SDL takes the rule too.

**Carried, divergence 261:** a plain key's item (↓) and an item on an ⌥-printable chord win in SwiftUI but not here; the lookup costs the menu bar's evaluation (+306 allocations a key). **Review fix:** the first gate included a bare ⌥, which made ⌥e, ⌥a and ⌥2 typing cost 2324 allocations for three keys against master's 1406 (same test, the check forced off); the gate is now ⌘ or ⌃, or ⌥ on a non-text key, and ⌥-typing costs master's exactly (measured with an ⌥← item in the app: 1 request, 1535 allocations both). ⌃A and ⌃E still look: +306 allocations each (2694 against 2082 for five keys), measured and left.

## Tests (`FieldYieldsMenuChordTests`, 8 functions, 17 cases)
Alloy's ⌥⌘↓/⌥⌘↑ items and a ⌘↑ item (a chord the field itself takes) over a single-line field, a vertical field and a `TextEditor`: the item runs, the caret stays; ⌘↓ and ⌘← with no item still move; a disabled ⌘→ item leaves the caret and runs nothing; ⌥⌘↓/↑ with no item move nothing; plain ↓ and ⇧← make no lookup (counter); an item on ⌥← wins over the field; ⌥e, ⌥a and ⌥2 typed cost the control's (1 request, 1535 allocations both); a real `AppKitPlatform` window's `performKeyEquivalent` runs the item with the caret unmoved and still moves for ⌘↓; the cost test (a focused field under a plain arrow, typed text, a backspace and a frame: 1 element request, allocations at most a same-process control with `commandItemOwns` nil, master's path: 462 against 462 here). The first version pinned absolute counts (677, 1535) and failed on CI's runner, which allocates differently; both cost tests now pin against the control.

## Mutations (each reddened the named tests)
- Never yield (`== false` form): `aChordNoItemOwnsStillMovesTheCaret`, `aDisabledItemTakesTheFieldsKeyAndRunsNothing`, the AppKit test.
- Yield always: `aChordNoItemOwnsStillMovesTheCaret`, the AppKit test, `plainTypingAndArrowsNeverConsultTheCommandTable`.
- Check disabled out (`&& false`): `anItemOnAChordTheFieldTakesWinsOverTheField` (3 cases), `aDisabledItemTakesTheFieldsKeyAndRunsNothing`.
- Leave a disabled item's shortcut out of `MenuBarModel.number`: `aDisabledItemTakesTheFieldsKeyAndRunsNothing`.
- Drop the modifier test: `plainTypingAndArrowsNeverConsultTheCommandTable`.
- `mayBeAMenuChord` always true: `plainTypingAndArrowsNeverConsultTheCommandTable`, both cost tests (463 to 1160 and 1535 to 2582 against the control).
- Gate on a bare ⌥ again: `aFocusedFieldTakingOptionTypedCharactersCostsWhatItDid` (1535 to 2582 against the control).
- Never look up for ⌥ (`guard false`): `anItemOnAnOptionArrowWinsOverTheField` (3 cases), the ⌥-typing cost test passes (it is the cost floor).
- Disable the ⌥⌘ guard in `TextEditing.key`: `anOptionCommandVerticalArrowWithNoItemMovesNothing`.

## Cost
Both cost tests pin elements requests exactly (1) and allocations at most a same-process control with the lookup unset (master's path); measured 462 against 462 and 1535 against 1535. No pin or ceiling moved.
