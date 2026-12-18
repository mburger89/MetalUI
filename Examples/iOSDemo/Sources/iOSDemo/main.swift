import MetalUI
import MetalUIDemoContent
import Foundation

// The default demo (`MetalUIDemoContent.demoContent()`), as `swift run MetalUIDemo` shows it
// on macOS. On iOS the window fills the scene, so the size here is only the first guess.
#if os(iOS)
MainActor.assumeIsolated {
    do {
        let app = try App()
        // METALUI_SERVICES_DEMO=alert|folder shows the services demo with that presentation raised
        // (the platform services of ruling UK-I); otherwise the default demo.
        let services = ProcessInfo.processInfo.environment["METALUI_SERVICES_DEMO"]
        // METALUI_TOUCH_CONTROLS_DEMO=1 shows the touch controls page (stage 3, record 508) in SwiftUI's iOS look.
        if ProcessInfo.processInfo.environment["METALUI_TOUCH_CONTROLS_DEMO"] == "1" {
            _ = try app.openWindow(title: "MetalUI", size: Size(width: Pixels(820), height: Pixels(1180)),
                                   content: touchControlsDemoContent)
        } else if let services {
            _ = try app.openWindow(title: "MetalUI", size: Size(width: Pixels(390), height: Pixels(844)),
                                   content: servicesDemoContent)
            if services == "alert" { servicesDemoModel.confirmingDelete = true }
            if services == "folder" { servicesDemoModel.importingFolder = true }
        } else {
            _ = try app.openWindow(title: "MetalUI", size: Size(width: Pixels(390), height: Pixels(844)),
                                   content: demoContent)
        }
        app.run()
    } catch {
        fatalError("iOSDemo could not start: \(error)")
    }
}
#else
print("iOSDemo runs on iOS; build it with build-app.sh simulator.")
#endif
