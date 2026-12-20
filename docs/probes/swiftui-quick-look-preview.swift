// SwiftUI probe: `.quickLookPreview(_:)` and `.quickLookPreview(_:in:)`
// (ruling SV-BD, record 512). What the shared `QLPreviewPanel` reads and
// does when the binding is set, set to nil, changed, when the panel is closed
// by the program and when its index is moved.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-quick-look-preview.swift -o /tmp/ql-probe
//   /tmp/ql-probe
//
// RECORDED 2026-12-18 by the SV-BD session, macOS 27.2, Apple Swift 6.4.4, run
// twice: identical output (the panel's `previewItemURL` read through
// `currentPreviewItem`).
//
// READING.
// - Q1: setting the URL opens the shared panel visible on that URL (dataSource
//   and delegate are SwiftUI's own `PreviewCoordinator`); changing it while
//   open replaces the item in the same panel; nil orders it out.
// - Q2: a program-side `orderOut` writes the binding nil (SwiftUI follows the
//   panel's visibility); setting the binding again reopens it.
// - Q3: the list form's count is the collection's, the index the selection's;
//   moving `currentPreviewItemIndex` writes the selection binding to that item.
// - Q4: a selection not in the items opens the first item and the binding is
//   rewritten to it.
// - Q5: a URL of a missing file still opens the panel on it.
// - Q6: removing the modifier while the panel is open leaves the panel open
//   and the binding untouched.
// - Q7: works while the app is inactive and the host window is not key (the
//   panel never became key in any arm).
//
// OUTPUT, verbatim:
//
//   === Q0 before anything: panel exists = false
//   === Q1 single: set, change, nil
//     initial nil: no panel yet
//     set a: visible=true current=a.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     change to b: visible=true current=b.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     set nil: visible=false current=nil index=0 count=0 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//   === Q2 single: program closes the panel
//     set a: visible=true current=a.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     orderOut: visible=false current=nil index=0 count=0 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     binding after orderOut = nil
//     binding after close = nil
//     set b after close: visible=true current=b.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     binding = b.txt
//   === Q3 list: set, move index, replace selection
//     select b: visible=true current=b.txt index=1 count=3 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     index=2: visible=true current=c.txt index=2 count=3 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     selection = c.txt
//     selection a: visible=true current=a.txt index=0 count=3 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     selection nil: visible=false current=nil index=0 count=3 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//   === Q4 list: selection not in items
//     select c (not in items): visible=true current=a.txt index=0 count=2 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     selection = a.txt
//   === Q5 missing file
//     set missing: visible=true current=missing.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//   === Q6 modifier removed while open
//     open: visible=true current=a.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     modifier removed: visible=true current=a.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//     binding = a.txt
//   === Q7 inactive app / non-key window
//     set while window resigned key: visible=true current=a.txt index=0 count=1 dataSource=PreviewCoordinator<Array<URL>> delegate=PreviewCoordinator<Array<URL>> windowKey=false appActive=false
//   --- end

import AppKit
import Quartz
import QuickLook
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.4) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

final class Model: ObservableObject {
    @Published var url: URL?
    @Published var sel: URL?
    @Published var present = true
}

struct Single: View {
    @ObservedObject var m: Model
    var body: some View {
        Text("x").frame(width: 200, height: 100).quickLookPreview($m.url)
    }
}
struct Listed: View {
    @ObservedObject var m: Model
    let items: [URL]
    var body: some View {
        Text("x").frame(width: 200, height: 100).quickLookPreview($m.sel, in: items)
    }
}
struct Removable: View {
    @ObservedObject var m: Model
    var body: some View {
        if m.present { Text("x").frame(width: 200, height: 100).quickLookPreview($m.url) }
        else { Text("gone").frame(width: 200, height: 100) }
    }
}

