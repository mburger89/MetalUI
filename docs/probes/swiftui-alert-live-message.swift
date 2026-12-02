// SwiftUI probe: does a presented `.alert` / `.confirmationDialog` re-render
// its title, message and button labels when the state they read changes while
// it is up? Evidence for ruling SV-AT in
// docs/superpowers/2026-10-04-platform-services-decisions.md.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-alert-live-message.swift -o /tmp/alert-live
//   /tmp/alert-live
//
// Instrument: each arm presents the alert with the state at "before", reads
// back every static text and button title in the attached sheet (a view walk,
// as swiftui-alert-action-order.swift does), changes the state to "after",
// spins the run loop, and reads the sheet again.
//
// RECORDED 2026-12-01 by the alert-live-message session, macOS 27.2, Apple
// Swift 6.4, one 1x display. Run twice, exit 0, stderr empty, byte-identical.
//
// OUTPUT, verbatim:
//
//   === arm message
//     before: texts=["Fixed", "M-before"] buttons=["OK"] height=122
//     after:  texts=["Fixed", "M-before"] buttons=["OK"] height=122
//   === arm title
//     before: texts=["T-before", "fixed"] buttons=["OK"] height=122
//     after:  texts=["T-before", "fixed"] buttons=["OK"] height=122
//   === arm button
//     before: texts=["Fixed", "fixed"] buttons=["B-before"] height=122
//     after:  texts=["Fixed", "fixed"] buttons=["B-after"] height=122
//   === arm dialog
//     before: texts=["Fixed", "M-before"] buttons=["Cancel", "OK"] height=122
//     after:  texts=["Fixed", "M-before"] buttons=["Cancel", "OK"] height=122
//   === arm long
//     before: texts=["Fixed", "short"] buttons=["OK"] height=122
//     after:  texts=["Fixed", "short"] buttons=["OK"] height=122
//   === arm both
//     before: texts=["T-before", "M-before"] buttons=["B-before"] height=122
//     after:  texts=["T-before", "M-before"] buttons=["B-after"] height=122
//   --- end
//
// READING: while an `.alert` or `.confirmationDialog` is presented SwiftUI does
// NOT update its title or its message, whatever state they read (arms message,
// title, dialog, both; arm long shows the sheet is not even resized). Only a
// button's LABEL follows the state (arms button, both). So the gap "the message
// cannot be updated" is how SwiftUI behaves too; MetalUI must not add a live
// message or title. (The "both" arm in a scratch run with 4 s and 2 s spins
// ended at buttons=["B-third"], texts unchanged.)
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
final class Store: ObservableObject {
    @Published var shown = false
    @Published var text = "before"
}
var windows: [NSWindow] = []
@MainActor func host<V: View>(_ name: String, _ v: V) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: 300, y: 400, width: 300, height: 200),
                     styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    w.contentView = h
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin(0.4)
    print("=== \(name)"); windows.append(w)
    return w
}
@MainActor func allViews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(allViews) }
@MainActor func readback(_ w: NSWindow) -> String {
    guard let sheet = w.attachedSheet ?? NSApp.windows.last(where: { $0.isSheet || $0 is NSPanel }),
          let root = sheet.contentView?.superview ?? sheet.contentView else { return "no sheet" }
    let vs = allViews(root)
    let texts = vs.compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }
    let bs = vs.compactMap { $0 as? NSButton }
        .filter { !$0.isHidden && !$0.title.isEmpty && $0.bezelStyle != .disclosure }.map { $0.title }
    return "texts=\(texts) buttons=\(bs) height=\(Int(sheet.frame.height))"
}

struct Host: View {
    @ObservedObject var s: Store
    let arm: String
    var body: some View {
        let base = Text("Host").frame(width: 300, height: 200)
        switch arm {
        case "title":
            base.alert("T-\(s.text)", isPresented: $s.shown) { Button("OK") {} } message: { Text("fixed") }
        case "button":
            base.alert("Fixed", isPresented: $s.shown) { Button("B-\(s.text)") {} } message: { Text("fixed") }
        case "dialog":
            base.confirmationDialog("Fixed", isPresented: $s.shown, titleVisibility: .visible) {
                Button("OK") {}
            } message: { Text("M-\(s.text)") }
        case "long":
            base.alert("Fixed", isPresented: $s.shown) { Button("OK") {} } message: {
                Text(s.text == "before" ? "short" : String(repeating: "a much longer message line ", count: 12))
            }
        case "both":
            base.alert("T-\(s.text)", isPresented: $s.shown) { Button("B-\(s.text)") {} } message: { Text("M-\(s.text)") }
        default:
            base.alert("Fixed", isPresented: $s.shown) { Button("OK") {} } message: { Text("M-\(s.text)") }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
MainActor.assumeIsolated {
    for arm in ["message", "title", "button", "dialog", "long", "both"] {
        let s = Store()
        let w = host("arm \(arm)", Host(s: s, arm: arm))
        s.shown = true; spin(1.0)
        print("  before: \(readback(w))")
        s.text = "after"; spin(1.0)
        print("  after:  \(readback(w))")
        s.shown = false; spin(0.5)
        w.orderOut(nil)
    }
    print("--- end")
}
exit(0)
