// SwiftUI probe (MP-, record 507): what a macOS `.menu` Picker draws and exposes with a title, with the
// `label:` form, with `.labelsHidden()`, in a VStack/HStack, in a Form and in a window toolbar.
// Evidence for MetalFlow's report (a menu Picker with no separate label).
//
// HOW TO RUN (Apple's toolchain; needs a window server):
//
//   swiftc -O -o /tmp/mplabel docs/probes/swiftui-menu-picker-label.swift && /tmp/mplabel 2>&1 \
//     | grep -v 'Connection\]\|ntents\|WARNING: Application performed a reentrant'
//
// Each case prints the accessibility elements (role, label, value, frame in the hosting view's top-left space)
// and the hosting view's fitting size.
//
// RECORDED (macOS 27.2, 2026-12-18, two runs identical but for toolbar item UUIDs; role, text, frame x y w h in the hosting view, top-left):
//   P1/P2/P8 VStack, HStack or default style, Picker("Repo").menu (16 pt padding): AXStaticText "Repo" 16.2,20 32x16 ; AXPopUpButton value=One 56,16 73x24 (no label)
//   P3 Picker(selection:){..} label:{Text("Repo:")}.menu: AXStaticText "Repo:" 16.2,20 35x16 ; AXPopUpButton value=One 59,16 73x24
//   P4 Picker("Repo").menu.labelsHidden(): one element, AXPopUpButton label=Repo value=One 16,16 73x24
//   P5 the label form with .labelsHidden(): one element, AXPopUpButton label="Repo:" value=One
//   P6 Form(.grouped){Picker("Repo")}: AXStaticText "Repo" at the row's leading edge (30), AXPopUpButton at the trailing edge (298..370 in a 360 row)
//   P7 Form (automatic){Picker("Repo")}: as P1 (title, 8, button), no leading/trailing split
//   P9 Picker("").menu: one element, the pop-up button, no static text
//   P10 label:{Label("Repo", systemImage: "folder")}: AXStaticText "Repo" only (the icon is dropped), 57.2 wide ; button as P1
//   P11 Picker("Repo") under .frame(width: 120): title 32 wide, button 72 wide (shrinks 1)
//   T1/T2 a window toolbar item: no title beside the button; the NSToolbarItem label is "Repo" / "Repo:" (the overflow and customisation label) and its view holds one AXPopUpButton
// READ: the title is drawn before the button, 8 apart, centred on it; the button shows only the selected option.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func str(_ v: Any?) -> String { v.map { "\($0)" } ?? "nil" }
func kv(_ o: NSObject, _ key: String) -> Any? {
    let isKey = "is" + key.prefix(1).uppercased() + key.dropFirst()
    guard o.responds(to: Selector(key)) || o.responds(to: Selector(isKey)) else { return nil }
    return o.value(forKey: key)
}
@MainActor func kids(_ o: NSObject) -> [NSObject] { ((kv(o, "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject } }
@MainActor func line(_ o: NSObject, in root: NSView) -> String {
    var s = "\(type(of: o))".components(separatedBy: "<").first!
    s += " role=\(str(kv(o, "accessibilityRole"))) label=\(str(kv(o, "accessibilityLabel"))) value=\(str(kv(o, "accessibilityValue")))"
    if let f = kv(o, "accessibilityFrame") as? NSRect, let w = root.window {
        let r = w.convertFromScreen(f)
        let v = root.convert(r, from: nil)
        let top = root.isFlipped ? v.minY : root.bounds.height - v.maxY
        s += String(format: " frame=(x %.1f y %.1f w %.1f h %.1f)", v.minX, top, v.width, v.height)
    }
    return s
}
@MainActor func describe(_ o: NSObject, _ root: NSView, _ d: Int = 0) {
    print(String(repeating: "  ", count: d) + line(o, in: root))
    if d < 4 { for k in kids(o).prefix(6) { describe(k, root, d + 1) } }
}
var windows: [NSWindow] = []
@MainActor func show<V: View>(_ name: String, _ v: V, size: CGSize = CGSize(width: 400, height: 120)) {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: size.width, height: size.height),
                     styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    w.contentView = h
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin(0.5)
    print("=== \(name)  fitting=\(h.fittingSize)")
    describe(h, h)
    windows.append(w)
}
@MainActor func showToolbar<V: View>(_ name: String, _ v: V) {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 500, height: 200),
                     styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentViewController = NSHostingController(rootView: v)
    w.orderFrontRegardless(); w.makeKey(); spin(0.8)
    print("=== \(name)")
    if let tb = w.toolbar {
        for item in tb.items {
            print("  toolbar item id=\(item.itemIdentifier.rawValue) label=\(item.label) view=\(item.view.map { "\(type(of: $0)) \($0.frame)" } ?? "nil")")
            if let view = item.view { describe(view, view) }
        }
    } else { print("  no NSToolbar") }
    // Titlebar accessibility.
    if let c = w.contentView?.superview { describe(c, c) }
    windows.append(w)
}
NSApplication.shared.setActivationPolicy(.accessory)
NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
struct Opt: View { var body: some View { Text("One").tag(1); Text("Two").tag(2) } }
@MainActor func run() {
    let b = Binding<Int>(get: { 1 }, set: { _ in })
    show("P1 VStack{Picker(Repo).menu}", VStack(alignment: .leading) { Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu) }.padding())
    show("P2 HStack{Picker(Repo).menu}", HStack { Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu) }.padding())
    show("P3 Picker(selection:){}label:{Text(Repo:)}.menu", Picker(selection: b) { Opt() } label: { Text("Repo:") }.pickerStyle(.menu).padding())
    show("P4 Picker(Repo).menu.labelsHidden", Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu).labelsHidden().padding())
    show("P5 Picker(label: Text).labelsHidden", Picker(selection: b) { Opt() } label: { Text("Repo:") }.pickerStyle(.menu).labelsHidden().padding())
    show("P6 Form{Picker(Repo).menu}", Form { Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu) }.formStyle(.grouped), size: CGSize(width: 400, height: 200))
    show("P7 Form{Picker(Repo).menu} (default form style)", Form { Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu) }, size: CGSize(width: 400, height: 120))
    show("P8 VStack{Picker(Repo) default style}", VStack(alignment: .leading) { Picker("Repo", selection: b) { Opt() } }.padding())
    show("P9 VStack{Picker(\"\").menu}", VStack(alignment: .leading) { Picker("", selection: b) { Opt() }.pickerStyle(.menu) }.padding())
    show("P10 label with Label(Repo, systemImage)", Picker(selection: b) { Opt() } label: { Label("Repo", systemImage: "folder") }.pickerStyle(.menu).padding())
    show("P11 Picker(Repo) in 120pt wide frame", Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu).frame(width: 120).padding())
    showToolbar("T1 toolbar{Picker(Repo).menu}", Text("body").toolbar { ToolbarItem { Picker("Repo", selection: b) { Opt() }.pickerStyle(.menu) } })
    showToolbar("T2 toolbar{Picker(label:).menu}", Text("body").toolbar { ToolbarItem { Picker(selection: b) { Opt() } label: { Text("Repo:") }.pickerStyle(.menu) } })
    spin(0.2)
}
MainActor.assumeIsolated { run() }
