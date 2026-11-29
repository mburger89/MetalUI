import Testing
import Foundation
import Metal
import MetalUICore
import MetalUILayout
import MetalUIScene
import MetalUITextSystem
import MetalUITestSupport
@testable import MetalUI
@testable import MetalUIRender

// MetalCreator gap DZ-a (ruling `TZ-G`, record 448; amends `TZ-A` and `TZ-D`): text under a similarity (a uniform scale combined
// with a rotation, in either order) re-keys on the same `2^(1/8)` ladder as a bare scale; skew, a non-uniform scale and a
// projection keep the device raster (divergence 106's residue). Counts are work and geometry, except the one render arm.

private func px(_ v: Float) -> Pixels { Pixels(v) }
@MainActor private func label() -> Text { Text("Aa").font(size: 12) }

/// The rung a similarity scale `s` is raster at: `2^(n/8)` (a ladder test's expected value, from the ladder's own definition).
private func rung(_ s: Double) -> Double { pow(2, (log2(s) * 8).rounded() / 8) }

/// The atlas key scale (`GlyphKey.scaleFactor`) each glyph of `scene` was packed at, on `frame`'s atlas.
@MainActor private func keyScales(_ frame: Frame, _ scene: Scene) -> [Double] {
    scene.glyphs.compactMap { g in
        frame.glyphAtlas.key(forAtlasX: g.atlasBounds.origin.x, y: g.atlasBounds.origin.y,
                             width: g.atlasBounds.size.width, height: g.atlasBounds.size.height).map { Double($0.scaleFactor) }
    }
}

// MARK: - S1. the rung

/// **S1.** A scale around a rotation re-keys at the scale's rung, in either order, at a right angle, at an arbitrary angle and at
/// a fractional rung (`2^(3/8)`), and every glyph's key scale is that rung. Reverted (`similarityScale` returning 1), every arm
/// reads 0 re-keyed and key scale 1.
@Test @MainActor func aScaleAroundARotationRekeysAtTheScalesRung() throws {
    let fractional = pow(2, 3.0 / 8)
    func check<E: Element>(_ name: String, _ element: E, scale: Double) throws {
        let h = ZoomHarness()
        let frame = h.frame(element)
        let scene = frame.finalizedScene()
        try #require(!scene.glyphs.isEmpty, "\(name): glyphs")
        #expect(frame.glyphsRekeyed == scene.glyphs.count && frame.glyphRekeyFallbacks == 0, "\(name): re-keyed \(frame.glyphsRekeyed) of \(scene.glyphs.count)")
        let scales = keyScales(frame, scene)
        #expect(scales.count == scene.glyphs.count && scales.allSatisfy { abs($0 - rung(scale)) < 1e-4 },
                "\(name): key scales \(scales), the rung \(rung(scale))")
        for g in scene.glyphs { #expect(g.transform != 0, "\(name): the rotation is still a record") }
    }
    try check("scale outside 90", label().rotationEffect(.degrees(90)).scaleEffect(4), scale: 4)
    try check("scale inside 90", label().scaleEffect(4).rotationEffect(.degrees(90)), scale: 4)
    try check("scale outside 30", label().rotationEffect(.degrees(30)).scaleEffect(4), scale: 4)
    try check("scale inside 30", label().scaleEffect(4).rotationEffect(.degrees(30)), scale: 4)
    try check("fractional rung", label().rotationEffect(.degrees(30)).scaleEffect(fractional), scale: fractional)
    try check("two scales and a rotation", label().scaleEffect(2).rotationEffect(.degrees(30)).scaleEffect(2), scale: 4)
    try check("a shrink", label().rotationEffect(.degrees(30)).scaleEffect(0.5), scale: 0.5)
}

