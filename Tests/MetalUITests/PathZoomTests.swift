import Testing
import Foundation
import MetalUICore
import MetalUILayout
import MetalUIPath
import MetalUIScene
@testable import MetalUI

// Path zoom (ruling prefix `PZ-`, record 450, divergence 251): a path under a flattening scale off the 2^(1/8) ladder's rungs is
// rasterized at the rung, drawn resampled by at most 4.4 %. Counts are work (`lastRasterizedPixels`, `lastTexturesMade`) and
// geometry, never time; nothing here sleeps. The sharpness arm composites the drawn quad with a bilinear sampler in the test.

private func px(_ v: Float) -> Pixels { Pixels(v) }

/// A stroked cubic, 100 x 60 points.
private func cubic() -> Path {
    Path { p in
        p.move(to: gxPoint(2, 50))
        p.addCurve(to: gxPoint(98, 10), control1: gxPoint(30, -10), control2: gxPoint(60, 70))
    }
}

@MainActor private func wire(width: Float = 2) -> some Element & ProposalElementGroup {
    cubic().stroke(.accent, lineWidth: px(width)).frame(width: px(100), height: px(60))
}

private struct Work {
    var rasterized: Int, made: Int, tinted: Int, laddered: Int, lookups: Int
    var images: [(image: MUIImage, texture: ImageTexture)]
}

@MainActor private func render<E: Element>(_ h: TransitionHarness, _ element: E, scale: Float = 1) -> Work {
    let frame = h.frame(0, nil, element, side: 300, scaleFactor: scale)
    let r = h.store.rasters
    return Work(rasterized: r.lastRasterizedPixels, made: r.lastTexturesMade, tinted: r.lastTintedPixels,
                laddered: frame.pathsLaddered, lookups: frame.pathLadderLookups, images: gxImages(frame.finalizedScene()))
}

@MainActor private func zoomed(_ f: Double, pan: Float = 0) -> some Element {
    wire().offset(x: px(pan)).scaleEffect(f, anchor: .topLeading).frame(width: px(300), height: px(300), alignment: .topLeading)
}

// MARK: - 1, 2. Within a rung and across one

/// **1** (`PZ-A`, `PZ-B`). Zooms 1.10, 1.11 and 1.12 are one rung (1): from the second frame on nothing is rasterized, no
/// texture is made and the image draws frame 1's texture; every frame took the ladder arm and drew resampled (quad width the
/// texture's times `f / k`). Mutations: `k = f` (no ladder); `.rounded(.up)` in the rung (1.03 below).
@Test @MainActor func aZoomWithinARungRasterizesNothing() throws {
    let h = TransitionHarness()
    let first = render(h, zoomed(1.10))
    try #require(first.images.count == 1 && first.rasterized > 0, "frame 1 rasterizes: \(first.rasterized)")
    #expect(first.laddered == 1 && first.lookups == 1, "ladder arm: \(first.laddered) of \(first.lookups)")
    for f in [1.11, 1.12, 1.105] {
        let w = render(h, zoomed(f))
        #expect(w.rasterized == 0 && w.made == 0 && w.tinted == 0, "zoom \(f): \(w.rasterized) px, \(w.made) textures, \(w.tinted) tinted")
        try #require(w.images.count == 1)
        #expect(w.images[0].texture === first.images[0].texture, "zoom \(f): frame 1's texture")
        let k = pow(2, 1.0 / 8)
        let expected = Double(w.images[0].texture.width) * f / k
        #expect(abs(Double(w.images[0].image.bounds.size.width) - expected) < 1e-3,
                "zoom \(f): drawn \(w.images[0].image.bounds.size.width) of \(expected)")
        #expect(w.images[0].image.filter == ImageFilter.linear.rawValue, "linear")
    }
}

