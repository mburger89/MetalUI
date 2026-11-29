import MetalUICore
import MetalUIPath
import MetalUIPrimitives

// Paths, shadows and transforms, lane 3 — CPU rasters and their cache
// (rulings `GX-B`, `GX-J`, `GX-K`). Spec
// `docs/superpowers/specs/2026-10-02-paths-shadows-transforms-design.md` §4.1,
// §4.3.
//
// A path or a shadow travels through the paint scopes as a vector
// (`CapturedPrimitive.path`, `.shadow`) and is rasterized only at
// `Frame.insertIntoScene`, in device pixels under its composed transform, so
// it is crisp under any effect and a ghost or drag preview replays it at its
// replay-time transform. The result is one `MUIImage` (filter nearest, integer
// device bounds) over an `ImageTexture` from the window's `RasterCache`.

/// A path as a paint scope carries it (`GX-B`): the outline in path units
/// (points), how it is painted, the map from path units to (local) device
/// pixels, its colour, and the mask it was emitted under, in the same space as
/// a rect's (`contentMask`: screen space with no transform, local under one).
struct PathPaint {
    enum Mode: Hashable {
        case fill(FillRule, antialiased: Bool)
        case stroke(StrokeParameters)
    }

    var geometry: PathGeometry
    var mode: Mode
    var local: Affine2D
    var color: Hsla
    var contentMask: MUIBounds
    var maskCornerRadii: MUICorners

    /// This paint with a stroke's floor resolved at `scale` device pixels per path unit (`PZ-E`); `self` for a fill or a
    /// stroke with no floor.
    func resolvingFloor(atScale scale: Double) -> PathPaint {
        guard case let .stroke(style) = mode, style.minimumDeviceWidth > 0 else { return self }
        var p = self
        p.mode = .stroke(style.resolvingMinimumWidth(atScale: scale))
        return p
    }

    /// The outline's control-point box under `local`.
    var bounds: MUIBounds {
        guard let box = geometry.controlPointBounds else {
            return MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 0, height: 0))
        }
        var b = local.boundingBox(of: MUIBounds(origin: MUIPoint(x: Float(box.minX), y: Float(box.minY)),
                                                size: MUISize(width: Float(box.maxX - box.minX),
                                                              height: Float(box.maxY - box.minY))))
        if case let .stroke(style) = mode {
            let pad = Float(max(style.width * local.linearScale, Double(style.minimumDeviceWidth))) * Float(max(style.miterLimit, 2))
            b = MUIBounds(origin: MUIPoint(x: b.origin.x - pad, y: b.origin.y - pad),
                          size: MUISize(width: b.size.width + 2 * pad, height: b.size.height + 2 * pad))
        }
        return b
    }
}

/// One leaf's shadow as a paint scope carries it (`GX-J`): the leaf's
/// primitives as they reached the shadow scope (its *creation space*), the
/// shadow's colour, its radius and offset in creation-space device pixels, the
/// map from creation space to the current space (flattened outer effects), the
/// clip at the shadow scope's entry (which cuts the shadow image; clips pushed
/// inside shape the silhouette instead), and that clip's depth.
struct ShadowPaint {
    var leaf: [CapturedPrimitive]
    var color: Hsla
    var radius: Double
    var dx: Double
    var dy: Double
    var local: Affine2D
    var contentMask: MUIBounds
    var maskCornerRadii: MUICorners
    var entryDepth: Int

    /// The leaf's screen box, offset and grown by the blur, under `local`.
    var bounds: MUIBounds {
        guard let first = leaf.first else {
            return MUIBounds(origin: MUIPoint(x: 0, y: 0), size: MUISize(width: 0, height: 0))
        }
        let union = leaf.dropFirst().reduce(first.screenBounds) { $0.union($1.screenBounds) }
        let pad = Float(3 * radius)
        let grown = MUIBounds(origin: MUIPoint(x: union.origin.x + Float(dx) - pad, y: union.origin.y + Float(dy) - pad),
                              size: MUISize(width: union.size.width + 2 * pad, height: union.size.height + 2 * pad))
        return local.boundingBox(of: grown)
    }
}

/// A value key for a raster (`GX-K`): every number that decides a coverage
/// byte, as bit patterns, plus the outlines and the source textures by
/// identity (held by the entry, so an identifier cannot be reused while the
/// key lives).
struct RasterKey: Hashable {
    /// Read through the `add…` methods only: every mutation folds into `storedHash` (`HP-E`).
    private(set) var words: [UInt64] = []
    private(set) var paths: [PathGeometry] = []
    private(set) var objects: [ObjectIdentifier] = []

