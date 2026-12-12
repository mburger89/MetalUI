import Foundation
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIScene

/// The Metal ``WindowRenderer`` (ruling RS-B): a shared ``Renderer`` drawing
/// into one window's ``RenderSurface``. Exactly the sequence `Window` ran
/// inline before the seam — next drawable, command buffer, atlas upload
/// **before** encode (so the first frame of text is not blank), encode,
/// present, commit.
@MainActor
public final class MetalWindowRenderer: WindowRenderer {
    /// The renderer that encodes each frame, shared across windows.
    public let renderer: Renderer
    /// The surface that supplies each frame's drawable.
    public let surface: any RenderSurface
    private var pending: (frame: SurfaceFrame, view: SurfaceView, commandBuffer: any MTLCommandBuffer)?

    /// This window's backdrop frame target and blur pool (`BB-C`, `BB-K`): per window, as the surface table is, so
    /// two windows sharing one ``renderer`` neither share a frame target nor drop each other's pool every frame.
    let backdropState = BackdropFrameState()
    /// The GPU copy of this window's glyph atlas (`PW-A`): per window, because each `Window` owns its own
    /// `GlyphAtlas` and its slots are UVs into that atlas only. Two windows sharing one ``renderer`` would
    /// otherwise overwrite one texture and sample each other's glyphs.
    package let atlasState = WindowTextureState()
    /// How long a window draws no frame before it frees its backdrop textures (`BB-U`); the next backdrop frame
    /// makes them again. Longer than a caret's blink, so a window that is typing keeps them.
    package var idleReleaseDelay: Duration = .seconds(1)
    private var lastFrameInstant = ContinuousClock.now
    private var idleWatch: Task<Void, Never>?

    /// Frees the backdrop textures when no frame has been drawn for ``idleReleaseDelay``; one watcher at a time,
    /// started by the first frame that leaves textures behind and ended by the release (a frame costs one clock read).
    private func watchForIdle() {
        lastFrameInstant = .now
        guard idleWatch == nil, backdropState.isResident else { return }
        idleWatch = Task { @MainActor [weak self] in
            while let window = self {
                let due = window.lastFrameInstant.advanced(by: window.idleReleaseDelay)
                if ContinuousClock.now >= due {
                    window.releaseBackdropResources()
                    window.idleWatch = nil
                    return
                }
                try? await Task.sleep(until: due, clock: .continuous)
            }
        }
    }

    /// Drops this window's backdrop frame target and pool now (`BB-U`).
    package func releaseBackdropResources() { backdropState.releaseAll() }

    /// A window renderer drawing with `renderer` into `surface` (`RS-B`).
    public init(renderer: Renderer, surface: any RenderSurface) {
        self.renderer = renderer
        self.surface = surface
    }

    /// Set by the platform before `finishFrame` (`NV-E`, `prepareNativeFrame`): this frame moves hosted native views, or is
    /// drawn inside a resize, so it presents with the Core Animation transaction. Consumed (cleared) by `finishFrame`.
    package var pendingSynced = false
    /// Whether the surface was last told to present with the transaction: a window that never syncs never casts its surface.
    private var transactionLeftOn = false
    /// Frames presented with the transaction since this renderer was made — test observability (`NV-E`).
    package private(set) var syncedFrames = 0

    // MARK: The overlay layer (`NV-D`)

    /// The transparent surface above the hosted native views (an `OverlayMetalView`'s layer on AppKit): made by the platform on
    /// the first split frame, released by this renderer after ``idleReleaseDelay`` with no split frame.
    package var overlaySurface: (any RenderSurface)?
    /// Set by the platform before `finishFrame` (`prepareNativeFrame`): the frame is drawn into two layers, everything at or
    /// after this position in the draw order above the hosted views. Consumed by `finishFrame`; cleared by `beginFrame`.
    package var pendingSplit: SceneCut?
    /// Told when the idle release dropped the overlay surface, so the platform removes its view.
    package var onOverlayReleased: (@MainActor () -> Void)?
    /// Frames drawn into two layers, over this renderer's life — test observability.
    package private(set) var splitFrames = 0
    private var lastSplitInstant = ContinuousClock.now
    private var overlayIdleWatch: Task<Void, Never>?

