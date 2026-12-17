import Testing
import MetalUICore
import MetalUIScene
import MetalUIShaderTypes

// `Scene.drawListSplit(atSequence:layer:)`, `paints(over:fromSequence:layer:)` and `emissionCount` (`NV-D`, record 492): the
// cut of a finalized draw list at a (layer, emission sequence) position, and the allocation-free test of whether the suffix
// from it covers a pixel of some rects.

private func mb(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> MUIBounds {
    MUIBounds(origin: MUIPoint(x: x, y: y), size: MUISize(width: w, height: h))
}

private func rect(_ b: MUIBounds, mask: MUIBounds = mb(0, 0, 1000, 1000)) -> MUIRect {
    let none = MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0)
    return MUIRect(bounds: b, contentMask: mask, maskCornerRadii: none, background: MUIHsla(h: 0, s: 0, l: 0.5, a: 1),
                   borderColor: MUIHsla(h: 0, s: 0, l: 0, a: 0), cornerRadii: none,
                   borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0), order: 0, shape: 0)
}

private func glyph(_ b: MUIBounds) -> MUIGlyph {
    MUIGlyph(bounds: b, atlasBounds: mb(0, 0, 8, 12), contentMask: mb(0, 0, 1000, 1000),
             maskCornerRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0),
             color: MUIHsla(h: 0, s: 0, l: 1, a: 1), order: 0, transform: 0)
}

private func transform(a: Float = 1, b: Float = 0, c: Float = 0, d: Float = 1, tx: Float = 0, ty: Float = 0,
                       outer: MUIBounds = mb(0, 0, 4096, 4096)) -> MUITransform {
    MUITransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty, pixelScale: 1, _reserved: 0, outerMask: outer,
                 outerMaskRadii: MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0))
}

/// Emission order r0 g1 r2 r3 g4 r5 (six primitives, five runs after the coalescing of r2, r3).
private func sample() -> Scene {
    var scene = Scene()
    scene.insert(rect(mb(0, 0, 10, 10)))
    scene.insert(glyph(mb(0, 0, 8, 12)))
    scene.insert(rect(mb(20, 0, 10, 10)))
    scene.insert(rect(mb(40, 0, 10, 10)))
    scene.insert(glyph(mb(60, 0, 8, 12)))
    scene.insert(rect(mb(80, 0, 10, 10)))
    scene.finalize()
    return scene
}

/// The emission count is where the next primitive lands, and the split at it is exact: the two halves are the draw list, each
/// run one kind, and a cut at the start or past the end gives one empty half. Mutation: the cut taken at the run's end.
@Test func theEmissionCountIsTheNextSequenceAndASplitIsTheWholeDrawList() {
    var scene = Scene()
    #expect(scene.emissionCount == 0)
    scene.insert(rect(mb(0, 0, 1, 1))); scene.insert(glyph(mb(0, 0, 1, 1)))
    #expect(scene.emissionCount == 2)
    scene = sample()
    #expect(scene.emissionCount == 6)
    for cut in 0...6 {
        let (base, overlay) = scene.drawListSplit(atSequence: cut)
        let counts = base.map(\.count).reduce(0, +) + overlay.map(\.count).reduce(0, +)
        #expect(counts == 6, "cut \(cut): \(base) | \(overlay)")
        #expect(base.map(\.count).reduce(0, +) == cut, "cut \(cut) puts exactly the first \(cut) primitives in the base")
    }
    #expect(scene.drawListSplit(atSequence: 0).base.isEmpty)
    #expect(scene.drawListSplit(atSequence: 6).overlay.isEmpty)
}

/// A run that straddles the cut is cut in two, each part the same kind with contiguous indexes: r2 r3 is one run of two rects,
/// and a cut at 3 puts r2 in the base and r3 in the overlay. Mutation: the straddling run kept whole in the base (or the
/// overlay).
@Test func aRunThatStraddlesTheCutIsCutInTwo() throws {
    let scene = sample()
    try #require(scene.drawList.count == 5 && scene.drawList[2] == DrawRun(kind: .rect, start: 1, count: 2))
    let (base, overlay) = scene.drawListSplit(atSequence: 3)
    #expect(base == [DrawRun(kind: .rect, start: 0, count: 1), DrawRun(kind: .glyph, start: 0, count: 1),
                     DrawRun(kind: .rect, start: 1, count: 1)], "\(base)")
    #expect(overlay == [DrawRun(kind: .rect, start: 2, count: 1), DrawRun(kind: .glyph, start: 1, count: 1),
                        DrawRun(kind: .rect, start: 3, count: 1)], "\(overlay)")
}

