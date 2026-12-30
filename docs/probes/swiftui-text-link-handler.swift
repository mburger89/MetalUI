// SwiftUI probe for Bismuth gap G1 (one handler object for text links): what SwiftUI itself does on hover over a
// link run, with `.help` around link text, with a context menu on link text, and what the DEFAULT `OpenURLAction`
// does with a `file:` and a custom-scheme destination. Companion of `swiftui-text-links.swift` (arm ids LK/AX there).
//
// HOW TO RUN (no computer use; nothing may be opened). The sandbox profile denies every LaunchServices open, and the
// probe also replaces every `NSWorkspace` open method with a recorder, so no app, Finder or browser starts:
//
//   xcrun swiftc -swift-version 6 docs/probes/swiftui-text-link-handler.swift -o /tmp/g1-probe
//   sandbox-exec -p '(version 1)(allow default)(deny lsopen)' /tmp/g1-probe > /tmp/g1-1.txt   (twice, then `cmp`)
//
// Without the sandbox the probe refuses to run the arms that reach the system action (D arms).
//
// RECORDED 2026-12-29, sandboxed as above, run twice: stdout byte-identical.
//
//   replaced NSWorkspace methods: activateFileViewerSelectingURLs: openURL: openURL:configuration:completionHandler: openURL:options:configuration:error: openURLs:withApplicationAtURL:configuration:completionHandler:
//   --- H: what hovering changes
//     H0 CONTROL: .onHover + underline, synthetic move: pixelsChanged=false
//     H1 bare markdown link, pointer moved onto it: pixelsChanged=false,cursor=other
//   --- T: help on link text
//     T1 Text(link).help("whole"): AXStaticText help=whole; AXLink help=nil
//     T2 AttributedString run with .toolTip (AppKit scope) on the link: AXStaticText help=nil; AXLink help=nil
//   --- M: context menus on link text
//     M0 bare markdown link: on-link: no menu
//     M1 .contextMenu on the Text: on-link: _TtGC4main14FirstMouseHo: Mine
//     M2 .textSelection(.enabled): on-link: SwiftUI.AppKitTextIntera: Cut|Copy|Paste|Paste and Match Style|Font|Spelling and Grammar|Substitutions|Transformations|Speech|Writing Direction|Layout Orientation
//     M3 .textSelection(.enabled).contextMenu: on-link: SwiftUI.AppKitTextIntera: Cut|Copy|Paste|Paste and Match Style|Font|Spelling and Grammar|Substitutions|Transformations|Speech|Writing Direction|Layout Orientation
//   --- D: the default OpenURLAction (every NSWorkspace open is recorded, none performed)
//     D0 default action, https:: NSWorkspace.openURL:configuration https
//     D1 default action, file: (a text file of the probe's own): -
//     D2 default action, custom scheme: NSWorkspace.openURL:configuration metalui-g1-nobody
//     D3 custom action returning .systemAction, file:: handler file,NSWorkspace.openURL:configuration file
//     D4 custom action returning .systemAction, custom scheme: handler metalui-g1-nobody,NSWorkspace.openURL:configuration metalui-g1-nobody
//
// READING. H is NOT measured: the control (H0) saw no hover either (no `hover` line, no pixel change), so a synthetic
// move does not reach SwiftUI's hover here. T: `.help` on the `Text` is the static text's help, not the link's; an
// AppKit `toolTip` run attribute publishes no help. M: a bare link has no menu (`menu(for:)`), `.contextMenu` on the
// `Text` answers on the link, a selectable `Text` answers with its own editing menu (titles as built, not as shown).
// D: the default action hands https and a custom scheme to `NSWorkspace.openURL(_:configuration:)`; for `file:` no
// recorded `NSWorkspace` method was called (dropped, or a route this recorder does not see: not told apart); a
// custom action returning `.systemAction` does hand `file:` to `NSWorkspace`.

import SwiftUI
import AppKit
import ObjectiveC

final class FirstMouseHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

enum Log {
    nonisolated(unsafe) static var lines: [String] = []
    static func add(_ s: String) { lines.append(s) }
    static func take() -> String {
        defer { lines = [] }
        return lines.isEmpty ? "-" : lines.joined(separator: ",")
    }
}

@MainActor func spin(_ s: Double = 0.15) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

/// The action every arm installs: logs the URL and swallows it (never `.systemAction`).
let logging = OpenURLAction { url in Log.add("open \(url.absoluteString)"); return .handled }

