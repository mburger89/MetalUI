# 531 — a focused button's ring follows its label's content shape (`fix/plain-button-focus-ring`)

Date 2026-12-26, merged up onto master `f1e4a69a` (records 530, 532 to 535). Ruling `IX-AK` (class A), divergence 271. Reported by Bismuth.

## Report
A `.buttonStyle(.plain)` button whose label is `Text("A").padding(6).background(Color.accentColor).cornerRadius(7)`
draws a square focus ring.

## What SwiftUI does (`docs/probes/swiftui-focus-ring-shape.swift`)
The same: the ring is square. `cornerRadius`, `clipShape` and `background(in:)` never move it; a content shape on the
label does (`.contentShape(.focusEffect, shape)` and the plain `.contentShape(shape)`); one written on the `Button`
does not; `.focusEffectDisabled()` removes it; under a padding the ring fits the shaped inner view. An explicit
`.contentShape(.interaction, shape)` rounds the ring too (arm `A6b`), so MetalUI's does: the ring is the `.focusEffect`
shape, else the interaction shape. (The first version of the branch kept `.interaction` to hit testing; the probe arm
overruled it.)
Arm masks: two identical runs.

## Fix
`ContentShapeKinds` and `contentShape(_:_:)`, and the ring follows the label root's shape (`IX-AK`). `Button.prepaint`
gathers the shape (`Frame.gatheringRingShape`), keeps it in its `PrepaintState`, and `paint` names it while its box
draws; `paintDecoration` draws the focus border in it. A proposal chain spells it through `ContentShapeModifier`.

## Tests
`PlainButtonFocusRingShapeTests`, 16. Red against master's sources: `thePlainButtonRingFollowsTheLabelsContentShape`
(its shaped arm; the rest use API master does not have).

Mutations, each red in the named test (`…` abbreviates the name):

| mutation | red |
|---|---|
| `.focusEffect` does not beat the interaction shape | `theFocusEffectAndTheInteraction…`, `aProposalTapOrGesture…`, `aProposalChain…` |
| an explicit `.interaction` does not shape the ring | `theFocusEffectAndTheInteraction…` |
| no size check | `aShapeThatDoesNotFill…`, `aCustomStylesRootShape…` |
| the last shape wins | `theOutermostShape…` |
| the button's own shape counts | `aShapeThatDoesNotFill…` |
| no ledger entry / replay does not offer | `aReplayedEquatableLabel…` |
| paint ignores the shape / registration does not offer | 12 and 11 of the tests |
| a custom style gathers nothing | `aCustomStylesRootShape…` |
| the proposal wrapper does not offer | `aProposalChain…` |
| a path drawn as a rectangle | `aPathShape…` |
| the shape used outside the focus slot | `anUnfocusedButtonsBorder…` |
| `.focusEffect` shapes the hit region | `aFocusEffectShapeLeaves…` |
| the tap wrapper's kinds spelling does nothing | `aProposalTapOrGesture…` |

## Cost
An idle redraw of eight `.plain` buttons, debug, `SWIFT_DETERMINISTIC_HASHING=1`, the least of three windows. Every arm
asks 32 elements. Master's sources (`f1e4a69a`) measured under the same test:

The cost test's control is `.contentShape([], shape)`, which names no kind and shapes nothing.

| label | master unfocused / focused | branch unfocused / focused |
|---|---|---|
| no shape | 3245 / 3264 | 3245 / 3264 |
| `.contentShape(shape)` | 3277 / 3296 | 3277 / 3304 |

The 8 are the one ring drawn in a shape. `Hitbox`, `Handlers` and `Frame` gain no byte.
A first version cost one allocation a shaped button: a debug build allocates to test an optional closure for nil, so
`ContentShape` stores `shapesRing`.

## The first CI run
The proposal chain's two new overloads are `@_disfavoredOverload`. Without it they changed overload resolution for a
chain that already compiled (`TabStrip`'s `.frame(…).contentShape(Rectangle())`): element requests rose (a shaped
strip 76 to 100) and sixteen tab-strip pins failed. With it such a chain resolves as on master.

## Found, not fixed
- The plain button's hit area ignores its label's content shape.
- `focusEffectDisabled` is not offered.
- A `.focusable()` view's own focus ring is not shaped.
