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

`TerminalView(fallbackFonts: [TerminalFallbackFont] = [])`, public, class M. `TerminalFallbackFont(contentsOf:)` or
`(data:)`. In `TerminalGlyphCache.shape`, only when a font was supplied, a placement that contains glyph 0 or a
`LastResort` key is placed again by each supplied font in order; the first with every glyph wins, with the baseline of
the primary font's `M` (the fonts' ascents differ). Loading is lazy and once per font per cache: `FontDataRegistering`
(`package`, `MetalUITextSystem`), CoreText by `CTFontManagerRegisterGraphicsFont` (process scope, idempotent), portable by
`PortableFontResolver.registerOutsideCascade` (PostScript-name dedup, never in another face's fallbacks), then resolved by
PostScript name. An unreadable source is skipped. The view's equality and the model's cache key include the list.

No font is bundled (the symbols font is 2.5 MB; every app would pay). Symbols Nerd Font Mono: SIL OFL 1.1 for the
glyph sets of its sources plus MIT for the patcher, about 2.5 MB as `SymbolsNerdFontMono-Regular.ttf` in the
"NerdFontsSymbolsOnly" archive. Left for a later decision.

Terminal.app's answer was not measured (no GUI keystrokes); CoreText's own is the `LastResort` box above. No SwiftUI
analogue, so no probe and no divergence label (1095 unused).

## Cost

With none supplied, `shape` adds one `isEmpty` test per new cluster, and ASCII takes its flat-table path unchanged: the
same lookups and allocations as master (`steadyAsciiShapesNothingAndAllocatesNoMoreWithOrWithoutAFont`: a warm frame
shapes 0 clusters with or without a font, the font stays unloaded). The glyph cache's entry tables are the existing ones.
The view gained one array field, compared in `==`.

## Tests

`FallbackFontTests` (7 functions, both systems on macOS, portable elsewhere), over a 1.1 KB CC0 font built with
fontTools' `FontBuilder` (family "MetalUI Test Symbols", U+E0A0 and U+F0001) embedded as base64 so `Tests/Fonts` is
untouched.

Mutations, each reverted after its run: the replacement dropped (`placed = supplied` removed) reddened
`aMissingPrivateUseCodePointDrawsFromTheSuppliedFont` and `aSuppliedFontIsLoadedOnceAndOnlyWhenNeeded` on both systems; the
primary baseline dropped reddened `theGlyphIsOnThePrimaryFontsBaselineAndAnUnfoundOneStaysMissing`; the per-font memo
removed reddened the same two (a font registered per cluster); the `LastResort` test removed reddened the first and
fourth on CoreText only; every placement counted missing reddened `aCodePointThePrimaryFontHasStillDrawsFromThePrimary`
and the first. The no-font arms hold by construction and by `withNoSuppliedFontAMissingGlyphIsMastersMissingGlyph`.
