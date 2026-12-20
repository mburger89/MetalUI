#if canImport(UIKit)
import UIKit
import MetalUIPlatform

extension PlatformScenePhase {
    /// The phase of a scene's activation state (ruling `UK-C`).
    init(_ state: UIScene.ActivationState) {
        switch state {
        case .foregroundActive: self = .active
        case .foregroundInactive: self = .inactive
        // An `.unattached` scene (not yet connected) is not on screen, so it is `.background`; `willConnectTo` then
        // applies the real state.
        case .background, .unattached: self = .background
        @unknown default: self = .background
        }
    }
}

/// The root view controller of the scene's one window (ruling `UK-C`): its `view` is the MetalUI window's host
/// view when one was open at connection, and the status bar is visible.
final class UIKitViewController: UIViewController {
    private let host: UIView?

    init(hostView: UIView?) {
        host = hostView
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() { view = host ?? UIView() }
    override var prefersStatusBarHidden: Bool { false }
}

/// The application delegate `UIKitPlatform.run()` names (ruling `UK-C`): it hands every connecting scene the
/// ``UIKitSceneDelegate`` configuration, so the scene lifecycle drives the window.
@MainActor
@objc(MetalUIAppDelegate)
final class UIKitApplicationDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "MetalUI", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = UIKitSceneDelegate.self
        return configuration
    }
}

/// The one scene's delegate (ruling `UK-C`): it makes the `UIWindow` and the root view controller, and maps the
/// scene's lifecycle to scene phases, `onClose` and `onOpenURLs`.
@MainActor
@objc(MetalUISceneDelegate)
final class UIKitSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene, let platform = UIKitPlatform.current else { return }
        let uiWindow = MetalUIUIWindow(windowScene: windowScene)
        uiWindow.rootViewController = UIKitViewController(hostView: platform.firstUnattachedHostView)
        uiWindow.makeKeyAndVisible()
        window = uiWindow
        platform.uiWindow = uiWindow
        platform.attachIfLaunched()
        platform.scenePhaseChanged(PlatformScenePhase(scene.activationState))
        platform.receiveURLs(connectionOptions.urlContexts.map { $0.url.absoluteString })
    }

    func sceneDidBecomeActive(_ scene: UIScene) { UIKitPlatform.current?.scenePhaseChanged(.active) }
    func sceneWillResignActive(_ scene: UIScene) { UIKitPlatform.current?.scenePhaseChanged(.inactive) }
    func sceneWillEnterForeground(_ scene: UIScene) { UIKitPlatform.current?.scenePhaseChanged(.inactive) }
    func sceneDidEnterBackground(_ scene: UIScene) { UIKitPlatform.current?.scenePhaseChanged(.background) }
    func sceneDidDisconnect(_ scene: UIScene) { UIKitPlatform.current?.sceneDisconnected() }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        UIKitPlatform.current?.receiveURLs(URLContexts.map { $0.url.absoluteString })
    }
}
#endif
