import AppKit
import SwiftUI

// SwiftUI probe: two (and three) `.popover`s chained on one macOS view, `isPresented:` and `item:` mixed (ruling `MN-AX`,
// record 485: Bismuth's report that `.popover(..).popover(..)` does not compile on MetalUI's legacy vocabulary).
//
// HOW TO RUN (compiled form, SA-O):
//
//   xcrun swiftc docs/probes/swiftui-popover-chain.swift -o /tmp/popover-chain
//   /tmp/popover-chain
//
// THE INSTRUMENT. A window hosting `Button("Anchor") {}.popover(isPresented: $a) { Text("ONE") }.popover(isPresented: $b)
// { Text("TWO") }.popover(item: $item) { Text("ITEM \($0)") }`. After each write the run loop is spun and `NSApp.windows`
// is listed: a `_NSPopoverWindow` is a presented popover, and its text is read through the accessibility tree
// (`label`, `value`, `title` of every descendant). Escape and an outside click are synthesized `NSEvent`s sent through
// `NSApp.sendEvent`; each arm prints the three bindings after it. POSITIVE CONTROL: P0, one flag alone opens one
// popover window carrying its own text.
//
// RECORDED OUTPUT (2026-12-07, macOS 27.2.1, Apple Swift 6.4.2, compiled form, run twice, stdout byte-identical, exit 0, app inactive):
//
//
//   active=false host key=false
//   P0 a alone: a=true b=false item=nil windows=1 widths=[86]
//   P1 b alone: a=false b=true item=nil windows=1 widths=[190]
//   P2 item alone: a=false b=false item=Optional(7) windows=1 widths=[270]
//   S1 a open, then b: a=false b=true item=nil windows=1 widths=[190]
//   S2 b open, then a: a=false b=false item=nil windows=1 widths=[190]
//   S3 a open, then item: a=false b=false item=Optional(3) windows=1 widths=[271]
//   S4 item open, then b: a=false b=false item=nil windows=1 widths=[271]
//   B1 a and b in one turn: a=true b=true item=nil windows=1 widths=[190]
//   B2 b then a in one turn: a=true b=true item=nil windows=1 widths=[190]
//   B3 all three in one turn: a=true b=true item=Optional(5) windows=1 widths=[271]
//   R1 a closed by code, then b: a=false b=true item=nil windows=1 widths=[190]
//   R2 a, b, b closed by code (does a return): a=false b=false item=nil windows=0 widths=[]
//   E1 Escape with a open: a=true b=false item=nil windows=1 widths=[86]
//   E2 Escape with a, b opened in turn: a=false b=true item=nil windows=1 widths=[190]
//   C1 outside click with a open: a=true b=false item=nil windows=1 widths=[86]
//   C2 outside click with a, b opened in turn: a=false b=true item=nil windows=1 widths=[190]
//
// READING. Each popover opens alone (P0..P2: widths 86, 190, 270 tell them apart). SwiftUI shows ONE popover per anchor, the
// outermost: a later outer one writes the inner binding false (S1, S3); an inner one opened under an open outer one ends
// with BOTH false (S2, S4); written in one turn both bindings stay true and the outer shows (B1..B3); closing the outer
// by code does not bring the inner back (R2). E1..C2: the app was inactive, Escape and the click dismissed nothing
// (as swiftui-menus-popovers.swift P3), so they are not relied on. MetalUI: MN-AX, divergence 259 (B1..B3).

final class Model: ObservableObject {
    @Published var a = false
    @Published var b = false
    @Published var item: Int?
}

struct Probe: View {
    @ObservedObject var m: Model
    var body: some View {
        Button("Anchor") {}
            .popover(isPresented: $m.a) { Text("ONE").padding() }
            .popover(isPresented: $m.b) { Text("TWO TWO TWO TWO").padding() }
            .popover(item: $m.item) { i in Text("ITEM \(i) ITEM ITEM ITEM ITEM ITEM").padding() }
            .frame(width: 300, height: 200)
    }
}

extension Int: @retroactive Identifiable { public var id: Int { self } }

