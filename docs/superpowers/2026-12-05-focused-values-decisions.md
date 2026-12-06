# Focused values — decisions

Rulings for Foil phase 2 plan task 7 (user request 2026-12-05, `~/Developer/worktrees/Foil/phase2-plan/docs/superpowers/plans/2026-12-05-foil-phase2-vault-shell.md`): a notes app
that opens one window per vault needs an app-level menu command (New Page, Quick Open) to act on the key window's
vault. Prefix `FCV-` (`FV-` is the first-value prefix). Probe: `docs/probes/swiftui-focused-value.swift` (`S0`..`S11`,
two identical runs). Record: `../record/476-focused-values.md`. Branch `feat/focused-value` from `b70544ee`.

**Next unused id: `FCV-I`.**

## FCV-A — `focusedValue` is read while its element or one inside it holds focus (class A)

Probe `S2`..`S4`: the value on the focused element, and on a container around it, is read; a value on a sibling that
holds no focus never is; resigning focus clears it. `Window.focusedValues` reads the last frame's registry along the
focused element's ancestors, innermost first.

## FCV-B — `focusedSceneValue` is read while its window is key (class A)

Probe `S1`, `S4`: read whatever is focused inside the window, nothing focused included. A `focusedValue` on the focused
chain for the same key wins over a scene value (the probe has no same-key arm: **MetalUI's call**, a focused value is
the more specific). Two scene values for one key: the later in tree order wins (also unprobed).

## FCV-C — storage rides on `Handlers.focusBinding`

The values are an array on `FocusBindingTarget` (empty, no allocation, for every element that writes none), so
`Handlers` does not grow (its size is pinned at 480) and the retained journal's `.binding` record carries them with no
new case; `.focused(_:)` and `.focusedValue` on one element join. `FocusBindingTarget.state` became optional.
`FocusRegistry` holds one array of sites, in tree order.

## FCV-D — writers

`focusedValue(_:_:)` and `focusedSceneValue(_:_:)` take SwiftUI's `WritableKeyPath<FocusedValues, Value?>` and a
`Value?`; `nil` publishes nothing; a later write of the same key on one element replaces. They do not make the element
focusable. On `StyledElement`, on `ProposalElementGroup` (one `KeyboardModifier` layer) and on `KeyboardModifier`.

## FCV-E — `@FocusedValue` reads inside a menu-bar evaluation (divergence 258)

`Commands` is closed in MetalUI, so there is no `struct: Commands` to hold the wrapper: it is written as a local in
`commands(content:)`'s builder (`@FocusedValue(\.vault) var vault`). `App.evaluateMenuBar` makes `focusedValuesScope`
current for the evaluation and the scope resolves the key window's values when the first wrapper is made (the wrapper keeps them, so a
`Button`'s action that reads it later sees the evaluation's values, as the probe's action did), so a bar that
declares none asks the key window nothing. Read anywhere else (a view body, a stored property) it is `nil`: divergence 258.

## FCV-F — the key window

The first window whose `controlActiveState` is `.key` (AppKit's key window, SDL's focused window); with none, every
read is `nil` and a `.disabled(value == nil)` item is disabled (probe `S11`; a key window that publishes nothing, `S8`).

## FCV-G — when it updates

Values are those of the last completed frame; a menu opening, a keystroke at the command stage (`MN-J`) and the drawn
bar's open re-evaluate the commands, so the item's title, enabled state and action follow the key window and focus
(probe: the Commands body re-evaluated at every step). A key equivalent AppKit matches in the NSMenu itself, when the
host view is not the first responder, sees the items of the last evaluation as every toggle does.

## FCV-H — cost

A window that writes no focused value runs no new code per frame: the registry's array stays empty and the target
field is never set. A window that writes some costs no element request. Pinned by `FocusedValueCostTests`.

## Carried

- `@FocusedBinding`, `@FocusedObject`/`focusedObject`: not needed by Foil (owner none).
- `@FocusedValue` in a view body (divergence 258).
- A custom `Commands` type (`Commands` is closed, `MN-I`).
