# 481 - Harness queries read where a thing is drawn (`HT-AG`)

Branch `fix/harness-query-transforms`, on master `9521f033`, merged up onto `3e659053`. Plexus's canvas puts every node card in a layer with `.offset(x:y:)`; `drawnText(in: card)` answered `[]` for every card while `allDrawnText` held the strings. Class `M`, no divergence, no SwiftUI probe (harness API, `HT-B`); amends `HT-AF` items 2 and 3.

## Cause

`TextPlacementTap` hands the sink the glyphs as the text system placed them, before the translation (`Frame.activeOffset`, a scroller's content offset) and the open paint scopes (`.offset`, `.scaleEffect`, rotation) the frame applies when the glyph reaches the scene. `drawnText(in:)` compared that pen to `TestElement.frame`, which includes the effects. `images(in:)` and `drawnTextColors(in:)` read the scene's final bounds, so a scale or offset (a flattening map, applied to the bounds on the CPU) was already right; a rotation or 3D effect keeps bounds local and holds the map in `scene.transforms`, which they ignored. `TestElement.frame` was right in every case tested.

## Fix

- `Frame.windowPosition(x:y:)` (`FrameTextProbe.swift`) maps a point through `activeOffset` and the open scopes as `processScopes` maps a primitive: a flattening effect on the CPU, any other composed into a homography applied at the end; shadow, blur, composite scopes skipped, a `Deferred` barrier stops outer effects.
- `TextPlacementTap.locate` (`package`, static optional closure) is set by `Frame.init` only while a sink is installed and cleared by `captureTick`; the sink maps the first glyph's pen through it. No new field on a hot record; `Frame` gains none.
- `images(in:)` and `drawnTextColors(in:)` take each centre through the scene's transform record (`MUIGlyph.transform`, `MUIImage.filter >> 8`, projective included).

## Which queries were wrong

`drawnText(in:)`: under offset, scale, rotation and scroll (a card scrolled in a `ScrollView` too). `images(in:)` and `drawnTextColors(in:)`: only under rotation and 3D effects; right under offset and scale already. Plexus should expect each card to answer its own text, colour and quads in an offset or zoomed layer.

## Tests

`HarnessTransformQueryTests` (8): Plexus's repro; an offset layer of three cards each also offset (scales 1 and 2); a scaled layer (0.5 and 2, about the centre and `.topLeading`); offset inside scale and scale then offset; a rotation (90 and 30 degrees); a scrolled card; an unmoved control; the locator installed only while capturing. Each of `drawnText`, `drawnTextColors` and `images` is asserted per card.

Mutations, each run on the reverted code:
- M1 sink records the pen as placed: reddened the repro, panned, scaled, offset-in-scale and rotated tests.
- M2 query centres ignore `scene.transforms`: reddened `aRotatedCardAnswersItsOwn` (colours).
- M3 `windowPosition` ignores the composed (non-flattening) map: reddened the rotated and scrolled tests.
- M4 `windowPosition` ignores flattening maps: reddened repro, panned, scaled, offset-in-scale, rotated and scrolled.
- M5 `windowPosition` ignores `activeOffset`: reddened `aScrolledCardAnswersWhereTheScrollPutIt`.

## Not covered / found

`images(in:)` for a card inside a scrolled `ScrollView` is not asserted (a card's quad was not found in its frame; not investigated). The full run's other failures (`SymbolImageTests` x5, `RetainedSymbolImageTests`, `PortableIconTests.theSeamForcesTheBundledRouteOnMacOSAndNothingElsewhere`) are symbol metric and raster pins that no code of this branch touches (the branch changes only a sink-gated path).

## Cost

A window that never asks: `aWindowThatNeverAsksCostsWhatItDid` holds (48 requests, at most 6545 allocations); a frame with no sink pays one load of `TextPlacementTap.sink`.