    /// The hash `hash(into:)` feeds, built incrementally by every `add…` so a lookup hashes one `Int`
    /// instead of every word (`HP-E`). **A new field added to the key must be folded in here**: a field
    /// left out only slows a probe (`==` still compares fields), but it is the hazard the `FontKey`
    /// pattern exists to keep visible. The mix is a chain of bijections, so keys differing in one
    /// component store different hashes (test `aRasterKeyHashesFromItsStoredHash`).
    private(set) var storedHash: Int = 0x2545_F491

    init() {}

    /// Test-only: a key with `words` and a forced stored hash, to prove `==` is not hash-only.
    init(forcedHash: Int, words: [UInt64]) { self.words = words; storedHash = forcedHash }

    private mutating func fold(_ x: UInt64) {
        var h = UInt64(bitPattern: Int64(storedHash)) ^ x
        h = h &* 0x9E37_79B9_7F4A_7C15
        h ^= h >> 29
        storedHash = Int(bitPattern: UInt(h))
    }

    static func == (lhs: RasterKey, rhs: RasterKey) -> Bool {
        lhs.storedHash == rhs.storedHash && lhs.words == rhs.words && lhs.paths == rhs.paths
            && lhs.objects == rhs.objects
    }

    func hash(into hasher: inout Hasher) { hasher.combine(storedHash) }

    mutating func addPath(_ geometry: PathGeometry) {
        paths.append(geometry); fold(0xA11CE); fold(UInt64(bitPattern: Int64(geometry.hashValue)))
    }
    mutating func addObject(_ id: ObjectIdentifier) {
        objects.append(id); fold(0xB0B); fold(UInt64(bitPattern: Int64(id.hashValue)))
    }
    mutating func addWords(_ more: [UInt64]) {
        for w in more { addWord(w) }
    }
    private mutating func addWord(_ w: UInt64) { words.append(w); fold(w) }

    mutating func add(_ value: Float) { addWord(UInt64(value.bitPattern)) }
    mutating func add(_ value: Double) { addWord(value.bitPattern) }
    mutating func add(_ value: Int) { addWord(UInt64(bitPattern: Int64(value))) }
    mutating func add(_ value: UInt32) { addWord(UInt64(value)) }
    mutating func add(_ b: MUIBounds) { add(b.origin.x); add(b.origin.y); add(b.size.width); add(b.size.height) }
    mutating func add(_ c: MUICorners) { add(c.topLeft); add(c.topRight); add(c.bottomRight); add(c.bottomLeft) }
    mutating func add(_ e: MUIEdges) { add(e.top); add(e.right); add(e.bottom); add(e.left) }
    mutating func add(_ c: MUIHsla) { add(c.h); add(c.s); add(c.l); add(c.a) }
    mutating func add(_ c: Hsla) { add(c.h); add(c.s); add(c.l); add(c.a) }
    /// An affine map is its six numbers, as it always was; a projective one appends `g`, `h`, `i` (`PJ-A`).
    mutating func add(_ m: Homography2D) {
        add(m.a); add(m.b); add(m.c); add(m.d); add(m.tx); add(m.ty)
        if !m.isAffine { add(m.g); add(m.h); add(m.i) }
    }
    mutating func add(_ m: Affine2D) { add(m.a); add(m.b); add(m.c); add(m.d); add(m.tx); add(m.ty) }
    mutating func add(_ r: RasterRect) { add(r.x); add(r.y); add(r.width); add(r.height) }
}

/// The window's cache of CPU rasters (`GX-K`): coverage by value key, and the
/// tinted texture by (coverage key, colour), so a colour animation re-tints
/// without re-rasterizing and an unchanged path keeps one `ImageTexture`
/// identity (the renderers' texture caches upload it once, `TE-AF`). Entries a
/// frame did not touch are dropped at its end (the `AnimationStore`
/// precedent), so an animated path's old rasters do not accumulate. Owned by
/// the window's `AnimationStore`; a headless frame gets a fresh one.
final class RasterCache {
    private struct Coverage {
        let mask: AlphaMask
        let retained: [AnyObject]
        /// The frame epoch that last touched it (`HP-E`): one probe both finds and marks.
        var epoch: Int
    }

    private struct TintKey: Hashable {
        let key: RasterKey
        let h: UInt32, s: UInt32, l: UInt32, a: UInt32
    }

    private struct Tinted {
        let texture: ImageTexture
        var epoch: Int
    }

    private struct Image {
        let entry: (rect: RasterRect, texture: ImageTexture)?
        let retained: [AnyObject]
    }

    /// The rasterizer's working buffers (`OS-H`): borrowed `inout` for exactly one `rasterize`/`blur` call, never
    /// across a `make` closure or a nested leaf (`OS-L`); zero-filled on every take, capped at
    /// `RasterScratch.capacityLimit`. One per window with its cache, on the main actor.
    var scratch = RasterScratch()

