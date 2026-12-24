import Testing
import Foundation
import Metal
import MetalUICodeBuffer
import MetalUICore
import MetalUIPlatform
import MetalUITestSupport
#if canImport(AppKit)
import AppKit
@testable import MetalUIAppKit
#endif
@testable import MetalUI

// An accessibility client writes an editable field's text (ruling `AB-AI`, record 528; Bismuth's message box, a vertical
// `TextField`, reported a successful `AXValue` write that changed nothing). SwiftUI's probe
// (`docs/probes/swiftui-text-field-ax-value.swift`): a focused `TextField`/`SecureField` and a `TextEditor` take the write
// into the binding, the caret ends after the text, `onSubmit` does not run, a disabled field offers nothing, and the
// selection is settable where the field has one.

private typealias Request = MetalUIPlatform.AccessibilityRequest

private func key(_ c: String, _ mods: Modifiers = []) -> InputEvent {
    .keyDown(KeyEvent(charactersIgnoringModifiers: c, characters: c, modifiers: mods, timestamp: 0))
}

enum WriteField: CaseIterable { case single, vertical, secure, editor }

@MainActor private final class Model {
    var text = "hello world"
    var writes: [String] = []
    var changes: [String] = []
    var submits = 0
    var disabled = false
    var selection: Any?
}

@MainActor private func binding(_ model: Model) -> Binding<String> {
    Binding(get: { model.text }, set: { model.writes.append($0); model.text = $0 })
}

/// A window over one field of `kind`, a button and a text beside it.
@MainActor private func open(_ kind: WriteField, _ model: Model) throws -> (Window, FakePlatformWindow) {
    try controlWindow(size: 300) {
        VStack {
            switch kind {
            case .single:
                TextField("t", text: binding(model)).onSubmit { model.submits += 1 }.disabled(model.disabled)
            case .vertical:
                TextField("t", text: binding(model), axis: .vertical).onSubmit { model.submits += 1 }
                    .disabled(model.disabled)
            case .secure:
                SecureField("t", text: binding(model)).onSubmit { model.submits += 1 }.disabled(model.disabled)
            case .editor:
                TextEditor("t", text: binding(model)).frame(height: 80).disabled(model.disabled)
            }
            Button("B") {}
            Text("plain")
        }
    }
}

@MainActor private func node(_ tree: AccessibilityTree, _ label: String) throws
    -> (id: AccessibilityNodeID, node: AccessibilityNode) {
    let found = tree.nodes.filter { $0.value.label == label || $0.value.value == label }
    let first = try #require(found.first, "no node \(label)")
    try #require(found.count == 1, "\(found.count) nodes \(label)")
    return (first.key, first.value)
}

@MainActor private func latest(_ window: Window, _ platform: FakePlatformWindow) throws -> AccessibilityTree {
    controlRedraw(window)
    return try #require(platform.publishedAccessibilityTrees.last)
}

@MainActor private func focusField(_ window: Window, _ platform: FakePlatformWindow) throws -> AccessibilityNodeID {
    let tree = try controlTree(window, platform)
    let id = try node(tree, "t").id
    try #require(platform.simulateAccessibilityRequest(.focus(id)))
    controlRedraw(window)
    return id
}