    /// Releases the overlay surface when no split frame has been drawn for ``idleReleaseDelay`` (`BB-U`'s pattern, as
    /// ``watchForIdle()``): one watcher at a time, started by the first frame that is not split while a surface exists.
    private func watchOverlayForIdle() {
        guard overlayIdleWatch == nil, overlaySurface != nil else { return }
        overlayIdleWatch = Task { @MainActor [weak self] in
            while let window = self {
                let due = window.lastSplitInstant.advanced(by: window.idleReleaseDelay)
                if ContinuousClock.now >= due {
                    window.releaseOverlay()
                    window.overlayIdleWatch = nil
                    return
                }
                try? await Task.sleep(until: due, clock: .continuous)
            }
        }
    }

    /// Drops the overlay surface now (`NV-D`); the platform removes its view.
    package func releaseOverlay() {
        guard overlaySurface != nil else { return }
        overlaySurface = nil
        onOverlayReleased?()
    }

    // MARK: Backpressure (`FP-X`)

    /// How many committed frames may be in flight before ``beginFrame()`` declines to acquire a drawable; 0 turns the gate
    /// off. `nextDrawable()` blocks the main thread while the GPU holds every drawable (`CAMetalLayer` has at most 3), so a
    /// busy GPU froze input, layout and timers for tens to hundreds of milliseconds; a frame that would wait is skipped
    /// instead and built again, from the latest state, on the next tick.
    package var maxFramesInFlight = 2 {
        didSet { maxFramesInFlight = min(max(maxFramesInFlight, 0), Self.ringCapacity) }
    }
    /// The status a committed buffer must have reached to stop counting as in flight: `.scheduled` or `.completed`.
    package var inFlightEndsAt = MTLCommandBufferStatus.completed
    /// Frames ``beginFrame()`` declined for backpressure, ever.
    public private(set) var drawableSkips: UInt64 = 0
    private static let ringCapacity = 3
    /// The last committed command buffers, newest overwriting the oldest: fixed storage, no allocation per frame.
    private var inFlightRing = [(any MTLCommandBuffer)?](repeating: nil, count: MetalWindowRenderer.ringCapacity)
    private var ringHead = 0

    /// How many committed buffers the ring holds (test observability).
    package var recordedBufferCount: Int { inFlightRing.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }

    /// A draw that must happen now bypasses the gate (`FP-X`): the synchronous frame inside a live resize that moves hosted views
    /// (`NV-E`, `Window.drawNativeResizeFrame`, set through `NativeViewHosting.setBypassesBackpressure`). Set for that call only.
    package var bypassesBackpressure = false
    /// Test and measurement knob: treat every recorded buffer as still in flight, as a slow virtual GPU does (CI's), so a
    /// surface that must never gate can be shown not to.
    /// `METALUI_FORCE_IN_FLIGHT=1` sets it for every renderer of the process, read once: how a suite is run against a slow GPU.
    package var treatsEveryBufferAsInFlight = getenv("METALUI_FORCE_IN_FLIGHT") != nil

    /// Whether the buffer committed `maxFramesInFlight` frames ago is still running, so a drawable would not be free.
    package var isBackpressured: Bool {
        guard maxFramesInFlight > 0, surface.limitsFramesInFlight, !bypassesBackpressure,
              let oldest = inFlightRing[(ringHead + Self.ringCapacity - maxFramesInFlight) % Self.ringCapacity] else { return false }
        if treatsEveryBufferAsInFlight { return true }
        let status = oldest.status
        if status == .error { return false }
        return status.rawValue < inFlightEndsAt.rawValue
    }

    /// Remembers a frame's command buffer for the gate; `finishFrame` calls it for every committed frame.
    package func recordCommitted(_ buffer: any MTLCommandBuffer) {
        inFlightRing[ringHead] = buffer
        ringHead = (ringHead + 1) % Self.ringCapacity
    }

