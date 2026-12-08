import Metal
import MetalUICore
import MetalUIPath
import MetalUIScene
// The MetalUICore → shader-struct conversions moved to MetalUIPrimitives (ruling
// XP-A); re-exported so every importer of MetalUIRender still sees them.
@_exported import MetalUIPrimitives
import MetalUIShaderTypes
import MetalUIText
import simd

/// Why a `Renderer` could not be created.
public enum RendererError: Error, CustomStringConvertible {
    case commandQueueUnavailable
    case functionMissing(String)
    case bufferAllocationFailed
    case encoderUnavailable

    public var description: String {
        switch self {
        case .commandQueueUnavailable: "could not create a Metal command queue"
        case .functionMissing(let n):  "shader function missing: \(n)"
        case .bufferAllocationFailed:  "could not allocate a Metal buffer"
        case .encoderUnavailable:      "could not create a Metal command encoder"
        }
    }
}

/// The GPU copy of one `GlyphAtlas` plus the bookkeeping that keeps `Renderer.upload` from writing a texture an
/// in-flight frame may still read (`PW-A`). One per window (`MetalWindowRenderer`), plus the renderer's default.
///
/// **`wasEncoded` exists to keep `upload` from writing to a texture the GPU may still be reading**, and it is the
/// whole of that guarantee. `Window` commits a frame's command buffer and does not wait, so a `texture.replace`
/// into the same object on the next frame races the previous frame's sampling of it; the atlas is the only
/// persistent CPU-written GPU resource `encode` touches. A texture is written only while `wasEncoded` is `false`;
/// once bound, it is immutable and a dirty upload allocates a replacement (the old one lives as long as the
/// in-flight buffer retains it). Set when the texture is *bound*, not when a glyph is drawn from it.
package final class WindowTextureState {
    /// The texture; `nil` until the first upload.
    package internal(set) var texture: (any MTLTexture)?
    /// Whether `texture` has been bound into an encoder since it was created.
    package internal(set) var wasEncoded = false
    /// The GPU copy of each `ImageTexture` this window's scenes drew (see `Renderer.prepareImageTextures`). Per
    /// window because the cache drops whatever the *current* scene does not reference: shared, two windows
    /// showing different images would release and re-upload each other's textures every frame.
    var imageTextures: [ObjectIdentifier: (source: ImageTexture, gpu: any MTLTexture)] = [:]
    package init() {}
}

/// The Metal renderer: pipelines, the glyph atlas texture and image texture
/// cache, and the encoding of a `Scene` into a render pass.
@MainActor
public final class Renderer {
    /// Gamma-encoded sRGB compositing (spec 7.8). NOT `_sRGB`: that format makes
    /// the hardware blend in linear space, which is the opposite of the decision.
    public nonisolated static let pixelFormat: MTLPixelFormat = .bgra8Unorm

    /// The glyph atlas's texture format. R8: coverage, no colour (spec 7.8 —
    /// "glyph coverage (`r8Unorm`) is used as a blend weight directly,
    /// unmodified"). Not an `_sRGB` view, for the same reason the drawable is
    /// not one: a decode to linear here would be linear compositing entering
    /// through the atlas instead of through the target.
    public static let atlasPixelFormat: MTLPixelFormat = .r8Unorm

    /// The Metal device everything is created on.
    public let device: any MTLDevice
    /// The queue frames are committed on.
    public let commandQueue: any MTLCommandQueue

    private let rectPipeline: any MTLRenderPipelineState
    /// `rect_vertex` with `rect_continuous_fragment` (`CC-`): a run of kind-2 rects. Kind 0's pipeline is the base's
    /// (record 226 section 7: the continuous distance inside `rect_fragment` cost the circular kind 9 %).
    private let continuousRectPipeline: any MTLRenderPipelineState
    private let glyphPipeline: any MTLRenderPipelineState
    private let imagePipeline: any MTLRenderPipelineState
    private let unitVertexBuffer: any MTLBuffer
    /// The compiled shader library, kept so the backdrop pipelines can be
    /// built on first use (a renderer that never draws a material never
    /// pays for them).
    private let library: any MTLLibrary
    private var backdropPipelinesCache: BackdropPipelines?

    /// The frame target and blur textures a ``encode(_:view:in:surfaces:)``
    /// without a window's own state uses (`renderOffscreen`); a
    /// ``MetalWindowRenderer`` passes its own, so windows never share a
    /// frame target (spec 3.2).
    let defaultBackdropState = BackdropFrameState()

    // The backdrop counters of the last encode (rulings BB-E, BB-S): plain
    // integers, 0 on every scene without a backdrop. Pins count these, never
    // time.
    /// Backdrop runs of the last frame (each ends a segment of the frame target's pass).
    private(set) var lastBackdropSplits = 0
    /// Backdrop records the last frame blurred.
    private(set) var lastBackdropBlurs = 0
    /// Render passes the blurs took: `L + 2` per record (`BB-S`).
    private(set) var lastBackdropPasses = 0
    /// Glass records (`MUIBackdrop.glassFlags` bit 0) encoded in the last frame's backdrop runs (`LG-B`).
    private(set) var lastGlassRecords = 0
    /// Sharp copies of a region of the frame target the lens read (`LG-D`): one per glass record with the lens on.
    private(set) var lastGlassSharpCopies = 0
    /// 1 when the last frame copied the frame target to its drawable, else 0.
    private(set) var lastFrameTargetCopies = 0
    /// Textures (frame target and pool) the last frame had to create; 0 on a steady frame.
    private(set) var lastBackdropTexturesMade = 0
    /// Offscreen group passes of the last frame, one per group quad (`GO-E`); 0 on every scene without a group.
    private(set) var lastGroupPasses = 0
    /// Group targets the last frame had to create; 0 on a steady frame (`GO-E`).
    private(set) var lastGroupTexturesMade = 0
    /// Groups of the last frame that drew nothing because their target could not be allocated (`GO-E`).
    private(set) var lastGroupAllocationFailures = 0
    /// Render passes the filtered groups of the last frame took: `L` downsamples, two Gaussians when sigma is above 0 and, for
    /// a shadow, one tint pass (`GF-E`).
    private(set) var lastFilterPasses = 0
    /// Groups of the last frame that went through a filter (`GF-E`).
    private(set) var lastFilteredGroups = 0
    /// Filtered groups of the last frame whose intermediate texture could not be allocated (`GF-E`): a blur draws its
    /// unfiltered target, a shadow nothing.
    private(set) var lastFilterAllocationFailures = 0
    /// Test hook (`GF-E`): every filter intermediate allocation fails.
    var filterPoolFailsAllocation = false
    /// Mask passes of the last frame, one per masked group (`CM-A`): the mask scene drawn into a scratch target and the
    /// group's target multiplied by its alpha.
    private(set) var lastMaskPasses = 0
    /// Masked groups of the last frame whose mask target could not be allocated and so drew unmasked (`CM-A`).
    private(set) var lastMaskAllocationFailures = 0
    /// Test hook (`CM-A`): every mask target allocation fails.
    var maskPoolFailsAllocation = false
    /// Test hook (`GO-E`, as `backdropPoolFailsAllocation`): every group target allocation fails, so each group draws nothing.
    var groupPoolFailsAllocation = false
    /// Test hook (`BB-K`, test 2.7): every pool allocation fails, so each record draws its flat tint.
    var backdropPoolFailsAllocation = false
    /// Test hook (`LG-W`): only the glass lens's sharp copy fails, the blur succeeds.
    var glassSharpCopyFailsAllocation = false
    /// Test hook (`BB-U`): never take the region-sized targets, always the full-size frame target (`BB-C`).
    var backdropRegionTargetsDisabled = false
    /// Region-sized targets the last frame drew its backdrop regions into instead of a full-size frame target (`BB-U`):
    /// one per blurred record, 0 on a frame that took the frame target.
    private(set) var lastBackdropRegionTargets = 0
    /// Test hook (test 2.3): route every scene, backdrop or not, through the frame target.
    var routesEveryFrameThroughTheFrameTarget = false
    /// Whether the default state holds a frame target (test 2.3).
    var hasBackdropFrameTarget: Bool { defaultBackdropState.hasFrameTarget }
    /// The one zero `MUITransform` record bound for a scene with no
    /// transforms (every production frame until an effect draws), allocated
    /// once per renderer rather than per frame (ruling GX-S item 12).
    private let zeroTransformBuffer: any MTLBuffer
    /// The transform table the last encode bound — read by
    /// `aSceneWithoutTransformsReusesOneZeroRecord` to pin that the zero
    /// record is not reallocated per frame.
    private(set) var lastBoundTransformBuffer: (any MTLBuffer)?

    /// The GPU copy of a ``MetalUIText/GlyphAtlas``, maintained by
    /// ``upload(_:)``. `nil` until the first upload; a scene carrying glyphs is
    /// then drawn against whatever was uploaded last.
    ///
    /// This is the **default** atlas state, the one headless renders and the
    /// one-argument ``upload(_:)`` use. A window draws against its own
    /// ``WindowTextureState`` (`MetalWindowRenderer`), because each `Window`
    /// owns its own `GlyphAtlas` whose slots are only meaningful against its
    /// own texture.
    var atlasTexture: (any MTLTexture)? { defaultTextureState.texture }

