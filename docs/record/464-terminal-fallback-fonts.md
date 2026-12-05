# 464 — Terminal fallback fonts (`TRM-BS`)

Branch `fix/terminal-nerd-font-fallback`, on master `108a3e86`. Alloy's gap: a powerline prompt's U+E0A0 (and the Nerd
Font private-use ranges) draw as an empty box in `TerminalView`; Ghostty draws them through a built-in Nerd Font
symbols fallback.

## Why E0B0 worked and E0A0 did not

`SyntheticGlyphs` draws U+E0B0..E0BF (and box drawing, blocks, braille) as sprites in the cell, with no font. Every other
cluster is placed by the text system in the terminal's face. Measured on macOS 27.2 with `CoreTextTextSystem`: Menlo and
SF Mono place U+E0A0, U+F015 and U+F0001 as glyph 4 of the `LastResort` font (the box), with no cascade font covering
them. The portable system gives glyph 0. Neither text system had an API to add a font after creation (the portable
resolver's `register(_:)` exists, but registers into the cascade of fonts resolved later and is the app's to call before
the window exists; CoreText had nothing).

## Design

`TerminalPalette.fallbackFonts: [TerminalFallbackFont]` (default `[]`), public, class M. `TerminalFallbackFont(contentsOf:)` or
`(data:)`. In `TerminalGlyphCache.shape`, only when a font was supplied, a placement that contains glyph 0 or a
`LastResort` key is placed again by each supplied font in order; the first with every glyph wins, with the baseline of
the primary font's `M` (the fonts' ascents differ). Loading is lazy and once per font per cache: `FontDataRegistering`
(`package`, `MetalUITextSystem`), CoreText by `CTFontManagerRegisterGraphicsFont` (process scope, idempotent), portable by
`PortableFontResolver.registerOutsideCascade` (PostScript-name dedup, never in another face's fallbacks), then resolved by
PostScript name. An unreadable source is skipped. The palette's equality (so the view's) and the model's cache key include the list.

No font is bundled (every app would pay its size). Symbols Nerd Font Mono is in the Nerd Fonts project's
"NerdFontsSymbolsOnly" release; an app that ships it must check and comply with the licenses included in that release.

Checked 2026-12-05 against `ryanoasis/nerd-fonts` release v3.5.1 (published 2026-08-21), for an app deciding whether to
bundle it; this is not a legal review:

- Sizes: `SymbolsNerdFontMono-Regular.ttf` 2,610,012 bytes, `SymbolsNerdFont-Regular.ttf` 2,538,772 bytes; the release's
  `NerdFontsSymbolsOnly.zip` 3,055,824 bytes and `.tar.xz` 2,362,384 bytes.
- Licenses: the folder's `LICENSE` is MIT (Ryan L McIntyre, 2014). Its `README.md` lists each icon set's own licence:
  Codicons and Font Awesome CC BY 4.0 (attribution), Material Design Apache 2.0, Pomicons OFL 1.1 with a reserved font
  name, Weather Icons OFL 1.1, Devicons, Octicons, Seti, Powerline, Power Symbols and Font Awesome Extension MIT, and
  Font Logos listed as "unlicensed".
This record states no license and no size. Left for a later decision.

Terminal.app's answer was not measured (no GUI keystrokes); CoreText's own is the `LastResort` box above. No SwiftUI
analogue, so no probe and no divergence label (1095 unused).

## Cost

With none supplied, `shape` adds one `isEmpty` test per new cluster, and ASCII takes its flat-table path unchanged
(`steadyAsciiShapesNothingAndAllocatesNoMoreWithOrWithoutAFont`: a warm frame shapes 0 clusters with or without a font,
the font stays unloaded). The glyph cache's entry tables are the existing ones.

**Steady frames of a `TerminalView`, master `108a3e86` against this branch** (`TerminalFallbackCostTests`, a focused
view under `TermRig`, `SWIFT_DETERMINISTIC_HASHING=1`, the second of two measurements; counted with `countAllocations`):

| Frame | Element requests | Allocations |
| --- | --- | --- |
| idle redraw (`setNeedsRedraw` and a tick) | master 0, branch 0 | master 545, branch 545 |
| after one line of ASCII output | master 0, branch 0 | master 97, branch 97 |

The first version stored `fallbackFonts` on `TerminalView` and its internal field and measured 546 and 547 on the idle
frame (+1 per view type; an `Int8` field, an optional and a class reference did the same, so it is the count of stored
properties, not the type or the comparison), so the list moved onto `TerminalPalette`, a field the view already stores:
master's numbers exactly. The test pins them.

## Tests

`FallbackFontTests` (7 functions, both systems on macOS, portable elsewhere), over a 1.1 KB CC0 font built with
fontTools' `FontBuilder` (family "MetalUI Test Symbols", U+E0A0 and U+F0001) embedded as base64 so `Tests/Fonts` is
untouched.

Mutations, each reverted after its run: the replacement dropped (`placed = supplied` removed) reddened
`aMissingPrivateUseCodePointDrawsFromTheSuppliedFont` and `aSuppliedFontIsLoadedOnceAndOnlyWhenNeeded` on both systems; the
primary baseline dropped reddened `theGlyphIsOnThePrimaryFontsBaselineAndAnUnfoundOneStaysMissing`; the per-font memo
removed reddened the same two (a font registered per cluster); the `LastResort` test removed reddened the first and
fourth on CoreText only; every placement counted missing reddened `aCodePointThePrimaryFontHasStillDrawsFromThePrimary`
and the first. A stored `Int8` added to `TerminalView` reddened `aTerminalWithNoFallbackFontCostsMastersSteadyAndOutputFrames` (idle allocations 546, not 545). The no-font arms hold by construction and by `withNoSuppliedFontAMissingGlyphIsMastersMissingGlyph`.
