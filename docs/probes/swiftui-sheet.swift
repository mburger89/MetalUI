// SwiftUI probe: `.sheet(isPresented:onDismiss:content:)` and
// `.sheet(item:onDismiss:content:)` on macOS (feat/sheet, record 484).
// Evidence for the `SV-` sheet rulings in
// docs/superpowers/2026-10-04-platform-services-decisions.md.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-sheet.swift -o /tmp/sheet-probe
//   /tmp/sheet-probe
//
// Headless: events are synthesized NSEvents handed to NSApp.sendEvent or to a
// window; nothing is posted at the HID tap.
//
// THE INSTRUMENTS. Each arm hosts a view in a titled 300 x 200 NSWindow
// (content area), presents a sheet by flipping an ObservableObject, and reads
// `NSWindow.attachedSheet`, the sheet window's frame against its parent's,
// `isKeyWindow`, `firstResponder`; presses are `NSApp.sendEvent` with a
// mouse-down/up at a window point or a key-down at the parent or the sheet.
// POSITIVE CONTROLS: P0 (no sheet: no attachedSheet; a click on the parent's
// button fires it) against S2 (the same click with a sheet up).
//
// OUTPUT, verbatim: see below (filled in by the recording run).

import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
final class Log: @unchecked Sendable { var lines: [String] = [] ; func take() -> String { defer { lines = [] }; return lines.joined(separator: ",") } }
let log = Log()
struct Item: Identifiable { let id: Int }
final class Model: ObservableObject {
    @Published var shown = false
    @Published var inner = false
    @Published var item: Item? = nil
    @Published var text = ""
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
func fmt(_ r: NSRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))" }
@MainActor func geometry(_ w: NSWindow) -> String {
    guard let s = w.attachedSheet else { return "no sheet" }
    let p = w.frame, f = s.frame
    return "sheet \(Int(f.width))x\(Int(f.height)) parent \(Int(p.width))x\(Int(p.height)) contentLayoutRect.h=\(Int(w.contentLayoutRect.height)) "
        + "dx(left)=\(Int(f.minX - p.minX)) dx(right)=\(Int(p.maxX - f.maxX)) gapBelowParentTop=\(Int(p.maxY - f.maxY)) "
        + "sheetParent=\(s.sheetParent === w) isSheet=\(s.isSheet) styleMask=\(s.styleMask.rawValue)"
}
@MainActor func click(_ w: NSWindow, _ x: CGFloat, _ yFromTop: CGFloat) {
    let p = NSPoint(x: x, y: w.contentLayoutRect.maxY - yFromTop)
    for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let e = NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        NSApp.sendEvent(e)
    }
    spin(0.3)
}
@MainActor func key(_ w: NSWindow, _ chars: String, code: UInt16, flags: NSEvent.ModifierFlags = []) {
    for t in [NSEvent.EventType.keyDown, .keyUp] {
        let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: w.windowNumber, context: nil, characters: chars,
                                 charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        NSApp.sendEvent(e)
    }
    spin(0.5)
}
@MainActor func esc(_ w: NSWindow) { key(w, "\u{1b}", code: 53) }
@MainActor func present(_ m: Model, _ w: NSWindow) { m.shown = true; spin(1.0) }
func state(_ w: NSWindow) -> String {
    "sheet=\(w.attachedSheet != nil) parentKey=\(w.isKeyWindow) sheetKey=\(w.attachedSheet?.isKeyWindow ?? false)"
}

