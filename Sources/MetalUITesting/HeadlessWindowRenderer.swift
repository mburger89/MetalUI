import MetalUI
import MetalUIScene

/// The renderer of a ``HeadlessPlatformWindow`` (ruling `HT-D` item 2): it
/// presents every frame without a GPU — keeping the frame's `Scene`, accounting
/// the glyph atlas's upload as both GPU renderers do (the dirty rect's area,
/// then `GlyphAtlas.clearDirtyRect()`), counting the image textures no earlier
/// frame referenced, and recording the frame's GPU-surface draw requests
/// **without running them** (there is no GPU context to hand a `GPUSurface`
/// draw; `HT-Q` item 2). For the same reason it records no `drawText` glyph and runs no text pass (`DT-F`):
/// text drawn into a surface needs the GPU's context, so a headless test reads the label as a `Text` overlay
/// or drives `drawText` on a context of its own.
///
/// MetalUI-only, like every declaration in `MetalUITesting` (`HT-B`): SwiftUI
/// has no in-process test harness.
@MainActor
public final class HeadlessWindowRenderer: WindowRenderer {
    /// The device scale factor ``beginFrame()`` answers — the window's, kept in
    /// step by ``HeadlessPlatformWindow/simulateScaleFactorChange(to:)``.
    public internal(set) var scaleFactor: Float

    /// When `true`, the next ``beginFrame()`` answers `nil` — "no drawable this
    /// tick", the window stays dirty and retries — and the flag clears.
    public var failsNextFrame = false

    /// When `true`, every ``beginFrame()`` answers `nil` as a Metal renderer does under GPU backpressure (`FP-X`) and
    /// counts it in ``drawableSkips``, until the test clears it.
    package var isBackpressured = false
    /// Frames skipped for ``isBackpressured``.
    public private(set) var drawableSkips: UInt64 = 0

    /// The scene of the last presented frame, in device pixels.
    public private(set) var lastScene = Scene()

    /// How many frames this renderer has presented.
    public private(set) var framesPresented = 0

    /// The overlay cut the window set before the next ``finishFrame(scene:atlas:surfaces:)`` (`NV-D`); cleared by
    /// ``beginFrame()`` and by the frame. `package`: the platform window's recorder sets it.
    package var pendingSplit: SceneCut?

    /// What a split frame would draw (`NV-D`): the cut, and the runs the base and the overlay layer each get.
    package struct Split: Equatable {
        package var cut: SceneCut
        package var base: [DrawRun]
        package var overlay: [DrawRun]
    }

    /// The last presented frame's split, or `nil` when it was drawn into one drawable.
    package private(set) var lastSplit: Split?
    /// The drawables the last presented frame took (1, or 2 when split), and the frames that took 2.
    package private(set) var lastDrawables = 1
    package private(set) var splitFrames = 0
    /// When `true`, the next split frame finds no overlay drawable: ``finishFrame(scene:atlas:surfaces:)`` answers `false`
    /// (the window stays dirty), as the Metal renderer does, and the flag clears.
    package var failsNextOverlayDrawable = false

    /// The last presented frame's app-surface draw requests, in paint order —
    /// recorded, never run (`HT-Q` item 2).
    public private(set) var lastSurfaceRequests: [SurfaceDrawRequest] = []

    /// When `true`, each presented frame calls the `draw` of every request a `SurfaceTargetTable` says to draw (the table runs every frame, as the GPU renderers' do; `TRM-P` item 6), with a GPU-less context: how a test
    /// counts a surface's draws. Off by default — the default records requests and runs nothing (`HT-Q` item 2).
    public var runsSurfaceDraws = false

    /// Draws run by ``runsSurfaceDraws``, over the renderer's life.
    public private(set) var surfaceDrawCount = 0

    private var surfaceTable = SurfaceTargetTable<Int>()

    /// The glyph-atlas texels the last presented frame uploaded: the area of
    /// the atlas's dirty rect, 0 when nothing changed (a work counter).
    public private(set) var lastAtlasUploadPixels = 0

