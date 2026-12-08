// SwiftUI probe: what an `NSHostingView` exposes through NSAccessibility for an `NSViewRepresentable`, read in-process with no
// Accessibility permission. Native view hosting stage 5, ruling `NV-I` (design:
// docs/superpowers/specs/2026-12-07-native-view-hosting-design.md sections 4.7 and 7, arm R10; record 494).
//
// Arms: the AX path from the window to the `NSView` (roles, subroles, any wrapper group between), `AXParent` of the `NSView`,
// whether `.accessibilityLabel` and `.accessibilityHidden` on the representable apply, the order of the `NSView` among SwiftUI
// siblings, and the hit test and the first responder's unignored ancestor.
//
// HOW TO RUN (Apple's toolchain; swiftly's swift.org JIT cannot load SwiftUI):
//
//   /usr/bin/swift docs/probes/swiftui-nsviewrepresentable-ax.swift 2>&1 \
//     | grep -v 'Connection\]\|ntents\|warning:\|deprecated\|^ *[0-9]* |\|^ *|\|note:'
//
// HOW IT READS. As `swiftui-accessibility-bridge.swift`: SwiftUI's `AccessibilityNode` objects answer the modern selectors
// through KVC, and the process sets `AXEnhancedUserInterface` on `NSApp` first (without it a hosting view lists no children).
// Frames are not printed (they depend on where the window opened); the tree shape is.
//
// RECORDED OUTPUT (macOS 27.2, arm64; two runs, diff empty):
// === R10.1 VStack { Text Before; NSButton Native; Text After }
// NSHostingView role=AXGroup sub=AXHostingView label=nil kids=3 parent=NSWindow
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=Before kids=0 parent=NSHostingView
//   NSButtonCell role=AXButton sub=nil label=Native kids=0 parent=NSHostingView
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=After kids=0 parent=NSHostingView
// === R10.2 a plain NSView (not an accessibility element) between two Texts
// NSHostingView role=AXGroup sub=AXHostingView label=nil kids=2 parent=NSWindow
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=Before kids=0 parent=NSHostingView
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=After kids=0 parent=NSHostingView
// === R10.3 an NSView that is an element: role group, label "inner", with a labelled child button
// NSHostingView role=AXGroup sub=AXHostingView label=nil kids=1 parent=NSWindow
//   AXLogView role=AXGroup sub=nil label=inner kids=1 parent=NSHostingView
//     NSButton role=AXUnknown sub=nil label=Inner kids=1 parent=AXLogView
//       NSButtonCell role=AXButton sub=nil label=Inner kids=0 parent=AXLogView
// === R10.4 .accessibilityLabel("outer") on the NSButton representable
// NSHostingView role=AXGroup sub=AXHostingView label=nil kids=1 parent=NSWindow
//   NSButtonCell role=AXButton sub=nil label=outer kids=0 parent=NSHostingView
// === R10.5 .accessibilityHidden(true) on the NSButton representable
// NSHostingView role=AXGroup sub=AXHostingView label=nil kids=1 parent=NSWindow
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=Other kids=0 parent=NSHostingView
// === R10.6 ZStack { Text Under; NSButton; Text Over }
// NSHostingView role=AXGroup sub=AXHostingView label=nil kids=3 parent=NSWindow
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=Over kids=0 parent=NSHostingView
//   NSButtonCell role=AXButton sub=nil label=Native kids=0 parent=NSHostingView
//   AccessibilityNode role=AXStaticText sub=nil label=nil value=Under kids=0 parent=NSHostingView
// === R10.7 parent chain, hit test and focus (VStack { Text Before; NSButton Native; Text After })
// chain from the button: NSButton -> NSHostingView -> NSWindow -> NSApplication
// the button's superview chain: NSButton -> AppKitPlatformViewHost -> NSHostingView
// hosting view hit test at the button's centre: NSButtonCell
// hosting view hit test at the first Text's centre: AccessibilityNode
//
// READING IT.
//  The `NSView` is **the node**, with no group between the hosting view and it: SwiftUI wraps the view in an
//  `AppKitPlatformViewHost` (R10.7, the superview chain), which is accessibility-ignored, and the view's `AXParent` is the
//  hosting view itself (R10.1, R10.7). A control reports through its cell (`NSButtonCell`, AXButton, label `Native`). A view
//  that is not an accessibility element has no node at all (R10.2); one that is keeps its own role, label and children
//  (R10.3). `.accessibilityLabel` on the representable **applies** to the view's element (label `outer`, R10.4);
//  `.accessibilityHidden(true)` **removes** it (R10.5). The view sits among its SwiftUI siblings **in declaration order**
//  (R10.1) and, in a ZStack, in the order any node takes: the last declared first (R10.6). The hosting view's accessibility hit
//  test reaches the view's own element (R10.7). The parent chain climbs button, hosting view, window, application.
//
// MetalUI: the hosted element records a group node in its own tree (a leaf with the modifiers' label) and the AppKit bridge
// vends the `NSView` in its place; see `NV-I`.
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)

@MainActor func spin(_ s: Double = 0.3) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
func str(_ v: Any?) -> String { v.map { "\($0)" } ?? "nil" }

func kv(_ o: NSObject, _ key: String) -> Any? {
    guard o.responds(to: Selector(key)) else { return "<n/a>" }
    return o.value(forKey: key)
}

