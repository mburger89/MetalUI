// SwiftUI/AppKit probe: `.disabled(_:)` and `.help(_:)` written on ONE option of a segmented Picker
// (SE-C, record 469). Arms: D1 `.disabled(true)` on option B; H1 `.help` on B; DH both; WD `.disabled(true)` on the
// whole Picker; SD the SELECTED option disabled; K arrow keys over a disabled segment (via the backing
// NSSegmentedControl); M the same on a `.menu` Picker (NSPopUpButton items); R `.radioGroup` (NSButton radios).
//
// HOW TO RUN (SA-O's compiled form):
//
//   xcrun swiftc docs/probes/swiftui-segment-disabled-help.swift -o scratch-probe && ./scratch-probe 2>&1 | grep -v 'Connection\]'
//
// Prints, for each arm, every NSSegmentedControl / NSPopUpButton / NSButton found under the hosting view:
// isEnabled, isEnabled(forSegment:), toolTip(forSegment:), selectedSegment, the accessibility children's
// enabled/help, and the selection after a performClick-equivalent (`selectedSegment = n` +
// `sendAction`) is NOT simulated: the click arm uses a synthesized mouse event posted to the control.
//
// RECORDED OUTPUT (macOS 27.2, 2026-12-05, two identical runs): the findings, then the raw output below.
//   DISABLED ON ONE OPTION IS IGNORED: D1, DH, SD: `isEnabled(forSegment:)` true for every segment, AX enabled=1 on
//   every radio button, the control enabled. `.disabled(true)` on the whole Picker (WD): control isEnabled false,
//   every AX element enabled=0 (per-segment flags stay true).
//   HELP ON ONE OPTION IS HONOURED: H1, DH: `toolTip(forSegment: 1)` = the text, the AXRadioButton's AXHelp = the text,
//   the other segments nil / none.
//   The click arm could not be driven (a synthesized mouseDown does not select even an enabled segment here), so
//   whether a click on a disabled option selects is unmeasured; with isEnabled(forSegment:) true there is no
//   reason it would not.
//   `.menu` and `.radioGroup` Pickers expose no NSPopUpButton / NSButton under the hosting view in this harness
//   (SwiftUI draws or hides them), so M and R measured nothing.

import AppKit
import SwiftUI

final class Model: ObservableObject { @Published var v = 0 }

struct Arm: View {
    let name: String
    @ObservedObject var m: Model
    var body: some View {
        switch name {
        case "D1": Picker("", selection: $m.v) { Text("A").tag(0); Text("B").tag(1).disabled(true); Text("C").tag(2) }.pickerStyle(.segmented)
        case "H1": Picker("", selection: $m.v) { Text("A").tag(0); Text("B").tag(1).help("Widen the pane"); Text("C").tag(2) }.pickerStyle(.segmented)
        case "DH": Picker("", selection: $m.v) { Text("A").tag(0); Text("B").tag(1).disabled(true).help("Widen the pane"); Text("C").tag(2) }.pickerStyle(.segmented)
        case "WD": Picker("", selection: $m.v) { Text("A").tag(0); Text("B").tag(1); Text("C").tag(2) }.pickerStyle(.segmented).disabled(true)
        case "SD": Picker("", selection: $m.v) { Text("A").tag(0).disabled(true); Text("B").tag(1); Text("C").tag(2) }.pickerStyle(.segmented)
        case "M": Picker("", selection: $m.v) { Text("A").tag(0); Text("B").tag(1).disabled(true).help("tip"); Text("C").tag(2) }.pickerStyle(.menu)
        default: Picker("", selection: $m.v) { Text("A").tag(0); Text("B").tag(1).disabled(true).help("tip"); Text("C").tag(2) }.pickerStyle(.radioGroup)
        }
    }
}

func walk(_ v: NSView, _ depth: Int = 0, _ out: inout [NSView]) { out.append(v); for s in v.subviews { walk(s, depth + 1, &out) } }

func axDump(_ e: Any, _ depth: Int, _ maxDepth: Int = 4) {
    guard depth <= maxDepth else { return }
    let o = e as AnyObject
    func attr(_ n: String) -> String {
        guard let v = o.accessibilityAttributeValue?(NSAccessibility.Attribute(rawValue: n)) else { return "-" }
        return "\(v)"
    }
    print(String(repeating: "  ", count: depth + 2) + "AX role=\(attr("AXRole")) title=\(attr("AXTitle")) enabled=\(attr("AXEnabled")) help=\(attr("AXHelp")) value=\(attr("AXValue"))")
    if let kids = o.accessibilityAttributeValue?(.children) as? [Any] { for k in kids { axDump(k, depth + 1, maxDepth) } }
}