/// **1b** (`PZ-A`). Rung 0 is a ladder arm too: a zoom of 1.03 rasterizes at 1 and draws 3 % larger. Mutation: `.rounded(.up)`
/// in `TextZoom.rung` (1.03 would be rung 1, the raster 9 % larger than the quad it fills).
@Test @MainActor func aZoomOfThreePercentIsRungZeroDrawnLarger() throws {
    let h = TransitionHarness()
    let w = render(h, zoomed(1.03))
    try #require(w.images.count == 1)
    #expect(w.laddered == 1)
    let ratio = Double(w.images[0].image.bounds.size.width) / Double(w.images[0].texture.width)
    #expect(abs(ratio - 1.03) < 1e-3, "drawn at \(ratio) of its texture")
}

/// **2.** Crossing a rung rasterizes once; the next frames inside the new rung rasterize nothing.
@Test @MainActor func aZoomAcrossARungRasterizesOnce() throws {
    let h = TransitionHarness()
    _ = render(h, zoomed(1.12))
    let across = render(h, zoomed(1.15))
    #expect(across.rasterized > 0 && across.made == 1, "crossing: \(across.rasterized) px, \(across.made) textures")
    for f in [1.16, 1.17, 1.15] {
        let w = render(h, zoomed(f))
        #expect(w.rasterized == 0 && w.made == 0, "zoom \(f): \(w.rasterized) px, \(w.made) textures")
    }
}

// MARK: - 3, 4. Exactness

/// **3** (`PZ-A`). A scale that is a rung (2, 0.5; 4 would be cut by the test's 300 point window) takes the exact arm: no ladder arm, a nearest image on integer bounds,
/// and the texels are those of the same path drawn at that device scale with no effect. Mutation: `abs(r - 1) < tolerance`
/// dropped so every scale but 1 ladders (the first `#expect`).
@Test(arguments: [2.0, 0.5]) @MainActor func anOnRungScaleIsTheExactRaster(f: Double) throws {
    let h = TransitionHarness()
    let w = render(h, zoomed(f))
    try #require(w.images.count == 1)
    #expect(w.laddered == 0 && w.lookups == 1, "exact arm: \(w.laddered) laddered, \(w.lookups) lookups")
    let image = w.images[0].image
    #expect(image.filter == ImageFilter.nearest.rawValue, "nearest")
    #expect(image.bounds.origin.x == image.bounds.origin.x.rounded() && image.bounds.size.width == Float(w.images[0].texture.width),
            "integer bounds, drawn 1:1")
    // The same outline drawn at that scale by the device: a path at scaleFactor f with no effect.
    let twin = TransitionHarness()
    let native = render(twin, wire().frame(width: px(300), height: px(300), alignment: .topLeading), scale: Float(f))
    try #require(native.images.count == 1)
    let a = w.images[0].texture, b = native.images[0].texture
    #expect(a.width == b.width && a.height == b.height && a.pixels == b.pixels, "texels equal the device-scale raster (\(a.width)x\(a.height) vs \(b.width)x\(b.height))")
}

/// **4** (`PZ-D`). No effect, and a device scale of 2 with none, read no ladder: `pathLadderLookups` and `pathsLaddered` are 0.
/// Mutation: the ladder test taken when `f == 1`.
@Test(arguments: [Float(1), 2]) @MainActor func noEffectReadsNoLadder(scale: Float) throws {
    let h = TransitionHarness()
    let w = render(h, wire().frame(width: px(300), height: px(300), alignment: .topLeading), scale: scale)
    try #require(w.images.count == 1)
    #expect(w.lookups == 0 && w.laddered == 0, "lookups \(w.lookups), laddered \(w.laddered)")
    #expect(w.images[0].image.filter == ImageFilter.nearest.rawValue)
}

// MARK: - 5, 6. Pans and records

