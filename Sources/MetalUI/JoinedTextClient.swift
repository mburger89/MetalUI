import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 12 (`UT-K`, record 521): the client of a joined selection. UIKit sees the members the last frame produced as one
// document, their texts joined by "\n". Offsets are UTF-16 units over a prefix sum of the shown run, so the work is the run's, never
// the source's size. An edit inside one member goes to that member's field client; an edit that crosses members goes to the source
// through `replaceJoined`. The app's binding is the truth: an end of the selection whose member is not shown is clamped to the run's
// edge for UIKit and kept as it was when UIKit hands the clamped value back.

extension Window {
    /// The client of `registry`'s joined selection, or `nil` while the focus is not in it.
    func makeJoinedClient(_ registry: JoinedTextRegistry) -> (any TextInputClient)? {
        guard let container = joinedTextInputKey() else { return nil }
        return JoinedTextClient(window: self, containerID: container)
    }

    /// The container's id while the focus is the container or one of its shown members: the key one joined client serves under, so a
    /// move of the focus between members does not make UIKit a new document.
    func joinedTextInputKey() -> GlobalElementID? {
        guard let registry = stateTable.joinedText, let container = registry.containerID, let focus = focusedElement else { return nil }
        return focus == container || registry.members[focus] != nil ? container : nil
    }
}

extension Window {
    /// A touch ended or was cancelled: a finger that held a selection handle has lifted, so its autoscroll stops (`UT-K`). The host
    /// view still sees the end of a touch that UIKit's text gestures took. Any lifted touch stops it; UIKit's next move re-arms it.
    func touchesLifted() {
        (stateTable.textInput?.client as? JoinedTextClient)?.stopAutoscroll()
    }

    /// At each display tick: a handle UIKit holds beyond the scroller's edge keeps scrolling it. One optional check without a host.
    func advanceJoinedAutoscroll(to time: Double) {
        guard let client = stateTable.textInput?.client as? JoinedTextClient else { return }
        client.advanceAutoscroll(now: time)
    }
}

/// One shown member as the document holds it: its text as displayed (an input method's marked text inside it) at `base`.
@MainActor private final class JoinedPiece {
    let field: AnyHashable
    let element: GlobalElementID
    let target: TextInputTarget
    let text: String
    let state: TextEditState
    let display: String
    let offsets: TextInputOffsets
    let marked: Range<Int>?
    /// The caret or selection in graphemes of `display` while composing; `nil` otherwise.
    let composingSelection: Range<Int>?
    var base = 0
    private weak var window: Window?
    private var made: LiveTextLayout?

    init?(window: Window, field: AnyHashable, element: GlobalElementID) {
        guard let target = window.lastFocusRegistry.textTarget(for: element) else { return nil }
        self.window = window
        self.field = field
        self.element = element
        self.target = target
        text = window.currentText(element, target)
        state = window.editState(element)
        if !state.composition.text.isEmpty,
           let layout = LiveTextLayout(window: window, id: element, target: target, text: text, state: state,
                                       focused: window.focusedElement == element) {
            made = layout
            display = layout.display
            offsets = layout.offsets
            marked = layout.marked
            composingSelection = layout.selection
        } else {
            display = text
            offsets = TextInputOffsets(text)
            marked = nil
            composingSelection = nil
        }
    }

    var length: Int { offsets.length }
    var end: Int { base + offsets.length }

    var layout: LiveTextLayout? {
        if let made { return made }
        guard let window else { return nil }
        made = LiveTextLayout(window: window, id: element, target: target, text: text, state: state,
                              focused: window.focusedElement == element)
        return made
    }

    /// A grapheme offset of the source's text as one of `display`: the marked text sits at the selection's start.
    func displayGrapheme(_ textGrapheme: Int) -> Int {
        guard let marked else { return textGrapheme }
        return textGrapheme <= marked.lowerBound ? textGrapheme : textGrapheme + marked.count
    }

    /// A grapheme offset of `display` as one of the source's text.
    func textGrapheme(_ displayGrapheme: Int) -> Int {
        guard let marked else { return displayGrapheme }
        if displayGrapheme <= marked.lowerBound { return displayGrapheme }
        return displayGrapheme >= marked.upperBound ? displayGrapheme - marked.count : marked.lowerBound
    }
}