func typeName(_ o: Any) -> String { "\(type(of: o))".components(separatedBy: "<").first! }

@MainActor func line(_ o: NSObject) -> String {
    let kids = (kv(o, "accessibilityChildren") as? [Any]) ?? []
    let parent = kv(o, "accessibilityParent").map { typeName($0) } ?? "nil"
    let value = kv(o, "accessibilityValue").flatMap { $0 as? String }.map { " value=\($0)" } ?? ""
    return "\(typeName(o)) role=\(str(kv(o, "accessibilityRole"))) sub=\(str(kv(o, "accessibilitySubrole"))) label=\(str(kv(o, "accessibilityLabel")))\(value) kids=\(kids.count) parent=\(parent)"
}

@MainActor func describe(_ o: Any, depth: Int = 0, maxDepth: Int = 3) {
    guard let obj = o as? NSObject else { return }
    print(String(repeating: "  ", count: depth) + line(obj))
    guard depth < maxDepth else { return }
    for k in (kv(obj, "accessibilityChildren") as? [Any]) ?? [] { describe(k, depth: depth + 1, maxDepth: maxDepth) }
}

/// An `NSView` that is an accessibility element: role group, label "inner", one child button.
final class AXLogView: NSView {
    let button = NSButton(title: "Inner", target: nil, action: nil)
    override init(frame: NSRect) { super.init(frame: frame); addSubview(button) }
    required init?(coder: NSCoder) { fatalError() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { "inner" }
    override func accessibilityChildren() -> [Any]? { [button] }
}

struct ButtonRep: NSViewRepresentable {
    func makeNSView(context: Context) -> NSButton { NSButton(title: "Native", target: nil, action: nil) }
    func updateNSView(_ v: NSButton, context: Context) {}
}
struct PlainRep: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) {}
}
struct ElementRep: NSViewRepresentable {
    func makeNSView(context: Context) -> AXLogView { AXLogView(frame: NSRect(x: 0, y: 0, width: 100, height: 40)) }
    func updateNSView(_ v: AXLogView, context: Context) {}
}

var windows: [NSWindow] = []
@MainActor func host<V: View>(_ name: String, _ v: V) -> NSHostingView<V> {
    let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    w.contentView = h
    w.orderFrontRegardless()
    h.layoutSubtreeIfNeeded()
    spin(0.5)
    print("=== \(name)")
    windows.append(w)
    return h
}

@MainActor func find<T: NSView>(_ root: NSView, _ type: T.Type) -> T? {
    if let v = root as? T { return v }
    for s in root.subviews { if let f = find(s, type) { return f } }
    return nil
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

MainActor.assumeIsolated {
    NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    spin(0.3)

    describe(host("R10.1 VStack { Text Before; NSButton Native; Text After }",
                  VStack { Text("Before"); ButtonRep().frame(width: 100, height: 24); Text("After") }))

    describe(host("R10.2 a plain NSView (not an accessibility element) between two Texts",
                  VStack { Text("Before"); PlainRep().frame(width: 100, height: 24); Text("After") }))

    describe(host("R10.3 an NSView that is an element: role group, label \"inner\", with a labelled child button",
                  ElementRep().frame(width: 100, height: 40)), maxDepth: 3)

    describe(host("R10.4 .accessibilityLabel(\"outer\") on the NSButton representable",
                  ButtonRep().frame(width: 100, height: 24).accessibilityLabel("outer")))

    describe(host("R10.5 .accessibilityHidden(true) on the NSButton representable",
                  VStack { ButtonRep().frame(width: 100, height: 24).accessibilityHidden(true); Text("Other") }))

    describe(host("R10.6 ZStack { Text Under; NSButton; Text Over }",
                  ZStack { Text("Under"); ButtonRep().frame(width: 100, height: 24); Text("Over") }))

    let h7 = host("R10.7 parent chain, hit test and focus (VStack { Text Before; NSButton Native; Text After })",
                  VStack { Text("Before"); ButtonRep().frame(width: 100, height: 24); Text("After") })
    if let button = find(h7, NSButton.self) {
        var chain = ["NSButton"]
        var node: Any? = (button as NSObject).value(forKey: "accessibilityParent")
        while let n = node as? NSObject, chain.count < 6 {
            chain.append(typeName(n))
            node = n.value(forKey: "accessibilityParent")
        }
        print("chain from the button: \(chain.joined(separator: " -> "))")
        var supers = ["NSButton"]
        var v: NSView? = button.superview
        while let s = v, !typeName(s).hasPrefix("NSHostingView") {
            supers.append(typeName(s)); v = s.superview
        }
        if let s = v { supers.append(typeName(s)) }
        print("the button's superview chain: \(supers.joined(separator: " -> "))")
        func screenPoint(_ view: NSView) -> NSPoint {
            let p = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            return view.window!.convertPoint(toScreen: p)
        }
        let hit = h7.accessibilityHitTest(screenPoint(button)).map { typeName($0) } ?? "nil"
        print("hosting view hit test at the button's centre: \(hit)")
        let texts = ((h7 as NSObject).value(forKey: "accessibilityChildren") as? [NSObject]) ?? []
        if let first = texts.first, let frame = (first.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue {
            let hit2 = h7.accessibilityHitTest(NSPoint(x: frame.midX, y: frame.midY)).map { typeName($0) } ?? "nil"
            print("hosting view hit test at the first Text's centre: \(hit2)")
        }
    }
}
