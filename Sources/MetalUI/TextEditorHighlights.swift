import MetalUICore
import MetalUITextSystem

/// A range of a `TextEditor`'s text drawn in its own colours (ruling `MD-AB`): a foreground, a background, or both.
///
/// MetalUI-only. SwiftUI's styled editable text is `TextEditor(text: Binding<AttributedString>)`; this is the
/// smaller shape for an app that derives ranges from a plain `String` (a `{{token}}` marker in a prompt) and wants
/// them coloured, nothing more: no font, no atomic selection, no click handling.
///
/// `range` is into the string ``TextEditor/textEditorHighlights(_:)``'s closure was given. A range out of that
/// string's bounds is clamped, one that ends up empty draws nothing, and of overlapping ranges the later one wins
/// for each colour it sets.
public struct TextEditorHighlight: Sendable, Equatable {
    /// The highlighted characters, in the string the closure was given.
    public var range: Range<String.Index>
    /// The glyphs' colour over `range`; `nil` leaves the editor's text colour.
    public var foreground: Color?
    /// A fill behind `range`, one rectangle per line it covers; `nil` draws none.
    public var background: Color?

    /// A highlight of `range` with the given colours.
    public init(_ range: Range<String.Index>, foreground: Color? = nil, background: Color? = nil) {
        self.range = range
        self.foreground = foreground
        self.background = background
    }
}

/// One highlight resolved to `Character` offsets of the text it was derived from.
struct ResolvedHighlight: Equatable {
    var lower: Int
    var upper: Int
    var foreground: Color?
    var background: Color?
}

/// What the editor remembers in its `TextEditState`: the text the closure last ran on and its result in `Character` offsets
/// (`MD-AB`). The closure runs only when `text` differs from this; one array per editor, released with it.
///
/// Equal when the texts are: the result is a function of the text (and the closure), so comparing it (colours and all)
/// would cost allocations the state's compared writes pay on every frame.
struct TextEditorHighlightCache: Equatable {
    var text = ""
    /// Whether `items` was computed for `text`.
    var computed = false
    var items: [ResolvedHighlight] = []
    /// The `Character` offsets of the text's right-to-left characters, found once with `items` (a line holding one is not
    /// highlighted, `MD-AB` item 6).
    var rightToLeft: [Int] = []

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.computed == rhs.computed && lhs.text == rhs.text }
}

extension TextEditorHighlightCache {
    /// Whether `items` was computed for exactly `other`: a byte comparison (the cheap path of `String.==`).
    func isCurrent(for other: String) -> Bool {
        computed && text.utf8.elementsEqual(other.utf8)
    }

    /// `highlights` over `text` in `Character` offsets: clamped into `text`, empty ones dropped, boundaries inside a
    /// grapheme moved outward.
    @MainActor
    static func resolve(_ highlights: [TextEditorHighlight], in text: String) -> [ResolvedHighlight] {
        guard !highlights.isEmpty else { return [] }
        // The UTF-16 offset of every grapheme boundary.
        var boundaries = [0]
        var total = 0
        for character in text {
            total += character.utf16.count
            boundaries.append(total)
        }
        func offset(_ index: String.Index, roundUp: Bool) -> Int {
            let clamped = min(max(index, text.startIndex), text.endIndex)
            let unit = text.utf16.distance(from: text.startIndex, to: clamped)
            var low = 0, high = boundaries.count - 1   // the last boundary <= unit
            while low < high {
                let mid = (low + high + 1) / 2
                if boundaries[mid] <= unit { low = mid } else { high = mid - 1 }
            }
            return roundUp && boundaries[low] < unit ? min(low + 1, boundaries.count - 1) : low
        }
        var items: [ResolvedHighlight] = []
        for highlight in highlights where highlight.foreground != nil || highlight.background != nil {
            let lower = offset(highlight.range.lowerBound, roundUp: false)
            let upper = offset(highlight.range.upperBound, roundUp: true)
            if lower < upper {
                items.append(ResolvedHighlight(lower: lower, upper: upper, foreground: highlight.foreground,
                                               background: highlight.background))
            }
        }
        return items
    }

    /// Runs `provider` when `text` is not the text `state` holds a result for and stores the result in the editor's state
    /// (a compared write: an unchanged result is a read). `state` is the copy the phase works from, brought up to date.
    @MainActor
    static func refresh(_ id: GlobalElementID, text: String, provider: @escaping @MainActor (String) -> [TextEditorHighlight],
                        state: inout TextEditState, pass: inout PrepaintPass) {
        if state.highlights.isCurrent(for: text) { return }
        let fresh = TextEditorHighlightCache(text: text, computed: true, items: resolve(provider(text), in: text),
                                            rightToLeft: text.enumerated().compactMap { MultilineText.isRightToLeft($1) ? $0 : nil })
        pass.withState(id, initial: TextEditState(), unchanged: ==) { $0.highlights = fresh }
        state.highlights = fresh
    }
}

extension TextEditor {
    /// Draws app-derived ranges of this editor's text in their own colours — MetalUI-only (ruling `MD-AB`).
    ///
    /// `highlights` runs on the editor's text when it first appears and after each change to it, never per frame,
    /// and its ranges apply to that text, so typing inside a range recolours it at once. Only a foreground and a
    /// background colour are drawn: the caret, the selection (drawn over a background), the marked text of an input
    /// method, undo and accessibility are unchanged. A background is one rectangle per line a range covers.
    ///
    /// It works with every initializer, a placeholder's included (the placeholder itself is not highlighted). It
    /// returns `TextEditor`, as `TextEditor.textEditorStyle(_:)` does, so the two go in either order; call it before
    /// a modifier that returns another type (`.frame`, `.padding`, `.onKeyPress`).
    ///
    /// ```swift
    /// TextEditor(text: $prompt)
    ///     .textEditorHighlights { text in
    ///         tokens(in: text).map { TextEditorHighlight($0, foreground: .white, background: .blue) }
    ///     }
    /// ```
    public func textEditorHighlights(_ highlights: @escaping @MainActor (String) -> [TextEditorHighlight]) -> TextEditor {
        var copy = self
        copy.highlightProvider = highlights
        copy.hasHighlights = true
        return copy
    }
}