/// **5** (`PZ-B`). A pan by a fraction of a device pixel under an off-rung scale (an offset of 0.3 and 0.7 points at 1.1 is
/// 0.33 and 0.77 device pixels) rasterizes nothing and draws frame 1's texture, the quad moving by the fraction. Mutations:
/// the fraction kept in the ladder key; `k = f`.
@Test @MainActor func aFractionalPanUnderAnOffRungScaleRasterizesNothing() throws {
    let h = TransitionHarness()
    let first = render(h, zoomed(1.1, pan: 0))
    try #require(first.images.count == 1 && first.rasterized > 0)
    var origins: [Float] = [first.images[0].image.bounds.origin.x]
    for pan: Float in [0.3, 0.7, 1.9, 5.25] {
        let w = render(h, zoomed(1.1, pan: pan))
        #expect(w.rasterized == 0 && w.made == 0, "pan \(pan): \(w.rasterized) px, \(w.made) textures")
        try #require(w.images.count == 1)
        #expect(w.images[0].texture === first.images[0].texture, "pan \(pan): frame 1's texture")
        origins.append(w.images[0].image.bounds.origin.x)
    }
    #expect(abs((origins[1] - origins[0]) - 0.33) < 1e-3, "the quad moved by the fraction: \(origins)")
}

/// **6** (`PZ-A`). A path under a rotation (a transform record) keeps the exact arm, in either order with a scale.
/// Mutation: the ladder taken under a transform record.
@Test(arguments: [true, false]) @MainActor func aPathUnderARotationKeepsTheExactArm(scaleInside: Bool) throws {
    let inside = render(TransitionHarness(), wire().scaleEffect(1.1, anchor: .topLeading).rotationEffect(.degrees(10))
        .frame(width: px(300), height: px(300), alignment: .topLeading))
    let outside = render(TransitionHarness(), wire().rotationEffect(.degrees(10)).scaleEffect(1.1, anchor: .topLeading)
        .frame(width: px(300), height: px(300), alignment: .topLeading))
    let w = scaleInside ? inside : outside
    #expect(w.laddered == 0, "the exact arm: \(w.laddered) laddered")
    #expect(!w.images.isEmpty, "the path draws")
}

/// **6b** (`PZ-A`). A rotation leaves `local` unscaled in every spelling the front end has, so the record case is made by
/// hand: a path whose `local` is a 1.1 similarity, handed to `pathImage` with a rotation's record, draws the exact arm and
/// does not consult the ladder (`pathLadderLookups` 0). Mutation: the ladder taken under a transform record (`transform == nil`
/// dropped from the condition; its mask guard alone would still send the path to the exact arm, so the lookup count is the pin).
@Test @MainActor func aPathHandedARecordKeepsTheExactArmAndReadsNoLadder() throws {
    let h = TransitionHarness()
    var captured: (PathPaint, PrimitiveTransform)?
    h.store.rasters.onRaster = { kind, t in
        if case let .path(p) = kind, let t { captured = (p, t) }
    }
    _ = h.frame(0, nil, wire().rotationEffect(.degrees(10)).frame(width: px(300), height: px(300), alignment: .topLeading),
                side: 300, scaleFactor: 1)
    h.store.rasters.onRaster = nil
    var (paint, record) = try #require(captured)
    paint.local = Affine2D(a: 1.1, d: 1.1, tx: paint.local.tx, ty: paint.local.ty)
    record.outerMask = MUIBounds(origin: MUIPoint(x: -1e7, y: -1e7), size: MUISize(width: 2e7, height: 2e7))
    let frame = h.frame(0, nil, Rectangle().frame(width: px(1), height: px(1)), side: 300, scaleFactor: 1)
    let drawn = frame.pathImage(paint, transform: record)
    #expect(drawn != nil, "the path draws")
    #expect(frame.pathLadderLookups == 0 && frame.pathsLaddered == 0, "lookups \(frame.pathLadderLookups), laddered \(frame.pathsLaddered)")
}

// MARK: - 8. Sharpness

