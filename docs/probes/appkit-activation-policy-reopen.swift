// AppKit/SwiftUI probe: activation policy switching and the reopen event (ruling AS-W, record 500).
// (A) Does `.accessory` -> `.regular` at runtime give the app the menu bar without an activate, and what does an
// activate add? (B) What does `applicationShouldHandleReopen(_:hasVisibleWindows:)` report, and what does
// returning true or false do (no window / ordered out / miniaturized)? (C) What does a SwiftUI `WindowGroup` app
// do on the same reopen with its window closed?
//
// HOW TO RUN. A probe is a bundle so `open -a` and `tell application id` reach it. For mode in AK (AppKit) and
// SUI (-DSWIFTUI): mkdir -p /tmp/ap/$N.app/Contents/MacOS; swiftc -parse-as-library -swift-version 5 THIS_FILE
// [-DSWIFTUI] -o /tmp/ap/$N.app/Contents/MacOS/p; an Info.plist with CFBundleIdentifier probe.ap.$N,
// CFBundleExecutable p, CFBundlePackageType APPL. The mode is the env var PROBE_MODE, passed with
// `open -n --env PROBE_MODE=<mode> /tmp/ap/AK.app` (`-g` for a background launch); the log is /tmp/ap/<mode>.log.
//   (A) POLICY: timer-driven switches. (A2) REOPENPOLICY_TRUE_NOACT / _ACT: launch `.accessory` with `open -g`,
//   then reopen with `open -a /tmp/ap/AK.app` (a user-like reopen) or `osascript -e 'tell application id
//   "probe.ap.AK" to reopen'` (no activation).
//   (B) REOPEN_{TRUE,FALSE}_{NONE,HIDDEN,MINI}: launch regular, wait 4 s, `open -a /tmp/ap/AK.app`.
//   (C) SUI with PROBE_MODE=SWIFTUI: window closed after 2 s, `open -a /tmp/ap/SUI.app` at 6 s.
// Quit what you launch (every probe exits itself after 10-14 s).
//
// RECORDED OUTPUT (macOS 27.2, two identical runs of every arm unless noted; menuBarOwner/frontmost elided):
//  (A) POLICY, timer-driven, activate(ignoringOtherApps:) and activate() each tried after the switch: policy 1 ->
//      0 at the switch, isActive false throughout, runningIsActive false, menu bar owner and frontmost stay the
//      user's app. A programmatic activate with no user event is REFUSED, so it adds nothing.
//  (A2) `open -a` of the running accessory app, REOPENPOLICY_TRUE_NOACT and _ACT alike: the handler is entered
//      with policy=0 ALREADY, isActive=true, menuBarOwner=probe.ap.AK (LaunchServices made it regular and
//      activated it). osascript reopen: policy=1 at entry, our switch gives policy=0, isActive false (no
//      activation, with or without our activate call).
//  (B) no visible window, `open -a`: `reopen: hasVisibleWindows=false` and, returning true or false, nothing
//      changes (visibleWindows 0 before and after, NONE and HIDDEN both). Miniaturized window:
//      `hasVisibleWindows=true` (it counts as visible); returning true -> visibleWindows 1, miniaturized 0
//      (deminiaturized); returning false -> miniaturized 1 stays.
//  (C) SwiftUI WindowGroup, delegate adaptor answering true: hasVisibleWindows=false, the scene opens a NEW
//      window ("swiftui window appeared again", visibleWindows 1 after).
import AppKit
#if SWIFTUI
import SwiftUI
#endif

