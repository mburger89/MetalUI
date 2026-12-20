import MetalUICore
import MetalUILayout
import MetalUIPlatform
import MetalUIScene
import MetalUITextSystem

// iOS stage 2, Task 5 (`UT-A`, `UT-D`, record 518): the client of `.field`, `.verticalField`, `.editor` and `.secure` text. It shows
// UIKit the text as displayed (an input method's marked text inside it) as one UTF-16 document, lays the text out from the text as
// edited and not as the last frame saw it, and turns what UIKit does into what a desktop key or input method does.

extension Window {
    /// A client for the plain field `id` (`target`); `nil` for a target whose prepaint recorded no metrics (a window with no host).
    func makeFieldClient(_ id: GlobalElementID, _ target: TextInputTarget) -> (any TextInputClient)? {
        guard target.metrics != nil else { return nil }
        return TextFieldClient(window: self, id: id, kind: textInputKind(of: target))
    }
}

/// Where a field's text is right now, from the edited text and state and not from the last frame: the one geometry the painter uses
/// (`TextField.geometry`, `MultilineText.geometry`), over `TextInputMetrics` the field's prepaint left on its target. Offsets are
/// graphemes of ``display``; points and rectangles are window points, mapped through the field's render effects as its hitbox is.
struct LiveTextLayout {
    /// The text as drawn: bullets for a secure field, the marked text inserted where it is shown.
    let display: String
    let offsets: TextInputOffsets
    /// The selection in graphemes of `display`: the caret, or the selected part of the marked text, while composing.
    let selection: Range<Int>
    /// The marked text in graphemes of `display`.
    let marked: Range<Int>?
    let lineCount: Int
    let lineHeight: Double

    private enum Shape {
        case line(x0: Double, y: Double, xs: [Double])
        case lines(TextLineModel, originX: Double, originY: Double)
    }
    private let shape: Shape
    private let inverse: Homography2D?
    private let forward: Homography2D?

    /// The layout of the field `id` as it is now; `nil` when its target carries no metrics.
    @MainActor
    init?(window: Window, id: GlobalElementID, target: TextInputTarget) {
        self.init(window: window, id: id, target: target, text: window.currentText(id, target), state: window.editState(id),
                  focused: window.focusedElement == id)
    }

    @MainActor
    init?(window: Window, id: GlobalElementID, target: TextInputTarget, text: String, state: TextEditState, focused: Bool) {
        guard let metrics = target.metrics else { return nil }
        let state = state.clamped(to: text.count)
        let transform = window.lastHitboxes.first { $0.id == id && $0.handlers.textInput != nil }?.transform
        inverse = transform?.inverse
        forward = transform?.inverse?.inverted
        var composing: Range<Int>?
        if target.lines == nil {
            let g = TextField.geometry(text: text, isSecure: target.secure, bounds: metrics.content, state: state,
                                       system: metrics.system, font: metrics.font)
            display = g.display
            composing = g.composition
            shape = .line(x0: g.contentX - g.scrollX, y: g.lineY, xs: g.offsets)
            lineCount = 1
            lineHeight = g.lineHeight
        } else {
            let g = MultilineText.geometry(text: text, bounds: metrics.content, state: state, system: metrics.system,
                                           font: metrics.font, focused: focused)
            display = g.display
            composing = g.composition
            shape = .lines(g.displayLines, originX: g.contentX, originY: g.contentY - g.scrollY)
            lineCount = g.displayLines.lines.count
            lineHeight = g.lineHeight
        }
        offsets = TextInputOffsets(display)
        marked = composing
        if let composing {
            let inside = state.composition.selection
            let lower = min(max(inside.lowerBound, 0), composing.count), upper = min(max(inside.upperBound, lower), composing.count)
            selection = (composing.lowerBound + lower)..<(composing.lowerBound + upper)
        } else {
            selection = state.selection
        }
    }

    private func toWindow(_ rect: Bounds<Pixels>) -> Bounds<Pixels> { forward?.boundingBox(of: rect) ?? rect }

    private func rect(_ x0: Double, _ x1: Double, y: Double, height: Double) -> Bounds<Pixels> {
        Bounds(origin: Point(x: Pixels(Float(min(x0, x1))), y: Pixels(Float(y))),
               size: Size(width: Pixels(Float(abs(x1 - x0))), height: Pixels(Float(height))))
    }

