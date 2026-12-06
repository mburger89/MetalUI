import Testing
import MetalUIShaderTypes
@testable import MetalUIRender

// `Scene.finalize` merges its six per-kind runs by hand when each is in draw order and the scene holds under 1,024 entries, and
// sorts otherwise (`CM-K`, record 478). Both must give the order of one sort by (layer, order, insertion sequence). Seeded and
// random so cross-kind interleavings are many. The scene exposes no way to tell which path ran, so each arm asserts only the
// resulting order; which arm takes which path is by construction of its input (and by the mutation list in record 478).

private struct SplitMix64 {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
}

private let kinds: [PrimitiveKind] = [.rect, .glyph, .image, .surface, .backdrop, .group]
private let wide = MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 100_000, height: 100_000))
private let square = MUICorners(topLeft: 0, topRight: 0, bottomRight: 0, bottomLeft: 0)
private let texture = ImageTexture(width: 1, height: 1, premultipliedRGBA: [255, 255, 255, 255])
private let target = SurfaceTarget(id: SurfaceID(rawValue: 1), width: 8, height: 8)

private func box(_ x: Float) -> MUIBounds {
    MUIBounds(origin: MUIPoint(x: x * 1000, y: 0), size: MUISize(width: 1, height: 1))
}

private func quad(_ x: Float, _ order: UInt32) -> MUIImage {
    MUIImage(bounds: box(x), contentMask: wide, maskCornerRadii: square, opacity: 1, texture: 0, filter: 0, order: order)
}

private struct Entry { var layer: Int; var order: UInt32; var sequence: Int; var kind: PrimitiveKind }

/// `count` entries in random kind order, layers in 0..<3 and orders in 0..<4. Each kind's keys are dealt in non-decreasing
/// (layer, order), except those of `backwards`, which are dealt non-increasing (so that run is out of order).
private func build(count: Int, seed: UInt64, backwards: PrimitiveKind? = nil) -> (Scene, [Entry]) {
    var rng = SplitMix64(state: seed)
    let sequence = (0..<count).map { _ in kinds[rng.below(kinds.count)] }
    var keys: [PrimitiveKind: [(Int, UInt32)]] = [:]
    for kind in kinds {
        let n = sequence.filter { $0 == kind }.count
        var dealt = (0..<n).map { _ in (rng.below(3), UInt32(rng.below(4))) }
        dealt.sort { ($0.0, $0.1) < ($1.0, $1.1) }
        if kind == backwards { dealt.reverse() }
        keys[kind] = dealt
    }
    var taken: [PrimitiveKind: Int] = [:]
    var scene = Scene()
    var entries: [Entry] = []
    let child = { () -> Scene in var s = Scene(); s.finalize(); return s }()
    for (at, kind) in sequence.enumerated() {
        let slot = taken[kind, default: 0]
        taken[kind] = slot + 1
        let (layer, order) = keys[kind, default: []][slot]
        let x = Float(at)
        entries.append(Entry(layer: layer, order: order, sequence: at, kind: kind))
        switch kind {
        case .rect:
            scene.insert(MUIRect(bounds: box(x), contentMask: wide, maskCornerRadii: square,
                                 background: MUIHsla(h: 0, s: 0, l: 0.5, a: 1), borderColor: MUIHsla(h: 0, s: 0, l: 0, a: 0),
                                 cornerRadii: square, borderWidths: MUIEdges(top: 0, right: 0, bottom: 0, left: 0),
                                 order: order, shape: 0), layer: layer)
        case .glyph:
            scene.insert(MUIGlyph(bounds: box(x), atlasBounds: box(0), contentMask: wide, maskCornerRadii: square,
                                  color: MUIHsla(h: 0, s: 0, l: 1, a: 1), order: order, transform: 0), layer: layer)
        case .image: scene.insert(quad(x, order), texture: texture, layer: layer)
        case .surface: scene.insert(quad(x, order), surface: target, layer: layer)
        case .backdrop:
            scene.insert(MUIBackdrop(bounds: box(x), contentMask: wide, maskCornerRadii: square, cornerRadii: square,
                                     tint: MUIHsla(h: 0, s: 0, l: 1, a: 0.5), order: order, shape: 0, sigma: 0, opacity: 1),
                         layer: layer)
        case .group: scene.insert(quad(x, order), group: child, layer: layer)
        }
    }
    return (scene, entries)
}

private func check(count: Int, seed: UInt64, backwards: PrimitiveKind? = nil) {
    var (scene, entries) = build(count: count, seed: seed, backwards: backwards)
    scene.finalize()
    // The reference: one sort of every entry by (layer, order, insertion sequence); keys are unique.
    entries.sort { ($0.layer, $0.order, $0.sequence) < ($1.layer, $1.order, $1.sequence) }
    func expected(_ kind: PrimitiveKind) -> [Float] { entries.filter { $0.kind == kind }.map { Float($0.sequence) } }
    func got(_ boxes: [MUIBounds]) -> [Float] { boxes.map { $0.origin.x / 1000 } }
    #expect(got(scene.rects.map(\.bounds)) == expected(.rect))
    #expect(got(scene.glyphs.map(\.bounds)) == expected(.glyph))
    #expect(got(scene.images.map(\.bounds)) == expected(.image))
    #expect(got(scene.surfaces.map(\.bounds)) == expected(.surface))
    #expect(got(scene.backdrops.map(\.bounds)) == expected(.backdrop))
    #expect(got(scene.groups.map(\.bounds)) == expected(.group))
    // The draw list: a run per maximal stretch of one kind, a group always alone (`GO-D`).
    var runs: [(kind: PrimitiveKind, start: Int, count: Int)] = []
    var used: [PrimitiveKind: Int] = [:]
    for entry in entries {
        let start = used[entry.kind, default: 0]
        used[entry.kind] = start + 1
        if let last = runs.last, last.kind == entry.kind, entry.kind != .group {
            runs[runs.count - 1] = (last.kind, last.start, last.count + 1)
        } else {
            runs.append((entry.kind, start, 1))
        }
    }
    func code(_ kind: PrimitiveKind) -> Int { kinds.firstIndex(of: kind) ?? -1 }
    #expect(scene.drawList.map { [code($0.kind), $0.start, $0.count] } == runs.map { [code($0.kind), $0.start, $0.count] })
    #expect(runs.count > count / 4, "the kinds interleave a great deal: \(runs.count) runs in \(count)")
}

@Suite struct SceneFinalizeMergeOrderTests {
    @Test(arguments: [UInt64(1), 2, 3]) func aHandMergedSceneOf200EntriesIsTheSortedOrder(seed: UInt64) {
        check(count: 200, seed: seed)
    }

    @Test(arguments: [UInt64(1), 2, 3]) func aHandMergedSceneOf1023EntriesIsTheSortedOrder(seed: UInt64) {
        check(count: 1023, seed: seed)
    }

    @Test(arguments: [UInt64(1), 2, 3]) func aSceneOf1100EntriesFallsBackToTheSortAndIsTheSortedOrder(seed: UInt64) {
        check(count: 1100, seed: seed)
    }

    @Test(arguments: [PrimitiveKind.rect, .glyph, .image, .surface, .backdrop, .group])
    func aSceneWithOneRunOutOfOrderFallsBackToTheSortAndIsTheSortedOrder(kind: PrimitiveKind) {
        check(count: 200, seed: 7, backwards: kind)
    }
}
