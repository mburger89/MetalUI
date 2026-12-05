// AppKit / SwiftUI probe: what the platform does when a row of tabs does not fit, and what a horizontal ScrollView
// does at its clipped edges (Alloy request, 2026-12-05; ruling TBS-S, record 467).
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc -parse-as-library docs/probes/appkit-tab-overflow.swift -o /tmp/tab-overflow-probe
//   for a in N1 N2 S1 S2 S3; do /tmp/tab-overflow-probe $a; done
//
// Self-exiting, one arm per process. N1: an `NSTabView` (.topTabsBezelBorder) of 14 tabs titled "Tab NN file.swift"
// in a 320-point-wide view; the arm prints the view tree under it and the accessibility children of the tab strip,
// presses nothing. N2: the same, the last tab selected. S1: a SwiftUI horizontal `ScrollView` of 14 coloured 80-pt
// squares in a 320 x 60 host, scrolled to the start, with `scrollEdgeEffectStyle(.soft, for: .horizontal)`; the
// arm renders it and prints the luminance of columns near the leading and trailing edges (a fade shows as a ramp
// to the background). S2: the same scrolled to the middle (`scrollPosition`), then to the end.
//
// T1: 24 tabbed `NSWindow`s (the Safari / Finder / Terminal tab bar) in a 520-wide window; prints the tab bar's views.
// S3: as S2 scrolled to the end (offset 800).
//
// RECORDED 2026-12-05, macOS 27.2.1, Apple Swift 6.4, 1x 1920x1080 display; compiled form, N1 N2 S1 S2 S3 T1 run
// twice, stdout byte-identical.
//
// FINDINGS (no platform precedent for what Alloy asked)
// - N1/N2: `NSTabView` (.topTabsBezelBorder), 14 tabs in 320 pt: the segmented control (a hosted SwiftUI
//   `AppKitSegmentedControl`, 298 x 24) SHRINKS and truncates every title to "T..." and clips the last segment at the
//   edge. No chevron, no overflow menu, no fade; the selected last tab (N2) is just drawn at the clipped right end.
//   The AX tree is an AXTabGroup with the 14 `NSTabViewItem`s as children, no overflow control.
// - T1: the window tab bar (`NSTabBar` > `NSTabBarScrollView` 500 x 24 over an `NSTabBarDocumentView` 2903 wide, with
//   `_NSInvisibleScroller`): tabs keep a minimum width and the bar scrolls; the screenshot shows the fifth tab cut
//   at the trailing edge. No chevron, no overflow menu, no fade or edge mark.
// - S1..S3: a horizontal SwiftUI `ScrollView` with `scrollEdgeEffectStyle(.soft, for: .horizontal)`, 14 80-pt
//   squares in 320 pt, at offset 0, 500 and 800: every sampled column to the very edge is the squares' pure colour
//   (leading 0..64, trailing 255..319 identical to the interior), so there is NO fade on a clipped side; the effect
//   needs a bar or safe-area edge to meet. (Offset 500: x=64 is already the next square, x=303..319 the one cut at
//   the trailing edge, unblended.)
//
// OUTPUT, verbatim run1.txt (the first 24 lines of N1/N2 and S rows abbreviated here):
//   === N1  NSTabView frame=(20.0, 20.0, 320.0, 160.0) ... NSTabViewSegmentedControl frame=(11.0, 4.0, 298.0, 24.0)
//   === T1  NSTabBarScrollView frame=(2.0, 2.0, 500.0, 24.0), NSTabBarDocumentView frame=(0.0, 0.0, 2903.0, 24.0)
//   === S2  x=0..56 rgb=(1.00 0.36 0.34), x=64 rgb=(0.00 0.65 1.00) ... x=299 (0.00 0.65 1.00), x=303..319 (1.00 0.36 0.34)

import AppKit
import SwiftUI

struct EdgeProbe: View {
    let x: CGFloat
    @State private var position: ScrollPosition
    init(x: CGFloat) { self.x = x; _position = State(initialValue: ScrollPosition(x: x)) }
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(0..<14, id: \.self) { i in
                    Rectangle().fill(i % 2 == 0 ? Color.red : Color.blue).frame(width: 80, height: 60)
                }
            }
        }
        .scrollPosition($position)
        .scrollEdgeEffectStyle(.soft, for: .horizontal)
    }
}

@MainActor
final class Probe: NSObject, NSApplicationDelegate {
    let arm: String
    var window: NSWindow!
    init(arm: String) { self.arm = arm }