/// The shown members in order with their bases.
@MainActor private struct JoinedRun {
    let pieces: [JoinedPiece]
    let byField: [AnyHashable: Int]
    let length: Int

    init(_ pieces: [JoinedPiece]) {
        var base = 0
        for piece in pieces {
            piece.base = base
            base += piece.length + 1
        }
        self.pieces = pieces
        byField = Dictionary(uniqueKeysWithValues: pieces.enumerated().map { ($1.field, $0) })
        length = pieces.isEmpty ? 0 : base - 1
    }

    func piece(for field: AnyHashable) -> JoinedPiece? { byField[field].map { pieces[$0] } }

    var markedPiece: JoinedPiece? { pieces.first { $0.marked != nil } }

    /// The index of the piece `offset` is in or at the end of: a binary search over the bases, so the cost is `log(shown)`.
    func index(containing offset: Int) -> Int? {
        guard !pieces.isEmpty else { return nil }
        var low = 0, high = pieces.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if pieces[mid].base <= offset { low = mid } else { high = mid - 1 }
        }
        return low
    }
}

/// The joined selection as one `TextInputClient`. Holds the window weakly and reads the run, the binding and the members' states
/// afresh, once per drawn frame and after each call it served.
@MainActor
final class JoinedTextClient: TextInputClient {
    private weak var window: Window?
    private let containerID: GlobalElementID
    private var cache: (frame: Int, generation: Int, run: JoinedRun)?
    private var generation = 0
    private var memberClients: [GlobalElementID: TextFieldClient] = [:]
    /// The caret a Backspace at a member's start moved UIKit's selection from (the first half of L5 across a member boundary).
    private var pendingBackspace: JoinedPos?
    /// The shown run as the host last saw it, and when the shown run last changed.
    private var reportedRun: [AnyHashable] = []
    private var runSignature: [AnyHashable] = []
    private var runChangedAt = -Double.infinity
    /// Where a handle dragged by UIKit was last put (window points): while it is beyond the scroller's edge band the scroller keeps
    /// scrolling every frame, as a held mouse button does not (a still finger sends nothing).
    private var held: (x: Float, y: Float)?

    init(window: Window, containerID: GlobalElementID) {
        self.window = window
        self.containerID = containerID
        let shown = window.stateTable.joinedText?.shownFields ?? []
        reportedRun = shown
        runSignature = shown
    }

    var kind: TextInputKind { .joined }

    var elementID: AccessibilityNodeID {
        if let window, let focus = window.focusedElement, window.stateTable.joinedText?.members[focus] != nil {
            return AccessibilityNodeID(focus)
        }
        return AccessibilityNodeID(containerID)
    }

    // MARK: The run

    private var run: JoinedRun {
        guard let window, let registry = window.stateTable.joinedText else { return JoinedRun([]) }
        if let cache, cache.frame == window.framesDrawn, cache.generation == generation { return cache.run }
        var pieces: [JoinedPiece] = []
        pieces.reserveCapacity(registry.shownFields.count)
        for field in registry.shownFields {
            guard let element = registry.elements[field], let piece = JoinedPiece(window: window, field: field, element: element)
            else { continue }
            pieces.append(piece)
        }
        let made = JoinedRun(pieces)
        cache = (window.framesDrawn, generation, made)
        let live = Set(pieces.map(\.element))
        if memberClients.keys.contains(where: { !live.contains($0) }) { memberClients = memberClients.filter { live.contains($0.key) } }
        return made
    }

    private func memberClient(_ piece: JoinedPiece) -> TextFieldClient? {
        guard let window else { return nil }
        if let client = memberClients[piece.element] { return client }
        let client = TextFieldClient(window: window, id: piece.element, kind: window.textInputKind(of: piece.target))
        memberClients[piece.element] = client
        return client
    }

    /// The piece that holds the focus, if a shown member does.
    private func focusedPiece(_ run: JoinedRun) -> JoinedPiece? {
        guard let window, let focus = window.focusedElement else { return nil }
        return run.pieces.first { $0.element == focus }
    }

    /// The binding's selection, else the focused member's own.
    private func current(_ run: JoinedRun) -> JoinedSel? {
        guard let window, let registry = window.stateTable.joinedText, let hooks = registry.hooks else { return nil }
        if let selection = hooks.read() { return selection }
        guard let piece = focusedPiece(run) else { return nil }
        let count = hooks.text(piece.field).count
        let state = piece.state
        return JoinedSel(anchor: JoinedPos(field: piece.field, offset: min(state.anchor, count)),
                         head: JoinedPos(field: piece.field, offset: min(state.head, count)))
    }

