// SwiftUI probe: does a tap gesture on a view stop a secondary click from reaching
// the context menu of an ancestor or of the view itself (Alloy request, 2026-12-07;
// ruling DD-AL, record 483)?
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-tap-contextmenu.swift -o /tmp/tap-contextmenu-probe
//   /tmp/tap-contextmenu-probe
//
// Self-exiting. A hosting view holds each arm's content; the probe sends a
// rightMouseDown at the content's centre to `NSHostingView.menu(for:)` (the call
// AppKit makes to build a context menu for a secondary press) and prints the titles
// of the menu items it returns (`none` for no menu). Arms:
//   M1  Text with .contextMenu                                  (control)
//   M2  Text with .onTapGesture, inside a container .contextMenu
//   M3  Text with .simultaneousGesture(TapGesture()), inside a container .contextMenu
//   M4  Text with .onTapGesture AND its own .contextMenu
//   M5  Text with .highPriorityGesture(TapGesture()), inside a container .contextMenu
//
// A headless `menu(for:)` is the measurable part; whether a LIST row's menu is reached the same way
// could not be driven (record 480: synthetic events do not reach a List cell's label).
//
// RECORDED 2026-12-07, macOS 27.2, Apple Swift 6.4; compiled form, run twice, stdout byte-identical:
//   M1 own
//   M2 outer
//   M3 outer
//   M4 own
//   M5 outer
// FINDING: a tap, a simultaneous tap and a high-priority tap on the pressed view never stop a secondary press
// from reaching the container's menu (M2, M3, M5), and a view's own menu beside a tap still wins (M4).
import AppKit
import SwiftUI

@MainActor
func menuTitles(_ view: some View) -> String {
    let host = NSHostingView(rootView: view.frame(width: 200, height: 100))
    host.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
    let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let event = NSEvent.mouseEvent(with: .rightMouseDown, location: NSPoint(x: 100, y: 50), modifierFlags: [],
                                   timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                   eventNumber: 0, clickCount: 1, pressure: 1)!
    guard let menu = host.menu(for: event) else { return "none" }
    return menu.items.map(\.title).joined(separator: ",")
}

@main
struct Probe {
    @MainActor static func main() {
        _ = NSApplication.shared
        print("M1", menuTitles(Text("label").contextMenu { Button("own") {} }))
        print("M2", menuTitles(Text("label").onTapGesture {}.padding(40).contextMenu { Button("outer") {} }))
        print("M3", menuTitles(Text("label").simultaneousGesture(TapGesture().onEnded {}).padding(40)
            .contextMenu { Button("outer") {} }))
        print("M4", menuTitles(Text("label").onTapGesture {}.contextMenu { Button("own") {} }))
        print("M5", menuTitles(Text("label").highPriorityGesture(TapGesture().onEnded {}).padding(40)
            .contextMenu { Button("outer") {} }))
    }
}
