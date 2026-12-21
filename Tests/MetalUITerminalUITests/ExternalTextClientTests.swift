import Foundation
import MetalUIPlatform
import MetalUITerminal
import MetalUITesting
import Testing
@testable import MetalUI
@testable import MetalUITerminalUI

// iOS stage 2, Task 6 (`UT-A`, record 521): the terminal's client, over `ExternalTextInput`. The keyboard and marked text only: the
// document is the marked text, keys go through `handleInput` and reach the terminal's `onInput` as bytes.

@MainActor private func hostedTerminal() async throws -> (TestWindow, TermRig.Log, ExternalTextClient, TextInputRuntime) {
    let emulator = TerminalEmulator(cols: 40, rows: 10)
    let source = TerminalSnapshotSource(emulator: emulator, queue: .main)
    let log = TermRig.Log(), knobs = TermRig.Knobs()
    let w = try TestWindow(size: Size(width: Pixels(400), height: Pixels(300)),
                           options: .init(accessibilityClientActive: false, hostsTextInput: true), textSystem: { portableSystem() }) {
        rigStack(source: source, log: log, knobs: knobs, extra: false, terminal: true, blink: false, stops: true)
    }
    w.runsSurfaceDraws = true
    for _ in 0..<20 { await Task.yield() }
    for _ in 0..<3 { w.tick(); w.advance(by: 0.05); for _ in 0..<20 { await Task.yield() } }
    if let last = w.window.lastFocusRegistry.tabOrder.last { w.window.focus(last) }
    for _ in 0..<3 { w.tick(); w.advance(by: 0.05); for _ in 0..<20 { await Task.yield() } }
    let runtime = try #require(w.window.stateTable.textInput)
    let client = try #require(runtime.client as? ExternalTextClient, "the focused terminal has an external client")
    log.inputs = []
    return (w, log, client, runtime)
}

/// The terminal commits and composes: typed text and Return and Backspace arrive as bytes, an input method's marked text is the
/// client's document until UIKit commits it, and the frames in between report nothing.
/// **Mutation:** commit marked text without ending the composition (`insertText` sends `.textInput` only after `compose(.none)`
/// is dropped), or send `.textComposition` for `insertText`.
@MainActor @Test func theTerminalCommitsAndComposes() async throws {
    let (w, log, client, runtime) = try await hostedTerminal()
    #expect(client.kind == .external && client.traits.isPlain && client.length == 0 && client.markedRange == nil)
    client.insertText("a")
    #expect(log.inputs.flatMap { $0 } == [0x61], "\(log.inputs)")
    log.inputs = []
    client.insertText("\n")
    client.deleteBackward()
    #expect(log.inputs.flatMap { $0 } == [0x0D, 0x7F], "\(log.inputs)")
    log.inputs = []
    client.setMarkedText("ni", selected: 2..<2)
    #expect(client.markedRange == 0..<2 && client.length == 2 && client.text(in: 0..<2) == "ni" && client.selection == 2..<2)
    #expect(log.inputs.isEmpty, "marked text sends nothing: \(log.inputs)")
    for _ in 0..<3 { w.tick(); w.advance(by: 0.05) }
    #expect(w.platformWindow.textInputChanges.isEmpty, "\(w.platformWindow.textInputChanges)")
    client.setMarkedText("\u{4F60}", selected: 1..<1)
    #expect(client.markedRange == 0..<1)
    client.replace(0..<1, with: "\u{4F60}")   // UIKit commits by replacing the marked text
    #expect(log.inputs.flatMap { $0 } == Array("\u{4F60}".utf8) && client.markedRange == nil && client.length == 0, "\(log.inputs)")
    log.inputs = []
    client.setMarkedText("hao", selected: 3..<3)
    client.unmarkText()
    #expect(log.inputs.flatMap { $0 } == Array("hao".utf8) && client.markedRange == nil, "\(log.inputs)")
    #expect(!client.canPerform(.paste) && !client.canPerform(.selectAll))
    #expect(runtime.client === client)
    let caret = client.caretRect(at: 0)
    #expect(caret.size.height.value > 0, "the input method's area is the terminal's caret: \(caret)")
    client.endEditing()
    w.tick()
    #expect(w.window.focusedElement == nil)
}
