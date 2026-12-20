import Metal
import simd

/// One render destination for a frame.
///
/// Deliberately a list of views with an explicit projection rather than a bare
/// drawable: a stereo backend later returns two views with per-eye matrices and
/// a rate map, and the renderer needs no change (spec 3.2).
public struct SurfaceView {
    /// The texture the view is drawn into.
    public var colorTexture: any MTLTexture
    /// The viewport within the texture.
    public var viewport: MTLViewport
    /// The projection from scaled pixels to clip space.
    public var projection: simd_float4x4
    /// A variable rasterization rate map, if the view uses one.
    public var rasterizationRateMap: (any MTLRasterizationRateMap)?

    /// A view into `colorTexture`.
    public init(colorTexture: any MTLTexture,
                viewport: MTLViewport,
                projection: simd_float4x4 = matrix_identity_float4x4,
                rasterizationRateMap: (any MTLRasterizationRateMap)? = nil) {
        self.colorTexture = colorTexture
        self.viewport = viewport
        self.projection = projection
        self.rasterizationRateMap = rasterizationRateMap
    }
}

/// One frame's destinations: one view for a window, and its scale factor.
public struct SurfaceFrame {
    /// The views to draw the scene into.
    public var views: [SurfaceView]
    /// Device pixels per point for this frame.
    public var scaleFactor: Float
    /// A frame of `views` at `scaleFactor`.
    public init(views: [SurfaceView], scaleFactor: Float) {
        self.views = views
        self.scaleFactor = scaleFactor
    }
}

/// Where a `MetalWindowRenderer` draws: acquires each frame's destinations and
/// presents them (`RS-B`).
@MainActor
public protocol RenderSurface: AnyObject {
    /// Acquire this frame's destinations. Throwing is an ordinary condition
    /// (no drawable available); the caller skips the frame and stays dirty.
    func nextFrame() throws -> SurfaceFrame
    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer)
    /// ``present(_:in:)`` that also reports when the frame reached the screen (`FP-F`): `onPresented` gets the
    /// drawable's `presentedTime` in seconds (`CACurrentMediaTime`'s clock; 0 when the frame was dropped), on
    /// an arbitrary thread. The default presents without reporting.
    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer,
                 onPresented: (@Sendable (_ presentedTime: Double) -> Void)?)
    /// Whether a frame should wait, by being skipped, while the GPU holds too many earlier frames (`FP-X`): `true` only for a
    /// surface whose drawables come from a bounded pool the main thread would block on (`CAMetalLayer.nextDrawable()`).
    /// **Defaulted to `false`**: an offscreen or texture surface, a test's and SDL's, never gates.
    var limitsFramesInFlight: Bool { get }
}

extension RenderSurface {
    /// Never skips a frame for the GPU's backlog (`FP-X`).
    public var limitsFramesInFlight: Bool { false }

    /// Presents without reporting (`FP-F`).
    public func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer,
                        onPresented: (@Sendable (_ presentedTime: Double) -> Void)?) {
        present(frame, in: commandBuffer)
    }
}

/// A surface whose drawable can be presented inside the current Core Animation transaction (`NV-E`, record 490): the AppKit
/// layer surface. A frame that moves a hosted native view presents this way, so the view's frame and the pixels beside it
/// land in one commit; every other frame presents as it always did. `package`: SDL's surfaces have no transaction.
package protocol TransactionPresentingSurface: RenderSurface {
    /// `CAMetalLayer.presentsWithTransaction`. Set for a frame that moves hosted views, cleared for the next one that does not.
    var presentsWithTransaction: Bool { get set }
    /// Presents `frame`'s drawable **now**. The caller has already committed the command buffer and waited until it was
    /// scheduled (`waitUntilScheduled`), which Core Animation requires of a transactional present. `onPresented` is
    /// `present(_:in:onPresented:)`'s handler (`FP-F`).
    func presentScheduled(_ frame: SurfaceFrame, onPresented: (@Sendable (_ presentedTime: Double) -> Void)?)
}

/// Why a surface could not supply a frame.
public enum RenderSurfaceError: Error, CustomStringConvertible {
    case noDrawableAvailable
    public var description: String { "no drawable available this frame" }
}
