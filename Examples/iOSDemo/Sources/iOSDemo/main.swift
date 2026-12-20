import MetalUI
import MetalUIDemoContent
import Foundation

// The default demo (`MetalUIDemoContent.demoContent()`), as `swift run MetalUIDemo` shows it
// on macOS. On iOS the window fills the scene, so the size here is only the first guess.
#if os(iOS)
MainActor.assumeIsolated {
    do {
        let app = try App()
        let environment = ProcessInfo.processInfo.environment
        var lastWindow: Window?
        let size = Size(width: Pixels(390), height: Pixels(844))
        // METALUI_SERVICES_DEMO=alert|folder shows the services demo with that presentation raised
        // (the platform services of ruling UK-I). METALUI_DEMO=<name> shows another demo, for the VoiceOver harness
        // (docs/probes/ios/voiceover): a11y, controls, menus, markdown, table, outline, lazy, text; otherwise the default demo.
        // METALUI_TOUCH_CONTROLS_DEMO=1 shows the touch controls page (stage 3, record 508) in SwiftUI's iOS look.
        if environment["METALUI_TOUCH_CONTROLS_DEMO"] == "1" {
            lastWindow = try app.openWindow(title: "MetalUI", size: Size(width: Pixels(820), height: Pixels(1180)),
                                            content: touchControlsDemoContent)
        } else if let services = environment["METALUI_SERVICES_DEMO"] {
            lastWindow = try app.openWindow(title: "MetalUI", size: size, content: servicesDemoContent)
            if services == "alert" { servicesDemoModel.confirmingDelete = true }
            if services == "folder" { servicesDemoModel.importingFolder = true }
        } else {
            // METALUI_BLOCK_EDITOR_DEMO=1 and METALUI_TEXT_INPUT_DEMO=1 are the desktop demos' switches, kept here (iOS stage 2, Task 13).
            let named = environment["METALUI_DEMO"]
                ?? (environment["METALUI_NATIVE_VIEW_DEMO"] == "1" ? "native" : environment["METALUI_BLOCK_EDITOR_DEMO"] == "1" ? "blocks" : environment["METALUI_TEXT_INPUT_DEMO"] == "1" ? "text" : nil)
            switch named {
            case "a11y":
                lastWindow = try app.openWindow(title: "MetalUI", size: size, content: accessibilityWalkContent)
                raiseWalkPresentationFromTheEnvironment()
            case "controls": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: controlsDemoContent)
            case "menus": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: menusDemoContent)
            case "markdown": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: markdownDemoContent)
            case "table": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: tableDemoContent)
            case "outline": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: outlineDemoContent)
            case "lazy": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: lazyContainersDemoContent)
            case "text": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: textInputDemoContent)
            case "blocks": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { blockEditorDemoContent() })
            case "terminal": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { loopbackTerminalContent() })
            case "code": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { codeViewDemoContent() })
            case "fields": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { FieldsPage() } })
            case "bottom": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { BottomFieldPage() } })
            case "bar": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { BarPage() } })
            case "native": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { NativeViewsPage() } })
            case "sheet": lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { SheetPage() } })
            case "p1":
                lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { P1Page(text: environment["TEXT"] ?? "hello wonderful world") } })
            case "p6":
                FrameReports.shared.mode = environment["CASE"] ?? "plain"
                FrameReports.shared.install()
                lastWindow = try app.openWindow(title: "MetalUI", size: size, content: { flowRoot { P6Page(mode: FrameReports.shared.mode) } })
            default: lastWindow = try app.openWindow(title: "MetalUI", size: size, content: demoContent)
            }
        }
        if environment["METALUI_FLOW_TIMING"] == "1", let window = lastWindow { installFlowTiming(on: window) }
        if environment["PROBE_LOG"] != nil { TextInputWatcher.shared.start() }
        app.run()
    } catch {
        fatalError("iOSDemo could not start: \(error)")
    }
}
#else
print("iOSDemo runs on iOS; build it with build-app.sh simulator.")
#endif
