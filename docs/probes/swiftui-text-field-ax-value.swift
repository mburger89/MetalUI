// SwiftUI probe: what an accessibility client may WRITE into `TextField` (single line and `axis: .vertical`), `SecureField`,
// `TextEditor` and a disabled `TextField`: settability, the bound value, `onChange`/`onSubmit`, the selection and undo
// (ruling `AB-AI`, record 528).
//
// HOW TO RUN (ruling SA-O's compiled form; about 15 seconds; opens one ordered-back window and exits itself; no computer
// use; runs with the screen locked):
//
//   xcrun swiftc docs/probes/swiftui-text-field-ax-value.swift -o /tmp/tfax && /tmp/tfax
//
// THE INSTRUMENT. SwiftUI's text controls on macOS are AppKit views (`NSTextField`, `NSSecureTextField`, `NSTextView`); the
// probe finds them in the hosting view and calls, in process, the calls the accessibility server makes on them for a client:
// `accessibilityIsAttributeSettable:` and `accessibilitySetValue:forAttribute:` for `AXValue`, `AXSelectedText`,
// `AXSelectedTextRange` and `AXFocused`, on the element AppKit publishes (a field's cell, a text view itself).
// LIMIT: not an out-of-process client. One was tried first (`AXUIElement` against the same fixture in a launched .app, the
// client trusted) on a LOCKED screen: the window could not become key and its `AXWindows`/`AXChildren` answered the
// application element again and again, so nothing was found. So `AXIsProcessTrusted` plays no part here, and what the server
// itself adds (nothing is known to) is unmeasured.
//
// RECORDED 2026-12-24, macOS 27.3.1 (26C91), screen locked, two identical runs, stderr empty. The read (`element` is the
// field's cell, or the text view itself; `field editor` the NSTextView editing a focused field):
//
//   * SETTABLE. `AXValue` and `AXFocused` on every enabled field; `AXSelectedText` and `AXSelectedTextRange` on a
//     `TextEditor` always, on a `TextField`/`SecureField` element only while focused (false unfocused). The disabled field:
//     all four false, every write ignored.
//   * TextEditor. A write to `AXValue` (focused or not) reaches the binding, `onChange` once per change, never `onSubmit`;
//     the caret ends after the new text (`{13,0}`, `{15,0}`); it is undoable (`canUndo` true; `undo()` restored the view's
//     text). `AXSelectedText` replaces the selection the same way, the caret after it. A range `{90,9}` past the end was
//     ignored. `a\nb` kept its newline; a number (42) was ignored; never focused, its range read `{11,0}` (the end).
//   * TextField and SecureField, element (cell) writes. UNFOCUSED: `AXValue` changes what is shown (a SecureField reads ""
//     either way) but NOT the binding, no `onChange`. FOCUSED: `AXValue` on the element did nothing; `AXSelectedTextRange`
//     and `AXSelectedText` worked and reached the binding.
//   * TextField and SecureField, field editor writes (focused). `AXValue`, the range and the selected text all reach the
//     binding, `onChange` once, no `onSubmit` (Return afterwards fired it once); the caret after the text; `p\nq` kept its
//     newline in a single-line field; `{90,9}` ignored. So a SecureField is writable, its value unreadable.
//   * NOT MEASURED: which of element and field editor the accessibility server writes for a focused field (the
//     out-of-process client could not run on a locked screen), the notifications posted, and `undo` of a field editor's
//     write through ⌘Z (the direct `undoManager.undo()` here did not tell the binding).
import AppKit
import SwiftUI

setvbuf(stdout, nil, _IOLBF, 0)
let ids = ["single", "vertical", "secure", "editor", "disabled"]

@MainActor final class Model: ObservableObject {
    @Published var values: [String: String] = Dictionary(uniqueKeysWithValues: ids.map { ($0, "hello world") })
    var changes: [String: Int] = [:]
    var submits: [String: Int] = [:]
    var sets: [String: Int] = [:]
    func binding(_ id: String) -> Binding<String> {
        Binding(get: { self.values[id] ?? "" }, set: { self.sets[id, default: 0] += 1; self.values[id] = $0 })
    }
}

struct Fixture: View {
    @ObservedObject var model: Model
    func watched<V: View>(_ id: String, _ view: V) -> some View {
        view.frame(width: 260)
            .onChange(of: model.values[id]) { model.changes[id, default: 0] += 1 }
            .onSubmit { model.submits[id, default: 0] += 1 }
    }
    var body: some View {
        VStack(spacing: 10) {
            watched("single", TextField("s", text: model.binding("single")))
            watched("vertical", TextField("v", text: model.binding("vertical"), axis: .vertical))
            watched("secure", SecureField("p", text: model.binding("secure")))
            watched("editor", TextEditor(text: model.binding("editor")).frame(height: 60))
            watched("disabled", TextField("d", text: model.binding("disabled")).disabled(true))
        }.padding().frame(width: 320, height: 300)
    }
}

@MainActor func textViews(_ v: NSView, _ out: inout [NSView]) {
    if v is NSTextField || v is NSTextView { out.append(v); return }
    for c in v.subviews { textViews(c, &out) }
}

