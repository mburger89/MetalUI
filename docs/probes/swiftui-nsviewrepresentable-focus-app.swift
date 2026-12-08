// SwiftUI probe APP (self-driving; synthesised events go to THIS app's own window only, never to another app):
// focus and key equivalents for an `NSViewRepresentable`. Native view hosting stage 4, ruling `NV-H`
// (design: docs/superpowers/specs/2026-12-07-native-view-hosting-design.md, sections 4.6 and 7; record 493).
// Arms run here: R8 focus and Tab (a `TextField`, a representable `NSTextField`, a representable focusable plain view and a
// `TextField`; clicks and Tab / Shift-Tab posted as events into the probe's own key window with `NSWindow.sendEvent`),
// R9 key equivalents (an `NSTextView` representable first responder; a `Button` `.keyboardShortcut`, an ancestor `onKeyPress`).
// NOT measurable here (human check `NVH`): Full Keyboard Access on and off (a system setting this probe must not change),
// Tab in and out of a real web page, IME in the page, and anything that needs a real keyboard rather than a posted event.
//
// BUILD AND RUN (a window opens for about 20 seconds, one per arm, and the app quits by itself; needs to become the key window,
// the output says `key=true`):
//   xcrun swiftc -parse-as-library docs/probes/swiftui-nsviewrepresentable-focus-app.swift -o <dir>/nvfocus && <dir>/nvfocus
// Output is "<arm>.<n> <event>", one per line on stdout.
//
// RECORDED OUTPUT (macOS 27.2, arm64, key window; two runs, diff empty):
// --- R8
// R8.01 key=true initial firstResponder=window focus=nil
// R8.02 textFields top to bottom: swA,rep,swB
// R8.03 plain canBecomeKeyView=true
// R8.04 focus state -> swA
// R8.05 click swA: firstResponder=fieldEditor(swA) focus=swA
// R8.06 focus state -> rep
// R8.07 Tab 1: firstResponder=fieldEditor(rep) focus=rep
// R8.08 plain becomeFirstResponder direction=next
// R8.09 focus state -> plain
// R8.10 Tab 2: firstResponder=FocusLogView(plain) focus=plain
// R8.11 plain keyDown tab
// R8.12 plain resignFirstResponder direction=next
// R8.13 focus state -> swB
// R8.14 Tab 3: firstResponder=fieldEditor(swB) focus=swB
// R8.15 focus state -> swA
// R8.16 Tab 4: firstResponder=fieldEditor(swA) focus=swA
// R8.17 focus state -> rep
// R8.18 Tab 5: firstResponder=fieldEditor(rep) focus=rep
// R8.19 focus state -> swA
// R8.20 Shift-Tab 1: firstResponder=fieldEditor(swA) focus=swA
// R8.21 focus state -> swB
// R8.22 Shift-Tab 2: firstResponder=fieldEditor(swB) focus=swB
// R8.23 plain becomeFirstResponder direction=previous
// R8.24 focus state -> plain
// R8.25 Shift-Tab 3: firstResponder=FocusLogView(plain) focus=plain
// R8.26 plain keyDown other
// R8.27 plain resignFirstResponder direction=previous
// R8.28 focus state -> rep
// R8.29 Shift-Tab 4: firstResponder=fieldEditor(rep) focus=rep
// R8.30 focus state -> swA
// R8.31 Shift-Tab 5: firstResponder=fieldEditor(swA) focus=swA
// R8.32 focus state -> rep
// R8.33 click rep: firstResponder=fieldEditor(rep) focus=rep
// R8.34 focus state -> swB
// R8.35 click swB: firstResponder=fieldEditor(swB) focus=swB
// R8.36 rep field editor active after the click on swB: false
// R8.37 plain becomeFirstResponder direction=direct
// R8.38 focus state -> plain
// R8.39 click plain: firstResponder=FocusLogView(plain) focus=plain
// R8.40 plain resignFirstResponder direction=direct
// R8.41 focus state -> rep
// R8.42 focus = .rep: firstResponder=fieldEditor(rep) focus=rep
// R8.43 focus state -> swA
// R8.44 focus = .swA: firstResponder=fieldEditor(swA) focus=swA
// R8.45 plain becomeFirstResponder direction=direct
// R8.46 focus state -> plain
// R8.47 focus = .plain: firstResponder=FocusLogView(plain) focus=plain
// R8.48 plain resignFirstResponder direction=direct
// R8.49 focus state -> nil
// R8.50 focus = nil: firstResponder=window focus=nil
// --- R9
// R9.01 key=true native text view is first responder: true
// R9.02 setup: button.cmdK=0 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=11 firstResponder=textView(tv)
// R9.03 plain z into the native text view: button.cmdK=0 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=1 ancestor.handledQ=0 tv.keyDown=1 tv.performKeyEquivalent=0 selected=0 text=12 firstResponder=textView(tv)
// R9.04 plain x (a Button shortcut with no modifier exists): button.cmdK=0 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=1 ancestor.handledQ=0 tv.keyDown=1 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=textView(tv)
// R9.05 plain q (the ancestor onKeyPress returns .handled for q): button.cmdK=0 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=1 ancestor.handledQ=1 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=textView(tv)
// R9.06 cmd-K (a Button shortcut only): button.cmdK=1 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=textView(tv)
// R9.07 cmd-A (Button shortcut and the text view's selectAll): button.cmdK=0 button.cmdA=1 button.cmdC=0 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=textView(tv)
// R9.08 cmd-C (Button shortcut and the text view's copy): button.cmdK=0 button.cmdA=0 button.cmdC=1 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=textView(tv)
// R9.09 control: a SwiftUI TextField is first responder: fieldEditor(sw)
// R9.10 control plain z: button.cmdK=0 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=1 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=fieldEditor(z)
// R9.11 control cmd-K: button.cmdK=1 button.cmdA=0 button.cmdC=0 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=fieldEditor(z)
// R9.12 control cmd-A: button.cmdK=0 button.cmdA=1 button.cmdC=0 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=fieldEditor(z)
// R9.13 control cmd-C: button.cmdK=0 button.cmdA=0 button.cmdC=1 button.x=0 ancestor.onKeyPress=0 ancestor.handledQ=0 tv.keyDown=0 tv.performKeyEquivalent=0 selected=0 text=13 firstResponder=fieldEditor(z)
//
// READING IT.
//  R8 One key loop: Tab went swA, rep (a representable NSTextField), plain (a representable focusable NSView), swB, then wrapped
//     to swA; Shift-Tab is the reverse. `.focused($focus, equals:)` on a representable follows the native first responder on a
//     click, on Tab and on Shift-Tab, and a `focus = value` write makes the native view first responder (a click on a SwiftUI
//     field resigned the representable; `focus = nil` left the window itself first responder). A focusable plain view sees
//     `window.keyViewSelectionDirection` as `next` on Tab in, `previous` on Shift-Tab in, `direct` on a click and on a
//     `@FocusState` write; leaving by Tab resigns it with `next` or `previous`, leaving by click or write with `direct`.
//  R9 With a native NSTextView first responder: a Button `.keyboardShortcut` with a command key fired (cmd-K, cmd-A, cmd-C), and
//     **won over the text view's own select-all and copy** (selection 0, the view's performKeyEquivalent never called), exactly
//     as with a SwiftUI TextField; a plain key reached the text view **and** the ancestor `onKeyPress` (which saw it first:
//     returning `.handled` for q kept it from the text view); a Button shortcut with no modifier did not fire. The design's
//     "native responder first, then shortcuts" is the opposite of SwiftUI: follow SwiftUI.
//
// FINDINGS: see the record (docs/record/493-native-view-hosting-focus.md) and `NV-H`.
import SwiftUI
import AppKit

