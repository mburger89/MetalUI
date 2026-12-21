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

    /// Stands in for the process having (`true`) or not having (`false`) a `UIApplication`, for the windows opened after it is set; `nil`
    /// asks UIKit. The tests run under a bare `xctest` with no application (`UR-F`, ``UIKitLayerSurface``).
    package var testingApplicationExists: Bool?

    /// Opens a window: one `UIKitWindow` whose host view fills the launched `UIWindow`. Throws
    /// ``UIKitPlatformError/oneSceneOnly`` while a window exists (`UK-A`, `UK-C`).
    public func openWindow(title: String, size: Size<Pixels>) throws -> any PlatformWindow {
        guard windows.isEmpty else { throw UIKitPlatformError.oneSceneOnly }
        let window = UIKitWindow(device: renderer.device, renderer: renderer, title: title)
        window.surface.applicationExistsOverride = testingApplicationExists
        window.applyScenePhase(lastScenePhase)   // a window opened while backgrounded starts `.background`
        window.onDidClose = { [weak self, weak window] in
            guard let self, let window else { return }
            self.windows.removeAll { $0 === window }
        }
        windows.append(window)
        UIKitPlatform.current = self
        attachIfLaunched()
        return window
    }

    nonisolated(unsafe) static var current: UIKitPlatform?
    var uiWindow: UIWindow?
    /// The host view of the first window that is not in a view hierarchy yet (what a connecting scene shows).
    var firstUnattachedHostView: UIView? { windows.first { $0.hostView.superview == nil }?.hostView }

    func attachIfLaunched() {
        guard let first = windows.first, let vc = uiWindow?.rootViewController else { return }
        if first.hostView.superview == nil && vc.view !== first.hostView {
            first.hostView.frame = vc.view.bounds
            first.hostView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            vc.view.addSubview(first.hostView)
        }
    }

    /// Runs `UIApplicationMain`; it returns only if the process ends.
    public func run() {
        UIKitPlatform.current = self
        _ = UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(UIKitApplicationDelegate.self))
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
    /// Called with the URLs the system asks the app to open (a link, a document); URLs that arrive before a
    /// handler is set are kept and delivered, in order, when it is (ruling `UK-C`).
    public var onOpenURLs: (([String]) -> Void)? {
        didSet {
            guard let onOpenURLs, !parkedURLs.isEmpty else { return }
            let parked = parkedURLs
            parkedURLs = []
            for batch in parked { onOpenURLs(batch) }
        }
    }
    private var parkedURLs: [[String]] = []

    /// Delivers `urls` to ``onOpenURLs``, or parks them until it is set.
    func receiveURLs(_ urls: [String]) {
        guard !urls.isEmpty else { return }
        if let onOpenURLs { onOpenURLs(urls) } else { parkedURLs.append(urls) }
    }

    /// The scene's phase changed: tells its window.
    func scenePhaseChanged(_ phase: PlatformScenePhase) {
        lastScenePhase = phase
        windows.first?.applyScenePhase(phase)
    }
    /// The scene's last phase, applied to a window opened later.
    private(set) var lastScenePhase: PlatformScenePhase = .active

    /// The scene was disconnected: its window closes.
    func sceneDisconnected() {
        guard let window = windows.first else { return }
        windows.removeAll { $0 === window }
        window.onClose?()
    }
}

/// What `UIKitPlatform` refuses.
public enum UIKitPlatformError: Error, Sendable {
    /// A second window was opened: stage 1 supports one scene, so one window (ruling `UK-A`).
    case oneSceneOnly
}
#endif