/// **S1b.** The similarity test itself: a rotation and a reflection of any scale give `sqrt(|det|)`, and everything else gives 1.
/// Reverted, the first arms read 1; with the tolerance removed the rotation arms read 1.
@Test func theSimilarityScaleIsTheRootOfTheDeterminantOnlyForASimilarity() {
    func map(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Homography2D {
        Homography2D(a: a, b: b, c: c, d: d, tx: 5, ty: -3, g: 0, h: 0, i: 1)
    }
    let cos30 = cos(Double.pi / 6), sin30 = sin(Double.pi / 6)
    #expect(abs(TextZoom.similarityScale(map(4 * cos30, 4 * sin30, -4 * sin30, 4 * cos30)) - 4) < 1e-9)
    #expect(abs(TextZoom.similarityScale(map(0, 3, -3, 0)) - 3) < 1e-9)
    #expect(abs(TextZoom.similarityScale(map(2, 0, 0, -2)) - 2) < 1e-9, "a reflection is a similarity")
    #expect(TextZoom.similarityScale(map(2, 0, 0, 1)) == 1, "anisotropic")
    #expect(TextZoom.similarityScale(map(1, 0, 0.5, 1)) == 1, "skew")
    #expect(TextZoom.similarityScale(map(4, 0, 0, 4.004)) == 1, "a near-uniform scale off by 0.1 percent is not one")
    #expect(TextZoom.similarityScale(map(0, 0, 0, 0)) == 1, "singular")
    let projective = Homography2D(a: 4, b: 0, c: 0, d: 4, tx: 0, ty: 0, g: 0.001, h: 0, i: 1)
    #expect(TextZoom.similarityScale(projective) == 1, "a projective part")
}

// MARK: - S2. sharpness

private let side = 200

@MainActor private func alpha<E: Element>(_ content: E) throws -> [UInt8] {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    let renderer = try Renderer(device: device)
    let boxed = content.frame(width: Pixels(Float(side)), height: Pixels(Float(side)), alignment: .center)
    let frame = TransitionHarness().frame(0, nil, boxed, side: Float(side))
    renderer.upload(frame.glyphAtlas)
    let pixels = try renderer.renderOffscreen(frame.finalizedScene(), size: Size(width: DevicePixels(Int32(side)), height: DevicePixels(Int32(side))))
    return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
}

/// The edge crispness of an alpha image: the mean squared coverage over the mean coverage (`sum a^2 / sum a`, in 0...255). A
/// blurred edge spreads coverage over more pixels at lower values, so it lowers this; it needs no alignment, which a rotated
/// 12 pt and 48 pt layout (a pixel or two apart, then rotated about different centres) would not give a pixel difference.
private func crispness(_ a: [UInt8]) -> Double {
    let total = a.reduce(0) { $0 + Double($1) }, squares = a.reduce(0) { $0 + Double($1) * Double($1) }
    return total > 0 ? squares / total : 0
}

private func ink(_ a: [UInt8]) -> Double { a.reduce(0) { $0 + Double($1) } }

/// **S2 (probe `Z3`/`Z4`: SwiftUI is vector-exact under rotation, 0 px apart in either order).** "Hag" at 12 pt rotated 30 degrees
/// and scaled 4x (either order) against real 48 pt text rotated 30 degrees: the re-keyed raster has the reference's edge crispness
/// (within 6 percent) and its ink (within 4 percent), where the control (the same tree with a scale off uniform by 0.1 percent, which
/// keeps the device raster: the resample master draws) is more than 12 percent softer. Numbers in the record. Reverted, both arms
/// read the control's crispness.
@Test @MainActor func aRotatedScaledTextIsAsSharpAsTextAtTheScaledSize() throws {
    let angle = Angle.degrees(30)
    let reference = try alpha(Text("Hag").font(size: 48).rotationEffect(angle))
    try #require(ink(reference) > 20_000, "set up: the reference has ink")
    let want = crispness(reference)
    let inside = try alpha(Text("Hag").font(size: 12).scaleEffect(4).rotationEffect(angle))
    let outside = try alpha(Text("Hag").font(size: 12).rotationEffect(angle).scaleEffect(4))
    let resampled = try alpha(Text("Hag").font(size: 12).rotationEffect(angle).scaleEffect(x: 4, y: 4.004))
    print("S2 crispness: reference \(want), scale inside \(crispness(inside)), scale outside \(crispness(outside)), resample \(crispness(resampled)); ink \(ink(reference)), \(ink(inside)), \(ink(outside)), \(ink(resampled))")
    for (name, got) in [("scale inside", inside), ("scale outside", outside)] {
        #expect(abs(crispness(got) - want) <= 0.06 * want, "\(name): crispness \(crispness(got)) against the reference's \(want)")
        #expect(abs(ink(got) - ink(reference)) <= 0.04 * ink(reference), "\(name): ink \(ink(got)) against \(ink(reference))")
    }
    #expect(crispness(resampled) < 0.88 * want, "set up: the resample is the soft control (\(crispness(resampled)) of \(want))")
}

// MARK: - S3. what keeps the device raster

/// **S3.** A scale of `x: 2, y: 1` around a rotation, a skew and a projection keep the device raster (no re-key, the plain slots),
/// and a bare scale re-keys exactly as before: the same slots as real text at the scaled size. Reverted to a similarity test
/// that accepts anything (`scale = sqrt(|det|)` unguarded), the anisotropic and skew arms re-key.
@Test @MainActor func aMapThatIsNoSimilarityKeepsTheDeviceRaster() throws {
    let plain = ZoomHarness().frame(label()).finalizedScene()
    func check<E: Element>(_ name: String, _ element: E) {
        let frame = ZoomHarness().frame(element)
        let scene = frame.finalizedScene()
        #expect(scene.glyphs.count == plain.glyphs.count, "\(name): the same glyphs")
        #expect(scene.glyphs.map(\.atlasBounds.size.width) == plain.glyphs.map(\.atlasBounds.size.width)
                && scene.glyphs.map(\.atlasBounds.size.height) == plain.glyphs.map(\.atlasBounds.size.height), "\(name): the plain slots")
        #expect(frame.glyphsRekeyed == 0 && frame.glyphRekeyLookups == 0, "\(name): re-keyed \(frame.glyphsRekeyed), lookups \(frame.glyphRekeyLookups)")
    }
    check("anisotropic outside a rotation", label().rotationEffect(.degrees(30)).scaleEffect(x: 2, y: 1))
    check("skew", label().transformEffect(Transform2D(a: 2, b: 0, c: 1, d: 2, tx: 0, ty: 0)))
    check("a projection", label().rotation3DEffect(.degrees(40), axis: (x: 0, y: 1, z: 0), perspective: 1))
    let bare = ZoomHarness().frame(label().scaleEffect(2))
    let native = ZoomHarness().frame(Text("Aa").font(size: 24)).finalizedScene()
    let bareScene = bare.finalizedScene()
    #expect(bare.glyphsRekeyed == bareScene.glyphs.count && bare.glyphRekeyFallbacks == 0, "a bare scale re-keys as before")
    for (n, s) in zip(native.glyphs, bareScene.glyphs) {
        #expect(abs(s.atlasBounds.size.width - n.atlasBounds.size.width) <= 1 && abs(s.atlasBounds.size.height - n.atlasBounds.size.height) <= 1,
                "a bare scale's slot \(s.atlasBounds.size) is real 24 pt text's \(n.atlasBounds.size)")
    }
    #expect(keyScales(bare, bareScene).allSatisfy { abs($0 - rung(2)) < 1e-4 }, "a bare scale's rung")
}

