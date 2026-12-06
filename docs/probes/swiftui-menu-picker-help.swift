// SwiftUI probe: the title and tooltip of a menu Picker option written `Text("..").help("..").tag(..)`
// (Alloy request, 2026-12-05; record 474). Arms: T0 plain Text options; T1 `.help`; T2 `.foregroundStyle`;
// T3 `.font`; T4 `.accessibilityLabel`; T5 `.disabled`; T6 `.help` then `.disabled`; T7 a non-Text option
// (`Label`); T8 a `.help` on a Label option; I `.pickerStyle(.inline)`; R `.radioGroup`; M a plain `Menu`
// whose `Button`s carry `.help`. Each Picker/Menu is opened with `performClick` on its NSPopUpButton (where
// SwiftUI backs the control with one) and the NSMenu is read while tracking: every item's title, toolTip and
// enabled flag.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-menu-picker-help.swift -o /tmp/menu-picker-help-probe
//   /tmp/menu-picker-help-probe 2>&1 | grep -v 'Connection\]'
//
//
// FINDINGS (macOS 27.2, 2026-12-05, two identical runs):
//   A `.menu` Picker draws itself in SwiftUI: its hosting view holds only `KeyViewProxy` and `_FocusRingView`, no
//   NSPopUpButton, and no posted mouse, key or accessibility event opens it headlessly, so its NSMenu could not be read
//   directly. The options are read as the items of `Menu { Picker { ... } }` (arms `I`, `U`), the same option-to-item
//   resolution, through the Menu's NSPopUpButton. Not measured: the standalone `.menu` Picker's own pop-up (human check).
//   - TITLE: the item title is the option Text's string whatever wraps it: `.help` (T1), `.foregroundStyle` (T2),
//     `.font` (T3), `.accessibilityLabel` (T4: the title stays the Text, not the label), `.disabled` (T5, T6). A `Label`
//     option's title is its text (T7, T8). `.foregroundStyle` and `.font` also set an `attributedTitle` (styling
//     carried, not built here).
//   - HELP: `.help` on the option is the item's `toolTip` (T1, T6, T8, T9 whether written before or after `.tag`, I, U);
//     no help is nil. A plain `Menu`'s `Button.help` is the same (M).
//   - `.disabled(true)` on one option leaves the item enabled (T5, T6), as for a segmented option (record 469).
//   - The selected item is `state=1` (checked).
import SwiftUI
import AppKit

