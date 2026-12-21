import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import MetalUITestSupport
import Testing

// iOS stage 2, Task 12 (`UT-K`, record 521): the client of a joined selection, driven through the `TextInputClient` calls UIKit makes
// on a headless window that hosts text input, over `JoinedTextTests`' page of one-line fields in a lazy stack. Each test names the
// mutation that reddens it.

private let hosted = HeadlessPlatformWindow.Options(accessibilityClientActive: false, hostsTextInput: true)

@MainActor private struct Fixture {
    let w: TestWindow
    let doc: JoinedDoc
    var host: HeadlessPlatformWindow { w.platformWindow }
    var runtime: TextInputRuntime {
        guard let runtime = w.window.stateTable.textInput else { preconditionFailure("the window hosts no text input") }
        return runtime
    }
    var client: JoinedTextClient {
        guard let client = runtime.client as? JoinedTextClient else { preconditionFailure("no joined client") }
        return client
    }
    var registry: JoinedTextRegistry { w.joinedRegistry }
    func settle(_ frames: Int = 4) { joinedSettle(w, frames: frames) }
    /// The first shown member's index.
    var firstShown: Int { registry.shownFields.first.flatMap { $0.base as? Int } ?? -1 }
}

/// A page of `count` blocks, `texts` replacing some, the caret in `row` at `offset` (characters), the joined client made.
@MainActor private func fixture(count: Int = 12, height: Float = 400, texts: [Int: String] = [:], caret: (Int, Int)? = (0, 0),
                                scrolledRows: Int = 0) throws -> Fixture {
    let doc = JoinedDoc(count: count)
    for (index, text) in texts { doc.blocks[index].text = text }
    let w = try joinedWindow(doc, height: height, options: hosted)
    joinedSettle(w)
    if scrolledRows > 0 {
        w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -Float(scrolledRows) * joinedRowHeight)
        joinedSettle(w)
    }
    if let caret { doc.caret(caret.0, caret.1) }
    joinedSettle(w)
    return Fixture(w: w, doc: doc)
}

private func x(_ rect: Bounds<Pixels>) -> Float { rect.origin.x.value }
private func y(_ rect: Bounds<Pixels>) -> Float { rect.origin.y.value }

// MARK: The document

/// Row 0 "a😀b" (4 units), row 1 "cd", row 2 "é": bases 0, 5, 8. **Mutation:** count a member's offsets in Characters and not in
/// UTF-16 units, or leave the "\n" out of the prefix sum (`base += piece.length`).
@Test @MainActor func offsetsRunAcrossMembersInUTF16WithTheLineBreaksCounted() throws {
    let f = try fixture(texts: [0: "a😀b", 1: "cd", 2: "é"], caret: (0, 0))
    let c = f.client
    #expect(c.text(in: 0..<9) == "a😀b\ncd\né")
    #expect(c.length > 9)
    #expect(c.offset(from: 5, moving: .left, by: 1) == 4, "left across a line break lands at the end of the member before")
    #expect(c.offset(from: 4, moving: .right, by: 1) == 5, "right across it lands at the start of the next")
    #expect(c.offset(from: 1, moving: .right, by: 1) == 3, "a count inside the emoji rounds away")
    #expect(c.offset(from: 3, moving: .left, by: 1) == 1)
    #expect(c.characterRange(containing: 1) == 1..<3)
    #expect(c.characterRange(containing: 8) == 8..<9)
    #expect(c.anchor(at: 6).member == AnyHashable(1) && c.anchor(at: 6).offset == 1)
    #expect(y(c.caretRect(at: 5)) > y(c.caretRect(at: 4)), "the next member is on the next row")
    let rects = c.selectionRects(for: 2..<7)
    #expect(rects.count == 2 && rects[0].containsStart && !rects[0].containsEnd && rects[1].containsEnd, "\(rects)")
    #expect(y(rects[1].rect) > y(rects[0].rect))
    #expect(c.lineRange(containing: 6) == 5..<7)
}

