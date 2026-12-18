import Foundation
import MetalUICore
import MetalUIPlatform
@testable import MetalUI
import MetalUITesting
import Testing

// iOS stage 2, Task 5 (`UT-D`, record 507): the client of a `TextField`, a vertical `TextField`, a `TextEditor` and a `SecureField`,
// driven through the `TextInputClient` calls UIKit makes on a headless window that hosts text input. Each test names the mutation
// that reddens it.

private enum Kind { case field, vertical, editor, secure }

@MainActor private final class Box {
    var text: String
    /// What the controlled field stores for an edit: `nil` rejects it.
    var accepts: (String) -> String? = { $0 }
    var submits = 0
    var deletes = 0
    var returns = 0
    var handlesReturn = false
    var handlesDelete = false
    init(_ text: String) { self.text = text }
}

@MainActor private struct Fixture {
    let w: TestWindow
    let client: TextFieldClient
    let box: Box
    let runtime: TextInputRuntime
    var host: HeadlessPlatformWindow { w.platformWindow }
    var changes: [TextInputChange] { host.textInputChanges }
}

@MainActor private func settle(_ w: TestWindow) async throws {
    try await w.runUntilIdle()
    for _ in 0..<2 { w.window.setNeedsRedraw(); w.tick() }
}

@MainActor private func fixture(_ kind: Kind, _ initial: String, width: Float = 300, scale: Double = 1) async throws -> Fixture {
    let box = Box(initial)
    let binding = Binding(get: { box.text }, set: { if let stored = box.accepts($0) { box.text = stored } })
    let options = HeadlessPlatformWindow.Options(accessibilityClientActive: false, hostsTextInput: true)
    let size = sz(300, 200)
    let w: TestWindow
    switch kind {
    case .field:
        w = try harnessWindow(size: size, options: options) {
            TextField("Name", text: binding).onSubmit { box.submits += 1 }.frame(width: Pixels(width), height: Pixels(30))
                .scaleEffect(scale)
                .onKeyPress(.delete) { box.deletes += 1; return box.handlesDelete ? .handled : .ignored }
                .onKeyPress(.return) { box.returns += 1; return box.handlesReturn ? .handled : .ignored }
        }
    case .vertical:
        w = try harnessWindow(size: size, options: options) {
            TextField("Name", text: binding, axis: .vertical).onSubmit { box.submits += 1 }
                .frame(width: Pixels(width), height: Pixels(100)).scaleEffect(scale)
                .onKeyPress(.delete) { box.deletes += 1; return box.handlesDelete ? .handled : .ignored }
                .onKeyPress(.return) { box.returns += 1; return box.handlesReturn ? .handled : .ignored }
        }
    case .editor:
        w = try harnessWindow(size: size, options: options) {
            TextEditor("Notes", text: binding).frame(width: Pixels(width), height: Pixels(100)).scaleEffect(scale)
                .onKeyPress(.delete) { box.deletes += 1; return box.handlesDelete ? .handled : .ignored }
                .onKeyPress(.return) { box.returns += 1; return box.handlesReturn ? .handled : .ignored }
        }
    case .secure:
        w = try harnessWindow(size: size, options: options) {
            SecureField("Password", text: binding).frame(width: Pixels(width), height: Pixels(30)).scaleEffect(scale)
                .onKeyPress(.delete) { box.deletes += 1; return box.handlesDelete ? .handled : .ignored }
                .onKeyPress(.return) { box.returns += 1; return box.handlesReturn ? .handled : .ignored }
        }
    }
    w.click(at: pt(150, 100))
    try await settle(w)
    let runtime = try #require(w.window.stateTable.textInput)
    let client = try #require(runtime.client as? TextFieldClient, "the focused field has a field client")
    return Fixture(w: w, client: client, box: box, runtime: runtime)
}

private func approx(_ a: Bounds<Pixels>, _ b: Bounds<Pixels>, _ tolerance: Float = 0.51) -> Bool {
    abs(a.origin.x.value - b.origin.x.value) <= tolerance && abs(a.origin.y.value - b.origin.y.value) <= tolerance
        && abs(a.size.width.value - b.size.width.value) <= tolerance && abs(a.size.height.value - b.size.height.value) <= tolerance
}

