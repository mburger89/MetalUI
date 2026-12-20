import MetalUICore
import MetalUILayout
import MetalUIPlatform

// iOS stage 2, Task 11 (`UT-J`, record 519): the two modifiers of a joined selection. MetalUI-only (class M), on every platform.

extension ElementGroup {
    /// Makes this field a member of the joined selection above it, known there by `id` (MetalUI-only, `UT-J`). An environment write:
    /// the field's prepaint reads it, so it reaches the `TextField`, `TextEditor` or `SecureField` below however the content is wrapped,
    /// and the nearest writer wins. A field with none is outside the joined selection.
    public func joinedTextField<ID: Hashable & Sendable>(_ id: ID) -> EnvironmentScope<Self> {
        environment(\.joinedTextMemberID, AnyHashable(id))
    }
}

extension ProposalElementGroup {
    /// One selection, held by `selection`, across the `joinedTextField(_:)` members below, which `source` orders and edits (MetalUI-only,
    /// `UT-J`).
    ///
    /// - The binding is the truth. A caret or selection inside one shown member is that member's and it has the focus. A selection
    ///   across members, or one whose member is not shown (a lazy row scrolled away), puts the focus on this container: the keyboard
    ///   stays, and typing, Return, Backspace, cut and paste call `source.replace(from:to:with:)` once and write the caret it returns.
    ///   Copy is the nearest `copyable` handler, else the text of the range joined by line breaks.
    /// - Writing the binding moves the focus, also to a member the same update created. Focus that the user or the app moves to
    ///   another member writes the binding.
    /// - A drag that leaves a member goes on into the members under and beside the pointer; an arrow at a member's edge crosses
    ///   into the next, keeping its x position; Shift extends; Shift-click extends; ⌘A selects the member, a second ⌘A all.
    /// - Marked text over a spanning selection first removes the range, then composes in the member the returned caret is in.
    ///
    /// The container takes no press of its own and is not a Tab stop of its own: it holds the focus only while the selection needs it.
    public func joinedTextSelection<Source: JoinedTextSource>(
        _ selection: Binding<FieldTextSelection<Source.ID>?>, source: Source
    ) -> some ProposalElement {
        _ = selection.wrappedValue   // read at build, so a write to the binding redraws and the next frame settles the focus
        return JoinedTextScope(content: self, hooks: JoinedTextHooks(selection: selection, source: source))
    }
}

/// The erased face of a `Binding<FieldTextSelection<ID>?>` and a `JoinedTextSource`: what `JoinedTextRegistry` calls.
@MainActor struct JoinedTextHooks {
    var read: @MainActor () -> JoinedSel?
    var write: @MainActor (JoinedSel?) -> Void
    var count: @MainActor () -> Int
    var field: @MainActor (Int) -> AnyHashable
    var index: @MainActor (AnyHashable) -> Int?
    var text: @MainActor (AnyHashable) -> String
    /// `nil` when the source answers with a field the document does not hold.
    var replace: @MainActor (JoinedPos, JoinedPos, String) -> JoinedPos?

    init<Source: JoinedTextSource>(selection: Binding<FieldTextSelection<Source.ID>?>, source: Source) {
        func erased(_ position: FieldTextPosition<Source.ID>) -> JoinedPos { JoinedPos(field: AnyHashable(position.field), offset: position.offset) }
        func typed(_ position: JoinedPos) -> FieldTextPosition<Source.ID>? {
            (position.field.base as? Source.ID).map { FieldTextPosition(field: $0, offset: position.offset) }
        }
        read = { selection.wrappedValue.map { JoinedSel(anchor: erased($0.anchor), head: erased($0.head)) } }
        write = { value in
            selection.wrappedValue = value.flatMap { value in
                guard let anchor = typed(value.anchor), let head = typed(value.head) else { return nil }
                return FieldTextSelection(anchor: anchor, head: head)
            }
        }
        count = { source.fieldCount }
        field = { AnyHashable(source.field(at: $0)) }
        index = { ($0.base as? Source.ID).flatMap { source.index(of: $0) } }
        text = { ($0.base as? Source.ID).map { source.text(of: $0) } ?? "" }
        replace = { start, end, text in
            guard let start = typed(start), let end = typed(end) else { return nil }
            let caret = source.replace(from: start, to: end, with: text)
            return source.index(of: caret.field) == nil ? nil : erased(caret)
        }
    }
}

/// The proposal wrapper `joinedTextSelection(_:source:)` returns: no layout node of its own, one child, one identity level, as
/// `KeyboardModifier`. It registers the container's focus target (a focusable that takes no press, carrying an external text input so
/// a window holds a text field's focus state while it has the focus) and hands the window's registry its hooks.
struct JoinedTextScope<Content: ProposalElementGroup>: Element {
    var content: Content
    let hooks: JoinedTextHooks

    struct Layout { var content: Content.GroupLayout }

    mutating func requestProposalLayout(_ id: GlobalElementID, pass: inout LayoutPass) -> (ProposalNodeID, Layout) {
        var cursor = 0
        let (children, contentLayout) = content.requestProposalGroupLayout(under: id, at: &cursor, pass: &pass)
        precondition(children.count == 1, "a joined text selection requires one native child")
        return (children[0], Layout(content: contentLayout))
    }

    mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                           pass: inout PrepaintPass) -> Content.GroupPrepaint {
        let registry = pass.frame.stateTable.joinedTextRegistry()
        registry.hooks = hooks
        registry.containerID = id
        var handlers = Handlers()
        handlers.isFocusable = true
        handlers.keyboard = KeyboardAttachment.interactions(.activate, over: nil)
        handlers.textInput = TextInputTarget(external: registry.external)
        let frame = pass.frame
        return frame.sharingRegistrationsWithEffects(at: bounds, register: {
            pass.registerHandlers(handlers, at: bounds, id: id, accessibleText: nil, synthesizesAccessibility: false)
        }, content: { content.prepaintGroup(layout: &layout.content, pass: &pass) })
    }

    mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                        prepaint: inout Content.GroupPrepaint, pass: inout PaintPass) {
        content.paintGroup(layout: &layout.content, prepaint: &prepaint, pass: &pass)
    }
}

extension JoinedTextScope: ProposalElement {}

extension StateTable {
    /// The window's joined-selection registry, made by the first container that declares one (`UT-J`).
    @MainActor
    func joinedTextRegistry() -> JoinedTextRegistry {
        if let joinedText { return joinedText }
        let made = JoinedTextRegistry()
        joinedText = made
        return made
    }
}
