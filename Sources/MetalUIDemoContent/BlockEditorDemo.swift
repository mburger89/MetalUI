import Foundation
import Observation
import MetalUI

// The block-editor demo (iOS stage 2, Task 13; `METALUI_BLOCK_EDITOR_DEMO=1`), in the shape of Foil's editor: one `TextField`
// per block in a lazy stack, one selection across all of them (`joinedTextSelection`, `UT-J`). Return splits the block at the
// caret and Backspace at the start of a block joins it to the one before; both go through the source's `replace`, so a selection
// across blocks is replaced the same way. Undo is the app's: a snapshot stack the Undo button (and ⌘Z) pops. Nothing here is in
// the default demo, so the offscreen images do not move.

/// The block-editor demo's document: blocks of text, the selection across them and the app's undo stack.
@MainActor
@Observable
public final class BlockEditorModel: JoinedTextSource {
    /// A block's id never changes, whatever happens to its text or its place.
    public struct Block: Equatable, Sendable {
        /// The id the block's field is known by.
        public var id: Int
        /// The block's text.
        public var text: String
    }

    /// What one undo step restores.
    struct Snapshot {
        var blocks: [Block]
        var selection: FieldTextSelection<Int>?
        var nextID: Int
    }

    /// A block's identity: the key `JoinedTextSource` and `joinedTextField(_:)` use.
    public typealias ID = Int

    /// The blocks, in document order.
    public private(set) var blocks: [Block] {
        didSet { if !editingText { reindex() } }
    }
    /// The selection across the blocks, or `nil` with no text focused.
    public var selection: FieldTextSelection<Int>?
    /// The undo steps, the last one first to be undone.
    private var undoStack: [Snapshot] = []
    /// Whether the last change was typing in a block (so the next keystroke joins its undo step).
    private var typing = false
    private var editingText = false
    private var position: [Int: Int] = [:]
    private var nextID: Int

    /// A document of `count` blocks of sample text.
    public init(count: Int = 200) {
        blocks = (0..<count).map { Block(id: $0, text: Self.sample(index: $0)) }
        nextID = count
        reindex()
    }

    /// The sample text of block `index`: a heading every tenth block, else a sentence of varying length.
    static func sample(index: Int) -> String {
        if index.isMultiple(of: 10) { return "Section \(index / 10 + 1)" }
        let words = ["the", "quick", "brown", "fox", "jumps", "over", "a", "lazy", "dog", "and", "keeps", "running"]
        return (0..<(3 + index % 9)).map { words[($0 + index) % words.count] }.joined(separator: " ")
    }

