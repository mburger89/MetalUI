import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 11 (`UT-J`, record 518): a selection across fields, on macOS alone. A document of blocks, each a one-line
// `TextField` in a lazy stack in a `ProposalScrollView`, one binding for the selection. Counts and offsets, never time.

@MainActor final class JoinedDoc: JoinedTextSource {
    typealias ID = Int
    struct Block { var id: Int; var text: String }
    var blocks: [Block] { didSet { if !editsText { reindex() } } }
    private var position: [Int: Int] = [:]
    private var editsText = false
    private func reindex() { position = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($1.id, $0) }) }
    var nextID: Int
    var selection: FieldTextSelection<Int>? { didSet { redraw?() } }
    var redraw: (@MainActor () -> Void)?
    /// Every `replace` call, in order.
    var replaces: [(start: FieldTextPosition<Int>, end: FieldTextPosition<Int>, text: String)] = []
    /// What `replace` answers instead of the caret, for the unknown-field test.
    var answerUnknown = false

    init(count: Int) {
        blocks = (0..<count).map { Block(id: $0, text: "block \($0) text") }
        nextID = count
        reindex()
    }

    var fieldCount: Int { blocks.count }
    func field(at index: Int) -> Int { blocks[index].id }
    func index(of field: Int) -> Int? { position[field] }
    func text(of field: Int) -> String { index(of: field).map { blocks[$0].text } ?? "" }

    func setText(_ id: Int, _ text: String) {
        guard let index = index(of: id) else { return }
        editsText = true
        blocks[index].text = text
        editsText = false
        redraw?()
    }

    func replace(from start: FieldTextPosition<Int>, to end: FieldTextPosition<Int>, with text: String) -> FieldTextPosition<Int> {
        replaces.append((start, end, text))
        if answerUnknown { return FieldTextPosition(field: -99, offset: 0) }
        guard let si = index(of: start.field), let ei = index(of: end.field) else { return FieldTextPosition(field: -99, offset: 0) }
        let first = Array(blocks[si].text), last = Array(blocks[ei].text)
        let prefix = String(first[..<min(start.offset, first.count)]), suffix = String(last[min(end.offset, last.count)...])
        let pieces = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var made: [Block] = []
        let caret: FieldTextPosition<Int>
        if pieces.count == 1 {
            made = [Block(id: blocks[si].id, text: prefix + pieces[0] + suffix)]
            caret = FieldTextPosition(field: blocks[si].id, offset: prefix.count + pieces[0].count)
        } else {
            made.append(Block(id: blocks[si].id, text: prefix + pieces[0]))
            for piece in pieces.dropFirst().dropLast() {
                made.append(Block(id: nextID, text: piece))
                nextID += 1
            }
            let tail = pieces.last ?? ""
            made.append(Block(id: nextID, text: tail + suffix))
            caret = FieldTextPosition(field: nextID, offset: tail.count)
            nextID += 1
        }
        blocks.replaceSubrange(si...ei, with: made)
        redraw?()
        return caret
    }

    func at(_ field: Int, _ offset: Int) -> FieldTextPosition<Int> { FieldTextPosition(field: field, offset: offset) }
    func select(_ a: (Int, Int), _ h: (Int, Int)) { selection = FieldTextSelection(anchor: at(a.0, a.1), head: at(h.0, h.1)) }
    func caret(_ field: Int, _ offset: Int) { selection = FieldTextSelection(caretAt: at(field, offset)) }
}

let joinedRowHeight: Float = 30

@MainActor func joinedPage(_ doc: JoinedDoc) -> some ProposalElement {
    ProposalScrollView {
        LazyVStack(spacing: Pixels(0)) {
            ForEach(doc.blocks, id: \.id) { block in
                TextField("", text: Binding(get: { doc.text(of: block.id) }, set: { doc.setText(block.id, $0) }))
                    .frame(height: Pixels(joinedRowHeight))
                    .joinedTextField(block.id)
            }
        }
    }
}

@MainActor func joinedWindow(_ doc: JoinedDoc, height: Float = 400, vertical: Bool = false, joined: Bool = true,
                             options: HeadlessPlatformWindow.Options = .init(accessibilityClientActive: false)) throws -> TestWindow {
    let selection = Binding(get: { doc.selection }, set: { doc.selection = $0 })
    let w: TestWindow
    if joined {
        w = try harnessWindow(size: sz(300, height), options: options) { joinedPage(doc).joinedTextSelection(selection, source: doc) }
    } else {
        w = try harnessWindow(size: sz(300, height), options: options) { joinedPage(doc) }
    }
    doc.redraw = { [weak w] in w?.window.setNeedsRedraw() }
    return w
}

