// SwiftUI probe: the order in which an `.alert` / `.confirmationDialog` button
// writes `isPresented = false` and runs its action (arm A8b). Evidence for
// ruling SV-AR (amends SV-I item 4) in
// docs/superpowers/2026-10-04-platform-services-decisions.md. The A8 arm of
// swiftui-platform-services.swift printed the log and `isPresented` only
// AFTER the click, so it never measured the order.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-alert-action-order.swift -o /tmp/alert-order
//   /tmp/alert-order
//
// Instrument: the binding is a custom `Binding(get:set:)` over a class that
// logs every read-in-action and every write, in sequence, with a monotonic
// step number. The button action logs the getter's value and whether `model`
// (an object the SETTER clears when written false, the shape of Alloy's
// `quitPrompt`) is still non-nil. Buttons are driven with `performClick`.
//
// RECORDED 2026-11-29 by the alert-order session, macOS 27.2, Apple Swift 6.4,
// one 1x display, app not activated by hand. Run once, exit 0, stderr empty.
//
// OUTPUT, verbatim:
//
//   === A8b alert click Go
//     buttons: ["Cancel", "Go"]
//     log in order: ["action(Go): getter=true payload=p", "set(false)"]
//     after: payload=nil sheet=false
//   === A8b alert click Cancel
//     buttons: ["Cancel", "Go"]
//     log in order: ["action(Cancel): getter=true payload=p", "set(false)"]
//     after: payload=nil sheet=false
//   === A8b confirmationDialog click Go
//     buttons: ["Cancel", "Go"]
//     log in order: ["action(Go): getter=true payload=p", "set(false)"]
//     after: payload=nil sheet=false
//   === A8b confirmationDialog click Cancel
//     buttons: ["Cancel", "Go"]
//     log in order: ["action(Cancel): getter=true payload=p", "set(false)"]
//     after: payload=nil sheet=false
//   --- end
//
// READING: SwiftUI runs the pressed button's action FIRST, with the binding
// still reading true and the object the setter would clear still set, and
// writes `isPresented = false` AFTER it, for an alert and a confirmationDialog
// alike. The opposite of SV-I item 4's "isPresented = false first, then its
// action" (which A8 never measured). The file importer/exporter completion
// order is not probed: the panels are out of process and cannot be completed
// headlessly (see swiftui-platform-services.swift).
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
final class Log: @unchecked Sendable { var lines: [String] = [] }
let log = Log()
final class Store: ObservableObject {
    @Published var payload: String? = nil   // cleared by the setter on false
    var presented: Bool { payload != nil }
    var binding: Binding<Bool> {
        Binding(get: { self.payload != nil },
                set: { v in
                    log.lines.append("set(\(v))")
                    if !v { self.payload = nil }
                })
    }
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
@MainActor func buttons(in w: NSWindow) -> [NSButton] {
    guard let root = w.contentView?.superview ?? w.contentView else { return [] }
    return allViews(root).compactMap { $0 as? NSButton }
        .filter { !$0.isHidden && !$0.title.isEmpty && $0.bezelStyle != .disclosure }
}

struct OrderHost: View {
    @ObservedObject var s: Store
    let dialog: Bool
    var body: some View {
        let base = Text("Host").frame(width: 300, height: 200)
        if dialog {
            base.confirmationDialog("Go?", isPresented: s.binding, titleVisibility: .visible) {
                Button("Go") { log.lines.append("action(Go): getter=\(s.binding.wrappedValue) payload=\(s.payload ?? "nil")") }
                Button("Cancel", role: .cancel) { log.lines.append("action(Cancel): getter=\(s.binding.wrappedValue) payload=\(s.payload ?? "nil")") }
            }
        } else {
            base.alert("Go?", isPresented: s.binding) {
                Button("Go") { log.lines.append("action(Go): getter=\(s.binding.wrappedValue) payload=\(s.payload ?? "nil")") }
                Button("Cancel", role: .cancel) { log.lines.append("action(Cancel): getter=\(s.binding.wrappedValue) payload=\(s.payload ?? "nil")") }
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
MainActor.assumeIsolated {
    for (name, dialog) in [("A8b alert", false), ("A8b confirmationDialog", true)] {
        for title in ["Go", "Cancel"] {
            let s = Store()
            let w = host("\(name) click \(title)", OrderHost(s: s, dialog: dialog))
            s.payload = "p"; spin(1.0)
            log.lines = []
            guard let sheet = w.attachedSheet ?? NSApp.windows.last(where: { $0.isSheet || $0 is NSPanel }) else {
                print("  no sheet"); continue
            }
            let bs = buttons(in: sheet)
            print("  buttons: \(bs.map { $0.title })")
            bs.first(where: { $0.title == title })?.performClick(nil); spin(0.8)
            print("  log in order: \(log.lines)")
            print("  after: payload=\(s.payload ?? "nil") sheet=\(w.attachedSheet != nil)")
            log.lines = []
            w.orderOut(nil)
        }
    }
    print("--- end")
}
exit(0)
