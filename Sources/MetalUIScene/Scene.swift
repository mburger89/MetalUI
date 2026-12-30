import MetalUIShaderTypes

/// Which pipeline a primitive belongs to. One case per instanced draw.
///
/// `.surface` (MetalView, ruling `MV-C`) is an app-owned GPU surface's quad:
/// an `MUIImage` record drawn by the image pipeline with the surface's render
/// target bound as its texture. **Public break** (`MV-C` item 3): an
/// exhaustive `switch` outside the package adds a `.surface` arm.
///
/// `.backdrop` (a material's blurred backdrop plus its tint, ruling `BB-A`) is
/// one `MUIBackdrop` record per material. **Public break** (`BB-L`, as `MV-C`
/// item 3): an exhaustive `switch` outside the package adds a `.backdrop` arm
/// (`docs/migration.md`).
///
/// `.group` (an offscreen group, `GO-D`) is one `MUIImage` quad whose texture is a
/// nested ``Scene`` the renderer draws first, into its own target: an opacity over a
/// `compositingGroup()` (divergence 205 retired). **Public break** (`GO-D`, as
/// `BB-L`): an exhaustive `switch` outside the package adds a `.group` arm
/// (`docs/migration.md`).
public enum PrimitiveKind: Sendable, Equatable { case rect, glyph, image, surface, backdrop, group }

/// One instanced draw: `count` primitives of `kind`, starting at `start` in
/// that kind's own array.
///
/// **The number of runs IS the draw-call count** (spec §7.3: "draw-call count
/// is the number of type transitions in z-order"). That makes the promise
/// assertable rather than architectural — see `DrawListTests`.
public struct DrawRun: Sendable, Equatable {
    /// The primitive type the run draws.
    public let kind: PrimitiveKind
    /// The index of the run's first primitive in that type's array.
    public let start: Int
    /// The number of primitives in the run.
    public let count: Int

    /// A run of `count` primitives of `kind` from `start` (`NV-D`: a draw-list split cuts a run in two).
    package init(kind: PrimitiveKind, start: Int, count: Int) {
        self.kind = kind
        self.start = start
        self.count = count
    }
}

/// A position in a finalized scene's draw order (`NV-D`): primitives sort by layer, then emission sequence, so everything at
/// or after `(layer, sequence)` is a contiguous suffix of the draw list. The overlay cut of a window with hosted native
/// views: what paints at or after it may have to draw above the views.
package struct SceneCut: Equatable, Sendable {
    package var layer: Int
    package var sequence: Int

    package init(layer: Int, sequence: Int) {
        self.layer = layer
        self.sequence = sequence
    }

    /// Whether `self` draws before `other`.
    package func precedes(_ other: SceneCut) -> Bool {
        layer != other.layer ? layer < other.layer : sequence < other.sequence
    }
}

/// Primitives accumulated during a frame's paint phase.
///
/// One array per primitive type rather than one heterogeneous array, because
/// each type is a separate GPU pipeline and a separate instanced draw: a mixed
/// array would be re-partitioned at encode time on every frame. `finalize()`
/// restores a total order across both arrays by building ``drawList``, so
/// `order` totally orders the scene even though the storage is split.
public struct Scene: Sendable {
    /// The rectangles, in insertion order.
    public private(set) var rects: [MUIRect] = []

    /// Glyph sprites (`monochromeSprite`, spec 7.1).
    public private(set) var glyphs: [MUIGlyph] = []

    /// Image quads (ruling TE-AF). `MUIImage.texture` indexes ``textures``.
    public private(set) var images: [MUIImage] = []

    /// The pixels ``images`` sample, one entry per distinct `ImageTexture`
    /// identity, in first-use order. The scene carries them so a renderer can
    /// never receive an image without its pixels, and
    /// `WindowRenderer.finishFrame(scene:atlas:)` keeps its signature (`RS-A`).
    public private(set) var textures: [ImageTexture] = []

    /// App-owned GPU surfaces' quads (MetalView, ruling `MV-C`): the image
    /// record, drawn by the image pipeline, its `texture` field indexing
    /// ``surfaceTargets`` rather than ``textures``.
    public private(set) var surfaces: [MUIImage] = []

    /// The render targets ``surfaces`` sample, one per distinct `SurfaceID`,
    /// in first-use order — an opaque id and a device-pixel size each, which
    /// every renderer resolves to its own texture (`MV-E`).
    public private(set) var surfaceTargets: [SurfaceTarget] = []

    /// Materials' backdrop records (ruling `BB-A`): each blurs what is drawn
    /// before it in scene order, clamped to ``backdropRegion(_:target:)``, and
    /// composites its tint over the result. A renderer that cannot blur one
    /// draws its flat tint (`BB-I`).
    public private(set) var backdrops: [MUIBackdrop] = []

    /// Offscreen groups' quads (`GO-D`): the image record, drawn by the image pipeline
    /// over the group's target, its `texture` field indexing ``groupScenes`` rather
    /// than ``textures``. Its `bounds` are the device-pixel box the group renders
    /// into, `opacity` the group's alpha; the target's pixel `(0, 0)` is the box's
    /// origin.
    public private(set) var groups: [MUIImage] = []

    /// The scene each of ``groups`` draws into its own target, one per quad (a
    /// quad names its own: `GO-D`). Each is finalized when inserted and may hold
    /// groups of its own; the renderer draws them post-order. Its coordinates are
    /// the parent's (the target is offset by the quad's box origin), not local.
    public private(set) var groupScenes: [Scene] = []

    /// A filter a group's target goes through before its quad samples it (`GF-C`).
    public struct GroupFilter: Sendable, Equatable {
        /// What the filter does to the rendered group.
        public enum Kind: UInt32, Sendable, Equatable {
            /// No filter: the group is composited as rendered (`GO-D`).
            case none = 0
            /// A Gaussian blur of every channel by ``sigma``: a blurred leaf (`GF-B`).
            case blur = 1
            /// The group's alpha blurred by ``sigma`` and replaced by ``tint`` times that alpha: a shadow (`GF-B`).
            case shadow = 2
        }

        /// The filter's kind.
        public var kind: Kind
        /// The Gaussian's standard deviation in device pixels of the group's target; 0 skips the blur passes.
        public var sigma: Float
        /// A shadow's colour, premultiplied sRGB (`r, g, b, a`); unused by the other kinds.
        public var tint: SIMD4<Float>

        /// The filter that does nothing.
        public static let none = GroupFilter(kind: .none, sigma: 0, tint: SIMD4<Float>(0, 0, 0, 0))