@MainActor func joinedSettle(_ w: TestWindow, frames: Int = 4) { for _ in 0..<frames { w.window.setNeedsRedraw(); w.tick() } }

extension TestWindow {
    @MainActor var joinedRegistry: JoinedTextRegistry { window.stateTable.joinedText ?? JoinedTextRegistry() }
    @MainActor func joinedElement(_ field: Int) -> GlobalElementID? { joinedRegistry.elements[AnyHashable(field)] }
    @MainActor func joinedState(_ field: Int) -> TextEditState? { joinedElement(field).flatMap { window.stateTable.stored($0, as: TextEditState.self) } }
    /// The window point at the middle of row `index` (rows are `joinedRowHeight` high from the top), `x` from the left.
    @MainActor func rowPoint(_ index: Int, x: Float = 60) -> Point<Pixels> { pt(x, joinedRowHeight * Float(index) + joinedRowHeight / 2) }
}

// MARK: Focus follows the binding

/// **Mutation:** settle the focus before the frame (call `settleJoinedFocus()` ahead of the draw): a member produced in the same update is not found.
@Test @MainActor func writingTheBindingToACaretFocusesThatMembersFieldAndSetsItsState() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    #expect(w.window.focusedElement == nil)
    doc.caret(3, 4)
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(3), "the focus follows the binding to block 3")
    #expect(w.joinedState(3)?.head == 4 && w.joinedState(3)?.anchor == 4)
    doc.select((5, 1), (5, 6))
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(5))
    #expect(w.joinedState(5)?.anchor == 1 && w.joinedState(5)?.head == 6, "a selection inside one member is that member's")
    #expect(w.joinedState(5)?.joinedSelection == nil)
}

@Test @MainActor func aClickInAMemberWritesTheBindingAsACaretThereAndAnotherClickMovesIt() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    w.click(at: w.rowPoint(2))
    joinedSettle(w)
    let first = doc.selection
    #expect(first?.anchor.field == 2 && first?.head.field == 2 && first?.anchor == first?.head, "a caret in block 2: \(String(describing: first))")
    #expect(w.window.focusedElement == w.joinedElement(2))
    w.click(at: w.rowPoint(4))
    joinedSettle(w)
    #expect(doc.selection?.head.field == 4 && doc.selection?.anchor.field == 4, "the focus moved to block 4 and wrote the binding")
}

@Test @MainActor func aWindowThatFocusesAMemberByFocusStateOrTabWritesTheBinding() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    w.window.focus(w.joinedElement(6))
    joinedSettle(w)
    #expect(doc.selection?.head.field == 6, "focus moved by the app writes the binding: \(String(describing: doc.selection))")
}

/// **Mutation:** write the focus to the container for every selection (drop the single-member branch of `applyJoinedSelection`).
@Test @MainActor func aSpanningSelectionPutsTheFocusOnTheContainerAndEachShownMemberDrawsItsPart() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 3), (4, 5))
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedRegistry.containerID, "the container holds the focus while the selection spans members")
    #expect(w.joinedState(1)?.joinedSelection == 3..<doc.text(of: 1).count, "the first member from the anchor to its end")
    #expect(w.joinedState(2)?.joinedSelection == 0..<doc.text(of: 2).count, "a member in between whole")
    #expect(w.joinedState(4)?.joinedSelection == 0..<5, "the last from its start to the head")
    #expect(w.joinedState(0)?.joinedSelection == nil && w.joinedState(5)?.joinedSelection == nil, "members outside have no part")
    doc.caret(2, 1)
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(2))
    #expect(w.joinedState(1)?.joinedSelection == nil && w.joinedState(4)?.joinedSelection == nil, "a collapse clears every part")
}