// MARK: - Logging

@MainActor enum Log {
    static var seq = 0
    static var arm = ""
    static func begin(_ name: String) { arm = name; seq = 0; print("--- \(name)") }
    static func p(_ text: String) {
        seq += 1
        print("\(arm).\(seq < 10 ? "0" : "")\(seq) \(text)")
    }
}

@MainActor enum Counts {
    static var values: [String: Int] = [:]
    static func bump(_ key: String) { values[key, default: 0] += 1 }
    static func take(_ key: String) -> Int { let v = values[key, default: 0]; values[key] = 0; return v }
}

func dirName(_ d: NSWindow.SelectionDirection) -> String {
    switch d {
    case .directSelection: return "direct"
    case .selectingNext: return "next"
    case .selectingPrevious: return "previous"
    @unknown default: return "?"
    }
}

/// A plain focusable view that logs the selection direction it was entered or left with.
final class FocusLogView: NSView {
    let name: String
    init(tag: String) { name = tag; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 100, height: 24) }
    override func becomeFirstResponder() -> Bool {
        let d = window.map { dirName($0.keyViewSelectionDirection) } ?? "nowindow"
        MainActor.assumeIsolated { Log.p("\(name) becomeFirstResponder direction=\(d)") }
        return true
    }
    override func resignFirstResponder() -> Bool {
        let d = window.map { dirName($0.keyViewSelectionDirection) } ?? "nowindow"
        MainActor.assumeIsolated { Log.p("\(name) resignFirstResponder direction=\(d)") }
        return true
    }
    override func keyDown(with event: NSEvent) {
        MainActor.assumeIsolated { Log.p("\(name) keyDown \(event.charactersIgnoringModifiers == "\t" ? "tab" : "other")") }
        super.keyDown(with: event)
    }
    override func draw(_ dirtyRect: NSRect) { NSColor.systemOrange.setFill(); dirtyRect.fill() }
}

