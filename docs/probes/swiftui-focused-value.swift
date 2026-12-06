// SwiftUI probe: focused values — `FocusedValueKey`, `FocusedValues`,
// `.focusedValue(_:_:)`, `.focusedSceneValue(_:_:)` and `@FocusedValue` read
// inside a `Commands` body (Foil phase 2 plan task 7, 2026-12-05; rulings FCV-…
// in docs/superpowers/2026-12-05-focused-values-decisions.md).
//
// HOW TO RUN (compiled form, SA-O; an `App` needs -parse-as-library):
//
//   xcrun swiftc -parse-as-library docs/probes/swiftui-focused-value.swift -o /tmp/focused-value-probe
//   /tmp/focused-value-probe
//
// Needs a window server and an unlocked screen (the app must become active so
// a window can be key). Self-exiting. Three `Window` scenes: A and B each
// carry `.focusedSceneValue(\.scene, "A"/"B")` on their root and, inside it,
// two text fields carrying `.focusedValue(\.field, "A1"/"A2"/"B1"/"B2")`;
// a stack in each window carries `.focusedValue(\.region, "A-region")` on a
// non-focusable `VStack` around the fields (an ANCESTOR of the focused view
// in A, a SIBLING in B: B's region sits on a `VStack` holding only a label).
// Window C has no value at all. A `CommandMenu("Probe")` holds one item whose
// title prints `@FocusedValue` of `scene`, `field` and `region` as the
// `Commands` body reads them, `.disabled(scene == nil)`, and whose action
// records the values it saw. After each step the probe waits 0.5 s, runs
// `menu.update()`, prints the item's title, enabled state and NSApp.keyWindow,
// then performs the item (`NSMenu.performActionForItem(at:)`) and prints what
// the action saw.
//
// RECORDED 2026-12-05, macOS 27.2, Apple Swift 6.4, 1x 1920x1080 display,
// screen unlocked; two runs, stdout byte-identical. (A first run with the
// screen locked had no key window at all and read nil throughout: void.)
// Window A opens C and B from onAppear (a second `Window` scene is not opened
// at launch); C was key at S0.
//
// FINDINGS
// - A `@FocusedValue` in a `Commands` body is re-read: the item's title and
//   enabled state followed the key window and focus at every step (S1..S10),
//   and the action closure saw the same values (it captured them from that
//   evaluation).
// - `focusedSceneValue` on a window's root is read whenever that window is key,
//   whatever is focused inside it (S1, S4: nothing focused, still scene=A).
// - `focusedValue` is read only while the focused view is the modified view or
//   inside it: field=A1 with A1 focused, field=A2 after moving to A2 (S2, S3);
//   the region value on the VStack AROUND the fields is read while one of them
//   is focused (region=A-region), and the value on the sibling stack that holds
//   no focus is never read. With focus resigned: field=nil, region=nil (S4).
// - Key window switch: the new key window's values replace the old at once
//   (S5 scene=B). The focus a window held is restored with it: A with A2
//   focused, B key, A key again reads field=A2 (S7b..S7d).
// - A key window with no values (C): scene=nil, field=nil, item disabled with
//   `.disabled(scene == nil)` (S8, S9), the disabled state updated live.
// - No key window (all windows ordered out, app hidden): all nil, item
//   disabled (S11). (The app was inactive too; the probe cannot make an active
//   app with no key window.)
//
// OUTPUT, verbatim:
//
//   S0 launch, no focus change
//       active=true key=C main=C firstResponder=AppKitWindow
//       title="scene=nil field=nil region=nil" enabled=false action saw: -
//   S1 A key
//       active=true key=A main=A firstResponder=AppKitWindow
//       title="scene=A field=nil region=nil" enabled=true action saw: scene=A field=nil region=nil
//   S2 A key, field A1 focused
//       active=true key=A main=A firstResponder=_SystemTextFieldFieldEditor
//       title="scene=A field=A1 region=A-region" enabled=true action saw: scene=A field=A1 region=A-region
//   S3 A key, field A2 focused
//       active=true key=A main=A firstResponder=_SystemTextFieldFieldEditor
//       title="scene=A field=A2 region=A-region" enabled=true action saw: scene=A field=A2 region=A-region
//   S4 A key, focus resigned (makeFirstResponder(nil))
//       active=true key=A main=A firstResponder=AppKitWindow
//       title="scene=A field=nil region=nil" enabled=true action saw: scene=A field=nil region=nil
//   S5 B key, no field focused
//       active=true key=B main=B firstResponder=AppKitWindow
//       title="scene=B field=nil region=nil" enabled=true action saw: scene=B field=nil region=nil
//   S6 B key, field B1 focused
//       active=true key=B main=B firstResponder=_SystemTextFieldFieldEditor
//       title="scene=B field=B1 region=B-region" enabled=true action saw: scene=B field=B1 region=B-region
//   S7 A key again (A's first responder was nil)
//       active=true key=A main=A firstResponder=AppKitWindow
//       title="scene=A field=nil region=nil" enabled=true action saw: scene=A field=nil region=nil
//   S7b A key, field A2 focused
//       active=true key=A main=A firstResponder=_SystemTextFieldFieldEditor
//       title="scene=A field=A2 region=A-region" enabled=true action saw: scene=A field=A2 region=A-region
//   S7c B key (A keeps its focus)
//       active=true key=B main=B firstResponder=AppKitWindow
//       title="scene=B field=nil region=nil" enabled=true action saw: scene=B field=nil region=nil
//   S7d A key again with A2 still its first responder
//       active=true key=A main=A firstResponder=_SystemTextFieldFieldEditor
//       title="scene=A field=A2 region=A-region" enabled=true action saw: scene=A field=A2 region=A-region
//   S8 C key (window with no values)
//       active=true key=C main=C firstResponder=AppKitWindow
//       title="scene=nil field=nil region=nil" enabled=false action saw: -
//   S9 C key, its field focused
//       active=true key=C main=C firstResponder=_SystemTextFieldFieldEditor
//       title="scene=nil field=nil region=nil" enabled=false action saw: -
//   S10 B key, then B ordered out (no key window if nothing else)
//       active=true key=B main=B firstResponder=AppKitWindow
//       title="scene=B field=nil region=nil" enabled=true action saw: scene=B field=nil region=nil
//   S11 all windows ordered out, app hidden: no key window
//       active=false key=nil main=nil firstResponder=nil
//       title="scene=nil field=nil region=nil" enabled=false action saw: -