struct SheetBody: View {
    var label = "Sheet"
    var body: some View { Text(label).padding(20) }
}
struct Plain: View {
    @ObservedObject var m: Model
    let arm: String
    var body: some View {
        let base = VStack {
            Button("ParentButton") { log.lines.append("parentButton") }
        }.frame(width: 300, height: 200, alignment: .top)
            .overlay(alignment: .bottom) { Button("KeyButton") { log.lines.append("parentCmdK") }.keyboardShortcut("k") }
        switch arm {
        case "sized":
            base.sheet(isPresented: $m.shown) { Text("Sheet").frame(width: 240, height: 120) }
        case "ideal":
            base.sheet(isPresented: $m.shown) { SheetBody() }
        case "flexible":
            base.sheet(isPresented: $m.shown) { Color.red }
        case "flex2":
            base.sheet(isPresented: $m.shown) { Color.red.frame(maxWidth: .infinity, maxHeight: .infinity) }
        case "minOnly":
            base.sheet(isPresented: $m.shown) { Text("Min").frame(minWidth: 300, minHeight: 200) }
        case "text":
            base.sheet(isPresented: $m.shown) { Text("A rather long sentence of text in a sheet that wraps around when too wide to fit on one line at all").padding(20) }
        case "big":
            base.sheet(isPresented: $m.shown) { Text("Big").frame(width: 800, height: 600) }
        case "cancelButton":
            base.sheet(isPresented: $m.shown) {
                VStack { Text("S"); Button("Cancel") { log.lines.append("cancelAction"); m.shown = false }.keyboardShortcut(.cancelAction)
                    Button("Other") { log.lines.append("other") } }.padding(20)
            }
        case "roleCancel":
            base.sheet(isPresented: $m.shown) {
                VStack { Text("S"); Button("Cancel", role: .cancel) { log.lines.append("roleCancel"); m.shown = false } }.padding(20)
            }
        case "noCancel":
            base.sheet(isPresented: $m.shown) {
                VStack { Text("S"); Button("Done") { log.lines.append("done") } }.padding(20)
            }
        case "disabled":
            base.sheet(isPresented: $m.shown) { SheetBody().interactiveDismissDisabled() }
        case "ondismiss":
            base.sheet(isPresented: Binding(get: { m.shown }, set: { log.lines.append("set(\($0))"); m.shown = $0 }),
                       onDismiss: { log.lines.append("onDismiss") }) {
                VStack { Text("S").onDisappear { log.lines.append("disappear") }
                    Button("Close") { log.lines.append("closeTap"); m.shown = false } }.padding(20)
            }
        case "env":
            base.sheet(isPresented: Binding(get: { m.shown }, set: { log.lines.append("set(\($0))"); m.shown = $0 }),
                       onDismiss: { log.lines.append("onDismiss") }) { EnvBody() }
        case "focus":
            base.sheet(isPresented: $m.shown) {
                VStack { TextField("a", text: $m.text); TextField("b", text: .constant("")); Button("Ok") {} }.padding(20).frame(width: 260)
            }
        case "nested":
            base.sheet(isPresented: $m.shown) {
                VStack { Text("Outer"); Button("Inner") { m.inner = true } }.padding(20)
                    .sheet(isPresented: $m.inner) { Text("Inner sheet").padding(20) }
            }
        case "item":
            base.sheet(item: $m.item, onDismiss: { log.lines.append("onDismiss") }) { (i: Item) in ItemBody(id: i.id) }
        default: base
        }
    }
}
struct EnvBody: View {
    @Environment(\.dismiss) var dismiss
    var body: some View { VStack { Text("E"); Button("Dismiss") { log.lines.append("dismissCall"); dismiss() } }.padding(20) }
}
struct ItemBody: View {
    let id: Int
    @State var started = Int.random(in: 1000...9999)
    @State var taps = 0
    var body: some View {
        VStack { Text("item \(id)"); Button("tap") { taps += 1 }
            Text("taps=\(taps)").onAppear { log.lines.append("appear(\(id),state=\(started != 0))") }.onDisappear { log.lines.append("disappear(\(id))") }
        }.padding(20)
    }
}
/// Presses the button titled `title` in `w` through the accessibility tree (`AXPress`, after AXEnhancedUserInterface
/// is set); true when one was found and the press answered true.
@MainActor func kv(_ o: NSObject, _ k: String) -> Any? { o.responds(to: Selector(k)) ? o.value(forKey: k) : nil }
@MainActor func press(_ w: NSWindow, _ title: String) -> Bool {
    func walk(_ e: NSObject, _ depth: Int) -> Bool {
        guard depth < 40 else { return false }
        let role = kv(e, "accessibilityRole") as? String
        let names = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { kv(e, $0) as? String }
        if role == "AXButton", names.contains(title) {
            typealias Fn = @convention(c) (AnyObject, Selector) -> Bool
            let sel = Selector("accessibilityPerformPress")
            return unsafeBitCast(e.method(for: sel), to: Fn.self)(e, sel)
        }
        for k in ((kv(e, "accessibilityChildren") as? [Any]) ?? []).compactMap({ $0 as? NSObject }) where walk(k, depth + 1) { return true }
        return false
    }
    guard let root = w.contentView else { return false }
    let ok = walk(root, 0); spin(0.6); return ok
}

