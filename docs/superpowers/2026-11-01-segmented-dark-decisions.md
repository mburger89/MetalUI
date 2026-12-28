# Segmented picker selected fill in dark - decisions

Rulings for the selected segment of a segmented `Picker` in the dark theme (MetalFlow's report: it read as *less* selected). Prefix `SD-`. Branch `fix/segmented-dark`. Code:
`Sources/MetalUI/Picker.swift` (`PickerScope.selectedSegmentFill`, `TaggedElement.makeChrome`); tests: `Tests/MetalUITests/SegmentedPickerFillTests.swift`; probe:
`docs/probes/swiftui-segmented-dark.swift`. Record: `../record/187-segmented-dark.md`. **Next unused: `SD-H`.** No divergence label was taken by SD-B; `SD-F` takes 273 (record 533).

## SD-A - the probe, and what could not be sampled

**Cause (measured).** The track paints `.surfaceSecondary`, the selected segment `.surface`, unselected segments nothing. `Theme.light`: 0xFFFFFF on 0xE4E7EC (lighter: reads selected).
`Theme.dark`: 0x161C2E on 0x27304A (**darker**: reads unselected).

**Probe.** `docs/probes/swiftui-segmented-dark.swift`, a SwiftUI `Picker(.segmented)` and an `NSSegmentedControl` in `NSAppearance` aqua and darkAqua. **No native pixels were obtained.**
Three instruments each failed in this session: `cacheDisplay(in:to:)` and `NSSegmentedCell.draw(withFrame:in:)` into a bitmap and `CALayer.render(in:)` all draw nothing on macOS 27 (the control
draws in the window server's layer tree), and `screencapture -l`/`-x` answer "could not create image from window/display" (no capture permission for the agent). The fallback used is the system
colours AppKit paints a segmented control with, resolved under each appearance (`NSColor.controlColor` over `windowBackgroundColor`): light `#FFFFFF` on a `#FFFFFF` window (the control is a white pill on a
grey-tinted track), dark `controlColor` = white at 0.25 alpha, which over the `#1E1E1E` window composites to `#565656` - **lighter than the dark window and than the quaternary track fill
(`#242424`)**. That orders the pill above the track in dark, the same relationship as light. It is a proxy, not a sampled pixel: a human look (group `SD`, `SD1`) owns the comparison.

## SD-B - the fix: `.textPrimary` at 0.18 in a dark scheme, `.surface` in a light one; no new token

**Ruling.** `PickerScope.selectedSegmentFill = Color(light: .surface, dark: Color.textPrimary.opacity(0.18))`. Light is bit-identical to before. Dark composites to about `#4C5470` over the
`#27304A` track (luminance 0.33 vs 0.19), a visibly lighter pill, translucent like AppKit's own `controlColor`.

**Why not a new `Theme` token.** A token is a public stored property, an exhaustive `switch` arm for every outside `ColorToken` consumer, `everyTokenDiffersBetweenLightAndDark` and
`noTwoTokensCollideWithinAVariant` rows, an inventory row and a migration note, for one control's fill. Existing tokens carry the relationship: `.textPrimary` is by construction the colour that
contrasts with the surfaces, so an alpha of it over the track is lighter in any dark theme and (by the scheme split) is not used in a light one.

**A custom `Theme`.** Gets the selected fill from its own `.surface` (light scheme) or its own `.textPrimary` (dark scheme) with nothing authored. The split is by `colorScheme`, not by theme, so
a `Window` whose theme and scheme disagree (a dark theme under a light scheme, `CR-V` item 2) still gets the pre-fix light-scheme pill; the pre-existing mismatch is out of scope.

**Cost if wrong.** A dark selected pill a few grey levels off native; one constant to retune.

## SD-C - the selected segment's hairline edge (Alloy G23, G28)

**Measurement** (`docs/probes/swiftui-segmented-thumb.swift`, record 260). Pixel readback of the native control did not work again: `cacheDisplay(in:to:)` on macOS 27 returns only an alpha-mask
draw (the SwiftUI hosting view's selected segment is blank, an `NSSegmentedControl`'s pill is a flat text-colour layer at alpha 0.20 over the 0.08 track), with no stroke or halo visible in
the row or column samples, and `CGWindowListCreateImage` no longer compiles (ScreenCaptureKit only). So **neither a stroke nor a shadow was sampled or ruled out**; the semantic colours are the evidence:
`separatorColor` black 0.10 (light) / white 0.12 (dark), `controlColor` white 1.0 / white 0.247, `controlBackgroundColor` and `windowBackgroundColor` #FFFFFF / #1E1E1E.

**Ruling.** `PickerScope.selectedSegmentEdge = Color(light: textPrimary x 0.10, dark: textPrimary x 0.12)`, drawn as a 1-pixel `Decoration.border` (inside the pill, emitted after its content, `OM-V`) on
the selected segment only. No shadow (AppKit's is unmeasured and `Decoration` has none; a shadow would need a wrapper element or a new primitive), no new drawable capability, no `Theme` token (alphas of
`.textPrimary`, as `SD-B`), no layout change, the thumb fill unchanged. `TabStrip` does not use this paint.

**Contrast (reported, not faked; WCAG ratios of the edge composited on the thumb).** A hairline at AppKit's alpha does not reach 3:1 in light. Default light: edge vs thumb 1.23, vs page `#F5F5F7` 1.13
(thumb vs track 1.24, as Alloy measured). Default dark: edge vs page 3.24, vs thumb 1.33 (thumb vs track 1.68). Solarized Light (page = surface = base3 `#FDF6E3`, track base2, text base00 `#657B83`): edge vs
page 1.12 (the test prints 1.1208). So the edge gives the pill an outline where its fill equals the page, but it does **not** meet non-text 3:1 in either light case; a theme that needs that sets a darker
`.textPrimary` or `.surfaceSecondary`. Pinned only as "differs from the page" (> 1.05).

**Mutations** (each alone, restored).

| # | Mutation | Reddened |
|---|---|---|
| SD-M3 | drop `border:` from the segmented chrome `Decoration` | `theSelectedSegmentDrawsAHairlineEdgeAtItsRect`, `anUnselectedSegmentHasNoEdge`, `theEdgeSeparatesTheThumbFromAPageEqualToSurface` |
| SD-M4 | edge alpha 0.5 | `theSelectedSegmentDrawsAHairlineEdgeAtItsRect` |
| SD-M5 | `border:` on every segment | `anUnselectedSegmentHasNoEdge`, `theSelectedSegmentDrawsAHairlineEdgeAtItsRect` |

## SD-D - the edge is a theme colour key, `SegmentedThumbEdge` (Alloy G31)

**Ruling.** `PickerScope.selectedSegmentEdge` is `Color(SegmentedThumbEdge.self)`, a public `ThemeColorKey` enum (`CR-N`, class M, no divergence). Its `defaultValue` is the `SD-C` colour,
`Color(light: Color.textPrimary.opacity(0.10), dark: Color.textPrimary.opacity(0.12))`, so the default appearance is unchanged. `Color.textPrimary` is a token colour and `opacity(_:)` stores a factor
applied after resolution, so each half resolves **against the theme in force at paint** and the default still follows a theme's `textPrimary` (no scheme-dependent provider was needed). Apps override it
per variant: `window.lightTheme[SegmentedThumbEdge.self] = c` (also `App.lightTheme`/`darkTheme`, `.theme(_:)`). Resolution is at paint, so a theme switch only repaints. Motivation: Alloy needs a
stronger edge for 3:1 non-text contrast, which `SD-C` showed AppKit's alphas cannot reach.

**Cost if wrong.** One key; removing it falls back to the `SD-C` constant.

**Mutations** (each alone, restored).

| # | Mutation | Reddened |
|---|---|---|
| SD-M6 | default alphas 0.5 | `theDefaultEdgeIsTextPrimaryAtTheSDCAlphas`, `theDefaultEdgeFollowsAThemesTextPrimary`, `theSelectedSegmentDrawsAHairlineEdgeAtItsRect` |
| SD-M7 | default a fixed black/white at the alphas | `theDefaultEdgeFollowsAThemesTextPrimary`, `changingTheEdgeOverrideRepaintsTheEdge`, `theDefaultEdgeIsTextPrimaryAtTheSDCAlphas`, `theSelectedSegmentDrawsAHairlineEdgeAtItsRect` |
| SD-M8 | picker paints a literal (the old non-key colour) | `anOverrideOfTheEdgeKeyIsThePaintedEdge`, `changingTheEdgeOverrideRepaintsTheEdge` |

## SD-E - the segmented picker's shape, `segmentedPickerShape(_:)` (Alloy gap G46, record 294)

**Ruling.** A segmented `Picker` ignores `buttonBorderShape(_:)` (`BY-M`) and takes its own MetalUI-only environment modifier `segmentedPickerShape(_:)` (class M, no divergence label) over the same `ButtonBorderShape` values: `.automatic` is today's track radius 6 and selected-segment radius 5 (unchanged, pinned); `.capsule` and `.circle` round both to 12, half the segment row's 24 points (`PickerScope.segmentHeight`); `.roundedRectangle(radius:)` gives the track that radius (clamped to 12) and the segment one less, as the default's 6 and 5. The thumb keeps its `SegmentedThumbEdge` hairline (`SD-D`) and fill (`SD-A`/`SD-B`); the edge follows the shape's radius. An environment write, the nearest writer winning. The radii are fixed at layout (the row is 24 tall unless a label is taller, which the picker never has), unlike a button's, which are written at paint.

**Why not honour `buttonBorderShape`.** One `.buttonBorderShape(.capsule)` high in a tree would silently re-shape every segmented control, and SwiftUI's own behaviour for it is unmeasured; the separate modifier is the explicit MetalUI option the request allowed.

**Cost if wrong.** One environment key and one radius pair.

## SD-F - a tinted segmented picker fills its selected segment with the tint (Bismuth, record 533)

**SwiftUI (probe `docs/probes/swiftui-control-tint.swift`, macOS 27.2, 1x, light and dark, key and not key; two identical runs; class A).** The selected segment of a key window's segmented `Picker` is a flat fill: the system accent with no modifier, the colour of `.tint(_:)` with one (`.purple`, `#BD93F9`, `.yellow`). `.accentColor(_:)` does not reach it. Its label is `#FFFFFF` or `#000000` by the fill: white for every tint of relative luminance (sRGB, WCAG) up to 0.469, black from 0.515, over 26 tints. No separate hairline was seen. In a window that is not key the segment is the grey pill (`#D8D8D8` light, `#61605E` dark).

**Ruling.** With `.tint` set and the window key, MetalUI's selected segment fills with the tint exactly as given and draws no `SegmentedThumbEdge`; its label takes `.controlAccentForeground` (`BY-R`), else black above a luminance of 0.49 and white otherwise (`prefersDarkMark(on:)`, the checkmark's helper). A colour the caller set wins: the label's own `foregroundStyle`, and any `foregroundStyle` inherited from above the label (the ink is pushed only over an unset one). Not key, and untinted, draw as before (`SD-B`, `SD-C`). The label's ink is one `EnvironmentValues` push round the selected option's chrome in each phase; `TaggedElement` holds it in an optional.

**Divergence 273.** An untinted picker keeps MetalUI's neutral pill where SwiftUI fills with the system accent, and `.accentColor` tints MetalUI's picker (it writes `tint`, `SS-D`) where SwiftUI's picker ignores it. Keeping the pill leaves every untinted app's look and cost unchanged.

**Cost.** A picker with no tint costs what it did: the same element requests and allocations. A tinted one asks the same element requests (see record 533 for its allocations against an untinted control).

**Carried.** SwiftUI's captured pixel values are in the display's colour space, so its fill cannot be compared byte for byte; MetalUI draws the sRGB tint. A `.borderedProminent` label stays white on a light tint: not measured, not changed.

**Cost if wrong.** Reverting draws the neutral pill over a set tint: the accent an app chose does not show on its picker (Bismuth's report).

## SD-G - an app sets the trough, `.segmentedControlTrough(_:)` (Bismuth gap 11, record 539)

**SwiftUI (probe `docs/probes/swiftui-control-chrome.swift`, macOS 27.3, two identical runs).** The trough of a segmented `Picker` is translucent, black at about 0.075 in light (`#ECECEC` on white) and white at about 0.075 in dark (`#282D3E` on `#161C2E`). SwiftUI has no way to set it.

**Ruling (class M, no divergence).** `.segmentedControlTrough(_ color: Color?)`, a custom environment key: `nil`, the default, is the theme's `surfaceSecondary` as before (which matches SwiftUI closely on the theme's own surfaces), and a colour replaces the trough's fill only. Read by the segmented style in `Picker.requestLayout`; a toolbar's native segmented control ignores it. The nearest writer wins.

**Cost.** Unset: a segmented picker and a slider ask master's 9 element requests and 1679 allocations an idle frame. Set: the same requests and 7 more allocations (the one environment write).

**Cost if wrong.** One key.

**Mutations** (record 539).

## Mutations (SD-B)

Applied to `PickerScope.selectedSegmentFill`, one at a time.

| # | Mutation | Reddened |
|---|---|---|
| SD-M1 | revert: `Color.surface` for both schemes (the base's behaviour) | `theSelectedSegmentIsLighterThanTheTrackInDark` |
| SD-M2 | light half `.surfaceSecondary` | `theSelectedSegmentIsStillSurfaceInLight` |

## Carried

- A human run of group `SD` (`SD1`), and a native pixel sample when a capture permission exists (`swiftui-segmented-dark.swift` prints the pixel table when it can capture).
- The same `.surface`-on-`.surfaceSecondary` shape elsewhere (a selected tab, a stepper) was not audited.