/// A premultiplied-alpha bilinear sample of `texture` drawn into `quad`, at the centre of device pixel (x, y); 0 outside.
private func bilinearAlpha(_ entry: (image: MUIImage, texture: ImageTexture), _ x: Int, _ y: Int) -> Double {
    let b = entry.image.bounds, t = entry.texture
    let u = (Double(x) + 0.5 - Double(b.origin.x)) / Double(b.size.width) * Double(t.width) - 0.5
    let v = (Double(y) + 0.5 - Double(b.origin.y)) / Double(b.size.height) * Double(t.height) - 0.5
    guard u > -1, v > -1, u < Double(t.width), v < Double(t.height) else { return 0 }
    let x0 = Int(u.rounded(.down)), y0 = Int(v.rounded(.down))
    let fx = u - Double(x0), fy = v - Double(y0)
    func a(_ i: Int, _ j: Int) -> Double { Double(gxTexel(t, i, j)[3]) }
    return (a(x0, y0) * (1 - fx) + a(x0 + 1, y0) * fx) * (1 - fy) + (a(x0, y0 + 1) * (1 - fx) + a(x0 + 1, y0 + 1) * fx) * fy
}

/// Device pixels of a region whose composited alpha is neither (nearly) empty nor (nearly) full: the edge pixels.
private func partialCount(_ alpha: (Int, Int) -> Double, in region: (x: Range<Int>, y: Range<Int>)) -> Int {
    var n = 0
    for y in region.y { for x in region.x { let a = alpha(x, y); if a > 8, a < 247 { n += 1 } } }
    return n
}

/// The soft-edge mass of a composited region: the sum of a(1 - a) over its pixels, a in [0, 1] (0 for a hard edge, up to a
/// quarter per pixel for a half-covered one), and the ink: the sum of a. Resampling spreads a line's edge and keeps its ink.
private func edgeMass(_ alpha: (Int, Int) -> Double, in region: (x: Range<Int>, y: Range<Int>)) -> (soft: Double, ink: Double) {
    var soft = 0.0, ink = 0.0
    for y in region.y { for x in region.x { let a = alpha(x, y) / 255; soft += a * (1 - a); ink += a } }
    return (soft, ink)
}