/// The selection fills of the last frame (the accent at 0.3), top to bottom then left to right.
@MainActor private func paintedSelection(_ w: TestWindow) -> [Bounds<Pixels>] {
    w.allRects.filter { abs($0.background.a - 0.3) < 0.02 }
        .map { Bounds(origin: Point(x: Pixels($0.bounds.origin.x), y: Pixels($0.bounds.origin.y)),
                      size: Size(width: Pixels($0.bounds.size.width), height: Pixels($0.bounds.size.height))) }
        .sorted { ($0.origin.y.value, $0.origin.x.value) < ($1.origin.y.value, $1.origin.x.value) }
}

// MARK: The document

/// L3: `teh ` arrives as three inserts, a replace of the word and an insert, with rectangles asked between. One document, and the
/// correction is one undo step (the space is the group before it).
/// **Mutation:** record the replace as typing (`.typing` in `TextEditing.replace`): the two undos then leave "te".
@Test @MainActor func aCorrectionReplacesTheRangeAndIsOneUndoStep() async throws {
    let f = try await fixture(.field, "")
    for letter in ["t", "e", "h"] {
        f.client.insertText(letter)
        _ = f.client.caretRect(at: f.client.length)
        _ = f.client.selectionRects(for: 0..<f.client.length)
    }
    #expect(f.box.text == "teh" && f.client.text(in: 0..<f.client.length) == "teh")
    f.client.replace(0..<3, with: "the")
    f.client.insertText(" ")
    #expect(f.box.text == "the " && f.client.selection == 4..<4, "\(f.box.text.debugDescription) \(f.client.selection)")
    f.client.perform(.undo)
    #expect(f.box.text == "the", "the first undo is the space: \(f.box.text.debugDescription)")
    try await settle(f.w)
    f.client.perform(.undo)
    try await settle(f.w)
    #expect(f.box.text == "teh", "the correction undone whole: \(f.box.text.debugDescription)")
    #expect(f.changes.isEmpty || !f.changes.contains(.marked))
}

/// The rectangle asked for inside the call that typed the letter is where the next frame puts the caret.
/// **Mutation:** lay the text out from `target.text` (the last frame's) in `TextFieldClient.now`.
@Test @MainActor func theCaretRectangleFollowsTheTextAsEditedBeforeAnyFrame() async throws {
    for kind in [Kind.field, .vertical, .editor] {
        let f = try await fixture(kind, "ab")
        let before = f.client.caretRect(at: f.client.length)
        f.client.insertText("mmmm")
        let during = f.client.caretRect(at: f.client.length)
        #expect(during.origin.x.value >= before.origin.x.value + 20, "\(kind): the caret moved right of \(before.origin.x.value): \(during.origin.x.value)")
        try await settle(f.w)
        let after = f.client.caretRect(at: f.client.length)
        #expect(approx(during, after), "\(kind): \(during) then \(after)")
    }
}

/// **Mutation:** return grapheme offsets as UTF-16 (`TextInputOffsets.utf16(_:)` answers its argument).
@Test @MainActor func offsetsAreUTF16AndEveryEditLandsOnGraphemes() async throws {
    let text = "a\u{1F44D}\u{1F3FD}b e\u{301}"   // a, thumbs up with a skin tone (two scalars, four units), b, space, e with an accent
    let f = try await fixture(.field, text)
    #expect(f.client.length == text.utf16.count && f.client.length == 9, "\(f.client.length)")
    f.client.setSelection(1..<5)
    #expect(f.client.selection == 1..<5 && f.client.text(in: 1..<5) == "\u{1F44D}\u{1F3FD}")
    f.client.setSelection(2..<4)
    #expect(f.client.selection == 1..<5, "a selection inside a cluster covers it: \(f.client.selection)")
    #expect(f.client.offset(from: 0, moving: .right, by: 1) == 1)
    #expect(f.client.offset(from: 1, moving: .right, by: 1) == 5, "one step over a cluster")
    #expect(f.client.offset(from: 5, moving: .left, by: 1) == 1)
    #expect(f.client.characterRange(containing: 2) == 1..<5)
    #expect(f.client.characterRange(containing: 8) == 7..<9, "the accented e is one character")
    #expect(f.client.closestOffset(to: f.client.caretRect(at: 5).origin) == 5)
    #expect(f.client.caretRect(at: 3) == f.client.caretRect(at: 1), "inside a cluster is at its start")
    f.client.replace(1..<5, with: "x")
    #expect(f.box.text == "axb e\u{301}", "\(f.box.text.debugDescription)")
    try await settle(f.w)
    #expect(f.client.selection == 2..<2, "\(f.client.selection)")
}

