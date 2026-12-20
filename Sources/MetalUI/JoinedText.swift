import MetalUICore
import MetalUIPlatform

// iOS stage 2, Task 11 (`UT-J`, record 520): a selection across fields. The app's binding is the truth; `Window` settles the focus
// and each member's drawn part to it after every frame (H4), takes the pointer and the keys that cross members (H7, H8) and writes
// the binding from the focused member (H11). Every entry starts with one optional check of `stateTable.joinedText`, so a window with
// no joined selection pays nothing (`JoinedTextCostTests`).

/// One field that belongs to a joined selection, as its prepaint recorded it on its target.
struct JoinedMember {
    var id: AnyHashable
}

/// Written by `joinedTextField(_:)`: the id this field has in the joined selection above it.
struct JoinedTextMemberKey: EnvironmentKey { static var defaultValue: AnyHashable? { nil } }

extension EnvironmentValues {
    var joinedTextMemberID: AnyHashable? {
        get { self[JoinedTextMemberKey.self] }
        set { self[JoinedTextMemberKey.self] = newValue }
    }
}

/// The member record of the field whose environment is `environment`, or `nil` when it is in no joined selection.
func joinedMember(in environment: EnvironmentValues) -> JoinedMember? {
    environment.joinedTextMemberID.map { JoinedMember(id: $0) }
}

/// A position in a member, type-erased: a Character offset into the field's text.
struct JoinedPos: Hashable {
    var field: AnyHashable
    var offset: Int
}

/// A selection, type-erased.
struct JoinedSel: Equatable {
    var anchor: JoinedPos
    var head: JoinedPos
    static func caret(_ position: JoinedPos) -> JoinedSel { JoinedSel(anchor: position, head: position) }
}

/// What the window keeps for a joined selection, made by the first container (`StateTable.joinedText`) and kept while the window lives.
/// Class-held; nothing per frame beyond the shown members' ids.
@MainActor final class JoinedTextRegistry {
    /// The binding and source of the container's last prepaint.
    var hooks: JoinedTextHooks?
    var containerID: GlobalElementID?
    /// The target the container's focus carries: no text of its own, committed and marked text are `Window`'s to route.
    let external = ExternalTextInput()

    /// The shown members' elements, and the reverse; the shown ids in document order. Rebuilt after a frame that changed them.
    var elements: [AnyHashable: GlobalElementID] = [:]
    var members: [GlobalElementID: AnyHashable] = [:]
    var shownFields: [AnyHashable] = []

    /// The selection the focus and the members were last settled to, and whether that put the focus on the container.
    var applied: JoinedSel?
    var hasApplied = false
    var appliedOnContainer = false

    /// What the members' drawn parts were last computed for.
    struct PartsKey: Equatable { var selection: JoinedSel?; var shown: [AnyHashable] }
    var partsKey: PartsKey?

    /// The focused member's selection as last published or applied: a state that differs from it is an input's, and is written.
    struct Seen: Equatable { var field: AnyHashable; var anchor: Int; var head: Int }
    var seen: Seen?

    /// A pointer drag that started in a member: its origin, the anchor it keeps once it leaves, and whether it has left.
    var dragOrigin: AnyHashable?
    var dragAnchor: JoinedPos?
    var spanningDrag = false

    /// A vertical move's remembered x across members, window points.
    var goalX: Double?
    /// The marked text a spanning selection's removal is waiting to hand to the member the caret lands in.
    var pendingComposition: TextComposition?

    /// Where the head member's caret is, for the input method's candidate window.
    var caret: Bounds<Pixels>?

    init() {
        external.caret = { [weak self] in self?.caret }
    }