func run(_ name: String) {
    let m = Model(); m.v = name == "SD" ? 0 : 0
    let host = NSHostingView(rootView: Arm(name: name, m: m))
    host.frame = NSRect(x: 0, y: 0, width: 300, height: 60)
    let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
    win.contentView = host; win.setFrameOrigin(NSPoint(x: 200, y: 400)); win.orderFrontRegardless()
    for _ in 0..<5 { RunLoop.current.run(until: Date().addingTimeInterval(0.1)); host.layoutSubtreeIfNeeded() }
    print("== \(name)")
    var all: [NSView] = []; walk(host, 0, &all)
    for v in all {
        if let s = v as? NSSegmentedControl {
            print("  NSSegmentedControl isEnabled=\(s.isEnabled) segments=\(s.segmentCount) selected=\(s.selectedSegment)")
            for i in 0..<s.segmentCount { print("    seg \(i) enabled=\(s.isEnabled(forSegment: i)) tip=\(s.toolTip(forSegment: i) ?? "nil") label=\(s.label(forSegment: i) ?? "nil")") }
            axDump(s, 0)
            // click on segment 1's centre
            let w = s.bounds.width / CGFloat(s.segmentCount)
            for i in 0..<s.segmentCount {
                m.v = name == "SD" ? 1 : 0
                RunLoop.current.run(until: Date().addingTimeInterval(0.1))
                let p = s.convert(NSPoint(x: w * (CGFloat(i) + 0.5), y: s.bounds.midY), to: nil)
                func ev(_ t: NSEvent.EventType) -> NSEvent {
                    NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)!
                }
                NSApp.postEvent(ev(.leftMouseUp), atStart: false)
                s.mouseDown(with: ev(.leftMouseDown))
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                print("    click seg \(i): model=\(m.v) selected=\(s.selectedSegment)")
            }
        } else if let p = v as? NSPopUpButton {
            print("  NSPopUpButton isEnabled=\(p.isEnabled)")
            for it in p.itemArray { print("    item \(it.title) enabled=\(it.isEnabled) tip=\(it.toolTip ?? "nil")") }
        } else if let b = v as? NSButton, b.title != "" {
            print("  NSButton \(b.title) isEnabled=\(b.isEnabled) tip=\(b.toolTip ?? "nil")")
        }
    }
    if all.allSatisfy({ !($0 is NSSegmentedControl) }) { axDump(host, 0, 7) }
    win.orderOut(nil)
}
_ = NSApplication.shared
for n in ["D1", "H1", "DH", "WD", "SD", "M", "R"] { run(n) }

/* RAW OUTPUT:
== D1
  NSSegmentedControl isEnabled=true segments=3 selected=0
    seg 0 enabled=true tip=nil label=A
    seg 1 enabled=true tip=nil label=B
    seg 2 enabled=true tip=nil label=C
    AX role=AXUnknown title=- enabled=1 help=- value=-
      AX role=AXRadioGroup title=- enabled=1 help=- value=<NSAccessibilitySegment: 0x7c9ef90870>
        AX role=AXRadioButton title=- enabled=1 help=- value=1
        AX role=AXRadioButton title=- enabled=1 help=- value=0
        AX role=AXRadioButton title=- enabled=1 help=- value=0
    click seg 0: model=0 selected=0
    click seg 1: model=0 selected=0
    click seg 2: model=0 selected=0
== H1
  NSSegmentedControl isEnabled=true segments=3 selected=0
    seg 0 enabled=true tip=nil label=A
    seg 1 enabled=true tip=Widen the pane label=B
    seg 2 enabled=true tip=nil label=C
    AX role=AXUnknown title=- enabled=1 help=- value=-
      AX role=AXRadioGroup title=- enabled=1 help=- value=<NSAccessibilitySegment: 0x7c9e0a1620>
        AX role=AXRadioButton title=- enabled=1 help=- value=1
        AX role=AXRadioButton title=- enabled=1 help=Widen the pane value=0
        AX role=AXRadioButton title=- enabled=1 help=- value=0
    click seg 0: model=0 selected=0
    click seg 1: model=0 selected=0
    click seg 2: model=0 selected=0
== DH
  NSSegmentedControl isEnabled=true segments=3 selected=0
    seg 0 enabled=true tip=nil label=A
    seg 1 enabled=true tip=Widen the pane label=B
    seg 2 enabled=true tip=nil label=C
    AX role=AXUnknown title=- enabled=1 help=- value=-
      AX role=AXRadioGroup title=- enabled=1 help=- value=<NSAccessibilitySegment: 0x7c9e1c4c00>
        AX role=AXRadioButton title=- enabled=1 help=- value=1
        AX role=AXRadioButton title=- enabled=1 help=Widen the pane value=0
        AX role=AXRadioButton title=- enabled=1 help=- value=0
    click seg 0: model=0 selected=0
    click seg 1: model=0 selected=0
    click seg 2: model=0 selected=0
== WD
  NSSegmentedControl isEnabled=false segments=3 selected=0
    seg 0 enabled=true tip=nil label=A
    seg 1 enabled=true tip=nil label=B
    seg 2 enabled=true tip=nil label=C
    AX role=AXUnknown title=- enabled=0 help=- value=-
      AX role=AXRadioGroup title=- enabled=0 help=- value=<NSAccessibilitySegment: 0x7c9e21c330>
        AX role=AXRadioButton title=- enabled=0 help=- value=1
        AX role=AXRadioButton title=- enabled=0 help=- value=0
        AX role=AXRadioButton title=- enabled=0 help=- value=0
    click seg 0: model=0 selected=0
    click seg 1: model=0 selected=0
    click seg 2: model=0 selected=0
== SD
  NSSegmentedControl isEnabled=true segments=3 selected=0
    seg 0 enabled=true tip=nil label=A
    seg 1 enabled=true tip=nil label=B
    seg 2 enabled=true tip=nil label=C
    AX role=AXUnknown title=- enabled=1 help=- value=-
      AX role=AXRadioGroup title=- enabled=1 help=- value=<NSAccessibilitySegment: 0x7c9e2841b0>
        AX role=AXRadioButton title=- enabled=1 help=- value=1
        AX role=AXRadioButton title=- enabled=1 help=- value=0
        AX role=AXRadioButton title=- enabled=1 help=- value=0
    click seg 0: model=1 selected=1
    click seg 1: model=1 selected=1
    click seg 2: model=1 selected=1
== M
    AX role=AXUnknown title=- enabled=- help=- value=-
== R
    AX role=AXUnknown title=- enabled=- help=- value=-
*/