    private func reindex() {
        position = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($1.id, $0) })
    }

    /// Whether there is a step to undo.
    public var canUndo: Bool { !undoStack.isEmpty }

    // MARK: JoinedTextSource

    /// How many blocks the document has.
    public var fieldCount: Int { blocks.count }
    /// The id of the block at `index`.
    public func field(at index: Int) -> Int { blocks[index].id }
    /// The place of block `field`, or `nil` when it is gone.
    public func index(of field: Int) -> Int? { position[field] }
    /// The text of block `field`, or an empty string when it is gone.
    public func text(of field: Int) -> String { position[field].map { blocks[$0].text } ?? "" }

    /// Replaces from `start` to `end` with `text`, where `"\n"` splits a block, and returns the caret after it. One undo step.
    public func replace(from start: FieldTextPosition<Int>, to end: FieldTextPosition<Int>, with text: String) -> FieldTextPosition<Int> {
        guard let first = index(of: start.field), let last = index(of: end.field), first <= last else { return start }
        pushUndo()
        typing = false
        let head = Array(blocks[first].text), tail = Array(blocks[last].text)
        let prefix = String(head[..<min(start.offset, head.count)]), suffix = String(tail[min(end.offset, tail.count)...])
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var made = [Block(id: blocks[first].id, text: prefix + pieces[0] + (pieces.count == 1 ? suffix : ""))]
        var caret = FieldTextPosition(field: blocks[first].id, offset: prefix.count + pieces[0].count)
        for (number, piece) in pieces.enumerated().dropFirst() {
            let isLast = number == pieces.count - 1
            made.append(Block(id: nextID, text: piece + (isLast ? suffix : "")))
            caret = FieldTextPosition(field: nextID, offset: piece.count)
            nextID += 1
        }
        blocks.replaceSubrange(first...last, with: made)
        return caret
    }

    /// Sets block `id`'s text from its field; consecutive keystrokes are one undo step.
    public func setText(_ id: Int, _ text: String) {
        guard let at = index(of: id), blocks[at].text != text else { return }
        if !typing { pushUndo() }
        typing = true
        editingText = true
        blocks[at].text = text
        editingText = false
    }

    // MARK: Keys

    /// Return in the block under the caret: splits it there (or replaces a selection by a line break). `false` with no caret.
    @discardableResult
    public func splitAtCaret() -> Bool {
        guard let selection else { return false }
        let (start, end) = ordered(selection)
        self.selection = FieldTextSelection(caretAt: replace(from: start, to: end, with: "\n"))
        return true
    }

    /// Backspace: removes a selection, or at the start of a block joins it to the block before. `false` when the key is the field's
    /// (a caret inside a block's text, or at the start of the first one).
    @discardableResult
    public func backspaceAtCaret() -> Bool {
        guard let selection else { return false }
        let (start, end) = ordered(selection)
        if start != end {
            self.selection = FieldTextSelection(caretAt: replace(from: start, to: end, with: ""))
            return true
        }
        guard start.offset == 0, let at = index(of: start.field), at > 0 else { return false }
        let before = blocks[at - 1]
        self.selection = FieldTextSelection(caretAt: replace(
            from: FieldTextPosition(field: before.id, offset: before.text.count), to: start, with: ""))
        return true
    }

    private func ordered(_ selection: FieldTextSelection<Int>) -> (FieldTextPosition<Int>, FieldTextPosition<Int>) {
        func before(_ a: FieldTextPosition<Int>, _ b: FieldTextPosition<Int>) -> Bool {
            let (x, y) = (index(of: a.field) ?? 0, index(of: b.field) ?? 0)
            return x != y ? x < y : a.offset <= b.offset
        }
        return before(selection.anchor, selection.head) ? (selection.anchor, selection.head) : (selection.head, selection.anchor)
    }

    // MARK: Undo

    private func pushUndo() {
        undoStack.append(Snapshot(blocks: blocks, selection: selection, nextID: nextID))
        if undoStack.count > 200 { undoStack.removeFirst() }
    }

    /// Restores the document and the selection as they were before the last step. `false` with nothing to undo.
    @discardableResult
    public func undo() -> Bool {
        guard let step = undoStack.popLast() else { return false }
        typing = false
        blocks = step.blocks
        nextID = step.nextID
        selection = step.selection
        return true
    }
}

/// The one model the demo reads.
@MainActor public let blockEditorModel = BlockEditorModel()

/// The block editor: a header with the block count and Undo, then 200 blocks in a lazy stack under one joined selection.
@MainActor
public func blockEditorDemoContent(model: BlockEditorModel = blockEditorModel) -> some Element {
    blockEditorRoot(header: blockEditorHeader(model: model), page: blockEditorPage(model: model))
}

@MainActor
private func blockEditorHeader(model: BlockEditorModel) -> some Element {
    HStack(spacing: Pixels(12)) {
        Text("Block editor").font(size: 18).bold()
        Text("\(model.blocks.count) blocks").font(size: 12)
        Spacer()
        Button("Undo") { model.undo() }
            .keyboardShortcut("z")
            .disabled(!model.canUndo)
    }
}

@MainActor
private func blockEditorPage(model: BlockEditorModel) -> some ProposalElement {
    ProposalScrollView {
        LazyVStack(spacing: Pixels(2)) {
            ForEach(model.blocks, id: \.id) { block in
                blockEditorField(model: model, block: block)
            }
        }
    }
    .joinedTextSelection(Binding(get: { model.selection }, set: { model.selection = $0 }), source: model)
}

@MainActor
private func blockEditorField(model: BlockEditorModel, block: BlockEditorModel.Block) -> some Element {
    TextField("", text: Binding(get: { model.text(of: block.id) }, set: { model.setText(block.id, $0) }))
        .joinedTextField(block.id)
        .onKeyPress(.return) { model.splitAtCaret() ? .handled : .ignored }
        .onKeyPress(.delete) { model.backspaceAtCaret() ? .handled : .ignored }
        .accessibilityIdentifier("block-\(block.id)")
}

@MainActor
private func blockEditorRoot<H: ElementGroup, P: ElementGroup>(header: H, page: P) -> some Element {
    VStack(alignment: .leading, spacing: Pixels(8)) {
        header
        page
    }
    .padding(Edges(all: Pixels(12)))
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(.background)
}
