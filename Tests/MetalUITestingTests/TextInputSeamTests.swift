import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 1 (`UT-A`, record 518): the seam between `Window` and a platform that hosts text input, driven by a fake
// client factory on a headless window that hosts (`Options.hostsTextInput`). The real clients are Tasks 5, 6 and 12.

/// A `String`-backed client: a document of one line, nothing laid out.
@MainActor private final class FakeClient: TextInputClient {
    let field: GlobalElementID
    var text: String
    var selection: Range<Int>
    var markedRange: Range<Int>?
    var traits = TextInputTraits()
    init(field: GlobalElementID, text: String) {
        self.field = field
        self.text = text
        selection = text.utf16.count..<text.utf16.count
    }
    var elementID: AccessibilityNodeID { AccessibilityNodeID(field) }
    var kind: TextInputKind { .field }
    var length: Int { text.utf16.count }
    func text(in range: Range<Int>) -> String {
        let utf16 = Array(text.utf16)
        let r = max(0, range.lowerBound)..<min(utf16.count, max(range.upperBound, range.lowerBound))
        return String(decoding: utf16[r], as: UTF16.self)
    }
    func setSelection(_ range: Range<Int>) { selection = range }
    func insertText(_ text: String) {}
    func deleteBackward() {}
    func replace(_ range: Range<Int>, with text: String) {}
    func setMarkedText(_ text: String, selected: Range<Int>) {}
    func unmarkText() {}
    var visibleBounds: Bounds<Pixels>? { nil }
    func owns(_ point: Point<Pixels>) -> Bool { false }
    private var zero: Bounds<Pixels> { Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0))) }
    func caretRect(at offset: Int) -> Bounds<Pixels> { zero }
    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] { [] }
    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> { zero }
    func closestOffset(to point: Point<Pixels>) -> Int { 0 }
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int { offset }
    func characterRange(containing offset: Int) -> Range<Int> { offset..<offset }
    func lineRange(containing offset: Int) -> Range<Int> { 0..<length }
    func canPerform(_ command: TextInputCommand) -> Bool { false }
    func perform(_ command: TextInputCommand) {}
    func endEditing() {}
}

@MainActor private final class Model {
    var first = "alpha", second = "beta"
}

@MainActor private func hostedWindow(_ model: Model) throws -> TestWindow {
    let w = try harnessWindow(size: sz(300, 120), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        VStack(spacing: 0) {
            TextField("A", text: Binding(get: { model.first }, set: { model.first = $0 })).frame(width: Pixels(300), height: Pixels(30))
            TextField("B", text: Binding(get: { model.second }, set: { model.second = $0 })).frame(width: Pixels(300), height: Pixels(30))
        }
    }
    let runtime = try #require(w.window.stateTable.textInput, "a hosting platform makes the runtime")
    runtime.testingClientFactory = { id, _ in FakeClient(field: id, text: "fake") }
    return w
}

@MainActor private func settle(_ w: TestWindow) async throws {
    try await w.runUntilIdle()
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
}

/// **Mutation:** drop H4 (`syncTextInputClient()` in `updateTextInputArea`): the host is never given a client.
@Test @MainActor func focusingATextSetsOneClientOnce() async throws {
    let w = try hostedWindow(Model())
    try await settle(w)
    #expect(w.platformWindow.textInputClients.isEmpty, "no focus, no client")
    w.click(at: pt(50, 45))
    try await settle(w)
    #expect(w.platformWindow.textInputClients.count == 1 && w.platformWindow.textInputClients[0] != nil,
            "one client after the focus: \(w.platformWindow.textInputClients.count)")
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick() }
    #expect(w.platformWindow.textInputClients.count == 1, "frames at rest set nothing")
}

