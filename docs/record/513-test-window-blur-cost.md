# 513 — The CPU blur in a test window (`perf/test-window-blur-cost`)

Date 2026-12-19, master `950412d3`. Ruling `PF-O` (amends `PF-F` item 1; next `PF-P`), class M, no divergence (label 263 unused), no probe (no drawn pixel changes).

## Request (Bismuth)
A full test run of hundreds of `@MainActor` UI tests backs the main actor up: in `sample` traces of the debug test process `BoxBlur` was about 21 % of main-thread samples and `AlphaCompositor.union` about 5 %, from `TestWindow` frames with shadows, blurs and materials. Wanted: a much cheaper blur for test windows, or a way to skip it when a test reads no pixels; measured.

## Investigation
Fixture (`TestWindowBlurCostTests`): a fresh 600 x 400 `TestWindow` of three 300 x 80 cards (radii 12, 8, 20: a shadow, a `.blur`, a material with a shadow), three frames, no pixel read, text-free.

- **(a) Is the blurred output consumed in a window that reads no pixel?** No. `HeadlessWindowRenderer` only counts each new texture's `width * height`; layout, hit testing and accessibility never look at a texture. `ImageTexture.pixels` is read by the Metal upload (`Renderer`, in the frame that needs it), `AppKitIcon`, and tests. A real window is unaffected by anything below.
- **(b) Cached?** Per window, across frames: the first frame blurs 153,792 pixels (rasterizing 144,000), frames two and three hit `RasterCache` and blur nothing. Not shared between windows: each fresh window blurs its page again, which is Bismuth's case (hundreds of windows).
- **(c) Where does the time go?** Debug, 50 windows, 17.9 to 20.4 s (release 0.13 s). A 10 s `sample` of the main thread: `BoxBlur.blur` 87 % of samples (3290 of 3778); the top of stack was `Range.formIndex(after:)`, `IndexingIterator.next()` and Swift's metadata caches (`getCache`, `swift_getAssociatedTypeWitness`), i.e. `for x in 0..<w` run through the generic iterator an element at a time, and `RasterScratch.takeInts`' `append(contentsOf: repeatElement(0, count:))`. `AlphaCompositor.union` was under 1 % in this fixture (more with many overlapping silhouettes).

## Choice
Preference order A (defer until read), B (cheaper, identical bytes), C (opt-in). A is possible in principle (item (a)) but costs a lazy, locked public `ImageTexture.pixels`, a lazily blurred coverage entry and a thunk per cached raster, on a path every app shares; B turned out to remove almost all of the cost with no API and no behaviour change, so A and C are carried (`PF-O` item 4).

## Change
- `BoxBlur.blur`, `horizontalPass`, `verticalPass` and `AlphaCompositor.union`: every `for … in a..<b` is a `while` loop over the same unsafe pointers, the arithmetic untouched (the lead loops take `min(r, n - 1)` into a `let`).
- `RasterScratch.takeCells` and `takeInts` go through a private `zero(_:count:)`: the held prefix cleared by a pointer loop, an over-long buffer cut, a short one grown without an iterator (a fresh buffer is made zeroed in one `unsafeUninitializedCapacity` allocation, a held one with room appended to element by element). Reuse is kept (a warm raster still allocates no scratch).
- `@_optimize(speed)` on the four functions was measured first: 20.7 s against 20.4, no help, not used.
- A second variant that left the blur's second plane and column sums unfilled was tried and dropped: no measurable gain over the load noise, and it relied on uninitialised memory.

