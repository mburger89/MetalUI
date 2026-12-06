# 474 — Focused values for app-level commands (`FCV-A`..`FCV-H`)

Branch `feat/focused-value`, on master `b70544ee`. Foil opens one window per vault; File > New Page must reach the key
window's vault. MetalUI had app-level `Commands` and no focused values.

## Probe (`docs/probes/swiftui-focused-value.swift`, two identical runs, screen unlocked)

A SwiftUI `App` with three `Window`s and a `CommandMenu` whose item reads `@FocusedValue` of a scene, a field and a
region key and is `.disabled(scene == nil)`; the probe presses the item after each step (a first run with the screen
locked had no key window and is void). Found: the `Commands` body is re-read at every step; `focusedSceneValue` is read
whenever its window is key, focus or none; `focusedValue` is read only while the modified view or a view inside it is
focused (a container's value while a descendant is, never a sibling's); the new key window's values replace the old at
once and a window keeps its focus while not key; a key window with no values and no key window read `nil` and the
item is disabled.

## Design

`FocusedValueKey`, `FocusedValues` (key subscript), `focusedValue(_:_:)`, `focusedSceneValue(_:_:)` (on `StyledElement`,
the proposal vocabulary and `KeyboardModifier`) and `@FocusedValue` (`FocusedValues.swift`). The writes ride on
`FocusBindingTarget` (now with an optional `@FocusState` and an array of entries), so `Handlers` keeps its 480 bytes
and the retained journal replays them with its existing `.binding` record. `FocusRegistry` keeps the sites in tree
order; `Window.focusedValues` resolves scene values then the focused chain. `App.evaluateMenuBar` runs the commands
inside `focusedValuesScope`, which resolves the key window's values (the first window reporting `.key`) at the first
read. `Commands` is closed, so `@FocusedValue` is a local in the builder; elsewhere it reads `nil` (divergence 258).
Rulings `FCV-A`..`FCV-H` in `docs/superpowers/2026-12-05-focused-values-decisions.md`.

## Tests and mutations

PLACEHOLDER