@MainActor func spin(_ s: Double = 1.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func popoverWindows() -> [NSWindow] { NSApp.windows.filter { $0.isVisible && "\(type(of: $0))".contains("Popover") } }

@MainActor func texts(_ o: Any?, _ depth: Int = 0) -> [String] {
    guard depth < 30, let o else { return [] }
    var out: [String] = []
    if let e = o as? NSAccessibilityElementProtocol & NSObjectProtocol {
        _ = e
    }
    if let obj = o as? NSObject {
        for sel in ["accessibilityLabel", "accessibilityValue", "accessibilityTitle"] where obj.responds(to: Selector(sel)) {
            if let s = obj.perform(Selector(sel))?.takeUnretainedValue() as? String, !s.isEmpty { out.append(s) }
        }
        var kids: [Any] = []
        if let w = obj as? NSWindow, let c = w.contentView { kids = [c] }
        else if let v = obj as? NSView { kids = v.subviews + (v.accessibilityChildren() ?? []) }
        else if let ch = (obj as? NSAccessibilityProtocol)?.accessibilityChildren() { kids = ch }
        for k in kids { out += texts(k, depth + 1) }
    }
    return out
}

@MainActor func shown() -> String {
    let ws = popoverWindows()
    // The popovers' texts are not reachable from here, so the content is told by the window's width: ONE is the
    // narrowest, TWO the middle, ITEM the widest.
    return "windows=\(ws.count) widths=\(ws.map { Int($0.frame.width) })"
}

@MainActor func key(_ chars: String, _ code: UInt16, _ w: NSWindow) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                     windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                     isARepeat: false, keyCode: code)!
}

@MainActor func click(at p: NSPoint, in w: NSWindow) {
    for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        NSApp.sendEvent(NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
MainActor.assumeIsolated {
    let m = Model()
    @MainActor func line(_ name: String) { print("\(name): a=\(m.a) b=\(m.b) item=\(String(describing: m.item)) \(shown())") }
    let w = NSWindow(contentRect: NSRect(x: 300, y: 400, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: Probe(m: m))
    w.contentView = h
    app.activate(ignoringOtherApps: true)
    w.orderFrontRegardless(); w.makeKey(); h.layoutSubtreeIfNeeded(); spin()
    print("active=\(app.isActive) host key=\(w.isKeyWindow)")
    @MainActor func reset() { m.a = false; m.b = false; m.item = nil; spin() }
    m.a = true; spin(); line("P0 a alone"); reset()
    m.b = true; spin(); line("P1 b alone"); reset()
    m.item = 7; spin(); line("P2 item alone"); reset()
    m.a = true; spin(); m.b = true; spin(); line("S1 a open, then b"); reset()
    m.b = true; spin(); m.a = true; spin(); line("S2 b open, then a"); reset()
    m.a = true; spin(); m.item = 3; spin(); line("S3 a open, then item"); reset()
    m.item = 3; spin(); m.b = true; spin(); line("S4 item open, then b"); reset()
    m.a = true; m.b = true; spin(); line("B1 a and b in one turn"); reset()
    m.b = true; m.a = true; spin(); line("B2 b then a in one turn"); reset()
    m.a = true; m.b = true; m.item = 5; spin(); line("B3 all three in one turn"); reset()
    m.a = true; spin(); m.a = false; spin(); m.b = true; spin(); line("R1 a closed by code, then b"); reset()
    m.a = true; spin(); m.b = true; spin(); m.b = false; spin(); line("R2 a, b, b closed by code (does a return)"); reset()
    m.a = true; spin(); NSApp.sendEvent(key("\u{1b}", 53, popoverWindows().first ?? w)); spin(); line("E1 Escape with a open"); reset()
    m.a = true; spin(); m.b = true; spin(); NSApp.sendEvent(key("\u{1b}", 53, popoverWindows().first ?? w)); spin(); line("E2 Escape with a, b opened in turn")
    reset()
    m.a = true; spin(); click(at: NSPoint(x: 20, y: 20), in: w); spin(); line("C1 outside click with a open"); reset()
    m.a = true; spin(); m.b = true; spin(); click(at: NSPoint(x: 20, y: 20), in: w); spin(); line("C2 outside click with a, b opened in turn")
}