    private var coverage: [RasterKey: Coverage] = [:]
    private var tinted: [TintKey: Tinted] = [:]
    private var images: [RasterKey: Image] = [:]
    private var tables: [[UInt64]: [UInt32]] = [:]
    /// Frame epoch and how many coverage / tint entries it has touched (`HP-E`): `endFrame` filters only
    /// when some entry went untouched, as the touched sets' count check did.
    private var epoch = 0
    private var touchedCoverageCount = 0
    private var touchedTintCount = 0
    private var touchedImages: Set<RasterKey> = []
    private var touchedTables: Set<[UInt64]> = []
    /// Dictionary/set probes by key made so far - a cumulative work counter (`HP-E`): a coverage or
    /// tint hit costs one probe, a miss two.
    private(set) var keyProbes = 0
    private var rasterizedThisFrame = 0
    private var blurredThisFrame = 0
    private var texturesMadeThisFrame = 0
    private var tintedThisFrame = 0

    /// Device pixels the last completed frame rasterized (coverage misses) — a
    /// work counter, never time.
    private(set) var lastRasterizedPixels = 0
    /// Device pixels the last completed frame blurred (shadow misses).
    private(set) var lastBlurredPixels = 0
    /// `ImageTexture`s the last completed frame created (`PF-G`): tint misses
    /// plus colour-image misses that made one — the headless stand-in for
    /// "textures uploaded", since the renderers upload once per new identity
    /// (`TE-AF`). A work counter, never time.
    private(set) var lastTexturesMade = 0
    /// Pixels the last frame's tints ran the multiply over (`PN-D`): a work
    /// counter beside `lastTexturesMade`, never time.
    private(set) var lastTintedPixels = 0

    /// A test probe (`PF-C`, test L1.5): every raster `Frame` asks for, as the
    /// scope carried it, before any key is made. `nil` (the default) costs
    /// one test per raster.
    var onRaster: ((CapturedPrimitive.Kind, PrimitiveTransform?) -> Void)?

    /// Tinted textures held now.
    var textureCount: Int { tinted.count + images.count }

    /// Coverage entries held now, and their bytes (`PZ-C`: a read-back for the memory-bound pins, never read by a frame).
    var heldCoverageCount: Int { coverage.count }
    var heldCoverageBytes: Int { coverage.values.reduce(0) { $0 + $1.mask.alpha.count } }
    /// The bytes of the tinted textures held now (`PZ-C`).
    var heldTextureBytes: Int { tinted.values.reduce(0) { $0 + $1.texture.pixels.count } }

    /// Paths drawn on the zoom ladder this frame, and paths that consulted it (`PZ-D`): reset by `beginFrame`, read through
    /// `Frame.pathsLaddered` and `Frame.pathLadderLookups`.
    private(set) var pathsLaddered = 0
    private(set) var pathLadderLookups = 0
    func noteLadderLookup() { pathLadderLookups += 1 }
    func noteLaddered() { pathsLaddered += 1 }

    func beginFrame() {
        pathsLaddered = 0
        pathLadderLookups = 0
        rasterizedThisFrame = 0
        blurredThisFrame = 0
        texturesMadeThisFrame = 0
        tintedThisFrame = 0
    }

    func endFrame() {
        let current = epoch
        if touchedCoverageCount != coverage.count { coverage = coverage.filter { $0.value.epoch == current } }
        if touchedTintCount != tinted.count { tinted = tinted.filter { $0.value.epoch == current } }
        if touchedImages.count != images.count { images = images.filter { touchedImages.contains($0.key) } }
        if touchedTables.count != tables.count { tables = tables.filter { touchedTables.contains($0.key) } }
        epoch += 1
        touchedCoverageCount = 0
        touchedTintCount = 0
        touchedImages.removeAll(keepingCapacity: true)
        touchedTables.removeAll(keepingCapacity: true)
        lastRasterizedPixels = rasterizedThisFrame
        lastBlurredPixels = blurredThisFrame
        lastTexturesMade = texturesMadeThisFrame
        lastTintedPixels = tintedThisFrame
    }

    func noteRasterized(_ pixels: Int) { rasterizedThisFrame += pixels }
    func noteBlurred(_ pixels: Int) { blurredThisFrame += pixels }

    /// The coverage for `key`, made by `make` on a miss.
    func coverage(for key: RasterKey, retaining: [AnyObject] = [], _ make: () -> AlphaMask) -> AlphaMask {
        keyProbes += 1
        if let slot = coverage.index(forKey: key) {
            if coverage.values[slot].epoch != epoch {
                coverage.values[slot].epoch = epoch
                touchedCoverageCount += 1
            }
            return coverage.values[slot].mask
        }
        let mask = make()
        keyProbes += 1
        // `make` may itself have inserted this key (a nested request); count it once.
        if let old = coverage.updateValue(Coverage(mask: mask, retained: retaining, epoch: epoch), forKey: key),
           old.epoch == epoch {
            // already counted as touched this frame
        } else {
            touchedCoverageCount += 1
        }
        return mask
    }