    private func clamp(_ offset: Int, _ run: JoinedRun) -> Int { min(max(offset, 0), run.length) }

    /// A position as a document offset: inside its member through the member's offsets, a member not shown at the run's edge on its side.
    private func docOffset(of position: JoinedPos, _ run: JoinedRun, _ hooks: JoinedTextHooks) -> Int {
        if let piece = run.piece(for: position.field) {
            let grapheme = piece.displayGrapheme(min(max(position.offset, 0), piece.offsets.graphemeCount))
            return piece.base + piece.offsets.utf16(grapheme)
        }
        guard let first = run.pieces.first, let firstIndex = hooks.index(first.field), let index = hooks.index(position.field)
        else { return 0 }
        return index < firstIndex ? 0 : run.length
    }

    /// The member position at a document offset: a start rounds down to a grapheme, an end up.
    private func position(at offset: Int, ceiling: Bool, _ run: JoinedRun) -> JoinedPos? {
        guard let index = run.index(containing: offset) else { return nil }
        let piece = run.pieces[index]
        let local = min(max(offset - piece.base, 0), piece.length)
        let grapheme = ceiling ? piece.offsets.graphemeCeiling(local) : piece.offsets.grapheme(local)
        return JoinedPos(field: piece.field, offset: piece.textGrapheme(grapheme))
    }

    private func local(_ range: Range<Int>, in piece: JoinedPiece) -> Range<Int> {
        let lower = min(max(range.lowerBound - piece.base, 0), piece.length)
        return lower..<min(max(range.upperBound - piece.base, lower), piece.length)
    }

    // MARK: What the document is

    var traits: TextInputTraits {
        let run = run
        return (focusedPiece(run) ?? run.pieces.first)?.target.metrics?.traits ?? TextInputTraits()
    }

    var length: Int { run.length }

    func text(in range: Range<Int>) -> String {
        let run = run
        let lower = clamp(range.lowerBound, run), upper = clamp(max(range.upperBound, lower), run)
        var units: [UInt16] = []
        for (index, piece) in run.pieces.enumerated() {
            if piece.end < lower { continue }
            if piece.base > upper { break }
            let a = max(lower, piece.base) - piece.base, b = min(upper, piece.end) - piece.base
            if a < b {
                let all = Array(piece.display.utf16)
                units.append(contentsOf: all[a..<b])
            }
            if index < run.pieces.count - 1, piece.end >= lower, piece.end < upper { units.append(10) }
        }
        return String(decoding: units, as: UTF16.self)
    }

    var selection: Range<Int> {
        guard let window, let hooks = window.stateTable.joinedText?.hooks else { return 0..<0 }
        let run = run
        if let marked = focusedPiece(run), let inside = marked.composingSelection {
            return (marked.base + marked.offsets.utf16(inside.lowerBound))..<(marked.base + marked.offsets.utf16(inside.upperBound))
        }
        guard let selection = current(run) else { return 0..<0 }
        let a = docOffset(of: selection.anchor, run, hooks), h = docOffset(of: selection.head, run, hooks)
        return min(a, h)..<max(a, h)
    }

    var markedRange: Range<Int>? {
        guard let piece = run.markedPiece, let marked = piece.marked else { return nil }
        return (piece.base + piece.offsets.utf16(marked.lowerBound))..<(piece.base + piece.offsets.utf16(marked.upperBound))
    }

    // MARK: Anchors

    func anchor(at offset: Int) -> TextInputAnchor {
        let run = run
        guard let index = run.index(containing: clamp(offset, run)) else { return TextInputAnchor(member: nil, offset: offset) }
        let piece = run.pieces[index]
        return TextInputAnchor(member: piece.field, offset: min(max(offset - piece.base, 0), piece.length))
    }

    func offset(of anchor: TextInputAnchor) -> Int {
        let run = run
        guard let field = anchor.member else { return clamp(anchor.offset, run) }
        if let piece = run.piece(for: field) { return piece.base + min(max(anchor.offset, 0), piece.length) }
        guard let first = run.pieces.first, let hooks = window?.stateTable.joinedText?.hooks,
              let firstIndex = hooks.index(first.field), let index = hooks.index(field) else { return 0 }
        return index < firstIndex ? 0 : run.length
    }

