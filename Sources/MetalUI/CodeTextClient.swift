import Foundation
import MetalUICodeBuffer
import MetalUICore
import MetalUIPlatform
import Observation

// iOS stage 2, Task 6 (`UT-A`, `UT-D`, record 507): the clients of a `CodeView` and of the terminal's `ExternalTextInput`.
//
// The code client shows UIKit the buffer as one UTF-16 document with the input method's marked text inserted where it is drawn,
// and reads **only the ranges UIKit asks for** (`CodeSnapshot` converts offsets through the rope's own counts), so a 5 MB buffer
// costs what a small one does. Rectangles come from the plan of the frame that drew the rows; a row that is not shown gets a
// rectangle above or below the visible bounds.

extension Window {
    /// A client for the `CodeView` `id`; `nil` for a target with no code session.
    func makeCodeClient(_ id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        guard target.codeSession != nil else { return nil }
        return CodeTextClient(window: self, id: id)
    }

    /// A client for the terminal `id`; `nil` for a target with no external input.
    func makeExternalClient(_ id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        guard target.external != nil else { return nil }
        return ExternalTextClient(window: self, id: id)
    }

    /// The hitbox of the text field `id` in the last frame.
    func textHostHitbox(_ id: GlobalElementID) -> Hitbox? {
        lastHitboxes.first { $0.id == id && $0.handlers.textInput != nil }
    }

    /// The text's visible rect in window points after every clip and render effect; `nil` when none of it shows.
    func textHostVisibleBounds(_ id: GlobalElementID) -> Bounds<Pixels>? {
        guard let hitbox = textHostHitbox(id) else { return nil }
        var rect = hitbox.bounds
        if let transform = hitbox.transform {
            guard let forward = transform.inverse?.inverted else { return nil }
            rect = Frame.intersect(forward.boundingBox(of: rect), transform.outerClip)
        }
        return rect.size.width.value > 0 && rect.size.height.value > 0 ? rect : nil
    }
}

/// The map between a field's own space and the window's, as its hitbox stores it (`GX-P` item 3): the identity outside every render
/// effect.
struct TextHitSpace {
    private let inverse: Homography2D?
    private let forward: Homography2D?

    @MainActor
    init(window: Window, id: GlobalElementID) {
        let transform = window.textHostHitbox(id)?.transform
        inverse = transform?.inverse
        forward = transform?.inverse?.inverted
    }

    func toWindow(_ rect: Bounds<Pixels>) -> Bounds<Pixels> { forward?.boundingBox(of: rect) ?? rect }
    func toLocal(_ point: Point<Pixels>) -> Point<Pixels> { inverse?.apply(point) ?? point }
}

private let noRect = Bounds<Pixels>(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0)))

private func union(_ rects: [Bounds<Pixels>]) -> Bounds<Pixels>? {
    guard var result = rects.first else { return nil }
    for rect in rects.dropFirst() {
        let x0 = min(result.origin.x.value, rect.origin.x.value), y0 = min(result.origin.y.value, rect.origin.y.value)
        let x1 = max(result.origin.x.value + result.size.width.value, rect.origin.x.value + rect.size.width.value)
        let y1 = max(result.origin.y.value + result.size.height.value, rect.origin.y.value + rect.size.height.value)
        result = Bounds(origin: Point(x: Pixels(x0), y: Pixels(y0)), size: Size(width: Pixels(x1 - x0), height: Pixels(y1 - y0)))
    }
    return result
}

/// The client of one `CodeView`. It holds the window weakly and finds the frame's session on the field's target on every call.
@MainActor
final class CodeTextClient: TextInputClient {
    private weak var window: Window?
    private let id: GlobalElementID
    /// The buffer version the host last saw: an edit that did not come from the host is reported when it differs.
    private var seenVersion: UInt64?

    init(window: Window, id: GlobalElementID) {
        self.window = window
        self.id = id
        if let buffer = session?.buffer {
            seenVersion = buffer.version
            watch(buffer)
        }
    }

    var elementID: AccessibilityNodeID { AccessibilityNodeID(id) }
    var kind: TextInputKind { .code }

    var traits: TextInputTraits {
        var traits = window?.lastFocusRegistry.textTarget(for: id)?.metrics?.traits ?? TextInputTraits()
        traits.isPlain = true
        return traits
    }

    // MARK: Changes the host did not make