    /// A finished colour image for `key` — a gradient raster or strip
    /// (`LK-J`), a blurred leaf (`LK-K`) — made by `make` on a miss (`nil`:
    /// nothing visible, remembered too). One `ImageTexture` identity while the
    /// key is drawn every frame.
    func image(for key: RasterKey, retaining: [AnyObject] = [],
               make: () -> (rect: RasterRect, texture: ImageTexture)?) -> (rect: RasterRect, texture: ImageTexture)? {
        touchedImages.insert(key)
        if let hit = images[key] { return hit.entry }
        let entry = make()
        if entry != nil { texturesMadeThisFrame += 1 }
        images[key] = Image(entry: entry, retained: retaining)
        return entry
    }

    /// The 1024-entry table of `stops` (`LK-J` item 3), built once while drawn.
    func gradientTable(_ stops: GradientStops) -> [UInt32] {
        let key = stops.keyWords
        touchedTables.insert(key)
        if let hit = tables[key] { return hit }
        let table = GradientTable.make(stops)
        tables[key] = table
        return table
    }

    /// `mask` tinted by `color` (premultiplied, gamma space), for `key`.
    func texture(for key: RasterKey, color: Hsla, mask: AlphaMask) -> ImageTexture {
        let tint = TintKey(key: key, h: color.h.bitPattern, s: color.s.bitPattern, l: color.l.bitPattern,
                           a: color.a.bitPattern)
        keyProbes += 1
        if let slot = tinted.index(forKey: tint) {
            if tinted.values[slot].epoch != epoch {
                tinted.values[slot].epoch = epoch
                touchedTintCount += 1
            }
            return tinted.values[slot].texture
        }
        let texture = RasterCache.tint(mask, color: color, counting: &tintedThisFrame)
        texturesMadeThisFrame += 1
        keyProbes += 1
        tinted[tint] = Tinted(texture: texture, epoch: epoch)
        touchedTintCount += 1
        return texture
    }

    /// Premultiplied RGBA8 of `color` times each coverage byte, in integers —
    /// one unchecked pass (`PF-F` item 2), byte for byte 2155f1e's loop
    /// (`RasterMathReferenceTests`).
    static func tint(_ mask: AlphaMask, color: Hsla) -> ImageTexture {
        var counted = 0
        return tint(mask, color: color, counting: &counted)
    }

    /// ``tint(_:color:)`` adding the pixels it multiplied to `tinted`.
    static func tint(_ mask: AlphaMask, color: Hsla, counting tinted: inout Int) -> ImageTexture {
        let rgb = color.toRgba()
        func byte(_ v: Float) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        let r = byte(rgb.r), g = byte(rgb.g), b = byte(rgb.b), a = byte(color.a)
        let count = mask.alpha.count
        var multiplied = 0
        // Zero-filled; a zero coverage byte tints to four zero bytes, so only
        // the 8-byte words holding a nonzero byte run the multiply (`PN-D`).
        var pixels = [UInt8](repeating: 0, count: count * 4)
        pixels.withUnsafeMutableBufferPointer { out in
            mask.alpha.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return }
                let raw = UnsafeRawPointer(base)
                @inline(__always) func put(_ i: Int) {
                    let alpha = (Int(source[i]) * a + 127) / 255
                    out[i &* 4] = UInt8(truncatingIfNeeded: (r * alpha + 127) / 255)
                    out[i &* 4 &+ 1] = UInt8(truncatingIfNeeded: (g * alpha + 127) / 255)
                    out[i &* 4 &+ 2] = UInt8(truncatingIfNeeded: (b * alpha + 127) / 255)
                    out[i &* 4 &+ 3] = UInt8(truncatingIfNeeded: alpha)
                }
                var i = 0
                while i &+ 8 <= count {
                    if raw.loadUnaligned(fromByteOffset: i, as: UInt64.self) != 0 {
                        for j in i..<(i &+ 8) { put(j) }
                        multiplied &+= 8
                    }
                    i &+= 8
                }
                while i < count {
                    if source[i] != 0 { put(i); multiplied &+= 1 }
                    i &+= 1
                }
            }
        }
        tinted += multiplied
        return ImageTexture(width: mask.rect.width, height: mask.rect.height, premultipliedRGBA: pixels)
    }
}

// MARK: - Mask arithmetic

extension Affine2D {
    var pathAffine: PathAffine { PathAffine(a: a, b: b, c: c, d: d, tx: tx, ty: ty) }
}

enum RasterMath {
    /// The device rectangle `bounds` covers, rounded outward.
    static func enclosing(_ b: MUIBounds) -> RasterRect {
        RasterRect.enclosing(minX: Double(b.origin.x), minY: Double(b.origin.y),
                             maxX: Double(b.origin.x + b.size.width), maxY: Double(b.origin.y + b.size.height))
    }

