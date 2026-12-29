// SwiftUI probe (record 549, `LI-J`): what an NSHostingView publishes for a `Text` with links that also carries an
// accessibility identifier, label, value, hint or header trait, written on the text or on a VStack around it.
//
// HOW TO RUN (Apple's toolchain; needs a window server):
//
//   for a in T0 T1 T2 T3 T4 T5 T6 T7 T8 T9 T10; do
//     /usr/bin/swift docs/probes/swiftui-linked-text-identifier.swift $a 2>/dev/null; echo "$a exit=$?"; done
//
// RECORDED OUTPUT (macOS 27.3, 2026-12-29, two identical runs; the NSHostingView line, nil fields and `disabled` trimmed.
// T5 printed the text (kids=2) and its process exited 134 before the link lines; every other arm exited 0):
//   === T0 Text(links)
//     role=AXStaticText value=two aa and bb kids=2
//       LinkElement role=AXLink label=aa id=https://x.org kids=0
//       LinkElement role=AXLink label=bb id=probe://b kids=0
//   T0 exit=0
//   === T1 Text(links).id(t)
//     role=AXStaticText value=two aa and bb id=t kids=2
//       LinkElement role=AXLink label=aa id=https://x.org kids=0
//       LinkElement role=AXLink label=bb id=probe://b kids=0
//   T1 exit=0
//   === T2 VStack{Text(links); Text p}.id(c)
//     role=AXStaticText value=two aa and bb id=c kids=2
//       LinkElement role=AXLink label=aa id=https://x.org kids=0
//       LinkElement role=AXLink label=bb id=probe://b kids=0
//     role=AXStaticText value=p id=c kids=0
//   T2 exit=0
//   === T3 VStack{Text(links).id(t); Text p}.id(c)
//     role=AXStaticText value=two aa and bb id=c kids=2
//       LinkElement role=AXLink label=aa id=https://x.org kids=0
//       LinkElement role=AXLink label=bb id=probe://b kids=0
//     role=AXStaticText value=p id=c kids=0
//   T3 exit=0
//   === T4 Text(links).label(L)
//     role=AXStaticText value=L kids=0
//   T4 exit=0
//   === T5 Text(links).value(V)
//     role=AXStaticText label=two aa and bb value=V kids=2
//   T5 exit=134
//   === T6 Text(links).hint(H)
//     role=AXStaticText value=two aa and bb help=H kids=2
//       LinkElement role=AXLink label=aa id=https://x.org kids=0
//       LinkElement role=AXLink label=bb id=probe://b kids=0
//   T6 exit=0
//   === T7 Text(links).isHeader
//     role=AXHeading label=two aa and bb kids=2
//       LinkElement role=AXLink id=https://x.org kids=0
//       LinkElement role=AXLink id=probe://b kids=0
//   T7 exit=0
//   === T8 Text(links).isHeader.id(t)
//     role=AXHeading label=two aa and bb id=t kids=2
//       LinkElement role=AXLink id=https://x.org kids=0
//       LinkElement role=AXLink id=probe://b kids=0
//   T8 exit=0
//   === T9 VStack{Text(links)}.label(L)
//     role=AXStaticText value=L kids=0
//   T9 exit=0
//   === T10 Text(links).isSelected
//     role=AXStaticText value=two aa and bb selected kids=2
//       LinkElement role=AXLink label=aa id=https://x.org kids=0
//       LinkElement role=AXLink label=bb id=probe://b kids=0
//   T10 exit=0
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
    // One arm per run: a crash in one (seen headlessly) leaves the others readable.
    guard CommandLine.arguments.count < 2 || name.hasPrefix(CommandLine.arguments[1] + " ") else { return }
    describe(host(name, v, size: size))
}
NSApplication.shared.setActivationPolicy(.accessory)
NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
let md = try! AttributedString(markdown: "two [aa](https://x.org) and [bb](probe://b)")
@MainActor func run() {
    show("T0 Text(links)", Text(md))
    show("T1 Text(links).id(t)", Text(md).accessibilityIdentifier("t"))
    show("T2 VStack{Text(links); Text p}.id(c)", VStack { Text(md); Text("p") }.accessibilityIdentifier("c"))
    show("T3 VStack{Text(links).id(t); Text p}.id(c)", VStack { Text(md).accessibilityIdentifier("t"); Text("p") }.accessibilityIdentifier("c"))
    show("T4 Text(links).label(L)", Text(md).accessibilityLabel("L"))
    show("T5 Text(links).value(V)", Text(md).accessibilityValue("V"))
    show("T6 Text(links).hint(H)", Text(md).accessibilityHint("H"))
    show("T7 Text(links).isHeader", Text(md).accessibilityAddTraits(.isHeader))
    show("T8 Text(links).isHeader.id(t)", Text(md).accessibilityAddTraits(.isHeader).accessibilityIdentifier("t"))
    show("T9 VStack{Text(links)}.label(L)", VStack { Text(md) }.accessibilityLabel("L"))
    show("T10 Text(links).isSelected", Text(md).accessibilityAddTraits(.isSelected))
    spin(0.2)
}
MainActor.assumeIsolated { run() }