// MARK: Backspace, Return

/// L5: a caret Backspace is the selection of the grapheme before it and `deleteBackward()`. The selection is dropped, so it is the key
/// a caret makes: three of them are one undo group.
/// **Mutation:** do not restore the caret (leave the one-grapheme selection standing in `deleteBackward`).
@Test @MainActor func theDeleteSelectionIsDroppedBeforeTheKey() async throws {
    let f = try await fixture(.field, "abcdef")
    for _ in 0..<3 {
        let caret = f.client.selection.upperBound
        f.client.setSelection((caret - 1)..<caret)
        f.client.deleteBackward()
    }
    #expect(f.box.text == "abc" && f.client.selection == 3..<3, "\(f.box.text.debugDescription) \(f.client.selection)")
    try await settle(f.w)
    f.client.perform(.undo)
    try await settle(f.w)
    #expect(f.box.text == "abcdef", "three Backspaces are one undo group: \(f.box.text.debugDescription)")
}

/// A selection UIKit made for another reason is not a Backspace's: any call between forgets it, and a longer range is deleted whole.
/// **Mutation:** drop the `selection == (caret - 1)..<caret` check in `deleteBackward`.
@Test @MainActor func aSelectionThatIsNotACaretsBackspaceIsDeletedAsASelection() async throws {
    let f = try await fixture(.field, "hello world")
    f.client.setSelection(6..<11)   // a word-deleting hold
    f.client.deleteBackward()
    #expect(f.box.text == "hello ")
    try await settle(f.w)
    f.client.setSelection(4..<5)    // the caret was at 6, not 5: a real selection
    f.client.deleteBackward()
    #expect(f.box.text == "hell ", "\(f.box.text.debugDescription)")
    try await settle(f.w)
    f.client.setSelection(3..<4)    // looks like the first half of a Backspace at 4
    _ = f.w.window.handleInput(.keyDown(KeyEvent(charactersIgnoringModifiers: TextEditing.rightArrow, characters: TextEditing.rightArrow,
                                                 modifiers: .shift, timestamp: f.w.window.lastTick)))
    #expect(f.client.selection == 3..<5, "\(f.client.selection)")
    f.client.deleteBackward()       // the selection is not the one-grapheme one: it is deleted whole
    #expect(f.box.text == "hel", "\(f.box.text.debugDescription)")
}

/// SwiftUI's `deleteBackward` at the start of a block does not reach `onKeyPress`; MetalUI's does (divergence 1165), so a block
/// editor can join blocks there.
/// **Mutation:** send nothing from `deleteBackward` when nothing is deletable.
@Test @MainActor func aBackspaceAtOffsetZeroReachesOnKeyPress() async throws {
    let f = try await fixture(.field, "abc")
    f.client.setSelection(0..<0)
    f.client.deleteBackward()
    #expect(f.box.deletes == 1 && f.box.text == "abc", "\(f.box.deletes) \(f.box.text)")
    f.box.handlesDelete = true
    f.client.setSelection(2..<2)
    f.client.deleteBackward()
    #expect(f.box.deletes == 2 && f.box.text == "abc", "a handled Backspace deletes nothing: \(f.box.text)")
}