    /// How many of the last presented frame's image textures the frame before
    /// it did not reference — the uploads a GPU renderer would make.
    public private(set) var lastNewTextures = 0

    /// The texels of ``lastNewTextures``.
    public private(set) var lastNewTexturePixels = 0

    /// Runs once, inside the first ``beginFrame()``, before that frame is
    /// built: the harness's per-window setup (spec §3.1 item 3), since
    /// `App.openWindow` draws the first frame before it returns.
    var onFirstBeginFrame: (@MainActor () -> Void)?

    /// Runs after each presented frame with this renderer's counters updated:
    /// the harness closes its per-frame work record there.
    var onFramePresented: (@MainActor (HeadlessWindowRenderer) -> Void)?

    /// The textures the previous presented frame referenced, by identity —
    /// held, so an identity cannot be reused by a new texture while it counts.
    private var previousTextures: [ObjectIdentifier: ImageTexture] = [:]

    /// Whether this renderer answers `WindowRenderer.setPresentationObserver(_:)` (ruling `FP-F`). `false`, the
    /// default, is the honest headless answer: there is no display, so ``FrameTimingSample/presented`` stays
    /// `nil` like on SDL. A test of the presentation path sets `true` and plays the display itself with
    /// ``deliverPresentations(at:)``.
    public var reportsPresentation = false
    private var presentationObserver: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?
    private var observedFrames: UInt64 = 0
    private var undelivered: [UInt64] = []

    /// Stores the observer; frames are reported only once ``reportsPresentation`` is `true`.
    public func setPresentationObserver(_ observer: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?) {
        presentationObserver = observer
        observedFrames = 0
        undelivered = []
    }

    /// Reports every frame finished since the last call as presented at `time` (default: now on
    /// ``FrameTiming/now()``'s clock), in order, as a display's callback would, outside any frame. Reports
    /// nothing unless ``reportsPresentation`` is `true`.
    public func deliverPresentations(at time: UInt64? = nil) {
        guard let presentationObserver else { return }
        let tokens = undelivered
        undelivered = []
        for token in tokens { presentationObserver(token, time ?? FrameTiming.now()) }
    }

    /// Reports every frame finished since the last call with no presentation time (`FP-M`), as `presentedTime` 0
    /// does on macOS and for a dropped frame. Package-only.
    package func deliverUnreportedPresentations() {
        guard let presentationObserver else { return }
        let tokens = undelivered
        undelivered = []
        for token in tokens { presentationObserver(token, nil) }
    }

    /// Whether this renderer answers `WindowRenderer.setGPUTimeObserver(_:)` (ruling `FP-P`). `false`, the default:
    /// there is no GPU, so ``FrameTimingSample/gpuNanos`` stays `nil` and the trace prints `-`. A test of the GPU
    /// path sets `true` and plays the GPU with ``deliverGPUTimes(nanos:)``.
    public var reportsGPUTime = false
    private var gpuTimeObserver: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?
    private var gpuObservedFrames: UInt64 = 0
    private var gpuUndelivered: [UInt64] = []

    /// Stores the observer; answers ``reportsGPUTime``.
    @discardableResult
    public func setGPUTimeObserver(_ observer: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?) -> Bool {
        gpuTimeObserver = observer
        gpuObservedFrames = 0
        gpuUndelivered = []
        return reportsGPUTime
    }

    /// Reports every frame finished since the last call as having taken `nanos` of GPU time (`nil`: the GPU failed
    /// it), in order, outside any frame. Reports nothing unless ``reportsGPUTime`` is `true`.
    public func deliverGPUTimes(nanos: UInt64? = 1_000_000) {
        guard let gpuTimeObserver else { return }
        let tokens = gpuUndelivered
        gpuUndelivered = []
        for token in tokens { gpuTimeObserver(token, nanos) }
    }

    /// The glyph atlas of the last presented frame (the window's own, shared, not a copy), or `nil` before one:
    /// what a renderer needs beside ``lastScene`` to draw the frame's text (`HT-AB`).
    public private(set) var lastAtlas: GlyphAtlas?