@MainActor func makeWindow<V: View>(_ view: V, size: CGFloat = 200) -> NSWindow {
    let w = KeyWindow(contentRect: CGRect(x: 200, y: 200, width: size, height: size),
                      styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let host = FirstMouseHost(rootView: view.environment(\.openURL, logging))
    w.contentView = host
    host.layoutSubtreeIfNeeded()
    w.makeKeyAndOrderFront(nil)
    spin(0.3)
    return w
}

@MainActor func mouse(_ w: NSWindow, _ t: NSEvent.EventType, _ p: CGPoint, count: Int = 1) {
    let pressure: Float = (t == .leftMouseUp || t == .rightMouseUp) ? 0 : 1
    let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: w.windowNumber, context: nil, eventNumber: 0,
                               clickCount: count, pressure: pressure)!
    w.sendEvent(e)
}

@MainActor func click(_ w: NSWindow, at p: CGPoint) {
    mouse(w, .leftMouseDown, p); spin(0.05); mouse(w, .leftMouseUp, p); spin()
}

@MainActor func doubleClick(_ w: NSWindow, at p: CGPoint) {
    mouse(w, .leftMouseDown, p, count: 1); spin(0.02); mouse(w, .leftMouseUp, p, count: 1); spin(0.02)
    mouse(w, .leftMouseDown, p, count: 2); spin(0.02); mouse(w, .leftMouseUp, p, count: 2); spin()
}

@MainActor func rightClick(_ w: NSWindow, at p: CGPoint) {
    mouse(w, .rightMouseDown, p); spin(0.05); mouse(w, .rightMouseUp, p); spin()
}

@MainActor func press(_ w: NSWindow, _ down: CGPoint, release up: CGPoint) {
    mouse(w, .leftMouseDown, down); spin(0.05)
    if down != up { mouse(w, .leftMouseDragged, up); spin(0.05) }
    mouse(w, .leftMouseUp, up); spin()
}

// MARK: - Accessibility reading (the new-style protocol methods, through the runtime)

@MainActor func kv(_ o: NSObject, _ k: String) -> String {
    guard o.responds(to: Selector(k)) else { return "(no \(k))" }
    return String(describing: o.value(forKey: k) ?? "nil")
}

