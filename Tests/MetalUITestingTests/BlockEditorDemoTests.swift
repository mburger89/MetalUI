import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUIDemoContent
import MetalUITesting
import Testing

// iOS stage 2, Task 13: the block-editor demo's core behaviour on macOS: Return splits a block at the caret, Backspace at offset 0
// joins it to the one before, undo restores both, and the demo is 200 blocks under one joined selection.

@MainActor private func blockEditorWindow(_ model: BlockEditorModel) throws -> TestWindow {
    try harnessWindow(size: sz(400, 500), options: .init(accessibilityClientActive: true)) { blockEditorDemoContent(model: model) }
}

@MainActor private func settle(_ w: TestWindow, frames: Int = 4) { for _ in 0..<frames { w.window.setNeedsRedraw(); w.tick() } }

@MainActor private func texts(_ model: BlockEditorModel) -> [String] { model.blocks.map(\.text) }

@Test @MainActor func theDemoIsTwoHundredBlocksUnderOneJoinedSelection() throws {
    let model = BlockEditorModel()
    #expect(model.blocks.count == 200)
    let w = try blockEditorWindow(model)
    settle(w)
    try w.click(w.element(identifier: "block-3"))
    settle(w)
    #expect(model.selection?.head.field == 3, "a click in a block writes the joined selection: \(String(describing: model.selection))")
}

/// **Mutation:** split at the end of the block instead of the caret (`offset: text.count` in `splitAtCaret`'s start).
@Test @MainActor func returnSplitsTheBlockAtTheCaretAndTheCaretMovesToTheNewOne() throws {
    let model = BlockEditorModel(count: 12)
    let w = try blockEditorWindow(model)
    settle(w)
    let original = model.text(of: 3)
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: 3, offset: 4))
    settle(w)
    w.typeKey(.return)
    settle(w)
    #expect(model.blocks.count == 13)
    #expect(model.blocks[3].text == String(original.prefix(4)), "the head stays: \(model.blocks[3].text)")
    #expect(model.blocks[4].text == String(original.dropFirst(4)), "the tail is the new block: \(model.blocks[4].text)")
    #expect(model.selection == FieldTextSelection(caretAt: FieldTextPosition(field: model.blocks[4].id, offset: 0)))
    #expect(model.blocks[4].id != 3 && model.blocks[3].id == 3, "the first half keeps its id")
}

/// **Mutation:** join without removing the line break (make `backspaceAtCaret` return `false` at offset 0).
@Test @MainActor func backspaceAtOffsetZeroJoinsTheBlockToTheOneBefore() throws {
    let model = BlockEditorModel(count: 12)
    let w = try blockEditorWindow(model)
    settle(w)
    let (before, after) = (model.text(of: 4), model.text(of: 5))
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: 5, offset: 0))
    settle(w)
    w.typeKey(.delete)
    settle(w)
    #expect(model.blocks.count == 11)
    #expect(model.blocks[4].text == before + after, "joined: \(model.blocks[4].text)")
    #expect(model.selection == FieldTextSelection(caretAt: FieldTextPosition(field: 4, offset: before.count)),
            "the caret is at the seam: \(String(describing: model.selection))")
}

@Test @MainActor func backspaceInsideABlockAndAtTheFirstBlockIsTheFields() throws {
    let model = BlockEditorModel(count: 12)
    let w = try blockEditorWindow(model)
    settle(w)
    let first = model.text(of: 0)
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: 0, offset: 0))
    settle(w)
    w.typeKey(.delete)
    settle(w)
    #expect(model.blocks.count == 12 && model.text(of: 0) == first, "nothing before block 0 to join to")
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: 2, offset: 3))
    settle(w)
    let two = model.text(of: 2)
    w.typeKey(.delete)
    settle(w)
    #expect(model.text(of: 2) == String(two.prefix(2) + two.dropFirst(3)), "the field deleted one character: \(model.text(of: 2))")
}

/// **Mutation:** make `undo()` restore the blocks but not `nextID` (or not pop the stack).
@Test @MainActor func undoRestoresASplitAndAJoinInOrder() throws {
    let model = BlockEditorModel(count: 12)
    let w = try blockEditorWindow(model)
    settle(w)
    let start = texts(model)
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: 3, offset: 2))
    settle(w)
    w.typeKey(.return)
    settle(w)
    let split = texts(model)
    #expect(split.count == 13)
    let made = model.blocks[4].id
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: made, offset: 0))
    settle(w)
    w.typeKey(.delete)
    settle(w)
    #expect(texts(model) == start)
    #expect(model.undo())
    settle(w)
    #expect(texts(model) == split, "the join is undone first")
    #expect(model.undo())
    #expect(texts(model) == start, "then the split")
    #expect(!model.canUndo && !model.undo())
}

@Test @MainActor func theUndoButtonUndoesAndTypingInOneBlockIsOneStep() throws {
    let model = BlockEditorModel(count: 12)
    let w = try blockEditorWindow(model)
    settle(w)
    let start = texts(model)
    model.selection = FieldTextSelection(caretAt: FieldTextPosition(field: 6, offset: 0))
    settle(w)
    w.typeText("abc")
    settle(w)
    #expect(model.text(of: 6).hasPrefix("abc"))
    try w.click(w.element(label: "Undo"))
    settle(w)
    #expect(texts(model) == start, "three keystrokes are one undo step: \(model.text(of: 6))")
}

@Test @MainActor func aSelectionAcrossThreeBlocksIsReplacedByTypedText() throws {
    let model = BlockEditorModel(count: 12)
    let w = try blockEditorWindow(model)
    settle(w)
    let (first, third) = (model.text(of: 2), model.text(of: 4))
    model.selection = FieldTextSelection(anchor: FieldTextPosition(field: 2, offset: 1), head: FieldTextPosition(field: 4, offset: 2))
    settle(w)
    w.typeText("Z")
    settle(w)
    #expect(model.blocks.count == 10)
    #expect(model.blocks[2].text == String(first.prefix(1)) + "Z" + String(third.dropFirst(2)), "\(model.blocks[2].text)")
}