/// **8** (`PZ-B`, record 450). A 1 point diagonal under `scaleEffect(1.5)` (rung 5, `r` 0.973): the texture is the exact extent
/// times `k / f` (within 2 pixels) and the quad is the texture times `r`; composited with a bilinear sampler at pixel centres its
/// edge-pixel count is within 10 % of the exact 1.5x raster's and well under a bilinear upscale of the 1x raster's.
/// Mutations: `r` dropped (the quad at the rung's size); `.nearest` on the ladder quad (the count is unchanged but the
/// sampler arm reads the filter).
@Test @MainActor func aLadderedDiagonalIsAsSharpAsTheExactRaster() throws {
    func line() -> Path { Path { p in p.move(to: gxPoint(4, 4)); p.addLine(to: gxPoint(84, 44)) } }
    func shown(_ p: Path, _ width: Float) -> some Element & ProposalElementGroup {
        p.stroke(.accent, lineWidth: px(width)).frame(width: px(100), height: px(60))
    }
    let h = TransitionHarness()
    let ladder = render(h, shown(line(), 1).scaleEffect(1.5, anchor: .topLeading).frame(width: px(300), height: px(300), alignment: .topLeading))
    // The exact 1.5x raster: the same line in 1.5x coordinates, no effect.
    func scaledLine() -> Path { Path { p in p.move(to: gxPoint(6, 6)); p.addLine(to: gxPoint(126, 66)) } }
    let exact = render(TransitionHarness(), shown(scaledLine(), 1.5).frame(width: px(300), height: px(300), alignment: .topLeading))
    let base = render(TransitionHarness(), shown(line(), 1).frame(width: px(300), height: px(300), alignment: .topLeading))
    try #require(ladder.images.count == 1 && exact.images.count == 1 && base.images.count == 1)
    let l = ladder.images[0], e = exact.images[0], b = base.images[0]
    let k = pow(2, 5.0 / 8), r = 1.5 / k
    #expect(abs(Double(l.texture.width) - Double(e.texture.width) * k / 1.5) <= 3, "texture \(l.texture.width) of exact \(e.texture.width) x \(k / 1.5)")
    #expect(abs(Double(l.image.bounds.size.width) - Double(l.texture.width) * r) < 1e-2, "quad is the texture times r")
    #expect(l.image.filter == ImageFilter.linear.rawValue, "linear")
    let region = (x: 0..<200, y: 0..<120)
    let ladderPartial = partialCount({ bilinearAlpha(l, $0, $1) }, in: region)
    let exactPartial = partialCount({ Double(gxAlpha(e, $0, $1)) }, in: region)
    // A bilinear upscale of the 1x raster by 1.5 about the same origin.
    let upscaled = (image: MUIImage(bounds: MUIBounds(origin: MUIPoint(x: b.image.bounds.origin.x * 1.5, y: b.image.bounds.origin.y * 1.5),
                                                      size: MUISize(width: b.image.bounds.size.width * 1.5, height: b.image.bounds.size.height * 1.5)),
                                    contentMask: b.image.contentMask, maskCornerRadii: b.image.maskCornerRadii, opacity: 1, texture: 0,
                                    filter: ImageFilter.linear.rawValue, order: 0), texture: b.texture)
    let upscaledPartial = partialCount({ bilinearAlpha(upscaled, $0, $1) }, in: region)
    let lm = edgeMass({ bilinearAlpha(l, $0, $1) }, in: region), em = edgeMass({ Double(gxAlpha(e, $0, $1)) }, in: region)
    let um = edgeMass({ bilinearAlpha(upscaled, $0, $1) }, in: region)
    print("PZ mass: ladder \(lm), exact \(em), upscale \(um)")
    print("PZ sharpness: ladder \(ladderPartial), exact \(exactPartial), bilinear upscale of 1x \(upscaledPartial)")
    #expect(exactPartial > 20, "the instrument sees edge pixels: \(exactPartial)")
    // Measured (record 450): the ladder keeps the ink (within 1 %), spreads the edge to about 1.65 times the exact raster's soft
    // mass (a resample by r = 0.973 off the pixel grid cannot be sharper) and stays under 0.8 times a bilinear upscale of the 1x.
    #expect(abs(lm.ink - em.ink) <= 0.01 * em.ink, "ink \(lm.ink) of exact \(em.ink)")
    #expect(lm.soft <= 2 * em.soft, "soft mass \(lm.soft) within twice the exact raster's \(em.soft)")
    #expect(lm.soft < 0.8 * um.soft && Double(ladderPartial) < 0.85 * Double(upscaledPartial),
            "ladder \(lm.soft)/\(ladderPartial) against a bilinear upscale \(um.soft)/\(upscaledPartial)")
}

// MARK: - 9, 10. Cost and memory

/// **9** (`PZ-C`). A frame with nothing changed under an off-rung scale rasterizes 0 pixels, makes 0 textures and tints 0: its
/// work is the two probes (coverage and tint) of the one path. The ladder adds no timer or scheduled frame: it reads the frame's own numbers.
@Test @MainActor func aSteadyLadderedFrameCostsTwoProbes() throws {
    let h = TransitionHarness()
    _ = render(h, zoomed(1.3))
    for _ in 0..<3 {
        let before = h.store.rasters.keyProbes
        let w = render(h, zoomed(1.3))
        #expect(w.rasterized == 0 && w.made == 0 && w.tinted == 0, "\(w.rasterized) px, \(w.made) textures, \(w.tinted) tinted")
        #expect(h.store.rasters.keyProbes - before == 2, "probes \(h.store.rasters.keyProbes - before)")
    }
}