        /// A filter of `kind` with a Gaussian of `sigma` device pixels and a shadow's `tint`.
        public init(kind: Kind, sigma: Float, tint: SIMD4<Float>) {
            self.kind = kind; self.sigma = sigma; self.tint = tint
        }
    }

    /// The filter each of ``groups`` applies to its target before the quad samples it, parallel to ``groupScenes``
    /// (`GF-C`). ``GroupFilter/none`` for an opacity group.
    public private(set) var groupFilters: [GroupFilter] = []

    /// The mask each of ``groups`` multiplies its target by (after the content, before the filter), parallel to
    /// ``groupScenes`` (`CM-A`): `nil` for an unmasked group. A mask scene holds only rects, glyphs and images (a gradient text's mask is its glyph run, `TG-C`), finalized, in the
    /// content scene's coordinates; the renderer draws it into a scratch target and keeps the group's pixels times its
    /// alpha (`dst *= mask.a`).
    public private(set) var groupMasks: [Scene?] = []

    /// Per-instance affines (ruling GX-F), in first-use order; a primitive
    /// names entry `i` by storing `i + 1` (``insert(_:layer:transform:)``):
    /// `MUIRect.shape` and `MUIImage.filter` bits 8…31, `MUIGlyph.transform`.
    /// **Never reordered** by ``finalize()`` (primitives keep their index
    /// through the permutation) and never a run boundary — a transform is
    /// per instance, so one draw call carries any mix of them.
    public private(set) var transforms: [MUITransform] = []

    /// 1 + the index `transform` gets in ``transforms``, or 0 for `nil`.
    /// **Equal consecutive records share one entry** (one effect's
    /// primitives all name the same record), compared byte for byte.
    private mutating func transformIndex(_ transform: MUITransform?) -> MUIUInt {
        guard var transform else { return 0 }
        transform._reserved = 0
        if let last = transforms.last, Self.sameBytes(last, transform) { return MUIUInt(transforms.count) }
        transforms.append(transform)
        precondition(transforms.count < 1 << 24, "Scene: more than 2^24 − 1 transforms (GX-F)")
        return MUIUInt(transforms.count)
    }

    private static func sameBytes(_ a: MUITransform, _ b: MUITransform) -> Bool {
        withUnsafeBytes(of: a) { ra in withUnsafeBytes(of: b) { rb in ra.elementsEqual(rb) } }
    }

    /// Built by ``finalize()``. Empty until then.
    public private(set) var drawList: [DrawRun] = []

    /// Emission sequence per kind, so `finalize()` can tiebreak equal orders
    /// across types. Not public: it is bookkeeping for one method.
    ///
    /// **Plain arrays — ten since the backdrop kind (ruling `BB-A`), eight since the
    /// surface kind (ruling `MV-C` item 2),
    /// six since the image kind (ruling TE-AF), four before — not
    /// `[PrimitiveKind: [Int]]` dictionaries.**
    /// The dictionary form did a subscript per `insert` and two per element in
    /// `finalize()`, each handing back a whole `[Int]` before the integer index,
    /// and `clear()` replaced both dictionaries outright, dropping their
    /// capacity. Pinned by `sceneSideTablesArePlainIntArraysThatKeepCapacityAcrossClear`.
    private var rectSequence: [Int] = []
    private var glyphSequence: [Int] = []
    private var imageSequence: [Int] = []
    private var surfaceSequence: [Int] = []
    private var backdropSequence: [Int] = []
    private var groupSequence: [Int] = []
    private var nextSequence = 0

    /// Layer per primitive, parallel to `rectSequence`/`glyphSequence`.
    /// CPU-side sort metadata only — the GPU never reads it, it only changes
    /// which order primitives are drawn in. A higher layer always draws after a
    /// lower one, ahead of `order`, so a subtree can be lifted above its
    /// siblings (e.g. absolute positioning) without touching how `order` works
    /// within a layer.
    private var rectLayer: [Int] = []
    private var glyphLayer: [Int] = []
    private var imageLayer: [Int] = []
    private var surfaceLayer: [Int] = []
    private var backdropLayer: [Int] = []
    private var groupLayer: [Int] = []

    /// An empty scene.
    public init() {}

    /// **Every primitive array, and each of the three members below reads
    /// all of them.** A `Scene` holding only glyphs, or only images, is not
    /// empty: `Renderer.encode` returns early on an empty scene, so an
    /// `isEmpty` that missed one array would silently draw nothing in any
    /// frame whose paint emitted only that kind — a blank run with no error
    /// anywhere. Pinned by `aSceneHoldingOnlyAGlyphIsNotEmpty` and
    /// `aSceneHoldingOnlyAnImageIsNotEmpty` (ruling TE-AF item 4) and
    /// `aSceneHoldingOnlyASurfaceIsNotEmpty` (`MV-C` item 2).
    /// `aSceneHoldingOnlyABackdropIsNotEmpty` (`BB-A`) pins the backdrop array.
    public var isEmpty: Bool {
        rects.isEmpty && glyphs.isEmpty && images.isEmpty && surfaces.isEmpty && backdrops.isEmpty && groups.isEmpty
    }

    /// Reserves room for `rects` rectangles and `glyphs` glyphs, and the sequence and layer arrays that run beside them, so a frame
    /// that inserts about as many as the last one grows no array on the way (`HP-L`). Reserve only: the scene stays empty.
    package mutating func reserveCapacity(rects rectCount: Int, glyphs glyphCount: Int) {
        if rectCount > 0 {
            let n = steadyCapacity(rectCount)
            rects.reserveCapacity(n); rectSequence.reserveCapacity(n); rectLayer.reserveCapacity(n)
        }
        if glyphCount > 0 {
            let n = steadyCapacity(glyphCount)
            glyphs.reserveCapacity(n); glyphSequence.reserveCapacity(n); glyphLayer.reserveCapacity(n)
        }
    }

    /// Adds a rectangle on `layer`, under `transform` when given (ruling
    /// GX-F): its `bounds` and `contentMask` are then local, mapped by the
    /// record; `nil` draws it exactly as before transforms existed. **The
    /// index is always written**: `nil` clears `shape` bits 8…31 (and the
    /// glyph's `transform`, the image's `filter` bits 8…31), so a primitive
    /// captured from one scene and re-inserted into another never keeps a
    /// stale index into a table the new scene does not hold — a replay that
    /// must stay transformed passes its record again. Pinned by
    /// `aNilInsertClearsAStaleTransformIndex`.
    public mutating func insert(_ rect: MUIRect, layer: Int = 0, transform: MUITransform? = nil) {
        var rect = rect
        let index = transformIndex(transform)
        rect.shape = (rect.shape & 0xFF) | index << 8
        rects.append(rect)
        rectSequence.append(nextSequence)
        rectLayer.append(layer)
        nextSequence += 1
    }