@MainActor private func state(_ window: Window, _ id: AccessibilityNodeID) throws -> TextEditState {
    window.editState(try #require(id.base as? GlobalElementID))
}

/// **The bug.** A write reaches the binding, the published value and `onChange`, never `onSubmit`, without focusing the
/// field, on every editable field. A single-line field keeps one line, a multi-line one keeps its breaks. **Mutations:**
/// the handler returns without `applyEdit`; `.setText` not advertised by the builder; `onSubmit` called.
@MainActor
@Test(arguments: WriteField.allCases)
func aWrittenValueReachesTheBinding(_ kind: WriteField) throws {
    let model = Model()
    let (window, platform) = try open(kind, model)
    let tree = try controlTree(window, platform)
    let field = try node(tree, "t")
    #expect(field.node.actions.contains(.setText), "\(kind)")
    #expect(platform.simulateAccessibilityRequest(.setText(field.id, "from a\nclient")))
    let expected = kind == .single || kind == .secure ? "from a client" : "from a\nclient"
    #expect(model.text == expected && model.writes == [expected], "\(kind): \(model.writes)")
    #expect(model.submits == 0)
    let after = try latest(window, platform)
    let value = try node(after, "t").node.value
    #expect(value == (kind == .secure ? String(repeating: "•", count: expected.count) : expected), "\(kind): \(String(describing: value))")
    #expect(window.focusedElement == nil, "a write does not move the focus")
    withExtendedLifetime(window) {}
}

/// The caret ends after the written text (probe: `{13,0}` after "focused write") and a `TextEditor` publishes it; a
/// focused field publishes its selection, an unfocused `TextField` none. **Mutations:** the state not stored; the
/// selection published for an unfocused field.
@MainActor
@Test(arguments: WriteField.allCases)
func aWriteLeavesTheCaretAtTheEnd(_ kind: WriteField) throws {
    let model = Model()
    let (window, platform) = try open(kind, model)
    let tree = try controlTree(window, platform)
    let unfocused = try node(tree, "t")
    #expect((unfocused.node.textSelection != nil) == (kind == .editor), "\(kind): an unfocused selection")
    let id = try focusField(window, platform)
    #expect(platform.simulateAccessibilityRequest(.setText(id, "abc")))
    let after = try latest(window, platform)
    #expect(try node(after, "t").node.textSelection == AccessibilityTextSelection(range: 3..<3), "\(kind)")
    #expect(try state(window, id).selection == 3..<3)
    withExtendedLifetime(window) {}
}

/// One write is one undo group of its own, apart from typing before and after it, and undo restores the binding (SwiftUI's
/// write is undoable, probe). A write of the same text records none. **Mutations:** the write recorded as typing; a
/// same-text write recorded.
@MainActor
@Test(arguments: [WriteField.single, .vertical, .editor])
func aWriteIsItsOwnUndoStep(_ kind: WriteField) throws {
    let model = Model()
    model.text = ""
    let (window, platform) = try open(kind, model)
    let id = try focusField(window, platform)
    platform.simulateInput(.textInput("a"))
    controlRedraw(window)
    #expect(platform.simulateAccessibilityRequest(.setText(id, "b")))
    controlRedraw(window)
    #expect(platform.simulateAccessibilityRequest(.setText(id, "b")))
    controlRedraw(window)
    platform.simulateInput(.textInput("c"))
    controlRedraw(window)
    #expect(model.text == "bc", "\(kind): \(model.writes)")
    var seen: [String] = []
    for _ in 0..<3 {
        platform.simulateInput(key("z", [.command]))
        controlRedraw(window)
        seen.append(model.text)
    }
    #expect(seen == ["b", "a", ""], "\(kind): \(seen)")
    withExtendedLifetime(window) {}
}

/// An input method's marked text ends with a write, and typing afterwards follows the written text.
@MainActor
@Test func aWriteEndsAComposition() throws {
    let model = Model()
    let (window, platform) = try open(.vertical, model)
    let id = try focusField(window, platform)
    platform.simulateInput(.textComposition(TextComposition(text: "に", selection: 1..<1)))
    controlRedraw(window)
    #expect(platform.simulateAccessibilityRequest(.setText(id, "done")))
    #expect(try state(window, id).composition.text.isEmpty)
    platform.simulateInput(.textInput("!"))
    #expect(model.text == "done!", "\(model.text)")
    withExtendedLifetime(window) {}
}

/// A secure field's write reaches the binding and keeps no undo copy of the text outside focused editing (`SCF-I`).
/// **Mutation:** the unfocused history not dropped.
@MainActor
@Test func anUnfocusedSecureWriteKeepsNoHistory() throws {
    let model = Model()
    let (window, platform) = try open(.secure, model)
    let tree = try controlTree(window, platform)
    let field = try node(tree, "t")
    #expect(platform.simulateAccessibilityRequest(.setText(field.id, "secret")))
    let id = try #require(field.id.base as? GlobalElementID)
    let stored = window.editState(id)
    #expect(model.text == "secret")
    #expect(stored.history == TextEditHistory() && stored.seenText == nil, "\(stored.history)")
    withExtendedLifetime(window) {}
}

/// A disabled field offers nothing and refuses every write; so do a button, a text and an unknown node. **Mutation:** the
/// builder advertising `.setText` for a disabled field; the handler skipping the advertised check.
@MainActor
@Test(arguments: WriteField.allCases)
func aDisabledFieldAndEveryOtherNodeRefuse(_ kind: WriteField) throws {
    let model = Model()
    model.disabled = true
    let (window, platform) = try open(kind, model)
    let tree = try controlTree(window, platform)
    for label in ["t", "B", "plain"] {
        let found = try node(tree, label)
        #expect(!found.node.actions.contains(.setText), "\(kind) \(label)")
        #expect(!platform.simulateAccessibilityRequest(.setText(found.id, "no")), "\(kind) \(label)")
        #expect(!platform.simulateAccessibilityRequest(.replaceSelectedText(found.id, "no")))
        #expect(!platform.simulateAccessibilityRequest(.setSelectedTextRange(found.id, 0..<1)))
    }
    #expect(!platform.simulateAccessibilityRequest(.setText(AccessibilityNodeID("nowhere"), "no")))
    #expect(model.text == "hello world" && model.writes.isEmpty)
    withExtendedLifetime(window) {}
}

/// A `CodeView` registers an input target but no write reaches its buffer through this path, so it claims none.
/// **Mutation:** the builder advertising a code session's node.
@MainActor
@Test func aCodeViewClaimsNoWritableValue() throws {
    let buffer = CodeBuffer("let a = 1")
    let decorations = CodeDecorations(buffer: buffer)
    let (window, platform) = try controlWindow(size: 300) { CodeView(buffer: buffer, decorations: decorations).frame(width: 200, height: 100) }
    let tree = try controlTree(window, platform)
    try #require(!tree.nodes.isEmpty)
    for (id, node) in tree.nodes {
        #expect(!node.actions.contains(.setText), "\(node.role)")
        #expect(!platform.simulateAccessibilityRequest(.setText(id, "no")), "\(node.role)")
    }
    #expect(buffer.snapshot().text == "let a = 1")
    withExtendedLifetime(window) {}
}

/// The selected range and the selected text are written in UTF-16 units of the node's value, an offset inside a character
/// rounding down; a range past the end is refused (probe: `{90,9}` left the selection). An unfocused `TextField` refuses
/// both. **Mutations:** UTF-16 units taken as characters; the end not checked; the unfocused refusal dropped.
@MainActor
@Test(arguments: WriteField.allCases)
func aClientSelectsAndReplacesText(_ kind: WriteField) throws {
    let model = Model()
    model.text = "a👍bcd"   // UTF-16: a, two units of 👍, b, c, d
    let (window, platform) = try open(kind, model)
    let tree = try controlTree(window, platform)
    let unfocused = try node(tree, "t")
    if kind != .editor {
        #expect(!platform.simulateAccessibilityRequest(.setSelectedTextRange(unfocused.id, 0..<1)), "\(kind)")
        #expect(!platform.simulateAccessibilityRequest(.replaceSelectedText(unfocused.id, "X")), "\(kind)")
    }
    let id = try focusField(window, platform)
    // The secure field's value is one bullet per character, so its units are its characters.
    let range = kind == .secure ? 1..<3 : 1..<4
    #expect(platform.simulateAccessibilityRequest(.setSelectedTextRange(id, range)))
    controlRedraw(window)
    #expect(try state(window, id).selection == 1..<3, "\(kind)")
    let after = try latest(window, platform)
    #expect(try node(after, "t").node.textSelection == AccessibilityTextSelection(range: range), "\(kind)")
    #expect(platform.simulateAccessibilityRequest(.replaceSelectedText(id, "XY")))
    #expect(model.text == "aXYcd", "\(kind): \(model.text)")
    #expect(try state(window, id).selection == 3..<3)
    controlRedraw(window)
    #expect(!platform.simulateAccessibilityRequest(.setSelectedTextRange(id, 90..<99)), "\(kind)")
    #expect(try state(window, id).selection == 3..<3, "refused")
    withExtendedLifetime(window) {}
}

/// A range that starts inside a surrogate pair rounds down to the character's start.
@Test func aUTF16OffsetInsideACharacterRoundsDown() {
    #expect(TextEditing.characterOffset(utf16: 2, in: "a👍b") == 1)
    #expect(TextEditing.characterOffset(utf16: 3, in: "a👍b") == 2)
    #expect(TextEditing.characterOffset(utf16: -1, in: "ab") == 0)
    #expect(TextEditing.characterOffset(utf16: .max, in: "ab") == 2)
}

/// A field bound to its selection (`SL-B`) hears the written caret and a client's selection. **Mutation:** the handler not
/// publishing the focused selection.
@available(macOS 15, *)
@MainActor
@Test func aBoundSelectionHearsTheClientsWrite() throws {
    final class Held { var text = "hello"; var selection: TextSelection? }
    let held = Held()
    let (window, platform) = try controlWindow(size: 300) {
        VStack {
            TextField("t", text: Binding(get: { held.text }, set: { held.text = $0 }),
                      selection: Binding(get: { held.selection }, set: { held.selection = $0 }), axis: .vertical)
        }
    }
    let id = try focusField(window, platform)
    #expect(platform.simulateAccessibilityRequest(.setText(id, "abcdef")))
    #expect(held.selection == TextSelection(insertionPoint: "abcdef".endIndex), "\(String(describing: held.selection))")
    controlRedraw(window)
    #expect(platform.simulateAccessibilityRequest(.setSelectedTextRange(id, 1..<3)))
    let text = "abcdef"
    #expect(held.selection == TextSelection(range: text.index(after: text.startIndex)..<text.index(text.startIndex, offsetBy: 3)))
    withExtendedLifetime(window) {}
}

// MARK: - Cost

/// **The pin** (`AB-AI`): an idle frame and a typed key in a window with a focused field cost the same element requests and
/// no more allocations than the same window with the selection pass skipped, in the same process, with a client and without.
/// Without a client nothing of this ruling runs at all. **Mutations:** `addTextSelections` run for a window with no client;
/// the pass allocating per character.
@MainActor
@Test(arguments: [false, true])
func aWriteableFieldCostsNothingMoreAFrame(_ client: Bool) throws {
    let model = Model()
    let (window, platform) = try open(.vertical, model)
    defer { window.drawFrameIfNeeded() }
    if client { _ = try controlTree(window, platform) }
    platform.simulateInput(key("\t"))
    controlRedraw(window)
    try #require(window.focusedElement != nil, "set up: the field is focused")
    #expect(window.accessibility.isActive == client)
    var requests = -1
    window.testingOnFrameAdopted { requests = $0.elementRequests }
    func idle() { controlRedraw(window) }
    func typed() {
        platform.simulateInput(.textInput("x"))
        platform.simulateInput(key("\u{7f}"))
        window.drawFrameIfNeeded()
    }
    for (name, step) in [("idle", idle), ("typed", typed)] {
        for _ in 0..<4 { step() }
        window.testingOmitsTextSelections = true
        step()
        var controlRequests = -1
        let control = countAllocations { step(); controlRequests = requests } ?? 0
        window.testingOmitsTextSelections = false
        step()
        var branchRequests = -1
        let branch = countAllocations { step(); branchRequests = requests } ?? 0
        print("AB-AI cost client=\(client) \(name): requests \(controlRequests)/\(branchRequests) allocations control \(control) branch \(branch)")
        #expect(controlRequests == costRequestsPin && branchRequests == costRequestsPin,
                "\(name): \(controlRequests)/\(branchRequests)")
        #expect(branch <= control, "\(name) client=\(client): \(branch) against \(control)")
    }
}