## Numbers (this machine, load average 8 to 25, so wall times are ranges)
| | before (master) | after |
|---|---|---|
| debug, 50 windows x 3 frames | 17.9, 17.9, 20.4 s (earlier runs 19.7 to 23.1 s) | 2.90, 2.95, 2.98 s |
| allocations, one fresh window's three frames (debug, `SWIFT_DETERMINISTIC_HASHING=1`) | 4,508,843 | 406,352 |
| release, 50 windows | 0.129, 0.131, 0.140 s | 0.142, 0.143, 0.144 s (same) |
| pixels blurred / rasterized, first frame | 153,792 / 144,000 | 153,792 / 144,000 |
| steady frame allocations, blur page / plain page | 597 / 205 | 597 / 205 |
| element requests, blur page / plain page | 6 / 4 | 6 / 4 |
| hash of the three textures' bytes | 784892524681864097 | 784892524681864097 |

After the change, a sample of the debug fixture (300 windows) still puts `BoxBlur.blur` at about 45 % of the main thread, 60 % of that the plane zero-fill: the next step is carried in `PF-O` item 4.

## Tests
`TestWindowBlurCostTests` 6 functions: `aNoReadbackPageBlursWhatItDidAndOnlyOnItsFirstFrame` (pixels blurred and rasterized and element requests per frame, exact), `everyFreshWindowBlursItsOwnPageOnce` (the cache is the window's), `theBlurredTexturesAreMastersBytes` (the hash above, taken on master's loops), `aPageWithNoBlurOrShadowCostsWhatItDid` (4 requests, steady allocations at most 205), `aBlurPageAllocatesAtMostWhatTheRewrittenBlurDoes` (steady at most 597, a fresh window at most 410,000 against master's 4,508,843; both under `SWIFT_DETERMINISTIC_HASHING=1`, Darwin only), and `timeTheFixture` (gated `METALUI_BLUR_TIMING=1`, `FIXN`). `MetalUIPathTests`: `aTakenBufferIsExactlyCountZerosWhateverTheSlotHeld` (seven held/taken pairs, cells and every slot). Byte identity beyond the hash: `theFastBoxBlurEqualsTheReferenceByteForByte`, `theFastUnionEqualsTheReferenceByteForByte` and `aPooledBoxBlurEqualsTheReferenceByteForByte`, unchanged, green.

## Mutations (each reverted)
- Prefix clear removed in `zero(_: [Int32])`: `aPooledBoxBlurEqualsTheReferenceByteForByte` (36 issues), `aTakenBufferIsExactlyCountZerosWhateverTheSlotHeld` (15), `theBlurredTexturesAreMastersBytes`, `aDirtyPooledCacheRastersEqualACleanOnesIncludingNestedLeaves` red.
- Over-long buffer not cut: `aTakenBufferIsExactlyCountZerosWhateverTheSlotHeld` red (9).
- Grow arm one element short: the same test red (3) and `aPooledBoxBlurEqualsTheReferenceByteForByte` red (14).
- Vertical pass rounding `(sums + half) / width` to `sums / width`: `theFastBoxBlurEqualsTheReferenceByteForByte` (33), `aPooledBoxBlurEqualsTheReferenceByteForByte` (25), `theBlurredTexturesAreMastersBytes` red.
- `union` rounding `(p * q + 127) / 255` to `p * q / 255`: `theFastUnionEqualsTheReferenceByteForByte` red (23).
- `RasterCache.noteBlurred` counting twice: `aNoReadbackPageBlursWhatItDidAndOnlyOnItsFirstFrame` and `everyFreshWindowBlursItsOwnPageOnce` red.
- The old zero-fill back (`removeAll(keepingCapacity:)` then `append(contentsOf: repeatElement)`): `aBlurPageAllocatesAtMostWhatTheRewrittenBlurDoes` red.
- The grow arm with the iterator form: `aWarmRasterAllocatesNoScratch` red (it caught the first version of `zero`, whose partial grow allocated 63,201 against a cold 57,340).
- The horizontal pass's lead loop one short is an equivalent mutation (the first elements of a padded plane are zero), noted so nobody counts it.

## Cost
No frame path changed for an app that blurs nothing. Steady frames, element requests, `Frame`, `Hitbox` and the primitives are unchanged; no cache was added; no pin or ceiling moved.