import AppKit
import SwiftUI

struct SceneKey: FocusedValueKey { typealias Value = String }
struct FieldKey: FocusedValueKey { typealias Value = String }
struct RegionKey: FocusedValueKey { typealias Value = String }
extension FocusedValues {
    var scene: String? { get { self[SceneKey.self] } set { self[SceneKey.self] = newValue } }
    var field: String? { get { self[FieldKey.self] } set { self[FieldKey.self] = newValue } }
    var region: String? { get { self[RegionKey.self] } set { self[RegionKey.self] = newValue } }
}

@MainActor var seen = "-"

struct ProbeCommands: Commands {
    @FocusedValue(\.scene) var scene
    @FocusedValue(\.field) var field
    @FocusedValue(\.region) var region
    var body: some Commands {
        CommandMenu("Probe") {
            Button("scene=\(scene ?? "nil") field=\(field ?? "nil") region=\(region ?? "nil")") {
                seen = "scene=\(scene ?? "nil") field=\(field ?? "nil") region=\(region ?? "nil")"
            }.disabled(scene == nil)
        }
    }
}

struct Pane: View {
    let name: String
    let withValues: Bool
    @State var a = ""
    @State var b = ""
    @Environment(\.openWindow) var openWindow
    var body: some View {
        content.onAppear {
            if name == "A" { openWindow(id: "b"); openWindow(id: "c") }
        }
    }
    @ViewBuilder var content: some View {
        if withValues {
            VStack {
                VStack {
                    TextField("1", text: $a).focusedValue(\.field, name + "1")
                    TextField("2", text: $b).focusedValue(\.field, name + "2")
                }.focusedValue(\.region, name + "-region")
                VStack { Text("label \(name)") }.focusedValue(\.region, name + "-sibling")
            }
            .frame(width: 260, height: 160)
            .focusedSceneValue(\.scene, name)
        } else {
            VStack { TextField("1", text: $a); Text("window \(name)") }.frame(width: 260, height: 160)
        }
    }
}