    // MARK: Edits

    /// Runs a call UIKit made: what changes inside it is not reported back, and the host's snapshot is brought up to date at its end.
    private func serve(_ body: (Window, JoinedTextRegistry, JoinedTextHooks) -> Void) {
        guard let window, let registry = window.stateTable.joinedText, let hooks = registry.hooks else { return }
        let runtime = window.stateTable.textInput
        let outer = runtime?.isServingHost ?? false
        runtime?.isServingHost = true
        held = nil   // any call but a handle's own selection move ends a handle drag
        body(window, registry, hooks)
        generation += 1
        if let runtime, runtime.client === self {
            reportedRun = registry.shownFields
            runtime.reported = TextInputSnapshot(self, id: containerID)
        }
        runtime?.isServingHost = outer
    }

    private func send(_ characters: String, modifiers: Modifiers = [], to window: Window) {
        let event = KeyEvent(charactersIgnoringModifiers: characters, characters: characters, modifiers: modifiers,
                             timestamp: window.lastTick)
        _ = window.handleInput(.keyDown(event))
        _ = window.handleInput(.keyUp(event))
    }

    /// Writes `selection` to the binding and settles to it now (the focus to its member, or to the container).
    private func setJoined(_ selection: JoinedSel?, _ window: Window, _ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks) {
        registry.write(selection)
        window.applyJoinedSelection(registry, hooks, selection)
    }

    func setSelection(_ range: Range<Int>) {
        pendingBackspace = nil
        defer { armAutoscroll() }
        serve { window, registry, hooks in
            let run = self.run
            guard !run.pieces.isEmpty else { return }
            let lower = self.clamp(range.lowerBound, run), upper = self.clamp(max(range.upperBound, range.lowerBound), run)
            if let piece = run.markedPiece {   // inside the marked text the selection is the composition's: the member's call
                self.memberClient(piece)?.setSelection(self.local(lower..<upper, in: piece))
                return
            }
            guard let selection = self.current(run) else {
                guard let start = self.position(at: lower, ceiling: false, run), let end = self.position(at: upper, ceiling: true, run)
                else { return }
                self.setJoined(JoinedSel(anchor: start, head: end), window, registry, hooks)
                return
            }
            let a = self.docOffset(of: selection.anchor, run, hooks), h = self.docOffset(of: selection.head, run, hooks)
            let forward = a <= h
            let currentLower = min(a, h), currentUpper = max(a, h)
            guard lower != currentLower || upper != currentUpper else { return }   // what UIKit was given, handed back
            if currentLower == currentUpper, upper == currentUpper, lower < upper, let piece = run.piece(for: selection.head.field) {
                if lower >= piece.base {   // L5 inside the member: the field's own pair of calls
                    self.memberClient(piece)?.setSelection(self.local(lower..<upper, in: piece))
                    return
                }
                self.pendingBackspace = selection.head   // L5 across the start of a member: the Backspace key follows
            }
            if selection.anchor.field == selection.head.field, let piece = run.piece(for: selection.head.field),
               lower >= piece.base, upper <= piece.end {
                self.memberClient(piece)?.setSelection(self.local(lower..<upper, in: piece))
                return
            }
            // An end UIKit did not move keeps its real position: a clamped value is the run's edge, not the end's member.
            let lowerPosition = lower == currentLower ? (forward ? selection.anchor : selection.head)
                : self.position(at: lower, ceiling: false, run)
            let upperPosition = upper == currentUpper ? (forward ? selection.head : selection.anchor)
                : self.position(at: upper, ceiling: true, run)
            guard let start = lowerPosition, let end = upperPosition else { return }
            let next: JoinedSel
            if lower == upper, lower != currentLower, upper != currentUpper {
                next = .caret(start)
            } else {
                next = forward ? JoinedSel(anchor: start, head: end) : JoinedSel(anchor: end, head: start)
            }
            self.setJoined(next, window, registry, hooks)
        }
    }

