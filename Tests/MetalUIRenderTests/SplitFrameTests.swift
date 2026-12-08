import Foundation
import Metal
import Testing
import MetalUICore
import MetalUIScene
import MetalUIShaderTypes
@testable import MetalUIRender

// The Metal side of the overlay split (`NV-D`, record 492): a frame cut at a draw-order position is drawn into two surfaces
// by one command buffer, the overlay acquired late and its absence failing the frame, materials in the overlay as their flat
// tint, both layers presented together (inside the transaction on a synced frame), and the overlay surface released after a
// second with no split frame (`BB-U`'s pattern). Pixels are read back from each surface's texture.

/// A texture-backed surface that counts what is asked of it and presents nothing.
@MainActor private final class LayerSurface: TransactionPresentingSurface {
    let texture: any MTLTexture
    var presentsWithTransaction = false
    private(set) var presents = 0
    private(set) var scheduledPresents = 0
    private(set) var framesHanded = 0
    /// When `true`, the next `nextFrame` throws: no drawable.
    var failsNext = false

    init(device: any MTLDevice, size: Int) throws {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Renderer.pixelFormat, width: size, height: size, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
        texture = try #require(device.makeTexture(descriptor: d))
    }

    func nextFrame() throws -> SurfaceFrame {
        if failsNext { failsNext = false; throw RenderSurfaceError.noDrawableAvailable }
        framesHanded += 1
        return SurfaceFrame(views: [SurfaceView(colorTexture: texture, viewport: MTLViewport(
            originX: 0, originY: 0, width: Double(texture.width), height: Double(texture.height), znear: 0, zfar: 1))],
                            scaleFactor: 1)
    }
    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer) { presents += 1 }
    func presentScheduled(_ frame: SurfaceFrame, onPresented: (@Sendable (Double) -> Void)?) { scheduledPresents += 1 }

    /// The pixel at (x, y) as (r, g, b, a), premultiplied, from BGRA bytes.
    func pixel(_ x: Int, _ y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
        var out = [UInt8](repeating: 0, count: 4)
        out.withUnsafeMutableBytes {
            guard let base = $0.baseAddress else { preconditionFailure("the readback buffer is not empty") }
            texture.getBytes(base, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
        }
        return (Int(out[2]), Int(out[1]), Int(out[0]), Int(out[3]))
    }
}

private let side = 200

/// seq 0 a green square (the view's own neighbour, base), seq 1 a window-sized black wash at 0.2 (the sheet's), seq 2 a
/// material at the lower right (overlay): the cut is at 1.
private func splitScene(material: Bool = true) -> Scene {
    var scene = Scene()
    scene.insert(glassSolid(glassBounds(10, 10, 80, 80), glassHSLA(0, 1, 0)))
    scene.insert(glassSolid(glassBounds(0, 0, Float(side), Float(side)), glassGray(0, alpha: 0.2)))
    if material {
        var record = glassRecord(glassBounds(120, 120, 60, 40), tint: glassGray(0.5, alpha: 0.5), radius: 4, sigma: 8)
        record.glassFlags = 0
        scene.insert(record)
    }
    scene.finalize()
    return scene
}

@MainActor private struct Fixture {
    let renderer: Renderer
    let window: MetalWindowRenderer
    let base: LayerSurface
    let overlay: LayerSurface
    let atlas = GlyphAtlas(width: 64, height: 64)

    init() throws {
        renderer = try Renderer(device: try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware"))
        base = try LayerSurface(device: renderer.device, size: side)
        overlay = try LayerSurface(device: renderer.device, size: side)
        window = MetalWindowRenderer(renderer: renderer, surface: base)
        window.overlaySurface = overlay
    }

    /// One frame; `cut` nil is an ordinary frame. Waits for the GPU.
    @discardableResult
    func frame(_ scene: Scene, cut: SceneCut? = SceneCut(layer: 0, sequence: 1), synced: Bool = false) throws -> Bool {
        #expect(window.beginFrame() != nil)
        window.pendingSplit = cut
        window.pendingSynced = synced
        let drawn = window.finishFrame(scene: scene, atlas: atlas, surfaces: [])
        let cb = try #require(renderer.commandQueue.makeCommandBuffer())
        cb.commit(); cb.waitUntilCompleted()
        return drawn
    }
}

/// Each half goes to its own surface: the base holds what draws before the cut and nothing of the wash, the overlay is clear
/// where nothing drew and the premultiplied wash where it did, so compositing the overlay over the base dims the base by
/// the wash's alpha. Mutations: the whole scene encoded into both surfaces (the base holds the wash), the overlay not cleared
/// to transparent.
@Test @MainActor func eachHalfOfASplitFrameIsDrawnIntoItsOwnSurface() throws {
    let f = try Fixture()
    #expect(try f.frame(splitScene(material: false)))
    let green = f.base.pixel(50, 50)
    #expect(green.a == 255 && green.g > 200 && green.r < 40, "the base holds the square undimmed: \(green)")
    #expect(f.base.pixel(150, 150).a == 0, "and no wash")
    let wash = f.overlay.pixel(50, 50), clear = f.overlay.pixel(190, 5)
    #expect(abs(wash.a - 51) <= 2 && wash.r == 0 && wash.g == 0 && wash.b == 0, "the overlay holds the wash, premultiplied: \(wash)")
    #expect(abs(clear.a - 51) <= 2, "the wash is window-sized: \(clear)")
    // Compositing the overlay over the base (premultiplied source-over) dims the square by the wash.
    let dimmed = Double(green.g) * (1 - Double(wash.a) / 255)
    #expect(abs(dimmed - Double(green.g) * 0.8) < 3, "the wash dims the view's region to 80 percent: \(dimmed)")
}

/// A material in the overlay half draws its flat tint, not a blur of what is beneath it (`BB-I`): the pixels there are a
/// native view's. Its overlay pass makes no backdrop split and no frame-target copy, and leaves a base frame that did blur
/// alone. Mutations: the overlay half encoded with backdrops (a split and a copy), the flat tint dropped.
@Test @MainActor func aMaterialInTheOverlayDrawsItsFlatTint() throws {
    let f = try Fixture()
    #expect(try f.frame(splitScene()))
    #expect(f.renderer.lastBackdropSplits == 0 && f.renderer.lastFrameTargetCopies == 0 && f.renderer.lastBackdropPasses == 0,
            "the last encode, the overlay's, blurred nothing")
    let inside = f.overlay.pixel(150, 140), outside = f.overlay.pixel(100, 100)
    #expect(inside.a > outside.a + 30, "the flat tint is over the wash: \(inside) against \(outside)")
    // The same material in the BASE half still blurs (a split and a copy): the degrade is the overlay's alone.
    var scene = Scene()
    scene.insert(glassSolid(glassBounds(0, 0, 100, 100), glassHSLA(1, 0, 0)))
    var record = glassRecord(glassBounds(20, 20, 60, 40), tint: glassGray(0.5, alpha: 0.3), radius: 4, sigma: 8)
    record.glassFlags = 0
    scene.insert(record)
    scene.insert(glassSolid(glassBounds(150, 150, 10, 10), glassGray(0, alpha: 0.5)))
    scene.finalize()
    #expect(try f.frame(scene, cut: SceneCut(layer: 0, sequence: 2)))
    // The overlay (a lone rect) is encoded last and resets the counters; a frame with no split shows the base path.
    #expect(try f.frame(scene, cut: nil))
    #expect(f.renderer.lastBackdropSplits == 1, "an unsplit frame blurs its material")
}