    /// `a` multiplied by `b` per pixel, over the two rectangles' overlap
    /// (outside `b` the product is 0, so the result is trimmed to it). Row by
    /// row over unchecked buffers (`PF-F` item 2), byte for byte 2155f1e's loop.
    static func multiply(_ a: AlphaMask, _ b: AlphaMask) -> AlphaMask {
        let r = a.rect.intersection(b.rect)
        guard !r.isEmpty else { return AlphaMask(rect: RasterRect(x: a.rect.x, y: a.rect.y, width: 0, height: 0), alpha: []) }
        let out = [UInt8](unsafeUninitializedCapacity: r.area) { out, initialized in
            a.alpha.withUnsafeBufferPointer { pa in
                b.alpha.withUnsafeBufferPointer { pb in
                    for y in 0..<r.height {
                        let rowA = (r.y - a.rect.y + y) * a.rect.width + (r.x - a.rect.x)
                        let rowB = (r.y - b.rect.y + y) * b.rect.width + (r.x - b.rect.x)
                        let rowOut = y * r.width
                        for x in 0..<r.width {
                            let p = Int(pa[rowA &+ x]), q = Int(pb[rowB &+ x])
                            out[rowOut &+ x] = UInt8(truncatingIfNeeded: (p * q + 127) / 255)
                        }
                    }
                }
            }
            initialized = r.area
        }
        return AlphaMask(rect: r, alpha: out)
    }

    /// `mask` scaled by `factor` (0…1), one unchecked pass (`PF-F` item 2).
    static func scale(_ mask: AlphaMask, by factor: Float) -> AlphaMask {
        guard factor < 1 else { return mask }
        let f = Int((max(factor, 0) * 255).rounded())
        let count = mask.alpha.count
        let out = [UInt8](unsafeUninitializedCapacity: count) { out, initialized in
            mask.alpha.withUnsafeBufferPointer { source in
                for i in 0..<count { out[i] = UInt8(truncatingIfNeeded: (Int(source[i]) * f + 127) / 255) }
            }
            initialized = count
        }
        return AlphaMask(rect: mask.rect, alpha: out)
    }

    /// `mask` restricted to `rect`, copied row by row (`PF-F` item 2).
    static func crop(_ mask: AlphaMask, to rect: RasterRect) -> AlphaMask {
        let r = mask.rect.intersection(rect)
        guard !r.isEmpty else { return AlphaMask(rect: RasterRect(x: rect.x, y: rect.y, width: 0, height: 0), alpha: []) }
        if r == mask.rect { return mask }
        let out = [UInt8](unsafeUninitializedCapacity: r.area) { out, initialized in
            mask.alpha.withUnsafeBufferPointer { source in
                for y in 0..<r.height {
                    let row = (r.y - mask.rect.y + y) * mask.rect.width + (r.x - mask.rect.x)
                    for x in 0..<r.width { out[y &* r.width &+ x] = source[row &+ x] }
                }
            }
            initialized = r.area
        }
        return AlphaMask(rect: r, alpha: out)
    }

    /// A rounded rectangle (or an ellipse) outline in local device pixels.
    static func roundedRect(_ b: MUIBounds, _ radii: MUICorners, ellipse: Bool = false) -> PathGeometry {
        let corners = Corners(topLeft: Pixels(radii.topLeft), topRight: Pixels(radii.topRight),
                              bottomRight: Pixels(radii.bottomRight), bottomLeft: Pixels(radii.bottomLeft))
        let rect = Bounds(origin: Point(x: Pixels(b.origin.x), y: Pixels(b.origin.y)),
                          size: Size(width: Pixels(b.size.width), height: Pixels(b.size.height)))
        let geometry: ShapeGeometry = ellipse ? .ellipse(rect)
            : .roundedRectangle(rect, cornerRadii: corners, style: .circular)
        return Path(geometry).storage
    }

    /// A rect primitive's outline in local device pixels by its shape kind
    /// (`MUIRect.shape & 0xFF`): the ellipse, a continuous rounded rectangle
    /// (`CC-`) or the circular one.
    static func outline(_ b: MUIBounds, _ radii: MUICorners, kind: UInt32) -> PathGeometry {
        if kind == PrimitiveShape.continuousRoundedRectangle.rawValue { return continuousOutline(b, radii) }
        return roundedRect(b, radii, ellipse: kind == PrimitiveShape.ellipse.rawValue)
    }