@MainActor func state(_ tag: String) {
    guard QLPreviewPanel.sharedPreviewPanelExists() else { print("  \(tag): no panel yet"); return }
    let p = QLPreviewPanel.shared()!
    let cur = p.currentPreviewItem?.previewItemURL?.lastPathComponent ?? "nil"
    let n = p.dataSource?.numberOfPreviewItems(in: p) ?? -1
    print("  \(tag): visible=\(p.isVisible) current=\(cur) index=\(p.currentPreviewItemIndex) count=\(n) dataSource=\(p.dataSource.map { String(describing: type(of: $0)) } ?? "nil") delegate=\(p.delegate.map { String(describing: type(of: $0)) } ?? "nil") windowKey=\(NSApp.keyWindow === p) appActive=\(NSApp.isActive)")
}

let dir = NSTemporaryDirectory() + "ql-probe-\(ProcessInfo.processInfo.processIdentifier)/"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
func file(_ n: String) -> URL {
    let u = URL(fileURLWithPath: dir + n); try? "hello \(n)".write(to: u, atomically: true, encoding: .utf8); return u
}
let a = file("a.txt"), b = file("b.txt"), c = file("c.txt")
let missing = URL(fileURLWithPath: dir + "missing.txt")

let app = NSApplication.shared
app.setActivationPolicy(.regular)
var windows: [NSWindow] = []
@MainActor func host<V: View>(_ v: V) {
    let w = NSWindow(contentRect: NSRect(x: 300, y: 400, width: 300, height: 200), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v); w.contentView = h
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin(0.5)
    windows.append(w)
}
@MainActor func closeAll() {
    if QLPreviewPanel.sharedPreviewPanelExists() { QLPreviewPanel.shared().orderOut(nil) }
    for w in windows { w.orderOut(nil) }; windows = []; spin(0.3)
}

MainActor.assumeIsolated {
    app.activate(ignoringOtherApps: true); spin(0.5)
    print("=== Q0 before anything: panel exists = \(QLPreviewPanel.sharedPreviewPanelExists())")

    print("=== Q1 single: set, change, nil")
    let m = Model(); host(Single(m: m))
    state("initial nil")
    m.url = a; spin(1.0); state("set a")
    m.url = b; spin(1.0); state("change to b")
    m.url = nil; spin(1.0); state("set nil")
    closeAll()

    print("=== Q2 single: program closes the panel")
    let m2 = Model(); host(Single(m: m2))
    m2.url = a; spin(1.0); state("set a")
    QLPreviewPanel.shared().orderOut(nil); spin(1.0); state("orderOut")
    print("  binding after orderOut = \(m2.url?.lastPathComponent ?? "nil")")
    QLPreviewPanel.shared().close(); spin(0.5)
    print("  binding after close = \(m2.url?.lastPathComponent ?? "nil")")
    m2.url = b; spin(1.0); state("set b after close")
    print("  binding = \(m2.url?.lastPathComponent ?? "nil")")
    closeAll()

    print("=== Q3 list: set, move index, replace selection")
    let m3 = Model(); host(Listed(m: m3, items: [a, b, c]))
    m3.sel = b; spin(1.0); state("select b")
    QLPreviewPanel.shared().currentPreviewItemIndex = 2; spin(1.0); state("index=2")
    print("  selection = \(m3.sel?.lastPathComponent ?? "nil")")
    m3.sel = a; spin(1.0); state("selection a")
    m3.sel = nil; spin(1.0); state("selection nil")
    closeAll()

    print("=== Q4 list: selection not in items")
    let m4 = Model(); host(Listed(m: m4, items: [a, b]))
    m4.sel = c; spin(1.0); state("select c (not in items)")
    print("  selection = \(m4.sel?.lastPathComponent ?? "nil")")
    closeAll()

    print("=== Q5 missing file")
    let m5 = Model(); host(Single(m: m5))
    m5.url = missing; spin(1.0); state("set missing")
    closeAll()

    print("=== Q6 modifier removed while open")
    let m6 = Model(); host(Removable(m: m6))
    m6.url = a; spin(1.0); state("open")
    m6.present = false; spin(1.0); state("modifier removed")
    print("  binding = \(m6.url?.lastPathComponent ?? "nil")")
    closeAll()

    print("=== Q7 inactive app / non-key window")
    let m7 = Model(); host(Single(m: m7))
    windows[0].resignKey(); spin(0.3)
    m7.url = a; spin(1.0); state("set while window resigned key")
    closeAll()
    print("--- end")
}
exit(0)