struct FieldRep: NSViewRepresentable {
    var tag: String
    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: tag)
        f.identifier = NSUserInterfaceItemIdentifier(tag)
        return f
    }
    func updateNSView(_ v: NSTextField, context: Context) {}
}

struct PlainRep: NSViewRepresentable {
    var tag: String
    func makeNSView(context: Context) -> FocusLogView { FocusLogView(tag: tag) }
    func updateNSView(_ v: FocusLogView, context: Context) {}
}

final class KeyLogTextView: NSTextView {
    override func keyDown(with event: NSEvent) {
        MainActor.assumeIsolated { Counts.bump("tv.keyDown") }
        super.keyDown(with: event)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        MainActor.assumeIsolated { Counts.bump("tv.performKeyEquivalent") }
        return super.performKeyEquivalent(with: event)
    }
}

struct TextViewRep: NSViewRepresentable {
    func makeNSView(context: Context) -> KeyLogTextView {
        let v = KeyLogTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
        v.string = "native text"
        v.isEditable = true
        v.isSelectable = true
        v.identifier = NSUserInterfaceItemIdentifier("tv")
        return v
    }
    func updateNSView(_ v: KeyLogTextView, context: Context) {}
}

// MARK: - Views

enum F: Hashable { case swA, rep, plain, swB }

@MainActor final class Driver: ObservableObject {
    @Published var request: F?
    @Published var current: F?
    @Published var swA = "swA"
    @Published var swB = "swB"
}

struct R8Root: View {
    @ObservedObject var d: Driver
    @FocusState private var focus: F?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("a", text: $d.swA).focused($focus, equals: .swA).frame(width: 200)
            FieldRep(tag: "rep").focused($focus, equals: .rep).frame(width: 200, height: 24)
            PlainRep(tag: "plain").focused($focus, equals: .plain).frame(width: 100, height: 24)
            TextField("b", text: $d.swB).focused($focus, equals: .swB).frame(width: 200)
        }
        .padding(20).frame(width: 300, height: 200)
        .onChange(of: focus) { _, new in d.current = new; Log.p("focus state -> \(new.map { "\($0)" } ?? "nil")") }
        .onChange(of: d.request) { _, new in focus = new }
    }
}

