// SwiftUI probe: where a `Menu` (and a `.menu`-style `Picker`) opens when its
// button sits near the bottom edge of its window, and the window near the
// bottom of the screen (Alloy request, 2026-12-04; ruling MN-AU, record 463).
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-menu-edge.swift -o /tmp/menu-edge-probe
//   /tmp/menu-edge-probe
//
// Self-exiting. Each arm opens a window (height 300) holding a 5-item `Menu`
// whose button is 40 pt above the window's bottom edge, places the window
// either mid-screen (E1) or with its bottom at the screen's visibleFrame
// bottom (E2), presses the button by AXPress from a timer (the tracking loop
// blocks the press), then reads the menu's window frame from NSApp.windows
// and the CGWindowList, cancels tracking from the next timer and prints
// frames in top-left screen coordinates (y down, 0 at the screen's top).
// E3/E4 repeat E1/E2 with a `.menu` `Picker`. One arm per process (argument
// E1..E4; none runs the first): the shell loop below runs all four.
//   for a in E1 E2 E3 E4; do /tmp/menu-edge-probe $a; done
//
// E5/E6 are the control for MetalUI's native path (`AppKitWindow.presentMenu`:
// `NSMenu.popUp(positioning: nil, at: <button's bottom-leading corner>, in:
// hostView)`, the same 5 items).
//
// RECORDED 2026-12-04, macOS 27.2, Apple Swift 6.4, 1x 1920x1080 display;
// compiled form, all six arms run twice, stdout byte-identical. Coordinates
// are top-left screen points; the window is 300 x 300 (frame 332 with its
// title bar), the button 40 pt above its bottom edge.
//
// FINDINGS
// - E1/E3, window mid-screen: the menu opens BELOW the button and extends
//   past the window's bottom edge (window ends y=660, menu 615..745). Nothing
//   flips or shifts for the window; only the screen's visible frame bounds it.
//   A Picker `.menu` overlaps the button (menu at 583, button 588..612, the
//   selected item sits over the button) as a pop-up button does.
// - E2/E4, window at the bottom of the screen (visibleFrame ends y=990): the
//   menu would end at 1075, so it flips ABOVE the button: Menu 785..915 (the
//   button is 918..942, 3 pt clear), Picker 788..918.
// - E5/E6, `NSMenu.popUp` at the button's bottom-leading corner: mid-screen
//   the menu opens below (607..737); at the screen bottom it is placed with
//   its bottom edge AT the corner (812..942), so it covers the 24-pt button
//   and sits 27 pt lower than SwiftUI's flip (785..915).
// - So SwiftUI does not flip or shift a menu for the WINDOW's edge; the Alloy
//   case (button 60 pt above the window's bottom, window mid-screen) is E1:
//   past the window, on the screen, which is also what MetalUI's native path
//   does (E5).
//
// OUTPUT, verbatim (one process per arm: for a in E1 E2 E3 E4 E5 E6; do
// /tmp/menu-edge-probe $a; done):
//
//   === E1 Menu mid-screen
//     screen visibleFrame (top-left coords) (0.0, 30.0, 1920.0, 960.0)
//     window content frame (400.0, 328.0, 300.0, 332.0)
//     button role=AXMenuButton frame (top-left) (509.0, 588.0, 82.0, 24.0)
//     menu window NSPopupMenuWindow frame (top-left) (503.0, 615.0, 79.0, 130.0)
//   === E2 Menu window at screen bottom
//     screen visibleFrame (top-left coords) (0.0, 30.0, 1920.0, 960.0)
//     window content frame (400.0, 658.0, 300.0, 332.0)
//     button role=AXMenuButton frame (top-left) (509.0, 918.0, 82.0, 24.0)
//     menu window NSPopupMenuWindow frame (top-left) (503.0, 785.0, 79.0, 130.0)
//   === E3 Picker mid-screen
//     screen visibleFrame (top-left coords) (0.0, 30.0, 1920.0, 960.0)
//     window content frame (400.0, 328.0, 300.0, 332.0)
//     button role=AXPopUpButton frame (top-left) (528.0, 588.0, 87.0, 24.0)
//     menu window NSPopupMenuWindow frame (top-left) (516.0, 583.0, 87.0, 130.0)
//   === E4 Picker window at screen bottom
//     screen visibleFrame (top-left coords) (0.0, 30.0, 1920.0, 960.0)
//     window content frame (400.0, 658.0, 300.0, 332.0)
//     button role=AXPopUpButton frame (top-left) (528.0, 918.0, 87.0, 24.0)
//     menu window NSPopupMenuWindow frame (top-left) (516.0, 788.0, 87.0, 130.0)
//   === E5 NSMenu.popUp at the button corner, mid-screen
//     host view isFlipped true; corner (top-left screen) (509.0, 612.0)
//     menu window NSPopupMenuWindow frame (top-left) (509.0, 607.0, 71.0, 130.0)
//   === E6 NSMenu.popUp at the button corner, window at screen bottom
//     host view isFlipped true; corner (top-left screen) (509.0, 942.0)
//     menu window NSPopupMenuWindow frame (top-left) (509.0, 812.0, 71.0, 130.0)