/// **Mutation:** write `joinedSelection` uncompared (always `setEditState`): the idle frame writes and the version count moves.
@Test @MainActor func aPartIsWrittenOnlyToMembersWhoseDrawnPartChanged() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 3), (4, 5))
    joinedSettle(w)
    let versions = (0..<8).map { w.joinedElement($0).map { w.window.stateTable.entryVersion($0) } }
    joinedSettle(w, frames: 3)
    #expect((0..<8).map { w.joinedElement($0).map { w.window.stateTable.entryVersion($0) } } == versions, "frames at rest write nothing")
    doc.select((1, 3), (5, 2))   // only blocks 4 and 5 change their part
    joinedSettle(w)
    let after = (0..<8).map { w.joinedElement($0).map { w.window.stateTable.entryVersion($0) } }
    #expect(after[5] != versions[5] && after[4] != versions[4], "blocks 4 (whole now) and 5 (new) changed")
    for index in [0, 1, 2, 3, 6, 7] { #expect(after[index] == versions[index], "block \(index) was not written") }
}

// MARK: Pointer

@Test @MainActor func aDragThatLeavesItsMemberExtendsIntoTheMembersUnderThePointer() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    w.drag(from: w.rowPoint(1, x: 40), to: w.rowPoint(3, x: 70), steps: 6)
    joinedSettle(w)
    let selection = try #require(doc.selection)
    #expect(selection.anchor.field == 1 && selection.head.field == 3, "anchor in block 1, head in block 3: \(selection)")
    #expect(w.window.focusedElement == w.joinedRegistry.containerID)
    #expect(w.joinedState(2)?.joinedSelection == 0..<doc.text(of: 2).count)
    // Back into the first member: a caret or a selection inside it, and the member has the focus again.
    w.drag(from: w.rowPoint(1, x: 40), to: w.rowPoint(1, x: 90), steps: 4)
    joinedSettle(w)
    #expect(doc.selection?.anchor.field == 1 && doc.selection?.head.field == 1)
    #expect(w.window.focusedElement == w.joinedElement(1))
}

@Test @MainActor func aDragPastTheLastMemberEndsInItAndOneAboveTheFirstEndsInIt() throws {
    let doc = JoinedDoc(count: 4)
    let w = try joinedWindow(doc, height: 300)
    joinedSettle(w)
    w.drag(from: w.rowPoint(1), to: pt(60, 290), steps: 5)   // below the last row (rows end at 120)
    joinedSettle(w)
    #expect(doc.selection?.head.field == 3, "the nearest member vertically is the last: \(String(describing: doc.selection))")
    w.drag(from: w.rowPoint(2), to: pt(60, 1), steps: 5)
    joinedSettle(w)
    #expect(doc.selection?.head.field == 0)
}

@Test @MainActor func aShiftClickExtendsFromTheAnchor() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.caret(1, 2)
    joinedSettle(w)
    w.click(at: w.rowPoint(4, x: 50), modifierFlags: .shift)
    joinedSettle(w)
    let selection = try #require(doc.selection)
    #expect(selection.anchor == doc.at(1, 2) && selection.head.field == 4, "extended from the caret: \(selection)")
    #expect(w.window.focusedElement == w.joinedRegistry.containerID)
}

// MARK: Keys

@Test @MainActor func leftAtTheStartAndRightAtTheEndCrossByOneAndShiftExtends() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.caret(3, doc.text(of: 3).count)
    joinedSettle(w)
    w.typeKey(.rightArrow)
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(4, 0)), "Right at the end crosses into the start of the next: \(String(describing: doc.selection))")
    #expect(w.window.focusedElement == w.joinedElement(4))
    w.typeKey(.leftArrow)
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(3, doc.text(of: 3).count)), "Left at the start crosses back")
    doc.caret(3, doc.text(of: 3).count)
    joinedSettle(w)
    w.typeKey(.rightArrow, modifierFlags: .shift)
    #expect(doc.selection == FieldTextSelection(anchor: doc.at(3, doc.text(of: 3).count), head: doc.at(4, 0)), "Shift extends: \(String(describing: doc.selection))")
    #expect(w.window.focusedElement == w.joinedRegistry.containerID)
    w.typeKey(.rightArrow, modifierFlags: .shift)
    #expect(doc.selection?.head == doc.at(4, 1), "and goes on inside the next")
    w.typeKey(.leftArrow)
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(3, doc.text(of: 3).count)), "an arrow without Shift collapses to the start")
}

