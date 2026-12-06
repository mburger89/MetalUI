#if canImport(UIKit)
import UIKit
import Metal
import QuartzCore
import MetalUICore
import MetalUIRender

/// The `CAMetalLayer` a window draws into (the AppKit backend's `MetalLayerSurface` without
/// AppKit): it hands the renderer one drawable a frame and presents it with the frame's
/// command buffer.
@MainActor
final class UIKitLayerSurface: RenderSurface {
    let layer: CAMetalLayer
    private var currentDrawable: (any CAMetalDrawable)?
    /// While `true` no drawable is handed out, so `beginFrame()` answers `nil` and nothing is encoded: the scene
    /// is in the background, where the system forbids GPU work (ruling `UK-C`).
    var isSuspended = false

    init(device: any MTLDevice) {
        layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = Renderer.pixelFormat
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        layer.framebufferOnly = true
    }

    func resize(pixelSize: CGSize, scaleFactor: CGFloat) {
        layer.drawableSize = pixelSize
        layer.contentsScale = scaleFactor
    }

    func nextFrame() throws -> SurfaceFrame {
        guard !isSuspended, let drawable = layer.nextDrawable() else { throw RenderSurfaceError.noDrawableAvailable }
        currentDrawable = drawable
        let view = SurfaceView(
            colorTexture: drawable.texture,
            viewport: MTLViewport(originX: 0, originY: 0, width: Double(drawable.texture.width),
                                  height: Double(drawable.texture.height), znear: 0, zfar: 1))
        return SurfaceFrame(views: [view], scaleFactor: Float(layer.contentsScale))
    }

    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer) {
        present(frame, in: commandBuffer, onPresented: nil)
    }

    func present(_ frame: SurfaceFrame, in commandBuffer: any MTLCommandBuffer,
                 onPresented: (@Sendable (Double) -> Void)?) {
        if let drawable = currentDrawable {
            // `FP-F`: before the present, so the handler is attached to this frame's drawable.
            // The iPhoneOS SDK's `MTLDrawable` has `addPresentedHandler` (iOS 10.3); the iPhoneSimulator
            // SDK's header (27.2) does not declare it, so on the simulator present times go unreported.
            #if !targetEnvironment(simulator)
            if let onPresented {
                drawable.addPresentedHandler { onPresented($0.presentedTime) }
            }
            #else
            _ = onPresented
            #endif
            commandBuffer.present(drawable)
            currentDrawable = nil
        }
    }
}
#endif