    /// The snapshot compares the text round the selection only above 4,096 units (`TextInputSnapshot`), so an edit far away that keeps
    /// the length is not seen there: the client reports a buffer edit itself, once per version, at the next main-loop turn.
    private func watch(_ buffer: CodeBuffer) {
        withObservationTracking({ _ = buffer.version }, onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.bufferChanged(buffer) } }
        })
    }

    private func bufferChanged(_ buffer: CodeBuffer) {
        guard let window, window.stateTable.textInput?.client === self else { return }
        watch(buffer)
        guard seenVersion != buffer.version else { return }
        seenVersion = buffer.version
        guard let runtime = window.stateTable.textInput, !runtime.isServingHost else { return }
        runtime.reported = TextInputSnapshot(self, id: id)   // so the next frame reports only what it adds
        runtime.host.textInputClientDidChange(.text)
    }

    // MARK: The document

    private var session: CodeEditSession? { window?.lastFocusRegistry.textTarget(for: id)?.codeSession }

    private struct Marked {
        /// Where the marked text sits, in buffer UTF-16 units; its UTF-16 length and the text.
        let at: Int
        let length: Int
        let text: String
        /// The input method's selection in the marked text, in UTF-16 units.
        let selection: Range<Int>
    }

    private struct Now {
        let window: Window
        let session: CodeEditSession
        let snap: CodeSnapshot
        let marked: Marked?

        var length: Int { snap.utf16Count + (marked?.length ?? 0) }

        func clamp(_ doc: Int) -> Int { min(max(doc, 0), length) }

        /// A document offset as a buffer offset: the marked text collapses to where it sits.
        func buffer(_ doc: Int) -> Int {
            let p = clamp(doc)
            guard let marked else { return p }
            return p <= marked.at ? p : (p >= marked.at + marked.length ? p - marked.length : marked.at)
        }

        /// A buffer offset as a document offset: a position at the marked text's start stays before it.
        func document(_ buffer: Int) -> Int {
            let p = min(max(buffer, 0), snap.utf16Count)
            guard let marked else { return p }
            return p <= marked.at ? p : p + marked.length
        }

        func utf8(floor u16: Int) -> Int { snap.utf8Offset(ofUTF16: min(max(u16, 0), snap.utf16Count)) }

        /// The first scalar boundary at or after UTF-16 offset `u16`.
        func utf8(ceiling u16: Int) -> Int {
            let u16 = min(max(u16, 0), snap.utf16Count)
            let byte = snap.utf8Offset(ofUTF16: u16)
            guard snap.utf16Offset(ofUTF8: byte) < u16, byte < snap.utf8Count else { return byte }
            let lead = snap.byte(at: byte)
            return min(snap.utf8Count, byte + (lead < 0x80 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4))
        }

        func text(buffer range: Range<Int>) -> String {
            guard range.lowerBound < range.upperBound else { return "" }
            return snap.text(in: utf8(floor: range.lowerBound)..<utf8(ceiling: range.upperBound))
        }
    }

    private var now: Now? {
        guard let window, let session else { return nil }
        let snap = session.buffer.snapshot()
        var marked: Marked?
        if let composition = session.composition {
            let at = snap.utf16Offset(ofUTF8: session.selectionState.primarySelection.range.lowerBound)
            let offsets = TextInputOffsets(composition.text)
            let selection = offsets.utf16(min(composition.selection.lowerBound, offsets.graphemeCount)
                                          ..< min(max(composition.selection.upperBound, composition.selection.lowerBound), offsets.graphemeCount))
            marked = Marked(at: at, length: offsets.length, text: composition.text, selection: selection)
        }
        return Now(window: window, session: session, snap: snap, marked: marked)
    }

    var length: Int { now?.length ?? 0 }

    func text(in range: Range<Int>) -> String {
        guard let now else { return "" }
        let lower = now.clamp(range.lowerBound), upper = max(lower, now.clamp(range.upperBound))
        guard let marked = now.marked else { return now.text(buffer: lower..<upper) }
        var out = ""
        if lower < marked.at { out += now.text(buffer: lower..<min(upper, marked.at)) }
        let markedLower = max(lower, marked.at), markedUpper = min(upper, marked.at + marked.length)
        if markedLower < markedUpper {
            let units = Array(marked.text.utf16)
            out += String(decoding: units[(markedLower - marked.at)..<(markedUpper - marked.at)], as: UTF16.self)
        }
        if upper > marked.at + marked.length { out += now.text(buffer: max(lower, marked.at + marked.length) - marked.length..<(upper - marked.length)) }
        return out
    }

    var selection: Range<Int> {
        guard let now else { return 0..<0 }
        if let marked = now.marked { return (marked.at + marked.selection.lowerBound)..<(marked.at + marked.selection.upperBound) }
        let range = now.session.selectionState.primarySelection.range
        return now.snap.utf16Offset(ofUTF8: range.lowerBound)..<now.snap.utf16Offset(ofUTF8: range.upperBound)
    }

    var markedRange: Range<Int>? { now?.marked.map { $0.at..<($0.at + $0.length) } }

    // MARK: Edits

    private func serve(focusing: Bool = true, _ body: (Window) -> Void) {
        guard let window else { return }
        let runtime = window.stateTable.textInput
        let outer = runtime?.isServingHost ?? false
        runtime?.isServingHost = true
        if focusing, window.focusedElement != id { window.focus(id) }
        body(window)
        seenVersion = session?.buffer.version ?? seenVersion
        if let runtime, runtime.client === self { runtime.reported = TextInputSnapshot(self, id: id) }
        runtime?.isServingHost = outer
    }

    private func send(_ characters: String, modifiers: Modifiers = [], to window: Window) {
        let event = KeyEvent(charactersIgnoringModifiers: characters, characters: characters, modifiers: modifiers,
                             timestamp: window.lastTick)
        _ = window.handleInput(.keyDown(event))
        _ = window.handleInput(.keyUp(event))
    }

    func setSelection(_ range: Range<Int>) {
        serve { _ in
            guard let now = self.now else { return }
            if let marked = now.marked {   // inside the marked text the selection is the input method's
                guard range.lowerBound >= marked.at, range.upperBound <= marked.at + marked.length else { return }
                let offsets = TextInputOffsets(marked.text)
                let inside = offsets.graphemes((range.lowerBound - marked.at)..<(range.upperBound - marked.at))
                now.session.compose(TextComposition(text: marked.text, selection: inside))
                return
            }
            let lower = now.utf8(floor: range.lowerBound)
            let upper = range.isEmpty ? lower : max(lower, now.utf8(ceiling: range.upperBound))   // a caret inside a pair goes before it
            now.session.selectionState.select(lower..<upper, reveal: true)   // every other caret is replaced
        }
    }

    /// A line break is Return, which indents the new line; typed text would not.
    func insertText(_ text: String) {
        serve { window in
            if text == "\n" || text == "\r" || text == "\r\n" {
                self.send("\r", to: window)
            } else {
                _ = window.handleInput(.textInput(text))
            }
        }
    }

    /// UIKit selects the character before the caret and then deletes (L5): the key deletes that selection, or the character before a
    /// caret. The selection already ended undo coalescing, so each software Backspace is one undo step in a code view.
    func deleteBackward() {
        serve { window in self.send(TextEditing.deleteBackward, to: window) }
    }

    func replace(_ range: Range<Int>, with text: String) {
        serve { _ in
            guard let now = self.now, now.session.isEditable else { return }
            let lower16 = now.buffer(range.lowerBound), upper16 = max(lower16, now.buffer(range.upperBound))
            let state = now.session.selectionState
            let normalized = CodeEditing.normalizingLineBreaks(text, to: now.session.buffer.lineEnding.text)
            if now.marked != nil { now.session.dropComposition() }
            now.session.buffer.breakUndoCoalescing()   // a correction is a step of its own, not the typing it corrects
            state.select(now.utf8(floor: lower16)..<now.utf8(ceiling: upper16), reveal: false)
            state.replaceSelections(with: normalized, origin: .paste)   // one edit: the range is selected and replaced
            now.session.buffer.breakUndoCoalescing()
        }
    }

    func setMarkedText(_ text: String, selected: Range<Int>) {
        serve { window in
            if text.isEmpty { _ = window.handleInput(.textComposition(.none)); return }
            let inside = TextInputOffsets(text).graphemes(selected)
            _ = window.handleInput(.textComposition(TextComposition(text: text, selection: inside)))
        }
    }

    func unmarkText() {
        serve { window in
            guard let composition = self.session?.composition else { return }
            _ = window.handleInput(.textInput(composition.text))
        }
    }

    // MARK: Geometry

    var visibleBounds: Bounds<Pixels>? { window?.textHostVisibleBounds(id) }

    func owns(_ point: Point<Pixels>) -> Bool { window?.topmostHitboxOwner(at: point) == id }

    /// The rect of a caret at buffer byte `byte` in the frame's plan (points, before render effects), or one above or below the
    /// visible bounds when the row is not among the shown rows.
    private func planCaret(_ byte: Int, now: Now, markedBytes: Int? = nil) -> Bounds<Pixels> {
        let plan = now.session.plan
        let scale = Double(plan.scale)
        func rect(x: Double, top: Double) -> Bounds<Pixels> {
            Bounds(origin: Point(x: Pixels(Float(x / scale)), y: Pixels(Float(top / scale))),
                   size: Size(width: Pixels(1), height: Pixels(Float(Double(plan.pitchPx) / scale))))
        }
        var rowIndex = plan.shownFrom
        var before: CodeViewPlan.Row?   // the last shown row that ends before `byte`: a folded range's header
        while rowIndex < plan.shownTo, rowIndex < plan.rows.count {
            let row = plan.rows[rowIndex]
            rowIndex += 1
            guard !row.isVirtual else { continue }
            if row.range.lowerBound <= byte, byte <= row.range.upperBound {
                if let markedBytes, let marked = row.marked {
                    return rect(x: Double(plan.xPx(row, layoutByte: marked.at + markedBytes)), top: Double(row.top))
                }
                return rect(x: Double(plan.xPx(row, byte: byte)), top: Double(row.top))
            }
            if row.range.upperBound < byte { before = row }
        }
        if let before, let first = plan.rows[safe: plan.shownFrom], first.range.lowerBound <= byte,
           let last = plan.rows[safe: max(plan.shownTo - 1, 0)], byte <= last.range.upperBound {
            return rect(x: Double(plan.xPx(before, byte: before.range.upperBound)), top: Double(before.top))   // hidden by a fold
        }
        let firstShown = plan.rows[safe: plan.shownFrom]?.range.lowerBound ?? 0
        let above = byte < firstShown
        let top = above ? Double(plan.originY) - Double(plan.pitchPx) : Double(plan.originY + plan.heightPx)
        return rect(x: Double(plan.textOriginX), top: top)
    }

    func caretRect(at offset: Int) -> Bounds<Pixels> {
        guard let window, let now else { return noRect }
        let space = TextHitSpace(window: window, id: id)
        let doc = now.clamp(offset)
        if let marked = now.marked, doc > marked.at, doc <= marked.at + marked.length {
            let inside = String(decoding: Array(marked.text.utf16)[0..<(doc - marked.at)], as: UTF16.self)
            let byte = now.session.selectionState.primarySelection.range.lowerBound
            return space.toWindow(planCaret(byte, now: now, markedBytes: inside.utf8.count))
        }
        return space.toWindow(planCaret(now.utf8(floor: now.buffer(doc)), now: now))
    }

    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] {
        guard let window, let now else { return [] }
        let space = TextHitSpace(window: window, id: id)
        let lower = now.utf8(floor: now.buffer(range.lowerBound)), upper = max(lower, now.utf8(ceiling: now.buffer(range.upperBound)))
        guard lower < upper else { return [] }
        let plan = now.session.plan
        var rects = plan.rects(forBounds: lower..<upper)
        let shown = plan.rows[safe: plan.shownFrom]?.range.lowerBound ?? 0
        let shownEnd = plan.rows[safe: max(plan.shownTo - 1, 0)]?.range.upperBound ?? 0
        if lower < shown { rects.insert(planCaret(lower, now: now), at: 0) }
        if upper > shownEnd { rects.append(planCaret(upper, now: now)) }
        return rects.enumerated().map { index, rect in
            TextInputSelectionRect(rect: space.toWindow(rect), containsStart: index == 0, containsEnd: index == rects.count - 1,
                                   isRightToLeft: false)
        }
    }

    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> {
        union(selectionRects(for: range).map(\.rect)) ?? caretRect(at: range.lowerBound)
    }

    func closestOffset(to point: Point<Pixels>) -> Int {
        guard let window, let now, !now.session.plan.rows.isEmpty else { return 0 }
        let space = TextHitSpace(window: window, id: id)
        let byte = now.session.plan.offset(at: space.toLocal(point))
        return now.document(now.snap.utf16Offset(ofUTF8: byte))
    }

    /// Left and right count UTF-16 units and land on a grapheme boundary, reading only a window of text round the offset; up and
    /// down move buffer lines at the same byte column (a code view is monospaced), and past the first or last line go to the
    /// document's start or end, as the up and down keys do.
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int {
        guard let now else { return 0 }
        let from = now.clamp(offset)
        switch direction {
        case .right:
            let window = text(in: from..<min(now.length, from + count + 64))
            var moved = 0
            for character in window {
                guard moved < count else { break }
                moved += character.utf16.count
            }
            return min(now.length, from + max(moved, min(count, now.length - from)))
        case .left:
            let start = max(0, from - count - 64)
            var moved = 0
            for character in text(in: start..<from).reversed() {
                guard moved < count else { break }
                moved += character.utf16.count
            }
            return max(0, from - max(moved, min(count, from)))
        case .up, .down:
            let byte = now.utf8(floor: now.buffer(from))
            let point = now.snap.point(at: byte)
            let row = point.row + (direction == .up ? -count : count)
            if row < 0 { return 0 }
            if row >= now.snap.lineCount { return now.length }
            let line = now.snap.lineRange(row)
            var target = line.lowerBound + min(point.column, line.count)
            while target < line.upperBound, !now.snap.isScalarBoundary(target) { target += 1 }
            return now.document(now.snap.utf16Offset(ofUTF8: target))
        }
    }

    func characterRange(containing offset: Int) -> Range<Int> {
        guard let now, now.length > 0 else { return 0..<0 }
        let at = min(now.clamp(offset), now.length - 1)
        let start = max(0, at - 64)
        var position = start
        for character in text(in: start..<min(now.length, at + 64)) {
            let end = position + character.utf16.count
            if at < end { return max(position, start)..<end }
            position = end
        }
        return at..<(at + 1)
    }

    func lineRange(containing offset: Int) -> Range<Int> {
        guard let now else { return 0..<0 }
        let byte = now.utf8(floor: now.buffer(offset))
        let line = now.snap.lineRange(now.snap.point(at: byte).row)
        return now.document(now.snap.utf16Offset(ofUTF8: line.lowerBound))..<now.document(now.snap.utf16Offset(ofUTF8: line.upperBound))
    }

    // MARK: The edit menu

    func canPerform(_ command: TextInputCommand) -> Bool {
        guard let now else { return false }
        let hasSelection = !now.session.selectionState.primarySelection.isEmpty
        switch command {
        case .copy: return hasSelection
        case .cut: return hasSelection && now.session.isEditable
        case .paste: return now.session.isEditable && !(window?.platformWindow.clipboardTypeIdentifiers().isEmpty ?? true)
        case .select: return !hasSelection && now.snap.utf8Count > 0
        case .selectAll: return now.snap.utf8Count > 0
        case .undo: return now.session.buffer.canUndo && now.session.isEditable
        case .redo: return now.session.buffer.canRedo && now.session.isEditable
        }
    }

    func perform(_ command: TextInputCommand) {
        serve { window in
            let shortcut: Modifiers = TextEditing.platform == .mac ? .command : .control
            switch command {
            case .cut: self.send("x", modifiers: shortcut, to: window)
            case .copy: self.send("c", modifiers: shortcut, to: window)
            case .paste: self.send("v", modifiers: shortcut, to: window)
            case .selectAll: self.send("a", modifiers: shortcut, to: window)
            case .undo: self.send("z", modifiers: shortcut, to: window)
            case .redo: self.send("z", modifiers: [shortcut, .shift], to: window)
            case .select:
                guard let now = self.now else { return }
                let caret = now.session.selectionState.primarySelection.head
                now.session.selectionState.select(now.session.plan.unit(atWord: caret), reveal: true)
            }
        }
    }

    func endEditing() {
        serve(focusing: false) { window in window.focus(nil) }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// The client of a terminal (`ExternalTextInput`): the keyboard and marked text only. Its document is the marked text, which is empty
/// until an input method composes: UIKit needs the marked text inside a document to commit it. Keys go through `handleInput`; the
/// input method's area is the view's `caret()`.
@MainActor
final class ExternalTextClient: TextInputClient {
    private weak var window: Window?
    private let id: GlobalElementID

    init(window: Window, id: GlobalElementID) {
        self.window = window
        self.id = id
    }

    var elementID: AccessibilityNodeID { AccessibilityNodeID(id) }
    var kind: TextInputKind { .external }

    var traits: TextInputTraits {
        var traits = window?.lastFocusRegistry.textTarget(for: id)?.metrics?.traits ?? TextInputTraits()
        traits.isPlain = true
        return traits
    }

    private var external: ExternalTextInput? { window?.lastFocusRegistry.textTarget(for: id)?.external }
    private var marked: TextComposition? { external.flatMap { $0.composition.text.isEmpty ? nil : $0.composition } }

    var length: Int { marked?.text.utf16.count ?? 0 }

    func text(in range: Range<Int>) -> String {
        guard let marked else { return "" }
        let units = Array(marked.text.utf16)
        let lower = min(max(range.lowerBound, 0), units.count), upper = min(max(range.upperBound, lower), units.count)
        return String(decoding: units[lower..<upper], as: UTF16.self)
    }

    var selection: Range<Int> {
        guard let marked else { return 0..<0 }
        let offsets = TextInputOffsets(marked.text)
        let lower = min(marked.selection.lowerBound, offsets.graphemeCount)
        return offsets.utf16(lower..<min(max(marked.selection.upperBound, lower), offsets.graphemeCount))
    }

    var markedRange: Range<Int>? { marked.map { _ in 0..<length } }

    private func serve(focusing: Bool = true, _ body: (Window) -> Void) {
        guard let window else { return }
        let runtime = window.stateTable.textInput
        let outer = runtime?.isServingHost ?? false
        runtime?.isServingHost = true
        if focusing, window.focusedElement != id { window.focus(id) }
        body(window)
        if let runtime, runtime.client === self { runtime.reported = TextInputSnapshot(self, id: id) }
        runtime?.isServingHost = outer
    }

    private func send(_ characters: String, to window: Window) {
        let event = KeyEvent(charactersIgnoringModifiers: characters, characters: characters, modifiers: [], timestamp: window.lastTick)
        _ = window.handleInput(.keyDown(event))
        _ = window.handleInput(.keyUp(event))
    }

    func setSelection(_ range: Range<Int>) {}

    func insertText(_ text: String) {
        serve { window in
            if text == "\n" || text == "\r" || text == "\r\n" {
                self.send("\r", to: window)
            } else {
                _ = window.handleInput(.textInput(text))   // ends the marked text and commits
            }
        }
    }

    func deleteBackward() { serve { window in self.send(TextEditing.deleteBackward, to: window) } }

    /// UIKit replaces the marked text with the commit.
    func replace(_ range: Range<Int>, with text: String) { insertText(text) }

    func setMarkedText(_ text: String, selected: Range<Int>) {
        serve { window in
            guard !text.isEmpty else { _ = window.handleInput(.textComposition(.none)); return }
            _ = window.handleInput(.textComposition(TextComposition(text: text, selection: TextInputOffsets(text).graphemes(selected))))
        }
    }

    func unmarkText() {
        serve { window in
            guard let marked = self.marked else { return }
            _ = window.handleInput(.textInput(marked.text))
        }
    }

    var visibleBounds: Bounds<Pixels>? { window?.textHostVisibleBounds(id) }

    func owns(_ point: Point<Pixels>) -> Bool { window?.topmostHitboxOwner(at: point) == id }

    /// The input method's area: the terminal's caret, now.
    func caretRect(at offset: Int) -> Bounds<Pixels> {
        guard let target = window?.lastFocusRegistry.textTarget(for: id) else { return noRect }
        return target.external.flatMap { $0.caret() } ?? target.caretRect
    }

    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] {
        guard !range.isEmpty else { return [] }
        return [TextInputSelectionRect(rect: caretRect(at: range.lowerBound), containsStart: true, containsEnd: true, isRightToLeft: false)]
    }

    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> { caretRect(at: range.lowerBound) }

    func closestOffset(to point: Point<Pixels>) -> Int { length }

    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int {
        let from = min(max(offset, 0), length)
        switch direction {
        case .left, .up: return max(0, from - count)
        case .right, .down: return min(length, from + count)
        }
    }

    func characterRange(containing offset: Int) -> Range<Int> {
        guard length > 0 else { return 0..<0 }
        let offsets = TextInputOffsets(marked?.text ?? "")
        let grapheme = min(offsets.grapheme(offset), offsets.graphemeCount - 1)
        return offsets.utf16(grapheme..<(grapheme + 1))
    }

    func lineRange(containing offset: Int) -> Range<Int> { 0..<length }

    func canPerform(_ command: TextInputCommand) -> Bool { false }
    func perform(_ command: TextInputCommand) {}

    func endEditing() { serve(focusing: false) { window in window.focus(nil) } }
}