@MainActor func axChildren(_ o: NSObject) -> [NSObject] {
    guard o.responds(to: Selector("accessibilityChildren")) else { return [] }
    return ((o.value(forKey: "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject }
}

@MainActor func axLinks(_ w: NSWindow) -> [NSObject] {
    @MainActor func walk(_ o: NSObject) -> [NSObject] {
        var found: [NSObject] = []
        if kv(o, "accessibilityRole") == "AXLink" { found.append(o) }
        for c in axChildren(o) { found += walk(c) }
        return found
    }
    return walk(w.contentView!)
}

@MainActor func axFrame(_ o: NSObject) -> CGRect {
    (o.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
}

/// Window-coordinate rect of an accessibility frame (screen coordinates in).
@MainActor func windowRect(_ w: NSWindow, _ screen: CGRect) -> CGRect { w.convertFromScreen(screen) }

/// The centre of the `index`th `AXLink`, in window coordinates, or `nil`.
@MainActor func linkPoint(_ w: NSWindow, _ index: Int = 0, dx: CGFloat = 0, dy: CGFloat = 0) -> CGPoint? {
    let links = axLinks(w)
    guard index < links.count else { return nil }
    let r = windowRect(w, axFrame(links[index]))
    return CGPoint(x: r.midX + dx, y: r.midY + dy)
}

/// A point on the text's line but OFF every link: left of the first link's frame.
@MainActor func offPoint(_ w: NSWindow) -> CGPoint? {
    guard let first = axLinks(w).first else { return nil }
    let r = windowRect(w, axFrame(first))
    return CGPoint(x: Swift.max(r.minX - 12, 1), y: r.midY)
}

@MainActor func arm<V: View>(_ label: String, _ view: V, size: CGFloat = 200, _ act: @MainActor (NSWindow) -> Void) {
    _ = Log.take()
    let w = makeWindow(view, size: size)
    act(w)
    print("  \(label): \(Log.take())")
    w.orderOut(nil)
    w.contentView = nil
}

/// Clicks the link at `index` (`no-link` when the tree has none) and then, if given, `then`.
@MainActor func clickLink(_ w: NSWindow, _ index: Int = 0) {
    guard let p = linkPoint(w, index) else { Log.add("no-link"); return }
    click(w, at: p)
}

func md(_ s: String) -> AttributedString { try! AttributedString(markdown: s) }

/// A top-leading text of 14 pt so the geometry is the same in every arm.
struct Subject<V: View>: View {
    let content: V
    var body: some View {
        content.font(.system(size: 14)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - The NSWorkspace recorder

/// Replaces every `NSWorkspace` instance method that opens or reveals something with one that records and does nothing.
@MainActor func interceptWorkspace() -> [String] {
    var replaced: [String] = []
    var count: UInt32 = 0
    let cls: AnyClass = NSWorkspace.self
    let methods = class_copyMethodList(cls, &count)!
    for i in 0..<Int(count) {
        let method = methods[i]
        let name = NSStringFromSelector(method_getName(method))
        let block: Any
        switch name {
        case "openURL:":
            block = { @Sendable (_: AnyObject, url: NSURL) -> Bool in
                Log.add("NSWorkspace.openURL \(url.scheme ?? "nil")"); return true } as @convention(block) @Sendable (AnyObject, NSURL) -> Bool
        case "openURL:configuration:completionHandler:":
            block = { @Sendable (_: AnyObject, url: NSURL, _: AnyObject, _: AnyObject?) in
                Log.add("NSWorkspace.openURL:configuration \(url.scheme ?? "nil")") } as @convention(block) @Sendable (AnyObject, NSURL, AnyObject, AnyObject?) -> Void
        case "openURL:options:configuration:error:":
            block = { @Sendable (_: AnyObject, url: NSURL, _: UInt, _: AnyObject, _: AnyObject?) -> AnyObject? in
                Log.add("NSWorkspace.openURL:options \(url.scheme ?? "nil")"); return nil } as @convention(block) @Sendable (AnyObject, NSURL, UInt, AnyObject, AnyObject?) -> AnyObject?
        case "openURLs:withApplicationAtURL:configuration:completionHandler:":
            block = { @Sendable (_: AnyObject, _: NSArray, _: NSURL, _: AnyObject, _: AnyObject?) in
                Log.add("NSWorkspace.openURLs:withApplication") } as @convention(block) @Sendable (AnyObject, NSArray, NSURL, AnyObject, AnyObject?) -> Void
        case "activateFileViewerSelectingURLs:":
            block = { @Sendable (_: AnyObject, _: NSArray) in
                Log.add("NSWorkspace.reveal") } as @convention(block) @Sendable (AnyObject, NSArray) -> Void
        default: continue
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        replaced.append(name)
    }
    free(methods)
    return replaced.sorted()
}

/// Whether this process may not open anything through LaunchServices (the run command's sandbox).
@MainActor func isSandboxed() -> Bool {
    typealias Check = @convention(c) (pid_t, UnsafePointer<CChar>?, Int32) -> Int32
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_check") else { return false }
    return "lsopen".withCString { _ in unsafeBitCast(symbol, to: Check.self)(getpid(), "lsopen", 0) } == 1
}

// MARK: - Hover, menus, help

@MainActor func move(_ w: NSWindow, _ p: CGPoint) {
    let e = NSEvent.mouseEvent(with: .mouseMoved, location: p, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
    let enter = NSEvent.enterExitEvent(with: .mouseEntered, location: p, modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0,
                                       trackingNumber: 0, userData: nil)!
    w.acceptsMouseMovedEvents = true
    // A synthetic event never crosses the window server's tracking areas, so their owners are called directly.
    @MainActor func deliver(_ view: NSView) {
        for area in view.trackingAreas {
            guard let owner = area.owner as? NSObject else { continue }
            if owner.responds(to: #selector(NSResponder.mouseEntered(with:))) {
                owner.perform(#selector(NSResponder.mouseEntered(with:)), with: enter)
            }
            if owner.responds(to: #selector(NSResponder.mouseMoved(with:))) {
                owner.perform(#selector(NSResponder.mouseMoved(with:)), with: e)
            }
        }
        view.subviews.forEach(deliver)
    }
    deliver(w.contentView!)
    w.sendEvent(e)
    spin(0.4)
}

@MainActor func pixels(_ w: NSWindow) -> Data {
    let view = w.contentView!
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    return Data(bytes: rep.bitmapData!, count: rep.bytesPerRow * rep.pixelsHigh)
}

struct HoverControl: View {
    @State private var on = false
    var body: some View {
        Text("control").underline(on).onHover { on = $0; Log.add("hover \($0)") }
    }
}

@MainActor func armHover() {
    print("--- H: what hovering changes")
    arm("H0 CONTROL: .onHover + underline, synthetic move", Subject(content: HoverControl())) { w in
        let before = pixels(w)
        move(w, CGPoint(x: 20, y: 192))
        Log.add("pixelsChanged=\(before != pixels(w))")
    }
    arm("H1 bare markdown link, pointer moved onto it", Subject(content: Text(md("see [docs](https://x.org) now")))) { w in
        move(w, CGPoint(x: 150, y: 100))
        let before = pixels(w)
        guard let p = linkPoint(w) else { Log.add("no-link"); return }
        move(w, p)
        Log.add("pixelsChanged=\(before != pixels(w))")
        Log.add("cursor=\(NSCursor.current == NSCursor.pointingHand ? "hand" : "other")")
    }
}

/// `role:help` for every accessibility element that has a non-empty help.
@MainActor func axHelps(_ w: NSWindow) -> String {
    @MainActor func walk(_ o: NSObject) -> [String] {
        var found: [String] = []
        let role = kv(o, "accessibilityRole")
        if role == "AXLink" || role == "AXStaticText" {
            found.append("\(role) help=\(kv(o, "accessibilityHelp"))")
        }
        for c in axChildren(o) { found += walk(c) }
        return found
    }
    return walk(w.contentView!).joined(separator: "; ")
}

@MainActor func armHelp() {
    print("--- T: help on link text")
    arm("T1 Text(link).help(\"whole\")", Subject(content: Text(md("see [docs](https://x.org) now")).help("whole"))) { w in
        Log.add(axHelps(w))
    }
    arm("T2 AttributedString run with .toolTip (AppKit scope) on the link", Subject(content: Text({
        var s = md("see [docs](https://x.org) now")
        if let r = s.range(of: "docs") { s[r].appKit.toolTip = "run tip" }
        return s
    }()))) { w in
        Log.add(axHelps(w))
    }
}

/// The titles of the menu AppKit would open for a right press at `p`, without showing it.
@MainActor func menuTitles(_ w: NSWindow, at p: CGPoint) -> String {
    let e = NSEvent.mouseEvent(with: .rightMouseDown, location: p, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    var view: NSView? = w.contentView!.hitTest(p) ?? w.contentView
    while let v = view {
        if let menu = v.menu(for: e) {
            menu.update()
            return "\(type(of: v).description().prefix(24)): " + menu.items.filter { !$0.isSeparatorItem }.map(\.title).joined(separator: "|")
        }
        view = v.superview
    }
    return "no menu"
}

@MainActor func armMenu() {
    print("--- M: context menus on link text")
    let plain = Text(md("see [docs](https://x.org) now"))
    func ask(_ w: NSWindow) {
        guard let p = linkPoint(w) else { Log.add("no-link"); return }
        Log.add("on-link: \(menuTitles(w, at: p))")
    }
    arm("M0 bare markdown link", Subject(content: plain)) { ask($0) }
    arm("M1 .contextMenu on the Text", Subject(content: plain.contextMenu { Button("Mine") {} })) { ask($0) }
    arm("M2 .textSelection(.enabled)", Subject(content: plain.textSelection(.enabled))) { ask($0) }
    arm("M3 .textSelection(.enabled).contextMenu", Subject(content: plain.textSelection(.enabled).contextMenu { Button("Mine") {} })) { ask($0) }
}

// MARK: - The default action

/// Like `makeWindow`, but with no `openURL` of the probe's own unless `action` is given.
@MainActor func systemArm(_ label: String, _ url: String, _ action: OpenURLAction?) {
    _ = Log.take()
    var s = AttributedString("go there")
    s.link = URL(string: url)
    let subject = Subject(content: Text(s))
    let w = KeyWindow(contentRect: CGRect(x: 200, y: 200, width: 200, height: 200),
                      styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = FirstMouseHost(rootView: action.map { AnyView(subject.environment(\.openURL, $0)) } ?? AnyView(subject))
    w.makeKeyAndOrderFront(nil)
    spin(0.3)
    clickLink(w)
    spin(0.3)
    print("  \(label): \(Log.take())")
    w.orderOut(nil)
    w.contentView = nil
}

@MainActor func armDefault() {
    print("--- D: the default OpenURLAction (every NSWorkspace open is recorded, none performed)")
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("g1-probe-\(getpid())")
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("harmless.txt")
    try! Data("harmless\n".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: directory) }
    systemArm("D0 default action, https:", "https://example.invalid/", nil)
    systemArm("D1 default action, file: (a text file of the probe's own)", file.absoluteString, nil)
    systemArm("D2 default action, custom scheme", "metalui-g1-nobody://x", nil)
    let system = OpenURLAction { url in Log.add("handler \(url.scheme ?? "nil")"); return .systemAction }
    systemArm("D3 custom action returning .systemAction, file:", file.absoluteString, system)
    systemArm("D4 custom action returning .systemAction, custom scheme", "metalui-g1-nobody://x", system)
}

@MainActor func run() {
    NSApplication.shared.setActivationPolicy(.regular)
    let replaced = interceptWorkspace()
    print("replaced NSWorkspace methods: \(replaced.joined(separator: " "))")
    NSApp.accessibilitySetValue(true as NSNumber, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    NSApp.accessibilitySetValue(true as NSNumber, forAttribute: NSAccessibility.Attribute(rawValue: "AXManualAccessibility"))
    armHover()
    armHelp()
    armMenu()
    if isSandboxed() { armDefault() } else { print("--- D: skipped, not sandboxed") }
}

MainActor.assumeIsolated { run() }