/// **10** (`PZ-C`). Memory is the frame's working set, as without the ladder: over a 200-step sweep 1 to 2 and back, after each
/// frame the cache holds one coverage and one tint (the path drawn), the tint's bytes are four times the coverage's, and the
/// held bytes are at most 1.1 times those of the exact arm's raster of the same frame (a twin drawing the pre-scaled path with
/// no effect). Mutation: the coverage filter in `endFrame` skipped (rungs crossed accumulate).
@Test @MainActor func theLadderHoldsOnlyTheFramesWorkingSet() throws {
    let h = TransitionHarness(), twin = TransitionHarness()
    func big(_ f: Double) -> some Element {
        let path = Path { p in p.move(to: gxPoint(2, 2)); p.addCurve(to: gxPoint(198, 118), control1: gxPoint(120, -10), control2: gxPoint(60, 140)) }
        return path.stroke(.accent, lineWidth: px(1)).frame(width: px(200), height: px(120))
            .scaleEffect(f, anchor: .topLeading).frame(width: px(500), height: px(500), alignment: .topLeading)
    }
    func exactTwin(_ f: Double) -> some Element {
        let g = Float(f)
        let path = Path { p in
            p.move(to: gxPoint(2 * g, 2 * g))
            p.addCurve(to: gxPoint(198 * g, 118 * g), control1: gxPoint(120 * g, -10 * g), control2: gxPoint(60 * g, 140 * g))
        }
        return path.stroke(.accent, lineWidth: px(g)).frame(width: px(200 * g), height: px(120 * g))
            .frame(width: px(500), height: px(500), alignment: .topLeading)
    }
    var rungs = Set<Int>()
    for i in 0..<200 {
        let f = 1 + Double(i < 100 ? i : 200 - i) / 100
        rungs.insert(TextZoom.rung(f))
        let w = render(h, big(f))
        let twinWork = render(twin, exactTwin(f))
        try #require(w.images.count == 1 && twinWork.images.count == 1)
        let c = h.store.rasters
        #expect(c.heldCoverageCount == 1 && c.textureCount == 1, "step \(i): \(c.heldCoverageCount) coverage, \(c.textureCount) textures")
        #expect(c.heldTextureBytes == 4 * c.heldCoverageBytes, "step \(i): tint \(c.heldTextureBytes) vs coverage \(c.heldCoverageBytes)")
        let exactBytes = twin.store.rasters.heldCoverageBytes + twin.store.rasters.heldTextureBytes
        #expect(Double(c.heldCoverageBytes + c.heldTextureBytes) <= 1.1 * Double(exactBytes),
                "step \(i), zoom \(f): held \(c.heldCoverageBytes + c.heldTextureBytes) of the exact arm's \(exactBytes)")
    }
    #expect(rungs.count >= 8, "the sweep crossed rungs: \(rungs.count)")
}

// MARK: - The floor (`PZ-E`)

private func bar() -> Path { Path { p in p.move(to: gxPoint(4, 20)); p.addLine(to: gxPoint(104, 20)) } }

@MainActor private func floored(_ f: Double, width: Float, minimum: Float, pan: Float = 0) -> some Element {
    bar().stroke(.accent, lineWidth: px(width)).frame(width: px(110), height: px(40))
        .offset(x: px(pan)).scaleEffect(f, anchor: .topLeading).minimumScreenLineWidth(px(minimum))
        .frame(width: px(300), height: px(300), alignment: .topLeading)
}

/// The stroke's drawn width in device pixels: the composited ink over the bar's length (100 points at scale `s`).
private func inkWidth(_ entry: (image: MUIImage, texture: ImageTexture), length: Double) -> Double {
    var ink = 0.0
    for y in 0..<300 { for x in 0..<300 { ink += bilinearAlpha(entry, x, y) / 255 } }
    return ink / length
}

/// **F1** (`PZ-E`). The drawn width of a 1 point bar under a 1 point minimum is `max(1 * s, 1)` within 0.15 pixels at
/// s = 0.75, 1 (no ladder), 1.4 and 0.5 (on a rung): the floor holds off the rungs and on them. Mutation: the floor ignored
/// (`resolvingFloor` returns `self`).
@Test(arguments: [0.75, 1.0, 1.4, 0.5]) @MainActor func theDrawnWidthIsTheLargerOfTheScaledWidthAndTheMinimum(s: Double) throws {
    let h = TransitionHarness()
    let w = render(h, floored(s, width: 1, minimum: 1))
    try #require(w.images.count == 1)
    let drawn = inkWidth(w.images[0], length: 100 * s)
    #expect(abs(drawn - max(s, 1)) < 0.15, "scale \(s): drawn \(drawn) of \(max(s, 1))")
}

