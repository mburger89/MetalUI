// AppKit/SwiftUI probe: what AppKit does when the last window closes, by the delegate's
// `applicationShouldTerminateAfterLastWindowClosed` answer (ruling AS-X, record 502).
// (A) Answer false, absent or true: does the app keep running after its only window closes? (B) After the close, a
// reopen (`open -a`) reaches `applicationShouldHandleReopen` with hasVisibleWindows=false, and a window made in that
// handler shows. (C) A SwiftUI `WindowGroup` app (-DSWIFTUI): does it stay after its last window closes?
//
// HOW TO RUN. A bundle, so `open -a` reaches it. For each mode N in FALSE ABSENT TRUE SUI:
//   mkdir -p /tmp/ap/$N.app/Contents/MacOS; swiftc -parse-as-library -swift-version 5 THIS_FILE [-DSWIFTUI for SUI]
//   -o /tmp/ap/$N.app/Contents/MacOS/p; an Info.plist with CFBundleIdentifier probe.ap.$N, CFBundleExecutable p,
//   CFBundlePackageType APPL. Launch `open -n -g --env PROBE_MODE=$N /tmp/ap/$N.app`; the window closes itself at
//   2 s; at 4 s run `open -g -a /tmp/ap/$N.app` (a reopen); the app exits itself at 9 s. The log is /tmp/ap/$N.log.
// Window arms read `isVisible`, which wants an unlocked screen: see the record for the session each output came from.
//
// RECORDED OUTPUT (macOS 27.2, two identical runs of every mode; policy=0 everywhere, elided):
//  FALSE (delegate answers false) and ABSENT (no such method), identical: launched windows=1 visibleWindows=1; closed
//    last window visibleWindows=0; [FALSE only: "asked applicationShouldTerminateAfterLastWindowClosed, answering
//    false"]; 1.5 s after the close windows=0 (ALIVE); reopen: hasVisibleWindows=false; the handler's window shows
//    (visibleWindows=1) and is still there 2 s later; the app exits itself at 9 s.
//  TRUE: launched, closed last window, "asked ..., answering true", then "applicationWillTerminate (the app ended)".
//  SUI (SwiftUI WindowGroup, adaptor delegate answering true): launched; closed last window; alive 1.5 s later
//    (windows=0); reopen: hasVisibleWindows=false; windows=1 visibleWindows=1 after (the scene opened a new one).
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
    log("\(tag): policy=\(a.activationPolicy().rawValue) windows=\(a.windows.count) visibleWindows=\(a.windows.filter(\.isVisible).count)")
}
func makeWindow() -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.titled, .closable],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.makeKeyAndOrderFront(nil)
    return w
}

#if !SWIFTUI
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) {
        window = makeWindow()
        snapshot("launched")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.window?.close(); self.window = nil; snapshot("closed last window") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { snapshot("alive 1.5 s after the close") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { snapshot("alive after the reopen") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { log("exiting itself"); exit(0) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log("reopen: hasVisibleWindows=\(flag)")
        window = makeWindow()
        snapshot("reopen handler made a window")
        return true
    }
    func applicationWillTerminate(_ n: Notification) { log("applicationWillTerminate (the app ended)") }
    // FALSE and TRUE answer it; ABSENT is a run of a delegate class without this method (see `AbsentDelegate`).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        log("asked applicationShouldTerminateAfterLastWindowClosed, answering \(mode == "TRUE")")
        return mode == "TRUE"
    }
}
@MainActor final class AbsentDelegate: NSObject, NSApplicationDelegate {
    let inner = Delegate()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) { inner.applicationDidFinishLaunching(n) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        inner.applicationShouldHandleReopen(sender, hasVisibleWindows: flag)
    }
    func applicationWillTerminate(_ n: Notification) { log("applicationWillTerminate (the app ended)") }
}
@main @MainActor struct Main {
    static func main() {
        let delegate: NSApplicationDelegate = mode == "ABSENT" ? AbsentDelegate() : Delegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.run()
    }
}
#else
@main struct P: App {
    @NSApplicationDelegateAdaptor(SD.self) var sd
    var body: some Scene { WindowGroup { Text("probe").frame(width: 200, height: 100) } }
}
@MainActor final class SD: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { snapshot("launched") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApplication.shared.windows.first?.close(); snapshot("closed last window") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { snapshot("alive 1.5 s after the close") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { snapshot("alive after the reopen") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { log("exiting itself"); exit(0) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        log("reopen: hasVisibleWindows=\(flag)"); return true
    }
    func applicationWillTerminate(_ n: Notification) { log("applicationWillTerminate (the app ended)") }
}
#endif