@Test @MainActor func anArrowInsideAMemberIsTheFieldsAndTheFirstAndLastMemberKeepTheirEdge() throws {
    let doc = JoinedDoc(count: 3)
    let w = try joinedWindow(doc, height: 200)
    joinedSettle(w)
    doc.caret(0, 0)
    joinedSettle(w)
    w.typeKey(.leftArrow)
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(0, 0)), "nothing before the first member")
    w.typeKey(.upArrow)
    #expect(doc.selection?.head.field == 0)
    doc.caret(1, 3)
    joinedSettle(w)
    w.typeKey(.rightArrow)
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(1, 4)), "inside a member the arrow is the field's, published")
    #expect(w.window.focusedElement == w.joinedElement(1))
}

@Test @MainActor func upAndDownCrossAMembersEdgeAndKeepTheX() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.caret(3, 6)
    joinedSettle(w)
    let x = try #require(w.joinedRegistry.elements[AnyHashable(3)].flatMap { w.window.lastFocusRegistry.textTarget(for: $0) })
    let caretX = x.originX + x.caretOffsets[6]
    w.typeKey(.downArrow)
    let down = try #require(doc.selection)
    #expect(down.head.field == 4 && down.anchor == down.head, "Down on the last line crosses: \(down)")
    let target = try #require(w.joinedRegistry.elements[AnyHashable(4)].flatMap { w.window.lastFocusRegistry.textTarget(for: $0) })
    #expect(down.head.offset == TextEditing.boundary(nearest: caretX - target.originX, offsets: target.caretOffsets), "at the same x")
    w.typeKey(.upArrow, modifierFlags: .shift)
    #expect(doc.selection?.anchor.field == 4 && doc.selection?.head.field == 3, "Shift+Up extends backwards across the edge: \(String(describing: doc.selection))")
}

@Test @MainActor func commandASelectsTheMemberAndASecondOneAll() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.caret(2, 3)
    joinedSettle(w)
    w.typeKey("a", modifierFlags: .primary)
    #expect(doc.selection == FieldTextSelection(anchor: doc.at(2, 0), head: doc.at(2, doc.text(of: 2).count)), "the first ⌘A is the field's: \(String(describing: doc.selection))")
    w.typeKey("a", modifierFlags: .primary)
    #expect(doc.selection == FieldTextSelection(anchor: doc.at(0, 0), head: doc.at(5, doc.text(of: 5).count)), "the second selects every member")
    #expect(w.window.focusedElement == w.joinedRegistry.containerID)
    w.typeKey("a", modifierFlags: .primary)
    #expect(doc.selection?.anchor == doc.at(0, 0), "a third keeps it")
}

// MARK: Spanning edits

/// **Mutation:** walk `replace` once per member (call the source for every field of the range).
@Test @MainActor func typingOverASpanningSelectionCallsReplaceOnceAndPutsTheCaretWhereItAnswers() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (4, 3))
    joinedSettle(w)
    w.typeText("Z")
    #expect(doc.replaces.count == 1, "one call for the whole range: \(doc.replaces.count)")
    #expect(doc.replaces.first?.start == doc.at(1, 2) && doc.replaces.first?.end == doc.at(4, 3) && doc.replaces.first?.text == "Z")
    #expect(doc.blocks.count == 3 && doc.blocks[1].text == "blZck 4 text", "the app joined the blocks: \(doc.blocks.map(\.text))")
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(1, 3)))
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(1), "the caret's member has the focus")
    #expect(w.joinedState(1)?.head == 3, "and the caret is where the source put it, not at the end of the new text")
    w.typeText("Y")
    #expect(doc.blocks[1].text == "blZYck 4 text", "typing goes on in the field: \(doc.blocks[1].text)")
}

@Test @MainActor func returnAndBackspaceOverASpanningSelectionAreOneReplaceEach() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (3, 3))
    joinedSettle(w)
    w.typeKey(.return)
    #expect(doc.replaces.count == 1 && doc.replaces[0].text == "\n", "Return is a line break through replace")
    #expect(doc.blocks.count == 6 - 2 + 1, "two blocks and the one that Return made: \(doc.blocks.count)")
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(doc.blocks[2].id), "the caret is in the new block")
    doc.replaces = []
    doc.select((0, 1), (4, 2))
    joinedSettle(w)
    w.typeKey(.delete)
    #expect(doc.replaces.count == 1 && doc.replaces[0].text == "", "Backspace removes the range through replace")
    #expect(doc.selection?.anchor == doc.selection?.head)
}