/// The overlay drawable is acquired before anything is encoded and its absence fails the frame — never an unsplit draw: the
/// base surface is not drawn into or presented, the answer is `false`. The next frame draws split. Mutation: the failure
/// ignored (the base drawn and presented unsplit).
@Test @MainActor func aSplitFrameWithoutAnOverlayDrawableFailsAndDrawsNothing() throws {
    let f = try Fixture()
    f.overlay.failsNext = true
    #expect(try f.frame(splitScene(material: false)) == false)
    #expect(f.base.presents == 0 && f.base.pixel(50, 50).a == 0, "nothing was drawn or presented")
    #expect(try f.frame(splitScene(material: false)))
    #expect(f.base.presents == 1 && f.overlay.presents == 1 && f.base.pixel(50, 50).a == 255)
    // No overlay surface at all: the same.
    f.window.overlaySurface = nil
    #expect(try f.frame(splitScene(material: false)) == false)
}

/// Both layers present together: with the command buffer on an async frame, inside the transaction (`presentScheduled`) on a
/// synced one, and only a split frame touches the overlay's `presentsWithTransaction`. A frame with no split takes one
/// drawable and leaves the overlay surface alone. Mutations: the overlay presented async on a synced frame, the flag left on.
@Test @MainActor func bothLayersPresentTogetherAndOnlyASplitFrameTouchesTheOverlay() throws {
    let f = try Fixture()
    #expect(try f.frame(splitScene(material: false), synced: false))
    #expect(f.base.presents == 1 && f.overlay.presents == 1 && f.base.scheduledPresents == 0 && f.overlay.scheduledPresents == 0)
    #expect(try f.frame(splitScene(material: false), synced: true))
    #expect(f.base.scheduledPresents == 1 && f.overlay.scheduledPresents == 1, "both in the transaction")
    #expect(f.base.presentsWithTransaction && f.overlay.presentsWithTransaction)
    #expect(f.base.presents == 1 && f.overlay.presents == 1, "and neither also async")
    #expect(try f.frame(splitScene(material: false), synced: false))
    #expect(!f.base.presentsWithTransaction && !f.overlay.presentsWithTransaction, "the next async frame clears both")
    let handed = f.overlay.framesHanded
    #expect(try f.frame(splitScene(material: false), cut: nil))
    #expect(f.overlay.framesHanded == handed && f.overlay.presents == 2, "an unsplit frame takes one drawable")
    #expect(f.window.splitFrames == 3)
}

/// The overlay surface is released after a second with no split frame and the platform told; a window that keeps splitting
/// keeps it; a frame after the release (the platform makes a new one) splits again. Mutations: the watcher never started, the
/// release without the callback, a split frame not refreshing the clock.
@Test @MainActor func theOverlaySurfaceIsReleasedWhenNoFrameSplitsForASecond() async throws {
    let f = try Fixture()
    f.window.idleReleaseDelay = .milliseconds(400)
    var released = 0
    f.window.onOverlayReleased = { released += 1 }
    #expect(try f.frame(splitScene(material: false)))
    // A split frame every 100 ms for 800 ms: the surface stays.
    for _ in 0..<8 {
        try await Task.sleep(for: .milliseconds(100))
        #expect(try f.frame(splitScene(material: false)))
    }
    #expect(f.window.overlaySurface != nil && released == 0)
    // Then frames that are not split: after the delay it is released, once.
    #expect(try f.frame(splitScene(material: false), cut: nil))
    try await Task.sleep(for: .milliseconds(900))
    #expect(f.window.overlaySurface == nil && released == 1, "released once: \(released)")
    #expect(try f.frame(splitScene(material: false), cut: nil))
    #expect(try f.frame(splitScene(material: false)) == false, "no overlay surface: a split frame fails until the platform makes one")
    f.window.overlaySurface = f.overlay
    #expect(try f.frame(splitScene(material: false)))
}