    /// The atlas state ``encode(_:view:in:surfaces:backdropState:atlasState:)`` and
    /// ``encodeSurfaceText(_:targets:atlasState:in:)`` are drawing against right now; the default outside them.
    /// Frames encode synchronously on the main actor, so one scratch pointer is enough.
    private var activeTextures: WindowTextureState
    let defaultTextureState = WindowTextureState()

    /// The MetalUI-owned text passes the last ``encodeSurfaceText(_:targets:in:)`` ran: one per surface that
    /// recorded `drawText` glyphs, 0 for a frame with none (`DT-A`; a work counter).
    package private(set) var lastSurfaceTextPasses = 0

    /// Calls of ``upload(_:)``, ever: `MetalWindowRenderer` makes one per frame (`DT-B`; a work counter).
    package private(set) var uploadCalls = 0

    /// The image textures cache (`WindowTextureState.imageTextures`; ruling TE-AF
    /// item 3), keyed by the object's identity **and holding the object**, so
    /// the identifier cannot be reused by a new bitmap while the entry lives.
    /// Uploaded on first sight into a fresh texture that no command buffer has
    /// referenced — so, unlike the atlas, nothing here is ever written while
    /// the GPU may read it — and dropped by ``prepareImageTextures(for:)`` as
    /// soon as a scene stops referencing it: an image stream (a new bitmap
    /// every frame) must not accumulate the way the grow-only atlas does. A
    /// dropped texture an in-flight command buffer still reads stays alive
    /// through that buffer's own retain, which is Metal's job.

    /// How many image textures have been uploaded to the GPU, ever. Test
    /// support for the cache (`TE-AF` item 3).
    private(set) var imageTextureUploadCount = 0

    /// The `ImageTexture` identities with a GPU copy cached right now.
    var cachedImageTextureIdentities: Set<ObjectIdentifier> { Set(defaultTextureState.imageTextures.keys) }

    /// A renderer on `device`; throws if the queue, shader library or a
    /// pipeline cannot be created.
    public convenience init(device: any MTLDevice) throws {
        try self.init(device: device, pipelines: Renderer.makePipelines(device: device))
    }

    /// A renderer on `device` over `pipelines` built earlier, possibly on
    /// another thread (``makePipelines(device:)``; `FP-V`).
    package init(device: any MTLDevice, pipelines: RendererPipelines) throws {
        self.device = device
        self.activeTextures = defaultTextureState
        guard let queue = device.makeCommandQueue() else {
            throw RendererError.commandQueueUnavailable
        }
        self.commandQueue = queue
        self.library = pipelines.library
        self.rectPipeline = pipelines.rect
        self.continuousRectPipeline = pipelines.continuousRect
        self.glyphPipeline = pipelines.glyph
        self.imagePipeline = pipelines.image

        // Unit quad as a triangle strip: 4 vertices, no index buffer.
        var unitVertices: [SIMD2<Float>] = [
            SIMD2(0, 0), SIMD2(1, 0), SIMD2(0, 1), SIMD2(1, 1)
        ]
        guard let buffer = device.makeBuffer(
            bytes: &unitVertices,
            length: MemoryLayout<SIMD2<Float>>.stride * unitVertices.count,
            options: .storageModeShared
        ) else { throw RendererError.bufferAllocationFailed }
        self.unitVertexBuffer = buffer
        guard let zero = device.makeBuffer(length: MemoryLayout<MUITransform>.stride,
                                           options: .storageModeShared) else {
            throw RendererError.bufferAllocationFailed
        }
        self.zeroTransformBuffer = zero
    }

    /// The shader library and the four eager pipelines of a ``Renderer``.
    /// Metal device, library and pipeline creation are thread-safe, so this
    /// is built off the main actor while AppKit starts up (`FP-V`).
    package static nonisolated func makePipelines(device: any MTLDevice) throws -> RendererPipelines {
        let library = try ShaderLibrary.make(device: device)

        /// Both pipelines are premultiplied source-over into the same
        /// gamma-encoded target, and they must stay identical in that respect:
        /// a glyph is composited over the rect behind it by the hardware, so
        /// two different blend configurations would make text's edges depend on
        /// what it was drawn over.
        func makePipeline(vertex: String, fragment: String) throws
            -> any MTLRenderPipelineState {
            guard let vertexFn = library.makeFunction(name: vertex) else {
                throw RendererError.functionMissing(vertex)
            }
            guard let fragmentFn = library.makeFunction(name: fragment) else {
                throw RendererError.functionMissing(fragment)
            }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertexFn
            descriptor.fragmentFunction = fragmentFn
            guard let attachment = descriptor.colorAttachments[0] else {
                preconditionFailure("a render pipeline descriptor always has colour attachment 0")
            }
            attachment.pixelFormat = Renderer.pixelFormat
            // Premultiplied source-over, matching the shaders' premultiplied output.
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }

        return RendererPipelines(
            library: library,
            rect: try makePipeline(vertex: "rect_vertex", fragment: "rect_fragment"),
            continuousRect: try makePipeline(vertex: "rect_vertex", fragment: "rect_continuous_fragment"),
            glyph: try makePipeline(vertex: "glyph_vertex", fragment: "glyph_fragment"),
            image: try makePipeline(vertex: "image_vertex", fragment: "image_fragment"))
    }

    /// Encode one view's worth of the scene into an existing command buffer,
    /// with no app-owned surface targets: every `.surface` run draws nothing.
    public func encode(_ scene: Scene,
                       view: SurfaceView,
                       in commandBuffer: any MTLCommandBuffer) throws {
        try encode(scene, view: view, in: commandBuffer, surfaces: [:])
    }

    /// Encode one view's worth of the scene into an existing command buffer,
    /// binding each `.surface` run's render target from `surfaces` (MetalView,
    /// rulings `MV-C` item 2, `MV-D`): a surface run is drawn by the **image
    /// pipeline** — its quads are `MUIImage` records, masked, faded and
    /// composited premultiplied exactly as an image's — with its target as the
    /// texture. A run whose target has no texture in `surfaces` draws nothing
    /// (a renderer handed a headless `renderFrame` scene, `MV-H` item 5).
    /// `MetalWindowRenderer.finishFrame` passes its per-window table's
    /// textures, after the app's draws.
    public func encode(_ scene: Scene,
                       view: SurfaceView,
                       in commandBuffer: any MTLCommandBuffer,
                       surfaces: [SurfaceID: any MTLTexture]) throws {
        try encode(scene, view: view, in: commandBuffer, surfaces: surfaces, backdropState: nil)
    }

    /// ``encode(_:view:in:surfaces:)`` with the window's own backdrop state
    /// (`nil`: the renderer's default). **A scene with no backdrop record is
    /// encoded by the old single pass into `view`, byte for byte** (`BB-C`);
    /// one with backdrops renders into the state's frame target in segments
    /// and copies it to `view` (``encodeWithBackdrops``).
    func encode(_ scene: Scene,
                view: SurfaceView,
                in commandBuffer: any MTLCommandBuffer,
                surfaces: [SurfaceID: any MTLTexture],
                backdropState: BackdropFrameState?,
                atlasState: WindowTextureState? = nil,
                runs: [DrawRun]? = nil,
                degradesBackdrops: Bool = false) throws {
        activeTextures = atlasState ?? defaultTextureState
        defer { activeTextures = defaultTextureState }
        lastBackdropSplits = 0; lastBackdropBlurs = 0; lastBackdropPasses = 0
        lastGlassRecords = 0; lastGlassSharpCopies = 0
        lastFrameTargetCopies = 0; lastBackdropTexturesMade = 0; lastBackdropRegionTargets = 0
        lastGroupPasses = 0; lastGroupTexturesMade = 0; lastGroupAllocationFailures = 0
        lastFilterPasses = 0; lastFilteredGroups = 0; lastFilterAllocationFailures = 0
        lastMaskPasses = 0; lastMaskAllocationFailures = 0
        let state = backdropState ?? defaultBackdropState
        // **Offscreen groups first** (`GO-E`), post-order, each into its own pooled target; the parent's pass(es) then
        // sample them. The pool is the window's backdrop state, so a steady frame makes none.
        var groupTextures: [(any MTLTexture)?] = []
        let hasGroups = !scene.groupScenes.isEmpty
        defer {
            if hasGroups {
                for texture in heldGroupTextures { state.release(texture) }
                heldGroupTextures.removeAll(keepingCapacity: true)
                state.endFrame()
                lastGroupTexturesMade = state.texturesMade
            }
        }
        if hasGroups {
            state.beginFrame()
            _ = try prepareImageTextures(for: scene)
            groupTextures = try encodeGroups(of: scene, in: commandBuffer, surfaces: surfaces, state: state)
        }
        // `runs` (`NV-D`): one half of a split frame draws the runs it is given. The overlay half (`degradesBackdrops`) draws
        // every material and glass as its flat tint (`BB-I`): the pixels beneath it are a native view's, which cannot be
        // sampled, so it takes the single pass and leaves the frame state the base half made alone.
        var hasBackdropRuns = !scene.backdrops.isEmpty
        if hasBackdropRuns, let given = runs { hasBackdropRuns = given.contains { $0.kind == .backdrop } }
        let runs = runs ?? scene.drawList
        let wantsBackdrops = !scene.isEmpty && !degradesBackdrops && (hasBackdropRuns || routesEveryFrameThroughTheFrameTarget)
        // A projection, a rasterization rate map or a drawable of another
        // format cannot be copied texel for texel: the flat tint (`BB-I`).
        let copyable = view.rasterizationRateMap == nil
            && simd_equal(view.projection, matrix_identity_float4x4)
            && view.colorTexture.pixelFormat == Self.pixelFormat
        if wantsBackdrops, copyable,
           try encodeWithBackdrops(scene, view: view, in: commandBuffer, surfaces: surfaces, state: state,
                                   groupTextures: groupTextures, beginsFrame: !hasGroups, runs: runs) {
            return
        }
        if !wantsBackdrops, !degradesBackdrops { if hasGroups { state.releaseFrameTarget() } else { state.releaseAll() } }
        try encodeSinglePass(scene, view: view, in: commandBuffer, surfaces: surfaces, groupTextures: groupTextures,
                             runs: runs)
    }