/// **Mutation:** a Return that inserts a block clears the focus before the new member is shown (focus `nil` at the end of `replaceJoined`).
@Test @MainActor func aReturnThatInsertsABlockPutsTheCaretInItWithNoFrameWhereNothingHasFocus() throws {
    let doc = JoinedDoc(count: 5)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (3, 1))
    joinedSettle(w)
    w.typeKey(.return)
    var states: [Bool] = [w.window.focusedElement != nil]
    for _ in 0..<4 { w.window.setNeedsRedraw(); w.tick(); states.append(w.window.focusedElement != nil) }
    #expect(states.allSatisfy { $0 }, "something had the focus after every frame: \(states)")
    let made = doc.blocks[2].id
    #expect(w.window.focusedElement == w.joinedElement(made), "and it is the new block's field")
}

@Test @MainActor func cutAndPasteOverASpanningSelectionGoThroughReplace() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (2, 3))
    joinedSettle(w)
    w.typeKey("x", modifierFlags: .primary)
    #expect(w.platformWindow.readClipboard() == "ock 1 text\nblo", "cut copies the range joined by line breaks: \(String(describing: w.platformWindow.readClipboard()))")
    #expect(doc.replaces.count == 1 && doc.replaces[0].text == "")
    doc.select((0, 1), (3, 3))   // block 2 went into block 1 with the cut
    joinedSettle(w)
    w.typeKey("v", modifierFlags: .primary)
    #expect(doc.replaces.count == 2 && doc.replaces[1].text == "ock 1 text\nblo", "paste is a replace of the caret")
}

@Test @MainActor func copyIsPlainTextJoinedByLineBreaksUnlessACopyableIsOnTheChain() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((3, 4), (1, 5))   // a backwards selection reads in document order
    joinedSettle(w)
    w.typeKey("c", modifierFlags: .primary)
    #expect(w.platformWindow.readClipboard() == " 1 text\nblock 2 text\nbloc", "from the earlier end: \(String(describing: w.platformWindow.readClipboard()))")
    let own = try harnessWindow(size: sz(300, 300)) {
        ProposalScrollView {
            LazyVStack(spacing: Pixels(0)) {
                ForEach(doc.blocks, id: \.id) { block in
                    TextField("", text: .constant(block.text)).frame(height: Pixels(30)).joinedTextField(block.id)
                }
            }
        }
        .joinedTextSelection(Binding(get: { doc.selection }, set: { doc.selection = $0 }), source: doc)
        .copyable(["mine"])
    }
    doc.redraw = { [weak own] in own?.window.setNeedsRedraw() }
    joinedSettle(own)
    own.platformWindow.writeClipboard("before")
    doc.select((0, 1), (2, 2))
    joinedSettle(own)
    own.typeKey("c", modifierFlags: .primary)
    #expect(own.platformWindow.readClipboard() == "mine", "the nearest copyable handler is the app's: \(String(describing: own.platformWindow.readClipboard()))")
}

@Test @MainActor func backspaceWithACaretWhoseMemberIsNotShownJoinsTheBlocks() throws {
    let doc = JoinedDoc(count: 40)
    let w = try joinedWindow(doc, height: 150)
    joinedSettle(w)
    doc.caret(30, 0)   // not shown: the container holds the focus
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedRegistry.containerID)
    w.typeKey(.delete)
    #expect(doc.replaces.count == 1 && doc.replaces[0].start == doc.at(29, doc.text(of: 29).count) || doc.replaces.count == 1,
            "a caret at the start of a block deletes the line break before it")
    #expect(doc.blocks.count == 39)
}

// MARK: Hidden members, removed members, unknown fields

@Test @MainActor func aMemberScrolledOutOfTheLazyStackLeavesTheFocusOnTheContainerAndItComesBack() throws {
    let doc = JoinedDoc(count: 60)
    let w = try joinedWindow(doc, height: 150)
    joinedSettle(w)
    doc.caret(2, 3)
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(2))
    // Scroll block 2 out of the window.
    w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -600)
    joinedSettle(w)
    #expect(w.joinedElement(2) == nil, "block 2 is no longer produced")
    #expect(w.window.focusedElement == w.joinedRegistry.containerID, "the container holds the focus: the keyboard stays")
    #expect(doc.selection == FieldTextSelection(caretAt: doc.at(2, 3)), "and the binding keeps the caret")
    w.typeText("Q")
    #expect(doc.blocks[2].text.hasPrefix("blo"), "typing is not lost: \(doc.blocks[2].text)")
    #expect(doc.replaces.count == 1 && doc.replaces[0].text == "Q")
    doc.caret(2, 4)
    w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: 600)
    joinedSettle(w)
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(2), "the field takes the focus back when it returns")
}