/// Down and up keep x across members and leave the run at its ends. **Mutation:** take the neighbour's boundary at x 0.
@Test @MainActor func movingALineDownCrossesIntoTheNextMemberAtTheSameX() throws {
    let f = try fixture(texts: [0: "abcdefgh", 1: "abcdefgh"], caret: (0, 3))
    let c = f.client
    let down = c.offset(from: 3, moving: .down, by: 1)
    #expect(down == 9 + 3, "the same column of the next member: \(down)")
    #expect(abs(x(c.caretRect(at: down)) - x(c.caretRect(at: 3))) < 1)
    #expect(c.offset(from: down, moving: .up, by: 1) == 3)
    #expect(c.offset(from: 2, moving: .up, by: 1) == 0, "past the first member it is the start of the run")
    #expect(c.offset(from: c.length - 1, moving: .down, by: 1) == c.length)
}

// MARK: Selection

/// A handle dragged into the next member makes a selection that spans, held by the container. **Mutation:** write a spanning range
/// to the focused member's state and not the binding.
@Test @MainActor func draggingAHandleIntoTheNextMemberSpansThem() throws {
    let f = try fixture(texts: [0: "a😀b", 1: "cd", 2: "é"], caret: (0, 2))
    let c = f.client
    #expect(c.selection == 3..<3)
    c.setSelection(3..<7)
    #expect(f.doc.selection == FieldTextSelection(anchor: f.doc.at(0, 2), head: f.doc.at(1, 2)), "\(String(describing: f.doc.selection))")
    f.settle()
    #expect(f.registry.containerHoldsFocus(in: f.w.window), "a spanning selection is the container's")
    #expect(f.client === c, "the same document: no new client for the container")
    c.setSelection(3..<9)
    #expect(f.doc.selection?.head == f.doc.at(2, 1) && f.doc.selection?.anchor == f.doc.at(0, 2))
    c.setSelection(3..<3)
    f.settle()
    #expect(f.doc.selection == FieldTextSelection(caretAt: f.doc.at(0, 2)))
    #expect(f.w.window.focusedElement == f.w.joinedElement(0), "back in one member the focus is its")
}

/// An end whose member scrolled out of the run is clamped to the run's start for UIKit; UIKit handing the clamped number back is not
/// a move. **Mutation:** write the clamped end (anchor `position(at: lower)` whatever UIKit left unmoved).
@Test @MainActor func aClampedEndIsNotWrittenBack() throws {
    let f = try fixture(count: 50, caret: nil, scrolledRows: 20)
    let first = try #require(f.registry.shownFields.first?.base as? Int)
    #expect(first > 2, "row 0 is out of the run (first shown: \(first))")
    let shown = f.registry.shownFields.compactMap { $0.base as? Int }
    let head = shown[4]
    f.doc.select((0, 2), (head, 3))
    f.settle()
    let c = f.client
    #expect(c.selection.lowerBound == 0, "the anchor's member is above the run: \(c.selection)")
    let before = f.doc.selection
    c.setSelection(c.selection)
    #expect(f.doc.selection == before, "what UIKit was given is not a move")
    let upper = c.selection.upperBound
    c.setSelection(0..<(upper + 2))
    #expect(f.doc.selection?.anchor == f.doc.at(0, 2), "the anchor is where it was: \(String(describing: f.doc.selection))")
    #expect(f.doc.selection?.head != before?.head)
    c.setSelection(0..<(upper - 5))
    #expect(f.doc.selection?.anchor == f.doc.at(0, 2))
}

/// The same hold in the other direction: a head below the run.
@Test @MainActor func aHeadBelowTheRunKeepsItsMemberWhenTheAnchorMoves() throws {
    let f = try fixture(count: 50, caret: nil)
    f.doc.select((2, 1), (40, 4))
    f.settle()
    let c = f.client
    #expect(c.selection.upperBound == c.length, "the head's member is below the run")
    c.setSelection((c.selection.lowerBound + 1)..<c.length)
    #expect(f.doc.selection?.head == f.doc.at(40, 4), "\(String(describing: f.doc.selection))")
    #expect(f.doc.selection?.anchor.field == 2 && f.doc.selection?.anchor.offset == 2)
}

// MARK: Edits

/// A correction inside one member is that field's edit: no `replace` of the source. **Mutation:** send every edit through the source.
@Test @MainActor func aCorrectionInOneMemberIsTheFieldsOwnEdit() throws {
    let f = try fixture(texts: [1: "teh"], caret: (1, 3))
    let c = f.client
    #expect(c.text(in: 13..<16) == "teh")
    let start = 13
    c.replace(start..<(start + 3), with: "the")
    #expect(f.doc.blocks[1].text == "the" && f.doc.replaces.isEmpty, "\(f.doc.blocks[1].text) \(f.doc.replaces.count)")
    c.insertText(" ")
    #expect(f.doc.blocks[1].text == "the " && f.doc.replaces.isEmpty)
    #expect(c.selection == 17..<17)
}

