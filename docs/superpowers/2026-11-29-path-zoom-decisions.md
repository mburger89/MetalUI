# Path zoom: decisions (prefix `PZ-`)

MetalCreator gap DZ-b: a path or stroke under a uniform `scaleEffect` rasterized at every zoom step. Rulings for record 450. **Divergence 251** (live 244, next label 252). Next ruling `PZ-G`.

## PZ-A: where the ladder applies

`Frame.pathImage` takes the ladder arm only when all hold: no transform record, `paint.local` a similarity (`b = c = 0`, `a = d > 0`), and `f = local.a / scaleFactor` not exactly 1 (`PathZoom.scale(of:scaleFactor:)`). Then `n = TextZoom.rung(f)`, `k = 2^(n/8)` (`TextZoom.scale(ofRung:)`), `r = f / k`. **If `|r - 1| < 1e-9` (no effect, a rung such as 2, 4, 0.5, or a rung up to rounding) today's exact arm runs byte for byte.** The ladder shares `TextZoom.rungsPerOctave` and `TextZoom.rung` with text (`TZ-A`, applied at `insertIntoScene` for glyphs); no constant is repeated. No cap or floor on `k`: the clip already bounds the pixels. Rung 0 is a ladder arm (`f = 1.03` rasterizes at 1 and draws 3 % larger).

## PZ-B: the rung raster

The outline is translated by `R` (its minimum control corner floored to whole path units) and rasterized under `scale(k * scaleFactor)` with **zero fraction**. The key holds the path, the stroke numbers (after `PZ-E`), the rung `n`, the mode word (`RasterAnchor.Mode.ladderUncut` 4 or `.ladderCut` 5) and the rung map; the rung-space clip is keyed only when it cuts. Extent, clip and `PN-A`/`PN-B` overscan are evaluated in rung space (the clip grown by a pixel for the linear filter). The quad is `D + r * Q`, `D` the device point `R` maps to (exact and fractional), `Q` the raster's rung rect, filter `.linear`, content mask the live clip. A pan by any fraction and a zoom within a rung hit.

## PZ-C: bounds

`RasterCache`'s frame-drop policy is unchanged: no cross-rung retention, no new cache, no timer, no ceiling. A rung raster's area is at most `(k / f)^2 <= 1.09` times the exact one's (pinned over a 200-step sweep: one coverage and one tint held a frame, tint bytes four times coverage's, held bytes at most 1.1 times the exact arm's). `MemoryLayout<CapturedPrimitive>` stays 280 and `StrokeParameters` 40 bytes.

## PZ-D: counters

`Frame.pathsLaddered` and `pathLadderLookups`, frame-local, rows in `everyFrameChannelIsClassified`. The second is 0 for every path at its device scale.

## PZ-E: the minimum on-screen line width (class M)

`.minimumScreenLineWidth(_ width: Pixels)` (an `EnvironmentScope`, as `imageScale`; `Pixels` is MetalUI's point length) and `EnvironmentValues.minimumScreenLineWidth` (default 0, in the retained fingerprint). `PaintPass.drawPath(_:stroke:)` stamps `StrokeParameters.minimumDeviceWidth` (points times scale factor; a `Float` placed after `join` so the struct does not grow). `Frame.pathImage` resolves `width = max(width, floor / linearScale)` at the rung's scale in the ladder arm and the composed map's otherwise, so the key holds the resolved width and a floored stroke hits throughout its rung; it is a floor, not a non-scaling stroke. A stroked built-in shape under a non-zero floor skips the SDF band and takes the CPU path. Gradient strokes are not floored.

## PZ-F: portable

No renderer, shader, bridge or fixture change: a `.linear` `MUIImage` is the default image path on Metal and SDL.

## Divergence 251

Class D, owner none: a path or stroke under an off-rung uniform scale is resampled by at most 4.4 % where SwiftUI redraws the vector exactly (probe `T16`). Measured sharpness (record 450): ink preserved, soft-edge mass 1.65 times the exact raster's at 1.5 and 0.70 times a bilinear upscale of the 1x raster. Shadows, gradients and blurs under a zoom still re-raster. No "settle" re-raster at rest (it needs a scheduled frame).

## Carried

Cut-raster reuse (a rect-containing hit across pans of a stroke group larger than the window) and cross-rung retention are not built: the first waits on MetalCreator's high-zoom numbers, the second pins memory while idle. DZ-c (the pan's build and layout floor) is a separate attribution item.