// MARK: - S4. cost

/// **S4a.** A glyph at its device scale costs nothing extra, with or without a transform: `rekeyedGlyph` allocates nothing, reads
/// no dictionary (`glyphRekeyLookups` 0) and returns `nil` for a bare glyph, a rotated one and a translated one. Reverted to a
/// lookup moved ahead of the rung check, the lookups read 3.
@Test @MainActor func aGlyphAtItsDeviceScaleCostsNothingUnderAnyTransform() throws {
    let h = ZoomHarness()
    let frame = h.frame(label())
    let glyph = try #require(frame.finalizedScene().glyphs.first)
    let rotated = PrimitiveTransform(homography: Homography2D(a: cos(0.5), b: sin(0.5), c: -sin(0.5), d: cos(0.5), tx: 0, ty: 0, g: 0, h: 0, i: 1),
                                     outerMask: MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 100, height: 100)), outerMaskRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0), outerDepth: 0)
    let moved = PrimitiveTransform(homography: Homography2D(a: 1, b: 0, c: 0, d: 1, tx: 9, ty: 4, g: 0, h: 0, i: 1),
                                   outerMask: MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 100, height: 100)), outerMaskRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0), outerDepth: 0)
    var rekeyed = 0
    func run() {
        if frame.rekeyedGlyph(glyph) != nil { rekeyed += 1 }
        if frame.rekeyedGlyph(glyph, transform: rotated) != nil { rekeyed += 1 }
        if frame.rekeyedGlyph(glyph, transform: moved) != nil { rekeyed += 1 }
    }
    #if canImport(Darwin)
    let allocations = try #require(countAllocations { run() })
    #expect(allocations == 0, "allocated \(allocations)")
    #else
    run()
    #endif
    #expect(rekeyed == 0, "none is re-keyed")
    #expect(frame.glyphRekeyLookups == 0, "no dictionary was read: \(frame.glyphRekeyLookups)")
}