/// **Mutation:** insert the line break without sending Return (`insertText` sends `.textInput("\n")`).
@Test @MainActor func returnIsAKeyAndEachKindDoesWhatItDoes() async throws {
    let single = try await fixture(.field, "abc")
    single.client.insertText("\n")
    #expect(single.box.submits == 1 && single.box.returns == 1 && single.box.text == "abc", "a field submits: \(single.box.submits)")
    for kind in [Kind.vertical, .editor] {
        let f = try await fixture(kind, "abc")
        f.client.insertText("\n")
        #expect(f.box.text == "abc\n" && f.box.returns == 1, "\(kind): \(f.box.text.debugDescription)")
        f.box.handlesReturn = true
        f.client.insertText("\n")
        #expect(f.box.text == "abc\n", "\(kind): a handled Return changes nothing")
    }
}

/// **A software Return in a vertical field is a line break and no submit; a hardware Return submits** (`UT-I`, `IOS-P5`): the client's
/// `insertText("\n")` reaches the core while `isServingHost` is true, and `textKeyIsFromTheSoftwareKeyboard` reads it there. T10's
/// tests set the flag by hand; this one goes through the real client. **Mutation:** clear the flag before the key (`isServingHost = false`
/// at the top of `send`): the client's Return submits and inserts nothing.
@Test @MainActor func aSoftwareReturnThroughTheClientBreaksALineInAVerticalFieldAndSubmitsNothing() async throws {
    let f = try await fixture(.vertical, "abc")
    #expect(f.runtime.isServingHost == false)
    f.client.insertText("\n")
    #expect(f.box.text == "abc\n" && f.box.submits == 0, "software: \(f.box.text.debugDescription), \(f.box.submits) submits")
    #expect(f.runtime.isServingHost == false, "the flag is back after the call")
    try await settle(f.w)
    f.w.typeKey(.return)   // the host passed a hardware key on
    #expect(f.box.submits == 1 && f.box.text == "abc\n", "hardware: \(f.box.text.debugDescription), \(f.box.submits) submits")
}

// MARK: The host's view of a frame

/// An edit the app rejects or rewrites is reported at the next frame; one it keeps is not.
/// **Mutation:** compare nothing in `syncTextInputClient` for text (drop `.text` from the snapshot's change), or send no report.
@Test @MainActor func aRejectedEditIsReportedToTheHost() async throws {
    let f = try await fixture(.field, "hello")
    f.client.insertText("!")
    try await settle(f.w)
    #expect(f.changes.isEmpty, "an edit the app kept is not reported: \(f.changes)")
    f.box.accepts = { $0.contains("?") ? nil : $0 }
    f.client.insertText("?")
    try await settle(f.w)
    #expect(f.box.text == "hello!" && f.changes.contains { $0.contains(.text) }, "rejected: \(f.changes) \(f.box.text)")
    let rejected = f.changes.count
    f.box.accepts = { $0.uppercased() }
    f.client.insertText("x")
    try await settle(f.w)
    #expect(f.box.text == "HELLO!X" && f.changes.count > rejected, "rewritten: \(f.changes) \(f.box.text)")
    #expect(f.client.text(in: 0..<f.client.length) == "HELLO!X")
}

/// UIKit aborts a composition if the document changes under it: a frame that shows what UIKit set reports nothing.
/// **Mutation:** leave the snapshot as it was before the call (drop the `reported` update at the end of `serve`).
@Test @MainActor func aFrameThatShowsWhatUIKitSetReportsNothing() async throws {
    let f = try await fixture(.field, "hello")
    f.client.setMarkedText("ni", selected: 2..<2)
    #expect(f.client.markedRange == 5..<7 && f.client.text(in: 0..<7) == "helloni" && f.client.selection == 7..<7)
    for _ in 0..<3 { try await settle(f.w) }
    #expect(f.changes.isEmpty, "composing: \(f.changes)")
    f.client.setMarkedText("\u{4F60}", selected: 1..<1)
    try await settle(f.w)
    #expect(f.changes.isEmpty && f.client.markedRange == 5..<6, "\(f.changes) \(String(describing: f.client.markedRange))")
    f.client.unmarkText()
    try await settle(f.w)
    #expect(f.box.text == "hello\u{4F60}" && f.client.markedRange == nil && f.changes.isEmpty,
            "\(f.box.text.debugDescription) \(f.changes)")
}