    /// Blocks until every buffer the ring holds has completed, so the next frame starts from a GPU with nothing in flight
    /// (test observability: a measurement that must not depend on how fast the GPU is).
    package func waitForRecordedBuffers() {
        for buffer in inFlightRing { buffer?.waitUntilCompleted() }
    }

    /// Acquires this frame's drawable and returns its scale factor, or `nil`
    /// when no drawable is available (the window stays dirty and retries) or
    /// the GPU is too far behind to wait for one (`FP-X`: `nextDrawable()` is
    /// not called, so the main thread keeps handling input).
    public func beginFrame() -> Float? {
        pending = nil
        pendingSynced = false
        pendingSplit = nil
        if isBackpressured {
            drawableSkips += 1
            return nil
        }
        // No drawable is an ordinary condition: the window retries.
        guard let frame = try? surface.nextFrame(),
              let view = frame.views.first,
              let commandBuffer = renderer.commandQueue.makeCommandBuffer() else { return nil }
        pending = (frame, view, commandBuffer)
        return frame.scaleFactor
    }

    /// The window's app-owned surface render targets (MetalView, ruling
    /// `MV-E`): **per window**, not on the shared ``renderer`` — `SurfaceID`s
    /// are minted per window, so a shared table would see one window's scene
    /// not reference the other's target and release it every frame (`MV-E`
    /// item 3; record §61 §6 item 4's per-window question, answered for
    /// surfaces). `package` for the root package's tests (`MV-L` item 2).
    package private(set) var surfaceTable = SurfaceTargetTable<any MTLTexture>()

    private var presentationObserver: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?
    /// Frames finished since the presentation observer was installed (`FP-F`).
    private var observedFrames: UInt64 = 0

    /// Reports each frame's drawable `presentedTime` to `observer` (`FP-F`), on the main actor.
    public func setPresentationObserver(_ observer: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?) {
        presentationObserver = observer
        observedFrames = 0
    }

    private var gpuTimeObserver: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?
    private var gpuObservedFrames: UInt64 = 0
    /// How many frames got a GPU-time completion handler since this renderer was made: **zero while no observer
    /// is set** (`FP-P`), which the tests pin.
    package private(set) var gpuCompletionHandlersInstalled = 0

    /// Reports each frame's GPU time to `observer` (`FP-P`): the frame's one command buffer's
    /// `gpuEndTime - gpuStartTime`, read in a completed handler (an arbitrary thread) and handed to the main
    /// actor under the frame's token. One buffer per frame, so nothing is summed. Without an observer no handler
    /// is added.
    @discardableResult
    public func setGPUTimeObserver(_ observer: (@MainActor @Sendable (UInt64, UInt64?) -> Void)?) -> Bool {
        gpuTimeObserver = observer
        gpuObservedFrames = 0
        return true
    }

    /// Frames finished, ever — each draw context's `frameIndex`.
    private var finishedFrames: UInt64 = 0