struct R9Root: View {
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("r9")
            TextViewRep().frame(width: 200, height: 60)
            TextField("sw", text: .constant("sw")).focused($focus).frame(width: 200)
            Button("k") { Counts.bump("button.cmdK") }.keyboardShortcut("k", modifiers: .command)
            Button("a") { Counts.bump("button.cmdA") }.keyboardShortcut("a", modifiers: .command)
            Button("c") { Counts.bump("button.cmdC") }.keyboardShortcut("c", modifiers: .command)
            Button("x") { Counts.bump("button.x") }.keyboardShortcut("x", modifiers: [])
        }
        .padding(20).frame(width: 300, height: 300)
        .onKeyPress { press in
            Counts.bump("ancestor.onKeyPress")
            if press.characters == "q" { Counts.bump("ancestor.handledQ"); return .handled }   // consumes q
            return .ignored
        }
    }
}

// MARK: - Window and events

@MainActor func makeWindow(_ view: AnyView) -> NSWindow {
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled, .closable],
                     backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: view)
    w.setFrameTopLeftPoint(NSPoint(x: 20, y: NSScreen.main!.frame.height - 40))
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    return w
}

@MainActor func settle(_ ms: UInt64 = 200) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

@MainActor func describe(_ w: NSWindow) -> String {
    guard let fr = w.firstResponder else { return "nil" }
    if fr === w { return "window" }
    if let tv = fr as? NSTextView {
        if tv.isFieldEditor { return "fieldEditor(\(tv.string))" }
        return "textView(\(tv.identifier?.rawValue ?? tv.string))"
    }
    if let v = fr as? FocusLogView { return "FocusLogView(\(v.name))" }
    return "\(type(of: fr))"
}

@MainActor func key(_ w: NSWindow, _ chars: String, code: UInt16, flags: NSEvent.ModifierFlags = []) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        guard let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                       context: nil, characters: chars, charactersIgnoringModifiers: chars.lowercased(),
                                       isARepeat: false, keyCode: code) else { continue }
        NSApp.sendEvent(e)   // the application, not the window: key equivalents are offered by NSApplication.sendEvent
    }
}

@MainActor func tab(_ w: NSWindow) { key(w, "\t", code: 48) }
@MainActor func shiftTab(_ w: NSWindow) { key(w, "\u{19}", code: 48, flags: .shift) }

/// A click at `point` (window coordinates, bottom-left origin, as AppKit's events use).
@MainActor func click(_ w: NSWindow, _ point: NSPoint) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
        w.sendEvent(e)
    }
}

/// The centre of `view` in `w`'s coordinates.
@MainActor func centre(_ view: NSView) -> NSPoint {
    view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
}

/// All subviews of `root` that are an `NSTextField` (SwiftUI's `TextField`s and the representable).
@MainActor func textFields(_ root: NSView) -> [NSTextField] {
    var out: [NSTextField] = []
    func walk(_ v: NSView) { if let f = v as? NSTextField { out.append(f) }; v.subviews.forEach(walk) }
    walk(root)
    return out.sorted { centre($0).y > centre($1).y }   // top to bottom
}

@MainActor func find<T: NSView>(_ root: NSView, _ type: T.Type) -> T? {
    if let v = root as? T { return v }
    for s in root.subviews { if let v = find(s, type) { return v } }
    return nil
}

// MARK: - Arms