    /// Remembers where the selection's moving end is, so a handle held past the edge keeps scrolling (`UT-K`).
    private func armAutoscroll() {
        guard let window, window.stateTable.joinedText?.hooks != nil else { return }
        let run = run
        guard let selection = current(run), let hooks = window.stateTable.joinedText?.hooks else { return }
        let rect = caretRect(at: docOffset(of: selection.head, run, hooks))
        let size = window.platformWindow.contentSize
        held = (rect.origin.x.value, min(max(rect.origin.y.value + rect.size.height.value / 2, -24), size.height.value + 24))
        window.setNeedsRedraw()
    }

    func stopAutoscroll() { held = nil }

    /// One frame of a held handle's scroll: the same push a mouse drag past the edge makes per event, now per frame, until the
    /// scroller cannot move, the head returns inside the band, or any other call ends the drag.
    func advanceAutoscroll(now: Double) {
        guard let held, let window, let registry = window.stateTable.joinedText else { return }
        let size = window.platformWindow.contentSize
        let origin = Point(x: Pixels(min(max(held.x, 0), size.width.value - 1)), y: Pixels(min(max(held.y, 0), size.height.value - 1)))
        if window.autoscrollJoined(y: held.y, now: now, registry, around: origin) {
            window.setNeedsRedraw()
        } else {
            self.held = nil
        }
    }

    func insertText(_ text: String) {
        pendingBackspace = nil
        serve { window, registry, _ in
            if registry.containerHoldsFocus(in: window) {
                _ = window.handleInput(.textInput(text))
            } else if let piece = self.focusedPiece(self.run) {
                self.memberClient(piece)?.insertText(text)
            }
        }
    }

    func deleteBackward() {
        let caret = pendingBackspace
        pendingBackspace = nil
        serve { window, registry, hooks in
            let run = self.run
            if let caret, let piece = run.piece(for: caret.field), let selection = self.current(run), selection.anchor != selection.head {
                // L5 across a member's start: the selection UIKit made is dropped, so the key is a caret's Backspace in that member.
                self.setJoined(.caret(caret), window, registry, hooks)
                self.memberClient(piece)?.deleteBackward()
            } else if registry.containerHoldsFocus(in: window) {
                self.send(TextEditing.deleteBackward, to: window)
            } else if let piece = self.focusedPiece(run) {
                self.memberClient(piece)?.deleteBackward()
            }
        }
    }

    func replace(_ range: Range<Int>, with text: String) {
        pendingBackspace = nil
        serve { window, registry, _ in
            let run = self.run
            let lower = self.clamp(range.lowerBound, run), upper = self.clamp(max(range.upperBound, range.lowerBound), run)
            if let piece = run.markedPiece {
                self.memberClient(piece)?.replace(self.local(lower..<upper, in: piece), with: text)
            } else if let piece = self.focusedPiece(run), lower >= piece.base, upper <= piece.end {
                self.memberClient(piece)?.replace(self.local(lower..<upper, in: piece), with: text)
            } else if let start = self.position(at: lower, ceiling: false, run), let end = self.position(at: upper, ceiling: true, run) {
                window.replaceJoined(registry, JoinedSel(anchor: start, head: end), with: text)
            }
        }
    }

    func setMarkedText(_ text: String, selected: Range<Int>) {
        pendingBackspace = nil
        serve { window, _, _ in
            if text.isEmpty {
                _ = window.handleInput(.textComposition(.none))
            } else {
                _ = window.handleInput(.textComposition(TextComposition(text: text, selection: TextInputOffsets(text).graphemes(selected))))
            }
        }
    }

    func unmarkText() {
        pendingBackspace = nil
        serve { _, _, _ in
            if let piece = self.run.markedPiece { self.memberClient(piece)?.unmarkText() }
        }
    }

    func endEditing() {
        pendingBackspace = nil
        serve { window, _, _ in window.focus(nil) }
    }

    // MARK: Geometry

    private static let zero = Bounds<Pixels>(origin: Point(x: Pixels(0), y: Pixels(0)), size: Size(width: Pixels(0), height: Pixels(0)))

    private static func union(_ rects: [Bounds<Pixels>]) -> Bounds<Pixels>? {
        guard var union = rects.first else { return nil }
        for rect in rects.dropFirst() {
            let x0 = min(union.origin.x.value, rect.origin.x.value), y0 = min(union.origin.y.value, rect.origin.y.value)
            let x1 = max(union.origin.x.value + union.size.width.value, rect.origin.x.value + rect.size.width.value)
            let y1 = max(union.origin.y.value + union.size.height.value, rect.origin.y.value + rect.size.height.value)
            union = Bounds(origin: Point(x: Pixels(x0), y: Pixels(y0)), size: Size(width: Pixels(x1 - x0), height: Pixels(y1 - y0)))
        }
        return union
    }