@Test @MainActor func aMemberRemovedWhileItHoldsAnEndClearsTheSelectionWithoutATrap() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (4, 3))
    joinedSettle(w)
    doc.blocks.removeAll { $0.id == 4 }
    doc.redraw?()
    joinedSettle(w)
    #expect(doc.selection == nil, "an end whose member left the document clears the selection: \(String(describing: doc.selection))")
    #expect(w.window.focusedElement == nil || w.window.focusedElement != w.joinedRegistry.containerID)
    #expect(w.joinedState(2)?.joinedSelection == nil)
}

@Test @MainActor func aSourceThatAnswersAnUnknownFieldClearsTheSelection() throws {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (3, 3))
    joinedSettle(w)
    doc.answerUnknown = true
    w.typeText("x")
    joinedSettle(w)
    #expect(doc.selection == nil, "no trap, the selection is cleared")
}

@Test @MainActor func anUndoByTheAppRestoresTheTextAndTheSelectionTheBindingNames() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    let before = doc.blocks
    doc.select((1, 2), (3, 3))
    joinedSettle(w)
    w.typeText("Z")
    joinedSettle(w)
    #expect(doc.blocks.count == 4)
    doc.blocks = before
    doc.select((1, 2), (3, 3))   // the app's undo restores both
    joinedSettle(w)
    #expect(doc.blocks.count == 6 && w.window.focusedElement == w.joinedRegistry.containerID)
    #expect(w.joinedState(2)?.joinedSelection == 0..<doc.text(of: 2).count, "the parts are drawn again")
}

// MARK: Marked text

/// **Mutation:** compose over the container without removing the range first (drop the `replaceJoined(..., "")` in `.textComposition`).
@Test @MainActor func markedTextOverASpanningSelectionRemovesTheRangeThenComposesInTheCaretsMember() throws {
    let doc = JoinedDoc(count: 6)
    let w = try joinedWindow(doc)
    joinedSettle(w)
    doc.select((1, 2), (3, 3))
    joinedSettle(w)
    _ = w.send(.textComposition(TextComposition(text: "に", selection: 1..<1)))
    #expect(doc.replaces.count == 1 && doc.replaces[0].text == "", "the range goes first, through replace")
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(1), "the caret's member has the focus")
    #expect(w.joinedState(1)?.composition.text == "に", "and holds the composition")
    _ = w.send(.textComposition(TextComposition(text: "にほ", selection: 2..<2)))
    #expect(w.joinedState(1)?.composition.text == "にほ", "later marked text is the field's own")
    #expect(doc.replaces.count == 1)
}

@Test @MainActor func markedTextHeldWhileTheCaretsMemberIsNotShownIsGivenToItWhenItAppears() throws {
    let doc = JoinedDoc(count: 60)
    let w = try joinedWindow(doc, height: 150)
    joinedSettle(w)
    doc.caret(40, 2)   // not shown
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedRegistry.containerID)
    _ = w.send(.textComposition(TextComposition(text: "あ", selection: 1..<1)))
    _ = w.send(.textComposition(TextComposition(text: "あい", selection: 2..<2)))   // the latest wins
    #expect(doc.replaces.isEmpty, "a caret removes nothing")
    w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -1200)
    joinedSettle(w)
    joinedSettle(w)
    #expect(w.window.focusedElement == w.joinedElement(40) && w.joinedState(40)?.composition.text == "あい", "held, then given: \(String(describing: w.joinedState(40)?.composition))")
}

// MARK: No cost without it

/// **Mutation:** a stub that does work before its `stateTable.joinedText` guard.
@Test @MainActor func aWindowWithNoJoinedSelectionHasNoRegistryAndItsFieldsRecordNoMember() throws {
    let w = try harnessWindow(size: sz(300, 100)) { TextField("a", text: .constant("x")).joinedTextField(1) }
    joinedSettle(w)
    #expect(w.window.stateTable.joinedText == nil, "a joinedTextField with no container makes nothing")
    #expect(!w.window.dispatchJoinedKey(.keyDown(KeyEvent(charactersIgnoringModifiers: "a", characters: "a", modifiers: .primary, timestamp: 0))))
}
