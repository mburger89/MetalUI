import Foundation
import MetalUICodeBuffer
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing
#if canImport(Darwin)
import MetalUITestSupport
#endif

// iOS stage 2, Task 6 (`UT-A`, `UT-D`, record 518): the client of a `CodeView`, over its `CodeEditSession`, on a headless window that
// hosts text input. Each test names the mutation that reddens it.

@MainActor private struct CodeFixture {
    let w: TestWindow
    let buffer: CodeBuffer
    let client: CodeTextClient
    let fold: CodeFoldState
    var changes: [TextInputChange] { w.platformWindow.textInputChanges }
}

@MainActor private func settle(_ w: TestWindow) async throws {
    try await w.runUntilIdle()
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
}

@MainActor private func codeFixture(_ text: String, editable: Bool = true) async throws -> CodeFixture {
    let buffer = CodeBuffer(text)
    let fold = CodeFoldState(selectionState: buffer.selectionState)
    let w = try harnessWindow(size: sz(400, 200), options: .init(accessibilityClientActive: false, hostsTextInput: true)) {
        CodeView(buffer: buffer, decorations: CodeDecorations(buffer: buffer)).font(size: 12).showsLineNumbers(false)
            .codeCaretBlink(.off).codeViewEditable(editable).foldState(fold)
    }
    w.click(at: pt(60, 6))
    buffer.selections = [CodeSelection(caret: 0)]
    try await settle(w)
    let runtime = try #require(w.window.stateTable.textInput)
    let client = try #require(runtime.client as? CodeTextClient, "the focused code view has a code client")
    return CodeFixture(w: w, buffer: buffer, client: client, fold: fold)
}

// MARK: Large documents

/// A 5 MB buffer answers every question UIKit asks about a place in it without reading the document: what the calls allocate is
/// what a small buffer's do.
/// **Mutation:** read the whole snapshot in `Now.text(buffer:)` (`snap.text` sliced), or count UTF-16 units over the whole text.
@Test @MainActor func aFiveMegabyteBufferIsNeverReadWhole() async throws {
    #if canImport(Darwin)
    let line = String(repeating: "let value = compute(a, b, c) // \u{3BB}x\n", count: 1)
    let text = String(repeating: line, count: 5_000_000 / line.utf8.count)
    let f = try await codeFixture(text)
    let middle = f.client.length / 2
    f.client.setSelection(middle..<middle)
    try await settle(f.w)
    var read = ""
    var answers: [Int] = []
    let measured = try #require(countAllocatedBytes {
        answers.append(f.client.length)
        answers.append(f.client.selection.lowerBound)
        read = f.client.text(in: middle..<(middle + 12))
        _ = f.client.caretRect(at: middle)
        _ = f.client.caretRect(at: 10)
        _ = f.client.selectionRects(for: (middle - 5)..<(middle + 5))
        _ = f.client.boundingRect(for: (middle - 5)..<(middle + 5))
        answers.append(f.client.offset(from: middle, moving: .right, by: 3))
        answers.append(f.client.offset(from: middle, moving: .left, by: 3))
        answers.append(f.client.offset(from: middle, moving: .down, by: 1))
        answers.append(f.client.characterRange(containing: middle).lowerBound)
        answers.append(f.client.lineRange(containing: middle).lowerBound)
        _ = f.client.markedRange
    }, "the allocation counter is available")
    #expect(read.utf16.count == 12 && answers[0] == text.utf16.count && answers[1] == middle, "\(answers) \(read.debugDescription)")
    #expect(answers[2] == middle + 3 && answers[3] == middle - 3, "\(answers)")
    #expect(measured.bytes < 400_000, "a read of the 5 MB document would allocate millions: \(measured)")
    #endif
}

