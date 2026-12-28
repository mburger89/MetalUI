import MetalUILayout
import MetalUITextSystem

// The layout memo's leaf keys (C14 lane 1, `IV-E`, `IV-N`). A key covers **every
// input its leaf's measure closure reads besides the proposal**; the closure must
// be a pure function of the key and the proposal. Only these leaves are keyed;
// every other leaf (rich text, images, controls, third-party) is unkeyed and makes
// its ancestors unmatchable. Adding a site is one key here plus a "key covers the
// closure" test (`LayoutMemoKeyTests`).

/// A plain text leaf: what `proposalTextMeasurement` reads — the string, the
/// resolved font, the line limit, truncation, alignment, line spacing and left-to-right words of the
/// resolved style,
/// and the text system (a different system measures differently). **Not** the
/// foreground colour, which the measure ignores, so a colour change is
/// signature-identical, and **not** the scale factor, which no measure call takes
/// (`placeGlyphs` does; `IV-N`).
struct TextLeafKey: Hashable {
    let string: String
    let font: FontKey
    let minLines: Int?
    let maxLines: Int?
    let truncation: TextTruncation
    let alignment: TextLineAlignment
    let lineSpacing: Double
    let leftToRightWords: Bool
    let system: ObjectIdentifier

    @MainActor
    init(_ string: String, font: FontKey, style: ResolvedTextStyle, system: any TextSystem) {
        self.string = string
        self.font = font
        minLines = style.lineLimit.min
        maxLines = style.lineLimit.max
        truncation = style.truncation
        alignment = style.alignment
        lineSpacing = style.lineSpacing
        leftToRightWords = style.leftToRightWords
        self.system = ObjectIdentifier(system)
    }
}

/// A styled text leaf that opted in (`ProposalText.keyingRichLayout()`, `BM-R`): what `richTextMeasurement` reads — the text with
/// its runs' fonts, kerning, tracking and baseline offsets, the line limit, truncation and alignment of the resolved style,
/// and the text system. **Not** the paints (colours, backgrounds, underlines, links), which measurement ignores.
struct RichTextLeafKey: Hashable {
    let text: StyledText
    let minLines: Int?
    let maxLines: Int?
    let truncation: TextTruncation
    let alignment: TextLineAlignment
    let lineSpacing: Double
    let leftToRightWords: Bool
    let system: ObjectIdentifier

    @MainActor
    init(_ resolved: ResolvedRichText, system: any TextSystem) {
        text = resolved.text
        minLines = resolved.style.lineLimit.min
        maxLines = resolved.style.lineLimit.max
        truncation = resolved.style.truncation
        alignment = resolved.style.alignment
        lineSpacing = resolved.style.lineSpacing
        leftToRightWords = resolved.style.leftToRightWords
        self.system = ObjectIdentifier(system)
    }
}

/// A `Divider`: its axis (`Divider.measurement(for:vertical:)`).
struct DividerLeafKey: Hashable { let vertical: Bool }

/// A built-in shape with the default `sizeThatFits` (the proposal, 10 on a nil
/// axis) or `Circle`'s: a function of its type alone.
struct ShapeLeafKey: Hashable { let type: ObjectIdentifier }

/// `Rectangle`: `Rectangle.measurement(for:width:height:respondsToProposal:)`.
struct RectangleLeafKey: Hashable {
    let width: Double
    let height: Double
    let respondsToProposal: Bool
}

/// A `Color` used as a view: the proposal, 10 on a nil axis (`Color.measurement(for:)`).
struct ColorLeafKey: Hashable {}

/// A legacy container with no child lowered to a leaf: always 0 x 0, whatever the proposal.
struct EmptyContainerLeafKey: Hashable {}

/// The gradient fill leaf: the proposal, 10 on a nil axis.
struct GradientLeafKey: Hashable {}

/// A `GPUSurface`: the proposal, 10 on a nil axis (`MV-B`). Its draw closure,
/// policy and value are paint's and cannot reach layout.
struct GPUSurfaceLeafKey: Hashable {}

/// The key of a shape the memo may reuse, `nil` for a conformer outside the
/// built-ins (its `sizeThatFits` is user code).
func builtInShapeLeafKey<S: Shape>(_ shape: S) -> ShapeLeafKey? {
    switch shape {
    case is RoundedRectangle, is Circle, is Capsule, is Ellipse:
        ShapeLeafKey(type: ObjectIdentifier(S.self))
    default:
        nil
    }
}

/// A `CodeView` (`CV-N`): a function of the proposal alone — greedy on both axes, a fixed nominal size on
/// a nil axis. **It reads nothing of the buffer, the decorations or the font**, so a keystroke, a scroll or
/// a highlight never invalidates an ancestor's memo.
struct CodeViewLeafKey: Hashable {
    static let nominalWidth = 480.0
    static let nominalHeight = 320.0
}