    /// A renderer answering `scaleFactor` from ``beginFrame()``.
    public init(scaleFactor: Float = 1) {
        self.scaleFactor = scaleFactor
    }

    /// Answers the window's scale factor, or `nil` once after
    /// ``failsNextFrame`` was set.
    public func beginFrame() -> Float? {
        pendingSplit = nil
        if let setup = onFirstBeginFrame {
            onFirstBeginFrame = nil
            setup()
        }
        if isBackpressured {
            drawableSkips += 1
            return nil
        }
        if failsNextFrame {
            failsNextFrame = false
            return nil
        }
        return scaleFactor
    }

    /// Presents the frame: keeps `scene`, accounts and clears the atlas's dirty
    /// rect, counts new textures, records `surfaces` without running them, and
    /// answers `true`.
    public func finishFrame(scene: Scene, atlas: GlyphAtlas, surfaces: [SurfaceDrawRequest]) -> Bool {
        let cut = pendingSplit
        pendingSplit = nil
        if cut != nil, failsNextOverlayDrawable {
            failsNextOverlayDrawable = false
            return false   // never drawn unsplit (`NV-D`)
        }
        if let cut {
            let halves = scene.drawListSplit(atSequence: cut.sequence, layer: cut.layer)
            lastSplit = Split(cut: cut, base: halves.base, overlay: halves.overlay)
            lastDrawables = 2
            splitFrames += 1
        } else {
            lastSplit = nil
            lastDrawables = 1
        }
        lastScene = scene
        lastAtlas = atlas
        // The sum of the rects' areas, as a renderer that uploads one region per rect moves (`RG-H`).
        lastAtlasUploadPixels = atlas.dirtyRects.reduce(0) { $0 + $1.width * $1.height }
        atlas.clearDirtyRect()
        var current: [ObjectIdentifier: ImageTexture] = [:]
        var newCount = 0
        var newPixels = 0
        for texture in scene.textures {
            let id = ObjectIdentifier(texture)
            guard current[id] == nil else { continue }
            current[id] = texture
            if previousTextures[id] == nil {
                newCount += 1
                newPixels += texture.width * texture.height
            }
        }
        previousTextures = current
        lastNewTextures = newCount
        lastNewTexturePixels = newPixels
        lastSurfaceRequests = surfaces
        runSurfaceDraws(scene: scene, surfaces: surfaces)
        framesPresented += 1
        if reportsPresentation, presentationObserver != nil {
            undelivered.append(observedFrames)
            observedFrames += 1
        }
        if reportsGPUTime, gpuTimeObserver != nil {
            gpuUndelivered.append(gpuObservedFrames)
            gpuObservedFrames += 1
        }
        onFramePresented?(self)
        return true
    }

    private func runSurfaceDraws(scene: Scene, surfaces: [SurfaceDrawRequest]) {
        let toDraw = surfaceTable.update(references: scene.allSurfaceTargets(), requests: surfaces,
                                         create: { _ in 0 }, release: { _ in })
        for (request, _, isNew) in toDraw {
            // The table always runs, so what it has drawn is the same whenever a test turns the flag on.
            guard runsSurfaceDraws else { surfaceTable.didDraw(request); continue }
            let context = HeadlessSurfaceContext(
                pixelSize: Size(width: DevicePixels(Int32(request.target.width)),
                                height: DevicePixels(Int32(request.target.height))),
                scaleFactor: request.scaleFactor, time: request.time,
                frameIndex: UInt64(framesPresented), isNewTarget: isNew)
            request.draw(context)
            surfaceTable.didDraw(request)
            surfaceDrawCount += 1
        }
    }
}

/// The context ``HeadlessWindowRenderer/runsSurfaceDraws`` hands a draw: sizes and time, no GPU.
private struct HeadlessSurfaceContext: GPUSurfaceContext {
    let pixelSize: Size<DevicePixels>
    let scaleFactor: Float
    let time: Double
    let frameIndex: UInt64
    let isNewTarget: Bool
    func clear(red: Float, green: Float, blue: Float, alpha: Float) {}
}