private let costRequestsPin = 5

// MARK: - AppKit

#if canImport(AppKit)
@MainActor private final class Running: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(true) }
}
@MainActor private final class Quiet: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(false) }
}

/// Every element of the real host view's tree.
@MainActor private func elements(_ host: NSView) -> [NSAccessibilityElement] {
    var out: [NSAccessibilityElement] = []
    var pending = host.accessibilityChildren() ?? []
    while let next = pending.popLast() {
        guard let element = next as? NSAccessibilityElement else { continue }
        out.append(element)
        pending += element.accessibilityChildren() ?? []
    }
    return out
}

/// The real path: a real `AppKitPlatform` window, the elements its host view vends. `AXValue`, the selected text and the
/// selected range are settable exactly on the editable field, and writing them edits the binding; every other element
/// answers not settable (it used to answer settable and drop the write). **Mutations:** `setAccessibilityValue` for a
/// string ignored; the selector gate answering `nil` for a non-splitter.
@MainActor
@Test(arguments: WriteField.allCases)
func aRealHostViewsFieldTakesAWrittenValue(_ kind: WriteField) throws {
    let device = try #require(MTLCreateSystemDefaultDevice(), "no Metal device; run on macOS hardware")
    installAppKitEventSignal()
    let platform = AppKitPlatform(device: device, accessibilitySignal: { Quiet() })
    let app = App(platform: platform)
    let model = Model()
    let text = binding(model)
    let window = try app.openWindow(title: "AXValue \(UUID().uuidString)", size: Size(width: Pixels(300), height: Pixels(200)),
                                    startsDisplayLink: false) {
        VStack {
            switch kind {
            case .single: TextField("t", text: text)
            case .vertical: TextField("t", text: text, axis: .vertical)
            case .secure: SecureField("t", text: text)
            case .editor: TextEditor("t", text: text).frame(height: 80)
            }
            Button("B") {}
            Text("plain")
            TextField("off", text: text).disabled(true)
        }
    }
    let appKit = try #require(window.platformWindow as? AppKitWindow)
    let host = appKit.hostView
    window.drawFrameIfNeeded()
    _ = host.accessibilityChildren()   // activates
    controlRedraw(window)
    func element(_ label: String) throws -> NSAccessibilityElement {
        try #require(elements(host).first { $0.accessibilityLabel() == label || ($0.accessibilityValue() as? String) == label },
                     "no element \(label)")
    }
    let value = #selector(NSAccessibilityElement.setAccessibilityValue(_:))
    let selected = #selector(NSAccessibilityElement.setAccessibilitySelectedText(_:))
    let range = #selector(NSAccessibilityElement.setAccessibilitySelectedTextRange(_:))
    let field = try element("t")
    #expect(field.isAccessibilitySelectorAllowed(value), "\(kind)")
    #expect(field.isAccessibilitySelectorAllowed(selected) == (kind == .editor), "\(kind): unfocused")
    #expect(field.isAccessibilitySelectorAllowed(range) == (kind == .editor))
    for other in ["B", "plain", "off"] {
        let found = try element(other)
        for selector in [value, selected, range] {
            #expect(!found.isAccessibilitySelectorAllowed(selector), "\(kind) \(other) \(selector)")
        }
    }
    field.setAccessibilityValue(NSAttributedString(string: "from AX"))
    #expect(model.text == "from AX", "\(kind): \(model.text)")
    field.setAccessibilityValue(42 as NSNumber)
    #expect(model.text == "from AX", "a number is not a string")
    field.setAccessibilityFocused(true)
    controlRedraw(window)
    let focused = try element("t")
    #expect(focused.isAccessibilitySelectorAllowed(selected) && focused.isAccessibilitySelectorAllowed(range), "\(kind)")
    #expect(focused.accessibilitySelectedTextRange() == NSRange(location: 7, length: 0), "\(kind)")
    focused.setAccessibilitySelectedTextRange(NSRange(location: 0, length: 4))
    controlRedraw(window)
    try element("t").setAccessibilitySelectedText("to")
    #expect(model.text == "to AX", "\(kind): \(model.text)")
    let untouched = try element("off")
    untouched.setAccessibilityValue("no" as NSString)
    #expect(model.text == "to AX")
    withExtendedLifetime(app) {}
}
#endif