@MainActor func spin(_ t: Double) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
var windows: [NSWindow] = []
@MainActor func host<V: View>(_ name: String, _ v: V) -> NSHostingView<V> {
    let w = NSWindow(contentRect: NSRect(x: 300, y: 400, width: 320, height: 200), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    w.contentView = h
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin(0.3)
    print("=== \(name)"); windows.append(w)
    return h
}
@MainActor func controls(_ v: NSView, _ out: inout [NSView]) {
    if v is NSControl { out.append(v) }
    for s in v.subviews { controls(s, &out) }
}
@MainActor func dump(_ m: NSMenu?, _ d: Int = 1) {
    guard let m else { print("  menu: nil"); return }
    for item in m.items {
        let pad = String(repeating: "  ", count: d)
        if item.isSeparatorItem { print(pad + "----"); continue }
        print(pad + "title=\"\(item.title)\" toolTip=\(item.toolTip.map { "\"\($0)\"" } ?? "nil") enabled=\(item.isEnabled) state=\(item.state.rawValue) attributed=\(item.attributedTitle != nil)")
        if let sub = item.submenu { dump(sub, d + 1) }
    }
}
@MainActor func arm<V: View>(_ name: String, @ViewBuilder _ v: () -> V) {
    let h = host(name, v().padding(0))
    var cs: [NSView] = []; controls(h, &cs)
    print("  controls: \(cs.map { String(describing: type(of: $0)) })")
    if let p = cs.compactMap({ $0 as? NSPopUpButton }).first {
        nonisolated(unsafe) var done = false
        let t = Timer(timeInterval: 0.6, repeats: false) { _ in
            MainActor.assumeIsolated { guard !done else { return }; done = true; dump(p.menu); p.menu?.cancelTracking() } }
        RunLoop.current.add(t, forMode: .common)
        p.performClick(nil)
        while !done { spin(0.1) }
        spin(0.4)
    } else {
        for b in cs.compactMap({ $0 as? NSButton }) { print("  NSButton title=\"\(b.title)\" toolTip=\(b.toolTip.map { "\"\($0)\"" } ?? "nil")") }
    }
}
/// A `.menu` Picker draws itself in SwiftUI (no NSPopUpButton, no NSMenu reachable headlessly: the
/// hosting view holds only `KeyViewProxy` and `_FocusRingView`, a posted mouse or key event opens nothing,
/// and a HID click is not delivered), so the options are read as the items of a `Menu { Picker { ... } }`,
/// the same option-to-NSMenuItem resolution, opened through its NSPopUpButton.
@MainActor func pick<C: View>(_ name: String, _ style: any PickerStyle = .inline, @ViewBuilder _ c: () -> C) {
    arm(name) { Menu("Actions") { AnyView(Picker("P", selection: .constant(1)) { c() }.pickerStyle(style)) }.menuStyle(.borderlessButton) }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
MainActor.assumeIsolated {
    pick("T0 plain Text") { Text("Side by side").tag(1); Text("Stacked").tag(2) }
    pick("T1 .help") { Text("Side by side").help("Widen the pane").tag(1); Text("Stacked").tag(2) }
    pick("T2 .foregroundStyle") { Text("Side by side").foregroundStyle(.red).tag(1); Text("Stacked").tag(2) }
    pick("T3 .font") { Text("Side by side").font(.title).tag(1); Text("Stacked").tag(2) }
    pick("T4 .accessibilityLabel") { Text("Side by side").accessibilityLabel("Split").tag(1); Text("Stacked").tag(2) }
    pick("T5 .disabled") { Text("Side by side").disabled(true).tag(1); Text("Stacked").tag(2) }
    pick("T6 .help then .disabled") { Text("Side by side").help("Widen the pane").disabled(true).tag(1); Text("Stacked").tag(2) }
    pick("T7 Label option") { Label("Side by side", systemImage: "rectangle.split.2x1").tag(1); Text("Stacked").tag(2) }
    pick("T8 Label option with .help") { Label("Side by side", systemImage: "rectangle.split.2x1").help("Widen the pane").tag(1); Text("Stacked").tag(2) }
    pick("T9 help on the tagged result") { Text("Side by side").tag(1).help("Widen the pane"); Text("Stacked").tag(2) }
    pick("I inline .help", .inline) { Text("Side by side").help("Widen the pane").tag(1); Text("Stacked").tag(2) }
    pick("U .menu in a Menu, .help", .menu) { Text("Side by side").help("Widen the pane").tag(1); Text("Stacked").tag(2) }
    arm("M plain Menu with Button.help") {
        Menu("Actions") { Button("Fork") {}.help("Fork this branch"); Button("Plain") {} }.menuStyle(.borderlessButton) }
    print("--- end")
    exit(0)
}

/* RAW OUTPUT:
=== T0 plain Text
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip=nil enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T1 .help
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip="Widen the pane" enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T2 .foregroundStyle
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip=nil enabled=true state=1 attributed=true
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T3 .font
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip=nil enabled=true state=1 attributed=true
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T4 .accessibilityLabel
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip=nil enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T5 .disabled
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip=nil enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T6 .help then .disabled
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip="Widen the pane" enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T7 Label option
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip=nil enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T8 Label option with .help
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip="Widen the pane" enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== T9 help on the tagged result
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip="Widen the pane" enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== I inline .help
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
  title="Side by side" toolTip="Widen the pane" enabled=true state=1 attributed=false
  title="Stacked" toolTip=nil enabled=true state=0 attributed=false
  ----
=== U .menu in a Menu, .help
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  title="P" toolTip=nil enabled=true state=0 attributed=false
    title="Side by side" toolTip="Widen the pane" enabled=true state=1 attributed=false
    title="Stacked" toolTip=nil enabled=true state=0 attributed=false
=== M plain Menu with Button.help
  controls: ["SwiftUIPopupButton", "NSButtonTextField"]
  ----
  title="Fork" toolTip="Fork this branch" enabled=true state=0 attributed=false
  title="Plain" toolTip=nil enabled=true state=0 attributed=false
--- end
*/