/// An edit that crosses members is one `replace`. **Mutation:** replace member by member.
@Test @MainActor func anEditAcrossMembersIsOneSourceReplace() throws {
    let f = try fixture(texts: [0: "abc", 1: "def"], caret: (0, 1))
    let c = f.client
    c.replace(2..<5, with: "X")   // "c\nd"
    #expect(f.doc.replaces.count == 1)
    #expect(f.doc.replaces[0].start == f.doc.at(0, 2) && f.doc.replaces[0].end == f.doc.at(1, 1) && f.doc.replaces[0].text == "X")
    #expect(f.doc.blocks[0].text == "abXef")
    f.doc.select((0, 1), (2, 3))
    f.settle()
    f.client.insertText("Y")
    #expect(f.doc.replaces.count == 2, "typing over a spanning selection is one call")
}

/// Backspace at the start of a member arrives as a selection of the line break and a delete: the Backspace key, in that member,
/// and not a `replace` that joins the blocks. **Mutation:** treat the delete as an edit of the spanning selection.
@Test @MainActor func aBackspaceAtTheStartOfAMemberIsTheKeyAndNotAJoin() throws {
    let f = try fixture(texts: [0: "abc", 1: "def"], caret: (1, 0))
    let c = f.client
    c.setSelection(3..<4)   // UIKit selects the "\n" before the caret
    #expect(f.doc.selection?.anchor == f.doc.at(0, 3))
    c.deleteBackward()
    f.settle()
    #expect(f.doc.replaces.isEmpty, "the blocks were not joined by the client")
    #expect(f.doc.selection == FieldTextSelection(caretAt: f.doc.at(1, 0)), "\(String(describing: f.doc.selection))")
    #expect(f.doc.blocks[0].text == "abc" && f.doc.blocks[1].text == "def")
}

/// A caret Backspace inside a member is the field's. **Mutation:** the joined client deletes by `replace`.
@Test @MainActor func aBackspaceInsideAMemberIsTheFields() throws {
    let f = try fixture(texts: [0: "abc"], caret: (0, 3))
    let c = f.client
    c.setSelection(2..<3)
    c.deleteBackward()
    #expect(f.doc.blocks[0].text == "ab" && f.doc.replaces.isEmpty)
    #expect(c.selection == 2..<2)
}

/// Marked text over a spanning selection removes the selection, once, and the member the caret lands in holds the composition.
/// **Mutation:** hand the composition to the container (drop `handleInput(.textComposition)` for the pending path).
@Test @MainActor func aCompositionOverASpanningSelectionRemovesItAndLandsInTheCaretsMember() throws {
    let f = try fixture(texts: [1: "abcd", 2: "efgh"], caret: nil)
    f.doc.select((1, 2), (2, 2))
    f.settle()
    let c = f.client
    c.setMarkedText("に", selected: 1..<1)
    #expect(f.doc.replaces.count == 1 && f.doc.replaces[0].text.isEmpty)
    f.settle()
    #expect(f.doc.blocks[1].text == "abgh", "\(f.doc.blocks[1].text)")
    let after = f.client
    #expect(after === c)
    let marked = try #require(after.markedRange, "the member holds the composition")
    #expect(after.text(in: marked) == "に")
    #expect(f.w.window.focusedElement == f.w.joinedElement(1))
    after.setMarkedText("にほ", selected: 2..<2)
    #expect(after.text(in: try #require(after.markedRange)) == "にほ")
    after.unmarkText()
    #expect(f.doc.blocks[1].text == "abにほgh", "\(f.doc.blocks[1].text)")
}

// MARK: The client

/// Moving the focus between members keeps one document. **Mutation:** key the client by the focused element.
@Test @MainActor func movingBetweenMembersKeepsTheSameClient() throws {
    let f = try fixture(caret: (0, 1))
    let first = f.client
    let made = f.host.textInputClients.count
    f.w.click(at: f.w.rowPoint(2))
    f.settle()
    #expect(f.client === first && f.host.textInputClients.count == made, "no new client and no nil between")
    #expect(first.elementID == AccessibilityNodeID(try #require(f.w.joinedElement(2))))
    f.doc.select((1, 1), (3, 1))
    f.settle()
    #expect(f.client === first)
    #expect(first.elementID == AccessibilityNodeID(try #require(f.registry.containerID)), "the container's while it spans")
}