    /// A continuous rounded rectangle's outline (`CC-`) in `b` shrunk by `shrink` on every side, each radius
    /// less `shrink` and not below 0 — SwiftUI's `inset(by:)`. The shader's border band is this outline
    /// stroked `2 × shrink` wide (probe CC5).
    static func continuousOutline(_ b: MUIBounds, _ radii: MUICorners, shrink: Float = 0) -> PathGeometry {
        let x = Double(b.origin.x + shrink), y = Double(b.origin.y + shrink)
        let w = Double(max(0, b.size.width - 2 * shrink)), h = Double(max(0, b.size.height - 2 * shrink))
        let tl = Double(max(0, radii.topLeft - shrink)), tr = Double(max(0, radii.topRight - shrink))
        let br = Double(max(0, radii.bottomRight - shrink)), bl = Double(max(0, radii.bottomLeft - shrink))
        var g = PathGeometry()
        if tl == 0, tr == 0, br == 0, bl == 0 { g.addRect(x: x, y: y, width: w, height: h) } else {
            g.addContinuousRoundedRect(x: x, y: y, width: w, height: h, topLeft: tl, topRight: tr, bottomRight: br,
                                       bottomLeft: bl)
        }
        return g
    }

    /// The coverage of a rounded-rect mask under `map`, inside `clip`.
    static func maskCoverage(_ b: MUIBounds, _ radii: MUICorners, map: Affine2D, clip: RasterRect,
                             cache: RasterCache) -> AlphaMask {
        var rasterizer = CoverageRasterizer()
        let mask = PathRaster.fill(roundedRect(b, radii), rule: .nonZero, transform: map.pathAffine, clip: clip,
                                   rasterizer: &rasterizer, scratch: &cache.scratch)
        cache.noteRasterized(rasterizer.lastRasterizedPixels)
        return mask
    }
}

/// Where a raster lands (`GX-B`, `GX-J`): the device rectangle to rasterize
/// in, the mask the image is drawn with (the GPU cuts it exactly, rounded
/// corners included), and a local mask to multiply into the coverage when the
/// primitive is transformed (its clip pushed inside the effect).
struct RasterPlacement {
    var clip: RasterRect
    var imageMask: MUIBounds
    var imageRadii: MUICorners
    var localMask: (bounds: MUIBounds, radii: MUICorners, map: Affine2D)?

    init(contentMask: MUIBounds, radii: MUICorners, transform: PrimitiveTransform?, target: RasterRect) {
        if let t = transform, !t.homography.isAffine {
            // A projective record draws the image in its creation space; the shader cuts the local content mask and the
            // outer mask at draw time, so the raster depends on neither the effect nor its animation (`PJ-G`).
            imageMask = contentMask
            imageRadii = radii
            clip = RasterMath.enclosing(contentMask).intersection(target)
        } else if let t = transform {
            imageMask = t.outerMask
            imageRadii = t.outerMaskRadii
            clip = RasterMath.enclosing(t.outerMask).intersection(target)
            // A projective record rasterises in its creation space and the shader cuts the content mask at
            // draw time, so only an affine map has a local mask to raster under (`PJ-A`).
            if contentMask.size.width < PrimitiveTransform.unboundedThreshold, let affine = t.affine {
                localMask = (contentMask, radii, affine)
                clip = clip.intersection(RasterMath.enclosing(affine.boundingBox(of: contentMask)))
            }
        } else {
            imageMask = contentMask
            imageRadii = radii
            clip = RasterMath.enclosing(contentMask).intersection(target)
        }
    }

    func keyed(_ key: inout RasterKey) {
        key.add(clip)
        if let localMask {
            key.add(localMask.bounds); key.add(localMask.radii); key.add(localMask.map)
        } else {
            key.add(-1)
        }
    }

    /// `mask` cut by the local mask, when there is one.
    func applyingLocalMask(_ mask: AlphaMask, cache: RasterCache) -> AlphaMask {
        guard let localMask, !mask.rect.isEmpty else { return mask }
        let coverage = RasterMath.maskCoverage(localMask.bounds, localMask.radii, map: localMask.map,
                                               clip: mask.rect, cache: cache)
        return RasterMath.multiply(mask, coverage)
    }

    /// The image quad over `mask`'s rectangle.
    func quad(over mask: AlphaMask) -> MUIImage { quad(over: mask.rect) }

    /// The image quad of a raster on the zoom ladder (`PZ-B`): `rect`, in rung pixels, drawn `r` times its size from the
    /// device point `(dx, dy)` that rung space's origin maps to, filtered linearly. Cut by the live clip like any quad.
    func ladderQuad(over rect: RasterRect, origin dx: Double, _ dy: Double, scale r: Double) -> MUIImage {
        let x = Float(dx + r * Double(rect.x)), y = Float(dy + r * Double(rect.y))
        let w = Float(r * Double(rect.width)), h = Float(r * Double(rect.height))
        return MUIImage(bounds: MUIBounds(origin: MUIPoint(x: x, y: y), size: MUISize(width: w, height: h)),
                        contentMask: imageMask, maskCornerRadii: imageRadii, opacity: 1, texture: 0,
                        filter: ImageFilter.linear.rawValue, order: 0)
    }