/// UTF-16 in, UTF-8 in the buffer: a document with two-, three- and four-byte scalars.
/// **Mutation:** use UTF-8 offsets for UTF-16 (`Now.utf8(floor:)` answers its argument).
@Test @MainActor func nonASCIIOffsetsAreUTF16() async throws {
    let text = "\u{E9}\u{1F600}x\n\u{3BB}\u{2192}y\n"   // é, a smiling face (two units), x, line break, λ, →, y, line break
    let f = try await codeFixture(text)
    #expect(f.client.length == text.utf16.count && f.client.length == 9, "\(f.client.length)")
    f.client.setSelection(1..<3)
    #expect(f.buffer.primarySelection.range == 2..<6, "bytes: \(f.buffer.primarySelection.range)")
    #expect(f.client.selection == 1..<3 && f.client.text(in: 1..<3) == "\u{1F600}")
    f.client.setSelection(2..<2)   // inside the pair: rounds down to the scalar
    #expect(f.buffer.primarySelection.range == 2..<2, "\(f.buffer.primarySelection.range)")
    #expect(f.client.text(in: 5..<8) == "\u{3BB}\u{2192}y")
    #expect(f.client.lineRange(containing: 6) == 5..<8 && f.client.characterRange(containing: 1) == 1..<3)
    #expect(f.client.offset(from: 1, moving: .right, by: 1) == 3 && f.client.offset(from: 3, moving: .left, by: 1) == 1)
    #expect(f.client.offset(from: 1, moving: .down, by: 1) == 5 + 1, "the byte column carries down a line: \(f.client.offset(from: 1, moving: .down, by: 1))")
    f.client.replace(1..<3, with: "ab")
    #expect(f.buffer.snapshot().text == "\u{E9}abx\n\u{3BB}\u{2192}y\n", "\(f.buffer.snapshot().text.debugDescription)")
    try await settle(f.w)
    let a = f.client.caretRect(at: 0), b = f.client.caretRect(at: 3), c = f.client.caretRect(at: 6)
    #expect(a.origin.x.value < b.origin.x.value && b.origin.y.value < c.origin.y.value, "\(a) \(b) \(c)")
}

/// Rows the plan does not show: a folded range sits at its header, a row scrolled out above or below is a rectangle above or below
/// the visible bounds.
/// **Mutation:** answer the first row's rectangle for every byte the plan has no row for.
@Test @MainActor func rowsThatAreNotShownGetARectangleAboveOrBelow() async throws {
    let lines = (0..<300).map { "line \($0) of the document" }
    let f = try await codeFixture(lines.joined(separator: "\n"))
    let visible = try #require(f.client.visibleBounds)
    let far = f.buffer.snapshot().utf16Offset(ofUTF8: f.buffer.snapshot().offset(of: CodePoint(row: 250, column: 0)))
    let below = f.client.caretRect(at: far)
    #expect(below.origin.y.value >= visible.origin.y.value + visible.size.height.value - 1, "below: \(below) in \(visible)")
    let shown = f.client.caretRect(at: 3)
    #expect(shown.origin.y.value >= visible.origin.y.value && shown.origin.y.value < visible.origin.y.value + visible.size.height.value)
    f.client.setSelection((far + 2)..<(far + 2))
    try await settle(f.w)   // the view reveals the caret: the first rows are above it now
    let above = f.client.caretRect(at: 2)
    #expect(above.origin.y.value + above.size.height.value <= visible.origin.y.value + 1, "above: \(above) in \(visible)")
    let rects = f.client.selectionRects(for: 2..<(far + 4))
    #expect(rects.first?.containsStart == true && rects.last?.containsEnd == true && rects.count >= 2, "\(rects.count)")
}

@Test @MainActor func aFoldedRangeSitsAtItsHeader() async throws {
    let lines = (0..<30).map { "line \($0)" }
    let f = try await codeFixture(lines.joined(separator: "\n"))
    f.fold.foldableRanges = [5..<12]
    #expect(f.fold.fold(5..<12))
    try await settle(f.w)
    let snap = f.buffer.snapshot()
    func offset(_ row: Int) -> Int { snap.utf16Offset(ofUTF8: snap.offset(of: CodePoint(row: row, column: 2))) }
    let header = f.client.caretRect(at: offset(5)), hidden = f.client.caretRect(at: offset(8)), after = f.client.caretRect(at: offset(12))
    #expect(abs(hidden.origin.y.value - header.origin.y.value) < 1, "a hidden line is at its fold's header: \(hidden) \(header)")
    #expect(after.origin.y.value > header.origin.y.value, "\(after) \(header)")
}

// MARK: Edits

/// **Mutation:** two undo groups: replace by deleting the range and then inserting (`CodeTextClient.replace`).
@Test @MainActor func aCorrectionIsOneUndoStep() async throws {
    let f = try await codeFixture("")
    for letter in ["t", "e", "h"] { f.client.insertText(letter) }
    #expect(f.buffer.snapshot().text == "teh")
    f.client.replace(0..<3, with: "the")
    f.client.insertText(" ")
    #expect(f.buffer.snapshot().text == "the " && f.client.selection == 4..<4)
    #expect(f.buffer.undo(), "the space")
    #expect(f.buffer.snapshot().text == "the", "\(f.buffer.snapshot().text.debugDescription)")
    _ = f.buffer.undo()
    #expect(f.buffer.snapshot().text == "teh", "one step undoes the correction: \(f.buffer.snapshot().text.debugDescription)")
    _ = f.buffer.undo()
    #expect(f.buffer.snapshot().text == "", "and the typing it corrected is the one before: \(f.buffer.snapshot().text.debugDescription)")
}