/// A held anchor still names its place after the shown run changes. **Mutation:** anchors as plain offsets (`offset(of:)` returns the
/// anchor's number), which is what a plain document's anchors are.
@Test @MainActor func aHeldAnchorResolvesAfterTheRunChanges() throws {
    let f = try fixture(count: 60, caret: (10, 1), scrolledRows: 10)
    let c = f.client
    let shown = f.registry.shownFields.compactMap { $0.base as? Int }
    let row = shown[5]
    let at = c.offset(of: TextInputAnchor(member: AnyHashable(row), offset: 3))
    let held = c.anchor(at: at)
    #expect(held.member == AnyHashable(row) && held.offset == 3)
    f.w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -4 * joinedRowHeight)
    f.settle()
    let moved = c.offset(of: held)
    #expect(moved != at, "the run moved under the anchor: \(moved) against \(at)")
    let now = f.registry.shownFields.compactMap { $0.base as? Int }
    if let index = now.firstIndex(of: row) {
        #expect(moved == c.offset(of: TextInputAnchor(member: AnyHashable(row), offset: 3)) && index < 5)
        #expect(c.text(in: moved..<(moved + 1)) == String(Array("block \(row) text")[3]))
    }
    f.w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -30 * joinedRowHeight)
    f.settle()
    #expect(c.offset(of: held) == 0, "a member above the run is at its start")
    f.w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: 80 * joinedRowHeight)
    f.settle()
    #expect(c.offset(of: held) == c.length || c.offset(of: held) > 0)
}

/// While the run scrolls nothing is reported, and once it stops the change is sent once. **Mutation:** drop the hold from the sync.
@Test @MainActor func aScrollingRunReportsOnceWhenItStops() throws {
    let f = try fixture(count: 60, caret: (10, 1), scrolledRows: 10)
    f.w.advance(by: 0.5)
    let before = f.host.textInputChanges.count
    for _ in 0..<5 {
        f.w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -2 * joinedRowHeight)
        f.w.advance(by: 1.0 / 60.0)
        f.w.advance(by: 1.0 / 60.0)
    }
    #expect(f.host.textInputChanges.count == before, "nothing is sent while the run changes: \(f.host.textInputChanges.dropFirst(before))")
    f.w.advance(by: 0.3)
    f.w.advance(by: 0.3)
    let sent = f.host.textInputChanges.dropFirst(before)
    #expect(sent.count == 1 && sent.first?.contains(.text) == true, "once, after it stops: \(sent)")
}

/// While text is marked a changed run is held until the marking ends. **Mutation:** drop the marked test in `holdsReport`.
@Test @MainActor func aRunChangeIsNotReportedWhileTextIsMarked() throws {
    let f = try fixture(count: 60, caret: (14, 1), scrolledRows: 10)
    f.client.setMarkedText("に", selected: 1..<1)
    f.settle()
    f.w.advance(by: 0.5)
    #expect(f.client.markedRange != nil)
    let before = f.host.textInputChanges.count
    f.w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -2 * joinedRowHeight)
    for _ in 0..<4 { f.w.advance(by: 0.3) }
    #expect(f.host.textInputChanges.count == before, "held while marked: \(f.host.textInputChanges.dropFirst(before))")
    f.client.unmarkText()
    for _ in 0..<2 { f.w.advance(by: 0.3) }
    #expect(f.host.textInputChanges.count > before || f.client.markedRange == nil)
}

/// The edit menu: a spanning selection copies through the container, and select-all selects the document.
@Test @MainActor func theEditMenuWorksOnASpanningSelection() throws {
    let f = try fixture(texts: [0: "abc", 1: "def"], caret: nil)
    f.doc.select((0, 1), (1, 2))
    f.settle()
    let c = f.client
    #expect(c.canPerform(.copy) && c.canPerform(.cut) && c.canPerform(.selectAll) && !c.canPerform(.undo))
    c.perform(.copy)
    #expect(f.w.platformWindow.clipboard == "bc\nde")
    c.perform(.selectAll)
    #expect(f.doc.selection?.anchor == f.doc.at(0, 0) && f.doc.selection?.head.field == 11)
}