    /// The image quad over `rect` (`LK-J`, `LK-K`: a colour raster's).
    func quad(over rect: RasterRect) -> MUIImage {
        MUIImage(bounds: MUIBounds(origin: MUIPoint(x: Float(rect.x), y: Float(rect.y)),
                                   size: MUISize(width: Float(rect.width), height: Float(rect.height))),
                 contentMask: imageMask, maskCornerRadii: imageRadii, opacity: 1, texture: 0,
                 filter: ImageFilter.nearest.rawValue, order: 0)
    }
}

// MARK: - Paths

extension Frame {
    /// The device rectangle of the whole surface.
    var rasterTarget: RasterRect {
        RasterRect(x: 0, y: 0, width: Int((contentSize.width.value * scaleFactor).rounded(.up)),
                   height: Int((contentSize.height.value * scaleFactor).rounded(.up)))
    }

    /// A path's image (`GX-B`): rasterized in device pixels under its composed
    /// transform (`transform ∘ local`), inside the visible rectangle only, the
    /// colour multiplied in; `nil` when nothing is visible. Made and keyed in
    /// canonical coordinates (`PF-A`): the outline translated by its anchor
    /// floored to the device grid, placed at the integer device anchor, the
    /// clip keyed only when it cuts (`PF-B`).
    func pathImage(_ source: PathPaint, transform: PrimitiveTransform?) -> (MUIImage, ImageTexture)? {
        var paint = source
        animationStore.rasters.onRaster?(.path(paint), transform)
        let placement = RasterPlacement(contentMask: paint.contentMask, radii: paint.maskCornerRadii,
                                        transform: transform, target: rasterTarget)
        guard !placement.clip.isEmpty, paint.color.a > 0 else { return nil }
        // `PZ-A`: a path under a flattening scale off the ladder's rungs takes the rung's raster, drawn resampled. With no
        // effect the test is a few comparisons and reads nothing else.
        if transform == nil, let f = PathZoom.scale(of: paint.local, scaleFactor: Double(scaleFactor)) {
            animationStore.rasters.noteLadderLookup()
            if let ladder = PathZoom.ladder(f: f) {
                // `PZ-E`: the floor is resolved at the rung's scale, so a floored stroke hits throughout its rung.
                let atRung = paint.resolvingFloor(atScale: Double(scaleFactor) * ladder.k)
                switch ladderPathImage(atRung, ladder, placement: placement) {
                case .unusable: break
                case .nothing: animationStore.rasters.noteLaddered(); return nil
                case let .drawn(quad, texture): animationStore.rasters.noteLaddered(); return (quad, texture)
                }
            }
        }
        let outer = transform?.affine ?? .identity
        let full = outer.concatenating(paint.local)
        paint = paint.resolvingFloor(atScale: full.linearScale)
        let (rx, ry) = RasterAnchor.outlineAnchor(paint.geometry, map: full) ?? (0, 0)
        let extent = RasterAnchor.pathExtent(paint, outer: outer)
        var anchor = RasterAnchor(rx: rx, ry: ry, full: full, extent: extent, placement: placement)
        // `PN-A`: a wire cut by its clip is rasterized over its whole extent and
        // keyed uncut, the image's content mask doing the cut at draw time.
        var rasterClip = placement.clip
        if let overscan = anchor.overscanned(extent: extent, clip: placement.clip, target: rasterTarget) {
            anchor = overscan
            rasterClip = extent
        }
        let geometry = anchor.isCanonical ? paint.geometry.translated(dx: -rx, dy: -ry) : paint.geometry
        let clip = anchor.canonical(rasterClip)
        var key = RasterKey()
        key.addPath(geometry)
        Self.addMode(paint.mode, to: &key)
        anchor.keyed(&key, clip: clip, placement: placement)
        let mask = rasterMask(paint, geometry: geometry, anchor: anchor, clip: clip, placement: placement, key: key)
        guard !mask.rect.isEmpty else { return nil }
        let placed = anchor.placed(mask.rect)
        // An overscanned raster wholly outside the clip draws nothing: the cut
        // raster was empty there, so no image (the scene's count is unchanged).
        if rasterClip != placement.clip, placed.isDisjoint(with: placement.clip) { return nil }
        return (placement.quad(over: placed), animationStore.rasters.texture(for: key, color: paint.color, mask: mask))
    }

    /// The mode's words of a path's key (the mode, the rule or the stroke's numbers).
    private static func addMode(_ mode: PathPaint.Mode, to key: inout RasterKey) {
        switch mode {
        case let .fill(rule, antialiased):
            key.add(0); key.add(rule == .evenOdd ? 1 : 0); key.add(antialiased ? 1 : 0)
        case let .stroke(style):
            key.add(1); key.add(style.width); key.add(style.miterLimit); key.add(style.dashPhase)
            key.add(style.cap == .butt ? 0 : style.cap == .round ? 1 : 2)
            key.add(style.join == .miter ? 0 : style.join == .round ? 1 : 2)
            for d in style.dash { key.add(d) }
        }
    }

