import Foundation
import Metal
import Testing
import MetalUICore
import MetalUIScene
@testable import MetalUIRender

// The Metal frames-in-flight gate (`FP-X`, record 499): `MetalWindowRenderer.beginFrame()` answers `nil` without calling
// `nextFrame()` (so `nextDrawable()` never blocks the main thread) while the command buffer committed `maxFramesInFlight`
// frames ago has not finished.

@MainActor private final class CountingSurface: RenderSurface {
    let texture: any MTLTexture
    private(set) var asked = 0
    /// `true` like a layer surface; a test sets it `false` for an offscreen one.
    var gates = true
    var limitsFramesInFlight: Bool { gates }
    init(device: any MTLDevice) throws {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: 64, height: 64, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        texture = try #require(device.makeTexture(descriptor: d))
    }
    func nextFrame() throws -> SurfaceFrame {
        asked += 1
        return SurfaceFrame(views: [SurfaceView(colorTexture: texture, viewport: MTLViewport(
            originX: 0, originY: 0, width: 64, height: 64, znear: 0, zfar: 1))], scaleFactor: 1)
    }
    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer) {}
}

@MainActor private struct Gate {
    let renderer: Renderer
    let surface: CountingSurface
    let window: MetalWindowRenderer
    init() throws {
        renderer = try Renderer(device: try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware"))
        surface = try CountingSurface(device: renderer.device)
        window = MetalWindowRenderer(renderer: renderer, surface: surface)
        window.treatsEveryBufferAsInFlight = false   // these tests set the buffers' states themselves, even under METALUI_FORCE_IN_FLIGHT
    }
    /// A buffer that is in flight until `finish()`: made, never committed (`.notEnqueued`).
    func unfinished() throws -> any MTLCommandBuffer { try #require(renderer.commandQueue.makeCommandBuffer()) }
    func finish(_ buffer: any MTLCommandBuffer) { buffer.commit(); buffer.waitUntilCompleted() }
}

/// **BP-3.** With the buffer committed `maxFramesInFlight` frames ago unfinished, `beginFrame()` answers `nil` without asking
/// the surface for a drawable and counts the skip; once it has finished the same call acquires. Mutations: the gate removed
/// (the first arm asks the surface); the skip not counted; the status compared the wrong way round (the last arm).
@Test @MainActor func aFrameBehindABusyGPUIsSkippedWithoutAskingForADrawable() throws {
    let g = try Gate()
    let a = try g.unfinished(), b = try g.unfinished()
    g.window.recordCommitted(a); g.window.recordCommitted(b)
    #expect(g.window.beginFrame() == nil)
    #expect(g.surface.asked == 0, "nextDrawable() is not called while the GPU is behind")
    #expect(g.window.drawableSkips == 1)
    g.finish(a)
    #expect(g.window.beginFrame() != nil, "the oldest in flight finished: a drawable is free")
    #expect(g.surface.asked == 1 && g.window.drawableSkips == 1)
}

/// **BP-4.** The limit picks which buffer counts: only the one committed that many frames ago. At 2, one unfinished newest
/// frame still draws; at 1 it does not; 0 turns the gate off. Mutations: the index off by one (a slot too new or too old).
@Test @MainActor func theLimitChoosesHowManyFramesMayBeInFlight() throws {
    let g = try Gate()
    let old = try g.unfinished(), newest = try g.unfinished()
    g.finish(old)
    g.window.recordCommitted(old); g.window.recordCommitted(newest)
    g.window.maxFramesInFlight = 2
    #expect(g.window.beginFrame() != nil, "one frame in flight of two")
    g.window.maxFramesInFlight = 1
    #expect(g.window.beginFrame() == nil, "the newest is the one that counts at 1")
    g.window.maxFramesInFlight = 0
    #expect(g.window.beginFrame() != nil, "off")
    g.finish(newest)
}

/// **BP-5.** A real frame through `finishFrame` records its command buffer in the ring (the one caller of the gate's input), and
/// once it has finished the gate is open at limit 1; `.scheduled` as the threshold opens it no later. Mutation: `finishFrame`
/// not recording its buffer (the count arm).
@Test @MainActor func aFinishedFrameRecordsItsBufferAndOnceItIsDoneTheGateOpens() throws {
    let g = try Gate()
    g.window.maxFramesInFlight = 1
    #expect(g.window.recordedBufferCount == 0 && g.window.beginFrame() != nil)
    var scene = Scene(); scene.finalize()
    #expect(g.window.finishFrame(scene: scene, atlas: GlyphAtlas(width: 64, height: 64), surfaces: []))
    #expect(g.window.recordedBufferCount == 1, "the committed frame's buffer is in the ring")
    let deadline = Date(timeIntervalSinceNow: 5)
    while g.window.isBackpressured && Date() < deadline { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.001)) }
    #expect(!g.window.isBackpressured, "the frame finished")
    g.window.inFlightEndsAt = .scheduled
    #expect(g.window.beginFrame() != nil)
}

/// **BP-7.** Only a surface that says it limits frames in flight gates: an offscreen surface whose earlier buffers are all
/// incomplete (the knob forces every buffer in flight, as CI's slow virtual GPU did) still draws, every time, and counts no skip;
/// the same renderer over a gating surface skips. A draw that bypasses the gate (the live-resize frame) draws over the gating
/// surface too. Mutations: the surface check removed from the gate (the offscreen arm skips); the bypass ignored (the last arm).
@Test @MainActor func anOffscreenSurfaceNeverGatesAndTheResizeDrawBypassesIt() throws {
    let g = try Gate()
    g.window.treatsEveryBufferAsInFlight = true
    let a = try g.unfinished(), b = try g.unfinished(), c = try g.unfinished()
    g.window.recordCommitted(a); g.window.recordCommitted(b); g.window.recordCommitted(c)
    g.surface.gates = false
    for _ in 0..<3 { #expect(g.window.beginFrame() != nil, "an offscreen surface is never skipped") }
    #expect(g.window.drawableSkips == 0 && g.surface.asked == 3)
    g.surface.gates = true
    #expect(g.window.beginFrame() == nil && g.window.drawableSkips == 1, "a gating surface over incomplete buffers skips")
    g.window.bypassesBackpressure = true
    #expect(g.window.beginFrame() != nil, "a draw that must happen now bypasses the gate")
    #expect(g.window.drawableSkips == 1)
}