    /// Runs the frame's app-owned `surfaces` into its command buffer, then
    /// encodes `scene` sampling `atlas` into the acquired drawable, presents
    /// and commits; `false` if `beginFrame()` acquired nothing.
    ///
    /// **The order is the contract** (`MV-F` item 3): the atlas upload first
    /// (see `Renderer.upload`); then the table resolves this frame's targets
    /// (`MV-E`: created at their device-pixel size, replaced on a resize,
    /// released once no scene target references them); then each surface to
    /// draw — a new target first cleared to transparent (`MV-E` item 5) — runs
    /// its `draw` on the main actor into **this frame's command buffer**,
    /// before MetalUI's own pass is begun, so no MetalUI encoder is open and
    /// the app's GPU work precedes the composite that samples it; then
    /// `Renderer.encode` draws `.surface` runs through the image pipeline with
    /// each run's target bound; then present and commit. One command buffer
    /// on one queue orders frame N+1's write of a target after frame N's
    /// sample of it (targets are hazard-tracked), so there is no double
    /// buffering (`MV-E` item 6).
    ///
    /// A draw that commits, enqueues or otherwise schedules the buffer traps,
    /// naming `MV-F` (item 5).
    public func finishFrame(scene: Scene, atlas: GlyphAtlas, surfaces: [SurfaceDrawRequest]) -> Bool {
        guard let pending else { return false }
        self.pending = nil
        // **A split frame takes its second drawable first, and fails without it** (`NV-D`): drawing it unsplit would put a
        // popover under the hosted view, so the frame is dropped and the window stays dirty.
        let cut = pendingSplit
        pendingSplit = nil
        var overlay: (surface: any RenderSurface, frame: SurfaceFrame, view: SurfaceView)?
        var halves: (base: [DrawRun], overlay: [DrawRun])?
        if let cut {
            guard let surface = overlaySurface, let frame = try? surface.nextFrame(), let view = frame.views.first else {
                return false
            }
            overlay = (surface, frame, view)
            halves = scene.drawListSplit(atSequence: cut.sequence, layer: cut.layer)
        }
        let device = renderer.device
        let commandBuffer = pending.commandBuffer
        let toDraw = surfaceTable.update(
            references: scene.allSurfaceTargets(), requests: surfaces,
            create: { target in Self.makeTarget(target, device: device) },
            // Dropping the reference is the release: an in-flight command
            // buffer that still samples the texture keeps it alive (Metal's
            // retained references), exactly as a dropped image texture
            // (`TE-AF`).
            release: { _ in })
        // `drawText` records into this (`DT-F`); a frame with no draw makes none.
        let sink = toDraw.isEmpty ? nil : SurfaceTextSink(atlas: atlas)
        for (request, target, isNew) in toDraw {
            sink?.beginSurface(request.target.id)
            let context = MetalDrawContext(
                device: device, commandBuffer: commandBuffer, target: target,
                pixelSize: Size(width: DevicePixels(Int32(target.width)), height: DevicePixels(Int32(target.height))),
                scaleFactor: request.scaleFactor, time: request.time, frameIndex: finishedFrames,
                isNewTarget: isNew, textSink: sink)
            if isNew { context.clear(red: 0, green: 0, blue: 0, alpha: 0) }
            request.draw(context)
            precondition(commandBuffer.status == .notEnqueued,
                         "MetalWindowRenderer: a surface's draw left the frame's command buffer "
                         + "\(commandBuffer.status) — a draw must not commit, enqueue or schedule it (MV-F item 5)")
        }
        // The atlas texture is written only while it has never been bound, and a dirty upload after an
        // encode allocates a replacement — so the one upload comes after the draws (which may insert
        // glyphs, `drawText`) and before the first encode that binds the atlas (`DT-B`; see
        // `Renderer.upload`). No draw can bind the atlas: the app has no handle to it.
        renderer.upload(atlas, into: atlasState)
        var targets: [SurfaceID: any MTLTexture] = [:]
        for target in scene.allSurfaceTargets() {
            if let texture = surfaceTable.handle(for: target.id) { targets[target.id] = texture }
        }

        do {
            // One MetalUI-owned pass per surface that recorded text, over the app's drawing (`DT-A`).
            var textTargets: [SurfaceID: any MTLTexture] = [:]
            for batch in sink?.batches ?? [] {
                if let texture = surfaceTable.handle(for: batch.target) { textTargets[batch.target] = texture }
            }
            try renderer.encodeSurfaceText(sink, targets: textTargets, atlasState: atlasState, in: commandBuffer)
            precondition(commandBuffer.status == .notEnqueued,
                         "MetalWindowRenderer: a surface text pass left the frame's command buffer "
                         + "\(commandBuffer.status) (MV-F item 5)")
            try renderer.encode(scene, view: pending.view, in: commandBuffer, surfaces: targets, backdropState: backdropState,
                                atlasState: atlasState, runs: halves?.base)
            // The overlay half, in the same command buffer: transparent clear, premultiplied over the hosted views, materials
            // as their flat tint (`BB-I`).
            if let overlay, let halves {
                try renderer.encode(scene, view: overlay.view, in: commandBuffer, surfaces: targets, backdropState: backdropState,
                                    atlasState: atlasState, runs: halves.overlay, degradesBackdrops: true)
            }
        } catch {
            return false
        }
        // `FP-F`: with an observer, the drawable's presented time comes back to the main actor under this
        // frame's token; without one nothing is allocated.
        var onPresented: (@Sendable (Double) -> Void)?
        if let observer = presentationObserver {
            let token = observedFrames
            onPresented = { presentedTime in
                // `presentedTime` is 0 for a frame that was never shown.
                let at: UInt64? = presentedTime > 0 ? UInt64(presentedTime * 1_000_000_000) : nil
                Task { @MainActor in observer(token, at) }
            }
        }
        // `NV-E`: a frame that moves hosted views presents inside the Core Animation transaction (commit, wait until
        // scheduled, present), every other frame as before. A window with no hosted view never reaches the cast.
        let synced = pendingSynced
        pendingSynced = false
        var transactional: (any TransactionPresentingSurface)?
        if synced || transactionLeftOn {
            transactional = surface as? any TransactionPresentingSurface
            transactional?.presentsWithTransaction = synced
            transactionLeftOn = synced && transactional != nil
        }
        if !(synced && transactional != nil) {
            surface.present(pending.frame, in: commandBuffer, onPresented: onPresented)
        }
        // The overlay presents with the base: in the transaction on a synced frame, else with the command buffer. Only a split
        // frame touches its flag.
        var overlayTransactional: (any TransactionPresentingSurface)?
        if let overlay {
            overlayTransactional = overlay.surface as? any TransactionPresentingSurface
            overlayTransactional?.presentsWithTransaction = synced
            if !(synced && overlayTransactional != nil) { overlay.surface.present(overlay.frame, in: commandBuffer) }
        }
        if let observer = gpuTimeObserver {   // `FP-P`
            let token = gpuObservedFrames
            gpuObservedFrames += 1
            gpuCompletionHandlersInstalled += 1
            commandBuffer.addCompletedHandler { buffer in
                let seconds = buffer.gpuEndTime - buffer.gpuStartTime
                let nanos: UInt64? = buffer.status == .completed && seconds > 0 ? UInt64(seconds * 1_000_000_000) : nil
                Task { @MainActor in observer(token, nanos) }
            }
        }
        commandBuffer.commit()
        recordCommitted(commandBuffer)   // `FP-X`
        if synced, transactional != nil || overlayTransactional != nil {
            commandBuffer.waitUntilScheduled()
            transactional?.presentScheduled(pending.frame, onPresented: onPresented)
            if let overlay { overlayTransactional?.presentScheduled(overlay.frame, onPresented: nil) }
            syncedFrames += 1
        }
        observedFrames += 1
        // Recorded only once the frame is committed: a failed encode drops
        // the buffer and the draws in it, so an `.onDemand` surface must draw
        // again next frame rather than show a target nothing wrote (`MV-O`
        // item 2).
        for drawn in toDraw { surfaceTable.didDraw(drawn.request) }
        finishedFrames += 1
        watchForIdle()
        if cut != nil {
            splitFrames += 1
            lastSplitInstant = .now
        } else if overlaySurface != nil {
            watchOverlayForIdle()
        }
        return true
    }

    /// A surface's render target (`MV-E` items 2 and 4): `bgra8Unorm` — never
    /// `_sRGB`, §7.8 — render target + shader read, private storage, the
    /// default (tracked) hazard mode — never `.untracked`, which would drop
    /// the cross-frame ordering `MV-E` item 6 rests on (`MV-L` item 5) — at
    /// the target's device-pixel size, each side clamped to 8192 (`Frame`
    /// already clamps; one limit for both renderers). `nil` (no memory) drops
    /// the request this frame.
    private static func makeTarget(_ target: SurfaceTarget, device: any MTLDevice) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.pixelFormat,
            width: min(target.width, 8192), height: min(target.height, 8192), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }
}