    /// The caret at grapheme boundary `grapheme`: one point wide, a line high, as the field's prepaint hands it to the platform.
    func caretRect(_ grapheme: Int) -> Bounds<Pixels> {
        switch shape {
        case .line(let x0, let y, let xs):
            return toWindow(rect(x0 + xs[min(max(grapheme, 0), xs.count - 1)], x0 + xs[min(max(grapheme, 0), xs.count - 1)] + 1,
                                 y: y, height: lineHeight))
        case .lines(let model, let originX, let originY):
            let g = min(max(grapheme, 0), offsets.graphemeCount)
            let x = originX + model.x(of: g)
            return toWindow(rect(x, x + 1, y: originY + Double(model.lineIndex(of: g)) * lineHeight, height: lineHeight))
        }
    }

    /// The selection's rectangles, one per line, the way the painter fills them (a selected line break a short tail past its line).
    func rects(_ range: Range<Int>) -> [TextInputSelectionRect] {
        let range = max(0, range.lowerBound)..<min(offsets.graphemeCount, max(range.upperBound, max(0, range.lowerBound)))
        guard !range.isEmpty else { return [] }
        var pieces: [(Bounds<Pixels>, Bool)] = []
        switch shape {
        case .line(let x0, let y, let xs):
            pieces.append((rect(x0 + xs[range.lowerBound], x0 + xs[range.upperBound], y: y, height: lineHeight),
                           xs[range.upperBound] < xs[range.lowerBound]))
        case .lines(let model, let originX, let originY):
            for (index, line) in model.lines.enumerated() {
                let lower = max(range.lowerBound, line.range.lowerBound), upper = min(range.upperBound, line.range.upperBound)
                let tail = line.endsInHardBreak && range.contains(line.range.upperBound)
                guard lower < upper || tail else { continue }
                let x0 = line.offsets[max(lower, line.range.lowerBound) - line.range.lowerBound]
                var x1 = line.offsets[min(max(upper, lower), line.range.upperBound) - line.range.lowerBound]
                if tail { x1 += 4 }
                pieces.append((rect(originX + x0, originX + x1, y: originY + Double(index) * lineHeight, height: lineHeight),
                               x1 < x0))
            }
        }
        return pieces.enumerated().map { index, piece in
            TextInputSelectionRect(rect: toWindow(piece.0), containsStart: index == 0, containsEnd: index == pieces.count - 1,
                                   isRightToLeft: piece.1)
        }
    }

    /// The grapheme boundary nearest the window point `point`.
    func boundary(at point: Point<Pixels>) -> Int {
        let local = inverse?.apply(point) ?? point
        switch shape {
        case .line(let x0, _, let xs):
            return TextEditing.boundary(nearest: Double(local.x.value) - x0, offsets: xs)
        case .lines(let model, let originX, let originY):
            let line = min(max(Int(((Double(local.y.value) - originY) / max(lineHeight, 1)).rounded(.down)), 0), lineCount - 1)
            return model.boundary(inLine: line, nearest: Double(local.x.value) - originX)
        }
    }

    /// The display line grapheme boundary `grapheme` is drawn on.
    func line(of grapheme: Int) -> Int {
        guard case .lines(let model, _, _) = shape else { return 0 }
        return model.lineIndex(of: min(max(grapheme, 0), offsets.graphemeCount))
    }

    /// The x of boundary `grapheme` on its line, in the line's own space.
    func x(of grapheme: Int) -> Double {
        switch shape {
        case .line(_, _, let xs): return xs[min(max(grapheme, 0), xs.count - 1)]
        case .lines(let model, _, _): return model.x(of: min(max(grapheme, 0), offsets.graphemeCount))
        }
    }

    /// The boundary of display line `line` nearest `x` (a line's own space).
    func boundary(inLine line: Int, nearestX x: Double) -> Int {
        switch shape {
        case .line(_, _, let xs): return TextEditing.boundary(nearest: x, offsets: xs)
        case .lines(let model, _, _): return model.boundary(inLine: min(max(line, 0), lineCount - 1), nearest: x)
        }
    }

