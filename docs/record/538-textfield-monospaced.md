# 538 — `.monospaced()` in text fields, and `.fontDesign(_:)`

2026-12-28, branch `fix/textfield-monospaced`, from master `989d2ee2`. Ruling `TM-I` (text view modifiers decisions), class A; divergence 274.

## The gap

Bismuth: a `TextField` could not be given the monospaced system font. `.font(.system(.body, design: .monospaced))` already worked
(`TextField.font(_:)`, and a container's `.font`); `.monospaced()` was ignored by `TextField`, `SecureField` and `TextEditor`, and
`.fontDesign(_:)` did not exist.

## Probe

`docs/probes/swiftui-textfield-monospaced.swift`, two identical runs: the AppKit view SwiftUI makes and its field editor. Recorded in its
header; `TM-I` states what it found.

## What changed

- `TextField.resolvedFont` and `TextEditor.resolvedFont` pass the view-level `monospaced`.
- `ElementGroup.fontDesign(_:)`: `TextRichFields.design`, `EnvironmentValues.textFontDesign` (a non-nil write clears an outer `monospaced`),
  read in `resolveTextStyle`; `Font.descriptor(design:)` replaces the font's design, a custom face included.

## Tests

`FontDesignTests` (6, CoreText) and `FontDesignCostTests` (1).

## Mutations

Each reddened a named test, then was reverted:

- `TextEditor.resolvedFont` dropping the view-level `monospaced`: `monospacedAndFontDesignReachATextEditor`.
- A design write leaving the outer `monospaced`: `theNearestOfMonospacedAndFontDesignWins`.
- A design leaving a custom font alone: `aDesignReplacesACustomFontAndMonospacedDoesNot`.
- `TextField.resolvedFont` dropping the view-level `monospaced`: `monospacedReachesAFieldAndASecureField`,
  `theNearestOfMonospacedAndFontDesignWins`.
- The font's own design beating the override: `fontDesignOverridesTheFontsOwnDesign`.

## Cost

A page of texts, fields, a secure field and an editor with neither modifier asks master's 8 element requests on an idle frame and after a click;
7,304 and 7,321 allocations, the same as measured over master's sources (the control under `.lineSpacing(0)`: 7,307 / 7,324).
`theRedoneWorkFieldsAddNothingToAnIdleFrame` reads 19,098 bytes before and after (its 222 allocation pin reads 215 on this Mac, as with master's
sources), so the field stays in `TextRichFields`. No pin or ceiling moved.

## Found, not done

`Text.fontDesign(_:)` (the `Text`-returning form). The other view-level rich modifiers still stop at fields (`TM-H`).