/// **S4b.** The steady frame: an idle frame of rotated scaled text after the first rasterizes nothing and packs no slot, asks the
/// same element requests as the tree that keeps the device raster (the control scale off uniform by 0.1 percent), and a frame of
/// plain text and rotated plain text read 0 lookups. Reverted, the first frame's re-key count reads 0.
@Test @MainActor func anIdleFrameOfRotatedScaledTextRasterizesNothingAndAsksNoMore() throws {
    func tree(_ y: Double) -> some Element { label().rotationEffect(.degrees(30)).scaleEffect(x: 4, y: y) }
    let h = ZoomHarness()
    let first = h.frame(tree(4))
    let firstScene = first.finalizedScene()
    #expect(first.glyphsRekeyed == firstScene.glyphs.count && first.glyphsRekeyed > 0, "the first frame re-keys \(first.glyphsRekeyed)")
    let before = h.system.rasterized
    let idle = h.frame(tree(4), t: 1)
    #expect(h.system.rasterized == before, "an idle frame rasterized \(h.system.rasterized - before)")
    #expect(idle.glyphsRekeyed == idle.finalizedScene().glyphs.count, "the idle frame is re-keyed")
    let control = ZoomHarness()
    control.frame(tree(4.004))
    let steadyControl = control.frame(tree(4.004), t: 1)
    #expect(idle.elementRequests == steadyControl.elementRequests, "requests \(idle.elementRequests) against the control's \(steadyControl.elementRequests)")
    let plain = ZoomHarness().frame(label())
    let turned = ZoomHarness().frame(label().rotationEffect(.degrees(30)))
    #expect(plain.glyphRekeyLookups == 0 && turned.glyphRekeyLookups == 0, "no lookup at the device scale")
}

/// **S4c.** The atlas stays bounded: zooming a rotated text through 16 ladder steps (two octaves) packs at most one raster per
/// glyph per subpixel variant per rung, a second pass over the same steps rasterizes nothing, and after `reclaim()` the same
/// frame re-keys again with no fallback. Reverted, the first count reads 0 rungs and the `>=` set-up fails.
@Test @MainActor func zoomingARotatedTextPacksOneRasterSetPerRungAndReclaimStillApplies() throws {
    func tree(_ s: Double) -> some Element { label().rotationEffect(.degrees(30)).scaleEffect(s) }
    let h = ZoomHarness()
    let glyphs = h.frame(tree(1)).finalizedScene().glyphs.count
    let base = h.system.rasterized
    for n in 1...16 { h.frame(tree(pow(2, Double(n) / 8)), t: Double(n)) }
    let packed = h.system.rasterized - base
    #expect(packed >= 16, "set up: the steps rasterized \(packed)")
    #expect(packed <= 16 * 4 * glyphs, "at most one raster per glyph, variant and rung: \(packed) for \(glyphs) glyphs")
    let after = h.system.rasterized
    for n in 1...16 { h.frame(tree(pow(2, Double(n) / 8)), t: 20 + Double(n)) }
    #expect(h.system.rasterized == after, "a second pass rasterized \(h.system.rasterized - after)")
    h.atlas.reclaim()
    let frame = h.frame(tree(4), t: 50)
    #expect(frame.glyphsRekeyed == glyphs && frame.glyphRekeyFallbacks == 0, "after reclaim: \(frame.glyphsRekeyed) re-keyed, \(frame.glyphRekeyFallbacks) fallbacks")
}

// MARK: - S5. the portable text system

/// **S5.** The re-key is in `Frame`, so the portable text system gets it: the same trees re-key at the same rung over
/// `PortableTextSystem`, and the anisotropic one does not. Reverted, the first two read 0.
@Test @MainActor func thePortableTextSystemRekeysASimilarityToo() throws {
    let system = try tePortableSystem()
    func run<E: Element>(_ element: E) -> (Frame, Scene) {
        var root = element
        let frame = Frame(contentSize: Size(width: Pixels(200), height: Pixels(200)), scaleFactor: 1, stateTable: StateTable(),
                          textSystem: system, glyphAtlas: Window.makeGlyphAtlas(), timestamp: 0, transaction: nil, animationStore: AnimationStore())
        frame.render(&root)
        return (frame, frame.finalizedScene())
    }
    func check<E: Element>(_ name: String, _ element: E) {
        let (frame, scene) = run(element)
        #expect(!scene.glyphs.isEmpty && frame.glyphsRekeyed == scene.glyphs.count && frame.glyphRekeyFallbacks == 0, "\(name): re-keyed \(frame.glyphsRekeyed)")
        #expect(keyScales(frame, scene).allSatisfy { abs($0 - 4) < 1e-4 }, "\(name): the rung 4")
    }
    check("outside", label().rotationEffect(.degrees(30)).scaleEffect(4))
    check("inside", label().scaleEffect(4).rotationEffect(.degrees(30)))
    let (skewed, _) = run(label().rotationEffect(.degrees(30)).scaleEffect(x: 4, y: 1))
    #expect(skewed.glyphsRekeyed == 0, "anisotropic keeps the device raster")
}