    /// The graphemes of display line `line`, its hard break left out.
    func graphemes(ofLine line: Int) -> Range<Int> {
        guard case .lines(let model, _, _) = shape else { return 0..<offsets.graphemeCount }
        return model.lines[min(max(line, 0), lineCount - 1)].range
    }
}

/// The client of one field. It holds the window weakly and reads the field's target and state afresh on every call.
@MainActor
final class TextFieldClient: TextInputClient {
    private weak var window: Window?
    private let id: GlobalElementID
    let kind: TextInputKind
    private var cache: (frame: Int, text: String, state: TextEditState, focused: Bool, layout: LiveTextLayout)?
    /// The caret L5's one-character selection came from: set by that selection, forgotten by every other call that changes anything.
    private var pendingBackspace: Int?

    init(window: Window, id: GlobalElementID, kind: TextInputKind) {
        self.window = window
        self.id = id
        self.kind = kind
    }

    var elementID: AccessibilityNodeID { AccessibilityNodeID(id) }

    // MARK: What the field is now

    private struct Now {
        let window: Window
        let target: TextInputTarget
        let text: String
        let state: TextEditState
        let layout: LiveTextLayout
    }

    private var now: Now? {
        guard let window, let target = window.lastFocusRegistry.textTarget(for: id) else { return nil }
        let text = window.currentText(id, target), state = window.editState(id), focused = window.focusedElement == id
        if let cache, cache.frame == window.framesDrawn, cache.text == text, cache.state == state, cache.focused == focused {
            return Now(window: window, target: target, text: text, state: state, layout: cache.layout)
        }
        guard let layout = LiveTextLayout(window: window, id: id, target: target, text: text, state: state, focused: focused)
        else { return nil }
        cache = (window.framesDrawn, text, state, focused, layout)
        return Now(window: window, target: target, text: text, state: state, layout: layout)
    }

    var traits: TextInputTraits {
        var traits = window?.lastFocusRegistry.textTarget(for: id)?.metrics?.traits ?? TextInputTraits()
        if kind == .secure { traits.isSecure = true }
        return traits
    }

    var length: Int { now?.layout.offsets.length ?? 0 }

    func text(in range: Range<Int>) -> String {
        guard let layout = now?.layout else { return "" }
        let units = layout.display.utf16
        let lower = min(max(range.lowerBound, 0), layout.offsets.length)
        let upper = min(max(range.upperBound, lower), layout.offsets.length)
        let slice = units[units.index(units.startIndex, offsetBy: lower)..<units.index(units.startIndex, offsetBy: upper)]
        return String(decoding: Array(slice), as: UTF16.self)
    }

    var selection: Range<Int> { now.map { $0.layout.offsets.utf16($0.layout.selection) } ?? 0..<0 }

    var markedRange: Range<Int>? { now.flatMap { now in now.layout.marked.map { now.layout.offsets.utf16($0) } } }

    // MARK: Edits

    /// Runs a call UIKit made: what changes inside it is not reported back, and the host's snapshot is brought up to date at its end,
    /// so the next frame reports only what the app did (`UT-A`).
    private func serve(focusing: Bool = true, _ body: (Window) -> Void) {
        guard let window else { return }
        let runtime = window.stateTable.textInput
        let outer = runtime?.isServingHost ?? false
        runtime?.isServingHost = true
        if focusing, window.focusedElement != id { window.focus(id) }   // a client of a field that is not focused edits it by focusing it
        body(window)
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
        pendingBackspace = nil
        serve { window in
            guard let now = self.now else { return }
            let graphemes = now.layout.offsets.graphemes(range)
            if let marked = now.layout.marked {
                // Inside the marked text the selection is the composition's; elsewhere UIKit's move is not one MetalUI has.
                guard graphemes.lowerBound >= marked.lowerBound, graphemes.upperBound <= marked.upperBound else { return }
                var state = now.state
                state.composition.selection = (graphemes.lowerBound - marked.lowerBound)..<(graphemes.upperBound - marked.lowerBound)
                window.setEditState(self.id, state)
                return
            }
            guard graphemes != now.state.clamped(to: now.text.count).selection else { return }
            var state = now.state.clamped(to: now.text.count)
            if graphemes.count == 1, state.selection.isEmpty, state.selection.lowerBound == graphemes.upperBound {
                self.pendingBackspace = graphemes.upperBound   // L5: the first half of a caret Backspace, or a real Shift-selection
            }
            state.anchor = graphemes.lowerBound
            state.head = graphemes.upperBound
            if self.pendingBackspace == nil { state.history.openGroup = nil }   // L5: the Backspace continues the open group
            state.goalX = nil
            state.revealsCaret = true
            window.setEditState(self.id, state)
            window.publishFocusedSelection()
        }
    }

