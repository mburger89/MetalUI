// SwiftUI probe: which `ForEach` elements are scroll targets under `scrollTargetLayout()`: nested rows, wrappers, and
// a binding whose type differs from the ids. Item: Alloy's Settings scroll-spy after record 452 (SP-Q, record 457).
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-scroll-target-depth.swift
//
// `/usr/bin/swift` is Apple's toolchain. About 8 minutes; needs a screen that is not locked.
//
// METHOD. As swiftui-scroll-position.swift SC arms: a titled key window under `.regular` activation, 200 points of
// viewport; the scroller's legacy knob is dragged with posted mouse events (`sendEvent` of the press, whose tracking
// loop consumes the posted drag and release), one knob step at a time from the top, and the binding is read after each.
// Only transitions print: `offset:id` where the id changed (nil = never written). Targets here: sections 1...4 of a
// 40-point header and three 40-point rows (160 each, content 640); the anchor is the default (leading edge).
// Every arm has a control that differs (named in its line).
//
// RECORDED 2026-11-29 by the record 457 session (`SP-Q`), macOS 27.2.1, Apple Swift 6.4.2 (swiftlang-6.4.2.1.9, target
// arm64-apple-macosx27.2.0), a titled window made key under `.regular` (the record 452 instrument). Run three times (one exploratory
// run, then two recorded with the final file), exit 0, identical stdout in the two recorded runs (about 8 minutes each).
//
// THE READING (each line names the arm; offsets are the scroller knob's, so a transition is within a point or two of the
// midpoint of two anchor points).
// 1. NESTED ROWS ARE NOT TARGETS (TD1, TD2, TD2b). With Int sections 1...4 as the layout's `ForEach` and the rows a nested
//    `ForEach` in each section's `VStack` (no layout of its own), the binding reads 1, 2, 3, 4 at 10, 81, 244, 407: the
//    midpoints of the SECTIONS (160 long), exactly as the control TD1c with no nested `ForEach` reads them. Rows with String
//    ids (TD1) or disjoint Int ids 101... (TD2, TD2b) are never read: where a row of section 2 starts at the viewport's
//    top (offset 200) the binding reads 2. So the Int binding does not "keep its old value" because the type differs:
//    the rows are not candidates at all.
// 2. THE OUTERMOST LAYOUT WINS (TD3, TD3b, TD3c). A `scrollTargetLayout()` on the nested `VStack` too, inside the outer layout,
//    changes nothing (TD3, Int and String rows: sections only), but with NO outer layout the same inner layout makes its
//    rows targets: TD3b reads 101, 102, 103, 201 ... 303 (a new id about every 40 points from 10, 61, 102, 163 ...), the
//    sections never. A layout under a plain `VStack` of the scroll content (TD3c) works the same (1...5; the sixth row
//    cannot reach the leading edge).
// 3. WHAT A DIRECT CHILD IS (TD4). A `ForEach` is a target as a direct child of the layout's container (TD4a, the control), in a
//    `Group` (TD4b), under an `if` (TD4d), in a custom `View`'s body (TD4f) and inside another `ForEach` (TD4e): all read 1,
//    2, 3, 4, 5 at 10, 57, 153, 258, 353. A `ForEach` in a plain child `VStack` of the layout is NOT a target (TD4c: the
//    binding stays nil for the whole scroll).
// 4. THE BINDING'S TYPE (TD5, TD5b, TD5c). String ids with an `Int?` binding: the binding stays nil (TD5), where the same
//    content with a `String?` binding reads a...e (the control). Mismatched targets are SKIPPED, not a stop for the
//    nearest: with Int 1, String x, y, Int 4, 5, 6 of 100 each the id is 1 until 153 and 4 from there (TD5c; a binding that held
//    the last Int until a later one was nearest would read 4 only at about 250), and Int 1...3 followed by Strings reads
//    1, 2, 3 and stays on 3 to the end of the content (TD5b).
//
// WHOLE STDOUT (the two recorded runs, identical; lines starting with // are this comment):
//
//   === TD1: outer sections Int 1...4, inner rows String "s1r0"..., nested ForEach, no inner layout; Int? binding
//   TD1: 0:nil 10:1 81:2 244:3 407:4 | ids seen nil,1,2,3,4
//   === TD1c control: the same with no inner ForEach (three plain rows), only the sections are targets
//   TD1c: 0:nil 10:1 81:2 244:3 407:4 | ids seen nil,1,2,3,4
//   === TD2: as TD1 but the inner rows have Int ids 101..., 201..., (disjoint); does the binding ever read a row id?
//   TD2: 0:nil 10:1 81:2 244:3 407:4 | ids seen nil,1,2,3,4
//   === TD2b: TD2's inner ForEach keyed by its data (ids 101...) instead of .id on the cell
//   TD2b: 0:nil 10:1 81:2 244:3 407:4 | ids seen nil,1,2,3,4
//   === TD3: as TD2 but the inner VStack also has .scrollTargetLayout() (Int rows, then String rows)
//   TD3 Int rows: 0:nil 10:1 81:2 244:3 407:4 | ids seen nil,1,2,3,4
//   TD3 String rows: 0:nil 10:1 81:2 244:3 407:4 | ids seen nil,1,2,3,4
//   === TD3b: no outer layout; the inner section VStack alone has .scrollTargetLayout() (its three rows Int 101...; sections are Int 1...4 but not targets)
//   TD3b inner only: 0:nil 10:101 61:102 102:103 163:201 224:202 265:203 326:301 387:302 428:303 | ids seen nil,101,102,103,201,202,203,301,302,303
//   TD3c inner layout directly under a plain VStack in the ScrollView: 0:nil 10:1 115:2 220:3 315:4 420:5 | ids seen nil,1,2,3,4,5
//   === TD4: where is a target? rows of 100, Int ids; the layout's child is (a) a ForEach, (b) a ForEach in a Group, (c) a ForEach in a plain VStack, (d) in an `if`, (f) in a custom View's body, (e) in another ForEach
//   TD4a direct ForEach (control): 0:nil 10:1 57:2 153:3 258:4 353:5 | ids seen nil,1,2,3,4,5
//   TD4b ForEach in Group: 0:nil 10:1 57:2 153:3 258:4 353:5 | ids seen nil,1,2,3,4,5
//   TD4c ForEach in plain VStack: 0:nil | ids seen nil
//   TD4d ForEach under if: 0:nil 10:1 57:2 153:3 258:4 353:5 | ids seen nil,1,2,3,4,5
//   TD4f ForEach in a custom View's body: 0:nil 10:1 57:2 153:3 258:4 353:5 | ids seen nil,1,2,3,4,5
//   TD4e ForEach in ForEach (outer data are plain, inner ids Int): 0:nil 10:1 57:2 153:3 258:4 353:5 | ids seen nil,1,2,3,4,5
//   === TD5: single level, String ids, Int? binding (stays nil?); control: String? binding on the same view
//   TD5 Int? binding: 0:nil | ids seen nil
//   TD5 control String? binding: 0:nil 10:a 57:b 153:c 258:d 353:e | ids seen nil,a,b,c,d,e
//   === TD5c: Int 1, String x, String y, Int 4, 5, 6 (100 each): skipped mismatched targets hand over to 4 at ~150, a binding stuck on the last Int until a later Int is nearest does at ~250
//   TD5c: 0:nil 10:1 153:4 353:5 | ids seen nil,1,4,5
//   === TD5b: mixed single level: Int ids 1...3 then String ids "x"...; Int? binding (does it skip the strings or fall back?)
//   TD5b: 0:nil 10:1 57:2 153:3 | ids seen nil,1,2,3
//   DONE
//

