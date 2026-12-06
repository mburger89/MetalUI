import MetalUI
import MetalUIDemoContent

// The default demo (`MetalUIDemoContent.demoContent()`), as `swift run MetalUIDemo` shows it
// on macOS. On iOS the window fills the scene, so the size here is only the first guess.
#if os(iOS)
MainActor.assumeIsolated {
    do {
        let app = try App()
        _ = try app.openWindow(title: "MetalUI", size: Size(width: Pixels(390), height: Pixels(844)),
                               content: demoContent)
        app.run()
    } catch {
        fatalError("iOSDemo could not start: \(error)")
    }
}
#else
print("iOSDemo runs on iOS; build it with build-app.sh simulator.")
#endif