    func insertText(_ text: String) {
        pendingBackspace = nil
        serve { window in
            if text == "\n" || text == "\r" || text == "\r\n" {
                self.send("\r", to: window)   // a Return key: submit, a line break, or `onKeyPress` (`UT-D`, divergence 1165)
            } else {
                _ = window.handleInput(.textInput(text))
            }
        }
    }

    func deleteBackward() {
        let caret = pendingBackspace
        pendingBackspace = nil
        serve { window in
            // L5: UIKit selected the one grapheme before the caret and then deleted. The selection is dropped, so the key is a
            // caret's Backspace (one coalescing undo group, and `onKeyPress` sees it at the start of a block).
            if let caret, let now = self.now, now.state.clamped(to: now.text.count).selection == (caret - 1)..<caret {
                var state = now.state
                state.anchor = caret
                state.head = caret
                window.setEditState(self.id, state)
            }
            self.send(TextEditing.deleteBackward, to: window)
        }
    }

    func replace(_ range: Range<Int>, with text: String) {
        pendingBackspace = nil
        serve { window in
            guard let now = self.now else { return }
            let display = now.layout.offsets.graphemes(range)
            let selection = now.state.clamped(to: now.text.count).selection
            var target = display
            if let marked = now.layout.marked {   // the document holds the marked text where the field's text holds the selection
                func map(_ p: Int, inside: Int) -> Int {
                    p <= marked.lowerBound ? p : (p >= marked.upperBound ? selection.upperBound + p - marked.upperBound : inside)
                }
                target = map(display.lowerBound, inside: selection.lowerBound)..<map(display.upperBound, inside: selection.upperBound)
            }
            if now.target.secure { window.secureEdited.insert(self.id) }
            let (newText, state) = TextEditing.replace(target, with: text, text: now.text, state: now.state,
                                                       multiline: now.target.lines != nil)
            window.setEditState(self.id, state)
            window.applyEdit(self.id, now.target, newText)
            window.publishFocusedSelection()
        }
    }

    func setMarkedText(_ text: String, selected: Range<Int>) {
        pendingBackspace = nil
        serve { window in
            if self.kind == .secure {   // no marked text in a secure field (`SCF-E`): what UIKit marks is typed
                if !text.isEmpty { _ = window.handleInput(.textInput(text)) }
                return
            }
            if text.isEmpty {
                _ = window.handleInput(.textComposition(.none))
                return
            }
            let inside = TextInputOffsets(text).graphemes(selected)
            _ = window.handleInput(.textComposition(TextComposition(text: text, selection: inside)))
        }
    }

    func unmarkText() {
        pendingBackspace = nil
        serve { window in
            guard let now = self.now, !now.state.composition.text.isEmpty else { return }
            _ = window.handleInput(.textInput(now.state.composition.text))   // AppKit's rule: the commit is committed text
        }
    }

    // MARK: Geometry

    private var hitbox: Hitbox? { window?.lastHitboxes.first { $0.id == id && $0.handlers.textInput != nil } }

    var visibleBounds: Bounds<Pixels>? {
        guard let hitbox else { return nil }
        var rect = hitbox.bounds
        if let transform = hitbox.transform {
            guard let forward = transform.inverse?.inverted else { return nil }
            rect = Frame.intersect(forward.boundingBox(of: rect), transform.outerClip)
        }
        return rect.size.width.value > 0 && rect.size.height.value > 0 ? rect : nil
    }

    func owns(_ point: Point<Pixels>) -> Bool { window?.topmostHitboxOwner(at: point) == id }