import SwiftUI
import AppKit

@MainActor final class Obs<T: Hashable>: ObservableObject { @Published var id: T? = nil }

@MainActor func spin(_ s: Double = 0.2) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    if let s = view as? NSScrollView { found.append(s) }
    for sub in view.subviews { found += scrollViews(in: sub) }
    return found
}
@MainActor func thumbDrag(_ s: NSScrollView, _ win: NSWindow, by d: CGFloat) {
    guard let sc = s.verticalScroller else { return }
    func mouse(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: sc.convert(p, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    let k = sc.rect(for: .knob), c = NSPoint(x: k.midX, y: k.midY), sign: CGFloat = sc.isFlipped ? 1 : -1
    NSApp.postEvent(mouse(.leftMouseDragged, NSPoint(x: c.x, y: c.y + sign * d)), atStart: false)
    NSApp.postEvent(mouse(.leftMouseUp, NSPoint(x: c.x, y: c.y + sign * d)), atStart: false)
    win.sendEvent(mouse(.leftMouseDown, c))
    spin(0.3)
}

/// Hosts `content` in a ScrollView bound to `obs`, drags the knob 0, 3, 6 ... points and prints the id transitions.
@MainActor func run<T: Hashable>(_ name: String, _ obs: Obs<T>, step: Int = 3, upTo: Int = 140,
                                  @ViewBuilder _ content: @escaping (Binding<T?>) -> some View) {
    let h = NSHostingView(rootView: content(Binding(get: { obs.id }, set: { obs.id = $0 })))
    let win = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 202), styleMask: [.titled], backing: .buffered, defer: false)
    win.contentView = h; win.makeKeyAndOrderFront(nil); spin(0.6)
    guard let s = scrollViews(in: h).first else { print("\(name): no scroll view"); return }
    s.scrollerStyle = .legacy; s.hasVerticalScroller = true; s.tile(); spin(0.4)
    var table: [String] = []
    var seen: [String] = []
    for d in stride(from: 0, through: upTo, by: step) {
        s.contentView.scroll(to: .zero); s.reflectScrolledClipView(s.contentView); spin(0.25)
        thumbDrag(s, win, by: CGFloat(d))
        let id = obs.id.map { String(describing: $0) } ?? "nil"
        let e = "\(Int(s.contentView.bounds.origin.y.rounded())):\(id)"
        if table.last.map({ $0.split(separator: ":")[1] != id }) ?? true { table.append(e) }
        if !seen.contains(id) { seen.append(id) }
    }
    print("\(name): \(table.joined(separator: " ")) | ids seen \(seen.joined(separator: ","))")
    win.orderOut(nil); win.contentView = nil; spin(0.05)
}

