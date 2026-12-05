// SwiftUI probe: `menuIndicator(_:)` and a destructive item in a menu (Alloy request,
// 2026-12-05). Evidence for rulings MN-AV and MN-AW in
// docs/superpowers/2026-10-02-menus-popovers-decisions.md; record 465.
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-menu-indicator.swift -o /tmp/menu-indicator-probe
//   /tmp/menu-indicator-probe
//
// Headless and self-exiting (the destructive Menu arms open the pop-up for 0.6 s and cancel it).
// The indicator arms read the hosting view's `fittingSize` (the control's natural size, so an
// indicator is extra width) and, where SwiftUI backs the control with AppKit
// (`.menuStyle(.borderlessButton)`, `.buttonStyle(.borderless)`), the `NSPopUpButton`'s frame.
// The destructive arms read the `NSMenu` of a `contextMenu` (as swiftui-menu-label-items.swift)
// and of a `Menu`'s pop-up while it tracks: title, image, `attributedTitle`, the item class and its
// `isDestructive`. `MENU_SHOT=<dir>` also saves screenshots (not part of the recorded output).
//
// FINDINGS (read before resting a ruling on them):
// - Gap 1. The default style draws an indicator for a text label (I0: 94 wide, hidden I1: 70), a
//   `Label` (I6 95, I7 71), `Menu(_:systemImage:)` (I9) and an image-only label (I3: 62, hidden I4:
//   38). `.automatic` equals `.visible` in every arm (I0/I2, I3/I5, I6/I8; S0/S16). The indicator
//   is 24 pt wide in the default style, 13 pt in `.borderlessButton`/`.buttonStyle(.borderless)`
//   (S0 65, S1 52; S14/S15), and `.button`/`.bordered` match the default (S4/S5, S7/S8). Image-only
//   with the indicator hidden is 38 x 13, against 62 x 24 shown (I3/I4, S17: the pill's height goes
//   with it). `.buttonStyle(.plain)` draws no indicator and `.visible` does not add one (S10, S11).
// - The value is an environment value: on a `VStack` it reaches a `Menu` and a `.menu` Picker (P0
//   70 against 94 for the menu, the whole stack 56 high either way; P1), and a Picker alone is 66
//   hidden, 90 shown (P2, P3). A submenu row's arrow is the menu's own and `menuIndicator` does
//   not touch it (P4 measures the outer button only).
// - Gap 2. `Button(role: .destructive)` is not styled on macOS, in a `contextMenu` or in a
//   `Menu`'s pop-up: the item has no `attributedTitle`, its image (from `systemImage:` or a
//   `Label`) is a black template exactly as a plain item's, the item is a `SwiftUIMenuItem` with
//   no custom view and `isDestructive` is 0 (D0..D6, D3 `.cancel` the same). `.foregroundStyle(.red)`
//   on the button changes nothing either (D7), and `.tint(.red)` is the only tint that reaches
//   an item (D8 shows the item unchanged here; swiftui-menu-label-items.swift L4 shows it baking
//   an image's colour). A screenshot of the open pop-up (D4) shows "Delete" in the same white
//   as "Keep". So a destructive item draws like any other and there is nothing to match.
//
// RECORDED 2026-12-05, macOS 27.2, Apple Swift 6.4; compiled form, run twice, stdout
// byte-identical, exit 0.
//
// OUTPUT, verbatim:
//
//   === I0 Menu(Actions) text, automatic
//     fitting=94x24
//   === I1 text, .menuIndicator(.hidden)
//     fitting=70x24
//   === I2 text, .menuIndicator(.visible)
//     fitting=94x24
//   === I3 image only, automatic
//     fitting=62x24
//   === I4 image only, .hidden
//     fitting=38x13
//   === I5 image only, .visible
//     fitting=62x24
//   === I6 Label, automatic
//     fitting=95x24
//   === I7 Label, .hidden
//     fitting=71x24
//   === I8 Label, .visible
//     fitting=95x24
//   === I9 Menu(Actions, systemImage:), automatic
//     fitting=110x24
//   === S0 .menuStyle(.borderlessButton) text, automatic
//     SwiftUIPopupButton frame=70x16 bezel=1 imagePos=0 title="Actions" pullsDown=true items=0
//     NSButtonTextField frame=50x16
//     fitting=65x16
//   === S1 .borderlessButton text, .hidden
//     SwiftUIPopupButton frame=57x16 bezel=1 imagePos=0 title="Actions" pullsDown=true items=0
//     NSButtonTextField frame=50x16
//     fitting=52x16
//   === S2 .borderlessButton image only, automatic
//     SwiftUIPopupButton frame=38x14 bezel=1 imagePos=0 title="" pullsDown=true items=0
//     fitting=33x14
//   === S3 .borderlessButton image only, .visible
//     SwiftUIPopupButton frame=38x14 bezel=1 imagePos=0 title="" pullsDown=true items=0
//     fitting=33x14
//   === S4 .menuStyle(.button) text, automatic
//     fitting=94x24
//   === S5 .button text, .hidden
//     fitting=70x24
//   === S6 .button image only, automatic
//     fitting=62x24
//   === S7 .buttonStyle(.bordered) text, automatic
//     fitting=94x24
//   === S8 .buttonStyle(.bordered) text, .hidden
//     fitting=70x24
//   === S9 .buttonStyle(.borderless) image only, automatic
//     SwiftUIPopupButton frame=38x14 bezel=1 imagePos=0 title="" pullsDown=true items=0
//     fitting=33x14
//   === S10 .buttonStyle(.plain) text, automatic
//     fitting=46x16
//   === S11 .plain text, .visible
//     fitting=46x16
//   === S12 .plain image only, automatic
//     fitting=14x5
//   === S13 .borderless image only, .hidden
//     SwiftUIPopupButton frame=25x14 bezel=1 imagePos=0 title="" pullsDown=true items=0
//     fitting=20x14
//   === S14 .borderless text, .hidden
//     SwiftUIPopupButton frame=57x16 bezel=1 imagePos=0 title="Actions" pullsDown=true items=0
//     NSButtonTextField frame=50x16
//     fitting=52x16
//   === S15 .borderless text, automatic
//     SwiftUIPopupButton frame=70x16 bezel=1 imagePos=0 title="Actions" pullsDown=true items=0
//     NSButtonTextField frame=50x16
//     fitting=65x16
//   === S16 .menuStyle(.borderlessButton) text, .visible
//     SwiftUIPopupButton frame=70x16 bezel=1 imagePos=0 title="Actions" pullsDown=true items=0
//     NSButtonTextField frame=50x16
//     fitting=65x16
//   === S17 .menuStyle(.button) image only, .hidden
//     fitting=38x13
//   === P0 VStack{ Menu; Picker(.menu) }.menuIndicator(.hidden)
//     fitting=70x56
//   === P1 same, automatic
//     fitting=94x56
//   === P2 Picker(.menu) alone .menuIndicator(.hidden)
//     fitting=66x24
//   === P3 Picker(.menu) alone, automatic
//     fitting=90x24
//   === P4 Menu{ Menu(Sub) } .hidden (submenu row)
//     fitting=70x24
//   === D0 contextMenu Button(Delete, role: .destructive)
//     "Delete" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//     "Keep" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D1 contextMenu Button(Delete, systemImage: trash, role: .destructive)
//     "Delete" image(template=true rgba=(0.00,0.00,0.00,1.00)) class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D2 contextMenu Button(role: .destructive) { Label }
//     "Delete" image(template=true rgba=(0.00,0.00,0.00,1.00)) class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D3 contextMenu Button(Delete, role: .cancel)
//     "Cancel" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D4 Menu{ Button(Delete, role: .destructive); Button(Keep) } items
//     ----
//     "Delete" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//     "Keep" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D5 Menu{ Button(Delete, systemImage: trash, role: .destructive) } items
//     ----
//     "Delete" image(template=true rgba=(0.00,0.00,0.00,1.00)) class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D6 Menu{ Button(role: .destructive) { Label } } items
//     ----
//     "Delete" image(template=true rgba=(0.00,0.00,0.00,1.00)) class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D7 Menu{ Button(Delete, role: .destructive).foregroundStyle(.red) } items
//     ----
//     "Delete" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   === D8 Menu{ Button(Delete).tint(.red) } items
//     ----
//     "Delete" image=nil class=SwiftUIMenuItem view=nil isDestructive=0 isNSMenuItemMember=true
//   --- end
//
import SwiftUI
import AppKit
import ObjectiveC