@MainActor func run() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let model = Model()
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 320, height: 300),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: Fixture(model: model))
    window.contentView = host
    window.orderBack(nil)
    func pump(_ n: Int = 15) { for _ in 0..<n { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) } }
    pump(40)
    var found: [NSView] = []
    textViews(host, &found)
    // Top to bottom, the fixture's order.
    found.sort { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(found.count) text views")
    guard found.count == ids.count else { print(found.map { "\(type(of: $0))" }); return }
    for (id, view) in zip(ids, found) {
        let element: NSObject = (view as? NSTextField)?.cell ?? view
        func attribute(_ a: NSAccessibility.Attribute) -> String {
            guard let v = element.accessibilityAttributeValue(a) else { return "-" }
            if let s = v as? String { return String(reflecting: s) }
            if let s = v as? NSAttributedString { return String(reflecting: s.string) }
            if let r = (v as? NSValue)?.rangeValue, a == .selectedTextRange { return "{\(r.location),\(r.length)}" }
            return "\(v)"
        }
        func settable(_ a: NSAccessibility.Attribute) -> Bool { element.accessibilityIsAttributeSettable(a) }
        func set(_ a: NSAccessibility.Attribute, _ v: Any) {
            element.accessibilitySetValue(v, forAttribute: a)
            pump()
        }
        func focused() -> Bool {
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                return (editor.delegate as AnyObject?) === view
            }
            return window.firstResponder === view
        }
        func state(_ label: String) {
            let undo = window.firstResponder?.undoManager
            print("  \(label): AXValue=\(attribute(.value)) range=\(attribute(.selectedTextRange)) selected=\(attribute(.selectedText))"
                  + " focused=\(focused()) | binding=\(String(reflecting: model.values[id] ?? "")) sets=\(model.sets[id] ?? 0)"
                  + " onChange=\(model.changes[id] ?? 0) onSubmit=\(model.submits[id] ?? 0) canUndo=\(undo?.canUndo ?? false)")
        }
        print("--- \(id): \(type(of: view)) role=\(attribute(.role)) subrole=\(attribute(.subrole)) enabled=\(attribute(.enabled))")
        print("  settable: AXValue=\(settable(.value)) AXSelectedText=\(settable(.selectedText))"
              + " AXSelectedTextRange=\(settable(.selectedTextRange)) AXFocused=\(settable(.focused))")
        state("initial")
        if settable(.value) { set(.value, "unfocused write"); state("unfocused AXValue=\"unfocused write\"") }
        else { set(.value, "unfocused write"); state("unfocused AXValue write though not settable") }
        set(.focused, true); state("set AXFocused=true on the element")
        if !focused(), settable(.value) { window.makeFirstResponder(view); pump() }   // the element's AXFocused did not take it
        state("focused")
        print("  settable while focused: AXValue=\(settable(.value)) AXSelectedText=\(settable(.selectedText))"
              + " AXSelectedTextRange=\(settable(.selectedTextRange))")
        set(.selectedTextRange, NSValue(range: NSRange(location: 2, length: 3))); state("set range {2,3}")
        set(.value, "focused write"); state("set AXValue=\"focused write\"")
        if let undo = window.firstResponder?.undoManager, undo.canUndo { undo.undo(); pump(); state("after undo") }
        set(.selectedTextRange, NSValue(range: NSRange(location: 1, length: 3))); state("set range {1,3}")
        set(.selectedText, "XY"); state("set AXSelectedText=\"XY\"")
        if let undo = window.firstResponder?.undoManager, undo.canUndo { undo.undo(); pump(); state("after undo") }
        set(.value, "a\nb"); state("set AXValue=\"a\\nb\"")
        set(.value, 42 as NSNumber); state("set AXValue=42 (a number)")
        set(.value, ""); state("set AXValue=\"\"")
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor, focused() {
            // The field editor is what answers while the field is focused: the same writes on it.
            print("  field editor settable: AXValue=\(editor.accessibilityIsAttributeSettable(.value))"
                  + " AXSelectedText=\(editor.accessibilityIsAttributeSettable(.selectedText))"
                  + " AXSelectedTextRange=\(editor.accessibilityIsAttributeSettable(.selectedTextRange))")
            editor.accessibilitySetValue("editor write", forAttribute: .value); pump(); state("field editor AXValue=\"editor write\"")
            editor.accessibilitySetValue(NSValue(range: NSRange(location: 1, length: 3)), forAttribute: .selectedTextRange); pump()
            editor.accessibilitySetValue("XY", forAttribute: .selectedText); pump(); state("field editor range {1,3}, AXSelectedText=\"XY\"")
            if let undo = editor.undoManager, undo.canUndo { undo.undo(); pump(); state("after undo") }
            editor.accessibilitySetValue(NSValue(range: NSRange(location: 90, length: 9)), forAttribute: .selectedTextRange); pump()
            state("field editor range {90,9}")
            editor.accessibilitySetValue("p\nq", forAttribute: .value); pump(); state("field editor AXValue=\"p\\nq\"")
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:))); pump(); state("after Return")
        }
        if view is NSTextView {
            set(.selectedTextRange, NSValue(range: NSRange(location: 90, length: 9))); state("set range {90,9}")
        }
        set(.value, "again"); set(.value, "again"); state("set AXValue=\"again\" twice")
        window.makeFirstResponder(nil); pump(); state("after resigning")
    }
    window.orderOut(nil)
}
MainActor.assumeIsolated { run() }