    /// Adds a glyph on `layer`, under `transform` when given (see the rect
    /// overload).
    public mutating func insert(_ glyph: MUIGlyph, layer: Int = 0, transform: MUITransform? = nil) {
        var glyph = glyph
        let index = transformIndex(transform)
        glyph.transform = index
        glyphs.append(glyph)
        glyphSequence.append(nextSequence)
        glyphLayer.append(layer)
        nextSequence += 1
    }

    /// Appends `image`, sampling `texture`. Its `texture` field is set here,
    /// to `texture`'s index in ``textures`` — a texture drawn twice is carried
    /// once.
    public mutating func insert(_ image: MUIImage, texture: ImageTexture, layer: Int = 0,
                                transform: MUITransform? = nil) {
        var image = image
        let index = transformIndex(transform)
        image.filter = (image.filter & 0xFF) | index << 8
        if let index = textures.firstIndex(where: { $0 === texture }) {
            image.texture = MUIUInt(index)
        } else {
            image.texture = MUIUInt(textures.count)
            textures.append(texture)
        }
        images.append(image)
        imageSequence.append(nextSequence)
        imageLayer.append(layer)
        nextSequence += 1
    }

    /// Appends `quad`, sampling `surface`'s render target (ruling `MV-C`). Its
    /// `texture` field is set here, to the target's index in
    /// ``surfaceTargets`` — a surface drawn twice (a drag preview replaying
    /// its source) is carried once. **One id, one size per scene**: the same
    /// id at a different size traps, since a renderer can bind only one
    /// texture per target.
    public mutating func insert(_ quad: MUIImage, surface: SurfaceTarget, layer: Int = 0,
                                transform: MUITransform? = nil) {
        var quad = quad
        let index = transformIndex(transform)
        quad.filter = (quad.filter & 0xFF) | index << 8
        if let index = surfaceTargets.firstIndex(where: { $0.id == surface.id }) {
            precondition(surfaceTargets[index] == surface,
                         "Scene: surface \(surface.id.rawValue) inserted at \(surface.width)×\(surface.height) "
                         + "and \(surfaceTargets[index].width)×\(surfaceTargets[index].height) (MV-C)")
            quad.texture = MUIUInt(index)
        } else {
            quad.texture = MUIUInt(surfaceTargets.count)
            surfaceTargets.append(surface)
        }
        surfaces.append(quad)
        surfaceSequence.append(nextSequence)
        surfaceLayer.append(layer)
        nextSequence += 1
    }

    /// Appends a material's `backdrop` on `layer`, under `transform` when given
    /// (see the rect overload: `shape` bits 8…31 are always written).
    public mutating func insert(_ backdrop: MUIBackdrop, layer: Int = 0, transform: MUITransform? = nil) {
        var backdrop = backdrop
        let index = transformIndex(transform)
        backdrop.shape = (backdrop.shape & 0xFF) | index << 8
        backdrops.append(backdrop)
        backdropSequence.append(nextSequence)
        backdropLayer.append(layer)
        nextSequence += 1
    }

    /// Appends an offscreen group (`GO-D`): `quad` draws `group`'s render target over
    /// `quad.bounds`. Its `texture` field is set to the group's index in
    /// ``groupScenes``; **every group has its own** (no sharing), and the quad is
    /// untransformed unless a `transform` is given (the group content carries its own transforms inside `group`).
    /// `group` must be finalized. A `transform` (`GF-C`) is the quad's record (a filtered group drawn under a
    /// projective effect, `PJ-G`); `filter` runs over the group's target before the quad samples it. A `mask` (`CM-A`) multiplies the target by its alpha first.
    public mutating func insert(_ quad: MUIImage, group: Scene, layer: Int = 0, transform: MUITransform? = nil,
                                filter: GroupFilter = .none, mask: Scene? = nil) {
        precondition(mask.map { $0.groups.isEmpty && $0.backdrops.isEmpty && $0.surfaces.isEmpty } ?? true,
                     "a group's mask scene holds only rects, glyphs and images (CM-A, TG-D)")
        var quad = quad
        let index = transformIndex(transform)
        quad.filter = (quad.filter & 0xFF) | index << 8
        quad.texture = MUIUInt(groupScenes.count)
        groups.append(quad)
        groupScenes.append(group)
        groupFilters.append(filter)
        groupMasks.append(mask)
        groupSequence.append(nextSequence)
        groupLayer.append(layer)
        nextSequence += 1
    }

    /// A pixel rectangle in a render target.
    public struct BackdropRegion: Sendable, Equatable {
        /// The left edge, in device pixels.
        public var x: Int
        /// The top edge, in device pixels.
        public var y: Int
        /// The width, in device pixels.
        public var width: Int
        /// The height, in device pixels.
        public var height: Int

        /// A region at `(x, y)` of `width × height` device pixels.
        public init(x: Int, y: Int, width: Int, height: Int) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
    }

    /// The device-pixel box (floor/ceil) of backdrop `index`'s bounds mapped
    /// by its transform's bounding box, **unclamped**.
    private func backdropBox(_ index: Int) -> (minX: Int, minY: Int, maxX: Int, maxY: Int) {
        let record = backdrops[index]
        let b = record.bounds
        var xs: [Float] = [b.origin.x, b.origin.x + b.size.width]
        var ys: [Float] = [b.origin.y, b.origin.y + b.size.height]
        let t = Int(record.shape >> 8)
        if t > 0 {
            let m = transforms[t - 1]
            var mx: [Float] = [], my: [Float] = []
            for x in xs { for y in ys {
                mx.append(m.a * x + m.c * y + m.tx)
                my.append(m.b * x + m.d * y + m.ty)
            } }
            xs = mx
            ys = my
        }
        return (Int((xs.min() ?? 0).rounded(.down)), Int((ys.min() ?? 0).rounded(.down)),
                Int((xs.max() ?? 0).rounded(.up)), Int((ys.max() ?? 0).rounded(.up)))
    }