    func caretRect(at offset: Int) -> Bounds<Pixels> {
        guard let layout = now?.layout else { return Bounds(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0))) }
        return layout.caretRect(layout.offsets.grapheme(offset))
    }

    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] {
        guard let layout = now?.layout else { return [] }
        return layout.rects(layout.offsets.graphemes(range))
    }

    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> {
        let rects = selectionRects(for: range).map(\.rect)
        guard var union = rects.first else { return caretRect(at: range.lowerBound) }
        for rect in rects.dropFirst() {
            let x0 = min(union.origin.x.value, rect.origin.x.value), y0 = min(union.origin.y.value, rect.origin.y.value)
            let x1 = max(union.origin.x.value + union.size.width.value, rect.origin.x.value + rect.size.width.value)
            let y1 = max(union.origin.y.value + union.size.height.value, rect.origin.y.value + rect.size.height.value)
            union = Bounds(origin: Point(x: Pixels(x0), y: Pixels(y0)), size: Size(width: Pixels(x1 - x0), height: Pixels(y1 - y0)))
        }
        return union
    }

    func closestOffset(to point: Point<Pixels>) -> Int {
        guard let layout = now?.layout else { return 0 }
        return layout.offsets.utf16(layout.boundary(at: point))
    }

    /// Left and right count UTF-16 units, as `UITextInput.offset(from:to:)` does, and land on a grapheme boundary (a count inside a
    /// cluster rounds away from `offset`): so `position(from:offset:)` undoes `offset(from:to:)`, and a count of 1 is one character.
    /// Up and down move whole display lines at the starting x; past the first or last line they go to the text's start or end, as the
    /// up and down keys do.
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int {
        guard let layout = now?.layout else { return 0 }
        let offsets = layout.offsets
        let from = min(max(offset, 0), offsets.length)
        switch direction {
        case .left: return offsets.utf16(offsets.grapheme(max(0, from - count)))
        case .right: return offsets.utf16(offsets.graphemeCeiling(min(offsets.length, from + count)))
        case .up, .down:
            let grapheme = offsets.grapheme(from)
            let target = layout.line(of: grapheme) + (direction == .up ? -count : count)
            if target < 0 { return 0 }
            if target >= layout.lineCount { return offsets.length }
            return offsets.utf16(layout.boundary(inLine: target, nearestX: layout.x(of: grapheme)))
        }
    }

    func characterRange(containing offset: Int) -> Range<Int> {
        guard let offsets = now?.layout.offsets else { return 0..<0 }
        guard offsets.graphemeCount > 0 else { return 0..<0 }
        let grapheme = min(offsets.grapheme(offset), offsets.graphemeCount - 1)
        return offsets.utf16(grapheme..<(grapheme + 1))
    }

    func lineRange(containing offset: Int) -> Range<Int> {
        guard let layout = now?.layout else { return 0..<0 }
        return layout.offsets.utf16(layout.graphemes(ofLine: layout.line(of: layout.offsets.grapheme(offset))))
    }

    // MARK: The edit menu

    func canPerform(_ command: TextInputCommand) -> Bool {
        guard let now else { return false }
        let hasSelection = !now.state.clamped(to: now.text.count).selection.isEmpty
        switch command {
        case .cut, .copy: return hasSelection && !now.target.secure
        case .paste: return !(window?.platformWindow.clipboardTypeIdentifiers().isEmpty ?? true)
        case .select: return !hasSelection && !now.text.isEmpty
        case .selectAll: return !now.text.isEmpty && now.state.clamped(to: now.text.count).selection != 0..<now.text.count
        case .undo: return !now.state.history.undo.isEmpty
        case .redo: return !now.state.history.redo.isEmpty
        }
    }

    func perform(_ command: TextInputCommand) {
        pendingBackspace = nil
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
                let characters = now.target.secure ? Array(repeating: Character("x"), count: now.text.count) : Array(now.text)
                var state = now.state.clamped(to: characters.count)
                let word = TextEditing.wordRange(at: state.head, in: characters)
                state.anchor = word.lowerBound
                state.head = word.upperBound
                state.history.openGroup = nil
                state.revealsCaret = true
                window.setEditState(self.id, state)
                window.publishFocusedSelection()
            }
        }
    }

    func endEditing() {
        pendingBackspace = nil
        serve(focusing: false) { window in window.focus(nil) }
    }
}
