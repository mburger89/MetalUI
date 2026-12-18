# 506 — a shape background on a legacy element keeps the modifier chain open (`fix/shape-background-chaining`)

Date 2026-12-18, master `90fa8285`. Ruling `TE-AY` (next `TE-AZ`), class A, no divergence (label 263 unused), no probe (SwiftUI's `background(_:in:)` is an ordinary view).

## Symptom (MetalFlow)
`Text("Needs you 3").padding(..).background(Palette.warn, in: Capsule())` accepted no further modifier. Compiler: `referencing instance method 'accessibilityIdentifier' on 'ModifiedContent' requires that 'Text' conform to 'ProposalElementGroup'` (and the same for `onTapGesture`, `padding`, `opacity`, `accessibilityLabel`, `clipShape`, `onHover`).

## Cause and fix
See `TE-AY`. `BackgroundModifier` over a legacy primary is an `Element` of neither vocabulary; `StyledElement.background(_:in:)` (six forms) adopts the receiver as `LegacyContent`.

## Item 4 (Color ternary)
Not reproduced as a MetalUI fault: both operands `Color` compile in `.foregroundColor`, `.foregroundStyle` and a nested ternary in the shapes of `CandidateCard` and `DiffViewer`. MetalFlow's `Palette` members are plain `Color`. The failure it saw is the type checker's complexity limit in a long builder chain; its `let c: Color = ...` workaround is right. No code change.

## Tests and mutations
`ShapeBackgroundChainTests` 2: the compile guards (eleven chains, the ternaries) and the behaviour test (tap counted, identifier found, overlay rect present, capsule fill at the unchained form's bounds). Mutations: (M1) the six `StyledElement` forms removed: the compile guards fail to build with the reproduced error (the pre-fix state); (M2) the `Color` form filling `Color.clear`: the behaviour test reddens (`a.count == 1 && b.count == 1`, no capsule fill). The cost: no frame path touched; a window with no shape background on a legacy element builds the same code (the `ElementGroup` forms and every proposal chain are unchanged), so no cost test.

## Verification
Filtered `ShapeBackgroundChainTests` 2 of 2, lint and the inventory scripts print nothing (no new public type; the six overloads are documented members of the existing `shape-background` row).