    /// **The one region function both renderers call** (ruling `BB-D` 3): backdrop
    /// `index`'s bounds mapped by its transform's bounding box, floored and
    /// ceiled to integer device pixels, intersected with a `target` of
    /// `width × height`; `nil` when nothing is left. The blurred texture covers
    /// exactly this rectangle, edge-clamped. The clip does not shrink it
    /// (`BB-D` 5).
    public func backdropRegion(_ index: Int, target: (width: Int, height: Int)) -> BackdropRegion? {
        let box = backdropBox(index)
        let x0 = max(box.minX, 0), y0 = max(box.minY, 0)
        let x1 = min(box.maxX, target.width), y1 = min(box.maxY, target.height)
        guard x1 > x0, y1 > y0 else { return nil }
        return BackdropRegion(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// The device-pixel box everything this (unfinalized or finalized) scene draws lands in, each primitive's bounds
    /// mapped by its transform's bounding box and cut by its content mask (the transform's outer mask under one), united;
    /// `nil` when nothing draws (`GO-C`). A projective record whose corner is on or behind the eye counts as unbounded
    /// (the caller clamps to its target). A backdrop is its bounds; a nested group is its quad's.
    package func paintedBounds() -> (minX: Float, minY: Float, maxX: Float, maxY: Float)? {
        var box: (minX: Float, minY: Float, maxX: Float, maxY: Float)?
        func add(_ b: MUIBounds, mask: MUIBounds, transform index: UInt32) {
            guard let covered = coveredBox(b, mask: mask, transform: index) else { return }
            if let current = box {
                box = (min(current.minX, covered.minX), min(current.minY, covered.minY),
                       max(current.maxX, covered.maxX), max(current.maxY, covered.maxY))
            } else {
                box = covered
            }
        }
        // `while` loops: a `for` over an array allocates once per element in a debug build (`CV-R`, `CM-K`).
        var n = 0
        while n < rects.count { add(rects[n].bounds, mask: rects[n].contentMask, transform: rects[n].shape >> 8); n += 1 }
        n = 0
        while n < glyphs.count { add(glyphs[n].bounds, mask: glyphs[n].contentMask, transform: glyphs[n].transform); n += 1 }
        n = 0
        while n < images.count { add(images[n].bounds, mask: images[n].contentMask, transform: images[n].filter >> 8); n += 1 }
        n = 0
        while n < surfaces.count { add(surfaces[n].bounds, mask: surfaces[n].contentMask, transform: surfaces[n].filter >> 8); n += 1 }
        n = 0
        while n < backdrops.count { add(backdrops[n].bounds, mask: backdrops[n].contentMask, transform: backdrops[n].shape >> 8); n += 1 }
        n = 0
        while n < groups.count { add(groups[n].bounds, mask: groups[n].contentMask, transform: groups[n].filter >> 8); n += 1 }
        return box
    }

    /// The device-pixel box primitive bounds `b` cover: mapped by transform record `index` (`0`: none) through its four corners
    /// and cut by the content mask (the record's outer mask under one); `nil` when nothing is left. A projective record whose
    /// corner is on or behind the eye counts as unbounded. **Allocation-free**, so ``paints(over:fromSequence:layer:)`` can
    /// walk a scene's suffix every frame (`NV-D`); ``paintedBounds()`` shares it.
    private func coveredBox(_ b: MUIBounds, mask: MUIBounds, transform index: UInt32)
        -> (minX: Float, minY: Float, maxX: Float, maxY: Float)? {
        var x0 = b.origin.x, y0 = b.origin.y, x1 = b.origin.x + b.size.width, y1 = b.origin.y + b.size.height
        var cut = mask
        if index > 0, Int(index) <= transforms.count {
            let m = transforms[Int(index) - 1]
            var minX = Float.greatestFiniteMagnitude, minY = Float.greatestFiniteMagnitude
            var maxX = -Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
            var unbounded = false
            var corner = 0
            while corner < 4 {
                let x = corner & 1 == 0 ? x0 : x1, y = corner & 2 == 0 ? y0 : y1
                let w = m.det3 != 0 ? m.g * x + m.h * y + m.i : 1
                if w <= 0 { unbounded = true; break }
                let mx = (m.a * x + m.c * y + m.tx) / w, my = (m.b * x + m.d * y + m.ty) / w
                minX = Swift.min(minX, mx); maxX = Swift.max(maxX, mx)
                minY = Swift.min(minY, my); maxY = Swift.max(maxY, my)
                corner += 1
            }
            if unbounded {
                x0 = -1e9; y0 = -1e9; x1 = 1e9; y1 = 1e9
            } else {
                x0 = minX; x1 = maxX; y0 = minY; y1 = maxY
            }
            cut = m.outerMask
        }
        x0 = max(x0, cut.origin.x); y0 = max(y0, cut.origin.y)
        x1 = min(x1, cut.origin.x + cut.size.width); y1 = min(y1, cut.origin.y + cut.size.height)
        guard x1 > x0, y1 > y0 else { return nil }
        return (x0, y0, x1, y1)
    }

    /// The layer and emission sequence of the `index`th primitive of `kind` in a finalized scene's draw order.
    private func drawKey(_ kind: PrimitiveKind, _ index: Int) -> (layer: Int, sequence: Int) {
        switch kind {
        case .rect: (rectLayer[index], rectSequence[index])
        case .glyph: (glyphLayer[index], glyphSequence[index])
        case .image: (imageLayer[index], imageSequence[index])
        case .surface: (surfaceLayer[index], surfaceSequence[index])
        case .backdrop: (backdropLayer[index], backdropSequence[index])
        case .group: (groupLayer[index], groupSequence[index])
        }
    }

    /// The emission sequence the next inserted primitive takes (`NV-D`): what a hosted native view's paint reads to mark where
    /// the overlay cut falls. A method on existing storage, no new field.
    package var emissionCount: Int { nextSequence }

    /// Whether any primitive at or after the cut `(layer, sequence)` of this **finalized** scene covers a pixel of `targets`
    /// (`NV-D`): the test for whether content painted over a hosted native view needs the overlay layer. It walks the draw
    /// list **backwards, only the suffix**, and stops at the first primitive that draws before the cut (every frame primitive
    /// has order 0, so draw order is `(layer, sequence)` order). Each primitive's box is its bounds under its transform, cut
    /// by its content mask (``coveredBox``); a nested group is its quad's. **Half-open**: boxes that only share an edge do not
    /// overlap, so a divider abutting the view does not split. Allocates nothing and exits at the first overlap.
    package func paints(over targets: [MUIBounds], fromSequence sequence: Int, layer: Int = 0) -> Bool {
        let cut = SceneCut(layer: layer, sequence: sequence)
        func hit(_ b: MUIBounds, mask: MUIBounds, transform: UInt32) -> Bool {
            guard let box = coveredBox(b, mask: mask, transform: transform) else { return false }
            var i = 0
            while i < targets.count {
                let r = targets[i]
                if box.minX < r.origin.x + r.size.width, r.origin.x < box.maxX,
                   box.minY < r.origin.y + r.size.height, r.origin.y < box.maxY { return true }
                i += 1
            }
            return false
        }
        var run = drawList.count
        while run > 0 {
            run -= 1
            let r = drawList[run]
            var index = r.start + r.count
            while index > r.start {
                index -= 1
                let key = drawKey(r.kind, index)
                if SceneCut(layer: key.layer, sequence: key.sequence).precedes(cut) { return false }
                let covers: Bool
                switch r.kind {
                case .rect: covers = hit(rects[index].bounds, mask: rects[index].contentMask, transform: rects[index].shape >> 8)
                case .glyph: covers = hit(glyphs[index].bounds, mask: glyphs[index].contentMask, transform: glyphs[index].transform)
                case .image: covers = hit(images[index].bounds, mask: images[index].contentMask, transform: images[index].filter >> 8)
                case .surface: covers = hit(surfaces[index].bounds, mask: surfaces[index].contentMask, transform: surfaces[index].filter >> 8)
                case .backdrop: covers = hit(backdrops[index].bounds, mask: backdrops[index].contentMask, transform: backdrops[index].shape >> 8)
                case .group: covers = hit(groups[index].bounds, mask: groups[index].contentMask, transform: groups[index].filter >> 8)
                }
                if covers { return true }
            }
        }
        return false
    }

    /// The finalized draw list cut at `(layer, sequence)` (`NV-D`): `base` is every primitive that draws before the cut,
    /// `overlay` the cut and everything after it, each as runs of the same arrays. **A run that straddles the cut is cut in
    /// two** (same kind, same texture or target, contiguous ranges), so the two lists together draw exactly ``drawList``.
    /// The cut is found from the back, as ``paints(over:fromSequence:layer:)`` walks.
    package func drawListSplit(atSequence sequence: Int, layer: Int = 0) -> (base: [DrawRun], overlay: [DrawRun]) {
        let cut = SceneCut(layer: layer, sequence: sequence)
        var run = drawList.count
        var offset = 0   // primitives of `drawList[run]` that draw before the cut
        found: while run > 0 {
            run -= 1
            let r = drawList[run]
            var index = r.start + r.count
            while index > r.start {
                index -= 1
                let key = drawKey(r.kind, index)
                if SceneCut(layer: key.layer, sequence: key.sequence).precedes(cut) {
                    offset = index + 1 - r.start
                    break found
                }
            }
            if run == 0 { offset = -1 }
        }
        // `offset == -1`: nothing draws before the cut; everything is overlay.
        if offset < 0 { return ([], drawList) }
        guard run < drawList.count else { return ([], drawList) }
        var base = Array(drawList[..<run])
        var overlay: [DrawRun] = []
        let r = drawList[run]
        if offset > 0 { base.append(DrawRun(kind: r.kind, start: r.start, count: offset)) }
        if offset < r.count { overlay.append(DrawRun(kind: r.kind, start: r.start + offset, count: r.count - offset)) }
        overlay.append(contentsOf: drawList[(run + 1)...])
        return (base, overlay)
    }

    /// The surface targets this scene and every group scene inside it sample, each id once, the root's first (`GF-C`):
    /// what a renderer resolves and keeps alive, since a surface inside a filtered group is sampled by the group's own
    /// pass. `package`, so no app can spell it.
    package func allSurfaceTargets() -> [SurfaceTarget] {
        var found = surfaceTargets
        var seen = Set(found.map(\.id))
        var stack = groupScenes.reversed().map { $0 }
        while let nested = stack.popLast() {
            for target in nested.surfaceTargets where seen.insert(target.id).inserted { found.append(target) }
            stack.append(contentsOf: nested.groupScenes.reversed())
        }
        return found
    }

    /// The emission sequence the next inserted primitive takes (`XF-H`): a conditional's paint reads it before and after its
    /// content, and the range between is the primitives the content emitted. Meaningful only before ``finalize()``, which
    /// permutes the per-kind arrays; `package`, so no app can spell it.
    package var nextEmissionSequence: Int { nextSequence }

    /// The primitives emitted with a sequence in `range`, as `(kind, index)` pairs in emission order (`XF-H`): a binary
    /// search per kind over the ascending sequence arrays, merged by sequence. Only valid on an unfinalized scene.
    package func primitives(inSequences range: Range<Int>) -> [(kind: PrimitiveKind, index: Int)] {
        guard !range.isEmpty else { return [] }
        func bounds(_ sequences: [Int]) -> Range<Int> {
            func lower(_ target: Int) -> Int {
                var low = 0, high = sequences.count
                while low < high {
                    let mid = (low + high) / 2
                    if sequences[mid] < target { low = mid + 1 } else { high = mid }
                }
                return low
            }
            return lower(range.lowerBound)..<lower(range.upperBound)
        }
        var found: [(sequence: Int, kind: PrimitiveKind, index: Int)] = []
        for i in bounds(rectSequence) { found.append((rectSequence[i], .rect, i)) }
        for i in bounds(glyphSequence) { found.append((glyphSequence[i], .glyph, i)) }
        for i in bounds(imageSequence) { found.append((imageSequence[i], .image, i)) }
        for i in bounds(surfaceSequence) { found.append((surfaceSequence[i], .surface, i)) }
        for i in bounds(backdropSequence) { found.append((backdropSequence[i], .backdrop, i)) }
        for i in bounds(groupSequence) { found.append((groupSequence[i], .group, i)) }
        found.sort { $0.sequence < $1.sequence }
        return found.map { ($0.kind, $0.index) }
    }

    /// The emission sequence of the `index`th primitive of `kind` (`XF-H`); only valid before ``finalize()``.
    package func emissionSequence(of kind: PrimitiveKind, at index: Int) -> Int {
        switch kind {
        case .rect: rectSequence[index]
        case .glyph: glyphSequence[index]
        case .image: imageSequence[index]
        case .surface: surfaceSequence[index]
        case .backdrop: backdropSequence[index]
        case .group: groupSequence[index]
        }
    }

    /// The highest layer any primitive was inserted on, or `nil` for an empty
    /// scene — what a drag preview rises above (ruling `DN-J`). Computed, so
    /// a frame that never asks pays nothing.
    public var highestLayer: Int? {
        [rectLayer.max(), glyphLayer.max(), imageLayer.max(), surfaceLayer.max(), backdropLayer.max(), groupLayer.max()].compactMap { $0 }.max()
    }

    /// The layer of the `index`th primitive of `kind` — in emission order
    /// before ``finalize()``, in paint order after it (the side tables are
    /// permuted with the primitives).
    public func layer(of kind: PrimitiveKind, at index: Int) -> Int {
        switch kind {
        case .rect: rectLayer[index]
        case .glyph: glyphLayer[index]
        case .image: imageLayer[index]
        case .surface: surfaceLayer[index]
        case .backdrop: backdropLayer[index]
        case .group: groupLayer[index]
        }
    }

    /// Removes every primitive, keeping the arrays' capacity.
    public mutating func clear() {
        rects.removeAll(keepingCapacity: true)
        glyphs.removeAll(keepingCapacity: true)
        images.removeAll(keepingCapacity: true)
        textures.removeAll(keepingCapacity: true)
        surfaces.removeAll(keepingCapacity: true)
        backdrops.removeAll(keepingCapacity: true)
        groups.removeAll(keepingCapacity: true)
        groupScenes.removeAll(keepingCapacity: true)
        groupFilters.removeAll(keepingCapacity: true)
        groupMasks.removeAll(keepingCapacity: true)
        surfaceTargets.removeAll(keepingCapacity: true)
        transforms.removeAll(keepingCapacity: true)
        drawList.removeAll(keepingCapacity: true)
        rectSequence.removeAll(keepingCapacity: true)
        glyphSequence.removeAll(keepingCapacity: true)
        imageSequence.removeAll(keepingCapacity: true)
        surfaceSequence.removeAll(keepingCapacity: true)
        backdropSequence.removeAll(keepingCapacity: true)
        groupSequence.removeAll(keepingCapacity: true)
        rectLayer.removeAll(keepingCapacity: true)
        glyphLayer.removeAll(keepingCapacity: true)
        imageLayer.removeAll(keepingCapacity: true)
        surfaceLayer.removeAll(keepingCapacity: true)
        backdropLayer.removeAll(keepingCapacity: true)
        groupLayer.removeAll(keepingCapacity: true)
        nextSequence = 0
    }

    /// Sorts primitives into paint order **across types** and builds the draw
    /// list.
    ///
    /// Each kind keeps its own array, because each maps to one pipeline and one
    /// instanced draw and a heterogeneous array would be re-partitioned every
    /// frame. What changes here is that `order` now totally orders the scene:
    /// the merged index below is sorted once, each array is permuted into that
    /// global order so every run is contiguous within it, and the run
    /// boundaries fall wherever the kind changes.
    ///
    /// **The insertion-sequence tiebreak is load-bearing.** Painters at the same
    /// layer and order must stack predictably, and a merged sort across two
    /// arrays has no inherent order between them — the sequence number is what
    /// supplies one. Pinned by `equalOrdersKeepEmissionSequenceAcrossTypes`.
    ///
    /// **The sort IS the interleave, so it is not an optimisation target.**
    /// `merged` is built all-rects-then-all-glyphs, and `Frame.pushLayer()`
    /// raises the layer mid-emission, so neither half is already in
    /// `(layer, order, sequence)` order: the sort is what puts a glyph between
    /// two rects. A merge that assumes sorted halves, or a counting sort on
    /// `layer` alone, draws every glyph after every rect on a layer —
    /// `equalOrdersKeepEmissionSequenceAcrossTypes` and
    /// `finalizeReproducesTheCapturedDrawListAndPerKindOrder` both see it.
    ///
    /// **Layer sorts ahead of order.** A higher layer always draws after a
    /// lower one, whatever its `order`, so a subtree lifted onto its own layer
    /// paints above every sibling regardless of how those siblings' `order`
    /// values compare. Within one layer, `order` decides exactly as before.
    ///
    /// **Idempotent by construction, and that is a checked property, not an
    /// accident.** `rects`/`glyphs` are permuted into global order below, and
    /// the `sequence` and `layer` arrays are rebuilt in that same permuted
    /// order in the same pass — so after this method returns,
    /// `rectSequence[i]` and `rectLayer[i]` are always the sequence
    /// number and layer of `rects[i]` (and likewise for glyphs). A version
    /// that permutes the primitive arrays but leaves `sequence`/`layer` as
    /// they were would still pass on a scene's *first* `finalize()` — the
    /// arrays are still in emission order at that point — and only misbehave
    /// on a second call, where the stale entries no longer correspond to the
    /// now-reordered primitives and can silently tiebreak equal orders the
    /// other way. Pinned by `finalizingTwiceGivesTheSameDrawList`.
    ///
    /// Measured by mutation on the four-array form, the two halves have
    /// different pins: leaving `rectSequence`/`glyphSequence` unpermuted
    /// reddens `finalizingTwiceGivesTheSameDrawList`, leaving
    /// `rectLayer`/`glyphLayer` unpermuted reddens
    /// `finalizingTwiceWithDistinctLayersStaysStable`, neither reddens the
    /// other's test, and `aSecondFinalizeReproducesTheCapturedOutput` catches
    /// both.
    ///
    /// **An image run also breaks where the texture changes** (ruling TE-AF
    /// item 4): a run is one instanced draw with one texture bound, so two
    /// adjacent images sampling different textures are two runs, and the
    /// number of runs stays the draw-call count. Images keep their
    /// `texture` index through the permutation — it indexes ``textures``,
    /// which is never reordered. Pinned by `imageRunsBreakWhereTheTextureChanges`.
    /// **A surface run breaks where its target changes**, for the same reason
    /// (ruling `MV-C` item 2); pinned by `surfaceRunsBreakWhereTheTargetChanges`.
    /// **A backdrop run breaks where a record's device box intersects an earlier
    /// record's in the run** (ruling `BB-E`): a later material must see an
    /// earlier one. Pinned by `backdropRunsBreakWhereRegionsOverlapAndWhereAnotherKindInterleaves`.
    public mutating func finalize() {
        let rectCount = rects.count
        let glyphCount = glyphs.count
        let imageCount = images.count
        let surfaceCount = surfaces.count
        let backdropCount = backdrops.count
        let groupCount = groups.count

        // (layer, order, sequence, kind, indexWithinKind)
        var merged: [(Int, MUIUInt, Int, PrimitiveKind, Int)] = []
        merged.reserveCapacity(steadyCapacity(rectCount + glyphCount + imageCount + surfaceCount + backdropCount + groupCount))
        // `while` loops and indexed `last`: a `for` over a range or an array, and `.last`, allocate once per
        // element in a debug build, and this runs once per primitive per frame (`CV-R`).
        var i = 0
        while i < rectCount {
            merged.append((rectLayer[i], rects[i].order, rectSequence[i], .rect, i))
            i += 1
        }
        i = 0
        while i < glyphCount {
            merged.append((glyphLayer[i], glyphs[i].order, glyphSequence[i], .glyph, i))
            i += 1
        }
        i = 0
        while i < imageCount {
            merged.append((imageLayer[i], images[i].order, imageSequence[i], .image, i))
            i += 1
        }
        i = 0
        while i < surfaceCount {
            merged.append((surfaceLayer[i], surfaces[i].order, surfaceSequence[i], .surface, i))
            i += 1
        }
        i = 0
        while i < backdropCount {
            merged.append((backdropLayer[i], backdrops[i].order, backdropSequence[i], .backdrop, i))
            i += 1
        }
        i = 0
        while i < groupCount {
            merged.append((groupLayer[i], groups[i].order, groupSequence[i], .group, i))
            i += 1
        }
        // Emission order is nearly always the draw order already; the sort's scratch buffer is a block as long as half the
        // scene and its size moves with it every frame (`G52`), so it is paid only for a scene that needs it.
        var ordered = true
        var next = 1
        while next < merged.count {
            let a = merged[next - 1], b = merged[next]
            if (b.0, b.1, b.2) < (a.0, a.1, a.2) { ordered = false; break }
            next += 1
        }
        if !ordered {
            // `merged` is six runs, one per kind, and each is nearly always in draw order itself: merged by hand, since the
            // standard sort over this many mixed runs allocates about seven times per element in a debug build (`CM-K`).
            // A scene of a thousand or more sorts as before, whose scratch block `G52` accounts for.
            let counts = [rectCount, glyphCount, imageCount, surfaceCount, backdropCount, groupCount]
            if merged.count < 1024, let order = Self.mergedByKind(merged, counts) { merged = order }
            else { merged.sort { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) } }
        }

        // One walk over `merged` fills every permuted array and the draw list.
        // Written into locals and assigned once at the end, so no stored array
        // is read while it is being rebuilt: `rects[entry.4]` below always
        // indexes the pre-permutation array.
        var sortedRects: [MUIRect] = []
        var sortedGlyphs: [MUIGlyph] = []
        var sortedRectSequence: [Int] = []
        var sortedGlyphSequence: [Int] = []
        var sortedRectLayer: [Int] = []
        var sortedGlyphLayer: [Int] = []
        var sortedImages: [MUIImage] = []
        var sortedImageSequence: [Int] = []
        var sortedImageLayer: [Int] = []
        var sortedSurfaces: [MUIImage] = []
        var sortedSurfaceSequence: [Int] = []
        var sortedSurfaceLayer: [Int] = []
        var sortedBackdrops: [MUIBackdrop] = []
        var sortedBackdropSequence: [Int] = []
        var sortedBackdropLayer: [Int] = []
        var sortedGroups: [MUIImage] = []
        var sortedGroupScenes: [Scene] = []
        var sortedGroupFilters: [GroupFilter] = []
        var sortedGroupMasks: [Scene?] = []
        var sortedGroupSequence: [Int] = []
        var sortedGroupLayer: [Int] = []
        // Device boxes of the backdrops in the run being built (ruling BB-E),
        // computed against the pre-permutation array.
        var runBoxes: [(minX: Int, minY: Int, maxX: Int, maxY: Int)] = []
        var runs: [DrawRun] = []
        sortedBackdrops.reserveCapacity(steadyCapacity(backdropCount))
        sortedBackdropSequence.reserveCapacity(steadyCapacity(backdropCount))
        sortedBackdropLayer.reserveCapacity(steadyCapacity(backdropCount))
        sortedRects.reserveCapacity(steadyCapacity(rectCount))
        sortedRectSequence.reserveCapacity(steadyCapacity(rectCount))
        sortedRectLayer.reserveCapacity(steadyCapacity(rectCount))
        sortedGlyphs.reserveCapacity(steadyCapacity(glyphCount))
        sortedGlyphSequence.reserveCapacity(steadyCapacity(glyphCount))
        sortedGlyphLayer.reserveCapacity(steadyCapacity(glyphCount))
        sortedImages.reserveCapacity(steadyCapacity(imageCount))
        sortedImageSequence.reserveCapacity(steadyCapacity(imageCount))
        sortedImageLayer.reserveCapacity(steadyCapacity(imageCount))
        sortedSurfaces.reserveCapacity(steadyCapacity(surfaceCount))
        sortedSurfaceSequence.reserveCapacity(steadyCapacity(surfaceCount))
        sortedSurfaceLayer.reserveCapacity(steadyCapacity(surfaceCount))

        var entryIndex = 0
        while entryIndex < merged.count {
            let entry = merged[entryIndex]
            entryIndex += 1
            let kind = entry.3
            // Rebuild sequence AND layer in the SAME merged order as the
            // primitive arrays, so both stay aligned with them across repeated
            // `finalize()` calls (ruling PF-1) — a version that left the old
            // arrays in place would desync from `rects`/`glyphs` after this
            // permutation.
            let start: Int
            // An image continues the previous run only while it samples the
            // same texture as that run's images; a surface only while it
            // samples the same target (`MV-C` item 2).
            var sameTexture = true
            switch kind {
            case .rect:
                start = sortedRects.count
                // A run of continuous rects (`MUIShapeContinuousRect`, `CC-`) draws through its own pipeline, so a run
                // breaks wherever that kind changes (kind 0's fragment shader stays the base's, record 226 section 7).
                if let previous = sortedRects.last {
                    sameTexture = (previous.shape & 0xFF == 2) == (rects[entry.4].shape & 0xFF == 2)
                }
                sortedRects.append(rects[entry.4])
                sortedRectSequence.append(entry.2)
                sortedRectLayer.append(entry.0)
            case .glyph:
                start = sortedGlyphs.count
                sortedGlyphs.append(glyphs[entry.4])
                sortedGlyphSequence.append(entry.2)
                sortedGlyphLayer.append(entry.0)
            case .image:
                start = sortedImages.count
                let image = images[entry.4]
                if let previous = sortedImages.last { sameTexture = previous.texture == image.texture }
                sortedImages.append(image)
                sortedImageSequence.append(entry.2)
                sortedImageLayer.append(entry.0)
            case .surface:
                start = sortedSurfaces.count
                let quad = surfaces[entry.4]
                if let previous = sortedSurfaces.last { sameTexture = previous.texture == quad.texture }
                sortedSurfaces.append(quad)
                sortedSurfaceSequence.append(entry.2)
                sortedSurfaceLayer.append(entry.0)
            case .backdrop:
                start = sortedBackdrops.count
                let box = backdropBox(entry.4)
                if let last = runs.last, last.kind == .backdrop,
                   runBoxes.contains(where: { $0.minX < box.maxX && box.minX < $0.maxX
                                              && $0.minY < box.maxY && box.minY < $0.maxY }) {
                    sameTexture = false
                }
                if sameTexture, runs.last?.kind == .backdrop { runBoxes.append(box) } else { runBoxes = [box] }
                sortedBackdrops.append(backdrops[entry.4])
                sortedBackdropSequence.append(entry.2)
                sortedBackdropLayer.append(entry.0)
            case .group:
                // One group a run: each quad samples a target of its own (`GO-D`).
                start = sortedGroups.count
                sameTexture = false
                sortedGroups.append(groups[entry.4])
                sortedGroupScenes.append(groupScenes[entry.4])
                sortedGroupFilters.append(groupFilters[entry.4])
                sortedGroupMasks.append(groupMasks[entry.4])
                sortedGroupSequence.append(entry.2)
                sortedGroupLayer.append(entry.0)
            }
            if !runs.isEmpty, runs[runs.count - 1].kind == kind, sameTexture {
                let last = runs[runs.count - 1]
                runs[runs.count - 1] =
                    DrawRun(kind: kind, start: last.start, count: last.count + 1)
            } else {
                runs.append(DrawRun(kind: kind, start: start, count: 1))
            }
        }

        rects = sortedRects
        glyphs = sortedGlyphs
        rectSequence = sortedRectSequence
        glyphSequence = sortedGlyphSequence
        rectLayer = sortedRectLayer
        glyphLayer = sortedGlyphLayer
        images = sortedImages
        imageSequence = sortedImageSequence
        imageLayer = sortedImageLayer
        surfaces = sortedSurfaces
        surfaceSequence = sortedSurfaceSequence
        surfaceLayer = sortedSurfaceLayer
        backdrops = sortedBackdrops
        backdropSequence = sortedBackdropSequence
        backdropLayer = sortedBackdropLayer
        groups = sortedGroups
        groupScenes = sortedGroupScenes
        groupFilters = sortedGroupFilters
        groupMasks = sortedGroupMasks
        groupSequence = sortedGroupSequence
        groupLayer = sortedGroupLayer
        drawList = runs
    }
}

/// `count` rounded up to a step of an eighth of its power of two (`G52`): a count that grows by a few elements a frame
/// (a streaming reply) maps to one capacity for many frames, so the array a frame allocates is the size the last frame
/// freed and malloc's large-block cache serves it again instead of a fresh region each frame. Under 1024 it is `count`:
/// those arrays are small blocks malloc already reuses. Never below `count`, at most an eighth above it.
package func steadyCapacity(_ count: Int) -> Int {
    guard count >= 1024 else { return count }
    let step = (1 << (Int.bitWidth - 1 - count.leadingZeroBitCount)) >> 3
    return (count + step - 1) / step * step
}

extension MUITransform {
    /// An affine record: the projective lane (`g`, `h`, `i`, `det3`) is zero, which every shader reads as
    /// "no perspective" (`PJ-A`). The spelling every record had before the 80-byte layout.
    public init(a: Float, b: Float, c: Float, d: Float, tx: Float, ty: Float, pixelScale: Float,
                _reserved: MUIUInt, outerMask: MUIBounds, outerMaskRadii: MUICorners) {
        self.init(a: a, b: b, c: c, d: d, tx: tx, ty: ty, pixelScale: pixelScale, _reserved: _reserved,
                  outerMask: outerMask, outerMaskRadii: outerMaskRadii, g: 0, h: 0, i: 0, det3: 0)
    }
}

extension Scene {
    /// `entries` (draw-key tuples, grouped as consecutive runs of `counts[k]` entries) in draw order, by merging the runs, or `nil` when
    /// a run is not itself in draw order (the caller sorts).
    fileprivate static func mergedByKind(_ entries: [(Int, MUIUInt, Int, PrimitiveKind, Int)], _ counts: [Int])
        -> [(Int, MUIUInt, Int, PrimitiveKind, Int)]? {
        func before(_ a: (Int, MUIUInt, Int, PrimitiveKind, Int), _ b: (Int, MUIUInt, Int, PrimitiveKind, Int)) -> Bool {
            if a.0 != b.0 { return a.0 < b.0 }
            if a.1 != b.1 { return a.1 < b.1 }
            return a.2 < b.2
        }
        var heads: [Int] = [], ends: [Int] = []
        var start = 0, run = 0
        while run < counts.count {
            heads.append(start)
            start += counts[run]
            ends.append(start)
            run += 1
        }
        run = 0
        while run < heads.count {
            var at = heads[run] + 1
            while at < ends[run] {
                if before(entries[at], entries[at - 1]) { return nil }
                at += 1
            }
            run += 1
        }
        var out: [(Int, MUIUInt, Int, PrimitiveKind, Int)] = []
        out.reserveCapacity(entries.count)
        while out.count < entries.count {
            var best = -1
            run = 0
            while run < heads.count {
                if heads[run] < ends[run], best < 0 || before(entries[heads[run]], entries[heads[best]]) { best = run }
                run += 1
            }
            out.append(entries[heads[best]])
            heads[best] += 1
        }
        return out
    }
}

extension Scene {
    /// The hue that marks a link's hidden hover underline (`LI-H`): no colour has it. Its key sits in the border
    /// colour's other two components, and the border is never drawn (width 0, alpha 0).
    package static var hoverUnderlineHue: Float { -7 }
    /// What the hidden underline's alpha is scaled by: under 1/255 as painted, restored by ``revealHoverUnderlines(_:)``.
    package static var hoverUnderlineAlpha: Float { 0.000_001 }

    /// Shows the hidden underlines carrying `key`, in this scene and its groups.
    package mutating func revealHoverUnderlines(_ key: SIMD2<Float>) {
        var i = 0
        while i < rects.count {
            let mark = rects[i].borderColor
            if mark.a == 0, mark.h == Self.hoverUnderlineHue, mark.s == key.x, mark.l == key.y {
                rects[i].background.a /= Self.hoverUnderlineAlpha
            }
            i += 1
        }
        i = 0
        while i < groupScenes.count { groupScenes[i].revealHoverUnderlines(key); i += 1 }
    }
}