import AppKit
import SwiftUI

struct MenuView: View {
    let usePicker: Bool
    @State var choice = 0
    var body: some View {
        VStack {
            Spacer()
            if usePicker {
                Picker("Mode", selection: $choice) {
                    ForEach(0..<5, id: \.self) { Text("Item \($0)").tag($0) }
                }.pickerStyle(.menu).fixedSize()
            } else {
                Menu("Mode") { ForEach(0..<5, id: \.self) { i in Button("Item \(i)") {} } }.fixedSize()
            }
            Color.clear.frame(height: 40)
        }.frame(width: 300, height: 300)
    }
}

@MainActor final class Probe: NSObject, NSApplicationDelegate {
    var arms: [(String, Bool, Bool)] = [("E1 Menu mid-screen", false, false), ("E2 Menu window at screen bottom", false, true),
                                         ("E3 Picker mid-screen", true, false), ("E4 Picker window at screen bottom", true, true),
                                         ("E5 NSMenu.popUp at the button corner, mid-screen", false, false), ("E6 NSMenu.popUp at the button corner, window at screen bottom", false, true)]
    var window: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        next()
    }
    func screenTop(_ r: CGRect, _ s: NSScreen) -> CGRect {
        CGRect(x: r.minX, y: s.frame.maxY - r.maxY, width: r.width, height: r.height)
    }
    func next() {
        guard !arms.isEmpty else { NSApp.terminate(nil); return }
        let (name, picker, bottom) = arms.removeFirst()
        if let want = CommandLine.arguments.dropFirst().first, !name.hasPrefix(want) { next(); return }
        let s = NSScreen.main!
        let w = NSWindow(contentRect: NSRect(x: 400, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        w.contentView = NSHostingView(rootView: MenuView(usePicker: picker))
        let y = bottom ? s.visibleFrame.minY : s.visibleFrame.midY - 150
        w.setFrameOrigin(NSPoint(x: 400, y: y))
        w.makeKeyAndOrderFront(nil)
        window = w
        print("=== \(name)")
        if name.hasPrefix("E5") || name.hasPrefix("E6") { appKitArm(w, s); return }
        print("  screen visibleFrame (top-left coords) \(screenTop(s.visibleFrame, s))")
        print("  window content frame \(screenTop(w.frame, s))")
        after(0.8) { self.press(name) }
    }
    func kv(_ o: NSObject, _ key: String) -> Any? { o.responds(to: Selector(key)) ? o.value(forKey: key) : nil }
    func kids(_ o: NSObject) -> [NSObject] { ((kv(o, "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject } }
    func findAX(_ o: NSObject, _ depth: Int = 0) -> NSObject? {
        guard depth < 12 else { return nil }
        if let r = kv(o, "accessibilityRole") as? String, r == "AXMenuButton" || r == "AXPopUpButton" { return o }
        for c in kids(o) { if let f = findAX(c, depth + 1) { return f } }
        return nil
    }
    func press(_ name: String) {
        guard let w = window, let content = w.contentView, let ax = findAX(content as NSObject) else { print("  no button"); next(); return }
        let s = NSScreen.main!
        let frame = (kv(ax, "accessibilityFrame") as? NSValue)?.rectValue ?? .zero
        print("  button role=\((kv(ax, "accessibilityRole") as? String) ?? "?") frame (top-left) \(screenTop(frame, s))")
        after(0.1) {
            self.pollMenuWindow(skip: w, s) {
                self.open = NSApp.windows.compactMap { self.findMenu($0) }.first
                self.open?.cancelTracking(); self.open = nil
                self.after(0.4) { NSApp.terminate(nil) }
            }
        }
        typealias Fn = @convention(c) (AnyObject, Selector) -> Bool
        held = ax
        let sel = Selector(("accessibilityPerformPress"))
        _ = unsafeBitCast(ax.method(for: sel), to: Fn.self)(ax, sel)
    }
    var open: NSMenu?
    /// What MetalUI's native path does: `popUp(positioning:at:in:)` at the
    /// bottom-leading corner of a 82 x 24 button 40 pt above the window's bottom.
    func appKitArm(_ w: NSWindow, _ s: NSScreen) {
        let view = w.contentView!
        let menu = NSMenu()
        for i in 0..<5 { menu.addItem(withTitle: "Item \(i)", action: nil, keyEquivalent: "") }
        // The button's bottom-leading corner in the host view: the view is
        // flipped (y down), the window's title bar is 32 pt, the button E1 read
        // at (509, 588, 82, 24) in a window whose frame starts at y 328.
        let p = NSPoint(x: 109, y: view.isFlipped ? 588 + 24 - 328 - 32 : view.bounds.height - (588 + 24 - 328 - 32))
        print("  host view isFlipped \(view.isFlipped); corner (top-left screen) \(CGPoint(x: w.frame.minX + p.x, y: screenTop(w.frame, s).minY + 32 + p.y))")
        after(0.1) {
            self.pollMenuWindow(skip: w, s) {
                menu.cancelTracking()
                self.after(0.4) { NSApp.terminate(nil) }
            }
        }
        menu.popUp(positioning: nil, at: p, in: view)
    }
    func findMenu(_ win: NSWindow) -> NSMenu? {
        func walk(_ v: NSView, _ d: Int) -> NSMenu? {
            if let m = kv(v, "menu") as? NSMenu, m.items.count >= 5 { return m }
            for sub in v.subviews where d < 8 { if let m = walk(sub, d + 1) { return m } }
            return nil
        }
        if let m = kv(win, "menu") as? NSMenu { return m }
        return win.contentView.flatMap { walk($0, 0) }
    }
    var held: NSObject?
    /// Polls for the menu's window (it appears a variable time after the open)
    /// and calls `done` once it has been seen, or after 4 s.
    func pollMenuWindow(skip: NSWindow, _ s: NSScreen, tries: Int = 0, _ done: @escaping @MainActor () -> Void) {
        if let m = NSApp.windows.first(where: { $0 !== skip && $0.isVisible && $0.className == "NSPopupMenuWindow" }) {
            print("  menu window \(m.className) frame (top-left) \(screenTop(m.frame, s))")
            done()
        } else if tries > 40 {
            print("  no menu window seen"); done()
        } else {
            after(0.1) { self.pollMenuWindow(skip: skip, s, tries: tries + 1, done) }
        }
    }
    func after(_ t: Double, _ f: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: t, repeats: false) { _ in MainActor.assumeIsolated { f() } }
        RunLoop.main.add(timer, forMode: .common)
    }
}

@main enum Main {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let app = NSApplication.shared
        let d = Probe()
        app.delegate = d
        app.setActivationPolicy(.regular)
        app.run()
    }
}