@main
struct ProbeApp: App {
    @NSApplicationDelegateAdaptor(Driver.self) var driver
    var body: some Scene {
        Window("A", id: "a") { Pane(name: "A", withValues: true) }
        Window("B", id: "b") { Pane(name: "B", withValues: true) }
        Window("C", id: "c") { Pane(name: "C", withValues: false) }
            .commands { ProbeCommands() }
    }
}

@MainActor final class Driver: NSObject, NSApplicationDelegate {
    func win(_ t: String) -> NSWindow? { NSApp.windows.first { $0.title == t } }
    func field(_ t: String, _ i: Int) -> NSTextField? {
        func walk(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? v.subviews.flatMap(walk) }
        guard let c = win(t)?.contentView else { return nil }
        let f = walk(c); return i < f.count ? f[i] : nil
    }
    func report(_ step: String) {
        guard let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Probe" })?.submenu else { print("\(step): no Probe menu"); return }
        NSApp.mainMenu?.delegate?.menuNeedsUpdate?(NSApp.mainMenu!)
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        let item = menu.items.first
        seen = "-"
        let idx = 0
        if item?.isEnabled == true { menu.performActionForItem(at: idx) }
        print("\(step)\n    active=\(NSApp.isActive) key=\(NSApp.keyWindow?.title ?? "nil") main=\(NSApp.mainWindow?.title ?? "nil") firstResponder=\(NSApp.keyWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "nil")\n    title=\"\(item?.title ?? "nil")\" enabled=\(item?.isEnabled ?? false) action saw: \(seen)")
    }
    var steps: [(String, @MainActor () -> Void)] = []
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        steps = [
            ("S0 launch, no focus change", { }),
            ("S1 A key", { self.win("A")?.makeKeyAndOrderFront(nil) }),
            ("S2 A key, field A1 focused", { self.win("A")?.makeFirstResponder(self.field("A", 0)) }),
            ("S3 A key, field A2 focused", { self.win("A")?.makeFirstResponder(self.field("A", 1)) }),
            ("S4 A key, focus resigned (makeFirstResponder(nil))", { self.win("A")?.makeFirstResponder(nil) }),
            ("S5 B key, no field focused", { self.win("B")?.makeKeyAndOrderFront(nil) }),
            ("S6 B key, field B1 focused", { self.win("B")?.makeFirstResponder(self.field("B", 0)) }),
            ("S7 A key again (A's first responder was nil)", { self.win("A")?.makeKeyAndOrderFront(nil) }),
            ("S7b A key, field A2 focused", { self.win("A")?.makeFirstResponder(self.field("A", 1)) }),
            ("S7c B key (A keeps its focus)", { self.win("B")?.makeKeyAndOrderFront(nil) }),
            ("S7d A key again with A2 still its first responder", { self.win("A")?.makeKeyAndOrderFront(nil) }),
            ("S8 C key (window with no values)", { self.win("C")?.makeKeyAndOrderFront(nil) }),
            ("S9 C key, its field focused", { self.win("C")?.makeFirstResponder(self.field("C", 0)) }),
            ("S10 B key, then B ordered out (no key window if nothing else)", {
                self.win("B")?.makeKeyAndOrderFront(nil) }),
            ("S11 all windows ordered out, app hidden: no key window", {
                for w in NSApp.windows { w.orderOut(nil) }; NSApp.hide(nil) }),
        ]
        run(0)
    }
    func run(_ i: Int) {
        guard i < steps.count else { NSApp.terminate(nil); return }
        let t = Timer(timeInterval: i == 0 ? 2.0 : 0.6, repeats: false) { _ in MainActor.assumeIsolated {
            NSApp.activate(ignoringOtherApps: true); self.steps[i].1()
            let t2 = Timer(timeInterval: 0.6, repeats: false) { _ in MainActor.assumeIsolated {
                self.report(self.steps[i].0); self.run(i + 1) } }
            RunLoop.main.add(t2, forMode: .common)
        } }
        RunLoop.main.add(t, forMode: .common)
    }
}