/// **Mutation:** clear the client before making the next one (an unconditional `setTextInputClient(nil)` on a change of id).
@Test @MainActor func movingFocusSetsTheNextClientWithNoNilBetween() async throws {
    let w = try hostedWindow(Model())
    w.click(at: pt(50, 45))
    try await settle(w)
    w.click(at: pt(50, 75))
    try await settle(w)
    let clients = w.platformWindow.textInputClients
    #expect(clients.count == 2 && clients.allSatisfy { $0 != nil }, "two clients, no nil between: \(clients.map { $0 == nil })")
    if clients.count == 2, let a = clients[0], let b = clients[1] { #expect(a !== b) }
}

/// **Mutation:** drop the `nil` branch of `syncTextInputClient`: the keyboard's client outlives the focus.
@Test @MainActor func aBlurSetsNil() async throws {
    let w = try hostedWindow(Model())
    w.click(at: pt(50, 45))
    try await settle(w)
    w.window.focus(nil)
    try await settle(w)
    let clients = w.platformWindow.textInputClients
    #expect(clients.count == 2 && clients[0] != nil && clients[1] == nil, "client then nil: \(clients.map { $0 == nil })")
}

/// **Mutation:** report while `isServingHost` (drop its guard in `syncTextInputClient`): the first half goes red.
@Test @MainActor func aChangeInsideACallTheHostMadeIsNotReportedAndTheSameChangeFromTheAppIs() async throws {
    let w = try hostedWindow(Model())
    w.click(at: pt(50, 45))
    try await settle(w)
    let runtime = try #require(w.window.stateTable.textInput)
    let client = try #require(runtime.client as? FakeClient)
    runtime.isServingHost = true
    client.text = "typed by the host"
    client.selection = 3..<3
    w.window.setNeedsRedraw(); w.tick()
    runtime.isServingHost = false
    #expect(w.platformWindow.textInputChanges.isEmpty, "a host's own edit is not echoed: \(w.platformWindow.textInputChanges)")
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.platformWindow.textInputChanges.isEmpty, "and stays quiet at the next frame")
    client.text = "rewritten by the app"
    w.window.setNeedsRedraw(); w.tick()
    #expect(w.platformWindow.textInputChanges == [.text], "the app's change is reported: \(w.platformWindow.textInputChanges)")
}

/// **Mutation:** make the runtime for any window (drop `host.hostsTextInput` from `installTextInputHost`).
@Test @MainActor func aWindowThatDoesNotHostMakesNoRuntime() async throws {
    let plain = try harnessWindow(size: sz(100, 40)) { TextField("A", text: .constant("x")) }
    #expect(plain.window.stateTable.textInput == nil && plain.window.stateTable.joinedText == nil)
    let hosted = try harnessWindow(size: sz(100, 40), options: .init(hostsTextInput: true)) { TextField("A", text: .constant("x")) }
    #expect(hosted.window.stateTable.textInput != nil)
}

/// A desktop vertical field's Return submits and inserts nothing; a hosted one's software Return, which reaches the core inside a call
/// the host made, inserts a line break (S3, probe `IOS-P5`; a hardware Return submits, `TextRevealTests`).
/// **Mutation:** a hosted window keeps the vertical field's own return mode for the software key (drop `textKeyIsFromTheSoftwareKeyboard` from H9).
@Test @MainActor func aHostedVerticalFieldInsertsALineBreakOnReturn() async throws {
    for hosts in [false, true] {
        let model = Model()
        let w = try harnessWindow(size: sz(200, 80), options: .init(accessibilityClientActive: false, hostsTextInput: hosts)) {
            TextField("A", text: Binding(get: { model.first }, set: { model.first = $0 }), axis: .vertical)
        }
        w.click(at: pt(100, 40))
        try await settle(w)
        w.typeText("x")
        w.window.stateTable.textInput?.isServingHost = true   // the software keyboard's Return: UIKit's call into the client
        w.typeKey(.return)
        w.window.stateTable.textInput?.isServingHost = false
        try await w.runUntilIdle()
        #expect(model.first.contains("\n") == hosts, "hosts \(hosts): \(model.first.debugDescription)")
    }
}