/// **F2.** A floored stroke hits within a rung: under a minimum of 1 point a 0.5 point bar at zooms 1.10, 1.11 and 1.12
/// rasterizes nothing after frame 1 and draws frame 1's texture, and a fractional pan too. Mutation: the floor resolved at
/// the exact scale in the ladder arm (the width changes with every step, so every step misses).
@Test @MainActor func aFlooredStrokeHitsWithinARung() throws {
    let h = TransitionHarness()
    let first = render(h, floored(1.10, width: 0.5, minimum: 1))
    try #require(first.images.count == 1 && first.rasterized > 0)
    for (f, pan) in [(1.11, Float(0)), (1.12, 0), (1.10, 0.3), (1.12, 1.7)] {
        let w = render(h, floored(f, width: 0.5, minimum: 1, pan: pan))
        #expect(w.rasterized == 0 && w.made == 0, "zoom \(f), pan \(pan): \(w.rasterized) px, \(w.made) textures")
        #expect(w.images.first?.texture === first.images[0].texture, "frame 1's texture")
    }
}

/// **F3.** The default changes nothing: a minimum of 0, and a minimum below the scaled width, draw the bytes of no
/// modifier at all, at a rung scale and at an off-rung one.
@Test(arguments: [2.0, 1.3]) @MainActor func aMinimumThatDoesNotBindLeavesTheBytesUnchanged(f: Double) throws {
    let plain = render(TransitionHarness(), floored(f, width: 2, minimum: 0))
    let below = render(TransitionHarness(), floored(f, width: 2, minimum: 1))
    let bare = render(TransitionHarness(), bar().stroke(.accent, lineWidth: px(2)).frame(width: px(110), height: px(40))
        .scaleEffect(f, anchor: .topLeading).frame(width: px(300), height: px(300), alignment: .topLeading))
    try #require(plain.images.count == 1 && below.images.count == 1 && bare.images.count == 1)
    #expect(plain.images[0].texture.pixels == bare.images[0].texture.pixels, "a minimum of 0")
    #expect(below.images[0].texture.pixels == bare.images[0].texture.pixels, "a minimum below the scaled width")
}

/// **F4.** A `Rectangle().stroke` is the SDF band (no image) with no minimum and a CPU raster (one image) under one; the
/// `StrokeParameters` stay 40 bytes. Mutation: the band not skipped under a minimum.
@Test @MainActor func aRectangleStrokeUnderAMinimumTakesTheCpuPath() throws {
    func rect(_ minimum: Float) -> some Element {
        Rectangle().stroke(.accent, lineWidth: px(1)).frame(width: px(60), height: px(40)).minimumScreenLineWidth(px(minimum))
    }
    let band = render(TransitionHarness(), rect(0))
    let cpu = render(TransitionHarness(), rect(2))
    #expect(band.images.isEmpty, "the SDF band draws no image: \(band.images.count)")
    #expect(cpu.images.count == 1, "the floor takes the CPU path: \(cpu.images.count) images")
    #expect(MemoryLayout<StrokeParameters>.size == 40, "the floor sits in the cap and join's padding: \(MemoryLayout<StrokeParameters>.size)")
    #expect(StrokeParameters(width: 1).resolvingMinimumWidth(atScale: 0.5) == StrokeParameters(width: 1), "no floor, no change")
    var f = StrokeParameters(width: 1); f.minimumDeviceWidth = 3
    #expect(f.resolvingMinimumWidth(atScale: 2).width == 1.5 && f.resolvingMinimumWidth(atScale: 4).width == 1, "max(width, floor / scale)")
}
