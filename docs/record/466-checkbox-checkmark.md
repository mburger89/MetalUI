# 466 — The checkbox draws a checkmark (`BY-Q`, divergence 257)

Branch `fix/checkbox-checkmark`, on master `b8fc6144`. Alloy's gap: the `.checkbox` `Toggle` (the macOS default) drew its
on state as a filled accent square with no mark and its off state as an empty square, so on could not be told from off at
a glance on a page of them (worst in a window that is not key, where the on box is grey).

## Probe

`docs/probes/swiftui-checkbox-checkmark.swift` with its driver `swiftui-checkbox-checkmark.sh`: four hosted `.checkbox`
toggles (off, on, on disabled, off disabled), light and dark, window key and not key, captured at 1x with
`screencapture -l` (an `NSHostingView`'s `cacheDisplay` comes back blank; a bare command-line process is never the active
app, so the driver launches the probe as a bundle through `open`). Two runs, byte-identical output (in the probe's header).
In the `light notkey` run the app itself was inactive (`setup:` prints it); its pixels equal the other not-key arm's.

- The box is 16 by 16 points of **flat fill, no border**, corner radius about 4: off `#EBEBEB` / `#454444`.
- On, key window: accent (`#008EFB` light, `#0094FF` dark), mark `#FFFFFF`.
- On, window not key: grey (`#E2E2E2` light, `#504F4F` dark), mark the primary label colour (`#2C2C2C`, `#E8E7E7`).
- Disabled on: grey (`#F0F0F0`, `#3E3C3C`), a dim mark (`#BDBDBD`, `#757575`).
- The mark: ink x 3...12, y 3...12 of the box, one round-capped stroke, a short left leg to a low vertex and a long
  right arm. Fit by least squares (a stroke of round caps against the key-window digits, coordinates of the 16-point
  box): (4.05, 8.73) -> (6.81, 11.99) -> (11.69, 4.82), width 2.13. The fit script is `fit.py` below.
- Mixed dash: not measured; MetalUI has no mixed state (`Toggle(sources:)` is carried in the styles decisions).

```python
# target: the 10 rows (y 3..12) of the dark key window's on grid, digit 4 = fill, 9 = white
def dseg(px,py,a,b): ...                     # distance from a point to a segment
def cov(pts,w,x,y,n): ...                    # n x n supersampled coverage of a round-capped polyline of width w
# 400 steps of gaussian (0.15) hill-climbing on (x0,y0,x1,y1,x2,y2,w) from (3.9,8.4),(6.6,11.2),(11.5,4.3), 1.8,
# error = sum over the 10 x 16 pixels of (coverage - (digit-4)/5 clamped)^2: 0.36 at the result above
```

## Design

`Toggle.paintCheckmark` (`Sources/MetalUI/Toggle.swift`) draws the mark as **one cached image quad**. `CheckmarkImage`
(`Sources/MetalUI/CheckmarkImage.swift`) rasterizes the three-point round-capped stroke once per box device size, colour and
direction with `PathRaster.stroke` (the portable rasterizer the SDL and portable backends use too) and `RasterCache.tint`, and
`pass.drawImage` places it: scaled by 14/16 into MetalUI's 14-point box (`DD-S`), at the row's leading edge, centred on the
row's height, snapped to a device pixel, reflected under right-to-left. At most 16 textures (about 3 KB each at 2x) are held;
one more clears them. Colour: white while `controlActiveState == .key`; `textPrimary` otherwise (the grey box `controlAccent`
falls back to). **A disabled on box** is the `separator` token under `paintControl(disabled:)`'s 0.5 scope (not the accent)
and its mark `textPrimary` at 0.6, which reads 0.3 under the scope (the probe's mark sits 0.26 and 0.32 of the way from the
box to the label); the theme's tokens are MetalUI's palette, not SwiftUI's `#F0F0F0`/`#3E3C3C`/`#BDBDBD`/`#757575`.
An off box and the `.switch` and `.button` looks draw none.

**First version, replaced.** The mark was a `Path` through `pass.drawPath`: +60 allocations per checked box on a rebuilt frame
(20 on boxes 1461 over the all-off frame against master's 266), the bulk being the path's translated geometry, its
`RasterKey` arrays and the per-frame lookup. A cached texture drops that to one quad.

What was left alone, on purpose, and is divergence 257: SwiftUI's box is 16 points of flat fill with no border, while
MetalUI's is 14 with the separator border when off; the colours are the theme's tokens. Changing the size or the border moves
`aToggleIsAFourteenPointCheckboxSevenPointsBeforeItsLabel` and every layout that holds a checkbox; that is a separate change,
with its own measure of the 21-point box-plus-gap.

## Cost

20 checkboxes, one `TestWindow` frame forced with `setNeedsRedraw` after four settling frames
(`SWIFT_DETERMINISTIC_HASHING=1`, two identical runs):

| | master | first version (path) | this branch |
|---|---|---|---|
| element requests, all off / all on | 60 / 60 | 60 / 60 | 60 / 60 |
| image quads, all off / all on | 0 / 0 | 0 / 20 | 0 / 20 |
| allocations, all off | 8337 | 8337 | 8337 |
| allocations, all on | 8603 | 9798 | 8908 |
| all on over master | | +1195 | +305 (about 15 a box) |
| a lone on box | 480 | | 491 (+11) |
| the frame in which one box turns on, requests | 60 | 60 | 60 |

The per-count differences are not linear in the box count (retained and layout state changes with the content: master's
own all-on frame is 266 over all-off at 20 boxes and 394 under it at 10), so the pins are the two fixtures' absolute
numbers, as ceilings (`<=`): exact allocation counts differ by a few between machines (record 465's CI read 4 under
the local count), and the test is macOS-only (`#if canImport(Darwin)`), as the allocation counter is. Textures rasterized for 20 boxes over six rebuilt frames: one. A frame in which nothing changes is not redrawn.

## Pins moved

Four count pins of the same fixture, the bracket-node window, whose demo content holds three on checkboxes: `f.images`
6 to 9 (one image quad per on box; rects 181, glyphs 516, `rasterizedPixels` 78312 and `newTextures` 2 unchanged) in
`theBracketNodeDragIsCountedAfterTheGraft` (`RetainedGraftTests`), `theBracketNodeDragIsCountedAtFb9a7e42` and
`theBracketNodeDragIsCountedAfterPrepaintReplay` (`RetainedPrepaintTests`) and `theBracketNodeDragRebuildsTheWholeWindow`
(`RetainedSubtreesBaselineTests`), each over its three arms. They count what is drawn, not what it costs; no ceiling, no
element-request or allocation pin and no golden or primitive hash moved. The full run, 7794 tests in 83 suites, is
green with the four edited.

## Tests and mutations (`ToggleCheckmarkTests`, 6)

| mutation | reddened |
|---|---|
| draw the mark when off (drop `on`) | `anOnCheckboxDrawsOneMarkInsideItsBoxAndAnOffBoxNone`, `aWindowOfCheckboxesCostsMastersElementRequests` (images, both allocation literals, the toggled frame) |
| not centred on the row (`originY = bounds.origin.y`) | `anOnCheckboxDrawsOneMarkInsideItsBoxAndAnOffBoxNone` |
| always white | `theMarkIsWhiteInAKeyWindowAndTheTextColourOtherwise` |
| unmirrored under right-to-left | `theMarkFollowsTheBoxUnderRightToLeft` |
| the texture cache bypassed | `aWindowOfCheckboxesCostsMastersElementRequests` (8908 and 491), `theMarkIsRasterizedOnceAndTheCacheIsBounded` |
| no clear at the limit | `theMarkIsRasterizedOnceAndTheCacheIsBounded` |
| a disabled mark in white | `aDisabledOnBoxIsGreyWithADimMark` |
| a disabled box in the accent | `aDisabledOnBoxIsGreyWithADimMark` |

## Carried

- The 16-point flat box, SwiftUI's own greys and the mixed dash (divergence 257, `Toggle(sources:)`).
- The remaining cost, about 11 allocations for the quad of a lone box, is `drawImage`'s own.