/// A press in the gap or past an end belongs to the nearer member. **Mutation:** the first member for every point.
@Test @MainActor func aPointBelongsToTheNearerMember() throws {
    let f = try fixture(texts: [0: "abc", 1: "def", 2: "ghi"], caret: (0, 0))
    let c = f.client
    let nearRow2 = c.closestOffset(to: pt(300, joinedRowHeight * 2 + 15))
    #expect(nearRow2 == 8 + 3, "past the end of row 2's text: \(nearRow2)")
    let aboveAll = c.closestOffset(to: pt(0, -40))
    #expect(aboveAll == 0)
    #expect(c.owns(f.w.rowPoint(1)))
}

// MARK: Cost

// The allocation counter is libmalloc's (`MetalUITestSupport`, Darwin only).
#if canImport(Darwin)

/// One scroll step with the client serving costs the same through 5,000 members as through 50: the work is the shown run's.
/// **Mutation:** walk the source in `run` (`for i in 0..<hooks.count() { _ = hooks.text(hooks.field(i)) }`).
@MainActor private func stepCost(count: Int, member: Int, hostsInput: Bool = true) throws -> (allocations: Int, requests: Int) {
    let doc = JoinedDoc(count: count)
    let w = try joinedWindow(doc, height: 400, options: hostsInput ? hosted : .init(accessibilityClientActive: false))
    joinedSettle(w)
    w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -Float(member) * joinedRowHeight)
    joinedSettle(w)
    w.click(at: pt(250, 15))
    joinedSettle(w, frames: 4)
    for _ in 0..<2 {
        w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -joinedRowHeight)
        w.advance(by: 0.2)
        w.advance(by: 0.2)
    }
    w.resetFrameWork()
    let allocations = countAllocations {
        w.scroll(at: pt(100, 75), byDeltaX: 0, deltaY: -joinedRowHeight)
        w.advance(by: 0.2)
        w.advance(by: 0.2)
    } ?? -1
    if hostsInput { #expect(w.platformWindow.textInputClients.last.map { $0 is JoinedTextClient } == true) }
    return (allocations, w.frameWork.reduce(FrameWork(), +).elementRequests)
}

@Test @MainActor func aScrollStepCostsTheSameThroughFiveThousandMembersAsThroughFifty() throws {
    let small = try stepCost(count: 50, member: 25)
    let large = try stepCost(count: 5000, member: 2500)
    let smallControl = try stepCost(count: 50, member: 25, hostsInput: false)
    let largeControl = try stepCost(count: 5000, member: 2500, hostsInput: false)
    print("JOINEDCLIENTCOST small", small, "large", large, "control", smallControl, largeControl)
    #expect(small.requests == large.requests, "\(small) against \(large)")
    // What the client adds to a step (the same page with the joined selection and no host is the control; the page's own scroll cost
    // differs a little with its size).
    let addedSmall = small.allocations - smallControl.allocations, addedLarge = large.allocations - largeControl.allocations
    #expect(small.requests == smallControl.requests, "the client asks no element request")
    #expect(abs(addedSmall - addedLarge) <= 150, "the client's share of a step: \(addedSmall) against \(addedLarge)")
    #expect(addedLarge <= addedSmall + 150, "it does not grow with the document")
}

#endif

// MARK: A handle held past the edge

