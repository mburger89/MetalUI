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
    fileprivate var currentDrawable: (any CAMetalDrawable)?
    /// While `true` no drawable is handed out, so `beginFrame()` answers `nil` and nothing is encoded: the scene
    /// is in the background, where the system forbids GPU work (ruling `UK-C`).
    var isSuspended = false
    /// How many drawables were presented inside the transaction — test observability (`NV-E`).
    fileprivate(set) var transactionPresents = 0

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

    /// Whether the process has a `UIApplication` (`UR-F`). `App.openWindow` draws its first frame inside `main`, before `UIApplicationMain`;
    /// every gesture recognizer made in that frame (a hosted scroll view's pan, a web view's, the host's own) was made while UIKit had no
    /// application, so it never joined a gesture environment, and the first touch on it threw. A frame built before the application exists
    /// is declined (`nextFrame` throws, `beginFrame()` answers `nil`, the window stays dirty), so nothing is built until the display link
    /// first ticks inside the run loop. The tests run under a bare `xctest` with no application at all, so they stand in for one: set by
    /// `UIKitPlatform.testingApplicationExists`.
    var applicationExistsOverride: Bool?
    private var applicationHasStarted = false
    private var applicationExists: Bool {
        if let forced = applicationExistsOverride { return forced }
        if applicationHasStarted { return true }
        // `UIApplication.shared` is declared non-null and traps before `UIApplicationMain`; the selector answers nil there.
        applicationHasStarted = UIApplication.perform(NSSelectorFromString("sharedApplication")) != nil
        return applicationHasStarted
    }

    func nextFrame() throws -> SurfaceFrame {
        guard applicationExists else { throw RenderSurfaceError.noDrawableAvailable }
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

/// `NV-E` on UIKit (`UR-D`): a frame that moves hosted views presents inside the Core Animation transaction, every other frame as it
/// always did.
extension UIKitLayerSurface: TransactionPresentingSurface {
    /// `CAMetalLayer.presentsWithTransaction`: on for a frame that moves hosted views, off otherwise.
    var presentsWithTransaction: Bool {
        get { layer.presentsWithTransaction }
        set { layer.presentsWithTransaction = newValue }
    }

    /// Presents the drawable **now**: the renderer has committed the command buffer and waited until it was scheduled.
    func presentScheduled(_ frame: SurfaceFrame, onPresented: (@Sendable (Double) -> Void)?) {
        guard let drawable = currentDrawable else { return }
        // `FP-F`, as `present(_:in:onPresented:)`: the simulator's SDK has no `addPresentedHandler`.
        #if !targetEnvironment(simulator)
        if let onPresented {
            drawable.addPresentedHandler { onPresented($0.presentedTime) }
        }
        #else
        _ = onPresented
        #endif
        drawable.present()
        currentDrawable = nil
        transactionPresents += 1
    }
}
#endif
