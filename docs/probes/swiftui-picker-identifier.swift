// SwiftUI probe (DA-, record 498): where an NSHostingView publishes
// AXIdentifier when .accessibilityIdentifier(_:) is written on a titled Picker
// (.menu, .segmented, .radioGroup, with .labelsHidden(), inside a Form, the
// modifier before and after .pickerStyle), a Toggle, a TextField and a Slider.
// Evidence for the picker-identifier ruling (Bismuth's report: the identifier
// lands on the title text and on the pop-up button).
//
// HOW TO RUN (Apple's toolchain; needs a window server). Compile first: `swift file.swift` fails with
// "Failed to materialize symbols" on this file.
//
//   swiftc -O -o /tmp/pidprobe docs/probes/swiftui-picker-identifier.swift && /tmp/pidprobe 2>&1 \
//     | grep -v 'Connection\]\|ntents\|WARNING: Application performed a reentrant'
//
// RECORDED OUTPUT (macOS 27.2, 2026-12-08, two runs identical but for one object address; role / label / value / id, the NSHostingView line dropped):
//   M1 Picker("Permission").pickerStyle(.menu).id(c): StaticText value=Permission (no id) ; AXPopUpButton value=One id=c
//   M2 the id before .pickerStyle(.menu): the same
//   M3 .menu + .labelsHidden() + id: one element, AXPopUpButton label=Permission value=One id=c
//   M4 inside a Form: the same as M1
//   M5 default style: the same as M1
//   M6 .menu with an empty title: one element, AXPopUpButton id=c
//   S1 .segmented: StaticText Permission (no id) ; AXRadioGroup id=c { two AXRadioButton segments, no id }
//   R1 .radioGroup: StaticText Permission (no id) ; AXRadioGroup id=c { two AXRadioButton, no id }
//   T1/T2 Toggle("Label") default and .checkbox: one AXCheckBox label=Label id=c
//   F1 TextField("Title").id(c): one AXTextField value=x id=c (no title element)
//   F2 the same inside a Form: StaticText Title (no id) ; AXTextField id=c
//   L1 Slider(value:){Text("Volume")}.id(c): StaticText Volume (no id) ; AXSlider id=c
//   X1 HStack{ Text; Picker.labelsHidden() }.id(c): the StaticText and the AXPopUpButton both id=c (a container overwrites its children)
//
// The identifier of a control is the control's alone, never its title's. Evidence for record 498 (DA-F).
//
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func str(_ v: Any?) -> String { v.map { "\($0)" } ?? "nil" }
/// KVC, guarded: AppKit's own row/cell mock elements are not KVC-compliant for
/// the accessibility keys, and an undefined key raises.
func kv(_ o: NSObject, _ key: String) -> Any? {
    let isKey = "is" + key.prefix(1).uppercased() + key.dropFirst()
    guard o.responds(to: Selector(key)) || o.responds(to: Selector(isKey)) else { return nil }
    return o.value(forKey: key)
}
@MainActor func kids(_ o: NSObject) -> [NSObject] { ((kv(o, "accessibilityChildren") as? [Any]) ?? []).compactMap { $0 as? NSObject } }
@MainActor func customActions(_ o: NSObject) -> [NSAccessibilityCustomAction] {
    (kv(o, "accessibilityCustomActions") as? [NSAccessibilityCustomAction]) ?? []
}
@MainActor func line(_ o: NSObject) -> String {
    var s = "\(type(of: o))".components(separatedBy: "<").first!
    s += " role=\(str(kv(o, "accessibilityRole"))) sub=\(str(kv(o, "accessibilitySubrole")))"
    s += " label=\(str(kv(o, "accessibilityLabel"))) value=\(str(kv(o, "accessibilityValue")))"
    if let help = kv(o, "accessibilityHelp") as? String, !help.isEmpty { s += " help=\(help)" }
    if let ident = kv(o, "accessibilityIdentifier") as? String, !ident.isEmpty { s += " id=\(ident)" }
    if (kv(o, "accessibilitySelected") as? Bool) == true { s += " selected" }
    if (kv(o, "accessibilityEnabled") as? Bool) == false { s += " disabled" }
    let names = customActions(o).map(\.name)
    if !names.isEmpty { s += " custom=\(names)" }
    if str(kv(o, "accessibilityRole")) == "AXOutline" { s += " rows=\((kv(o, "accessibilityRows") as? [Any])?.count ?? -1)" }
    s += " kids=\(kids(o).count)"
    return s
}
@MainActor func describe(_ o: NSObject, _ d: Int = 0, maxDepth: Int = 4, maxKids: Int = 5) {
    print(String(repeating: "  ", count: d) + line(o))
    if d < maxDepth { for k in kids(o).prefix(maxKids) { describe(k, d + 1, maxDepth: maxDepth, maxKids: maxKids) } }
}
@MainActor func perform(_ e: NSObject, _ sel: String) -> Bool {
    typealias Fn = @convention(c) (AnyObject, Selector) -> Bool
    return unsafeBitCast(e.method(for: Selector(sel)), to: Fn.self)(e, Selector(sel))
}
/// Depth-first, first node with this role.
@MainActor func find(_ o: NSObject, role: String) -> NSObject? {
    if str(kv(o, "accessibilityRole")) == role { return o }
    for k in kids(o) { if let f = find(k, role: role) { return f } }
    return nil
}
final class Counter: @unchecked Sendable { var n = 0; var log: [String] = [] }
var windows: [NSWindow] = []
@MainActor func host<V: View>(_ name: String, _ v: V, size: CGSize = CGSize(width: 300, height: 300)) -> NSHostingView<V> {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: size.width, height: size.height),
                     styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    w.contentView = h
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin(0.5)
    print("=== \(name)"); windows.append(w)
    return h
}
@MainActor func show<V: View>(_ name: String, _ v: V, size: CGSize = CGSize(width: 300, height: 300)) {
    describe(host(name, v, size: size))
}
NSApplication.shared.setActivationPolicy(.accessory)
NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
struct Opt: View { var body: some View { Text("One").tag(1); Text("Two").tag(2) } }
@MainActor func run() {
    let b = Binding<Int>(get: { 1 }, set: { _ in })
    let t = Binding<String>(get: { "x" }, set: { _ in })
    let on = Binding<Bool>(get: { false }, set: { _ in })
    let d = Binding<Double>(get: { 0.5 }, set: { _ in })
    show("M1 menu Picker(Permission).menu.id(c)", Picker("Permission", selection: b) { Opt() }.pickerStyle(.menu).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("M2 menu Picker.id(c).menu", Picker("Permission", selection: b) { Opt() }.accessibilityIdentifier("c").pickerStyle(.menu), size: CGSize(width: 300, height: 80))
    show("M3 menu Picker.menu.labelsHidden.id(c)", Picker("Permission", selection: b) { Opt() }.pickerStyle(.menu).labelsHidden().accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("M4 Form{menu Picker.id(c)}", Form { Picker("Permission", selection: b) { Opt() }.pickerStyle(.menu).accessibilityIdentifier("c") }, size: CGSize(width: 400, height: 120))
    show("M5 menu Picker default style.id(c)", Picker("Permission", selection: b) { Opt() }.accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("M6 menu Picker.id(c) no title (empty)", Picker("", selection: b) { Opt() }.pickerStyle(.menu).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("S1 segmented Picker(Permission).id(c)", Picker("Permission", selection: b) { Opt() }.pickerStyle(.segmented).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("R1 radioGroup Picker(Permission).id(c)", Picker("Permission", selection: b) { Opt() }.pickerStyle(.radioGroup).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 120))
    show("T1 Toggle(Label).id(c)", Toggle("Label", isOn: on).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("T2 Toggle(Label).checkbox.id(c)", Toggle("Label", isOn: on).toggleStyle(.checkbox).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("F1 TextField(Title).id(c)", TextField("Title", text: t).accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("F2 Form{TextField(Title).id(c)}", Form { TextField("Title", text: t).accessibilityIdentifier("c") }, size: CGSize(width: 300, height: 80))
    show("L1 Slider(Label).id(c)", Slider(value: d) { Text("Volume") }.accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    show("X1 HStack{Text Permission; Picker labelsHidden}.id(c) (control)", HStack { Text("Permission"); Picker("Permission", selection: b) { Opt() }.labelsHidden() }.accessibilityIdentifier("c"), size: CGSize(width: 300, height: 80))
    spin(0.2)
}
MainActor.assumeIsolated { run() }