/// A selection handle UIKit puts below the scroller's edge band and holds still keeps scrolling the page, one push per frame, until
/// it is moved back inside or another call ends the drag. **Mutation:** tick once only (`held = nil` after the first
/// `advanceAutoscroll`).
@Test @MainActor func aHandleHeldBelowTheEdgeKeepsScrollingEveryFrame() throws {
    let f = try fixture(count: 60, height: 150, caret: (0, 0))
    func top(_ row: Int) -> Float? {
        f.w.joinedElement(row).flatMap { f.w.window.lastFocusRegistry.textTarget(for: $0) }?.metrics.map { $0.bounds.minY.value }
    }
    let lower = try #require(f.registry.shownFields.compactMap { $0.base as? Int }.first { (top($0) ?? 0) > 126 }, "a member below the band")
    let c = f.client
    let held = c.offset(of: TextInputAnchor(member: AnyHashable(lower), offset: 2))
    c.setSelection(0..<held)
    var tops: [Float] = []
    for _ in 0..<5 {
        f.w.advance(by: 1.0 / 60.0)
        if let t = top(lower) { tops.append(t) }
    }
    #expect(tops.count == 5)
    let steps = zip(tops, tops.dropFirst()).map { $0 - $1 }
    #expect(steps.allSatisfy { $0 > 0 }, "the page moves on every frame the handle is held: \(tops)")
    // Moved back inside the page: the push ends.
    let inside = c.offset(of: TextInputAnchor(member: AnyHashable(try #require(f.registry.shownFields.compactMap { $0.base as? Int }.first { 50...80 ~= (top($0) ?? 0) })), offset: 2))
    c.setSelection(0..<inside)
    f.w.advance(by: 1.0 / 60.0)
    let before = top(lower)
    for _ in 0..<3 { f.w.advance(by: 1.0 / 60.0) }
    #expect(top(lower) == before, "a handle back inside scrolls nothing")
}

/// A finger lifting ends a held handle's scroll, whether the touch ended or was cancelled. **Mutation:** the hook does nothing
/// (`touchesLifted` empty).
@MainActor @Test(arguments: [false, true]) func aLiftedFingerStopsAHeldHandlesScroll(cancelled: Bool) throws {
    let f = try fixture(count: 60, height: 150, caret: (0, 0))
    func top(_ row: Int) -> Float? {
        f.w.joinedElement(row).flatMap { f.w.window.lastFocusRegistry.textTarget(for: $0) }?.metrics.map { $0.bounds.minY.value }
    }
    let lower = try #require(f.registry.shownFields.compactMap { $0.base as? Int }.first { (top($0) ?? 0) > 126 })
    let c = f.client
    c.setSelection(0..<c.offset(of: TextInputAnchor(member: AnyHashable(lower), offset: 2)))
    for _ in 0..<2 { f.w.advance(by: 1.0 / 60.0) }
    let moving = top(lower)
    f.w.advance(by: 1.0 / 60.0)
    #expect(top(lower) != moving, "still scrolling while held")
    if cancelled { f.w.touchCancel(at: pt(50, 140)) } else { f.w.touchUp(at: pt(50, 140)) }
    f.w.advance(by: 1.0 / 60.0)
    let stopped = top(lower)
    for _ in 0..<3 { f.w.advance(by: 1.0 / 60.0) }
    #expect(top(lower) == stopped, "no scroll after the finger lifts")
}

// MARK: The caret

/// The painted caret rectangles of the last frame: one point wide, in the text's colour.
@MainActor private func caretRects(_ w: TestWindow) -> [MUIRect] {
    let text = w.window.theme[.textPrimary]
    return w.scene.rects.filter { $0.bounds.size.width == 1 && $0.background.a == text.a && $0.bounds.size.height > 8 }
}

/// **While the joined client is active the host draws the caret, so MetalUI draws none for any member** (`UT-C`, `UT-K`): the same
/// page and caret on a window with no host draws one. **Mutation:** `hostDrawsCaret(for:)` answers false for a joined client (drop its
/// `.joined` line): the hosted window then draws the member's caret as well as the host's.
@Test @MainActor func theJoinedClientsMembersDrawNoCaretOfTheirOwn() throws {
    let plain = try fixtureWindow(hosted: false)
    #expect(caretRects(plain).count == 1, "a window with no host draws the caret: \(caretRects(plain).count)")
    let f = try fixture(count: 8, caret: (1, 2))
    #expect(f.runtime.clientKind == .joined && f.runtime.client != nil)
    #expect(caretRects(f.w).isEmpty, "the host draws it: \(caretRects(f.w))")
    f.doc.caret(3, 1)   // the caret moves to another member: still none
    f.settle()
    #expect(caretRects(f.w).isEmpty, "\(caretRects(f.w))")
}

@MainActor private func fixtureWindow(hosted isHosted: Bool) throws -> TestWindow {
    let doc = JoinedDoc(count: 8)
    let w = try joinedWindow(doc, options: .init(accessibilityClientActive: false, hostsTextInput: isHosted))
    joinedSettle(w)
    doc.caret(1, 2)
    joinedSettle(w)
    return w
}
