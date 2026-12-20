// iOS stage 2, Task 11 (`UT-J`, record 519): the public vocabulary of a selection across fields. MetalUI-only, on every platform.

/// A place in one field of a joined selection: the field's id and a Character offset into its text.
public struct FieldTextPosition<ID: Hashable & Sendable>: Hashable, Sendable {
    /// The field, by the id its `joinedTextField(_:)` gave it.
    public var field: ID
    /// A Character (grapheme) offset into the field's text.
    public var offset: Int

    /// A position at `offset` in `field`.
    public init(field: ID, offset: Int) {
        self.field = field
        self.offset = offset
    }
}

/// A selection that may span fields: where it started and where it ends (the end that moves).
public struct FieldTextSelection<ID: Hashable & Sendable>: Hashable, Sendable {
    /// Where the selection started.
    public var anchor: FieldTextPosition<ID>
    /// The caret, the end that moves.
    public var head: FieldTextPosition<ID>

    /// A selection from `anchor` to `head`.
    public init(anchor: FieldTextPosition<ID>, head: FieldTextPosition<ID>) {
        self.anchor = anchor
        self.head = head
    }

    /// A caret at `position`.
    public init(caretAt position: FieldTextPosition<ID>) {
        anchor = position
        head = position
    }
}

/// What the app supplies to a joined selection: the order of its fields, their text and how a range of them is replaced. The app owns
/// the text, its undo history and what joining two fields means.
@MainActor
public protocol JoinedTextSource: AnyObject {
    /// The id a field is known by.
    associatedtype ID: Hashable & Sendable

    /// How many fields the document has, shown or not.
    var fieldCount: Int { get }
    /// The field at `index`, in document order.
    func field(at index: Int) -> ID
    /// Where `field` comes in document order, or `nil` when it is not in the document.
    func index(of field: ID) -> Int?
    /// The text of `field`.
    func text(of field: ID) -> String
    /// Replaces from `start` to `end` (document order) and returns the caret after it. `"\n"` in `text` is a Return.
    func replace(from start: FieldTextPosition<ID>, to end: FieldTextPosition<ID>, with text: String) -> FieldTextPosition<ID>
}
