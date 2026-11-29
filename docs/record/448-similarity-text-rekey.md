# Record 448: a similarity re-keys text on the same ladder (MetalCreator gap DZ-a)

Branch `feat/similarity-text-rekey` (master `c6e7a980`). Ruling `TZ-G` (amends `TZ-A` and `TZ-D`; next `TZ-H`). **Divergence 106 narrowed again**; no label added or retired, live 243, next label 251. Class M otherwise: no public declaration, no `TextSystem`, shader, fixture or bridge change.

## 1. The change

`Frame.insertIntoScene`'s `.glyph` arm passes `primitive.transform` to `rekeyedGlyph(_:transform:)` (`TextZoom.swift`). `TextZoom.similarityScale(_:)` returns `sqrt(|det M|)` when the map is affine and its linear part has `M * M^T = s^2 * I` to a relative 1e-4, else 1. The raster scale is `rasterScale(f * s, ...)`: the same ladder `2^(n/8)`, 1/4 floor and 256 px em cap; bounds stay `slot * f / k`, so the transform still applies `s` and the rotation and the rung's residual is the existing resample. Without a map (a bare scale) `s` is 1 and the path is the old one: `k == 1` reads no dictionary. The change in `TextZoom.swift` is one function and four changed lines in `rekeyedGlyph`, so a sibling's edit to the file (`feat/path-zoom-ladder`, `TextZoom.scale(ofRung:)`) merges cleanly.

## 2. Sharpness (`aRotatedScaledTextIsAsSharpAsTextAtTheScaledSize`, Metal, 12 pt "Hag", 30 degrees, 4x, against real 48 pt text rotated 30 degrees)

Crispness is `sum a^2 / sum a` of the alpha image (no alignment needed; a pixel difference of 12 pt and 48 pt layouts rotated about different centres was 0.68 against 0.85 for the resample, dominated by misalignment, so it was dropped).

| | crispness | ink |
|---|---|---|
| reference (real 48 pt, rotated) | 217.8 | 253,502 |
| scale inside the rotation, master and now | 217.3 | 256,768 |
| scale outside the rotation, **master** (the resample) | 137.9 | 275,656 |
| scale outside the rotation, **now** | 217.3 | 256,823 |
| control (scale off uniform by 0.1 percent, device raster) | 137.9 | 275,940 |

## 3. The flipped record-223 arm

Test 11 (renamed `aScaleInsideOrAroundARotationRasterizesAtTwo`): its second half read "scale outside keeps the device raster, nothing re-keyed". It now reads that the scale outside re-keys at 2 like the scale inside (slots over 1.5x the plain slots, every glyph re-keyed). Test 21 and the rest of record 223 are unchanged.

## 4. Tests (`Tests/MetalUITests/SimilarityTextRekeyTests.swift`) and what reddens when reverted

Mutations (each rebuilt and run over the nine new tests and the moved one): **M1** `similarityScale` always 1 (the change reverted): `aScaleAroundARotationRekeysAtTheScalesRung` (9 issues), `theSimilarityScale...` (3), `aRotatedScaledText...` (scale outside only), `anIdleFrameOfRotatedScaledText...`, `zoomingARotatedText...`, `thePortableTextSystem...`, and the moved record-223 test 11. **M2** the uniformity guard removed: `theSimilarityScale...` (anisotropic, 0.1 percent), `aRotatedScaledText...` (the control re-keys), `aMapThatIsNoSimilarityKeepsTheDeviceRaster`, `thePortableTextSystem...` (anisotropic arm). **M3** a lookup counted before the rung check: `aMapThatIsNoSimilarity...`, `aGlyphAtItsDeviceScaleCostsNothingUnderAnyTransform`, `anIdleFrameOfRotatedScaledText...`.

- Rungs: scale 4 outside and inside a 90 and a 30 degree rotation, 2^(3/8), two scales and a rotation, a 0.5 shrink: every glyph re-keyed, key scale the rung, the rotation still a record.
- Cost: `rekeyedGlyph` allocates 0 (Darwin, `countAllocations`) and reads no dictionary for a bare, a rotated and a translated glyph at the device scale; an idle frame of rotated scaled text rasterizes nothing and asks the same element requests as the control tree (same shape, device raster); plain and rotated unscaled text read 0 lookups. No literal allocation count.
- Bounded atlas: 16 ladder steps rasterize at most one raster per glyph, variant and rung, a second pass rasterizes nothing, and after `reclaim()` the frame re-keys again with no fallback.
- Portable: `thePortableTextSystemRekeysASimilarityToo` runs the same trees over `PortableTextSystem` (Noto) in the Darwin suite: the re-key is shared `Frame` code, so SDL gets it with no backend change; not run on a Linux or Windows machine here.

## 5. Not run

Human checks; a Linux or Windows run of the portable tests (the new file is in the macOS-only `MetalUITests`); the SDL parity frames (no format change, no fixture change).
