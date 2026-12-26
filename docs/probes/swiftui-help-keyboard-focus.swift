// SwiftUI probe: does a `.help` tooltip ever show for KEYBOARD focus on macOS? (Bismuth gap, record 530.)
//
// HOW TO RUN (compiled form, SA-O; needs an UNLOCKED screen; takes about 20 s and activates its own window):
//
//   xcrun swiftc docs/probes/swiftui-help-keyboard-focus.swift -o /tmp/help-focus
//   /tmp/help-focus
//
// Every event is a synthesized NSEvent handed to this app's own `NSApp.sendEvent`; nothing is posted at the HID tap,
// the pointer is not moved and no system setting is read for writing (`AppleKeyboardUIMode` is only printed).
//
// ARMS. The window holds: TextField "one" (no help), TextField "two" (.help), a `.focusable()` square (.help),
// a Button (.help) and a Toggle (.help). Tab is sent repeatedly; after each Tab the probe waits 4 s and lists the
// windows of this process whose class name holds "ToolTip", with the first responder and the focused AX element's help.
// POSITIVE CONTROL C1: a tooltip is forced through AppKit's private `NSToolTipManager` so that "no tooltip window"
// is a reading of a working instrument. If C1 prints none, the K arms are UNRESOLVED.
//
// Pass the argument `fields` to leave the square out (with it in, Tab stays on the square once there).
//
// RECORDED 2026-12-25, macOS (Darwin 27.3), screen unlocked, AppleKeyboardUIMode=0, fullKeyboardAccess=false.
// A run counts only when `window key=true` and `C1 before` shows NSToolTipPanel (C1 is flaky otherwise).
//
// `fields` arm, two runs, identical, both valid:
//   window key=true appActive=true
//   C1 before forced tooltip: ["NSToolTipPanel"]
//   A0 focus=nil responder: NSWindow  tooltips: []
//   K1 focus=one  (field editor)  tooltips: []
//   K2 focus=two  (field editor, `.help`)  tooltips: []
//   K3..K6 alternate one / two, each after a 4 s wait: tooltips: []
//   C1 after forced tooltip: ["NSToolTipPanel"]
// Button and Toggle are never reached by Tab with Keyboard Navigation off.
//
// Default arm (with the square), one valid run: C1 before ["NSToolTipPanel"]; K1..K5 focus=square (`.focusable()`,
// `.help`), 4 s each: tooltips: []; K6 focus=one: []. Its second run never became active (C1 before [], invalid).
//
// So SwiftUI shows no tooltip for keyboard focus. `.help`'s accessibility side (AXHelp) is
// swiftui-menus-popovers.swift H1..H5.

import AppKit
import SwiftUI

@MainActor var focusedName = "nil"

struct Content: View {
    @FocusState var focus: String?
    @State var one = ""
    @State var two = ""
    @State var on = false
    var body: some View {
        VStack(spacing: 12) {
            TextField("one", text: $one).focused($focus, equals: "one")
            TextField("two", text: $two).help("Help for field two").focused($focus, equals: "two")
            if !CommandLine.arguments.contains("fields") {
                Color.blue.frame(width: 60, height: 30).focusable().help("Help for the focusable square")
                    .focused($focus, equals: "square")
            }
            Button("Button") {}.help("Help for the button").focused($focus, equals: "button")
            Toggle("Toggle", isOn: $on).help("Help for the toggle").focused($focus, equals: "toggle")
        }
        .padding(20)
        .frame(width: 320, height: 260)
        .onChange(of: focus) { _, new in focusedName = new ?? "nil" }
    }
}

@MainActor func pump(_ seconds: Double) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) {
            NSApp.sendEvent(e)
        }
    }
}

@MainActor func toolTipWindows() -> [String] {
    NSApp.windows.filter { $0.isVisible && String(describing: type(of: $0)).contains("ToolTip") }
        .map { String(describing: type(of: $0)) }
}

@MainActor func allViews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allViews) }

@MainActor func describeResponder(_ window: NSWindow) -> String {
    guard let responder = window.firstResponder else { return "nil" }
    if let editor = responder as? NSTextView, let field = editor.delegate as? NSTextField {
        return "field editor of '\(field.placeholderString ?? "?")' help=\(field.accessibilityHelp() ?? "nil") toolTip=\(field.toolTip ?? "nil")"
    }
    let object = responder as AnyObject
    var help = "?"
    if let element = object.accessibilityFocusedUIElement as? NSObject,
       element.responds(to: NSSelectorFromString("accessibilityHelp")),
       let value = element.value(forKey: "accessibilityHelp") as? String {
        help = value
    }
    return "\(type(of: responder)) focusedAXHelp=\(help)"
}

@MainActor func tab(_ window: NSWindow) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: window.windowNumber, context: nil, characters: "\t",
                                     charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48)!
        NSApp.sendEvent(event)
    }
}

@MainActor func control(_ window: NSWindow, _ label: String) {
    guard let type = NSClassFromString("NSToolTipManager") as? NSObject.Type,
          let manager = type.perform(NSSelectorFromString("sharedToolTipManager"))?.takeUnretainedValue() as? NSObject
    else { print("\(label): UNAVAILABLE, no NSToolTipManager"); return }
    let selector = NSSelectorFromString("_displayTemporaryToolTipForView:withString:")
    guard manager.responds(to: selector), let view = window.contentView else { print("\(label): UNAVAILABLE, no selector"); return }
    _ = manager.perform(selector, with: view, with: "control" as NSString)
    pump(1)
    print("\(label) forced tooltip: \(toolTipWindows())")
    for tip in NSApp.windows where String(describing: Swift.type(of: tip)).contains("ToolTip") { tip.orderOut(nil) }
    pump(1)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 320, height: 260), styleMask: [.titled],
                          backing: .buffered, defer: false)
    window.contentView = NSHostingView(rootView: Content())
    app.finishLaunching()
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    pump(1.5)
    print("AppleKeyboardUIMode=\(UserDefaults.standard.integer(forKey: "AppleKeyboardUIMode")) fullKeyboardAccess=\(NSApp.isFullKeyboardAccessEnabled)")
    print("window key=\(window.isKeyWindow) appActive=\(NSApp.isActive)")
    control(window, "C1 before")
    print("A0 focus=\(focusedName) responder: \(describeResponder(window))  tooltips: \(toolTipWindows())")
    for index in 1...6 {
        tab(window)
        pump(4)
        print("K\(index) after Tab: focus=\(focusedName) responder: \(describeResponder(window))  tooltips: \(toolTipWindows())")
    }
    control(window, "C1 after")
}