    var visibleBounds: Bounds<Pixels>? {
        Self.union(run.pieces.compactMap { memberClient($0)?.visibleBounds })
    }

    func owns(_ point: Point<Pixels>) -> Bool {
        guard let window, let registry = window.stateTable.joinedText, let owner = window.topmostHitboxOwner(at: point) else { return false }
        if owner == containerID || registry.members[owner] != nil { return true }
        // A gap between two members belongs to the text when something inside the container is there.
        let rects = run.pieces.compactMap { $0.target.metrics?.bounds }
        guard let all = Self.union(rects), all.contains(point) else { return false }
        return FocusRegistry.id(owner, isWithin: containerID)
    }

    func caretRect(at offset: Int) -> Bounds<Pixels> {
        let run = run
        guard let index = run.index(containing: clamp(offset, run)) else { return Self.zero }
        let piece = run.pieces[index]
        guard let layout = piece.layout else { return Self.zero }
        return layout.caretRect(piece.offsets.grapheme(min(max(offset - piece.base, 0), piece.length)))
    }

    func selectionRects(for range: Range<Int>) -> [TextInputSelectionRect] {
        let run = run
        let lower = clamp(range.lowerBound, run), upper = clamp(max(range.upperBound, range.lowerBound), run)
        var rects: [TextInputSelectionRect] = []
        for piece in run.pieces {
            if piece.end < lower { continue }
            if piece.base > upper { break }
            let part = local(lower..<upper, in: piece)
            guard !part.isEmpty, let layout = piece.layout else { continue }
            rects.append(contentsOf: layout.rects(piece.offsets.graphemes(part)))
        }
        return rects.enumerated().map { index, rect in
            TextInputSelectionRect(rect: rect.rect, containsStart: index == 0, containsEnd: index == rects.count - 1,
                                   isRightToLeft: rect.isRightToLeft)
        }
    }

    func boundingRect(for range: Range<Int>) -> Bounds<Pixels> {
        Self.union(selectionRects(for: range).map(\.rect)) ?? caretRect(at: range.lowerBound)
    }

    /// The member under `point`, else the one nearest it vertically: a gap between members belongs to the nearer one.
    private func nearestPiece(to point: Point<Pixels>, _ run: JoinedRun) -> JoinedPiece? {
        func distance(_ piece: JoinedPiece) -> Float {
            guard let bounds = piece.target.metrics?.bounds else { return .infinity }
            let y = point.y.value
            return y < bounds.minY.value ? bounds.minY.value - y : (y > bounds.maxY.value ? y - bounds.maxY.value : 0)
        }
        return run.pieces.min { distance($0) < distance($1) }
    }

    func closestOffset(to point: Point<Pixels>) -> Int {
        let run = run
        guard let piece = nearestPiece(to: point, run), let layout = piece.layout else { return 0 }
        return piece.base + piece.offsets.utf16(layout.boundary(at: point))
    }

    /// Left and right count UTF-16 units over the document (a "\n" between members is one) and land on a grapheme boundary of the
    /// member they fall in. Up and down move display lines at the starting x and cross into the next member's last or first line;
    /// past the run they go to its start or end.
    func offset(from offset: Int, moving direction: TextInputDirection, by count: Int) -> Int {
        let run = run
        let from = clamp(offset, run)
        switch direction {
        case .left:
            let target = max(0, from - count)
            guard let index = run.index(containing: target) else { return 0 }
            let piece = run.pieces[index]
            return piece.base + piece.offsets.utf16(piece.offsets.grapheme(target - piece.base))
        case .right:
            let target = min(run.length, from + count)
            guard let index = run.index(containing: target) else { return 0 }
            let piece = run.pieces[index]
            return piece.base + piece.offsets.utf16(piece.offsets.graphemeCeiling(target - piece.base))
        case .up, .down:
            return moveLines(from: from, up: direction == .up, by: count, run)
        }
    }