    func applicationDidFinishLaunching(_ note: Notification) {
        window = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 360, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        switch arm {
        case "N1", "N2": nsTab()
        case "T1": windowTabs()
        default: swiftUI()
        }
        window.orderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [self] in report(); NSApp.terminate(nil) }
    }

    /// T1: 24 tabbed windows (NSWindow tabbing, the Safari / Finder / Terminal tab bar) in a 520-point-wide window.
    func windowTabs() {
        window.styleMask = [.titled, .closable, .resizable]
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "probe"
        window.title = "Window 00 file.swift"
        window.setFrame(NSRect(x: 200, y: 400, width: 520, height: 200), display: true)
        for i in 1..<24 {
            let w = NSWindow(contentRect: NSRect(x: 200, y: 400, width: 520, height: 200), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.tabbingMode = .preferred
            w.tabbingIdentifier = "probe"
            w.title = String(format: "Window %02d file.swift", i)
            window.addTabbedWindow(w, ordered: .above)
            others.append(w)
        }
        window.makeKeyAndOrderFront(nil)
    }
    var others: [NSWindow] = []

    func nsTab() {
        let tv = NSTabView(frame: NSRect(x: 20, y: 20, width: 320, height: 160))
        tv.tabViewType = .topTabsBezelBorder
        for i in 1...14 {
            let item = NSTabViewItem(identifier: i)
            item.label = String(format: "Tab %02d file.swift", i)
            item.view = NSView()
            tv.addTabViewItem(item)
        }
        if arm == "N2" { tv.selectTabViewItem(at: 13) }
        window.contentView?.addSubview(tv)
        tabView = tv
    }
    var tabView: NSTabView?
    var host: NSHostingView<AnyView>?

    func swiftUI() {
        let x: CGFloat = arm == "S2" ? 500 : (arm == "S3" ? 800 : 0)
        let view = EdgeProbe(x: x).frame(width: 320, height: 60)
        let h = NSHostingView(rootView: AnyView(view))
        h.frame = NSRect(x: 20, y: 60, width: 320, height: 60)
        window.contentView?.addSubview(h)
        host = h
    }

    func dump(_ v: NSView, _ depth: Int) {
        let pad = String(repeating: "  ", count: depth)
        let name = "\(type(of: v))"
        if arm != "T1" || (name.contains("TabBar") && !name.contains("Inversion")) || name.contains("Scroller") {
            print("\(pad)\(name) frame=\(v.frame) hidden=\(v.isHidden)")
        }
        for s in v.subviews { dump(s, depth + 1) }
    }

    func axDump(_ e: Any, _ depth: Int) {
        guard depth < 6 else { return }
        if e is NSTabViewItem { return }
        let pad = String(repeating: "  ", count: depth)
        guard let o = e as? NSAccessibilityProtocol else {
            print("\(pad)AX (\(type(of: e))) not an accessibility element")
            return
        }
        let role = o.accessibilityRole()?.rawValue ?? "?"
        print("\(pad)AX role=\(role) label=\(o.accessibilityLabel() ?? "") frame=\(o.accessibilityFrame())")
        for c in (o.accessibilityChildren() ?? []) { axDump(c, depth + 1) }
    }

    func saveWindow() {
        let id = CGWindowID(window.windowNumber)
        let cmd = Process()
        cmd.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        cmd.arguments = ["-x", "-o", "-l", String(id), "/tmp/tsprobe/\(arm)-window.png"]
        try? cmd.run(); cmd.waitUntilExit()
    }

    func report() {
        saveWindow()
        print("=== \(arm)")
        if arm == "T1", let root = window.contentView?.superview {
            dump(root, 0)
        }
        if let tv = tabView {
            dump(tv, 0)
            print("-- accessibility")
            axDump(tv, 0)
            if let rep = tv.bitmapImageRepForCachingDisplay(in: NSRect(x: 0, y: 0, width: 320, height: 40)) {
                tv.cacheDisplay(in: NSRect(x: 0, y: 0, width: 320, height: 40), to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/tsprobe/\(arm).png"))
            }
        }
        if let h = host { renderColumns(h) }
    }

    /// Reads the window screenshot (so the scrolled, composited result is what is measured): the row through the
    /// host's middle, host x 0...319 at window x 20...339.
    func renderColumns(_ h: NSView) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: "/tmp/tsprobe/\(arm)-window.png")),
              let rep = NSBitmapImageRep(data: data) else { print("no screenshot"); return }
        let row = 142   // the host spans image rows 112...171 (a 32-pt title bar, then 200 of content, the host 80 up from its bottom)
        func px(_ x: Int) -> String {
            let c = rep.colorAt(x: 20 + x, y: row)?.usingColorSpace(.sRGB)
            return String(format: "x=%3d rgb=(%.2f %.2f %.2f)", x, c?.redComponent ?? -1, c?.greenComponent ?? -1, c?.blueComponent ?? -1)
        }
        print("screenshot \(rep.pixelsWide) x \(rep.pixelsHigh), row \(row); host columns, leading then trailing")
        for x in [0, 4, 8, 12, 16, 20, 24, 32, 40, 48, 56, 64] { print(px(x)) }
        print("...")
        for x in [255, 263, 271, 279, 287, 295, 299, 303, 307, 311, 315, 319] { print(px(x)) }
    }
}

@main
struct Main {
    @MainActor static func main() {
        let arm = CommandLine.arguments.dropFirst().first ?? "N1"
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let probe = Probe(arm: arm)
        app.delegate = probe
        app.run()
    }
}
