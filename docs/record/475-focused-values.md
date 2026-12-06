# 475 — Focused values for app-level commands (`FCV-A`..`FCV-H`)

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

`FocusedValueTests` 8 (V1..V8) and `FocusedValueCostTests` 3 (C1..C3); full run 7867 tests in 86 suites.

| Mutation (each reverted after its run) | Reddened |
|---|---|
| M1 `windows.first?.focusedValues` (not the key window) | `switchingTheKeyWindowSwitchesTheValue`, `withNoValueTheItemIsDisabled`, `aFocusedValueFollowsFocusWithinTheWindow` |
| M2 `keyWindowFocusedValues` returns empty | `aMenuItemsActionReachesTheKeyWindowsValue`, `switchingTheKeyWindowSwitchesTheValue`, `aFocusedValueFollowsFocusWithinTheWindow`, `aReadOutsideTheBarsEvaluationIsNil`, `aBarThatReadsNoFocusedValueResolvesNone` |
| M3 fall back to the first window when none is key | `withNoValueTheItemIsDisabled` |
| M4 read every site, not the focused chain | `aFocusedValueFollowsFocusWithinTheWindow` |
| M5 start the chain walk at nil | `aFocusedValueFollowsFocusWithinTheWindow`, `theFocusedValueBeatsTheSceneValueOfTheSameKey`, `writersOnOneElementJoinAndAClassValueKeepsItsIdentity` |
| M6 scene values applied again after the chain | `theFocusedValueBeatsTheSceneValueOfTheSameKey`, `aBarThatReadsNoFocusedValueResolvesNone` |
| M7 `.focused` drops the target's values | `writersOnOneElementJoinAndAClassValueKeepsItsIdentity` |
| M8 the scope stays current after the evaluation | `aReadOutsideTheBarsEvaluationIsNil` |
| M9 resolve in `FocusedValuesScope.run` | `aBarThatReadsNoFocusedValueResolvesNone` |

The first version of `@FocusedValue` read the scope at the call of the getter, so a `Button`'s action saw nil; the wrapper now keeps the values of the evaluation that made it, as the probe's action did (found by `aMenuItemsActionReachesTheKeyWindowsValue`).

## Cost

Measured by the same test bodies on master `b70544ee` and on this branch: a window without a focused value, an idle frame 6 element requests and 504 allocations on both; a bar of commands that declare no `@FocusedValue` 166 allocations on both. With three writes the same 6 requests and 542 allocations; a bar declaring one `@FocusedValue` 186. `FocusRegistry` gained one array word; `theRedoneWorkFieldsAddNothingToAnIdleFrame` read 19,386 bytes against its 19,378 pin, so `bestSeatOrdinal` is an `Int32` sharing a slot with `bestSeatTop`'s `Float` (19,378 again, no pin moved). `Handlers` is still 480 bytes.

## Calls where SwiftUI was unclear

A focused value against a scene value of the same key (the probe has no such arm): the focused chain wins. Two scene values for one key: the later in tree order. A key equivalent AppKit matches inside the `NSMenu` itself sees the last evaluation. `@FocusedValue` in a view body: not offered (divergence 258).
