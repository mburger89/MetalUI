// SwiftUI probe: do Page Up/Down, Home/End and Space/Shift-Space scroll a focused ScrollView (record 456, rulings KF-AN..KF-AQ,
// docs/superpowers/2026-10-08-key-focus-decisions.md)? Arms SK1..SK12.
//
// HOW TO RUN (ruling SA-O):
//
//   /usr/bin/swift docs/probes/swiftui-scroll-keys.swift
//
// METHOD. A titled 200x202 window, `.regular` activation policy (the accessory/borderless instrument of the early R3-4 arms saw
// nothing, `swiftui-scroll-position.swift` item 9). Keys are `NSEvent.keyEvent(.keyDown ...)` sent with `window.sendEvent`, each
// key in two forms: with `.function` in the modifier flags (what a real Page/Home/End press carries) and without (SK's two
// columns, `fn`/`plain`; `swiftui-table.swift` K3 saw Page keys not scroll an NSTableView, probably for lacking it). The offset is
// `contentView.bounds.origin.y` of the first NSScrollView. Every arm that is about SwiftUI's routing has an APPKIT CONTROL
// ("ak"): the NSScrollView itself made first responder, so a no-scroll in the SwiftUI column with a scroll in the ak column
// separates "SwiftUI does not route the key" from "the instrument cannot deliver a key".
//
// RECORDED 2026-11-29 by the record 456 session, macOS 27.2, Apple Swift 6.4.2, screen state not controlled, `isFullKeyboardAccessEnabled`
// false (SK8). Run three times; stdout identical except the SK10 samples (timings). About 2 minutes.
//
// THE READING (each line names the arm; the figures are in WHOLE STDOUT below).
// 1. SK1, SK2, SK2b, SK3, SK3b. SWIFTUI'S SCROLLVIEW TAKES NO PAGE, HOME, END OR SPACE KEY. With nothing focused no key reaches it (SK1: the
//    window's `noResponder`). With `.focusable()` on the scroller focused (SK2) or a `.focusable()` child inside it focused (SK3) nothing
//    scrolls either, in both flag forms (with and without `.function`; the two columns are identical throughout). The keys ARE delivered to the
//    focused SwiftUI view: an `onKeyPress` on the child (SK3b) and on the scroller (SK2b) logs Page Down f72d, End f72b, Space 20 and the arrow
//    keys f701/f700, each returned `.ignored`, and the outer offset stays 0. So an ignored key is not passed to the scroll view. The arrow keys do
//    not scroll either (SK2b). Space and Shift-Space do not page (SK1..SK3, SK2b): MetalUI does NOT page on Space.
// 2. SK4, SK4b. A FOCUSED SINGLE-LINE TEXTFIELD INSIDE A SCROLLER: Space types (text " ", caret 1), Home and End move the caret (offset 0), and Page
//    Down and Page Up SCROLL THE ENCLOSING SCROLLER: the field declines them and the action reaches the NSScrollView. THE STEP IS `viewport - 20`
//    (SK4b: 80, 180, 380, 313 at viewports 100, 200, 400, 333; a second Page Down doubles it, Page Up returns), NOT the `viewport - 10` of
//    `NSScrollView.pageDown(nil)` (SK7: 90, 190, 390, 323). With `contentMargins(.vertical, 40)` in 200 it reads -40 -> 140 -> 320 -> 140, a step of
//    180: margins are not taken off here (the direct call's 110 takes them off). THE MOVE IS INSTANT: the offset is final at the first sample, 0 ms
//    after the key (SK4b animation), where the direct call animates over about 200 ms (SK10). So the field editor's page path is a different AppKit
//    call from `NSScrollView.pageDown`; the call itself was not identified (not measured, only its numbers).
// 3. SK5. A FOCUSED TEXTEDITOR keeps every key: nothing moves the outer scroller (the editor's own content fits, so it moves nothing itself).
// 4. SK6. TWO SCROLLERS, NOTHING FOCUSED, POINTER OVER THE SECOND: neither moves. Keys are not routed by hover (the `K1u`/`K1v` reading).
// 5. SK7. THE PAGE STEP of NSScrollView.pageDown(nil) on a SwiftUI ScrollView is `viewport - 10` at viewports 100, 200, 400 and 333 (90, 190,
//    390, 323; a second page doubles; pageUp returns), and with `contentMargins(.vertical, 40)` in 200 it is `viewport - 2 * 40 - 10` = 110 (the
//    offsets read -40 -> 70 -> 180). It is the step of the direct call only: no key triggers it (item 1).
// 6. SK8. UNMEASURABLE HEADLESS. Full Keyboard Access is off. A synthetic Tab never moved the first responder off the one `.focusable()` child's
//    proxy (the scroller never appeared as a stop of its own), so the arm gives no evidence that a ScrollView is or is not a Tab stop; the default
//    stands (not focusable by default, `DD-T`).
// 7. SK9. A List's and a Table's NSTableView made first responder: Space and Page Down/Up moved nothing and selected nothing (as `swiftui-table.swift`
//    K3 saw), End and Home scrolled to the last row and back. MetalUI's List and Table keep their keys (`KF-AP`).
// 8. SK10. ANIMATION: AppKit's `pageDown(nil)` is animated (SwiftUI direct: 0 -> 190 over about 200 ms, 5, 16, 80, 190 at 20, 50, 100, 200 ms; the
//    plain AppKit scroll view the same). No key arrives to compare, and `verticalScroller.alphaValue` read 1.00 (style 1, overlay) at every sample, so
//    the indicator flash is unmeasurable. MetalUI's page keys are instant (the caller's decision), a difference from the direct call only.
// 9. SK0, SK11, SK12. UNMEASURABLE: a pure AppKit NSScrollView (the control, SK0) also takes no key through its document view (the window's
//    `noResponder` fires; NSScrollView has no keyDown of its own), so there is no key behaviour at the end, nested, horizontal-only or two-axis to read.
//    The plan's defaults stand for `KF-AO`: claimed at the end, a scroller whose content fits passes the key on, vertical only.
// 10. THE DECISION this reading makes (record 456): SwiftUI has no page-key scrolling of a focused scroller to match, and one measured path: a focused
//    single-line field's Page Up and Page Down page the enclosing scroller, by `viewport - 20`, instantly, with Home, End and Space staying with the
//    field. MetalUI matches exactly that and nothing else (no divergence, `KF-AN`..`KF-AQ`).
//
// WHOLE STDOUT:
//
//   === SK1: nothing focused, one 200x200 ScrollView of 2000 points; offset after each key in order
//   SK1 swiftui fn    responder LogWindow: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   SK1 swiftui plain responder LogWindow: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   === SK0: INSTRUMENT CONTROL, a pure AppKit NSScrollView (document view is first responder) given the same keys
//   SK0 fn    responder KeyDoc: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   SK0 plain responder KeyDoc: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   === SK2: ScrollView{}.focusable() focused
//   SK2 fn    responder KeyViewProxy: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   SK2 plain responder KeyViewProxy: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   === SK3: a focusable child inside the scroller, focused
//   SK3 fn    responder KeyViewProxy: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   SK3 plain responder KeyViewProxy: pageDown=0 pageDown=0 pageUp=0 end=0 home=0 space=0 space=0 shiftSpace=0
//   === SK4: a focused TextField inside; Space types, Home/End, Page Down; offset after each, then the text
//   SK4 fn    responder _SystemTextFieldFieldEditor: space=0 home=0 end=0 pageDown=180 pageUp=0 text=" " caret=1
//   SK4 plain responder _SystemTextFieldFieldEditor: space=0 home=0 end=0 pageDown=180 pageUp=0 text=" " caret=1
//   === SK4b:
//   SK4b viewport 100: initial 0, pageDown 80, again 160, pageUp 80
//   SK4b viewport 200: initial 0, pageDown 180, again 360, pageUp 180
//   SK4b viewport 400: initial 0, pageDown 380, again 760, pageUp 380
//   SK4b viewport 333: initial 0, pageDown 313, again 626, pageUp 313
//   SK4b viewport 200 contentMargins(.vertical, 40): initial -40, pageDown 140, again 320, pageUp 140
//   SK4b animation: 0ms=180 20ms=180 50ms=180 100ms=180 200ms=180 400ms=180
//   === SK5: a focused TextEditor inside
//   SK5 fn    responder PlatformTextView: space=outer 0 editor 0 | home=outer 0 editor 0 | end=outer 0 editor 0 | pageDown=outer 0 editor 0 | pageUp=outer 0 editor 0
//   SK5 plain responder PlatformTextView: space=outer 0 editor 0 | home=outer 0 editor 0 | end=outer 0 editor 0 | pageDown=outer 0 editor 0 | pageUp=outer 0 editor 0
//   === SK6: two scrollers side by side, nothing focused, mouseMoved posted over the second (offsets left,right)
//   SK6 fn    responder LogWindow: pageDown=0,0 end=0,0 space=0,0
//   SK6 plain responder LogWindow: pageDown=0,0 end=0,0 space=0,0
//   === SK3b: the same focused child with onKeyPress(.pageDown/.end/.space) logging: are the keys DELIVERED to the focused SwiftUI view, and does an .ignored key then scroll?
//   SK3b fn    onKeyPress saw ["f72d/64", "f72b/64", "20/0"] outer offset after all 0
//   SK3b plain onKeyPress saw ["f72d/0", "f72b/0", "20/0"] outer offset after all 0
//   === SK2b: ScrollView.focusable() focused, with onKeyPress on the scroller logging delivery, then the page keys and the ARROW keys; offset at the end
//   SK2b fn    responder KeyViewProxy: pageDown=0 space=0 down=0 down=0 end=0 up=0; onKeyPress saw ["f72d", "20", "f701", "f701", "f72b", "f700"]
//   SK2b plain responder KeyViewProxy: pageDown=0 space=0 down=0 down=0 end=0 up=0; onKeyPress saw ["f72d", "20", "f701", "f701", "f72b", "f700"]
//   === SK7: the page step. Direct NSScrollView.pageDown(nil) on a SwiftUI ScrollView (offset from the initial one), the AppKit control by key
//   SK7 viewport 100: initial 0, pageDown(nil) 90 then 180, pageUp(nil) 90; pure AppKit control key pageDown from 0: 0
//   SK7 viewport 200: initial 0, pageDown(nil) 190 then 380, pageUp(nil) 190; pure AppKit control key pageDown from 0: 0
//   SK7 viewport 400: initial 0, pageDown(nil) 390 then 780, pageUp(nil) 390; pure AppKit control key pageDown from 0: 0
//   SK7 viewport 333: initial 0, pageDown(nil) 323 then 646, pageUp(nil) 323; pure AppKit control key pageDown from 0: 0
//   SK7 viewport 200 contentMargins(.vertical, 40): initial -40, pageDown(nil) 70 then 180, pageUp(nil) 70; pure AppKit control key pageDown from 0: 0
//   === SK8: Full Keyboard Access setting and the first responder (class, frame) after Tab x4 over a 200x80 ScrollView, a 20pt focusable child and a TextField
//   SK8 isFullKeyboardAccessEnabled false
//   SK8 responders: KeyViewProxy 0,-14 200x20 -> KeyViewProxy 0,-14 200x20 -> KeyViewProxy 0,-14 200x20 -> KeyViewProxy 0,-14 200x20 -> KeyViewProxy 0,-14 200x20
//   === SK9: a List and a Table, the NSTableView made first responder; offset after each key
//   SK9 list fn    initial 0: space=0 sel -1 pageDown=0 sel -1 pageDown=0 sel -1 pageUp=0 sel -1 end=4692 sel -1 home=0 sel -1
//   SK9 list plain initial 0: space=0 sel -1 pageDown=0 sel -1 pageDown=0 sel -1 pageUp=0 sel -1 end=4692 sel -1 home=0 sel -1
//   SK9 table fn    initial -28: space=-28 sel -1 pageDown=-28 sel -1 pageDown=-28 sel -1 pageUp=-28 sel -1 end=4620 sel -1 home=-28 sel -1
//   SK9 table plain initial -28: space=-28 sel -1 pageDown=-28 sel -1 pageDown=-28 sel -1 pageUp=-28 sel -1 end=4620 sel -1 home=-28 sel -1
//   === SK10: animation of a key page. Pure AppKit control: pageDown key, sampled at 0, 20, 50, 100, 200, 400 ms; scroller alpha. SwiftUI: direct pageDown(nil)
//   SK10 AppKit key:    0ms=0 20ms=0 50ms=0 100ms=0 200ms=0 400ms=0 (the press itself spins 300 ms) scroller alpha 1.00 style 1
//   SK10 AppKit direct: 0ms=0 20ms=2 50ms=27 100ms=98 200ms=190 400ms=190
//   SK10 SwiftUI direct: 0ms=0 20ms=5 50ms=16 100ms=80 200ms=190 400ms=190 scroller alpha 1.00 style 1
//   === SK11: pure AppKit control (SwiftUI routes no key, SK1..SK3): at the end, and a nested inner scroller that fits
//   SK11 end 0, after two more pageDown 0; noResponder log ["keyDown:", "keyUp:", "keyDown:", "keyUp:", "keyDown:", "keyUp:"]
//   SK11 nested (inner 50 in 100, focus in the inner): outer 0 inner 0 noResponder ["keyDown:", "keyUp:"]
//   === SK12: pure AppKit control, a horizontal-only (width 4000) and a two-axis (4000 x 2000) scroller: offsets x,y after each key
//   SK12 horizontal-only: pageDown=0,0 end=0,0 home=0,0 space=0,0
//   SK12 two-axis: pageDown=0,0 end=0,0 home=0,0 space=0,0
//   DONE
import SwiftUI
import AppKit