    /// The old single pass into `view` (`BB-C`): clear, then one draw per run of the draw list. Also what an
    /// offscreen group's target is drawn by (`GO-E`; a group scene's own backdrops draw their flat tint, `BB-I`).
    private func encodeSinglePass(_ scene: Scene, view: SurfaceView, in commandBuffer: any MTLCommandBuffer,
                                  surfaces: [SurfaceID: any MTLTexture],
                                  groupTextures: [(any MTLTexture)?], isGroup: Bool = false,
                                  runs: [DrawRun]? = nil) throws {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = view.colorTexture
        // RESTRICTION: clearing per view means `encode` cannot be called twice
        // into one texture — the second call erases the first. Spec 3.2's claim
        // that a stereo backend is additive "without the renderer changing"
        // therefore holds only for a two-separate-textures layout. A
        // side-by-side single-texture, two-viewports layout would lose eye 0 to
        // eye 1's clear, and needs a load action the caller can choose.
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        // A nil map is a no-op; a stereo backend supplies a real one (spec 3.2).
        pass.rasterizationRateMap = view.rasterizationRateMap

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            throw RendererError.encoderUnavailable
        }
        defer { encoder.endEncoding() }

        // Before the empty-scene return, so a scene with no images releases
        // every cached texture too.
        // A group's scene reads the textures the root's `prepareImageTextures` already uploaded for the whole tree.
        let imageTextures = isGroup
            ? scene.textures.map { texture in
                guard let uploaded = activeTextures.imageTextures[ObjectIdentifier(texture)] else {
                    preconditionFailure("the root uploaded every texture a group samples")
                }
                return uploaded.gpu
            }
            : try prepareImageTextures(for: scene)

        guard !scene.isEmpty else { return }
        // **A scene with primitives and no draw list was never finalized.**
        // `finalize()` is what builds `drawList`, and the loop at the foot of
        // this method iterates it — so an unfinalized non-empty scene would
        // encode zero draw calls and paint nothing, silently. Before the draw
        // list existed a forgotten `finalize()` merely left the primitives
        // unsorted; now it is a blank frame, which is a far quieter failure
        // and a public entry point away (`Window` always goes through
        // `Frame.finalizedScene()`, so production cannot reach this).
        precondition(!scene.drawList.isEmpty,
                     "Renderer.encode: the scene holds primitives but its draw list is empty — call Scene.finalize() (or use Frame.finalizedScene()) before encoding, or this frame draws nothing at all.")

        encoder.setViewport(view.viewport)

        var viewport = MUISize(width: Float(view.viewport.width),
                               height: Float(view.viewport.height))
        // Passed through uninterpreted: the renderer never reads or composes it,
        // so a stereo backend's per-eye matrices work without a renderer change.
        var projection = view.projection

        let transformBuffer = try transformTable(for: scene)

