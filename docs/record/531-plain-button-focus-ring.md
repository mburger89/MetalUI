# 531 — a focused button's ring follows its label's content shape (`fix/plain-button-focus-ring`)

Date 2026-12-25, master `ffde17075`. Ruling `IX-AK` (class A), divergence 271. Reported by Bismuth.

## Report
A `.buttonStyle(.plain)` button whose label is `Text("A").padding(6).background(Color.accentColor).cornerRadius(7)`
draws a square focus ring.

## What SwiftUI does (`docs/probes/swiftui-focus-ring-shape.swift`)
The same: the ring is square. `cornerRadius`, `clipShape` and `background(in:)` never move it; a content shape on the
label does (`.contentShape(.focusEffect, shape)` and the plain `.contentShape(shape)`); one written on the `Button`
does not; `.focusEffectDisabled()` removes it; under a padding the ring fits the shaped inner view.

## Fix
`ContentShapeKinds` and `contentShape(_:_:)`, and the ring follows the label root's shape (`IX-AK`). `Button.prepaint`
gathers the shape (`Frame.gatheringRingShape`), keeps it in its `PrepaintState`, and `paint` names it while its box
draws; `paintDecoration` draws the focus border in it. A proposal chain spells it through `ContentShapeModifier`.

## Found, not fixed
- The plain button's hit area ignores its label's content shape.
- `focusEffectDisabled` is not offered.
- A `.focusable()` view's own focus ring is not shaped.