/// Marked text inside a range UIKit replaces.
/// **Mutation:** replace in the document's offsets while composing (skip the map to the field's text).
@Test @MainActor func aReplaceOverMarkedTextCommitsInPlaceOfIt() async throws {
    let f = try await fixture(.field, "ab cd")
    f.client.setSelection(2..<2)
    f.client.setMarkedText("xy", selected: 2..<2)
    #expect(f.client.text(in: 0..<f.client.length) == "abxy cd")
    f.client.replace(2..<4, with: "ZZ")
    #expect(f.box.text == "abZZ cd" && f.client.markedRange == nil, "\(f.box.text.debugDescription)")
    f.client.setMarkedText("p", selected: 1..<1)
    f.client.replace(5..<7, with: "!")   // after the marked text: "abZZp cd" -> the field's " c"
    #expect(f.box.text.hasPrefix("abZZ"), "\(f.box.text.debugDescription)")
}

// MARK: Geometry equals the painter's

private func compare(_ painted: [Bounds<Pixels>], _ client: [TextInputSelectionRect], _ label: String) {
    #expect(painted.count == client.count && !painted.isEmpty, "\(label): painted \(painted.count), client \(client.count)")
    for (p, c) in zip(painted, client) { #expect(approx(p, c.rect), "\(label): painted \(p) client \(c.rect)") }
    #expect(client.first?.containsStart == true && client.last?.containsEnd == true)
}

/// **Mutation:** build the rectangles from the line's offsets minus one (`LiveTextLayout.rects`).
@Test @MainActor func selectionRectanglesAreThePaintedOnes() async throws {
    let one = try await fixture(.field, "hello wonderful world")
    one.client.setSelection(3..<14)
    try await settle(one.w)
    compare(paintedSelection(one.w), one.client.selectionRects(for: 3..<14), "one line")

    let wrapped = try await fixture(.editor, "the quick brown fox jumps over the lazy dog and keeps running far away", width: 120)
    wrapped.client.setSelection(8..<50)
    try await settle(wrapped.w)
    let rects = wrapped.client.selectionRects(for: 8..<50)
    #expect(rects.count >= 3)
    compare(paintedSelection(wrapped.w), rects, "wrapped")

    let scrolled = try await fixture(.field, "a long line of text that goes well past the narrow field", width: 80)
    scrolled.client.setSelection(45..<55)
    try await settle(scrolled.w)
    let fieldLeft = scrolled.client.visibleBounds?.origin.x.value ?? 0
    let rect = scrolled.client.selectionRects(for: 45..<55).first?.rect
    #expect(rect.map { $0.origin.x.value >= fieldLeft - 1 } == true, "the selection is scrolled into the field: \(String(describing: rect))")
    compare(paintedSelection(scrolled.w), scrolled.client.selectionRects(for: 45..<55), "scrolled")

    let scaled = try await fixture(.field, "hello wonderful world", scale: 1.5)
    scaled.client.setSelection(3..<14)
    try await settle(scaled.w)
    compare(paintedSelection(scaled.w), scaled.client.selectionRects(for: 3..<14), "scaled parent")
    let unscaled = one.client.selectionRects(for: 3..<14)[0].rect, bigger = scaled.client.selectionRects(for: 3..<14)[0].rect
    #expect(bigger.size.width.value > unscaled.size.width.value * 1.3, "\(bigger) against \(unscaled)")
}

/// **Mutation:** map a point through the identity (skip the hitbox's inverse in `boundary(at:)`).
@Test @MainActor func aPointInAScaledFieldHitsTheRightBoundary() async throws {
    let f = try await fixture(.field, "hello wonderful world", scale: 1.5)
    for offset in [0, 5, 6, 14, 21] {
        let caret = f.client.caretRect(at: offset)
        let point = Point(x: caret.origin.x, y: Pixels(caret.origin.y.value + caret.size.height.value / 2))
        #expect(f.client.closestOffset(to: point) == offset, "\(offset): \(f.client.closestOffset(to: point))")
    }
}

@Test @MainActor func aRightToLeftLineHasPaintedRectangles() async throws {
    let f = try await fixture(.field, "\u{5E9}\u{5DC}\u{5D5}\u{5DD} \u{5E2}\u{5D5}\u{5DC}\u{5DD}")
    f.client.setSelection(0..<f.client.length)
    try await settle(f.w)
    let rects = f.client.selectionRects(for: 0..<f.client.length)
    #expect(rects.count == 1 && rects[0].rect.size.width.value > 10, "\(rects)")
    let painted = paintedSelection(f.w)
    #expect(painted.count == 1 && approx(painted[0], rects[0].rect), "\(painted) \(rects)")
}

/// Lines: the vertical moves use the line model the keys use.
/// **Mutation:** treat up and down as left and right in `offset(from:moving:by:)`.
@Test @MainActor func upAndDownMoveWholeLinesAtTheStartingX() async throws {
    let f = try await fixture(.editor, "alpha\nbe\ngamma delta")
    let x = f.client.caretRect(at: 4).origin.x.value
    let down = f.client.offset(from: 4, moving: .down, by: 1)
    #expect(down == 8, "the short line's end: \(down)")
    #expect(f.client.offset(from: 4, moving: .down, by: 2) != 8)
    #expect(f.client.offset(from: 4, moving: .up, by: 1) == 0, "past the first line goes to the start")
    #expect(f.client.offset(from: 10, moving: .down, by: 1) == f.client.length)
    #expect(f.client.lineRange(containing: 7) == 6..<8)
    #expect(f.client.lineRange(containing: 0) == 0..<5)
    #expect(x > 0)
    #expect(f.client.boundingRect(for: 0..<f.client.length).size.height.value > 3 * 10)
}

// MARK: Secure, commands, ending

/// **Mutation:** return the real text from `text(in:)` of a secure field (use `target.text` for `display`).
@Test @MainActor func aSecureFieldOffersNoPlaintextAndNoMarkedText() async throws {
    let f = try await fixture(.secure, "secret")
    #expect(f.client.text(in: 0..<f.client.length) == String(repeating: "\u{2022}", count: 6) && f.client.traits.isSecure)
    f.client.setSelection(0..<6)
    #expect(!f.client.canPerform(.copy) && !f.client.canPerform(.cut))
    f.w.platformWindow.clipboard = "keep"
    f.client.perform(.copy)
    #expect(f.w.platformWindow.clipboard == "keep")
    f.client.setMarkedText("ab", selected: 2..<2)
    #expect(f.client.markedRange == nil && f.box.text == "ab", "the marked text is typed: \(f.box.text.debugDescription)")
    #expect(f.client.length == 2)
}

/// **Mutation:** `perform(.paste)` sends no key.
@Test @MainActor func theEditMenuRunsTheKeyPath() async throws {
    let f = try await fixture(.field, "hello world")
    #expect(f.client.canPerform(.selectAll) && !f.client.canPerform(.cut) && f.client.canPerform(.select))
    f.client.perform(.selectAll)
    #expect(f.client.selection == 0..<11 && f.client.canPerform(.cut) && f.client.canPerform(.copy))
    f.client.perform(.copy)
    #expect(f.w.platformWindow.clipboard == "hello world")
    f.client.perform(.cut)
    #expect(f.box.text.isEmpty && f.w.platformWindow.clipboard == "hello world")
    try await settle(f.w)
    f.client.perform(.paste)
    #expect(f.box.text == "hello world")
    try await settle(f.w)
    f.client.setSelection(8..<8)
    f.client.perform(.select)
    #expect(f.client.selection == 6..<11, "\(f.client.selection)")
    #expect(f.client.canPerform(.undo))
    f.client.endEditing()
    try await settle(f.w)
    #expect(f.w.window.focusedElement == nil)
}