func cell(_ h: CGFloat, _ i: Int) -> some View { SwiftUI.Color(red: 0.5, green: Double(i % 10) / 10, blue: 0.5).frame(height: h) }

struct Rows: View { var body: some View { ForEach(1...6, id: \.self) { cell(100, $0) } } }

@MainActor func probes() {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    let sections = [1, 2, 3, 4]
    print("=== TD1: outer sections Int 1...4, inner rows String \"s1r0\"..., nested ForEach, no inner layout; Int? binding")
    let o1 = Obs<Int>()
    run("TD1", o1) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); ForEach(0..<3, id: \.self) { r in cell(40, r).id("s\(s)r\(r)") } }
            } }.scrollTargetLayout()
        }.scrollPosition(id: b)
    }
    print("=== TD1c control: the same with no inner ForEach (three plain rows), only the sections are targets")
    run("TD1c", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); cell(40, 1); cell(40, 2); cell(40, 3) }
            } }.scrollTargetLayout()
        }.scrollPosition(id: b)
    }
    print("=== TD2: as TD1 but the inner rows have Int ids 101..., 201..., (disjoint); does the binding ever read a row id?")
    run("TD2", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); ForEach(0..<3, id: \.self) { r in cell(40, r).id(s * 100 + r + 1) } }
            } }.scrollTargetLayout()
        }.scrollPosition(id: b)
    }
    print("=== TD2b: TD2's inner ForEach keyed by its data (ids 101...) instead of .id on the cell")
    run("TD2b", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); ForEach((0..<3).map { s * 100 + $0 + 1 }, id: \.self) { r in cell(40, r) } }
            } }.scrollTargetLayout()
        }.scrollPosition(id: b)
    }
    print("=== TD3: as TD2 but the inner VStack also has .scrollTargetLayout() (Int rows, then String rows)")
    run("TD3 Int rows", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); ForEach((0..<3).map { s * 100 + $0 + 1 }, id: \.self) { r in cell(40, r) } }.scrollTargetLayout()
            } }.scrollTargetLayout()
        }.scrollPosition(id: b)
    }
    run("TD3 String rows", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); ForEach(0..<3, id: \.self) { r in cell(40, r).id("s\(s)r\(r)") } }.scrollTargetLayout()
            } }.scrollTargetLayout()
        }.scrollPosition(id: b)
    }
    print("=== TD3b: no outer layout; the inner section VStack alone has .scrollTargetLayout() (its three rows Int 101...; sections are Int 1...4 but not targets)")
    run("TD3b inner only", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { ForEach(sections, id: \.self) { s in
                VStack(spacing: 0) { cell(40, 0); ForEach((0..<3).map { s * 100 + $0 + 1 }, id: \.self) { r in cell(40, r) } }.scrollTargetLayout()
            } }
        }.scrollPosition(id: b)
    }
    run("TD3c inner layout directly under a plain VStack in the ScrollView", Obs<Int>()) { b in
        ScrollView {
            VStack(spacing: 0) { cell(60, 0); VStack(spacing: 0) { ForEach(1...6, id: \.self) { cell(100, $0) } }.scrollTargetLayout() }
        }.scrollPosition(id: b)
    }
    print("=== TD4: where is a target? rows of 100, Int ids; the layout's child is (a) a ForEach, (b) a ForEach in a Group, (c) a ForEach in a plain VStack, (d) in an `if`, (f) in a custom View's body, (e) in another ForEach")
    run("TD4a direct ForEach (control)", Obs<Int>(), upTo: 140) { b in
        ScrollView { VStack(spacing: 0) { ForEach(1...6, id: \.self) { cell(100, $0) } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    run("TD4b ForEach in Group", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { Group { ForEach(1...6, id: \.self) { cell(100, $0) } } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    run("TD4c ForEach in plain VStack", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { VStack(spacing: 0) { ForEach(1...6, id: \.self) { cell(100, $0) } } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    run("TD4d ForEach under if", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { if sections.count > 0 { ForEach(1...6, id: \.self) { cell(100, $0) } } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    run("TD4f ForEach in a custom View's body", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { Rows() }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    run("TD4e ForEach in ForEach (outer data are plain, inner ids Int)", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { ForEach(0..<2, id: \.self) { o in ForEach(1...3, id: \.self) { cell(100, $0 + o * 3).id($0 + o * 3) } } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    print("=== TD5: single level, String ids, Int? binding (stays nil?); control: String? binding on the same view")
    run("TD5 Int? binding", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { ForEach(["a", "b", "c", "d", "e", "f"], id: \.self) { cell(100, $0.utf8.first.map(Int.init) ?? 0) } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    run("TD5 control String? binding", Obs<String>()) { b in
        ScrollView { VStack(spacing: 0) { ForEach(["a", "b", "c", "d", "e", "f"], id: \.self) { cell(100, $0.utf8.first.map(Int.init) ?? 0) } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    print("=== TD5c: Int 1, String x, String y, Int 4, 5, 6 (100 each): skipped mismatched targets hand over to 4 at ~150, a binding stuck on the last Int until a later Int is nearest does at ~250")
    run("TD5c", Obs<Int>(), upTo: 190) { b in
        ScrollView { VStack(spacing: 0) { ForEach([1], id: \.self) { cell(100, $0) }; ForEach(["x", "y"], id: \.self) { cell(100, $0.utf8.first.map(Int.init) ?? 0) }; ForEach(4...6, id: \.self) { cell(100, $0) } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    print("=== TD5b: mixed single level: Int ids 1...3 then String ids \"x\"...; Int? binding (does it skip the strings or fall back?)")
    run("TD5b", Obs<Int>()) { b in
        ScrollView { VStack(spacing: 0) { ForEach(1...3, id: \.self) { cell(100, $0) }; ForEach(["x", "y", "z"], id: \.self) { cell(100, $0.utf8.first.map(Int.init) ?? 0) } }.scrollTargetLayout() }.scrollPosition(id: b)
    }
    fflush(stdout)
}

setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
MainActor.assumeIsolated { probes() }
print("DONE")