@MainActor func armR8() async {
    Log.begin("R8")
    let d = Driver()
    let w = makeWindow(AnyView(R8Root(d: d)))
    await settle(500)
    Log.p("key=\(w.isKeyWindow) initial firstResponder=\(describe(w)) focus=\(d.current.map { "\($0)" } ?? "nil")")
    guard let root = w.contentView else { return }
    let fields = textFields(root)
    Log.p("textFields top to bottom: \(fields.map { $0.identifier?.rawValue ?? $0.stringValue }.joined(separator: ","))")
    let plain = find(root, FocusLogView.self)
    Log.p("plain canBecomeKeyView=\(plain?.canBecomeKeyView ?? false)")

    func step(_ label: String) async {
        await settle(150)
        Log.p("\(label): firstResponder=\(describe(w)) focus=\(d.current.map { "\($0)" } ?? "nil")")
    }
    // Click the first SwiftUI field, then Tab forward through everything and out, then back with Shift-Tab.
    if let a = fields.first { click(w, centre(a)); await step("click swA") }
    for i in 1...5 { tab(w); await step("Tab \(i)") }
    for i in 1...5 { shiftTab(w); await step("Shift-Tab \(i)") }
    // A click into the representable field: does @FocusState follow?
    if let rep = fields.first(where: { $0.identifier?.rawValue == "rep" }) {
        click(w, centre(rep)); await step("click rep")
    }
    // A click on a SwiftUI field: does the representable resign?
    if let b = fields.last { click(w, centre(b)); await step("click swB") }
    if let rep = fields.first(where: { $0.identifier?.rawValue == "rep" }) {
        Log.p("rep field editor active after the click on swB: \(rep.currentEditor() != nil)")
    }
    // A click on the plain focusable view.
    if let plain { click(w, centre(plain)); await step("click plain") }
    // A @FocusState write.
    d.request = .rep; await step("focus = .rep")
    d.request = .swA; await step("focus = .swA")
    d.request = .plain; await step("focus = .plain")
    d.request = nil; await step("focus = nil")
    await release(w)
}

@MainActor func armR9() async {
    Log.begin("R9")
    let w = makeWindow(AnyView(R9Root()))
    await settle(500)
    guard let root = w.contentView, let tv = find(root, KeyLogTextView.self) else { Log.p("no text view"); return }
    func report(_ label: String) async {
        await settle(150)
        let keys = ["button.cmdK", "button.cmdA", "button.cmdC", "button.x", "ancestor.onKeyPress", "ancestor.handledQ", "tv.keyDown",
                    "tv.performKeyEquivalent"]
        Log.p("\(label): " + keys.map { "\($0)=\(Counts.take($0))" }.joined(separator: " ")
              + " selected=\(tv.selectedRange().length) text=\(tv.string.count) firstResponder=\(describe(w))")
    }
    _ = w.makeFirstResponder(tv)
    Log.p("key=\(w.isKeyWindow) native text view is first responder: \(w.firstResponder === tv)")
    _ = await report("setup")
    key(w, "z", code: 6); await report("plain z into the native text view")
    key(w, "x", code: 7); await report("plain x (a Button shortcut with no modifier exists)")
    key(w, "q", code: 12); await report("plain q (the ancestor onKeyPress returns .handled for q)")
    key(w, "k", code: 40, flags: .command); await report("cmd-K (a Button shortcut only)")
    key(w, "a", code: 0, flags: .command); await report("cmd-A (Button shortcut and the text view's selectAll)")
    tv.setSelectedRange(NSRange(location: 0, length: 0))
    key(w, "c", code: 8, flags: .command); await report("cmd-C (Button shortcut and the text view's copy)")
    // Control: the same keys with a SwiftUI TextField focused.
    if let field = textFields(root).first { _ = w.makeFirstResponder(field); await settle() }
    Log.p("control: a SwiftUI TextField is first responder: \(describe(w))")
    key(w, "z", code: 6); await report("control plain z")
    key(w, "k", code: 40, flags: .command); await report("control cmd-K")
    key(w, "a", code: 0, flags: .command); await report("control cmd-A")
    key(w, "c", code: 8, flags: .command); await report("control cmd-C")
    await release(w)
}

@MainActor func release(_ w: NSWindow) async {
    w.close(); await settle(150)
    w.contentView = nil; await settle(150)
}

// MARK: - Main

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        Task { @MainActor in
            await armR8()
            await armR9()
            NSApp.terminate(nil)
        }
    }
}

@main struct Probe {
    static func main() {
        let app = NSApplication.shared
        let d = Delegate()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