@MainActor func spin(_ s: Double = 0.25) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
final class LogWindow: NSWindow {
    nonisolated(unsafe) static var noResponder: [String] = []
    override func noResponder(for eventSelector: Selector) { LogWindow.noResponder.append(NSStringFromSelector(eventSelector)) }
}
nonisolated(unsafe) var focusNote = Notification.Name("sk-focus")
@MainActor func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    if let s = view as? NSScrollView { found.append(s) }
    for sub in view.subviews { found += scrollViews(in: sub) }
    return found
}
@MainActor func firstView<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
    if let t = view as? T { return t }
    for sub in view.subviews { if let f = firstView(type, in: sub) { return f } }
    return nil
}
final class KeyDoc: NSView { override var acceptsFirstResponder: Bool { true }; override var isFlipped: Bool { true } }
/// A pure AppKit control: an NSScrollView over a flipped document of `size` whose document view takes first responder, so a key
/// that reaches it travels the responder chain to the NSScrollView's own keyDown.
@MainActor func appKitScroller(size: NSSize, vp: NSSize) -> (LogWindow, NSScrollView) {
    let w = LogWindow(contentRect: NSRect(x: 100, y: 100, width: vp.width, height: vp.height), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let s = NSScrollView(frame: NSRect(origin: .zero, size: vp)); s.hasVerticalScroller = true; s.hasHorizontalScroller = size.width > vp.width
    let d = KeyDoc(frame: NSRect(origin: .zero, size: size)); s.documentView = d
    w.contentView = s; w.makeKeyAndOrderFront(nil); spin(0.4); w.makeFirstResponder(d); spin(0.2)
    return (w, s)
}
let rowsView = VStack(spacing: 0) { ForEach(0..<100, id: \.self) { i in SwiftUI.Color(red: Double(i % 10) / 10, green: 0.5, blue: 0.5).frame(height: 20) } }
enum K: String, CaseIterable { case pageDown, pageUp, home, end, space, shiftSpace, down, up
    var chars: String { switch self { case .pageDown: "\u{F72D}"; case .pageUp: "\u{F72C}"; case .home: "\u{F729}"; case .end: "\u{F72B}"; case .down: "\u{F701}"; case .up: "\u{F700}"; default: " " } }
    var code: UInt16 { switch self { case .pageDown: 121; case .pageUp: 116; case .home: 115; case .end: 119; case .down: 125; case .up: 126; default: 49 } }
    var shift: Bool { self == .shiftSpace }
    var isFn: Bool { self != .space && self != .shiftSpace }
}
@MainActor func press(_ w: NSWindow, _ k: K, fn: Bool, extra: NSEvent.ModifierFlags = []) {
    var flags: NSEvent.ModifierFlags = extra
    if fn && k.isFn { flags.insert(.function) }
    if k.shift { flags.insert(.shift) }
    for t in [NSEvent.EventType.keyDown, .keyUp] {
        if let e = NSEvent.keyEvent(with: t, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: k.chars, charactersIgnoringModifiers: k.chars, isARepeat: false, keyCode: k.code) { w.sendEvent(e) }
    }
    spin(0.3)
}
@MainActor func offs(_ h: NSView, _ i: Int = 0) -> String {
    let s = scrollViews(in: h); guard s.count > i else { return "none" }
    return String(format: "%.0f", s[i].contentView.bounds.origin.y)
}
@MainActor func offx(_ h: NSView, _ i: Int = 0) -> String {
    let s = scrollViews(in: h); guard s.count > i else { return "none" }
    return String(format: "%.0f", s[i].contentView.bounds.origin.x)
}
@MainActor func resp(_ w: NSWindow) -> String { w.firstResponder.map { String(describing: type(of: $0)) } ?? "nil" }
@MainActor func mount<V: View>(_ v: V, width: CGFloat = 200, height: CGFloat = 200) -> (LogWindow, NSHostingView<V>) {
    let h = NSHostingView(rootView: v)
    let w = LogWindow(contentRect: NSRect(x: 100, y: 100, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = h; w.makeKeyAndOrderFront(nil); spin(0.6)
    return (w, h)
}
/// The key sequence of an arm: each key from a fresh state is not possible (a scroller keeps its offset), so the arm reports the
/// offset after each key in order, in one of the two flag forms.
@MainActor func run<V: View>(_ name: String, focus: Bool = false, ak: Bool = false, width: CGFloat = 200, height: CGFloat = 200, _ v: @autoclosure () -> V,
                             seq: [K] = [.pageDown, .pageDown, .pageUp, .end, .home, .space, .space, .shiftSpace]) {
    for fn in [true, false] {
        let (w, h) = mount(v(), width: width, height: height)
        if focus { NotificationCenter.default.post(name: focusNote, object: nil); spin(0.4) }
        if ak, let s = scrollViews(in: h).first { w.makeFirstResponder(s); spin(0.2) }
        var out: [String] = []
        let r0 = resp(w)
        for k in seq { press(w, k, fn: fn); out.append("\(k.rawValue)=\(offs(h))") }
        print("\(name) \(fn ? "fn   " : "plain") responder \(r0): \(out.joined(separator: " "))")
        w.close(); spin(0.1)
    }
}
struct SkRow: Identifiable { let id: Int; static let all = (0..<200).map { SkRow(id: $0) } }
nonisolated(unsafe) var keyLog: [String] = []
struct LoggedFocus: View {
    @FocusState var f: Bool
    var body: some View {
        ScrollView { VStack(spacing: 0) {
            SwiftUI.Color.blue.frame(height: 20).focusable().focused($f)
                .onKeyPress(phases: .down) { p in keyLog.append("\(p.key.character.unicodeScalars.map { String($0.value, radix: 16) }.joined())/\(p.modifiers.rawValue)"); return .ignored }
            rowsView } }
            .onReceive(NotificationCenter.default.publisher(for: focusNote)) { _ in f = true }
    }
}
struct LoggedScroller: View {
    @FocusState var f: Bool
    var body: some View {
        ScrollView { rowsView }.focusable().focused($f)
            .onKeyPress(phases: .down) { p in keyLog.append("\(p.key.character.unicodeScalars.map { String($0.value, radix: 16) }.joined())"); return .ignored }
            .onReceive(NotificationCenter.default.publisher(for: focusNote)) { _ in f = true }
    }
}
struct Focusable: View {
    @FocusState var f: Bool
    let onScroller: Bool
    var body: some View {
        Group {
            if onScroller { ScrollView { rowsView }.focusable().focused($f) }
            else { ScrollView { VStack(spacing: 0) { SwiftUI.Color.blue.frame(height: 20).focusable().focused($f); rowsView } } }
        }.onReceive(NotificationCenter.default.publisher(for: focusNote)) { _ in f = true }
    }
}
struct WithText: View {
    @FocusState var f: Bool
    @State var s = ""
    let editor: Bool
    var body: some View {
        ScrollView { VStack(spacing: 0) {
            if editor { TextEditor(text: $s).frame(height: 40).focused($f) } else { TextField("t", text: $s).frame(height: 20).focused($f) }
            rowsView } }
            .onReceive(NotificationCenter.default.publisher(for: focusNote)) { _ in f = true }
    }
}
@MainActor func probes() {
    NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
    print("=== SK1: nothing focused, one 200x200 ScrollView of 2000 points; offset after each key in order")
    run("SK1 swiftui", ScrollView { rowsView })
    print("=== SK0: INSTRUMENT CONTROL, a pure AppKit NSScrollView (document view is first responder) given the same keys")
    for fn in [true, false] {
        let (w, s) = appKitScroller(size: NSSize(width: 200, height: 2000), vp: NSSize(width: 200, height: 200))
        var out: [String] = []
        for k in [K.pageDown, .pageDown, .pageUp, .end, .home, .space, .space, .shiftSpace] { press(w, k, fn: fn); spin(0.4); out.append("\(k.rawValue)=\(Int(s.contentView.bounds.origin.y))") }
        print("SK0 \(fn ? "fn   " : "plain") responder \(resp(w)): \(out.joined(separator: " "))")
        w.close(); spin(0.1)
    }
    print("=== SK2: ScrollView{}.focusable() focused")
    run("SK2", focus: true, Focusable(onScroller: true))
    print("=== SK3: a focusable child inside the scroller, focused")
    run("SK3", focus: true, Focusable(onScroller: false))
    print("=== SK4: a focused TextField inside; Space types, Home/End, Page Down; offset after each, then the text")
    for fn in [true, false] {
        let (w, h) = mount(WithText(editor: false)); NotificationCenter.default.post(name: focusNote, object: nil); spin(0.5)
        var out: [String] = []
        for k in [K.space, .home, .end, .pageDown, .pageUp] { press(w, k, fn: fn); spin(0.4); out.append("\(k.rawValue)=\(offs(h))") }
        let fe = w.firstResponder as? NSTextView
        print("SK4 \(fn ? "fn   " : "plain") responder \(resp(w)): \(out.joined(separator: " ")) text=\(fe?.string.debugDescription ?? "?") caret=\(fe?.selectedRange.location ?? -1)")
        w.close(); spin(0.1)
    }
    print("=== SK4b: the focused single-line TextField's Page Down/Up step at several viewports, with contentMargins, and its animation (offset sampled 0, 20, 50, 100, 200, 400 ms)")
    for (vp, margin) in [(100, false), (200, false), (400, false), (333, false), (200, true)] {
        let field = WithText(editor: false)
        let (w, h) = mount(Group { if margin { field.contentMargins(.vertical, 40, for: .scrollContent) } else { field } }, width: 200, height: CGFloat(vp))
        NotificationCenter.default.post(name: focusNote, object: nil); spin(0.5)
        let o0 = offs(h)
        press(w, .pageDown, fn: true); spin(0.5); let d1 = offs(h)
        press(w, .pageDown, fn: true); spin(0.5); let d2 = offs(h)
        press(w, .pageUp, fn: true); spin(0.5); let u1 = offs(h)
        print("SK4b viewport \(vp)\(margin ? " contentMargins(.vertical, 40)" : ""): initial \(o0), pageDown \(d1), again \(d2), pageUp \(u1)")
        w.close(); spin(0.1)
    }
    do {
        let (w, h) = mount(WithText(editor: false)); NotificationCenter.default.post(name: focusNote, object: nil); spin(0.5)
        guard let s = scrollViews(in: h).first else { return }
        let t0 = Date()
        if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.function], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: K.pageDown.chars, charactersIgnoringModifiers: K.pageDown.chars, isARepeat: false, keyCode: 121) { w.sendEvent(e) }
        var out: [String] = []
        for ms in [0, 20, 50, 100, 200, 400] {
            while Date().timeIntervalSince(t0) < Double(ms) / 1000 { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
            out.append("\(ms)ms=\(Int(s.contentView.bounds.origin.y))")
        }
        print("SK4b animation: \(out.joined(separator: " "))")
        w.close(); spin(0.1)
    }
    print("=== SK5: a focused TextEditor inside")
    for fn in [true, false] {
        let (w, h) = mount(WithText(editor: true)); NotificationCenter.default.post(name: focusNote, object: nil); spin(0.5)
        var out: [String] = []
        for k in [K.space, .home, .end, .pageDown, .pageUp] { press(w, k, fn: fn); out.append("\(k.rawValue)=outer \(offs(h)) editor \(offs(h, 1))") }
        print("SK5 \(fn ? "fn   " : "plain") responder \(resp(w)): \(out.joined(separator: " | "))")
        w.close(); spin(0.1)
    }
    print("=== SK6: two scrollers side by side, nothing focused, mouseMoved posted over the second (offsets left,right)")
    for fn in [true, false] {
        let (w, h) = mount(HStack(spacing: 0) { ScrollView { rowsView }.frame(width: 100); ScrollView { rowsView }.frame(width: 100) })
        if let e = NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: 150, y: 100), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) { w.sendEvent(e); NSApp.postEvent(e, atStart: true) }
        spin(0.4)
        var out: [String] = []
        for k in [K.pageDown, .end, .space] { press(w, k, fn: fn); out.append("\(k.rawValue)=\(offs(h, 0)),\(offs(h, 1))") }
        print("SK6 \(fn ? "fn   " : "plain") responder \(resp(w)): \(out.joined(separator: " "))")
        w.close(); spin(0.1)
    }
    print("=== SK3b: the same focused child with onKeyPress(.pageDown/.end/.space) logging: are the keys DELIVERED to the focused SwiftUI view, and does an .ignored key then scroll?")
    for fn in [true, false] {
        keyLog = []
        let (w, h) = mount(LoggedFocus()); NotificationCenter.default.post(name: focusNote, object: nil); spin(0.5)
        for k in [K.pageDown, .end, .space] { press(w, k, fn: fn) }
        print("SK3b \(fn ? "fn   " : "plain") onKeyPress saw \(keyLog) outer offset after all \(offs(h))")
        w.close(); spin(0.1)
    }
    print("=== SK2b: ScrollView.focusable() focused, with onKeyPress on the scroller logging delivery, then the page keys and the ARROW keys; offset at the end")
    for fn in [true, false] {
        keyLog = []
        let (w, h) = mount(LoggedScroller()); NotificationCenter.default.post(name: focusNote, object: nil); spin(0.5)
        var out: [String] = []
        for k in [K.pageDown, .space, .down, .down, .end, .up] { press(w, k, fn: fn); out.append("\(k.rawValue)=\(offs(h))") }
        print("SK2b \(fn ? "fn   " : "plain") responder \(resp(w)): \(out.joined(separator: " ")); onKeyPress saw \(keyLog)")
        w.close(); spin(0.1)
    }
    print("=== SK7: the page step. Direct NSScrollView.pageDown(nil) on a SwiftUI ScrollView (offset from the initial one), the AppKit control by key")
    for (vp, margin) in [(100, false), (200, false), (400, false), (333, false), (200, true)] {
        let content = ScrollView { rowsView }
        let (w, h) = mount(Group { if margin { content.contentMargins(.vertical, 40, for: .scrollContent) } else { content } }, width: 200, height: CGFloat(vp))
        guard let s = scrollViews(in: h).first else { print("SK7 viewport \(vp): none"); continue }
        let o0 = offs(h)
        s.pageDown(nil); spin(0.5); let d1 = offs(h)
        s.pageDown(nil); spin(0.5); let d2 = offs(h)
        s.pageUp(nil); spin(0.5); let d3 = offs(h)
        w.close(); spin(0.1)
        let (aw, a) = appKitScroller(size: NSSize(width: 200, height: 2000), vp: NSSize(width: 200, height: CGFloat(vp)))
        press(aw, .pageDown, fn: true); spin(0.5); let k1 = Int(a.contentView.bounds.origin.y)
        aw.close(); spin(0.1)
        print("SK7 viewport \(vp)\(margin ? " contentMargins(.vertical, 40)" : ""): initial \(o0), pageDown(nil) \(d1) then \(d2), pageUp(nil) \(d3); pure AppKit control key pageDown from 0: \(k1)")
    }
    print("=== SK8: Full Keyboard Access setting and the first responder (class, frame) after Tab x4 over a 200x80 ScrollView, a 20pt focusable child and a TextField")
    print("SK8 isFullKeyboardAccessEnabled \(NSApp.isFullKeyboardAccessEnabled)")
    do {
        let (w, _) = mount(VStack(spacing: 0) { ScrollView { rowsView }.frame(height: 80); SwiftUI.Color.blue.frame(height: 20).focusable(); TextField("t", text: .constant("")) })
        func d() -> String { guard let v = w.firstResponder as? NSView else { return resp(w) }; let f = v.convert(v.bounds, to: nil); return "\(type(of: v)) \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" }
        var seen: [String] = [d()]
        for _ in 0..<4 { if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48) { w.sendEvent(e) }; spin(0.3); seen.append(d()) }
        print("SK8 responders: \(seen.joined(separator: " -> "))")
        w.close(); spin(0.1)
    }
    print("=== SK9: a List and a Table, the NSTableView made first responder; offset after each key")
    for (name, fn) in [("list", true), ("list", false), ("table", true), ("table", false)] {
        let (w, h): (LogWindow, NSView)
        if name == "list" { (w, h) = mount(List(0..<200, id: \.self) { Text("row \($0)").frame(height: 20) }) } else { (w, h) = mount(Table(SkRow.all) { TableColumn("n") { (r: SkRow) in Text("\(r.id)") } }) }
        guard let t = firstView(NSTableView.self, in: h), let s = t.enclosingScrollView else { print("SK9 \(name): no table view"); continue }
        w.makeFirstResponder(t); spin(0.2)
        let o0 = Int(s.contentView.bounds.origin.y)
        var out: [String] = []
        for k in [K.space, .pageDown, .pageDown, .pageUp, .end, .home] { press(w, k, fn: fn); spin(0.3); out.append("\(k.rawValue)=\(Int(s.contentView.bounds.origin.y)) sel \(t.selectedRow)") }
        print("SK9 \(name) \(fn ? "fn   " : "plain") initial \(o0): \(out.joined(separator: " "))")
        w.close(); spin(0.1)
    }
    print("=== SK10: animation of a key page. Pure AppKit control: pageDown key, sampled at 0, 20, 50, 100, 200, 400 ms; scroller alpha. SwiftUI: direct pageDown(nil)")
    do {
        let (w, s) = appKitScroller(size: NSSize(width: 200, height: 2000), vp: NSSize(width: 200, height: 200))
        func samples(_ go: () -> Void) -> String {
            s.contentView.scroll(to: .zero); s.reflectScrolledClipView(s.contentView); spin(0.5)
            let t0 = Date(); go(); var out: [String] = []
            for ms in [0, 20, 50, 100, 200, 400] {
                while Date().timeIntervalSince(t0) < Double(ms) / 1000 { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
                out.append("\(ms)ms=\(Int(s.contentView.bounds.origin.y))")
            }
            return out.joined(separator: " ")
        }
        print("SK10 AppKit key:    \(samples { press(w, .pageDown, fn: true) }) (the press itself spins 300 ms) scroller alpha \(String(format: "%.2f", s.verticalScroller?.alphaValue ?? -1)) style \(s.scrollerStyle.rawValue)")
        print("SK10 AppKit direct: \(samples { s.pageDown(nil) })")
        w.close(); spin(0.1)
        let (w2, h2) = mount(ScrollView { rowsView })
        if let s2 = scrollViews(in: h2).first {
            s2.contentView.scroll(to: .zero); spin(0.3)
            let t0 = Date(); s2.pageDown(nil); var out: [String] = []
            for ms in [0, 20, 50, 100, 200, 400] {
                while Date().timeIntervalSince(t0) < Double(ms) / 1000 { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
                out.append("\(ms)ms=\(offs(h2))")
            }
            print("SK10 SwiftUI direct: \(out.joined(separator: " ")) scroller alpha \(String(format: "%.2f", s2.verticalScroller?.alphaValue ?? -1)) style \(s2.scrollerStyle.rawValue)")
        }
        w2.close(); spin(0.1)
    }
    print("=== SK11: pure AppKit control (SwiftUI routes no key, SK1..SK3): at the end, and a nested inner scroller that fits")
    do {
        LogWindow.noResponder = []
        let (w, s) = appKitScroller(size: NSSize(width: 200, height: 2000), vp: NSSize(width: 200, height: 200))
        press(w, .end, fn: true); spin(0.5); let a = Int(s.contentView.bounds.origin.y)
        press(w, .pageDown, fn: true); spin(0.5); press(w, .pageDown, fn: true); spin(0.5)
        print("SK11 end \(a), after two more pageDown \(Int(s.contentView.bounds.origin.y)); noResponder log \(LogWindow.noResponder)")
        w.close(); spin(0.1)
        LogWindow.noResponder = []
        let w2 = LogWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false); w2.isReleasedWhenClosed = false
        let outer = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200)); let od = KeyDoc(frame: NSRect(x: 0, y: 0, width: 200, height: 2000)); outer.documentView = od
        let inner = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100)); let idoc = KeyDoc(frame: NSRect(x: 0, y: 0, width: 200, height: 50)); inner.documentView = idoc; od.addSubview(inner)
        w2.contentView = outer; w2.makeKeyAndOrderFront(nil); spin(0.3); w2.makeFirstResponder(idoc); spin(0.2)
        press(w2, .pageDown, fn: true); spin(0.5)
        print("SK11 nested (inner 50 in 100, focus in the inner): outer \(Int(outer.contentView.bounds.origin.y)) inner \(Int(inner.contentView.bounds.origin.y)) noResponder \(LogWindow.noResponder)")
        w2.close(); spin(0.1)
    }
    print("=== SK12: pure AppKit control, a horizontal-only (width 4000) and a two-axis (4000 x 2000) scroller: offsets x,y after each key")
    for (name, size) in [("horizontal-only", NSSize(width: 4000, height: 200)), ("two-axis", NSSize(width: 4000, height: 2000))] {
        let (w, s) = appKitScroller(size: size, vp: NSSize(width: 200, height: 200))
        var out: [String] = []
        for k in [K.pageDown, .end, .home, .space] { press(w, k, fn: true); spin(0.5); out.append("\(k.rawValue)=\(Int(s.contentView.bounds.origin.x)),\(Int(s.contentView.bounds.origin.y))") }
        print("SK12 \(name): \(out.joined(separator: " "))")
        w.close(); spin(0.1)
    }
    fflush(stdout)
}
let app = NSApplication.shared
MainActor.assumeIsolated { probes() }
print("DONE")