    /// A path's coverage under `anchor`'s map, rasterized on a miss of `key`.
    private func rasterMask(_ paint: PathPaint, geometry: PathGeometry, anchor: RasterAnchor, clip: RasterRect,
                            placement: RasterPlacement, key: RasterKey) -> AlphaMask {
        let cache = animationStore.rasters
        let map = anchor.map.pathAffine
        return cache.coverage(for: key) {
            var rasterizer = CoverageRasterizer()
            let coverage: AlphaMask
            switch paint.mode {
            case let .fill(rule, antialiased):
                coverage = PathRaster.fill(geometry, rule: rule, transform: map, clip: clip,
                                           antialiased: antialiased, rasterizer: &rasterizer, scratch: &cache.scratch)
            case let .stroke(style):
                coverage = PathRaster.stroke(geometry, style: style, transform: map, clip: clip,
                                             rasterizer: &rasterizer, scratch: &cache.scratch)
            }
            cache.noteRasterized(rasterizer.lastRasterizedPixels)
            return placement.applyingLocalMask(coverage, cache: cache)
        }
    }

    /// What the ladder arm made of a path.
    private enum LadderResult {
        /// The numbers are not usable (a non-finite or huge anchor): the exact arm draws the path.
        case unusable
        /// Nothing is visible.
        case nothing
        case drawn(MUIImage, ImageTexture)
    }

    /// A path on the zoom ladder (`PZ-B`): rasterized under the rung's scale with no fraction, its outline translated by
    /// `R` (its minimum corner floored to whole path units), and drawn `ladder.r` times its size from the device point `R`
    /// maps to, filtered linearly. The rung-space clip, extent and overscan follow the exact arm's rules.
    private func ladderPathImage(_ paint: PathPaint, _ ladder: PathZoom.Ladder, placement: RasterPlacement) -> LadderResult {
        let (rx, ry) = RasterAnchor.outlineAnchor(paint.geometry, map: .identity) ?? (0, 0)
        let d = paint.local.apply(rx, ry)
        let limit = 1_000_000_000.0
        guard placement.localMask == nil, d.x.isFinite, d.y.isFinite, abs(d.x) < limit, abs(d.y) < limit else {
            return .unusable
        }
        let r = ladder.r
        /// A device rectangle in rung pixels, grown by `pad`.
        func rungRect(_ minX: Double, _ minY: Double, _ maxX: Double, _ maxY: Double, pad: Int) -> RasterRect {
            ExtentBox(minX: (minX - d.x) / r, minY: (minY - d.y) / r, maxX: (maxX - d.x) / r, maxY: (maxY - d.y) / r)
                .rect(grownBy: pad)
        }
        let b = paint.bounds
        let extent = rungRect(Double(b.origin.x), Double(b.origin.y), Double(b.origin.x) + Double(b.size.width),
                              Double(b.origin.y) + Double(b.size.height), pad: 1)
        // One more pixel of clip, so the linear filter finds its neighbours at the clip's edge.
        let clip0 = placement.clip
        let rungClip = rungRect(Double(clip0.x), Double(clip0.y), Double(clip0.maxX), Double(clip0.maxY), pad: 1)
        let target = rasterTarget
        let rungTarget = rungRect(Double(target.x), Double(target.y), Double(target.maxX), Double(target.maxY), pad: 0)
        let scale = Double(scaleFactor) * ladder.k
        var anchor = RasterAnchor(ladder: Affine2D(a: scale, d: scale), rx: rx, ry: ry,
                                  cut: !RasterAnchor.contains(rungClip, extent))
        var rasterClip = rungClip
        if let overscan = anchor.overscanned(extent: extent, clip: rungClip, target: rungTarget) {
            anchor = overscan
            rasterClip = extent
        }
        let geometry = paint.geometry.translated(dx: -rx, dy: -ry)
        var key = RasterKey()
        key.addPath(geometry)
        Self.addMode(paint.mode, to: &key)
        key.add(ladder.n)
        anchor.keyed(&key, clip: rasterClip, placement: placement)
        let mask = rasterMask(paint, geometry: geometry, anchor: anchor, clip: rasterClip, placement: placement, key: key)
        guard !mask.rect.isEmpty else { return .nothing }
        let quad = placement.ladderQuad(over: mask.rect, origin: d.x, d.y, scale: r)
        if rasterClip != rungClip {
            let q = quad.bounds
            let x0 = Double(q.origin.x), y0 = Double(q.origin.y)
            let x1 = x0 + Double(q.size.width), y1 = y0 + Double(q.size.height)
            let device = RasterRect.enclosing(minX: x0, minY: y0, maxX: x1, maxY: y1)
            if device.isDisjoint(with: placement.clip) { return .nothing }
        }
        return .drawn(quad, animationStore.rasters.texture(for: key, color: paint.color, mask: mask))
    }
}