/// Layers sort ahead of sequence: a cut in layer 0 at sequence 1 holds every primitive of layer 1 in the overlay, including
/// ones emitted **before** it; a cut within layer 1 keeps layer 0 and the earlier layer-1 primitives in the base. Mutation:
/// the layer ignored (sequence alone).
@Test func aCutIsALayerAndASequenceNotASequenceAlone() {
    var scene = Scene()
    scene.insert(rect(mb(0, 0, 10, 10)), layer: 1)    // seq 0, layer 1: a popover painted early
    scene.insert(rect(mb(20, 0, 10, 10)))             // seq 1, layer 0
    scene.insert(rect(mb(40, 0, 10, 10)))             // seq 2, layer 0
    scene.insert(rect(mb(60, 0, 10, 10)), layer: 1)   // seq 3, layer 1
    scene.finalize()
    // Draw order: s1 s2 (layer 0), s0 s3 (layer 1).
    let zero = scene.drawListSplit(atSequence: 2, layer: 0)
    #expect(zero.base == [DrawRun(kind: .rect, start: 0, count: 1)], "only seq 1 draws before (0, 2): \(zero.base)")
    #expect(zero.overlay == [DrawRun(kind: .rect, start: 1, count: 3)], "\(zero.overlay)")
    let one = scene.drawListSplit(atSequence: 3, layer: 1)
    #expect(one.base == [DrawRun(kind: .rect, start: 0, count: 3)], "layer 0 and seq 0 of layer 1 draw before (1, 3): \(one.base)")
    #expect(one.overlay == [DrawRun(kind: .rect, start: 3, count: 1)])
}

/// `paints(over:)` tests only the suffix: a rect before the cut that overlaps the target does not count, one at or after it
/// does. Edges that only touch are not overlap (half-open) on every side. Mutations: the walk starting at the front (the
/// early rect counts), a closed comparison (touching counts).
@Test func paintsOverTestsTheSuffixAndTouchingEdgesDoNotOverlap() {
    var scene = Scene()
    scene.insert(rect(mb(0, 0, 100, 100)))      // seq 0: covers the target but draws before the cut
    scene.insert(rect(mb(100, 0, 10, 100)))     // seq 1: touches the target's right edge
    scene.insert(rect(mb(0, 100, 100, 10)))     // seq 2: touches the bottom edge
    scene.insert(rect(mb(-10, 0, 10, 100)))     // seq 3: touches the left edge
    scene.insert(rect(mb(0, -10, 100, 10)))     // seq 4: touches the top edge
    scene.finalize()
    let target = [mb(0, 0, 100, 100)]
    #expect(!scene.paints(over: target, fromSequence: 1), "only edges touch after the cut")
    #expect(scene.paints(over: target, fromSequence: 0), "the first rect covers it from the start")
    var overlapping = Scene()
    overlapping.insert(rect(mb(0, 0, 100, 100)))
    overlapping.insert(rect(mb(99, 99, 10, 10)))   // one point inside the corner
    overlapping.finalize()
    #expect(overlapping.paints(over: target, fromSequence: 1))
    #expect(!overlapping.paints(over: [mb(110, 110, 5, 5)], fromSequence: 1), "past the corner")
    #expect(overlapping.paints(over: [mb(500, 500, 5, 5), mb(100, 100, 5, 5)], fromSequence: 1), "any of several rects")
    #expect(!Scene().paints(over: target, fromSequence: 0), "an empty scene paints nothing")
}

/// A primitive's box is its bounds under its transform, cut by its content mask: a rect whose bounds overlap the target but
/// whose mask does not is not overlap, a rect translated by a transform record is where it lands, and a transform's outer
/// mask cuts it. Mutations: the mask ignored, the transform ignored, the outer mask ignored.
@Test func paintsOverReadsTheTransformAndTheMask() {
    let target = [mb(100, 100, 50, 50)]
    var masked = Scene()
    masked.insert(rect(mb(90, 90, 100, 100), mask: mb(0, 0, 100, 100)))   // mask ends at 100: touching only
    masked.finalize()
    #expect(!masked.paints(over: target, fromSequence: 0), "cut by its content mask")
    var moved = Scene()
    moved.insert(rect(mb(0, 0, 20, 20)), transform: transform(tx: 110, ty: 110))   // lands at (110, 110)
    moved.finalize()
    #expect(moved.paints(over: target, fromSequence: 0), "where the transform puts it")
    var stays = Scene()
    stays.insert(rect(mb(0, 0, 20, 20)))
    stays.finalize()
    #expect(!stays.paints(over: target, fromSequence: 0))
    var outer = Scene()
    outer.insert(rect(mb(0, 0, 20, 20)), transform: transform(tx: 110, ty: 110, outer: mb(0, 0, 115, 115)))
    outer.finalize()
    #expect(outer.paints(over: target, fromSequence: 0), "the outer mask leaves 5 points of it (110 to 115)")
    var cutAway = Scene()
    cutAway.insert(rect(mb(0, 0, 20, 20)), transform: transform(tx: 110, ty: 110, outer: mb(0, 0, 100, 100)))
    cutAway.finalize()
    #expect(!cutAway.paints(over: target, fromSequence: 0), "an outer mask that ends before it leaves nothing")
    var rotated = Scene()   // a quarter turn about the origin sends (0..20, 0..20) to (-20..0, 0..20): away from the target
    rotated.insert(glyph(mb(0, 0, 20, 20)), transform: transform(a: 0, b: 1, c: -1, d: 0))
    rotated.finalize()
    #expect(!rotated.paints(over: target, fromSequence: 0))
}