/// A software Backspace is a one-character selection and a delete: it removes the character before the caret, a scalar pair whole,
/// and Return keeps the line's indent. (Unlike a field, the code view's three Backspaces are three undo steps: selecting ends coalescing.)
/// **Mutation:** `insertText` sends the line break as typed text (`.textInput("\n")`): the new line has no indent (red, recorded).
@Test @MainActor func aSoftwareBackspaceRemovesTheCharacterAndAReturnKeepsTheIndent() async throws {
    let f = try await codeFixture("    ab\u{1F600}cd")
    f.client.setSelection(9..<9)   // after c: four spaces, a, b, the pair (two units), c, d
    let caret = f.client.selection.upperBound
    f.client.setSelection((caret - 1)..<caret)
    f.client.deleteBackward()
    #expect(f.buffer.snapshot().text == "    ab\u{1F600}d", "\(f.buffer.snapshot().text.debugDescription)")
    f.client.setSelection(6..<8)   // the pair
    f.client.deleteBackward()
    #expect(f.buffer.snapshot().text == "    abd", "\(f.buffer.snapshot().text.debugDescription)")
    f.client.setSelection(7..<7)
    f.client.insertText("\n")
    #expect(f.buffer.snapshot().text == "    abd\n    ", "the view's newline indents: \(f.buffer.snapshot().text.debugDescription)")
}

/// **Mutation:** edit without the view's `isEditable` check in `replace`.
@Test @MainActor func aReadOnlyViewRefusesEdits() async throws {
    let f = try await codeFixture("hello", editable: false)
    f.client.insertText("x")
    f.client.replace(0..<2, with: "zz")
    f.client.deleteBackward()
    f.client.setMarkedText("ni", selected: 2..<2)
    #expect(f.buffer.snapshot().text == "hello" && f.client.markedRange == nil, "\(f.buffer.snapshot().text)")
    #expect(!f.client.canPerform(.cut) && !f.client.canPerform(.paste) && !f.client.canPerform(.undo))
    f.client.setSelection(1..<3)
    #expect(f.client.selection == 1..<3 && f.client.canPerform(.copy), "a read-only view still selects and copies")
}

/// Marked text is part of the document where it is drawn.
/// **Mutation:** leave the marked text out of `length`.
@Test @MainActor func markedTextIsInTheDocumentUntilItIsCommitted() async throws {
    let f = try await codeFixture("ab cd")
    f.client.setSelection(2..<2)
    try await settle(f.w)
    let mark = f.changes.count
    f.client.setMarkedText("xy", selected: 2..<2)
    #expect(f.client.length == 7 && f.client.markedRange == 2..<4 && f.client.selection == 4..<4)
    #expect(f.client.text(in: 0..<7) == "abxy cd" && f.buffer.snapshot().text == "ab cd")
    let inside = f.client.caretRect(at: 3), after = f.client.caretRect(at: 5)
    #expect(inside.origin.x.value < after.origin.x.value)
    let before = (f.client.selection, f.client.markedRange, f.client.caretRect(at: 4))
    try await settle(f.w)
    let afterFrame = (f.client.selection, f.client.markedRange, f.client.caretRect(at: 4))
    #expect(f.changes.dropFirst(mark).allSatisfy { $0.isDisjoint(with: [.text, .selection, .marked]) }, "the frame shows what UIKit set: \(f.changes) \(before) \(afterFrame)")
    f.client.unmarkText()
    #expect(f.buffer.snapshot().text == "abxy cd" && f.client.markedRange == nil && f.client.length == 7)
}

// MARK: What the snapshot cannot see

/// The snapshot hashes only the text round the selection above 4,096 units, so an edit far away that keeps the length is the client's
/// to report; an edit the host made is not reported back.
/// **Mutation:** never arm the buffer observation (drop `watch(buffer)` in `init`), or report the host's own edit.
@Test @MainActor func aFarEditThatKeepsTheLengthIsReportedAndTheHostsOwnIsNot() async throws {
    let text = String(repeating: "abcdefghij", count: 700)   // 7,000 units
    let f = try await codeFixture(text)
    f.client.setSelection(10..<10)
    try await settle(f.w)
    let mark = f.changes.count
    f.client.insertText("Z")
    try await settle(f.w)
    #expect(f.changes.dropFirst(mark).allSatisfy { $0.isDisjoint(with: [.text, .selection]) }, "the host's own edit is not echoed: \(f.changes)")
    let snap = f.buffer.snapshot()
    let mark2 = f.changes.count
    f.buffer.replace(6000..<6001, with: "Q")
    #expect(f.buffer.snapshot().utf16Count == snap.utf16Count + 0)
    for _ in 0..<3 { try await settle(f.w); await Task.yield(); try await Task.sleep(nanoseconds: 20_000_000) }
    #expect(f.changes.dropFirst(mark2).contains { $0.contains(.text) }, "a far edit with the same length: \(f.changes)")
}