@MainActor func axTexts(_ w: NSWindow) -> String {
    var out: [String] = []
    func walk(_ e: NSObject, _ d: Int) {
        guard d < 40 else { return }
        if kv(e, "accessibilityRole") as? String == "AXStaticText", let v = kv(e, "accessibilityValue") as? String { out.append(v) }
        for k in ((kv(e, "accessibilityChildren") as? [Any]) ?? []).compactMap({ $0 as? NSObject }) { walk(k, d + 1) }
    }
    if let c = w.contentView { walk(c, 0) }
    return out.joined(separator: " | ")
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
MainActor.assumeIsolated {
    print("--- P: control")
    do {
        let m = Model(); let w = host("P0 no sheet", Plain(m: m, arm: "none"))
        print("  \(state(w)) attached=\(w.attachedSheet == nil)")
        click(w, 150, 12); print("  click on ParentButton -> log [\(log.take())]; AXPress -> \(press(w, "ParentButton")) log [\(log.take())]; cmd-K -> ", terminator: ""); key(w, "k", code: 40, flags: [.command]); print("  log [\(log.take())] window state \(state(w))")
        w.orderOut(nil)
    }
    print("--- S1: size and placement")
    for arm in ["sized", "ideal", "flexible", "flex2", "minOnly", "text", "big"] {
        let m = Model(); let w = host("S1 \(arm)", Plain(m: m, arm: arm)); present(m, w); spin(1.5)
        print("  \(geometry(w))  \(state(w))")
        if let s = w.attachedSheet, let c = s.contentView { print("  sheet contentView=\(fmt(c.frame)) resizable=\(s.styleMask.contains(.resizable)) minSize=\(s.minSize) maxSize=\(s.maxSize)") }
        m.shown = false; spin(0.8); w.orderOut(nil)
    }
    print("--- S2: parent input while a sheet is up")
    do {
        let m = Model(); let w = host("S2 sheet up", Plain(m: m, arm: "sized")); present(m, w)
        print("  \(state(w))")
        click(w, 150, 12); print("  click ParentButton -> log [\(log.take())] sheet=\(w.attachedSheet != nil)")
        print("  AXPress on ParentButton found=\(press(w, "ParentButton")) log [\(log.take())]")
        key(w, "k", code: 40, flags: [.command]); print("  cmd-K to parent -> log [\(log.take())]")
        click(w, 5, 100); print("  click on parent outside the sheet -> sheet=\(w.attachedSheet != nil)")
        m.shown = false; spin(0.8); w.orderOut(nil)
    }
    print("--- S3: Escape")
    for arm in ["noCancel", "cancelButton", "roleCancel", "disabled"] {
        let m = Model(); let w = host("S3 \(arm): Escape to the sheet", Plain(m: m, arm: arm)); present(m, w)
        guard let s = w.attachedSheet else { print("  no sheet"); continue }
        esc(s); print("  Escape sent to sheet -> log [\(log.take())] binding=\(m.shown) sheet=\(w.attachedSheet != nil)")
        if m.shown, w.attachedSheet != nil { esc(w); print("  Escape sent to parent -> log [\(log.take())] binding=\(m.shown) sheet=\(w.attachedSheet != nil)") }
        if m.shown, let s2 = w.attachedSheet { s2.cancelOperation(nil); spin(0.5); print("  sheet.cancelOperation -> log [\(log.take())] binding=\(m.shown) sheet=\(w.attachedSheet != nil)") }
        m.shown = false; spin(0.8); w.orderOut(nil)
    }
    print("--- S4: onDismiss order")
    do {
        let m = Model(); let w = host("S4a programmatic dismiss", Plain(m: m, arm: "ondismiss")); present(m, w)
        print("  presented log [\(log.take())]")
        m.shown = false; spin(1.0); print("  binding written false from code -> log [\(log.take())] sheet=\(w.attachedSheet != nil)")
        w.orderOut(nil)
        let m2 = Model(); let w2 = host("S4b dismiss by a button writing the binding", Plain(m: m2, arm: "ondismiss")); present(m2, w2)
        _ = log.take()
        _ = press(w2.attachedSheet!, "Close")
        print("  Close tapped -> log [\(log.take())] sheet=\(w2.attachedSheet != nil)")
        w2.orderOut(nil)
        let m3 = Model(); let w3 = host("S4c Escape", Plain(m: m3, arm: "ondismiss")); present(m3, w3)
        _ = log.take(); esc(w3.attachedSheet!); print("  Escape -> log [\(log.take())] binding=\(m3.shown) sheet=\(w3.attachedSheet != nil)")
        w3.orderOut(nil)
    }
    print("--- S5: item identity")
    do {
        let m = Model(); let w = host("S5 item", Plain(m: m, arm: "item"))
        m.item = Item(id: 1); spin(1.0); print("  item 1 -> log [\(log.take())] sheet=\(w.attachedSheet != nil)")
        if let s = w.attachedSheet { _ = press(s, "tap"); _ = press(s, "tap") }
        print("  before the swap texts [\(w.attachedSheet.map(axTexts) ?? "")]")
        m.item = Item(id: 2); spin(1.0); print("  item 2 while presented -> log [\(log.take())] sheet=\(w.attachedSheet != nil) texts [\(w.attachedSheet.map(axTexts) ?? "")]")
        if let s = w.attachedSheet { print("  sheet frame \(fmt(s.frame))") }
        m.item = Item(id: 2); spin(0.5); print("  the same id again -> log [\(log.take())]")
        m.item = nil; spin(1.0); print("  item nil -> log [\(log.take())] sheet=\(w.attachedSheet != nil)")
        w.orderOut(nil)
    }
    print("--- S6: focus")
    do {
        let m = Model(); let w = host("S6 focus", Plain(m: m, arm: "focus")); present(m, w)
        if let s = w.attachedSheet {
            print("  \(state(w)) sheet firstResponder=\(s.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") parent firstResponder=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")")
            for i in 1...4 {
                key(s, "\t", code: 48)
                print("  Tab \(i): sheet firstResponder=\(s.firstResponder.map { String(describing: type(of: $0)) } ?? "nil") inSheet=\(s.firstResponder is NSView ? (s.firstResponder as! NSView).window === s : false) parentFR=\(w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")")
            }
        }
        m.shown = false; spin(0.8); w.orderOut(nil)
    }
    print("--- S7: dismiss")
    do {
        let m = Model(); let w = host("S7 @Environment(\\.dismiss)", Plain(m: m, arm: "env")); present(m, w)
        _ = log.take()
        _ = press(w.attachedSheet!, "Dismiss")
        print("  dismiss() -> log [\(log.take())] binding=\(m.shown) sheet=\(w.attachedSheet != nil)")
        w.orderOut(nil)
    }
    print("--- S8: nested")
    do {
        let m = Model(); let w = host("S8 nested", Plain(m: m, arm: "nested")); present(m, w)
        if let s = w.attachedSheet {
            _ = press(s, "Inner"); spin(1.0)
            print("  outer attachedSheet=\(w.attachedSheet != nil) inner attachedSheet=\(w.attachedSheet?.attachedSheet != nil) innerBinding=\(m.inner)")
            if let i = w.attachedSheet?.attachedSheet { print("  inner frame \(fmt(i.frame)) outer frame \(fmt(w.attachedSheet!.frame))") }
        }
        m.inner = false; m.shown = false; spin(0.8); w.orderOut(nil)
    }
    print("--- S9: is the parent dimmed? (screencapture -l of the parent window alone, a pixel inside its content away from the sheet)")
    do {
        func pixel(_ w: NSWindow, _ path: String) -> String {
            let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            t.arguments = ["-x", "-o", "-l", String(w.windowNumber), path]; try? t.run(); t.waitUntilExit()
            guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)), let r = NSBitmapImageRep(data: d),
                  let c = r.colorAt(x: 20, y: Int(Double(r.pixelsHigh) * 0.8))?.usingColorSpace(.sRGB) else { return "no capture" }
            return "\(c.redComponent) \(c.greenComponent) \(c.blueComponent)"
        }
        // The desktop shows through the window, so the raw values drift between runs; the ratio with / without is the datum.
        func ratio(_ a: String, _ b: String) -> String {
            let x = a.split(separator: " ").compactMap { Double($0) }, y = b.split(separator: " ").compactMap { Double($0) }
            guard x.count == 3, y.count == 3 else { return "n/a" }
            return zip(y, x).map { String(format: "%.1f", $0 / $1) }.joined(separator: " ")
        }
        let m = Model(); let w = host("S9 sized", Plain(m: m, arm: "sized")); spin(1.0)
        let before = pixel(w, "/tmp/sheet-probe-off.png"); present(m, w); spin(1.5)
        let during = pixel(w, "/tmp/sheet-probe-on.png")
        print("  parent pixel, with-sheet / without-sheet per channel (rounded to 0.1): \(ratio(before, during))")
        m.shown = false; spin(0.8); w.orderOut(nil)
    }
    print("done")
}
