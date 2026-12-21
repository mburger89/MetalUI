#if os(iOS)
import Metal
import MetalUI
import UIKit
@testable import MetalUIUIKit

/// Whether two references are one object. Tests compare an `AnyObject` existential with a class through this and not through
/// `#expect(a === b)`: Xcode 27.1's compiler (Swift 6.4.0.34.1) crashed in SILGen (`invalid conformance in SILGen`, a
/// reabstraction thunk over `AnyObject` and `() -> UIKitTextInputView`) lowering the macro's autoclosures for that shape.
func isSame(_ lhs: AnyObject?, _ rhs: AnyObject?) -> Bool { lhs === rhs }

/// Hosts a `UIKitWindow`'s view in a `UIWindow` of a given size and display scale (a trait
/// override), so a test needs neither an app nor a screen's real scale.
@MainActor
enum UIKitTestSupport {
    enum Failure: Error { case noMetalDevice, notAUIKitWindow }

    /// The hosting windows, kept alive for the test's duration.
    private static var hosts: [UIWindow] = []

    static func window(points: CGSize, scale: CGFloat) throws -> UIKitWindow {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noMetalDevice }
        let platform = UIKitPlatform(renderer: try Renderer(device: device))
        platform.testingApplicationExists = true   // a bare `xctest` has no `UIApplication` (`UR-F`)
        let platformWindow = try platform.openWindow(
            title: "test", size: Size(width: Pixels(Float(points.width)), height: Pixels(Float(points.height))))
        guard let window = platformWindow as? UIKitWindow else { throw Failure.notAUIKitWindow }
        host(window, points: points, scale: scale)
        return window
    }

    /// A MetalUI `App` over the UIKit platform with one `Window` of `content`, hosted like `window(points:scale:)`'s, so the
    /// core's own frames, accessibility tree and requests run over a real `UIKitWindow` (Task 6). No display link: the test draws.
    struct AppRig {
        let app: App
        let window: MetalUI.Window
        let uikit: UIKitWindow
    }

    static func app<Root: Element>(points: CGSize, scale: CGFloat, applicationExists: Bool = true,
                                   content: @escaping @MainActor () -> Root) throws -> AppRig {
        guard let device = MTLCreateSystemDefaultDevice() else { throw Failure.noMetalDevice }
        let platform = UIKitPlatform(renderer: try Renderer(device: device))
        platform.testingApplicationExists = applicationExists   // a bare `xctest` has no `UIApplication`; `false` is a launch before `UIApplicationMain` (`UR-F`)
        let app = App(platform: platform)
        let window = try app.openWindow(title: "test", size: Size(width: Pixels(Float(points.width)), height: Pixels(Float(points.height))),
                                        startsDisplayLink: false, content: content)
        guard let uikit = platform.windows.first else { throw Failure.notAUIKitWindow }
        host(uikit, points: points, scale: scale)
        return AppRig(app: app, window: window, uikit: uikit)
    }

    private static func host(_ window: UIKitWindow, points: CGSize, scale: CGFloat) {
        let host = UIWindow(frame: CGRect(origin: .zero, size: points))
        host.traitOverrides.displayScale = scale
        let controller = UIViewController()
        host.rootViewController = controller
        controller.view.frame = host.bounds
        window.hostView.frame = controller.view.bounds
        window.hostView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.addSubview(window.hostView)
        host.isHidden = false
        host.layoutIfNeeded()
        hosts.append(host)
    }

    /// Resizes the hosting window and lays it out, as a rotation or Stage Manager would.
    static func resize(_ window: UIKitWindow, to points: CGSize) {
        guard let host = window.hostView.window else { return }
        host.frame = CGRect(origin: .zero, size: points)
        host.rootViewController?.view.frame = host.bounds
        host.layoutIfNeeded()
    }
}
#endif
