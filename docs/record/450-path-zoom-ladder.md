# 450: the path zoom ladder and the minimum screen line width (`PZ-A`..`PZ-F`; divergence 251)

Branch `feat/path-zoom-ladder`, base master `c6e7a980`. Decisions: `docs/superpowers/2026-11-29-path-zoom-decisions.md`. Divergence 251 (244 live, next label 252). Next ruling `PZ-G`.

**Why (MetalCreator DZ-b).** A path under `scaleEffect` rasterized and tinted at every zoom step (the exact scale is in the key), so a continuous zoom of a drawing cost a raster a frame. Text already rasterizes on a 2^(1/8) ladder (`TZ-A`, applied at `insertIntoScene`).

**What changed.** `PathZoom.swift` (new) shares `TextZoom.rung` and `rungsPerOctave` (`TextZoom.scale(ofRung:)` is the one small shared helper) and decides the ladder; `Frame.pathImage` splits into the exact arm (unchanged), `ladderPathImage`, `addMode` and `rasterMask`; `RasterAnchor` gains modes 4 and 5; `RasterPlacement.ladderQuad`; `Frame.pathsLaddered`, `pathLadderLookups`; `RasterCache.heldCoverageCount`, `heldCoverageBytes`, `heldTextureBytes` (read-backs only). The floor: `StrokeParameters.minimumDeviceWidth`, `EnvironmentValues.minimumScreenLineWidth`, `ElementGroup.minimumScreenLineWidth(_:)` (`StrokeFloor.swift`), `PathPaint.resolvingFloor`, the SDF band skipped under a floor.

**Numbers.** Sharpness, a 1 pt diagonal at `scaleEffect(1.5)` (rung 5, r 0.973): ink 200.92 (exact 200.94), soft-edge mass 73.7 (exact raster 44.6, bilinear upscale of the 1x raster 104.7), edge pixels 452 (242, 566). The plan expected the ladder within 10 % of the exact raster: it is not, a resample off the pixel grid cannot be that sharp; it is 0.70 times the upscale. Memory: over a 200-step 1 to 2 to 1 sweep one coverage and one tint are held after every frame, tint bytes four times coverage's, held bytes at most 1.1 times the exact arm's. A steady laddered frame rasterizes 0 px, makes 0 textures and does two cache probes. Pins moved: none.

**Open.** Cut-raster reuse and cross-rung retention (see the decisions doc). The ladder is exact at no effect and at a rung; the replay route has no bypass (`insertIntoScene` is shared).
