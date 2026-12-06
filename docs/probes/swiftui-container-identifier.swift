// SwiftUI probe (DA-/SP-O): what an NSHostingView publishes as AXIdentifier and
// AXRole when .accessibilityIdentifier(_:) is written on a VStack, Group,
// ScrollView, a custom View and a List, over children with their own
// identifiers, children with none, Button children, a container made
// .accessibilityElement(children: .contain), and a child identifier written
// outside vs inside other modifiers. Evidence for the container-identifier
// ruling (record 477).
//
// HOW TO RUN (Apple's toolchain; needs a window server):
//
//   /usr/bin/swift docs/probes/swiftui-container-identifier.swift 2>&1 \
//     | grep -v 'Connection\]\|ntents\|warning:\|deprecated\|^ *[0-9]* |\|^ *|\|note:\|WARNING: Application performed a reentrant'
//
// RECORDED OUTPUT (macOS 27.2, 2026-12-05, two identical runs; the NSHostingView line and the grep'd noise dropped, `role=`/`sub=`/`label=nil` fields trimmed to the ones that matter):
//   V1/G1/C1 VStack, Group, custom view { Text a(id a); Button b(id b) }.id(c): StaticText id=c ; Button id=c   (container id OVERWRITES)
//   V2/G2/C2 the same with no child ids: StaticText id=c ; Button id=c
//   P1  VStack { ForEach Button(id r_i) }.id(c): three AXButton, all id=c
//   S1  ScrollView { VStack { Text a(id a); Button b(id b) } }.id(c): HostingScrollView AXScrollArea id=c { StaticText id=a ; Button id=b }
//   S2  the same, children with no ids: AXScrollArea id=c { StaticText ; Button } (no child reads c)
//   P2  ScrollView { VStack { ForEach Button(id r_i) } }.id(c): AXScrollArea id=c { AXButton id=r0, r1, r2 }
//   P3  P2 with each Button .accessibilityElement(children: .combine): the same, AXButton id=r_i (a combined Button keeps its role)
//   L1/L2 List.id(c): the AXOutline carries id=c, rows are NSOutlineRow (no per-element ids readable)
//   K1  VStack{...own ids}.contain.id(c): AXGroup id=c { StaticText id=a ; Button id=b }
//   K2  ScrollView{...}.contain.id(c): AXScrollArea id=c { id=a ; id=b }
//   K3  VStack{none}.contain.id(c): AXGroup id=c { StaticText ; Button } (children inherit nothing)
//   O1/O2 Button.id(x).disabled(true) and .disabled(true).id(x) in a VStack.id(c): Button id=c disabled (outer wins, either order)
//   O3/O4 Text.opacity.id(x) and Text.id(x).opacity in a ScrollView.id(c): AXScrollArea id=c { StaticText id=x }
//   W1..W6 ScrollView{Text a(id a)} with .id(c) after .frame, after .padding, on a custom view, inside a VStack, written twice (.id(s).id(c)), before .frame:
//       every one: AXScrollArea id=c { StaticText id=a }  (the identifier names the scroller however it reaches it; the outer of two wins)
//
// Full output of the second run is kept in docs/record/477-container-identifier.md.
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
struct Rows: View {
    var body: some View { VStack { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") } }
}
@MainActor func run() {
    // own ids
    show("V1 VStack{Text a(id a); Button b(id b)}.id(c)", VStack { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") }.accessibilityIdentifier("c"))
    show("G1 Group{Text a(id a); Button b(id b)}.id(c)", Group { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") }.accessibilityIdentifier("c"))
    show("S1 ScrollView{VStack{Text a(id a); Button b(id b)}}.id(c)", ScrollView { VStack { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") } }.accessibilityIdentifier("c"))
    show("S1b ScrollView{Text a(id a)}.id(c)", ScrollView { Text("a").accessibilityIdentifier("a") }.accessibilityIdentifier("c"))
    show("C1 Rows().id(c)", Rows().accessibilityIdentifier("c"))
    show("L1 List{Text a(id a); Button b(id b)}.id(c)", List { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") }.accessibilityIdentifier("c"))
    // none
    show("V2 VStack{Text a; Button b}.id(c)", VStack { Text("a"); Button("b") {} }.accessibilityIdentifier("c"))
    show("G2 Group{Text a; Button b}.id(c)", Group { Text("a"); Button("b") {} }.accessibilityIdentifier("c"))
    show("S2 ScrollView{VStack{Text a; Button b}}.id(c)", ScrollView { VStack { Text("a"); Button("b") {} } }.accessibilityIdentifier("c"))
    show("C2 custom{Text a; Button b}.id(c)", Plain().accessibilityIdentifier("c"))
    show("L2 List{Text a; Button b}.id(c)", List { Text("a"); Button("b") {} }.accessibilityIdentifier("c"))
    // palette
    show("P1 VStack{ForEach rows Button(id r_i)}.id(c)", VStack { ForEach(0..<3, id: \.self) { i in Button("row\(i)") {}.accessibilityIdentifier("r\(i)") } }.accessibilityIdentifier("c"))
    show("P2 ScrollView{VStack{ForEach Button(id r_i)}}.id(c)", ScrollView { VStack { ForEach(0..<3, id: \.self) { i in Button("row\(i)") {}.accessibilityIdentifier("r\(i)") } } }.accessibilityIdentifier("c"))
    show("P3 ScrollView{VStack{ForEach Button.combine (id r_i)}}.id(c)", ScrollView { VStack { ForEach(0..<3, id: \.self) { i in Button("row\(i)") {}.accessibilityElement(children: .combine).accessibilityIdentifier("r\(i)") } } }.accessibilityIdentifier("c"))
    // contain
    show("K1 VStack{...own ids}.contain.id(c)", VStack { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") }.accessibilityElement(children: .contain).accessibilityIdentifier("c"))
    show("K2 ScrollView{...}.contain.id(c)", ScrollView { VStack { Text("a").accessibilityIdentifier("a"); Button("b") {}.accessibilityIdentifier("b") } }.accessibilityElement(children: .contain).accessibilityIdentifier("c"))
    show("K3 VStack{none}.contain.id(c)", VStack { Text("a"); Button("b") {} }.accessibilityElement(children: .contain).accessibilityIdentifier("c"))
    // order
    show("O1 Button.id(x).disabled(true) in VStack.id(c)", VStack { Button("b") {}.accessibilityIdentifier("x").disabled(true) }.accessibilityIdentifier("c"))
    show("O2 Button.disabled(true).id(x) in VStack.id(c)", VStack { Button("b") {}.disabled(true).accessibilityIdentifier("x") }.accessibilityIdentifier("c"))
    show("O3 Text.opacity.id(x) in ScrollView.id(c)", ScrollView { Text("t").opacity(0.5).accessibilityIdentifier("x") }.accessibilityIdentifier("c"))
    show("O4 Text.id(x).opacity in ScrollView.id(c)", ScrollView { Text("t").accessibilityIdentifier("x").opacity(0.5) }.accessibilityIdentifier("c"))
    // a scroller behind another modifier or a custom view
    show("W1 ScrollView{Text a(id a)}.frame(w,h).id(c)", ScrollView { Text("a").accessibilityIdentifier("a") }.frame(width: 200, height: 200).accessibilityIdentifier("c"))
    show("W2 ScrollView{Text a(id a)}.padding().id(c)", ScrollView { Text("a").accessibilityIdentifier("a") }.padding().accessibilityIdentifier("c"))
    show("W3 custom{ScrollView{Text a(id a)}}.id(c)", Scroller().accessibilityIdentifier("c"))
    show("W4 VStack{ScrollView{Text a(id a)}}.id(c)", VStack { ScrollView { Text("a").accessibilityIdentifier("a") } }.accessibilityIdentifier("c"))
    show("W5 ScrollView{Text a(id a)}.id(s).id(c)", ScrollView { Text("a").accessibilityIdentifier("a") }.accessibilityIdentifier("s").accessibilityIdentifier("c"))
    show("W6 ScrollView{Text a(id a)}.id(c).frame(w,h)", ScrollView { Text("a").accessibilityIdentifier("a") }.accessibilityIdentifier("c").frame(width: 200, height: 200))
    spin(0.2)
}
struct Scroller: View { var body: some View { ScrollView { Text("a").accessibilityIdentifier("a") } } }
struct Plain: View { var body: some View { VStack { Text("a"); Button("b") {} } } }
MainActor.assumeIsolated { run() }