@MainActor func spin(_ t: Double) { RunLoop.current.run(until: Date().addingTimeInterval(t)) }
var windows: [NSWindow] = []
@MainActor func host<V: View>(_ name: String, _ v: V) -> NSHostingView<V> {
    let w = NSWindow(contentRect: NSRect(x: 300, y: 400, width: 300, height: 200), styleMask: [.titled],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v)
    w.contentView = h
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin(0.3)
    print("=== \(name)"); windows.append(w)
    return h
}
@MainActor func controls(_ v: NSView, _ d: Int = 0, _ out: inout [NSView]) {
    if v is NSControl { out.append(v) }
    for s in v.subviews { controls(s, d + 1, &out) }
}
/// The hosting view's fitting width: the control's natural size, so an indicator shows as extra width.
@MainActor func ink(_ h: NSView) -> String {
    let f = h.fittingSize
    return "fitting=\(Int(f.width))x\(Int(f.height))"
}
@MainActor func describe(_ h: NSView) {
    var cs: [NSView] = []; controls(h, 0, &cs)
    for c in cs {
        var s = "  \(type(of: c)) frame=\(Int(c.frame.width))x\(Int(c.frame.height))"
        if let b = c as? NSButton { s += " bezel=\(b.bezelStyle.rawValue) imagePos=\(b.imagePosition.rawValue) title=\"\(b.title)\"" }
        if let p = c as? NSPopUpButton { s += " pullsDown=\(p.pullsDown) items=\(p.numberOfItems)" }
        print(s)
    }
    print("  \(ink(h))")
}
@MainActor func pixel(_ image: NSImage) -> String {
    let s = 64
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return "?" }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: s, height: s))
    NSGraphicsContext.restoreGraphicsState()
    var best: NSColor?
    for y in 0..<s { for x in 0..<s {
        if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > (best?.alphaComponent ?? 0.5) { best = c }
    } }
    guard let c = best else { return "transparent" }
    return String(format: "rgba=(%.2f,%.2f,%.2f,%.2f)", c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
}
@MainActor func dump(_ m: NSMenu?, _ d: Int = 1) {
    guard let m else { print("  menu: nil"); return }
    for item in m.items {
        let pad = String(repeating: "  ", count: d)
        if item.isSeparatorItem { print(pad + "----"); continue }
        var s = pad + "\"\(item.title)\""
        if let i = item.image { s += " image(template=\(i.isTemplate) \(pixel(i)))" } else { s += " image=nil" }
        if let a = item.attributedTitle {
            var attrs: [String] = []
            a.enumerateAttributes(in: NSRange(location: 0, length: a.length)) { at, _, _ in attrs.append("\(at)") }
            s += " attributedTitle=\(attrs)"
        }
        s += " class=\(type(of: item)) view=\(item.view.map { String(describing: type(of: $0)) } ?? "nil")"
        var n: UInt32 = 0
        var cls: AnyClass? = type(of: item)
        var sel: [String] = []
        while let c = cls, c != NSObject.self {
            if let ms = class_copyMethodList(c, &n) {
                for i in 0..<Int(n) { let nm = NSStringFromSelector(method_getName(ms[i]))
                    if nm.lowercased().contains("destruct") { sel.append(nm) } }
                free(ms) }
            cls = class_getSuperclass(c)
        }
        if sel.contains("isDestructive") { s += " isDestructive=\(item.value(forKey: "destructive") ?? "?")" }
        s += " isNSMenuItemMember=\(NSMenuItem.instancesRespond(to: NSSelectorFromString("isDestructive")))"
        if item.submenu != nil { s += " submenu:" }
        print(s)
        if let sub = item.submenu { dump(sub, d + 1) }
    }
}
@MainActor func menuOf<V: View>(_ h: NSHostingView<V>) -> NSMenu? {
    let w = h.window!
    let pt = CGPoint(x: h.bounds.midX, y: h.bounds.midY)
    let e = NSEvent.mouseEvent(with: .rightMouseDown, location: pt, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    return (h.hitTest(h.convert(pt, from: nil)) ?? h).menu(for: e)
}
struct Target<C: View>: View {
    let c: C
    var body: some View { Text("Target").frame(width: 200, height: 100).contextMenu { c } }
}
@MainActor func menuArm<V: View>(_ name: String, _ v: V) {
    let h = host(name, v); describe(h)
    if let dir = ProcessInfo.processInfo.environment["MENU_SHOT"], let w = h.window {
        // The window's top-left 300 x 70 region, for an eyeball check of the chrome (not part of the recorded output).
        let screenH = NSScreen.main?.frame.height ?? 1080
        let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-R\(Int(w.frame.minX)),\(Int(screenH - w.frame.maxY)),300,70", dir + "/" + String(name.prefix(2)) + ".png"]
        try? task.run(); task.waitUntilExit()
    }
}
@MainActor func menuItemsOf<V: View>(_ name: String, _ v: V) {
    let h = host(name, v)
    var cs: [NSView] = []; controls(h, 0, &cs)
    guard let p = cs.compactMap({ $0 as? NSPopUpButton }).first else {
        print("  no NSPopUpButton; controls: \(cs.map { String(describing: type(of: $0)) })"); return }
    // The menu is built when it opens: read it while tracking, then cancel.
    nonisolated(unsafe) var done = false
    let t = Timer(timeInterval: 0.6, repeats: false) { _ in
        MainActor.assumeIsolated {
            guard !done else { return }
            done = true
            if let shot = ProcessInfo.processInfo.environment["MENU_SHOT"] {
                let task = Process(); task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                task.arguments = ["-x", shot + "/" + String(name.prefix(2)) + ".png"]; try? task.run(); task.waitUntilExit() }
            dump(p.menu); p.menu?.cancelTracking() } }
    RunLoop.current.add(t, forMode: .common)
    p.performClick(nil)
    while !done { spin(0.1) }
    spin(0.4)
}
@MainActor func arm<V: View>(_ name: String, @ViewBuilder _ v: () -> V) { menuArm(name, v().padding(0)) }
@MainActor func items<V: View>(_ name: String, @ViewBuilder _ v: () -> V) { menuItemsOf(name, v()) }
@MainActor func ctx<C: View>(_ name: String, @ViewBuilder _ c: () -> C) {
    let h = host(name, Target(c: c())); dump(menuOf(h))
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
MainActor.assumeIsolated {
    let items1: () -> AnyView = { AnyView(Button("A") {}) }
    _ = items1
    arm("I0 Menu(Actions) text, automatic") { Menu("Actions") { Button("A") {} } }
    arm("I1 text, .menuIndicator(.hidden)") { Menu("Actions") { Button("A") {} }.menuIndicator(.hidden) }
    arm("I2 text, .menuIndicator(.visible)") { Menu("Actions") { Button("A") {} }.menuIndicator(.visible) }
    arm("I3 image only, automatic") { Menu { Button("A") {} } label: { Image(systemName: "ellipsis") } }
    arm("I4 image only, .hidden") { Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden) }
    arm("I5 image only, .visible") { Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.menuIndicator(.visible) }
    arm("I6 Label, automatic") { Menu { Button("A") {} } label: { Label("More", systemImage: "ellipsis") } }
    arm("I7 Label, .hidden") { Menu { Button("A") {} } label: { Label("More", systemImage: "ellipsis") }.menuIndicator(.hidden) }
    arm("I8 Label, .visible") { Menu { Button("A") {} } label: { Label("More", systemImage: "ellipsis") }.menuIndicator(.visible) }
    arm("I9 Menu(Actions, systemImage:), automatic") { Menu("Actions", systemImage: "ellipsis") { Button("A") {} } }
    arm("S0 .menuStyle(.borderlessButton) text, automatic") {
        Menu("Actions") { Button("A") {} }.menuStyle(.borderlessButton) }
    arm("S1 .borderlessButton text, .hidden") {
        Menu("Actions") { Button("A") {} }.menuStyle(.borderlessButton).menuIndicator(.hidden) }
    arm("S2 .borderlessButton image only, automatic") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton) }
    arm("S3 .borderlessButton image only, .visible") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.visible) }
    arm("S4 .menuStyle(.button) text, automatic") { Menu("Actions") { Button("A") {} }.menuStyle(.button) }
    arm("S5 .button text, .hidden") { Menu("Actions") { Button("A") {} }.menuStyle(.button).menuIndicator(.hidden) }
    arm("S6 .button image only, automatic") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.menuStyle(.button) }
    arm("S7 .buttonStyle(.bordered) text, automatic") { Menu("Actions") { Button("A") {} }.buttonStyle(.bordered) }
    arm("S8 .buttonStyle(.bordered) text, .hidden") {
        Menu("Actions") { Button("A") {} }.buttonStyle(.bordered).menuIndicator(.hidden) }
    arm("S9 .buttonStyle(.borderless) image only, automatic") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.buttonStyle(.borderless) }
    arm("S10 .buttonStyle(.plain) text, automatic") { Menu("Actions") { Button("A") {} }.buttonStyle(.plain) }
    arm("S11 .plain text, .visible") { Menu("Actions") { Button("A") {} }.buttonStyle(.plain).menuIndicator(.visible) }
    arm("S12 .plain image only, automatic") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.buttonStyle(.plain) }
    arm("S13 .borderless image only, .hidden") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.buttonStyle(.borderless).menuIndicator(.hidden) }
    arm("S14 .borderless text, .hidden") {
        Menu("Actions") { Button("A") {} }.buttonStyle(.borderless).menuIndicator(.hidden) }
    arm("S15 .borderless text, automatic") { Menu("Actions") { Button("A") {} }.buttonStyle(.borderless) }
    arm("S16 .menuStyle(.borderlessButton) text, .visible") {
        Menu("Actions") { Button("A") {} }.menuStyle(.borderlessButton).menuIndicator(.visible) }
    arm("S17 .menuStyle(.button) image only, .hidden") {
        Menu { Button("A") {} } label: { Image(systemName: "ellipsis") }.menuStyle(.button).menuIndicator(.hidden) }
    // Propagation: the environment value through a container, to a nested Menu and a menu Picker.
    arm("P0 VStack{ Menu; Picker(.menu) }.menuIndicator(.hidden)") {
        VStack { Menu("Actions") { Button("A") {} }
                 Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
        }.menuIndicator(.hidden) }
    arm("P1 same, automatic") {
        VStack { Menu("Actions") { Button("A") {} }
                 Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu)
        } }
    arm("P2 Picker(.menu) alone .menuIndicator(.hidden)") {
        Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu).menuIndicator(.hidden) }
    arm("P3 Picker(.menu) alone, automatic") {
        Picker("P", selection: .constant(1)) { Text("One").tag(1); Text("Two").tag(2) }.pickerStyle(.menu) }
    arm("P4 Menu{ Menu(Sub) } .hidden (submenu row)") {
        Menu("Actions") { Menu("Sub") { Button("A") {} } }.menuIndicator(.hidden) }
    // Gap 2: destructive.
    ctx("D0 contextMenu Button(Delete, role: .destructive)") { Button("Delete", role: .destructive) {}; Button("Keep") {} }
    ctx("D1 contextMenu Button(Delete, systemImage: trash, role: .destructive)") {
        Button("Delete", systemImage: "trash", role: .destructive) {} }
    ctx("D2 contextMenu Button(role: .destructive) { Label }") {
        Button(role: .destructive) {} label: { Label("Delete", systemImage: "trash") } }
    ctx("D3 contextMenu Button(Delete, role: .cancel)") { Button("Cancel", role: .cancel) {} }
    items("D4 Menu{ Button(Delete, role: .destructive); Button(Keep) } items") {
        Menu("Actions") { Button("Delete", role: .destructive) {}; Button("Keep") {} }.menuStyle(.borderlessButton) }
    items("D5 Menu{ Button(Delete, systemImage: trash, role: .destructive) } items") {
        Menu("Actions") { Button("Delete", systemImage: "trash", role: .destructive) {} }.menuStyle(.borderlessButton) }
    items("D6 Menu{ Button(role: .destructive) { Label } } items") {
        Menu("Actions") { Button(role: .destructive) {} label: { Label("Delete", systemImage: "trash") } }.menuStyle(.borderlessButton) }
    items("D7 Menu{ Button(Delete, role: .destructive).foregroundStyle(.red) } items") {
        Menu("Actions") { Button("Delete", role: .destructive) {}.foregroundStyle(.red) }.menuStyle(.borderlessButton) }
    items("D8 Menu{ Button(Delete).tint(.red) } items") {
        Menu("Actions") { Button("Delete") {}.tint(.red) }.menuStyle(.borderlessButton) }
    print("--- end")
    exit(0)
}
