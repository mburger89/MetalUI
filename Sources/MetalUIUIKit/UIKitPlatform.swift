#if canImport(UIKit)
import UIKit
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIRender

/// The iOS and iPadOS `Platform` (ruling `UK-A`): UIKit windows drawing through Metal.
@MainActor
public final class UIKitPlatform: Platform {
    private let renderer: Renderer
    var windows: [UIKitWindow] = []

    /// A platform whose windows draw with `renderer` (one renderer, so one set of pipelines, for every window).
    public init(renderer: Renderer) { self.renderer = renderer }

    /// Opens a window: one `UIKitWindow` whose host view fills the launched `UIWindow`.
    public func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        let window = UIKitWindow(device: renderer.device, renderer: renderer, title: title)
        windows.append(window)
        UIKitPlatform.current = self
        attachIfLaunched()
        return window
    }

    nonisolated(unsafe) static var current: UIKitPlatform?
    var uiWindow: UIWindow?
    func attachIfLaunched() {
        guard let first = windows.first, let vc = uiWindow?.rootViewController else { return }
        if first.hostView.superview == nil {
            first.hostView.frame = vc.view.bounds
            first.hostView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            vc.view.addSubview(first.hostView)
        }
    }

    /// Runs `UIApplicationMain`; it returns only if the process ends.
    public func run() {
        UIKitPlatform.current = self
        _ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(MetalUIAppDelegate.self))
    }

    /// Does nothing: an iOS app's icon is its bundle's.
    public func setApplicationIcon(_ images: [ImageTexture]) {}
    /// Returns `false`: iOS has no menu bar.
    public func setMenuBar(_ menuBar: PlatformMenuBar) -> Bool { false }
    /// Never called: an iOS app is not asked to quit.
    public var onTerminateRequest: (() -> CloseRequestReply)?
    /// Does nothing: see ``onTerminateRequest``.
    public func replyToTerminateRequest(_ shouldTerminate: Bool) {}
    /// Does nothing: an iOS app does not quit itself.
    public func terminate() {}
    /// Does nothing: the system activates the app.
    public func activate() {}
    /// Not yet called; URL opening arrives with the scene lifecycle.
    public var onOpenURLs: (([String]) -> Void)?
}

final class MetalUIRootViewController: UIViewController {
    override var prefersStatusBarHidden: Bool { true }
}

@MainActor
@objc(MetalUIAppDelegate)
final class MetalUIAppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = MetalUIRootViewController()
        w.makeKeyAndVisible()
        window = w
        UIKitPlatform.current?.uiWindow = w
        UIKitPlatform.current?.attachIfLaunched()
        return true
    }
}
#endif