    /// The members the last frame produced, in document order. Does nothing when they are the ones it had.
    func refreshMembers(from registry: FocusRegistry, hooks: JoinedTextHooks) {
        var found: [AnyHashable: GlobalElementID] = [:]
        registry.forEachJoinedMember { found[$0] = $1 }
        guard found != elements else { return }
        elements = found
        members = Dictionary(uniqueKeysWithValues: found.map { ($0.value, $0.key) })
        shownFields = found.keys.compactMap { field in hooks.index(field).map { (field, $0) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Writes the binding as an input handler of the container (`StateDispatch`), so an `@State` it touches lands on its owner.
    func write(_ selection: JoinedSel?) {
        guard let hooks else { return }
        if let containerID { StateDispatch.dispatching(to: containerID) { hooks.write(selection) } } else { hooks.write(selection) }
    }

    /// Whether `selection` needs the container to hold the focus: it spans members, or its member is not shown.
    func needsContainer(_ selection: JoinedSel) -> Bool {
        selection.anchor.field != selection.head.field || elements[selection.head.field] == nil
    }

    /// Whether the container holds the window's focus.
    func containerHoldsFocus(in window: Window) -> Bool {
        containerID != nil && window.focusedElement == containerID
    }

    /// `selection` with its ends in document order, or `nil` when a field is not in the document.
    func ordered(_ selection: JoinedSel) -> (start: JoinedPos, end: JoinedPos, startIndex: Int, endIndex: Int)? {
        guard let hooks, let a = hooks.index(selection.anchor.field), let h = hooks.index(selection.head.field) else { return nil }
        let anchorFirst = a != h ? a < h : selection.anchor.offset <= selection.head.offset
        return anchorFirst ? (selection.anchor, selection.head, a, h) : (selection.head, selection.anchor, h, a)
    }

    /// The text of `selection`, fields joined by line breaks. Reads the source at call time only.
    func plainText(of selection: JoinedSel) -> String? {
        guard let hooks, let range = ordered(selection) else { return nil }
        var parts: [String] = []
        for index in range.startIndex...range.endIndex {
            let characters = Array(hooks.text(hooks.field(index)))
            let lower = index == range.startIndex ? min(max(range.start.offset, 0), characters.count) : 0
            let upper = index == range.endIndex ? min(max(range.end.offset, 0), characters.count) : characters.count
            parts.append(String(characters[lower..<max(lower, upper)]))
        }
        return parts.joined(separator: "\n")
    }
}

extension Window {
    // MARK: Settling

    /// After each frame (H4): moves the focus and each shown member's drawn part to where the joined binding says (`UT-J`).
    func settleJoinedFocus() {
        guard let registry = stateTable.joinedText, let hooks = registry.hooks else { return }
        registry.refreshMembers(from: lastFocusRegistry, hooks: hooks)
        // A focus the app moved, or a click not yet published; never over a binding the app wrote since (its write wins).
        if !registry.hasApplied || hooks.read() == registry.applied { publishJoinedSelection() }
        var selection = hooks.read()
        if let value = selection, hooks.index(value.anchor.field) == nil || hooks.index(value.head.field) == nil {
            registry.write(nil)   // an end whose member left the document
            selection = nil
        }
        let holdsContainer = registry.containerHoldsFocus(in: self)
        let wantsContainer = selection.map { registry.needsContainer($0) } ?? false
        if let head = selection?.head.field, let element = registry.elements[head],
           let target = lastFocusRegistry.textTarget(for: element) {
            registry.caret = target.caretRect
        } else {
            registry.caret = nil
        }
        let stale = !registry.hasApplied || selection != registry.applied || wantsContainer != registry.appliedOnContainer
            || (holdsContainer && !wantsContainer) || (registry.pendingComposition != nil && !wantsContainer)
        if stale { applyJoinedSelection(registry, hooks, selection) } else { updateJoinedParts(registry, hooks, selection) }
    }

    /// Puts the focus and the members where `selection` says (`UT-J`): the one member that shows it, else the container.
    func applyJoinedSelection(_ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks, _ selection: JoinedSel?) {
        registry.applied = selection
        registry.hasApplied = true
        guard let selection else {
            registry.appliedOnContainer = false
            updateJoinedParts(registry, hooks, nil)
            if registry.containerHoldsFocus(in: self) { focus(nil) }
            return
        }
        registry.appliedOnContainer = registry.needsContainer(selection)
        if !registry.appliedOnContainer, let element = registry.elements[selection.head.field] {
            if focusedElement != element { focus(element) }
            let text = hooks.text(selection.head.field)
            let count = text.count
            var state = editState(element)
            state.anchor = min(max(selection.anchor.offset, 0), count)
            state.head = min(max(selection.head.offset, 0), count)
            state.joinedSelection = nil
            state.revealsCaret = true
            // A text the app just replaced is not "replaced from outside": the field would put the caret at its end.
            if state.seenText != nil { state.seenText = text }
            if let composition = registry.pendingComposition {
                registry.pendingComposition = nil
                state = TextEditing.compose(composition, state: state)
            }
            setEditState(element, state)
            registry.seen = .init(field: selection.head.field, anchor: state.anchor, head: state.head)
        } else if let container = registry.containerID, focusedElement != container {
            focus(container)
        }
        updateJoinedParts(registry, hooks, selection)
    }

    /// Writes each shown member's part of a spanning selection to its edit state, compared, and only where it changed.
    func updateJoinedParts(_ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks, _ selection: JoinedSel?) {
        let key = JoinedTextRegistry.PartsKey(selection: selection, shown: registry.shownFields)
        guard registry.partsKey != key else { return }
        registry.partsKey = key
        var parts: [AnyHashable: Range<Int>] = [:]
        if let selection, selection.anchor.field != selection.head.field, let range = registry.ordered(selection) {
            for field in registry.shownFields {
                guard let index = hooks.index(field), index >= range.startIndex, index <= range.endIndex else { continue }
                let count = hooks.text(field).count
                let lower = index == range.startIndex ? min(max(range.start.offset, 0), count) : 0
                let upper = index == range.endIndex ? min(max(range.end.offset, 0), count) : count
                parts[field] = lower..<max(lower, upper)
            }
        }
        for field in registry.shownFields {
            guard let element = registry.elements[field] else { continue }
            let part = parts[field]
            if stateTable.stored(element, as: TextEditState.self)?.joinedSelection == part { continue }
            var state = editState(element)
            state.joinedSelection = part
            setEditState(element, state)
        }
    }

    /// Writes the focused member's selection to the joined binding (H11) when an input, or a focus move, changed it.
    func publishJoinedSelection() {
        guard let registry = stateTable.joinedText, let hooks = registry.hooks, let focus = focusedElement,
              let field = registry.members[focus], let state = stateTable.stored(focus, as: TextEditState.self) else { return }
        let count = hooks.text(field).count
        let seen = JoinedTextRegistry.Seen(field: field, anchor: min(state.anchor, count), head: min(state.head, count))
        guard registry.seen != seen else { return }
        registry.seen = seen
        let selection = JoinedSel(anchor: JoinedPos(field: field, offset: seen.anchor), head: JoinedPos(field: field, offset: seen.head))
        registry.applied = selection
        registry.hasApplied = true
        registry.appliedOnContainer = false
        if hooks.read() != selection { registry.write(selection) }
        updateJoinedParts(registry, hooks, selection)
    }

    // MARK: Pointer and text

    /// A pointer event of a joined selection (H7): Shift-click extends, a drag that leaves its member goes on into the members under it,
    /// and committed or marked text goes to the container while it holds the focus. A press in a member is the field's own.
    func dispatchJoinedPointer(_ event: InputEvent) -> Bool {
        guard let registry = stateTable.joinedText, let hooks = registry.hooks else { return false }
        switch event {
        case .mouseDown(let mouse): return joinedPress(mouse, registry, hooks)
        case .mouseDragged(let mouse): return joinedDrag(mouse, registry, hooks)
        case .mouseUp:
            registry.dragOrigin = nil
            registry.dragAnchor = nil
            registry.spanningDrag = false
            return false
        case .textInput(let inserted):
            guard registry.containerHoldsFocus(in: self), let selection = hooks.read() else { return false }
            replaceJoined(registry, selection, with: inserted)
            return true
        case .textComposition(let composition):
            guard registry.containerHoldsFocus(in: self), let selection = hooks.read() else { return false }
            if composition.text.isEmpty {
                registry.pendingComposition = nil
                return true
            }
            if selection.anchor != selection.head { replaceJoined(registry, selection, with: "") }
            registry.pendingComposition = composition   // held until the member the caret is in has the focus; the latest wins
            if let applied = registry.applied, !registry.needsContainer(applied) { applyJoinedSelection(registry, hooks, applied) }
            return true
        default:
            return false
        }
    }

    /// The members under the last frame's hitboxes: field, hitbox, target. Read at a drag event only.
    private func joinedMemberBoxes(_ registry: JoinedTextRegistry) -> [(field: AnyHashable, box: Hitbox, target: TextInputTarget)] {
        var result: [(AnyHashable, Hitbox, TextInputTarget)] = []
        for box in lastHitboxes {
            guard let target = box.handlers.textInput, let field = target.joined?.id, registry.elements[field] == box.id else { continue }
            result.append((field, box, target))
        }
        return result
    }

    private func joinedPress(_ mouse: MouseEvent, _ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks) -> Bool {
        registry.dragOrigin = nil
        registry.dragAnchor = nil
        registry.spanningDrag = false
        registry.goalX = nil
        guard let index = topmostOpaqueHitbox(in: lastHitboxes, at: mouse.position) else { return false }
        let box = lastHitboxes[index]
        guard let target = box.handlers.textInput, let field = target.joined?.id, registry.elements[field] == box.id else { return false }
        guard mouse.modifiers.contains(.shift) else {
            registry.dragOrigin = field
            return false
        }
        let anchor: JoinedPos
        if let selection = hooks.read() {
            anchor = selection.anchor
        } else if let focus = focusedElement, let held = registry.members[focus],
                  let state = stateTable.stored(focus, as: TextEditState.self) {
            anchor = JoinedPos(field: held, offset: min(state.anchor, hooks.text(held).count))
        } else {
            return false
        }
        let local = box.localPoint(mouse.position)
        let head = JoinedPos(field: field, offset: target.boundary(atWindowX: Double(local.x.value), y: Double(local.y.value)))
        setJoined(registry, hooks, JoinedSel(anchor: anchor, head: head))
        return true
    }

    private func joinedDrag(_ mouse: MouseEvent, _ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks) -> Bool {
        guard let origin = registry.dragOrigin, let originElement = registry.elements[origin] else { return false }
        let boxes = joinedMemberBoxes(registry)
        guard let originBox = boxes.first(where: { $0.box.id == originElement }) else { return false }
        if !registry.spanningDrag {
            if originBox.box.bounds.contains(mouse.position) { return false }   // inside the member: the field's own drag
            registry.spanningDrag = true
            let state = stateTable.stored(originElement, as: TextEditState.self) ?? TextEditState()
            registry.dragAnchor = JoinedPos(field: origin, offset: min(state.anchor, hooks.text(origin).count))
        }
        guard let anchor = registry.dragAnchor else { return true }
        autoscrollJoinedDrag(mouse, registry, around: originBox.box)
        // The member under the pointer, else the one nearest it vertically.
        func distance(_ box: Hitbox) -> Float {
            let y = mouse.position.y.value
            return y < box.bounds.minY.value ? box.bounds.minY.value - y : y > box.bounds.maxY.value ? y - box.bounds.maxY.value : 0
        }
        guard let nearest = boxes.min(by: { (distance($0.box), $0.box.bounds.minY.value) < (distance($1.box), $1.box.bounds.minY.value) })
        else { return true }
        let bounds = nearest.box.bounds
        let y = min(max(mouse.position.y.value, bounds.minY.value), max(bounds.minY.value, bounds.maxY.value - 1))
        let local = nearest.box.localPoint(Point(x: mouse.position.x, y: Pixels(y)))
        let head = JoinedPos(field: nearest.field,
                             offset: nearest.target.boundary(atWindowX: Double(local.x.value), y: Double(local.y.value)))
        setJoined(registry, hooks, JoinedSel(anchor: anchor, head: head))
        return true
    }

    /// Near the top or bottom edge of the scroller round the drag, moves it by how far the pointer is past the edge (per drag event).
    private func autoscrollJoinedDrag(_ mouse: MouseEvent, _ registry: JoinedTextRegistry, around origin: Hitbox) {
        _ = autoscrollJoined(y: mouse.position.y.value, now: mouse.timestamp ?? lastTick, registry, around: origin.bounds.origin)
    }

    /// The scroll a pointer at window `y` asks of the scroller round `origin`: by how far it is past the edge band. Also what a touch
    /// handle held beyond the edge asks of every frame (`UT-K`). Returns whether a scroller was moved.
    @discardableResult
    func autoscrollJoined(y: Float, now: Double, _ registry: JoinedTextRegistry, around origin: Point<Pixels>) -> Bool {
        guard let container = registry.containerID else { return false }
        let candidates = lastHitboxes.filter {
            $0.scroll == .vertical && $0.scrollTakes.contains(.vertical) && FocusRegistry.id($0.id, isWithin: container)
                && $0.bounds.contains(origin)
        }
        guard let scroller = candidates.min(by: { $0.bounds.size.height.value < $1.bounds.size.height.value }) else { return false }
        let edge: Float = 24
        let delta: Float
        if y < scroller.bounds.minY.value + edge {
            delta = -(scroller.bounds.minY.value + edge - y)
        } else if y > scroller.bounds.maxY.value - edge {
            delta = y - (scroller.bounds.maxY.value - edge)
        } else {
            return false
        }
        stateTable.yieldTouchScroll(to: scroller.id, reportsPhase: true)
        stateTable.withState(scroller.id, initial: ScrollState()) {
            guard $0.viewportExtent > 0 else { return }
            let base = ScrollChrome.currentOffset($0, now: now)
            $0.offset = max(0, base + Double(delta))
            $0.glide = nil
            $0.residue = 0
            $0.lastScrollTime = now
        }
        return true
    }

    // MARK: Keys

    /// A key of a joined selection (H8): arrows across members, ⌘A, and the edits of a selection the container holds.
    func dispatchJoinedKey(_ event: InputEvent) -> Bool {
        guard let registry = stateTable.joinedText, let hooks = registry.hooks, case .keyDown(let key) = event,
              let focus = focusedElement else { return false }
        let name = key.charactersIgnoringModifiers
        if name != TextEditing.upArrow, name != TextEditing.downArrow { registry.goalX = nil }
        if registry.containerHoldsFocus(in: self) { return joinedContainerKey(key, registry, hooks) }
        guard let field = registry.members[focus], let state = stateTable.stored(focus, as: TextEditState.self),
              let target = lastFocusRegistry.textTarget(for: focus), state.composition.text.isEmpty else { return false }
        return joinedMemberKey(key, field, state, target, registry, hooks)
    }

    private func joinedMemberKey(_ key: KeyEvent, _ field: AnyHashable, _ stored: TextEditState, _ target: TextInputTarget,
                                 _ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks) -> Bool {
        let name = key.charactersIgnoringModifiers
        let count = hooks.text(field).count
        let state = stored.clamped(to: count)
        if key.modifiers == .primary, name.lowercased() == "a" {
            guard state.selection == 0..<count else { return false }   // the first ⌘A is the field's
            return selectAllJoined(registry, hooks)
        }
        guard key.modifiers.isSubset(of: .shift) else { return false }
        let shift = key.modifiers.contains(.shift)
        guard shift || state.anchor == state.head else { return false }
        let head = JoinedPos(field: field, offset: state.head)
        let crossed: JoinedPos
        switch name {
        case TextEditing.leftArrow:
            guard state.head == 0 else { return false }
            crossed = joinedLeft(hooks, head)
        case TextEditing.rightArrow:
            guard state.head == count else { return false }
            crossed = joinedRight(hooks, head)
        case TextEditing.upArrow, TextEditing.downArrow:
            let up = name == TextEditing.upArrow
            if let lines = target.lines {
                let line = lines.lineIndex(of: state.head)
                guard up ? line == 0 : line == lines.lines.count - 1 else { return false }
            }
            crossed = joinedVertical(registry, hooks, from: head, up: up)
        default:
            return false
        }
        guard crossed != head else { return true }   // no member to cross into: the edge keeps the caret
        let anchor = shift ? JoinedPos(field: field, offset: state.anchor) : crossed
        setJoined(registry, hooks, JoinedSel(anchor: anchor, head: crossed))
        return true
    }

    private func joinedContainerKey(_ key: KeyEvent, _ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks) -> Bool {
        guard let selection = hooks.read() else { return false }
        let name = key.charactersIgnoringModifiers
        let collapsed = selection.anchor == selection.head
        if key.modifiers == .primary {
            switch name.lowercased() {
            case "a": return selectAllJoined(registry, hooks)
            case "c":
                if chainHasClipboard({ $0.copy != nil }) { return false }
                guard !collapsed, let text = registry.plainText(of: selection) else { return false }
                platformWindow.writeClipboard(text)
                return true
            case "x":
                if chainHasClipboard({ $0.cut != nil }) { return false }
                guard !collapsed, let text = registry.plainText(of: selection) else { return false }
                platformWindow.writeClipboard(text)
                replaceJoined(registry, selection, with: "")
                return true
            case "v":
                if chainHasClipboard({ $0.paste != nil }) { return false }
                guard let text = platformWindow.readClipboard() else { return false }
                replaceJoined(registry, selection, with: text)
                return true
            default: return false
            }
        }
        guard key.modifiers.isSubset(of: .shift) else { return false }
        let shift = key.modifiers.contains(.shift)
        if name == String(KeyEquivalent.return.character) {
            replaceJoined(registry, selection, with: "\n")
            return true
        }
        if name == TextEditing.deleteBackward || name == TextEditing.deleteForward {
            if collapsed {
                let caret = selection.head
                let other = name == TextEditing.deleteBackward ? joinedLeft(hooks, caret) : joinedRight(hooks, caret)
                guard other != caret else { return true }
                replaceJoined(registry, JoinedSel(anchor: other, head: caret), with: "")
            } else {
                replaceJoined(registry, selection, with: "")
            }
            return true
        }
        let moved: JoinedPos
        switch name {
        case TextEditing.leftArrow, TextEditing.rightArrow:
            let left = name == TextEditing.leftArrow
            if !shift, !collapsed, let range = registry.ordered(selection) {
                setJoined(registry, hooks, .caret(left ? range.start : range.end))   // an arrow without Shift collapses to that end
                return true
            }
            moved = left ? joinedLeft(hooks, selection.head) : joinedRight(hooks, selection.head)
        case TextEditing.upArrow, TextEditing.downArrow:
            let up = name == TextEditing.upArrow
            if !shift, !collapsed, let range = registry.ordered(selection) {
                setJoined(registry, hooks, .caret(up ? range.start : range.end))
                return true
            }
            moved = joinedVertical(registry, hooks, from: selection.head, up: up)
        default:
            return false
        }
        setJoined(registry, hooks, JoinedSel(anchor: shift ? selection.anchor : moved, head: moved))
        return true
    }

    private func chainHasClipboard(_ has: (ClipboardAttachment) -> Bool) -> Bool {
        focusChain.contains { id in lastFocusRegistry.clipboardHandler(for: id).map(has) ?? false }
    }

    // MARK: Moves and edits

    /// Writes `selection` to the binding and settles to it now, so the next input of the same turn sees it.
    private func setJoined(_ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks, _ selection: JoinedSel?) {
        registry.write(selection)
        applyJoinedSelection(registry, hooks, selection)
    }

    /// Replaces the range with `text` through the source, once, and puts the caret it returns where the binding says. A source that
    /// answers with an unknown field clears the selection.
    func replaceJoined(_ registry: JoinedTextRegistry, _ selection: JoinedSel, with text: String) {
        guard let hooks = registry.hooks else { return }
        guard let range = registry.ordered(selection) else {
            setJoined(registry, hooks, nil)
            return
        }
        let caret = registry.containerID.map { container in
            StateDispatch.dispatching(to: container) { hooks.replace(range.start, range.end, text) }
        } ?? hooks.replace(range.start, range.end, text)
        setJoined(registry, hooks, caret.map { .caret($0) })
    }

    private func selectAllJoined(_ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks) -> Bool {
        let count = hooks.count()
        guard count > 0 else { return false }
        let first = hooks.field(0), last = hooks.field(count - 1)
        setJoined(registry, hooks, JoinedSel(anchor: JoinedPos(field: first, offset: 0),
                                             head: JoinedPos(field: last, offset: hooks.text(last).count)))
        return true
    }

    /// One Character left of `position`, across the start of its member into the end of the one before.
    private func joinedLeft(_ hooks: JoinedTextHooks, _ position: JoinedPos) -> JoinedPos {
        if position.offset > 0 { return JoinedPos(field: position.field, offset: position.offset - 1) }
        guard let index = hooks.index(position.field), index > 0 else { return position }
        let previous = hooks.field(index - 1)
        return JoinedPos(field: previous, offset: hooks.text(previous).count)
    }

    /// One Character right of `position`, across the end of its member into the start of the next.
    private func joinedRight(_ hooks: JoinedTextHooks, _ position: JoinedPos) -> JoinedPos {
        if position.offset < hooks.text(position.field).count { return JoinedPos(field: position.field, offset: position.offset + 1) }
        guard let index = hooks.index(position.field), index + 1 < hooks.count() else { return position }
        return JoinedPos(field: hooks.field(index + 1), offset: 0)
    }

    /// One line up or down from `position`, at the x the move started at: inside a multi-line member by its lines, across its edge into
    /// the last or first line of the neighbour. A neighbour that is not shown has no lines: its end going up, its start going down.
    private func joinedVertical(_ registry: JoinedTextRegistry, _ hooks: JoinedTextHooks, from position: JoinedPos,
                                up: Bool) -> JoinedPos {
        guard let index = hooks.index(position.field) else { return position }
        var goal = registry.goalX
        if let element = registry.elements[position.field], let target = lastFocusRegistry.textTarget(for: element) {
            let offset = min(position.offset, target.text.count)
            if let lines = target.lines {
                let line = lines.lineIndex(of: offset)
                goal = goal ?? target.originX + lines.x(of: offset)
                let next = line + (up ? -1 : 1)
                if next >= 0, next < lines.lines.count {
                    registry.goalX = goal
                    return JoinedPos(field: position.field, offset: lines.boundary(inLine: next, nearest: (goal ?? 0) - target.originX))
                }
            } else if goal == nil, offset < target.caretOffsets.count {
                goal = target.originX + target.caretOffsets[offset]
            }
        }
        registry.goalX = goal
        let neighbour = index + (up ? -1 : 1)
        guard neighbour >= 0, neighbour < hooks.count() else {
            return JoinedPos(field: position.field, offset: up ? 0 : hooks.text(position.field).count)
        }
        let field = hooks.field(neighbour)
        if let element = registry.elements[field], let target = lastFocusRegistry.textTarget(for: element), let goal {
            if let lines = target.lines {
                let line = up ? lines.lines.count - 1 : 0
                return JoinedPos(field: field, offset: lines.boundary(inLine: line, nearest: goal - target.originX))
            }
            return JoinedPos(field: field, offset: TextEditing.boundary(nearest: goal - target.originX, offsets: target.caretOffsets))
        }
        return JoinedPos(field: field, offset: up ? hooks.text(field).count : 0)
    }
}