let mode = ProcessInfo.processInfo.environment["PROBE_MODE"] ?? ""
let logPath = "/tmp/ap/\(mode).log"
func log(_ s: String) {
    let line = s + "\n"
    if let h = FileHandle(forWritingAtPath: logPath) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { FileManager.default.createFile(atPath: logPath, contents: line.data(using: .utf8)) }
}
func snapshot(_ tag: String) {
    let a = NSApplication.shared
    log("\(tag): policy=\(a.activationPolicy().rawValue) isActive=\(a.isActive) menuBarOwner=\(NSWorkspace.shared.menuBarOwningApplication?.bundleIdentifier ?? "nil") frontmost=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil") runningIsActive=\(NSRunningApplication.current.isActive) mainMenuItems=\(a.mainMenu?.items.count ?? -1) visibleWindows=\(a.windows.filter(\.isVisible).count) miniaturized=\(a.windows.filter(\.isMiniaturized).count)")
}

#if !SWIFTUI
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    var answer = true
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log("reopen: hasVisibleWindows=\(flag) returning \(answer)")
        if mode.hasPrefix("REOPENPOLICY") {
            snapshot("reopen handler entry")
            NSApplication.shared.setActivationPolicy(.regular)
            if mode.hasSuffix("ACT") { NSApplication.shared.activate(ignoringOtherApps: true) }
            snapshot("reopen handler after switch")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { snapshot("reopen +1.5s") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { snapshot("after reopen") }
        return answer
    }
}
@main enum Probe {
    @MainActor static func main() {
        try? FileManager.default.createDirectory(atPath: "/tmp/ap", withIntermediateDirectories: true)
        try? FileManager.default.removeItem(atPath: logPath)
        let app = NSApplication.shared
        let delegate = Delegate()
        delegate.answer = mode.contains("TRUE")
        app.delegate = delegate
        let menu = NSMenu(); let item = NSMenuItem(); menu.addItem(item)
        let sub = NSMenu(); sub.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); item.submenu = sub
        app.mainMenu = menu
        func quit(after s: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { snapshot("end"); exit(0) } }
        if mode.hasPrefix("REOPENPOLICY") {
            app.setActivationPolicy(.accessory); snapshot("launch accessory"); quit(after: 10)
        } else if mode == "POLICY" {
            app.setActivationPolicy(.accessory)
            DispatchQueue.main.async {
                snapshot("launch accessory")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    app.setActivationPolicy(.regular); snapshot("regular, no activate (immediate)")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        snapshot("regular, no activate (+1s)")
                        app.activate(ignoringOtherApps: true); snapshot("activate(ignoringOtherApps:) called (immediate)")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { snapshot("after activate(ignoringOtherApps:) (+1s)")
                            app.activate(); snapshot("activate() called (immediate)")
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { snapshot("after activate() (+1s)"); app.setActivationPolicy(.accessory); snapshot("back to accessory"); quit(after: 1) } }
                    }
                }
            }
        } else {
            app.setActivationPolicy(.regular)
            let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if mode.contains("HIDDEN") { w.orderOut(nil) }
                if mode.contains("MINI") { w.miniaturize(nil) }
                if mode.contains("NONE") { w.close() }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { snapshot("before reopen") }
            }
            quit(after: 12)
        }
        app.run()
    }
}
#else
#if SWIFTUI
@MainActor final class SUIDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log("swiftui delegate reopen: hasVisibleWindows=\(flag) returning true")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { snapshot("swiftui after reopen") }
        return true
    }
}
nonisolated(unsafe) var didSetup = false
@main struct SUIProbe: App {
    @NSApplicationDelegateAdaptor(SUIDelegate.self) var delegate
    init() { try? FileManager.default.createDirectory(atPath: "/tmp/ap", withIntermediateDirectories: true); try? FileManager.default.removeItem(atPath: logPath) }
    var body: some Scene {
        WindowGroup { Text("probe").frame(width: 200, height: 100).onAppear {
            guard !didSetup else { log("swiftui window appeared again"); return }
            didSetup = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { snapshot("swiftui launched"); NSApp.windows.filter(\.isVisible).forEach { $0.close() }; DispatchQueue.main.asyncAfter(deadline: .now() + 1) { snapshot("swiftui window closed") } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 14) { exit(0) }
        } }
    }
}
#endif
#endif