    private func moveLines(from offset: Int, up: Bool, by count: Int, _ run: JoinedRun) -> Int {
        guard var index = run.index(containing: offset) else { return 0 }
        var piece = run.pieces[index]
        guard let start = piece.layout else { return offset }
        var grapheme = piece.offsets.grapheme(offset - piece.base)
        let goal = start.caretRect(grapheme).origin.x.value
        func localX(_ layout: LiveTextLayout) -> Double {
            Double(goal) - Double(layout.caretRect(0).origin.x.value) + layout.x(of: 0)
        }
        for _ in 0..<max(count, 0) {
            guard let layout = piece.layout else { break }
            let line = layout.line(of: grapheme) + (up ? -1 : 1)
            if line >= 0, line < layout.lineCount {
                grapheme = layout.boundary(inLine: line, nearestX: localX(layout))
                continue
            }
            let next = index + (up ? -1 : 1)
            guard next >= 0, next < run.pieces.count, let neighbour = run.pieces[next].layout else {
                return up ? 0 : run.length
            }
            index = next
            piece = run.pieces[next]
            grapheme = neighbour.boundary(inLine: up ? neighbour.lineCount - 1 : 0, nearestX: localX(neighbour))
        }
        return piece.base + piece.offsets.utf16(grapheme)
    }

    func characterRange(containing offset: Int) -> Range<Int> {
        let run = run
        guard let index = run.index(containing: clamp(offset, run)) else { return 0..<0 }
        let piece = run.pieces[index]
        guard piece.offsets.graphemeCount > 0 else { return piece.base..<piece.base }
        let grapheme = min(piece.offsets.grapheme(max(offset - piece.base, 0)), piece.offsets.graphemeCount - 1)
        return (piece.base + piece.offsets.utf16(grapheme))..<(piece.base + piece.offsets.utf16(grapheme + 1))
    }

    func lineRange(containing offset: Int) -> Range<Int> {
        let run = run
        guard let index = run.index(containing: clamp(offset, run)) else { return 0..<0 }
        let piece = run.pieces[index]
        guard let layout = piece.layout else { return piece.base..<piece.end }
        let grapheme = piece.offsets.grapheme(max(offset - piece.base, 0))
        let lines = piece.offsets.utf16(layout.graphemes(ofLine: layout.line(of: grapheme)))
        return (piece.base + lines.lowerBound)..<(piece.base + lines.upperBound)
    }

    // MARK: The edit menu

    func canPerform(_ command: TextInputCommand) -> Bool {
        guard let window, let registry = window.stateTable.joinedText, let hooks = registry.hooks else { return false }
        let run = run
        if !registry.containerHoldsFocus(in: window), let piece = focusedPiece(run) {
            return memberClient(piece)?.canPerform(command) ?? false
        }
        switch command {
        case .cut, .copy: return !selection.isEmpty
        case .paste: return !window.platformWindow.clipboardTypeIdentifiers().isEmpty
        case .select: return false
        case .selectAll: return hooks.count() > 0
        case .undo, .redo: return false   // the app's undo
        }
    }

    func perform(_ command: TextInputCommand) {
        pendingBackspace = nil
        serve { window, registry, _ in
            if !registry.containerHoldsFocus(in: window), let piece = self.focusedPiece(self.run) {
                self.memberClient(piece)?.perform(command)
                return
            }
            switch command {
            case .cut: self.send("x", modifiers: .primary, to: window)
            case .copy: self.send("c", modifiers: .primary, to: window)
            case .paste: self.send("v", modifiers: .primary, to: window)
            case .selectAll: self.send("a", modifiers: .primary, to: window)
            case .undo: self.send("z", modifiers: .primary, to: window)
            case .redo: self.send("z", modifiers: [.primary, .shift], to: window)
            case .select: break
            }
        }
    }

    // MARK: Reporting

    /// Whether the host should not be told of what changed yet (`UT-K`): while the shown run is changing under a scroll, and while text
    /// is marked and the run changed since the host last saw it. A run that stays put for a tenth of a second is reported once.
    func holdsReport() -> Bool {
        guard let window, let registry = window.stateTable.joinedText else { return false }
        let shown = registry.shownFields
        if shown != runSignature {
            runSignature = shown
            runChangedAt = window.lastTick
        }
        guard shown != reportedRun else { return false }
        if window.lastTick - runChangedAt < 0.1 {
            window.setNeedsRedraw()   // a frame that finds the run still, to report it
            return true
        }
        if run.markedPiece != nil { return true }
        reportedRun = shown
        return false
    }
}