        // **One draw per run, pipeline bound only when the kind changes.** This
        // is what makes a rect able to occlude text: before the draw list,
        // `encode` drew every rect and then every glyph regardless of `order`.
        // A run's `count` is always >= 1 (`Scene.finalize` never emits an empty
        // run), so `makeBuffer(bytes:length: 0)` is unreachable here.
        //
        // **Cost, unrecorded until now: `Array(scene.rects[...])` /
        // `Array(scene.glyphs[...])` below copy a fresh array per run.** Before
        // the draw list there were two slices a frame, full stop; now a scene
        // with N rows that alternate rect/glyph — the exact composition this
        // task exists to draw correctly — produces up to 2N runs and therefore
        // 2N array allocations plus 2N `MTLBuffer` allocations in
        // `encodeRects`/`encodeGlyphs`, scaling with how finely the two types
        // interleave in z-order rather than with primitive count. Spec §7.3
        // already names the mitigation: a z-order layout choice, not a change
        // here — the M5 node-graph editor keeps every wire beneath every node
        // body so the whole graph is two runs, and the same discipline (e.g. a
        // list painting all row backgrounds before all row text) keeps this
        // cheap for any caller that wants it to be. Not fixed here because it
        // is a real optimisation (slicing without copying, or batching by kind
        // with a per-instance kind tag) with its own design, not a comment's
        // worth of change.
        // A backdrop run in `runs` draws its flat tint here (`encodeRun`): the single pass is also what the overlay half of a
        // split frame takes (`NV-D`, divergence 1142).
        for run in runs ?? scene.drawList {
            try encodeRun(run, of: scene, into: encoder, imageTextures: imageTextures, surfaces: surfaces,
                          groupTextures: groupTextures,
                          viewport: &viewport, projection: &projection, transforms: transformBuffer)
        }
    }

    /// The group targets held until the frame ends (`GO-E`).
    private var heldGroupTextures: [any MTLTexture] = []

    /// Renders every group of `scene` (post-order: a group's own groups first) into pooled targets and returns the target
    /// of each of `scene.groups`, `nil` where it could not be allocated (`GO-E`). The target is the quad's device box;
    /// the scene inside keeps the parent's coordinates, and a **post-NDC translation** as the view's projection puts the
    /// box origin at the target's corner. That is exact because every fragment reads its position, clip and SDF from the
    /// interpolated pre-projection point (`pixelPosition`), never from `[[position]]` (stop condition 4 of the plan),
    /// and the projective clip stays linear in `w`.
    private func encodeGroups(of scene: Scene, in commandBuffer: any MTLCommandBuffer,
                              surfaces: [SurfaceID: any MTLTexture], state: BackdropFrameState) throws -> [(any MTLTexture)?] {
        var made: [(any MTLTexture)?] = []
        made.reserveCapacity(scene.groups.count)
        for (index, quad) in scene.groups.enumerated() {
            let child = scene.groupScenes[index]
            let width = Int(quad.bounds.size.width), height = Int(quad.bounds.size.height)
            guard width > 0, height > 0,
                  let target = state.acquire(device: device, width: width, height: height, failing: groupPoolFailsAllocation)
            else {
                lastGroupAllocationFailures += 1
                made.append(nil)
                continue
            }
            heldGroupTextures.append(target)
            let inner = try encodeGroups(of: child, in: commandBuffer, surfaces: surfaces, state: state)
            let w = Float(width), h = Float(height)
            let t = simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0),
                                            SIMD4(-2 * quad.bounds.origin.x / w, 2 * quad.bounds.origin.y / h, 0, 1)))
            let view = SurfaceView(colorTexture: target,
                                   viewport: MTLViewport(originX: 0, originY: 0, width: Double(width), height: Double(height),
                                                         znear: 0, zfar: 1),
                                   projection: t)
            try encodeSinglePass(child, view: view, in: commandBuffer, surfaces: surfaces, groupTextures: inner, isGroup: true)
            lastGroupPasses += 1
            if let mask = scene.groupMasks[index] {
                try applyMask(mask, to: target, view: view, in: commandBuffer, surfaces: surfaces, state: state)
            }
            let filter = scene.groupFilters[index]
            guard filter.kind != .none else {
                made.append(target)
                continue
            }
            // A filtered group (`GF-E`): the raw target goes back to the pool at once; the quad samples the result.
            lastFilteredGroups += 1
            let result = try filterGroup(target: target, filter: filter, in: commandBuffer, state: state)
            if let result, result !== target {
                heldGroupTextures.removeAll { $0 === target }
                state.release(target)
                heldGroupTextures.append(result)
                made.append(result)
            } else if let result {
                made.append(result)
            } else if filter.kind == .blur {
                lastFilterAllocationFailures += 1
                made.append(target)   // a blur that cannot filter draws the unfiltered target
            } else {
                lastFilterAllocationFailures += 1
                heldGroupTextures.removeAll { $0 === target }
                state.release(target)
                made.append(nil)      // a shadow that cannot filter draws nothing
            }
        }
        return made
    }

    /// A masked group's mask (`CM-A`): `mask` drawn into a scratch target of the group's size with the group's own
    /// projection, then one pass over `target` (loaded, not cleared) that multiplies it by the scratch's alpha with a
    /// destination-in blend through `group_tint_fragment` at tint (1, 1, 1, 1). The mask scene may hold rects, glyphs
    /// and images (a gradient text's mask is its glyph run, `TG-C`). The scratch goes back to the pool. When
    /// it cannot be allocated the group stays unmasked (`lastMaskAllocationFailures`): the bounding clip still cuts it.
    private func applyMask(_ mask: Scene, to target: any MTLTexture, view: SurfaceView, in commandBuffer: any MTLCommandBuffer,
                           surfaces: [SurfaceID: any MTLTexture], state: BackdropFrameState) throws {
        guard let scratch = state.acquire(device: device, width: target.width, height: target.height,
                                          failing: maskPoolFailsAllocation) else {
            lastMaskAllocationFailures += 1
            return
        }
        let maskView = SurfaceView(colorTexture: scratch, viewport: view.viewport, projection: view.projection)
        try encodeSinglePass(mask, view: maskView, in: commandBuffer, surfaces: surfaces, groupTextures: [], isGroup: true)
        let pipelines = try backdropPipelines()
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            state.release(scratch)
            throw RendererError.encoderUnavailable
        }
        var constants = GroupTintPass(src: SIMD4(0, 0, Int32(target.width), Int32(target.height)),
                                      tint: SIMD4<Float>(1, 1, 1, 1))
        encoder.setRenderPipelineState(pipelines.mask)
        encoder.setFragmentBytes(&constants, length: MemoryLayout<GroupTintPass>.size, index: 0)
        encoder.setFragmentTexture(scratch, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        state.release(scratch)
        lastMaskPasses += 1
    }

    /// The pass sequence of a filtered group (`GF-E`), over the whole `target` (the box was padded by more than
    /// three sigma of transparent pixels and is a whole multiple of 2^L on both sides, so clamping to the target
    /// equals zero extension and the quad's read lands on `BB-R`'s texel coordinate): L downsamples, a horizontal and
    /// a vertical Gaussian at sigma / 2^L when sigma is above 0, and for a shadow one tint pass. Returns the texture
    /// the quad samples (`target` itself when nothing ran), `nil` when a texture could not be allocated; every
    /// intermediate goes back to the pool.
    private func filterGroup(target: any MTLTexture, filter: Scene.GroupFilter, in commandBuffer: any MTLCommandBuffer,
                             state: BackdropFrameState) throws -> (any MTLTexture)? {
        let pipelines = try backdropPipelines()
        var held: [any MTLTexture] = []
        func give(back all: [any MTLTexture]) { for texture in all { state.release(texture) } }
        func run(_ pipeline: any MTLRenderPipelineState, source: any MTLTexture, sourceSize: (Int, Int),
                 target: any MTLTexture, constants bytes: UnsafeRawBufferPointer) throws {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                throw RendererError.encoderUnavailable
            }
            encoder.setRenderPipelineState(pipeline)
            if let base = bytes.baseAddress { encoder.setFragmentBytes(base, length: bytes.count, index: 0) }
            encoder.setFragmentTexture(source, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            lastFilterPasses += 1
        }
        func blurPass(_ pipeline: any MTLRenderPipelineState, source: any MTLTexture, size: (Int, Int),
                      target: any MTLTexture, sigma: Float, horizontal: Bool) throws {
            var constants = BackdropBlurPass(src: SIMD4(0, 0, Int32(size.0), Int32(size.1)), sigma: sigma,
                                             horizontal: horizontal ? 1 : 0)
            try withUnsafeBytes(of: &constants) {
                try run(pipeline, source: source, sourceSize: size, target: target, constants: $0)
            }
        }
        let sigma = max(filter.sigma, 0)
        let levels = sigma > 0 ? BackdropBlurReference.levels(sigma: sigma, maxLevel: Int(MUIBackdropBlurMaxLevel)) : 0
        var source = target
        var (w, h) = (target.width, target.height)
        for _ in 0..<levels {
            let (nw, nh) = ((w + 1) / 2, (h + 1) / 2)
            guard let level = state.acquire(device: device, width: nw, height: nh, failing: filterPoolFailsAllocation) else {
                give(back: held); return nil
            }
            held.append(level)
            try blurPass(pipelines.downsample, source: source, size: (w, h), target: level, sigma: 0, horizontal: false)
            source = level; (w, h) = (nw, nh)
        }
        if sigma > 0 {
            guard let scratch = state.acquire(device: device, width: w, height: h, failing: filterPoolFailsAllocation) else {
                give(back: held); return nil
            }
            held.append(scratch)
            guard let result = state.acquire(device: device, width: w, height: h, failing: filterPoolFailsAllocation) else {
                give(back: held); return nil
            }
            held.append(result)
            let levelSigma = sigma / Float(1 << levels)
            try blurPass(pipelines.gaussian, source: source, size: (w, h), target: scratch, sigma: levelSigma, horizontal: true)
            try blurPass(pipelines.gaussian, source: scratch, size: (w, h), target: result, sigma: levelSigma, horizontal: false)
            source = result
        }
        if filter.kind == .shadow {
            guard let tinted = state.acquire(device: device, width: w, height: h, failing: filterPoolFailsAllocation) else {
                give(back: held); return nil
            }
            var constants = GroupTintPass(src: SIMD4(0, 0, Int32(w), Int32(h)), tint: filter.tint)
            try withUnsafeBytes(of: &constants) {
                try run(pipelines.tint, source: source, sourceSize: (w, h), target: tinted, constants: $0)
            }
            give(back: held)
            return tinted
        }
        // A blur keeps the Gaussian's result; every other texture goes back (the raw target is the caller's).
        give(back: held.filter { $0 !== source })
        return source
    }

    /// The scene's transform table bound beside every pipeline's records
    /// (ruling GX-F): an empty table binds one zero record, which index 0 —
    /// the only index a scene with no transforms holds — never reads.
    private func transformTable(for scene: Scene) throws -> any MTLBuffer {
        let transformBuffer: any MTLBuffer
        if scene.transforms.isEmpty {
            transformBuffer = zeroTransformBuffer
        } else {
            guard let table = device.makeBuffer(bytes: scene.transforms,
                                                length: MemoryLayout<MUITransform>.stride * scene.transforms.count,
                                                options: .storageModeShared) else {
                throw RendererError.bufferAllocationFailed
            }
            transformBuffer = table
        }
        lastBoundTransformBuffer = transformBuffer
        return transformBuffer
    }

    /// One run of the draw list. A `.backdrop` run reaching here (the old
    /// path: no frame target) draws the flat tint (`BB-I`).
    private func encodeRun(_ run: DrawRun, of scene: Scene,
                           into encoder: any MTLRenderCommandEncoder,
                           imageTextures: [any MTLTexture],
                           surfaces: [SurfaceID: any MTLTexture],
                           groupTextures: [(any MTLTexture)?],
                           viewport: inout MUISize, projection: inout simd_float4x4,
                           transforms transformBuffer: any MTLBuffer) throws {
        switch run.kind {
        case .rect:
            try encodeRects(Array(scene.rects[run.start..<(run.start + run.count)]),
                            into: encoder, viewport: &viewport, projection: &projection,
                            transforms: transformBuffer)
        case .glyph:
            try encodeGlyphs(Array(scene.glyphs[run.start..<(run.start + run.count)]),
                             into: encoder, viewport: &viewport, projection: &projection,
                             transforms: transformBuffer)
        case .image:
            let images = Array(scene.images[run.start..<(run.start + run.count)])
            // One texture per run: `Scene.finalize` breaks a run where it changes.
            try encodeImages(images, texture: imageTextures[Int(images[0].texture)],
                             into: encoder, viewport: &viewport, projection: &projection,
                             transforms: transformBuffer)
        case .surface:
            let quads = Array(scene.surfaces[run.start..<(run.start + run.count)])
            // One target per run: `Scene.finalize` breaks a run where it
            // changes; each quad's `texture` indexes `surfaceTargets`.
            let target = scene.surfaceTargets[Int(quads[0].texture)]
            guard let texture = surfaces[target.id] else { return }
            try encodeImages(quads, texture: texture,
                             into: encoder, viewport: &viewport, projection: &projection,
                             transforms: transformBuffer)
        case .backdrop:
            try encodeRects(scene.backdrops[run.start..<(run.start + run.count)].flatMap(\.flatTintRects),
                            into: encoder, viewport: &viewport, projection: &projection,
                            transforms: transformBuffer)
        case .group:
            // One group a run (`Scene.finalize`): its target, or nothing when it could not be allocated (`GO-E`).
            let quads = Array(scene.groups[run.start..<(run.start + run.count)])
            guard Int(quads[0].texture) < groupTextures.count, let texture = groupTextures[Int(quads[0].texture)] else { return }
            try encodeImages(quads, texture: texture,
                             into: encoder, viewport: &viewport, projection: &projection,
                             transforms: transformBuffer)
        }
    }

    private func backdropPipelines() throws -> BackdropPipelines {
        if let backdropPipelinesCache { return backdropPipelinesCache }
        let made = try BackdropPipelines(device: device, library: library)
        backdropPipelinesCache = made
        return made
    }

    /// The scene rendered into `state`'s frame target in segments, then copied
    /// to `view` (`BB-C`). Segment 0 clears transparent and draws up to the
    /// first backdrop run; at each `.backdrop` run the pass ends, every record
    /// of the run is blurred from the frame target (`BB-D`), and a new segment
    /// (`loadAction .load`) draws the run's quads and what follows. Returns
    /// `false`, having encoded nothing, when the frame target cannot be made
    /// (the caller draws the old path with flat tints, `BB-I`).
    private func encodeWithBackdrops(_ scene: Scene, view: SurfaceView,
                                     in commandBuffer: any MTLCommandBuffer,
                                     surfaces: [SurfaceID: any MTLTexture],
                                     state: BackdropFrameState,
                                     groupTextures: [(any MTLTexture)?], beginsFrame: Bool,
                                     runs: [DrawRun]? = nil) throws -> Bool {
        let runs = runs ?? scene.drawList
        precondition(!scene.drawList.isEmpty,
                     "Renderer.encode: the scene holds primitives but its draw list is empty — call Scene.finalize() (or use Frame.finalizedScene()) before encoding, or this frame draws nothing at all.")
        let pipelines = try backdropPipelines()
        let imageTextures = try prepareImageTextures(for: scene)
        let width = view.colorTexture.width, height = view.colorTexture.height
        if beginsFrame { state.beginFrame() }
        if let regions = regionTargetPlan(scene, runs: runs, width: width, height: height),
           let done = try encodeWithRegionTargets(scene, view: view, in: commandBuffer, surfaces: surfaces, state: state,
                                                  groupTextures: groupTextures, pipelines: pipelines,
                                                  imageTextures: imageTextures, regions: regions,
                                                  width: width, height: height, runs: runs), done {
            // A frame that drew into region targets holds no frame target: the one a previous frame made is dropped.
            state.releaseFrameTarget()
            if beginsFrame { state.endFrame() }
            lastBackdropTexturesMade = state.texturesMade
            return true
        }
        guard let frame = state.frameTarget(device: device, width: width, height: height) else {
            lastBackdropTexturesMade = state.texturesMade
            return false
        }
        func segment(load: MTLLoadAction) throws -> any MTLRenderCommandEncoder {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = frame
            pass.colorAttachments[0].loadAction = load
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                throw RendererError.encoderUnavailable
            }
            encoder.setViewport(view.viewport)
            return encoder
        }
        var viewport = MUISize(width: Float(view.viewport.width), height: Float(view.viewport.height))
        var projection = view.projection
        let transformBuffer = try transformTable(for: scene)

        var encoder = try segment(load: .clear)
        for run in runs {
            guard run.kind == .backdrop else {
                try encodeRun(run, of: scene, into: encoder, imageTextures: imageTextures, surfaces: surfaces,
                              groupTextures: groupTextures,
                              viewport: &viewport, projection: &projection, transforms: transformBuffer)
                continue
            }
            encoder.endEncoding()
            lastBackdropSplits += 1
            // Every record of the run reads the frame as it stands at the split
            // (a run holds no two overlapping records, `BB-E`).
            var blurred: [(texture: (any MTLTexture)?, draw: SIMD4<Float>)] = []
            var sharps: [(any MTLTexture)?] = []
            for index in run.start..<(run.start + run.count) {
                blurred.append(try blur(record: index, of: scene, from: frame, width: width, height: height,
                                        commandBuffer: commandBuffer, pipelines: pipelines, state: state))
                // A glass with the lens on also reads the frame unblurred (`LG-D`): a copy of its
                // region, since the frame is the pass's own render target.
                let record = scene.backdrops[index]
                if record.isGlass { lastGlassRecords += 1 }
                sharps.append(record.isGlass && record.glassFlags & 2 != 0 && blurred[blurred.count - 1].texture != nil
                              ? try sharpCopy(record: index, of: scene, from: frame, width: width, height: height,
                                              commandBuffer: commandBuffer, state: state)
                              : nil)
            }
            encoder = try segment(load: .load)
            for (k, index) in (run.start..<(run.start + run.count)).enumerated() {
                try encodeBackdrop(scene.backdrops[index], blurred: blurred[k].texture, sharp: sharps[k],
                                   draw: blurred[k].draw,
                                   into: encoder, viewport: &viewport, projection: &projection,
                                   transforms: transformBuffer, pipelines: pipelines)
                if let texture = blurred[k].texture { state.release(texture) }
                if let texture = sharps[k] { state.release(texture) }
            }
        }
        encoder.endEncoding()

        // The copy draw: `view` is never sampled and stays framebuffer-only.
        let copy = MTLRenderPassDescriptor()
        copy.colorAttachments[0].texture = view.colorTexture
        copy.colorAttachments[0].loadAction = .dontCare
        copy.colorAttachments[0].storeAction = .store
        guard let copyEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: copy) else {
            throw RendererError.encoderUnavailable
        }
        copyEncoder.setRenderPipelineState(pipelines.copy)
        copyEncoder.setFragmentTexture(frame, index: 0)
        copyEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        copyEncoder.endEncoding()
        lastFrameTargetCopies = 1

        if beginsFrame { state.endFrame() }
        lastBackdropTexturesMade = state.texturesMade
        return true
    }

    /// The most backdrop runs a frame may have and still draw into region-sized targets (`BB-U`): each run's region
    /// target is drawn once per segment before it, so the encode cost grows with the runs.
    static let regionTargetRunLimit = 4
    /// A frame takes region targets only when its regions together cover at most `1 / regionTargetAreaDivisor` of
    /// the frame (`BB-U`): past that the full-size frame target costs about what the regions do, and draws once.
    static let regionTargetAreaDivisor = 4

    /// The device-pixel region of each backdrop record that has one, when the frame qualifies for region targets
    /// (`BB-U`): few backdrop runs, regions that together are a small part of the frame, a drawable-sized projection
    /// handled by the caller. `nil` takes the frame target (`BB-C`).
    private func regionTargetPlan(_ scene: Scene, runs drawList: [DrawRun], width: Int, height: Int) -> [Int: Scene.BackdropRegion]? {
        guard !backdropRegionTargetsDisabled, !routesEveryFrameThroughTheFrameTarget else { return nil }
        var runs = 0, area = 0
        var regions: [Int: Scene.BackdropRegion] = [:]
        for run in drawList where run.kind == .backdrop {
            runs += 1
            for index in run.start..<(run.start + run.count) {
                if let region = scene.backdropRegion(index, target: (width, height)) {
                    regions[index] = region
                    area += region.width * region.height
                }
            }
        }
        guard runs > 0, runs <= Self.regionTargetRunLimit, !regions.isEmpty,
              area * Self.regionTargetAreaDivisor <= width * height else { return nil }
        return regions
    }

    /// The scene drawn straight into `view`, with each backdrop record's region also drawn, translated, into its own
    /// region-sized target that the blur and the lens read (`BB-U`): the memory of a full-size frame target and its
    /// copy to the drawable become the memory of the regions. Phase `k` draws what lies between backdrop run `k - 1`
    /// and run `k` (and run `k - 1`'s quads) into the drawable and into the region targets of runs `k...`, so a
    /// region target holds exactly what the frame held at its run's split. Returns `nil`, having encoded nothing,
    /// when a region target cannot be made (the caller takes the frame target).
    private func encodeWithRegionTargets(_ scene: Scene, view: SurfaceView, in commandBuffer: any MTLCommandBuffer,
                                         surfaces: [SurfaceID: any MTLTexture], state: BackdropFrameState,
                                         groupTextures: [(any MTLTexture)?], pipelines: BackdropPipelines,
                                         imageTextures: [any MTLTexture], regions: [Int: Scene.BackdropRegion],
                                         width: Int, height: Int, runs: [DrawRun]) throws -> Bool? {
        var targets: [Int: any MTLTexture] = [:]
        for (index, region) in regions.sorted(by: { $0.key < $1.key }) {
            guard let texture = state.acquire(device: device, width: region.width, height: region.height,
                                              failing: backdropPoolFailsAllocation) else {
                for texture in targets.values { state.release(texture) }
                return nil
            }
            targets[index] = texture
        }
        let drawList = runs
        let backdropRuns = drawList.indices.filter { drawList[$0].kind == .backdrop }
        var viewport = MUISize(width: Float(view.viewport.width), height: Float(view.viewport.height))
        var projection = view.projection
        let transformBuffer = try transformTable(for: scene)

        func open(_ texture: any MTLTexture, load: MTLLoadAction, origin: (x: Int, y: Int)) throws -> any MTLRenderCommandEncoder {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = load
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                throw RendererError.encoderUnavailable
            }
            // A region target is the frame shifted by its origin: the viewport moves, every draw stays in frame
            // coordinates, and the texture's bounds cut what falls outside.
            var port = view.viewport
            port.originX -= Double(origin.x)
            port.originY -= Double(origin.y)
            encoder.setViewport(port)
            return encoder
        }

        var previous: [(index: Int, blurred: (any MTLTexture)?, sharp: (any MTLTexture)?, draw: SIMD4<Float>)] = []
        var cursor = 0
        for phase in 0...backdropRuns.count {
            let end = phase < backdropRuns.count ? backdropRuns[phase] : drawList.count
            func encodePhase(into encoder: any MTLRenderCommandEncoder) throws {
                for item in previous {
                    try encodeBackdrop(scene.backdrops[item.index], blurred: item.blurred, sharp: item.sharp, draw: item.draw,
                                       into: encoder, viewport: &viewport, projection: &projection,
                                       transforms: transformBuffer, pipelines: pipelines)
                }
                for d in cursor..<end {
                    try encodeRun(drawList[d], of: scene, into: encoder, imageTextures: imageTextures, surfaces: surfaces,
                                  groupTextures: groupTextures,
                                  viewport: &viewport, projection: &projection, transforms: transformBuffer)
                }
            }
            let drawable = try open(view.colorTexture, load: phase == 0 ? .clear : .load, origin: (0, 0))
            try encodePhase(into: drawable)
            drawable.endEncoding()
            // The regions of the runs still to come: what they will blur is what this phase drew under them.
            for run in backdropRuns[phase...] {
                for index in drawList[run].start..<(drawList[run].start + drawList[run].count) {
                    guard let texture = targets[index], let region = regions[index] else { continue }
                    let encoder = try open(texture, load: phase == 0 ? .clear : .load, origin: (region.x, region.y))
                    try encodePhase(into: encoder)
                    encoder.endEncoding()
                }
            }
            for item in previous {
                if let texture = item.blurred { state.release(texture) }
                if let texture = targets[item.index] { state.release(texture) }
            }
            previous.removeAll(keepingCapacity: true)
            guard phase < backdropRuns.count else { break }
            lastBackdropSplits += 1
            let run = drawList[backdropRuns[phase]]
            for index in run.start..<(run.start + run.count) {
                let blurred = try blur(record: index, of: scene, from: view.colorTexture, width: width, height: height,
                                       regionTexture: targets[index], commandBuffer: commandBuffer, pipelines: pipelines,
                                       state: state)
                let record = scene.backdrops[index]
                if record.isGlass { lastGlassRecords += 1 }
                // The lens reads the region unblurred: the region target itself, which no later pass writes.
                let sharp = record.isGlass && record.glassFlags & 2 != 0 && blurred.texture != nil ? targets[index] : nil
                previous.append((index, blurred.texture, sharp, blurred.draw))
            }
            cursor = backdropRuns[phase] + 1
        }
        lastBackdropRegionTargets = regions.count
        return true
    }

    /// Blurs backdrop `index`'s region of `frame` into a pool texture
    /// (`BB-D`): `L` downsamples, then a horizontal and a vertical Gaussian at
    /// level `L`. The texture and the quad's `(origin, uvScale)` constant
    /// (`BB-R`), or `nil` and a zero constant when the region is empty or a
    /// texture cannot be allocated (the quad then draws its flat tint).
    private func blur(record index: Int, of scene: Scene, from frame: any MTLTexture, width: Int, height: Int,
                      regionTexture: (any MTLTexture)? = nil,
                      commandBuffer: any MTLCommandBuffer, pipelines: BackdropPipelines,
                      state: BackdropFrameState) throws -> (texture: (any MTLTexture)?, draw: SIMD4<Float>) {
        let none: (texture: (any MTLTexture)?, draw: SIMD4<Float>) = (nil, .zero)
        guard let region = scene.backdropRegion(index, target: (width, height)) else { return none }
        let sigma = scene.backdrops[index].sigma
        let levels = BackdropBlurReference.levels(sigma: sigma, maxLevel: Int(MUIBackdropBlurMaxLevel))

        var held: [any MTLTexture] = []
        func give(back all: [any MTLTexture]) { for texture in all { state.release(texture) } }
        func run(_ pipeline: any MTLRenderPipelineState, source: any MTLTexture, sourceOrigin: (Int, Int),
                 sourceSize: (Int, Int), target: any MTLTexture, sigma: Float, horizontal: Bool) throws {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                throw RendererError.encoderUnavailable
            }
            var constants = BackdropBlurPass(
                src: SIMD4(Int32(sourceOrigin.0), Int32(sourceOrigin.1), Int32(sourceSize.0), Int32(sourceSize.1)),
                sigma: sigma, horizontal: horizontal ? 1 : 0)
            encoder.setRenderPipelineState(pipeline)
            // The shader's struct is 32 bytes (an `int4` aligns it); the Swift value is 24 plus 8 of padding, so the bytes go through
            // a zeroed buffer of the stride rather than a read past the local (Address Sanitizer, record 292).
            withUnsafeTemporaryAllocation(byteCount: MemoryLayout<BackdropBlurPass>.stride, alignment: MemoryLayout<BackdropBlurPass>.alignment) { buffer in
                buffer.initializeMemory(as: UInt8.self, repeating: 0)
                withUnsafeBytes(of: &constants) { UnsafeMutableRawBufferPointer(buffer).copyMemory(from: $0) }
                if let base = buffer.baseAddress { encoder.setFragmentBytes(base, length: buffer.count, index: 0) }
            }
            encoder.setFragmentTexture(source, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            lastBackdropPasses += 1
        }

        // A region target holds just the region, so the first pass reads it from its own origin (`BB-U`).
        var source = regionTexture ?? frame
        var origin = regionTexture == nil ? (region.x, region.y) : (0, 0)
        var (w, h) = (region.width, region.height)
        for _ in 0..<levels {
            let (nw, nh) = ((w + 1) / 2, (h + 1) / 2)
            guard let level = state.acquire(device: device, width: nw, height: nh, failing: backdropPoolFailsAllocation) else {
                give(back: held); return none
            }
            held.append(level)
            try run(pipelines.downsample, source: source, sourceOrigin: origin, sourceSize: (w, h),
                    target: level, sigma: 0, horizontal: false)
            source = level; origin = (0, 0); (w, h) = (nw, nh)
        }
        guard let scratch = state.acquire(device: device, width: w, height: h, failing: backdropPoolFailsAllocation) else {
            give(back: held); return none
        }
        held.append(scratch)
        guard let result = state.acquire(device: device, width: w, height: h, failing: backdropPoolFailsAllocation) else {
            give(back: held); return none
        }
        let levelSigma = sigma / Float(1 << levels)
        try run(pipelines.gaussian, source: source, sourceOrigin: origin, sourceSize: (w, h),
                target: scratch, sigma: levelSigma, horizontal: true)
        try run(pipelines.gaussian, source: scratch, sourceOrigin: (0, 0), sourceSize: (w, h),
                target: result, sigma: levelSigma, horizontal: false)
        give(back: held)
        lastBackdropBlurs += 1
        let scale = Float(1 << levels)
        return (result, SIMD4(Float(region.x), Float(region.y), 1 / (Float(w) * scale), 1 / (Float(h) * scale)))
    }

    /// One backdrop quad: the blurred pipeline with its texture and
    /// constants, or the flat one when `blurred` is `nil`. The record travels
    /// by `setVertexBytes`/`setFragmentBytes` (96 bytes), so no alignment of a
    /// shared buffer's offset is assumed.
    private func encodeBackdrop(_ record: MUIBackdrop, blurred: (any MTLTexture)?, sharp: (any MTLTexture)?,
                                draw: SIMD4<Float>,
                                into encoder: any MTLRenderCommandEncoder,
                                viewport: inout MUISize, projection: inout simd_float4x4,
                                transforms: any MTLBuffer, pipelines: BackdropPipelines) throws {
        // A blob that cannot blur draws one flat rect per member (`BB-I`, `LG-L`).
        if blurred == nil, record.glassMemberCount > 1 {
            try encodeRects(record.flatTintRects, into: encoder, viewport: &viewport, projection: &projection,
                            transforms: transforms)
            return
        }
        var record = record
        var draw = draw
        record.glassFlags = Renderer.glassFlags(record.glassFlags, haveSharpCopy: sharp != nil)
        encoder.setRenderPipelineState(blurred == nil ? pipelines.flat : pipelines.blurred)
        encoder.setVertexBuffer(unitVertexBuffer, offset: 0, index: Int(MUIRectBufferVertices.rawValue))
        encoder.setVertexBytes(&record, length: MemoryLayout<MUIBackdrop>.stride, index: Int(MUIRectBufferRects.rawValue))
        encoder.setVertexBytes(&viewport, length: MemoryLayout<MUISize>.stride, index: Int(MUIRectBufferViewport.rawValue))
        encoder.setVertexBytes(&projection, length: MemoryLayout<simd_float4x4>.stride, index: Int(MUIRectBufferProjection.rawValue))
        encoder.setFragmentBytes(&record, length: MemoryLayout<MUIBackdrop>.stride, index: Int(MUIRectBufferRects.rawValue))
        encoder.setVertexBuffer(transforms, offset: 0, index: Int(MUIRectBufferTransforms.rawValue))
        encoder.setFragmentBuffer(transforms, offset: 0, index: Int(MUIRectBufferTransforms.rawValue))
        if let blurred {
            encoder.setFragmentBytes(&draw, length: MemoryLayout<SIMD4<Float>>.stride, index: BackdropPipelines.drawConstantsIndex)
            encoder.setFragmentTexture(blurred, index: 0)
            // The sharp region the lens reads; a record that does not read it gets the blurred texture
            // (a texture must be bound; the flags above already dropped the lens, `LG-W`).
            encoder.setFragmentTexture(sharp ?? blurred, index: 1)
        }
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1)
    }

    /// The flags a glass draws with (`LG-W`): the lens and rim bit (bit 1) is cleared when the lens has no sharp
    /// copy to read, so the record degrades to the plain material look by name rather than reading the
    /// downsampled blurred texture at the wrong scale. A material (bit 0 clear) is untouched.
    static func glassFlags(_ flags: MUIUInt, haveSharpCopy: Bool) -> MUIUInt {
        (flags & 1 != 0 && !haveSharpCopy) ? flags & ~2 : flags
    }

    /// A copy of backdrop `index`'s region of `frame` into a pool texture, unblurred (`LG-D`): what the
    /// lens of a glass reads, since sampling the pass's own render target is undefined. `nil` when
    /// the region is empty or no texture can be had (the lens then reads the blur).
    private func sharpCopy(record index: Int, of scene: Scene, from frame: any MTLTexture, width: Int, height: Int,
                           commandBuffer: any MTLCommandBuffer, state: BackdropFrameState) throws -> (any MTLTexture)? {
        guard let region = scene.backdropRegion(index, target: (width, height)),
              let copy = state.acquire(device: device, width: region.width, height: region.height,
                                       failing: backdropPoolFailsAllocation || glassSharpCopyFailsAllocation) else { return nil }
        guard let blit = commandBuffer.makeBlitCommandEncoder() else {
            state.release(copy)
            throw RendererError.encoderUnavailable
        }
        blit.copy(from: frame, sourceSlice: 0, sourceLevel: 0,
                  sourceOrigin: MTLOrigin(x: region.x, y: region.y, z: 0),
                  sourceSize: MTLSize(width: region.width, height: region.height, depth: 1),
                  to: copy, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        lastGlassSharpCopies += 1
        return copy
    }

    private func encodeRects(_ rects: [MUIRect],
                             into encoder: any MTLRenderCommandEncoder,
                             viewport: inout MUISize,
                             projection: inout simd_float4x4,
                             transforms: any MTLBuffer) throws {
        // `Scene.finalize` starts a run at every change of the continuous kind, so the first rect names the run's.
        let continuous = rects.first.map { $0.shapeKind == PrimitiveShape.continuousRoundedRectangle.rawValue } ?? false
        encoder.setRenderPipelineState(continuous ? continuousRectPipeline : rectPipeline)

        // The rect array goes through an `MTLBuffer`, not `setVertexBytes`.
        //
        // **The M0 note this replaces was wrong in both of its numbers, and the
        // correction is the useful part.** It said `setVertexBytes` copies into
        // a 4 KB inline buffer, so "anything past roughly 39 rects is silently
        // truncated — the draw would read garbage rather than fail". Measured on
        // this hardware, with the mutation applied and the count swept: **314
        // rects (32,656 bytes) render correctly and 315 (32,760) abort the
        // process** with a Metal API-validation failure. So the ceiling is an
        // order of magnitude higher than 4 KB, and crossing it is a SIGABRT, not
        // a silent short read. Nothing in the repo had ever run the sweep.
        //
        // Both halves still argue for the buffer: the ceiling is real, it is
        // device-dependent rather than a documented constant, and 315 rects is
        // an ordinary list. The consequence of the correction is that a guard
        // *below* the ceiling proves nothing — `manyRectsAllReachTheGPU` draws
        // 400 for exactly that reason.
        //
        // A fresh buffer per encode rather than one retained and reused: the GPU
        // reads a buffer for as long as its command buffer is in flight, so a
        // reused one would need a ring and a fence to avoid overwriting the
        // frame still being drawn. `MTLCommandBuffer` retains what is bound to
        // it, so this one lives exactly as long as it is read. Pooling is an
        // optimisation for whoever measures the allocation, not a correctness
        // fix.
        let rectsLength = MemoryLayout<MUIRect>.stride * rects.count
        guard let rectBuffer = device.makeBuffer(bytes: rects,
                                                 length: rectsLength,
                                                 options: .storageModeShared) else {
            throw RendererError.bufferAllocationFailed
        }

        encoder.setVertexBuffer(unitVertexBuffer, offset: 0,
                                index: Int(MUIRectBufferVertices.rawValue))
        encoder.setVertexBuffer(rectBuffer, offset: 0,
                                index: Int(MUIRectBufferRects.rawValue))
        encoder.setVertexBytes(&viewport, length: MemoryLayout<MUISize>.stride,
                               index: Int(MUIRectBufferViewport.rawValue))
        encoder.setVertexBytes(&projection, length: MemoryLayout<simd_float4x4>.stride,
                               index: Int(MUIRectBufferProjection.rawValue))
        encoder.setFragmentBuffer(rectBuffer, offset: 0,
                                  index: Int(MUIRectBufferRects.rawValue))
        encoder.setVertexBuffer(transforms, offset: 0, index: Int(MUIRectBufferTransforms.rawValue))
        encoder.setFragmentBuffer(transforms, offset: 0, index: Int(MUIRectBufferTransforms.rawValue))

        encoder.drawPrimitives(type: .triangleStrip,
                               vertexStart: 0,
                               vertexCount: 4,
                               instanceCount: rects.count)
    }

    /// Encodes the glyph sprites. **Silently draws nothing when no atlas has
    /// been uploaded**, which is the one branch here that cannot raise an error:
    /// the texture is per-renderer state rather than per-scene data, so a caller
    /// that forgot ``upload(_:)`` has produced a scene the renderer cannot draw
    /// but that is not itself malformed. It is not a throw because that would
    /// make the *first* frame of a window with text fail outright if the paint
    /// pass emitted glyphs before the atlas reached the renderer, and blank text
    /// for one frame is recoverable where a thrown frame is not.
    private func encodeGlyphs(_ glyphs: [MUIGlyph],
                              into encoder: any MTLRenderCommandEncoder,
                              viewport: inout MUISize,
                              projection: inout simd_float4x4,
                              transforms: any MTLBuffer) throws {
        guard let atlasTexture = activeTextures.texture else { return }

        encoder.setRenderPipelineState(glyphPipeline)

        // A fresh buffer per encode, for the reason spelled out above.
        let glyphsLength = MemoryLayout<MUIGlyph>.stride * glyphs.count
        guard let glyphBuffer = device.makeBuffer(bytes: glyphs,
                                                  length: glyphsLength,
                                                  options: .storageModeShared) else {
            throw RendererError.bufferAllocationFailed
        }

        encoder.setVertexBuffer(unitVertexBuffer, offset: 0,
                                index: Int(MUIGlyphBufferVertices.rawValue))
        encoder.setVertexBuffer(glyphBuffer, offset: 0,
                                index: Int(MUIGlyphBufferGlyphs.rawValue))
        encoder.setVertexBytes(&viewport, length: MemoryLayout<MUISize>.stride,
                               index: Int(MUIGlyphBufferViewport.rawValue))
        encoder.setVertexBytes(&projection, length: MemoryLayout<simd_float4x4>.stride,
                               index: Int(MUIGlyphBufferProjection.rawValue))
        encoder.setFragmentBuffer(glyphBuffer, offset: 0,
                                  index: Int(MUIGlyphBufferGlyphs.rawValue))
        encoder.setVertexBuffer(transforms, offset: 0, index: Int(MUIGlyphBufferTransforms.rawValue))
        encoder.setFragmentBuffer(transforms, offset: 0, index: Int(MUIGlyphBufferTransforms.rawValue))
        encoder.setFragmentTexture(atlasTexture,
                                   index: Int(MUIGlyphTextureAtlas.rawValue))
        // From here the GPU may read this texture at any time until the command
        // buffer completes, and nothing waits for that. See
        // ``WindowTextureState/wasEncoded``.
        activeTextures.wasEncoded = true

        encoder.drawPrimitives(type: .triangleStrip,
                               vertexStart: 0,
                               vertexCount: 4,
                               instanceCount: glyphs.count)
    }

    /// Draws the glyphs `drawText` recorded this frame (`DT-A`, `DT-B`): one render pass per surface that
    /// recorded text, MetalUI's own, load action `.load` over what the app drew, store `.store`, the existing
    /// glyph pipeline over the sink's sprites at the target's own size, an identity projection. Encodes into
    /// `commandBuffer` and **never commits, enqueues or waits** (`MV-F`). The atlas must already be uploaded
    /// (`upload(_:)`, after the surface draws); with none uploaded nothing is drawn, as ``encodeGlyphs``.
    package func encodeSurfaceText(_ sink: SurfaceTextSink?, targets: [SurfaceID: any MTLTexture],
                                   atlasState: WindowTextureState? = nil,
                                   in commandBuffer: any MTLCommandBuffer) throws {
        lastSurfaceTextPasses = 0
        activeTextures = atlasState ?? defaultTextureState
        defer { activeTextures = defaultTextureState }
        guard let sink, activeTextures.texture != nil else { return }
        for batch in sink.batches {
            guard let target = targets[batch.target], !batch.range.isEmpty else { continue }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .load
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
                throw RendererError.encoderUnavailable
            }
            defer { encoder.endEncoding() }
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(target.width),
                                            height: Double(target.height), znear: 0, zfar: 1))
            var viewport = MUISize(width: Float(target.width), height: Float(target.height))
            var projection = matrix_identity_float4x4
            try encodeGlyphs(Array(sink.glyphs[batch.range]), into: encoder, viewport: &viewport,
                             projection: &projection, transforms: zeroTransformBuffer)
            lastSurfaceTextPasses += 1
        }
    }

    /// The GPU texture for each of `scene.textures`, in order, uploading the
    /// ones not cached and releasing every cached one the scene does not
    /// reference (see ``WindowTextureState/imageTextures``).
    private func prepareImageTextures(for scene: Scene) throws -> [any MTLTexture] {
        var kept: [ObjectIdentifier: (source: ImageTexture, gpu: any MTLTexture)] = [:]
        var result: [any MTLTexture] = []
        result.reserveCapacity(scene.textures.count)
        // A group's scenes sample textures of their own: they are part of this frame's set, so none is released
        // while a nested scene still names it (`GO-E`). Only the root's list is returned.
        var pending = scene.textures.map { (source: $0, forRoot: true) }
        var stack = scene.groupScenes + scene.groupMasks.compactMap { $0 }
        while let nested = stack.popLast() {
            pending.append(contentsOf: nested.textures.map { (source: $0, forRoot: false) })
            stack.append(contentsOf: nested.groupScenes)
            stack.append(contentsOf: nested.groupMasks.compactMap { $0 })
        }
        for (source, forRoot) in pending {
            let key = ObjectIdentifier(source)
            if let cached = activeTextures.imageTextures[key] ?? kept[key] {
                kept[key] = cached
                if forRoot { result.append(cached.gpu) }
                continue
            }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: source.width, height: source.height, mipmapped: false)
            descriptor.usage = .shaderRead
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else {
                throw RendererError.bufferAllocationFailed
            }
            source.pixels.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }   // an empty image has nothing to upload
                texture.replace(region: MTLRegionMake2D(0, 0, source.width, source.height),
                                mipmapLevel: 0, withBytes: base,
                                bytesPerRow: source.width * 4)
            }
            imageTextureUploadCount += 1
            kept[key] = (source, texture)
            if forRoot { result.append(texture) }
        }
        activeTextures.imageTextures = kept
        return result
    }

    private func encodeImages(_ images: [MUIImage],
                              texture: any MTLTexture,
                              into encoder: any MTLRenderCommandEncoder,
                              viewport: inout MUISize,
                              projection: inout simd_float4x4,
                              transforms: any MTLBuffer) throws {
        encoder.setRenderPipelineState(imagePipeline)
        // A fresh buffer per encode, for the reason `encodeRects` spells out.
        guard let buffer = device.makeBuffer(bytes: images,
                                             length: MemoryLayout<MUIImage>.stride * images.count,
                                             options: .storageModeShared) else {
            throw RendererError.bufferAllocationFailed
        }
        encoder.setVertexBuffer(unitVertexBuffer, offset: 0,
                                index: Int(MUIImageBufferVertices.rawValue))
        encoder.setVertexBuffer(buffer, offset: 0, index: Int(MUIImageBufferImages.rawValue))
        encoder.setVertexBytes(&viewport, length: MemoryLayout<MUISize>.stride,
                               index: Int(MUIImageBufferViewport.rawValue))
        encoder.setVertexBytes(&projection, length: MemoryLayout<simd_float4x4>.stride,
                               index: Int(MUIImageBufferProjection.rawValue))
        encoder.setFragmentBuffer(buffer, offset: 0, index: Int(MUIImageBufferImages.rawValue))
        encoder.setVertexBuffer(transforms, offset: 0, index: Int(MUIImageBufferTransforms.rawValue))
        encoder.setFragmentBuffer(transforms, offset: 0, index: Int(MUIImageBufferTransforms.rawValue))
        encoder.setFragmentTexture(texture, index: Int(MUIImageTextureImage.rawValue))
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                               instanceCount: images.count)
    }

    /// Brings the GPU's copy of `atlas` up to date, and clears the atlas's dirty
    /// rect because this is the consumer it exists for.
    ///
    /// **Must run before ``encode(_:view:in:)`` of any scene whose `AtlasSlot`s
    /// came from a newly packed glyph**, and it is the caller's job to sequence
    /// that: the renderer cannot tell a slot it has uploaded from one it has
    /// not. The `GlyphAtlas` is the authority on which pixels changed, and it
    /// tracks that across an arbitrary number of `slot(for:)` calls, so uploading
    /// once per frame after scene construction is the intended shape.
    ///
    /// Two cases, and the second is the one that is easy to get wrong:
    ///
    /// - **The texture already matches the atlas's dimensions.** Only
    ///   each of `dirtyRects` is copied; empty means nothing was written and the call is
    ///   a no-op.
    /// - **There is no texture, or it is the wrong size.** A fresh
    ///   `MTLTexture`'s contents are undefined, so the *whole* atlas is copied,
    ///   `dirtyRect` notwithstanding — every previously packed glyph is clean
    ///   from the atlas's point of view and absent from the GPU's. A dirty-rect
    ///   upload here would leave every earlier glyph blank, which is the
    ///   intermittent-blank-run failure spec 4.2 names and nothing in this repo
    ///   can see.
    public func upload(_ atlas: GlyphAtlas) { upload(atlas, into: defaultTextureState) }

    /// ``upload(_:)`` into `state`, the GPU copy of one window's atlas (`PW-A`): each window's
    /// `MetalWindowRenderer` owns one, so two windows sharing this renderer never overwrite the texture
    /// the other samples.
    package func upload(_ atlas: GlyphAtlas, into state: WindowTextureState) {
        uploadCalls += 1
        let existing = state.texture
        let sizeChanged = existing.map { $0.width != atlas.width || $0.height != atlas.height } ?? true
        // **A texture that has been encoded is immutable from here on.** See
        // ``WindowTextureState/wasEncoded``: writing into it would race the in-flight
        // frame that bound it. Note the `dirtyRect != nil` conjunct — without
        // it, a steady-state frame with nothing to upload would allocate a whole
        // atlas every time, which is the churn this formulation avoids.
        let wouldMutateAnEncodedTexture = state.wasEncoded
            && !atlas.dirtyRects.isEmpty
        let needsFullUpload = sizeChanged || wouldMutateAnEncodedTexture

        let texture: any MTLTexture
        if needsFullUpload {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Self.atlasPixelFormat,
                width: atlas.width, height: atlas.height, mipmapped: false)
            descriptor.usage = .shaderRead
            descriptor.storageMode = .shared
            guard let made = device.makeTexture(descriptor: descriptor) else {
                // Nothing to recover to: leaving the previous texture bound
                // would paint the wrong glyphs from a stale atlas, and there is
                // no smaller correct answer than "no text this frame".
                state.texture = nil
                state.wasEncoded = false
                return
            }
            texture = made
            // Never bound; safe to write for exactly as long as that holds.
            state.wasEncoded = false
        } else if let existing {
            texture = existing
        } else {
            preconditionFailure("a texture of the atlas\'s size is kept when no full upload is needed")
        }

        // One region per dirty rect (`RG-H`); a new or resized texture takes the whole atlas.
        let regions: [(x: Int, y: Int, width: Int, height: Int)]
        if needsFullUpload {
            regions = [(0, 0, atlas.width, atlas.height)]
        } else if !atlas.dirtyRects.isEmpty {
            regions = atlas.dirtyRects
        } else {
            state.texture = texture
            return
        }

        // **`texture` is unencoded here, and that is a precondition rather than
        // a coincidence** — `needsFullUpload` made a fresh one if the existing
        // one had ever been bound. Writing to an encoded texture would race the
        // frame still sampling it (``WindowTextureState/wasEncoded``).
        atlas.pixels.withUnsafeBufferPointer { buffer in
            // `bytesPerRow` stays the ATLAS's width, not the region's: the
            // source rows are slices of a wider bitmap, and Metal walks them by
            // this stride. Passing the region's width would read a diagonal
            // smear out of the atlas. Each rect's pointer is offset to its own origin.
            guard let origin = buffer.baseAddress else { return }   // an atlas always has pixels
            for region in regions {
                let base = origin + (region.y * atlas.width + region.x)
                texture.replace(
                    region: MTLRegionMake2D(region.x, region.y, region.width, region.height),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: atlas.width)
            }
        }

        atlas.clearDirtyRect()
        state.texture = texture
    }

    /// Render to an offscreen texture and read the pixels back. Test support.
    public func renderOffscreen(_ scene: Scene,
                                size: Size<DevicePixels>,
                                projection: simd_float4x4 = matrix_identity_float4x4
    ) throws -> [UInt8] {
        try renderOffscreen(scene, size: size, surfaces: [:], projection: projection)
    }

    /// Render to an offscreen texture, binding each `.surface` run's target
    /// from `surfaces` (``encode(_:view:in:surfaces:)``), and read the pixels
    /// back. Test support (MetalView, test 2.11).
    public func renderOffscreen(_ scene: Scene,
                                size: Size<DevicePixels>,
                                surfaces: [SurfaceID: any MTLTexture],
                                projection: simd_float4x4 = matrix_identity_float4x4
    ) throws -> [UInt8] {
        let width = Int(size.width.value)
        let height = Int(size.height.value)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared

        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RendererError.bufferAllocationFailed
        }
        guard let commandBuffer = commandQueue.makeCommandBuffer() else {
            throw RendererError.encoderUnavailable
        }

        let view = SurfaceView(
            colorTexture: texture,
            viewport: MTLViewport(originX: 0, originY: 0,
                                  width: Double(width), height: Double(height),
                                  znear: 0, zfar: 1),
            projection: projection)
        try encode(scene, view: view, in: commandBuffer, surfaces: surfaces)
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }   // a texture of no pixels reads back none
            texture.getBytes(base,
                             bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height),
                             mipmapLevel: 0)
        }
        return pixels
    }
}

/// What ``Renderer/makePipelines(device:)`` builds: the library and the four
/// eager pipeline states. Metal objects are thread-safe, so the value crosses
/// from the background thread to the main actor (`FP-V`).
package struct RendererPipelines: @unchecked Sendable {
    package let library: any MTLLibrary
    package let rect: any MTLRenderPipelineState
    package let continuousRect: any MTLRenderPipelineState
    package let glyph: any MTLRenderPipelineState
    package let image: any MTLRenderPipelineState
}
