import MetalUICodeBuffer
import Observation

/// A registered style of a `CodeDecorations`' table; zero is the first registered style.
public struct CodeStyleID: Hashable, Sendable {
    /// The table index.
    public let rawValue: UInt16

    /// The style at `rawValue` in the table that issued it.
    public init(rawValue: UInt16) { self.rawValue = rawValue }
}

/// A line drawn under a highlight run: a straight line in one of ``Text/LineStyle/Pattern``'s patterns, or the
/// wavy squiggle an editor shows under a diagnostic (`CV-AM`, `CV-AN`).
///
/// It never changes where glyphs go, so a style that differs only in its underline reshapes no line. Where
/// layers overlap, the highest layer's underline wins per stretch. A run with no characters (a diagnostic at
/// an offset) draws one character wide; at the end of a line it draws one space advance past the last glyph.
public struct CodeUnderline: Hashable, Sendable {
    /// What the line looks like.
    public enum Shape: Hashable, Sendable {
        /// A straight line in `pattern`, at the face's own underline position and thickness; a dashed
        /// pattern's cycle starts at the line's first column, so it does not shimmer as the view scrolls.
        case line(Text.LineStyle.Pattern)
        /// A squiggle 1.5 points from its centre line to a crest and 4 points per period at a 12-point face (both
        /// scale with the font size), 1 point thick, centred on the face's underline position, its phase anchored
        /// at the line's first column.
        case wavy
    }

    /// The line's shape.
    public var shape: Shape
    /// The line's colour; `nil` is the colour of the text the line starts under.
    public var color: Color?

    /// An underline of `shape`, coloured `color` (`nil`: the text's colour).
    public init(_ shape: Shape = .line(.solid), color: Color? = nil) {
        self.shape = shape
        self.color = color
    }

    /// A squiggle coloured `color` (`nil`: the text's colour).
    public static func wavy(_ color: Color? = nil) -> CodeUnderline { CodeUnderline(.wavy, color: color) }

    /// The straight underline `style` names: its pattern and colour.
    public init(_ style: Text.LineStyle) {
        self.init(.line(style.pattern), color: style.color)
    }
}

/// What a highlight run looks like: a text colour, a background, an underline, an italic slope, a weight, or any of
/// them. Slope and weight are the font's real faces (`CV-BY`, amending `CV-L`).
public struct CodeStyle: Hashable, Sendable {
    /// The glyph colour; `nil` keeps the layer below's, else the theme's.
    public var foreground: Color?
    /// A background painted under the run's text; `nil` paints none.
    public var background: Color?
    /// A line drawn under the run's text; `nil` draws none. Never part of what a cached line layout depends
    /// on (`CV-AM`).
    public var underline: CodeUnderline?
    /// Whether the run's text is in the font's italic face; `nil` keeps the layer below's, `false` turns italic off
    /// (`CV-BY`). Drawn with the family's real italic face: a family without one keeps its upright face, nothing is
    /// slanted by the framework.
    public var italic: Bool?
    /// The run's weight; `nil` keeps the layer below's, `.regular` turns weight off (`CV-BY`). Drawn with the family's
    /// real face of that weight (the nearest the family has); nothing is emboldened by the framework. A different
    /// face reshapes the line, so a run's text takes its own advances.
    public var weight: Font.Weight?

    /// A style of `foreground` text over `background`, underlined by `underline`, in the `italic` slope and `weight`.
    public init(foreground: Color? = nil, background: Color? = nil, underline: CodeUnderline? = nil,
                italic: Bool? = nil, weight: Font.Weight? = nil) {
        self.foreground = foreground
        self.background = background
        self.underline = underline
        self.italic = italic
        self.weight = weight
    }
}

/// `style` over the UTF-8 byte `range` of the buffer's text.
public struct CodeStyleRun: Sendable {
    /// The bytes the style covers.
    public var range: Range<Int>
    /// The style, from ``CodeDecorations/register(_:)``.
    public var style: CodeStyleID

    /// A run.
    public init(range: Range<Int>, style: CodeStyleID) {
        self.range = range
        self.style = style
    }
}

/// A mark in a ``CodeView``'s change lane (`CV-BS`): the colour of a version-control change beside a row, in its own
/// lane between the line numbers and the fold chevrons, so it shows on the same row as a ``CodeLineDecoration/gutterBar``.
public enum CodeChangeBar: Hashable, Sendable {
    /// A line that was added: a 3 pt bar in the lane.
    case added(Color)
    /// A line that was changed: a 3 pt bar in the lane.
    case modified(Color)
    /// Lines were deleted above this row: a small triangle at the row's top edge pointing into the text (VS Code's mark).
    case deletedAbove(Color)

    /// The colour the mark is drawn in.
    public var color: Color {
        switch self {
        case .added(let c), .modified(let c), .deletedAbove(let c): return c
        }
    }
}

/// A tint and a gutter bar over buffer rows (a diff hunk, an author, a diagnostic).
public struct CodeLineDecoration: Sendable {
    /// The rows (0-based buffer rows), as of the `asOf` version they are given at.
    public var lines: Range<Int>
    /// The colour of a thin bar in the gutter beside the rows; `nil` draws none.
    public var gutterBar: Color?
    /// A tint across the rows' full width; `nil` draws none.
    public var background: Color?
    /// A mark drawn in the gutter beside each of the rows (a diagnostic's severity glyph, say), in the marker
    /// lane or, with ``CodeView/gutterMarkerLane(_:)`` off, in place of the line number (`CV-AP`). A press on it
    /// is a ``CodeGutterHit`` with source ``CodeGutterHit/Source/gutterMarker``; `nil` draws none.
    public var gutterMarker: CodeGutterMarker?
    /// An app-defined identifier handed back in the ``CodeGutterHit`` of a click or context menu on this
    /// decoration's gutter bar or marker (an edit's id, say); `nil` for none. Decorations with different tags never
    /// merge into one hit range.
    public var tag: UInt64?
    /// A mark in the change lane beside each of the rows (`CV-BS`); `nil` draws none. The first one any owner gives
    /// reserves the lane (see ``CodeView/changeLane(_:)``). A press on it is a ``CodeGutterHit`` with source
    /// ``CodeGutterHit/Source/changeBar`` and this decoration's ``tag``.
    public var changeBar: CodeChangeBar?

    /// A decoration of `lines`.
    public init(lines: Range<Int>, gutterBar: Color? = nil, background: Color? = nil, gutterMarker: CodeGutterMarker? = nil,
                tag: UInt64? = nil, changeBar: CodeChangeBar? = nil) {
        self.changeBar = changeBar
        self.lines = lines
        self.gutterBar = gutterBar
        self.background = background
        self.gutterMarker = gutterMarker
        self.tag = tag
    }
}

/// Who gave a set of line decorations or virtual rows to a ``CodeDecorations`` (`CV-AO`): a name and a priority.
///
/// Each owner's decorations are set, replaced and removed on their own, so a diff and a language server can both
/// decorate one view without erasing each other. Owners are told apart by `name` (a second value with the same name
/// is the same owner, with the priority it was last given). Where two owners decorate the same row, the **higher
/// priority wins each field** (the tint, the gutter bar with its tag, the marker) with no blending, and a tie goes to
/// the later name; virtual rows of two owners at one gap sit in ascending priority, the lower priority first. The
/// default owner is ``default``: it is what every call without an `owner:` uses.
public struct CodeDecorationOwner: Hashable, Sendable {
    /// The owner's name, which identifies it ("diff", "lsp").
    public var name: String
    /// The owner's rank: the higher wins a row's tint, bar and marker, and sits later at a shared gap.
    public var priority: Int

    /// An owner called `name`.
    public init(_ name: String, priority: Int = 0) {
        self.name = name
        self.priority = priority
    }

    /// The owner of every call that names none: priority 0.
    public static let `default` = CodeDecorationOwner("")
}

/// One stretch of the buffer as ``CodeView`` paints it: the merged style of every highlight layer
/// (``CodeDecorations/paintedRuns(in:)``, `CV-AT`).
public struct CodePaintedRun: Equatable, Sendable {
    /// The bytes the style covers, in the buffer's current version.
    public var range: Range<Int>
    /// The style painted there: the highest layer's foreground, the background painted last (the topmost
    /// layer that sets one; a translucent one over a lower layer's is not blended here), and the highest layer's underline. A field no layer sets is `nil`.
    public var style: CodeStyle

    /// A painted run.
    public init(range: Range<Int>, style: CodeStyle) {
        self.range = range
        self.style = style
    }
}

/// A gutter bar as ``CodeView`` paints it (``CodePaintedLineDecoration/gutterBar``, `CV-BZ`).
public struct CodePaintedGutterBar: Equatable, Sendable {
    /// The bar's colour.
    public var color: Color
    /// The buffer rows the one bar spans: neighbouring rows with the same colour, tag and owner are one bar, however
    /// an edit has split them. Every row of the span reads the same bar.
    public var lines: Range<Int>
    /// The tag the app gave the decoration (``CodeLineDecoration/tag``), the one a click on the bar reports.
    public var tag: UInt64?
    /// The name of the owner whose bar this is; `nil` for the default owner.
    public var owner: String?

    /// A painted gutter bar.
    public init(color: Color, lines: Range<Int>, tag: UInt64? = nil, owner: String? = nil) {
        self.color = color
        self.lines = lines
        self.tag = tag
        self.owner = owner
    }
}

/// What ``CodeView`` paints on one buffer row, merged across decoration owners
/// (``CodeDecorations/paintedLineDecoration(row:)``, `CV-BZ`). Each field names the owner that won it, `nil` for the
/// default owner: the owners can differ per field, as the higher priority wins each field alone.
public struct CodePaintedLineDecoration: Equatable, Sendable {
    /// The tint across the row, or `nil` for none.
    public var background: Color?
    /// The owner whose tint it is.
    public var backgroundOwner: String?
    /// The gutter bar over the row, or `nil` for none.
    public var gutterBar: CodePaintedGutterBar?
    /// The gutter marker on the row, or `nil` for none (an empty text paints nothing and reads as `nil`).
    public var gutterMarker: CodeGutterMarker?
    /// The tag of the marker's decoration.
    public var gutterMarkerTag: UInt64?
    /// The owner whose marker it is.
    public var gutterMarkerOwner: String?
    /// The change-lane mark on the row, or `nil` for none.
    public var changeBar: CodeChangeBar?
    /// The tag of the change mark's decoration.
    public var changeBarTag: UInt64?
    /// The owner whose change mark it is.
    public var changeBarOwner: String?

    /// A painted line decoration; every field defaults to none.
    public init(background: Color? = nil, backgroundOwner: String? = nil, gutterBar: CodePaintedGutterBar? = nil,
                gutterMarker: CodeGutterMarker? = nil, gutterMarkerTag: UInt64? = nil, gutterMarkerOwner: String? = nil,
                changeBar: CodeChangeBar? = nil, changeBarTag: UInt64? = nil, changeBarOwner: String? = nil) {
        self.background = background
        self.backgroundOwner = backgroundOwner
        self.gutterBar = gutterBar
        self.gutterMarker = gutterMarker
        self.gutterMarkerTag = gutterMarkerTag
        self.gutterMarkerOwner = gutterMarkerOwner
        self.changeBar = changeBar
        self.changeBarTag = changeBarTag
        self.changeBarOwner = changeBarOwner
    }
}

/// One group of virtual lines as ``CodeView`` paints it (``CodeDecorations/paintedVirtualRows(at:)``, `CV-CA`). A group
/// is one owner's, so one owner covers every field; the buffer rows' ``CodePaintedLineDecoration`` does not fit (its bar
/// spans buffer rows, which a virtual row has none of).
public struct CodePaintedVirtualRow: Equatable, Sendable {
    /// Where the group sits, as the gap it was given at now is (`.before`, or `.after` for a group given so).
    public var anchor: CodeVirtualRow.Anchor
    /// The lines, each cut at its first line break, one display row each.
    public var lines: [String]
    /// The tint across the lines, or `nil` for none.
    public var background: Color?
    /// The bar in the gutter beside the lines, or `nil` for none.
    public var gutterBar: Color?
    /// The marker drawn in the number column of every line, or `nil` for none (an empty text paints nothing).
    public var gutterMarker: CodeGutterMarker?
    /// The tag a click on the bar reports.
    public var tag: UInt64?
    /// The name of the owner that gave the group; `nil` for the default owner.
    public var owner: String?

    /// A painted virtual row.
    public init(anchor: CodeVirtualRow.Anchor, lines: [String], background: Color? = nil, gutterBar: Color? = nil,
                gutterMarker: CodeGutterMarker? = nil, tag: UInt64? = nil, owner: String? = nil) {
        self.anchor = anchor
        self.lines = lines
        self.background = background
        self.gutterBar = gutterBar
        self.gutterMarker = gutterMarker
        self.tag = tag
        self.owner = owner
    }
}

/// An ordered family of highlight runs. A later layer's foreground wins; backgrounds are painted in layer
/// order, so `annotations` (authorship tints, say) sit under the syntax text colours (`CV-K`).
public enum CodeHighlightLayer: Int, Comparable, CaseIterable, Sendable {
    /// Per-range background tints the app computes (authorship, blame), drawn under the other layers.
    case annotations
    /// The language's syntax colours; the layer the provider fills.
    case syntax
    /// Semantic tokens from a language server.
    case semantic
    /// Diagnostics.
    case diagnostics

    /// Layers compare by drawing order.
    public static func < (a: CodeHighlightLayer, b: CodeHighlightLayer) -> Bool { a.rawValue < b.rawValue }
}

/// The colours a `CodeView` draws with when a style names none.
public struct CodeTheme: Equatable, Sendable {
    /// The text colour of a run no layer colours.
    public var foreground: Color
    /// The view's fill.
    public var background: Color
    /// The selection rectangles.
    public var selection: Color
    /// The selection rectangles while the view is not the focused element of a key window (`CV-BB`): another
    /// split has the focus, or the window is not key. The default is AppKit's
    /// `unemphasizedSelectedTextBackgroundColor`, #DCDCDC in light and #464646 in dark.
    public var inactiveSelection: Color
    /// The caret; `nil` draws it in ``foreground``.
    public var caret: Color?
    /// The line numbers.
    public var gutterForeground: Color
    /// The gutter's fill; `nil` shows the view's.
    public var gutterBackground: Color?
    /// The background of every find match (``CodeDecorations/findMatches``), under the selection.
    public var findMatch: Color
    /// The background of the current find match (``CodeDecorations/currentMatch``); distinct from ``findMatch``.
    public var currentFindMatch: Color
    /// A 1 pt inset border round the current find match (``CodeDecorations/currentMatch``), drawn on top of the find
    /// fills and the selection and under the text, one stroke per row the match covers (`CV-CC`). `nil` (the default)
    /// draws none and costs nothing. A border tells the current match apart where no fill can sit far enough from
    /// ``findMatch`` and keep the text readable on it; VS Code and Zed draw one.
    public var currentFindMatchBorder: Color?
    /// A tint across the row of the caret while nothing is selected; `nil` (the default) draws none.
    public var currentLine: Color?
    /// The tint of the placeholders of a running snippet other than the current one (``CodeSelectionState/isSnippetActive``,
    /// `CV-BR`); a faint wash by default, `nil` draws none. The current placeholder is the selection.
    public var snippetPlaceholder: Color?

    /// The default ``inactiveSelection``: AppKit's `unemphasizedSelectedTextBackgroundColor` as the probe
    /// `appkit-inactive-selection.swift` recorded it (`CV-BB`), on every platform.
    public static let defaultInactiveSelection = Color(light: Color(hex: 0xDCDCDC), dark: Color(hex: 0x464646))

    /// A theme; the defaults follow the window's theme.
    public init(foreground: Color = .textPrimary,
                background: Color = Color(.surface),
                selection: Color = Color.accentColor.opacity(0.3),
                gutterForeground: Color = Color.textPrimary.opacity(0.4),
                gutterBackground: Color? = nil,
                caret: Color? = nil,
                findMatch: Color = Color.yellow.opacity(0.35),
                currentFindMatch: Color = Color.orange.opacity(0.65),
                currentLine: Color? = nil,
                inactiveSelection: Color = CodeTheme.defaultInactiveSelection,
                snippetPlaceholder: Color? = Color.textPrimary.opacity(0.12),
                currentFindMatchBorder: Color? = nil) {
        self.currentFindMatchBorder = currentFindMatchBorder
        self.snippetPlaceholder = snippetPlaceholder
        self.inactiveSelection = inactiveSelection
        self.findMatch = findMatch
        self.currentFindMatch = currentFindMatch
        self.currentLine = currentLine
        self.caret = caret
        self.foreground = foreground
        self.background = background
        self.selection = selection
        self.gutterForeground = gutterForeground
        self.gutterBackground = gutterBackground
    }
}

/// Answers for rows a `CodeView` showed or is about to show whose highlights are unknown or stale.
///
/// MetalUI calls it after a frame, outside every phase, at most once per frame and not again for the
/// same rows until the buffer or the decorations change. Answer now or later with
/// ``CodeDecorations/setHighlights(_:in:layer:asOf:)``; until then the rows draw their old, shifted runs.
@MainActor
public protocol CodeHighlightProvider: AnyObject {
    /// `rows` (buffer rows) need highlights in ``CodeHighlightLayer/syntax``. `snapshot` is the text now.
    ///
    /// Answer with a range covering the rows: either `lineRange(rows.lowerBound).lowerBound ..< lineRange(rows.upperBound - 1).upperBound`
    /// (newline of the last row left out) or one through its newline is fine, and a blank last row counts as
    /// answered by the first. See ``CodeDecorations/setHighlights(_:in:layer:asOf:)``.
    func decorations(_ decorations: CodeDecorations, needHighlightsForRows rows: Range<Int>, in snapshot: CodeSnapshot)
}

/// What a highlight layer holds for a stretch of bytes.
struct HighlightPayload: Equatable {
    enum State: UInt8 { case unknown, stale, valid }
    var style: CodeStyleID?
    var state: State
    static let unknown = HighlightPayload(style: nil, state: .unknown)
}

/// One named owner's runs in one layer (`CV-BV`).
final class HighlightSubLayer {
    let layer: Int
    let ownerID: UInt16
    let tree: RunTree<HighlightPayload>
    var hasStyles = false
    init(layer: Int, ownerID: UInt16, tree: RunTree<HighlightPayload>) {
        self.layer = layer
        self.ownerID = ownerID
        self.tree = tree
    }
}

/// A tree styling reads, with the layer it belongs to and its sub-layer (`nil` for the default owner's tree).
struct HighlightSource {
    let tree: RunTree<HighlightPayload>
    let layer: Int
    let sub: HighlightSubLayer?
}

/// What the line-decoration tree holds for a stretch of rows.
package struct LineDecorationPayload: Equatable {
    package var gutterBar: Color?
    package var background: Color?
    /// The app's tag (`CodeLineDecoration.tag`); part of the payload so differently tagged neighbours stay apart.
    package var tag: UInt64?
    /// The owner (a ``CodeDecorationOwner`` table index; 0 the default) that gave the bar and its tag (`CV-AO`).
    package var owner: UInt16 = 0
    /// The gutter marker, with its own tag and owner: after a merge they can come from another owner than the bar.
    package var marker: CodeGutterMarker?
    package var markerTag: UInt64?
    package var markerOwner: UInt16 = 0
    /// The change-lane mark, with its own tag and owner: after a merge they can come from another owner than the bar (`CV-BS`).
    package var changeBar: CodeChangeBar?
    package var changeTag: UInt64?
    package var changeOwner: UInt16 = 0
    var isEmpty: Bool { gutterBar == nil && background == nil && marker == nil && changeBar == nil }
}

/// One edit's effect on rows, kept so decorations given `asOf` an older version can be shifted forward.
private struct RowDelta {
    let version: UInt64
    let afterRow: Int
    let removed: Int
    let inserted: Int
}

/// The highlights and line decorations of a ``CodeBuffer`` (`CV-K`).
///
/// It follows the buffer's edits itself: every read first drains an edit cursor and shifts its runs and
/// decorations, in O(log n) per edit, so typing never flashes unstyled text. A run given for an older
/// version (`asOf`) is mapped forward through the edits since. Observable: assigning ``theme``, registering
/// a style and every `set…`/`invalidate…` call redraws the views showing it.
@MainActor @Observable
public final class CodeDecorations { // swiftlint:disable:this type_body_length - the decoration store and its queries share one private state
    /// The buffer these decorations belong to.
    @ObservationIgnored public let buffer: CodeBuffer
    /// The colours used where a style names none.
    public var theme: CodeTheme
    /// Asked for rows whose highlights are unknown or stale. Not retained.
    @ObservationIgnored public weak var highlightProvider: (any CodeHighlightProvider)?
    /// Bumped by every change the views must redraw for; the one observed stamp.
    private(set) var revision: UInt64 = 0

    @ObservationIgnored private var styles: [CodeStyle] = []
    @ObservationIgnored private var styleIDs: [CodeStyle: CodeStyleID] = [:]
    @ObservationIgnored private var layers: [RunTree<HighlightPayload>]
    /// Whether a layer has ever been given a styled run since its last reset: a layer that has not is skipped.
    @ObservationIgnored private var layerHasStyles: [Bool]
    @ObservationIgnored private var anyLayerHasStyles = false
    /// The named owners' highlight sub-layers (`CV-BV`): empty until an owner pushes runs, so the default-only
    /// path reads `layers` exactly as before.
    @ObservationIgnored private var subLayers: [HighlightSubLayer] = []
    /// What styling reads, in paint order (layer, priority, name): the default trees and the sub-layers merged.
    @ObservationIgnored private var sources: [HighlightSource] = []
    /// Whether any layer has ever been given a run whose style underlines: until then no line asks for underlines.
    @ObservationIgnored private var anyLayerHasUnderlines = false
    /// Whether any run given to a layer or a virtual row sets an italic or a weight (`CV-BY`): until then no line
    /// looks for faces and the view resolves no face font, so a view with none does what it did before.
    @ObservationIgnored private var anyLayerHasFaces = false
    /// What painting and hit-testing read: the one owner's tree itself while only one owner has line decorations,
    /// else the materialised merge of every owner's (`CV-AO`).
    @ObservationIgnored private var lines: RunTree<LineDecorationPayload>
    /// Each owner's line decorations, by owner id; the default owner (id 0) is always first.
    @ObservationIgnored private var lineTrees: [(id: UInt16, tree: RunTree<LineDecorationPayload>)]
    /// The owners, by id (the index): ids are never reused, so a payload's id stays valid.
    @ObservationIgnored private var ownerTable: [CodeDecorationOwner] = [.default]
    @ObservationIgnored private var ownerIDs: [String: UInt16] = ["": 0]
    /// The ids that have given virtual rows: while only one has, a set builds in place like before.
    @ObservationIgnored private var virtualOwners: Set<UInt16> = []
    /// How many times several owners' decorations were merged into one (a counter, `CV-AO`): a set pays one, a frame none.
    @ObservationIgnored package var ownerMerges = 0
    /// Whether any owner has ever given a gutter marker: the marker lane is then reserved (sticky, `CV-AP`).
    @ObservationIgnored package private(set) var markersEverSet = false
    /// Whether any owner has ever given a change bar: the change lane is then reserved (sticky, `CV-BS`).
    @ObservationIgnored package private(set) var changeBarsEverSet = false
    /// The display rows: buffer rows and the read-only virtual lines between them (`CV-S`).
    @ObservationIgnored let rowMap: CodeRowMap
    @ObservationIgnored private var cursor: CodeEditCursor
    @ObservationIgnored private var deltas: [RowDelta] = []
    @ObservationIgnored private var deltaBase: UInt64
    @ObservationIgnored private var lastRequest: (rows: Range<Int>, version: UInt64, revision: UInt64)?
    @ObservationIgnored package var lineCache = CodeLineCache()
    /// Whether any run given to a layer underlines: until then no row asks for underlines or their metrics (`CV-AM`).
    package var hasUnderlines: Bool { anyLayerHasUnderlines }
    /// Whether any run given sets a face (`CV-BY`): until then no row has a face code and no face font is resolved.
    package var hasFaces: Bool { anyLayerHasFaces }
    /// The bytes of text the line cache has shaped since creation (test observability, `CV-M`).
    package var shapedBytes: Int { lineCache.shapedBytesTotal }
    /// How many highlight runs ``stylingOfLine(_:)`` visited since reset (a counter, `CV-N`).
    @ObservationIgnored package var runsVisited = 0
    /// How many times a line's styling was computed rather than answered from the row cache (a counter, `CV-AH`).
    @ObservationIgnored package var stylingComputations = 0
    /// How many times ``rowsNeedingHighlights(in:snapshot:)`` scanned rows rather than answered from its cache (`CV-AH`).
    @ObservationIgnored package var needingHighlightScans = 0
    /// The buffer version the layers reflect: set by ``sync()``.
    @ObservationIgnored private var appliedVersion: UInt64 = 0
    @ObservationIgnored private var rowCacheKey: (version: UInt64, revision: UInt64)?
    @ObservationIgnored private var stylingCache: [Range<Int>: LineStyling] = [:]
    @ObservationIgnored private var needingCache: (rows: Range<Int>, result: Range<Int>?)?
    private static let rowCacheLimit = 512
    /// The find matches: sorted, disjoint, in the coordinates of the buffer's version at the last ``sync()`` (`CV-AE`).
    @ObservationIgnored private var matches: [Range<Int>] = []
    @ObservationIgnored private var currentIndex: Int?
    /// How many matches ``findSpan(in:)`` and the edit mapping looked at (a counter, `CV-AE`).
    @ObservationIgnored package var findMatchesVisited = 0

    /// Decorations of `buffer`, with no highlights.
    public init(buffer: CodeBuffer) {
        self.buffer = buffer
        self.theme = CodeTheme()
        let count = buffer.utf8Count
        // Loops, not `map { }`: a main-actor closure traps its dynamic isolation check when a model is built off the
        // main thread (the demo stack-budget test builds trees on a 1 MB thread).
        var made: [RunTree<HighlightPayload>] = []
        var styled: [Bool] = []
        for _ in 0..<CodeHighlightLayer.allCases.count {
            made.append(RunTree(total: count, payload: .unknown))
            styled.append(false)
        }
        layers = made
        layerHasStyles = styled
        var initial: [HighlightSource] = []
        for tree in made { initial.append(HighlightSource(tree: tree, layer: initial.count, sub: nil)) }
        sources = initial
        let initialLines = RunTree(total: buffer.lineCount, payload: LineDecorationPayload())
        lines = initialLines
        lineTrees = [(0, initialLines)]
        rowMap = CodeRowMap(rowCount: buffer.lineCount)
        cursor = buffer.makeEditCursor()
        deltaBase = buffer.version
    }

    // MARK: Styles

    /// The id of `style`, registering it on first use. Equal styles share an id.
    public func register(_ style: CodeStyle) -> CodeStyleID {
        if let id = styleIDs[style] { return id }
        precondition(styles.count < Int(UInt16.max), "CodeDecorations: too many styles")
        let id = CodeStyleID(rawValue: UInt16(styles.count))
        styles.append(style)
        styleIDs[style] = id
        revision &+= 1
        return id
    }

    /// The style `id` names; an id this table did not issue reads as the empty style.
    public func style(_ id: CodeStyleID) -> CodeStyle {
        Int(id.rawValue) < styles.count ? styles[Int(id.rawValue)] : CodeStyle()
    }

    // MARK: Following the buffer

    /// Brings the runs and decorations up to the buffer's version. Called before every read; it writes
    /// only unobserved storage, so a phase may call it.
    package func sync() {
        switch cursor.drain() {
        case .edits(let edits):
            for edit in edits { apply(edit) }
        case .resync(let snapshot):
            for layer in layers { layer.reset(total: snapshot.utf8Count, payload: .unknown) }
            for sub in subLayers { sub.tree.reset(total: snapshot.utf8Count, payload: Self.validEmpty); sub.hasStyles = false }
            layerHasStyles = layerHasStyles.map { _ in false }
            anyLayerHasStyles = false
            anyLayerHasUnderlines = false
            anyLayerHasFaces = false
            for entry in lineTrees { entry.tree.reset(total: snapshot.lineCount, payload: LineDecorationPayload()) }
            if lineTrees.count > 1 { lines.reset(total: snapshot.lineCount, payload: LineDecorationPayload()) }
            rowMap.reset(rowCount: snapshot.lineCount)
            matches.removeAll()   // the log no longer reaches back: the matches' coordinates are unknown (`CV-AE`)
            currentIndex = nil
            deltas.removeAll()
            deltaBase = snapshot.version
        }
        appliedVersion = buffer.version
    }

    private func apply(_ edit: CodeEdit) {
        let removed = edit.range.count, added = edit.newText.utf8.count
        mapFindMatches(through: edit, removed: removed, added: added)
        for sub in subLayers {   // pushed runs are always valid: they follow the edit and never go stale (`CV-BV`)
            sub.tree.splice(at: edit.range.lowerBound, removing: removed, inserting: added, empty: Self.validEmpty)
        }
        for layer in layers {
            layer.splice(at: edit.range.lowerBound, removing: removed, inserting: added, empty: .unknown)
            // The run an edit lands in is stale; it keeps its colour until the provider answers.
            let grown = edit.range.lowerBound..<(edit.range.lowerBound + added)
            if added > 0 {
                for (sub, payload) in layer.runs(in: grown) where payload.state == .valid {
                    layer.set(sub, to: HighlightPayload(style: payload.style, state: .stale))
                }
            } else if edit.range.lowerBound < layer.total {
                let at = edit.range.lowerBound..<(edit.range.lowerBound + 1)
                for (sub, payload) in layer.runs(in: at) where payload.state == .valid {
                    layer.set(sub, to: HighlightPayload(style: payload.style, state: .stale))
                }
            }
        }
        let startRow = edit.startPoint.row
        let removedRows = edit.oldEndPoint.row - startRow
        let insertedRows = edit.newEndPoint.row - startRow
        if removedRows > 0 || insertedRows > 0 {
            // Every owner's tree, then the merge when it is a tree of its own: O((K + 1) log n) (`CV-AO`).
            let at = min(startRow + 1, lines.total), cut = min(removedRows, max(0, lines.total - startRow - 1))
            for entry in lineTrees {
                entry.tree.splice(at: at, removing: cut, inserting: insertedRows, empty: LineDecorationPayload())
            }
            if lineTrees.count > 1 {
                lines.splice(at: at, removing: cut, inserting: insertedRows, empty: LineDecorationPayload())
            }
            rowMap.splice(at: min(startRow + 1, rowMap.rowCount),
                          removing: min(removedRows, max(0, rowMap.rowCount - startRow - 1)), inserting: insertedRows)
            deltas.append(RowDelta(version: edit.version, afterRow: startRow + 1, removed: removedRows, inserted: insertedRows))
            if deltas.count > 4096 {
                let drop = deltas.count - 4096
                deltaBase = deltas[drop - 1].version
                deltas.removeFirst(drop)
            }
        }
    }

    // MARK: Find matches

    /// The ranges the app's find found, as UTF-8 offsets into the text **now**, left to right (`CV-AE`). The view
    /// paints them under the selection in ``CodeTheme/findMatch`` and follows every edit itself: a match entirely
    /// before an edit stays, one after it shifts by the edit's delta, and one the edit touches is dropped, so a match
    /// is never drawn at coordinates from before an edit. A value is sorted and thinned to disjoint ranges on the
    /// way in (``CodeSnapshot/ranges(of:options:limit:)`` already gives that). The find bar stays the app's: it runs
    /// the search (O(n), when the query changes) and assigns the result here.
    public var findMatches: [Range<Int>] {
        get {
            sync()
            _ = revision
            return matches
        }
        set {
            sync()
            let current = currentIndex.flatMap { $0 < matches.count ? matches[$0] : nil }
            var sorted = newValue
            var ordered = true
            var i = 1
            while i < sorted.count { if sorted[i].lowerBound < sorted[i - 1].lowerBound { ordered = false; break }; i += 1 }
            if !ordered { sorted.sort { $0.lowerBound < $1.lowerBound } }
            var kept: [Range<Int>] = []
            kept.reserveCapacity(sorted.count)
            let total = buffer.utf8Count
            i = 0
            while i < sorted.count {
                let m = sorted[i]
                i += 1
                guard m.lowerBound >= 0, !m.isEmpty, m.upperBound <= total else { continue }
                if let last = kept.last, m.lowerBound < last.upperBound { continue }
                kept.append(m)
            }
            matches = kept
            currentIndex = current.flatMap { index(of: $0) }
            revision &+= 1
        }
    }

    /// The index in ``findMatches`` of the current match, which the view draws in ``CodeTheme/currentFindMatch``
    /// and ⌘G / ⇧⌘G move; `nil` for none. An index outside the matches reads as `nil`. Follows edits with the
    /// matches (it becomes `nil` when an edit drops the match it names).
    public var currentMatch: Int? {
        get {
            sync()
            _ = revision
            return currentIndex
        }
        set {
            sync()
            currentIndex = newValue.flatMap { $0 >= 0 && $0 < matches.count ? $0 : nil }
            revision &+= 1
        }
    }

    /// The index of exactly `range` in the matches, `nil` when it is not one.
    private func index(of range: Range<Int>) -> Int? {
        let at = firstMatch(endingAfter: range.lowerBound)
        return at < matches.count && matches[at] == range ? at : nil
    }

    /// The first match whose end is past `offset` (the sorted, disjoint matches have sorted ends): O(log m).
    private func firstMatch(endingAfter offset: Int) -> Int {
        var lo = 0, hi = matches.count
        while lo < hi {
            let mid = (lo + hi) / 2
            findMatchesVisited += 1
            if matches[mid].upperBound > offset { hi = mid } else { lo = mid + 1 }
        }
        return lo
    }

    /// The matches that touch `bytes` (one row), as indices into the matches: O(log m) to find the first and the
    /// number of matches in the row to walk (`CV-AE`). Paint calls it per shown row, never for all matches.
    package func findSpan(in bytes: Range<Int>) -> Range<Int> {
        guard !matches.isEmpty else { return 0..<0 }
        let first = firstMatch(endingAfter: bytes.lowerBound)
        var end = first
        while end < matches.count && matches[end].lowerBound < bytes.upperBound {
            end += 1
            findMatchesVisited += 1
        }
        return first..<end
    }

    /// The match at `index` (from ``findSpan(in:)``).
    package func match(at index: Int) -> Range<Int> { matches[index] }

    /// Moves the current match to the next (or previous) one from `selection`, wrapping, and returns its range.
    /// From the current match when the selection is exactly it; otherwise from the selection: the first match
    /// starting at or after its end (the last one ending at or before its start). `nil` when there are none.
    package func stepCurrentMatch(forward: Bool, from selection: Range<Int>) -> Range<Int>? {
        sync()
        guard !matches.isEmpty else { return nil }
        let count = matches.count
        var target: Int
        if let current = currentIndex, current < count, matches[current] == selection {
            target = forward ? current + 1 : current - 1
        } else if forward {
            // The first match starting at or after the selection's end (one around a caret is behind it).
            target = firstMatch(endingAfter: selection.upperBound)
            while target < count && matches[target].lowerBound < selection.upperBound { target += 1 }
        } else {
            // The last match ending at or before the selection's start.
            target = firstMatch(endingAfter: selection.lowerBound) - 1
        }
        target = (target % count + count) % count
        currentIndex = target
        revision &+= 1
        return matches[target]
    }

    /// Follows one edit: a match ending at or before it stays, one starting at or after its end shifts by the
    /// delta, the rest (the edit touches them) are dropped, and the current index follows. O(log m) to find the
    /// span and O(matches after it) to shift, once per edit and never per frame.
    private func mapFindMatches(through edit: CodeEdit, removed: Int, added: Int) {
        guard !matches.isEmpty else { return }
        let start = edit.range.lowerBound, end = edit.range.upperBound
        let delta = added - removed
        let first = firstMatch(endingAfter: start)   // the first match not entirely before the edit
        var after = first
        while after < matches.count && matches[after].lowerBound < end { after += 1; findMatchesVisited += 1 }
        // An insertion at a match's start leaves it after the edit (`lowerBound >= end` with an empty range).
        let dropped = after - first
        if dropped > 0 {
            matches.removeSubrange(first..<after)
            if let current = currentIndex {
                currentIndex = current < first ? current : (current < after ? nil : current - dropped)
            }
        }
        if delta != 0 {
            var i = first
            while i < matches.count {
                matches[i] = (matches[i].lowerBound + delta)..<(matches[i].upperBound + delta)
                i += 1
                findMatchesVisited += 1
            }
        }
    }

    // MARK: Highlights

    /// Sets the highlights of `range` in `layer` to `runs`, all given as of `version` of the buffer; they
    /// are mapped forward through the edits since. The range's gaps become "no style, valid". If the edit
    /// log no longer reaches back to `version`, the call is dropped and the rows are asked for again.
    ///
    /// A row is answered when its content bytes (``CodeSnapshot/lineRange(_:)``, newline excluded) lie in
    /// `range`. A blank row has no content, so it is answered by a `range` that reaches through its newline, or
    /// ends at its start when it is the last row of the request in flight (the bounds
    /// `lineRange(first).lowerBound ..< lineRange(last - 1).upperBound`, an empty range at a blank row
    /// included). A `range` ending earlier leaves the later rows to be asked for again. A call that would change
    /// nothing (an empty range, or no runs over bytes already "no style, valid") neither redraws nor re-asks.
    public func setHighlights(_ runs: [CodeStyleRun], in range: Range<Int>, layer: CodeHighlightLayer = .syntax,
                              asOf version: UInt64) {
        sync()
        let tree = layers[layer.rawValue]
        guard let lower = buffer.map(range.lowerBound, from: version, bias: .after),
              let upper = buffer.map(range.upperBound, from: version, bias: .before) else { return }
        var mapped = lower..<max(lower, min(upper, tree.total))
        if mapped.isEmpty && !range.isEmpty { return }
        // An answer that ends where the last requested row's content ends covers that row, even when the row is
        // blank and its only byte is the newline `lineRange` leaves out (`CV-AG`).
        if let request = lastRequest, request.version == buffer.version, request.rows.upperBound > 0 {
            let snapshot = buffer.snapshot()
            let row = request.rows.upperBound - 1
            if row < snapshot.lineCount {
                let content = snapshot.lineRange(row)
                if content.isEmpty, mapped.lowerBound <= content.lowerBound, mapped.upperBound == content.upperBound,
                   content.upperBound < tree.total {
                    mapped = mapped.lowerBound..<(content.upperBound + 1)
                }
            }
        }
        // Nothing to store, or the stored bytes already read "no style, valid" and no run restyles them: no
        // change, so no redraw and no new ask (`CV-AG`).
        if mapped.isEmpty { return }
        if runs.isEmpty, tree.runs(in: mapped).allSatisfy({ $0.payload == HighlightPayload(style: nil, state: .valid) }) { return }
        tree.set(mapped, to: HighlightPayload(style: nil, state: .valid))
        if !runs.isEmpty { layerHasStyles[layer.rawValue] = true; anyLayerHasStyles = true }
        var snapshot: CodeSnapshot?
        for run in runs {
            guard let a = buffer.map(run.range.lowerBound, from: version, bias: .after),
                  let b = buffer.map(run.range.upperBound, from: version, bias: .before) else { continue }
            let runStyle = style(run.style)
            let underlines = runStyle.underline != nil
            if underlines { anyLayerHasUnderlines = true }
            if runStyle.italic != nil || runStyle.weight != nil { anyLayerHasFaces = true }
            let clipped = max(a, mapped.lowerBound)..<min(max(a, b), mapped.upperBound)
            if !clipped.isEmpty {
                tree.set(clipped, to: HighlightPayload(style: run.style, state: .valid))
            } else if underlines, run.range.isEmpty {
                // A run with no characters would vanish from the tree: an underlining one is given the
                // character at its offset (the line break's first byte at a line's end), or the last
                // character at the end of the text (`CV-AM`).
                let text = snapshot ?? buffer.snapshot()
                snapshot = text
                if let width = Self.minimumUnderline(at: a, in: text, total: tree.total) {
                    tree.set(width, to: HighlightPayload(style: run.style, state: .valid))
                }
            }
        }
        revision &+= 1
    }

    private static let validEmpty = HighlightPayload(style: nil, state: .valid)

    /// Sets the highlights `owner` gave to `range` of `layer`, all as of `version`, mapped forward like
    /// ``setHighlights(_:in:layer:asOf:)`` (`CV-BV`). A named owner has a sub-layer of its own in each layer,
    /// ordered by (layer, priority, name; a tie goes to the later name): where sub-layers overlap the higher
    /// priority wins each field (foreground, underline; backgrounds paint in order), with no blending. A named
    /// owner's runs are push-only and always valid: the provider is never asked for them and an edit never
    /// stales them. The default owner (name empty) is the call without `owner:`. A call that changes nothing
    /// neither redraws nor creates a sub-layer. O(log n) per run set, and per edit only while the sub-layer exists.
    public func setHighlights(_ runs: [CodeStyleRun], in range: Range<Int>, layer: CodeHighlightLayer = .syntax,
                              asOf version: UInt64, owner: CodeDecorationOwner) {
        if owner.name.isEmpty { setHighlights(runs, in: range, layer: layer, asOf: version); return }
        sync()
        let existing = subLayers.first { $0.layer == layer.rawValue && $0.ownerID == ownerIDs[owner.name] }
        let id = ownerIDs[owner.name]
        let reprioritised = id.map { ownerTable[Int($0)].priority != owner.priority } ?? false
        let total = layers[0].total
        guard let lower = buffer.map(range.lowerBound, from: version, bias: .after),
              let upper = buffer.map(range.upperBound, from: version, bias: .before) else { return }
        let mapped = lower..<max(lower, min(upper, total))
        var changed = false
        if reprioritised { _ = register(owner); changed = true }
        if !mapped.isEmpty {
            let empty = runs.isEmpty
            if !(empty && (existing.map { $0.tree.runs(in: mapped).allSatisfy { $0.payload == Self.validEmpty } } ?? true)) {
                let sub: HighlightSubLayer
                if let existing { sub = existing } else {
                    sub = HighlightSubLayer(layer: layer.rawValue, ownerID: register(owner), tree: RunTree(total: total, payload: Self.validEmpty))
                    subLayers.append(sub)
                }
                sub.tree.set(mapped, to: Self.validEmpty)
                if !empty { sub.hasStyles = true; anyLayerHasStyles = true }
                var snapshot: CodeSnapshot?
                for run in runs {
                    guard let a = buffer.map(run.range.lowerBound, from: version, bias: .after),
                          let b = buffer.map(run.range.upperBound, from: version, bias: .before) else { continue }
                    let runStyle = style(run.style)
                    let underlines = runStyle.underline != nil
                    if underlines { anyLayerHasUnderlines = true }
                    if runStyle.italic != nil || runStyle.weight != nil { anyLayerHasFaces = true }
                    let clipped = max(a, mapped.lowerBound)..<min(max(a, b), mapped.upperBound)
                    if !clipped.isEmpty {
                        sub.tree.set(clipped, to: HighlightPayload(style: run.style, state: .valid))
                    } else if underlines, run.range.isEmpty {
                        let text = snapshot ?? buffer.snapshot()
                        snapshot = text
                        if let width = Self.minimumUnderline(at: a, in: text, total: total) {
                            sub.tree.set(width, to: HighlightPayload(style: run.style, state: .valid))
                        }
                    }
                }
                changed = true
            }
        }
        if changed { rebuildSources(); revision &+= 1 }
    }

    /// The runs `owner` holds in `layer` over `range`, as ``highlights(in:layer:)`` answers for the default owner:
    /// mapped through every edit since they were set; `[]` for an owner with none (`CV-BV`).
    public func highlights(in range: Range<Int>, layer: CodeHighlightLayer, owner: CodeDecorationOwner) -> [CodeStyleRun] {
        if owner.name.isEmpty { return highlights(in: range, layer: layer) }
        sync()
        guard let id = ownerIDs[owner.name],
              let sub = subLayers.first(where: { $0.layer == layer.rawValue && $0.ownerID == id }), sub.hasStyles else { return [] }
        let lower = max(0, range.lowerBound), upper = min(range.upperBound, sub.tree.total)
        let clamped = lower..<max(lower, upper)
        guard !clamped.isEmpty else { return [] }
        return sub.tree.runs(in: clamped).compactMap { run in
            run.payload.style.map { CodeStyleRun(range: run.range, style: $0) }
        }
    }

    /// Orders the sources by (layer, priority, name); the default trees are priority 0, name empty.
    private func rebuildSources() {
        var made: [HighlightSource] = []
        for layer in 0..<layers.count {
            var inLayer = [HighlightSource(tree: layers[layer], layer: layer, sub: nil)]
            for sub in subLayers where sub.layer == layer {
                inLayer.append(HighlightSource(tree: sub.tree, layer: layer, sub: sub))
            }
            if inLayer.count > 1 {
                inLayer.sort { a, b in
                    let (pa, na) = rank(a), (pb, nb) = rank(b)
                    return pa != pb ? pa < pb : na < nb
                }
            }
            made.append(contentsOf: inLayer)
        }
        sources = made
    }

    private func rank(_ source: HighlightSource) -> (Int, String) {
        guard let sub = source.sub else { return (0, "") }
        let owner = ownerTable[Int(sub.ownerID)]
        return (owner.priority, owner.name)
    }

    private func isStyled(_ source: HighlightSource) -> Bool {
        source.sub?.hasStyles ?? layerHasStyles[source.layer]
    }

    /// The bytes an empty underlined run at `offset` occupies: the character there (a line break counts as one
    /// byte, so the run sits at the line's end), else the last character of the text; `nil` for an empty text.
    private static func minimumUnderline(at offset: Int, in text: CodeSnapshot, total: Int) -> Range<Int>? {
        guard total > 0 else { return nil }
        if offset < total {
            let lead = text.byte(at: offset)
            let length = lead == 0x0A || lead == 0x0D || lead < 0x80 ? 1 : lead < 0xE0 ? 2 : lead < 0xF0 ? 3 : 4
            return offset..<min(total, offset + length)
        }
        var start = total - 1
        while start > 0, text.byte(at: start) & 0xC0 == 0x80 { start -= 1 }
        return start..<total
    }

    /// Marks `range` of `layer` stale: the rows are asked from the provider again, drawing their old colours
    /// meanwhile.
    public func invalidateHighlights(in range: Range<Int>, layer: CodeHighlightLayer = .syntax) {
        sync()
        let tree = layers[layer.rawValue]
        let clipped = max(0, range.lowerBound)..<min(tree.total, range.upperBound)
        for (sub, payload) in tree.runs(in: clipped) {
            tree.set(sub, to: HighlightPayload(style: payload.style, state: .stale))
        }
        lastRequest = nil
        revision &+= 1
    }

    // MARK: Line decorations

    /// Replaces the line decorations `owner` gave with `decorations`, whose rows are as of `version`; they are
    /// shifted forward through the newlines added or removed since. Dropped if the edit log no longer reaches back.
    /// Other owners' decorations stay, already shifted to the text now; where owners overlap the higher priority
    /// wins each of tint, bar and marker (`CV-AO`). Linear in the decorations given when they are sorted and
    /// disjoint (and in every owner's runs for the merge), and O(log n) per edit afterwards, per owner.
    public func setLineDecorations(_ decorations: [CodeLineDecoration], asOf version: UInt64,
                                   owner: CodeDecorationOwner = .default) {
        sync()
        guard version >= deltaBase || version == buffer.version else { return }
        let id = register(owner)
        // Build the tree at the rows of `version`, then replay what changed since.
        let sizeThen = lines.total - deltas.filter { $0.version > version }.reduce(0) { $0 + $1.inserted - $1.removed }
        let total = max(0, sizeThen)
        func payload(_ d: CodeLineDecoration) -> LineDecorationPayload {
            LineDecorationPayload(gutterBar: d.gutterBar, background: d.background, tag: d.tag, owner: id,
                                  marker: d.gutterMarker, markerTag: d.tag, markerOwner: id,
                                  changeBar: d.changeBar, changeTag: d.tag, changeOwner: id)
        }
        // Sorted, disjoint decorations (the usual answer) build in one pass; anything else sets one by one, the
        // later overwriting the earlier.
        var runs: [(extent: Int, payload: LineDecorationPayload)] = []
        var sorted = true
        var cursor = 0
        for d in decorations where !d.lines.isEmpty {
            let r = max(0, d.lines.lowerBound)..<min(total, d.lines.upperBound)
            if r.isEmpty { continue }
            if r.lowerBound < cursor { sorted = false; break }
            if r.lowerBound > cursor { runs.append((r.lowerBound - cursor, LineDecorationPayload())) }
            runs.append((r.count, payload(d)))
            cursor = r.upperBound
        }
        let tree: RunTree<LineDecorationPayload>
        if sorted {
            if cursor < total { runs.append((total - cursor, LineDecorationPayload())) }
            tree = RunTree(tiling: runs)
        } else {
            tree = RunTree(total: total, payload: LineDecorationPayload())
            for d in decorations where !d.lines.isEmpty {
                let r = max(0, d.lines.lowerBound)..<min(tree.total, d.lines.upperBound)
                if !r.isEmpty { tree.set(r, to: payload(d)) }
            }
        }
        for delta in deltas where delta.version > version {
            let at = min(delta.afterRow, tree.total)
            tree.splice(at: at, removing: min(delta.removed, max(0, tree.total - at)), inserting: delta.inserted,
                        empty: LineDecorationPayload())
        }
        if decorations.contains(where: { $0.gutterMarker != nil && !$0.lines.isEmpty }) { markersEverSet = true }
        if decorations.contains(where: { $0.changeBar != nil && !$0.lines.isEmpty }) { changeBarsEverSet = true }
        if let slot = lineTrees.firstIndex(where: { $0.id == id }) { lineTrees[slot].tree = tree } else { lineTrees.append((id, tree)) }
        rebuildLines()
        revision &+= 1
    }

    /// Removes everything `owner` gave, line decorations and virtual rows, and leaves the other owners' as they are
    /// (`CV-AO`). An owner that gave nothing is a no-op.
    public func removeDecorations(of owner: CodeDecorationOwner) {
        sync()
        guard let id = ownerIDs[owner.name] else { return }
        var changed = false
        if let slot = lineTrees.firstIndex(where: { $0.id == id }) {
            if id == 0 {
                lineTrees[slot].tree = RunTree(total: lines.total, payload: LineDecorationPayload())
            } else {
                lineTrees.remove(at: slot)
            }
            rebuildLines()
            changed = true
        }
        if id != 0, subLayers.contains(where: { $0.ownerID == id }) {
            subLayers.removeAll { $0.ownerID == id }
            rebuildSources()
            changed = true
        }
        if virtualOwners.contains(id) {
            let kept = rowMap.allGroups().filter { $0.group.owner != id }
            rowMap.build(rowCount: rowMap.rowCount, groups: kept)
            changed = true
        }
        if changed { revision &+= 1 }
    }

    /// The id of `owner` in the owner table, registering it on first use and recording the priority it gives now.
    private func register(_ owner: CodeDecorationOwner) -> UInt16 {
        if let id = ownerIDs[owner.name] {
            ownerTable[Int(id)].priority = owner.priority
            return id
        }
        precondition(ownerTable.count < Int(UInt16.max), "CodeDecorations: too many owners")
        let id = UInt16(ownerTable.count)
        ownerTable.append(owner)
        ownerIDs[owner.name] = id
        return id
    }

    /// The owner an id names; `nil` for the default owner, which a ``CodeGutterHit`` reports as no owner.
    package func owner(ofID id: UInt16) -> CodeDecorationOwner? {
        id == 0 || Int(id) >= ownerTable.count ? nil : ownerTable[Int(id)]
    }

    /// The owners' line trees in ascending (priority, name): a later owner overrides each field it has. The one order
    /// the merge (`rebuildLines`) and the readback (``paintedLineDecoration(row:)``, `CV-BZ`) both resolve by.
    private var lineTreesAscending: [(id: UInt16, tree: RunTree<LineDecorationPayload>)] {
        lineTrees.sorted {
            let a = ownerTable[Int($0.id)], b = ownerTable[Int($1.id)]
            return (a.priority, a.name) < (b.priority, b.name)
        }
    }

    /// Points `lines` at the one tree, or merges every owner's into a tree of its own: O(total runs x owners), at a
    /// set only, never per frame or per edit (`CV-AO`).
    private func rebuildLines() {
        guard lineTrees.count > 1 else { lines = lineTrees[0].tree; return }
        ownerMerges += 1
        let ordered = lineTreesAscending
        let lists = ordered.map { $0.tree.allRuns }
        var index = [Int](repeating: 0, count: lists.count)
        let total = lines.total
        var out: [(extent: Int, payload: LineDecorationPayload)] = []
        var position = 0
        while position < total {
            var end = total
            var k = 0
            while k < lists.count {
                if index[k] < lists[k].count { end = min(end, lists[k][index[k]].range.upperBound) }
                k += 1
            }
            var merged = LineDecorationPayload()
            k = 0
            while k < lists.count {
                if index[k] < lists[k].count {
                    let layer = lists[k][index[k]].payload
                    if layer.background != nil { merged.background = layer.background }
                    if layer.gutterBar != nil { merged.gutterBar = layer.gutterBar; merged.tag = layer.tag; merged.owner = layer.owner }
                    if layer.marker != nil {
                        merged.marker = layer.marker; merged.markerTag = layer.markerTag; merged.markerOwner = layer.markerOwner
                    }
                    if layer.changeBar != nil {
                        merged.changeBar = layer.changeBar; merged.changeTag = layer.changeTag; merged.changeOwner = layer.changeOwner
                    }
                    if lists[k][index[k]].range.upperBound == end { index[k] += 1 }
                }
                k += 1
            }
            if let last = out.last, last.payload == merged { out[out.count - 1].extent += end - position } else { out.append((end - position, merged)) }
            position = end
        }
        lines = RunTree(tiling: out)
    }

    /// Whether the merged tree equals a fresh merge of the owners' trees: a test oracle for the edit path (`CV-AO`).
    package func mergedLinesMatchOwners() -> Bool {
        sync()
        let saved = lines
        rebuildLines()
        let rebuilt = lines
        lines = saved
        guard lineTrees.count > 1 else { return true }
        // Compare by rows (the runs of an edited tree are not coalesced).
        var a = 0, b = 0
        let left = saved.allRuns, right = rebuilt.allRuns
        var row = 0
        while row < saved.total {
            while left[a].range.upperBound <= row { a += 1 }
            while right[b].range.upperBound <= row { b += 1 }
            if left[a].payload != right[b].payload { return false }
            row = min(left[a].range.upperBound, right[b].range.upperBound)
        }
        return saved.total == rebuilt.total
    }

    // MARK: Virtual rows

    /// Replaces the virtual rows `owner` gave with `rows`, whose anchors are buffer rows as of `version`; they are
    /// shifted forward through the newlines added or removed since, like line decorations, in O(log n) per edit
    /// (`CV-S`). Dropped if the edit log no longer reaches back. A group anchored inside rows an edit removes
    /// goes with them; give the rows again after such an edit.
    ///
    /// Other owners' rows stay where they are now (`CV-AO`). At one gap the groups of several owners sit in
    /// ascending priority, a diff's removed lines before a diagnostic's note, and one owner's in the order given.
    /// With a single owner the call builds in place; with several it takes time linear in all groups, at the call
    /// only.
    public func setVirtualRows(_ rows: [CodeVirtualRow], asOf version: UInt64, owner: CodeDecorationOwner = .default) {
        sync()
        guard version >= deltaBase || version == buffer.version else { return }
        let id = register(owner)
        let sizeThen = max(0, rowMap.rowCount - deltas.filter { $0.version > version }.reduce(0) { $0 + $1.inserted - $1.removed })
        let ordered = rows.enumerated().sorted { ($0.element.anchor.gap, $0.offset) < ($1.element.anchor.gap, $1.offset) }
        var groups: [(position: Int, group: VirtualGroup)] = []
        groups.reserveCapacity(ordered.count)
        for entry in ordered where !entry.element.lines.isEmpty {
            groups.append((min(entry.element.anchor.gap, sizeThen), resolveVirtualGroup(entry.element, owner: id, priority: owner.priority)))
        }
        if virtualOwners.subtracting([id]).isEmpty {
            rowMap.build(rowCount: sizeThen, groups: groups)
            for delta in deltas where delta.version > version {
                let at = min(delta.afterRow, rowMap.rowCount)
                rowMap.splice(at: at, removing: min(delta.removed, max(0, rowMap.rowCount - at)), inserting: delta.inserted)
            }
        } else {
            // This owner's groups, shifted to the text now on a scratch map; the others' read off the live map.
            let scratch = CodeRowMap(rowCount: sizeThen)
            scratch.build(rowCount: sizeThen, groups: groups)
            for delta in deltas where delta.version > version {
                let at = min(delta.afterRow, scratch.rowCount)
                scratch.splice(at: at, removing: min(delta.removed, max(0, scratch.rowCount - at)), inserting: delta.inserted)
            }
            let mine = scratch.allGroups()
            let theirs = rowMap.allGroups().filter { $0.group.owner != id }
            ownerMerges += 1
            var merged: [(position: Int, group: VirtualGroup)] = []
            merged.reserveCapacity(mine.count + theirs.count)
            var i = 0, j = 0
            while i < theirs.count || j < mine.count {
                if j == mine.count { merged.append(theirs[i]); i += 1; continue }
                if i == theirs.count { merged.append(mine[j]); j += 1; continue }
                let t = theirs[i], m = mine[j]
                // Ascending (gap, priority, owner); one owner's groups keep the order given.
                if (t.position, t.group.priority, t.group.owner) <= (m.position, m.group.priority, m.group.owner) {
                    merged.append(t); i += 1
                } else {
                    merged.append(m); j += 1
                }
            }
            rowMap.build(rowCount: rowMap.rowCount, groups: merged)
        }
        virtualOwners.insert(id)
        revision &+= 1
    }

    /// The virtual rows ``CodeView`` paints at the gap `anchor` names, in display order (`CV-CA`): the groups every owner
    /// gave there, a lower priority first, each with the owner, tag, tint, bar and marker it paints and its lines.
    /// `.before(line: n)` and `.after(line: n - 1)` name the same gap and read the same groups; an anchor past the end
    /// reads the gap after the last row, as ``setVirtualRows(_:asOf:)`` places it. The anchors follow edits like the
    /// rows themselves, so after an edit above, read at the anchor's new row. Empty when nothing sits there.
    ///
    /// Read off the row map the paint reads (`row(atDisplay:)`), so it costs the lines at the gap and a logarithm, and a
    /// view that never calls it pays nothing. Virtual rows have no id and no buffer row, so this is their addressing:
    /// the gap, then the position in the returned array. ``paintedLineDecoration(row:)`` is the buffer rows' read-back.
    public func paintedVirtualRows(at anchor: CodeVirtualRow.Anchor) -> [CodePaintedVirtualRow] {
        sync()
        let gap = min(anchor.gap, rowMap.rowCount)
        var found: [VirtualGroup] = []
        var display = rowMap.displayRow(ofBufferRow: gap) - 1
        var last: ObjectIdentifier?
        while display >= 0, case .virtual(let group, _, _) = rowMap.row(atDisplay: display) {
            if ObjectIdentifier(group) != last { found.append(group); last = ObjectIdentifier(group) }
            display -= 1
        }
        return found.reversed().map { group in
            let marker = group.lines.first?.marker.flatMap { $0.text.isEmpty ? nil : $0 }
            return CodePaintedVirtualRow(anchor: group.anchoredAfter ? .after(line: gap - 1) : .before(line: gap),
                                         lines: group.lines.map(\.text), background: group.background, gutterBar: group.gutterBar,
                                         gutterMarker: marker, tag: group.tag, owner: owner(ofID: group.owner)?.name)
        }
    }

    /// The virtual lines now shown in all (test observability and the demo's readout).
    public var virtualLineCount: Int {
        sync()
        return rowMap.virtualCount
    }

    /// A group's lines with their colours resolved against the style table.
    private func resolveVirtualGroup(_ row: CodeVirtualRow, owner: UInt16, priority: Int) -> VirtualGroup {
        var lines: [VirtualLine] = []
        lines.reserveCapacity(row.lines.count)
        for (index, raw) in row.lines.enumerated() {
            var bytes = Array(raw.utf8)
            if let cut = bytes.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) { bytes.removeSubrange(cut...) }
            var styling = LineStyling()
            if !bytes.isEmpty {
                let runs = (index < row.styleRuns.count ? row.styleRuns[index] : []).sorted { $0.range.lowerBound < $1.range.lowerBound }
                var position = 0
                func add(_ count: Int, _ id: CodeStyleID?, _ face: UInt8 = 0) {
                    if let last = styling.foreground.last, last.style == id, last.face == face {
                        styling.foreground[styling.foreground.count - 1].bytes += count
                    } else {
                        styling.foreground.append((count, id, face))
                    }
                }
                for run in runs {
                    let lo = max(run.range.lowerBound, position), hi = min(run.range.upperBound, bytes.count)
                    guard lo < hi else { continue }
                    if lo > position { add(lo - position, nil) }
                    let resolved = style(run.style)
                    let face = Self.faceCode(italic: resolved.italic, weight: resolved.weight)
                    if face != 0 { anyLayerHasFaces = true }
                    add(hi - lo, resolved.foreground != nil ? run.style : nil, face)
                    if let background = resolved.background { styling.backgrounds.append((lo..<hi, background)) }
                    if let underline = resolved.underline {
                        anyLayerHasUnderlines = true
                        if let last = styling.underlines.last, last.underline == underline, last.range.upperBound == lo {
                            styling.underlines[styling.underlines.count - 1].range = last.range.lowerBound..<hi
                        } else {
                            styling.underlines.append((lo..<hi, underline))
                        }
                    }
                    position = hi
                }
                if position < bytes.count { add(bytes.count - position, nil) }
                styling.digest = Self.digest(of: styling.foreground)
            }
            lines.append(VirtualLine(text: String(decoding: bytes, as: UTF8.self), bytes: bytes, hash: codeHash(bytes),
                                     styling: styling, marker: row.gutterMarker))
        }
        return VirtualGroup(lines: lines, gutterBar: row.gutterBar, background: row.background, tag: row.tag, anchoredAfter: row.anchor.isAfter,
                            owner: owner, priority: priority)
    }

    /// The run in `rows` whose gutter marker is the most severe (`CV-BM`): the higher ``CodeGutterMarker/severity``,
    /// then the owner of higher priority, then the earlier row. `nil` when no row has a marker. Costs the runs in `rows`.
    package func strongestMarker(in rows: Range<Int>) -> LineDecorationPayload? {
        sync()
        var best: LineDecorationPayload?
        var bestPriority = 0
        for run in lines.runs(in: max(0, rows.lowerBound)..<min(lines.total, rows.upperBound)) {
            guard let marker = run.payload.marker, !marker.text.isEmpty else { continue }
            let priority = Int(run.payload.markerOwner) < ownerTable.count ? ownerTable[Int(run.payload.markerOwner)].priority : 0
            if let current = best?.marker, (marker.severity, priority) <= (current.severity, bestPriority) { continue }
            best = run.payload
            bestPriority = priority
        }
        return best
    }

    /// The decoration of `row`, or `nil`.
    package func lineDecoration(row: Int) -> LineDecorationPayload? {
        guard let payload = lines.payload(at: row), !payload.isEmpty else { return nil }
        return payload
    }

    /// The gutter bar over `row` and the whole row range it spans, with its tag: the neighbouring runs with the same
    /// bar colour and tag are one bar, however an edit has split them. `nil` when the row has no bar. Walks outward
    /// by doubling windows, so it costs the bar's runs and a logarithm, and is called at a click, never per frame.
    package func gutterBar(overRow row: Int) -> (lines: Range<Int>, tag: UInt64?, owner: UInt16)? {
        sync()
        guard let payload = lines.payload(at: row), payload.gutterBar != nil else { return nil }
        func same(_ other: LineDecorationPayload) -> Bool { other.gutterBar == payload.gutterBar && other.tag == payload.tag && other.owner == payload.owner }
        var lower = row, upper = row + 1
        var step = 64
        outer: while lower > 0 {
            let from = max(0, lower - step)
            for run in lines.runs(in: from..<lower).reversed() {
                guard same(run.payload) else { break outer }
                lower = run.range.lowerBound
            }
            step *= 2
        }
        step = 64
        outer: while upper < lines.total {
            let to = min(lines.total, upper + step)
            for run in lines.runs(in: upper..<to) {
                guard same(run.payload) else { break outer }
                upper = run.range.upperBound
            }
            step *= 2
        }
        return (lower..<upper, payload.tag, payload.owner)
    }

    // MARK: Reading line decorations back (`CV-BZ`)

    /// The decoration ``CodeView`` paints on buffer row `row`, resolved across owners exactly as the view resolves it:
    /// the merged line-decoration tree the paint reads (``lineDecoration(row:)``, the higher priority winning each
    /// field with no blending, a tie to the later name), the gutter bar's whole span from ``gutterBar(overRow:)``
    /// and the marker as ``strongestMarker(in:)`` picks it (an empty marker text paints nothing and is absent).
    /// Each field names the owner that won it. `nil` when nothing paints on the row, or `row` is outside the buffer.
    ///
    /// `row` is a buffer row. A virtual row (``CodeVirtualRow``) is not read back: it has no buffer row, and reading it
    /// needs the plan the view built. A folded header's hidden-row marker and change mark (`CV-BM`, `CV-BS`) are view
    /// state too and are not merged in. A read only: it allocates the result, keeps nothing and costs a view that
    /// never calls it nothing.
    public func paintedLineDecoration(row: Int) -> CodePaintedLineDecoration? {
        sync()
        guard let payload = lineDecoration(row: row) else { return nil }
        let name: (UInt16) -> String? = { self.owner(ofID: $0)?.name }
        var painted = CodePaintedLineDecoration()
        if let background = payload.background {
            painted.background = background
            var winner = lineTrees.count == 1 ? lineTrees[0].id : 0
            for entry in lineTreesAscending.reversed() where entry.tree.payload(at: row)?.background != nil { winner = entry.id; break }
            painted.backgroundOwner = name(winner)
        }
        if let bar = payload.gutterBar, let span = gutterBar(overRow: row) {
            painted.gutterBar = CodePaintedGutterBar(color: bar, lines: span.lines, tag: span.tag, owner: name(span.owner))
        }
        if let strongest = strongestMarker(in: row..<(row + 1)), let marker = strongest.marker {
            painted.gutterMarker = marker
            painted.gutterMarkerTag = strongest.markerTag
            painted.gutterMarkerOwner = name(strongest.markerOwner)
        }
        if let change = payload.changeBar {
            painted.changeBar = change
            painted.changeBarTag = payload.changeTag
            painted.changeBarOwner = name(payload.changeOwner)
        }
        return painted == CodePaintedLineDecoration() ? nil : painted
    }

    /// The change-lane mark over `row` and the whole row range it spans (`CV-BS`): the neighbouring runs with the same
    /// mark and tag are one. Costs as ``gutterBar(overRow:)``.
    package func changeBar(overRow row: Int) -> (lines: Range<Int>, tag: UInt64?, owner: UInt16)? {
        sync()
        guard let payload = lines.payload(at: row), payload.changeBar != nil else { return nil }
        func same(_ other: LineDecorationPayload) -> Bool {
            other.changeBar == payload.changeBar && other.changeTag == payload.changeTag && other.changeOwner == payload.changeOwner
        }
        var lower = row, upper = row + 1
        var step = 64
        outer: while lower > 0 {
            let from = max(0, lower - step)
            for run in lines.runs(in: from..<lower).reversed() {
                guard same(run.payload) else { break outer }
                lower = run.range.lowerBound
            }
            step *= 2
        }
        step = 64
        outer: while upper < lines.total {
            let to = min(lines.total, upper + step)
            for run in lines.runs(in: upper..<to) {
                guard same(run.payload) else { break outer }
                upper = run.range.upperBound
            }
            step *= 2
        }
        return (lower..<upper, payload.changeTag, payload.changeOwner)
    }

    /// The first run in `rows` with a change-lane mark (a folded header shows it, `CV-BS`), or `nil`.
    package func firstChange(in rows: Range<Int>) -> LineDecorationPayload? {
        sync()
        for run in lines.runs(in: max(0, rows.lowerBound)..<min(lines.total, rows.upperBound)) where run.payload.changeBar != nil {
            return run.payload
        }
        return nil
    }

    /// The decorated runs in `rows`, clipped, for painting: tints merge across equal neighbours.
    func lineDecorations(in rows: Range<Int>) -> [(range: Range<Int>, payload: LineDecorationPayload)] {
        lines.runs(in: max(0, rows.lowerBound)..<min(lines.total, rows.upperBound)).filter { !$0.payload.isEmpty }
    }

    /// The row count the line-decoration tree currently covers (test observability).
    var lineDecorationRowCount: Int { lines.total }

    // MARK: Reading styling back (`CV-AT`)

    /// The runs `layer` holds that intersect `range`, clipped to it, in order: bytes of the buffer's current
    /// version, mapped through every edit since they were set, exactly as the layer is painted. Bytes the
    /// layer holds no style for are absent, and adjacent runs of one style stay separate as the layer stores
    /// them. An empty layer, or an empty `range`, answers `[]`. A read only: it allocates the result and
    /// nothing else, and nothing on the paint path changes for it.
    public func highlights(in range: Range<Int>, layer: CodeHighlightLayer) -> [CodeStyleRun] {
        sync()
        let tree = layers[layer.rawValue]
        let lower = max(0, range.lowerBound), upper = min(range.upperBound, tree.total)
        let clamped = lower..<max(lower, upper)
        guard layerHasStyles[layer.rawValue], !clamped.isEmpty else { return [] }
        return tree.runs(in: clamped).compactMap { run in
            run.payload.style.map { CodeStyleRun(range: run.range, style: $0) }
        }
    }

    /// The style ``CodeView`` paints over `range`, as ordered, disjoint runs clipped to it: the merged result of
    /// every layer, from the same per-line computation the paint reads (``stylingOfLine(_:)``), so the highest
    /// layer's foreground, the backgrounds and the highest layer's underline (`CV-AM`) cannot drift from the
    /// frame. Stretches with no style at all are absent; adjacent stretches with equal styles are joined.
    /// A read only, per line of `range`: no cache of its own.
    public func paintedRuns(in range: Range<Int>) -> [CodePaintedRun] {
        sync()
        let text = buffer.snapshot()
        let total = text.utf8Count
        let lower = max(0, range.lowerBound), upper = min(range.upperBound, total)
        let clamped = lower..<max(lower, upper)
        guard !clamped.isEmpty, anyLayerHasStyles else { return [] }
        var result: [CodePaintedRun] = []
        var row = text.point(at: clamped.lowerBound).row
        while row < text.lineCount {
            let line = text.lineRange(row)
            if line.lowerBound >= clamped.upperBound { break }
            row += 1
            let styling = stylingOfLine(line)
            var cuts: Set<Int> = [line.lowerBound, line.upperBound]
            var foreground: [(range: Range<Int>, id: CodeStyleID?, face: UInt8)] = []
            var at = line.lowerBound
            for part in styling.foreground {
                foreground.append((at..<(at + part.bytes), part.style, part.face))
                at += part.bytes
                cuts.insert(at)
            }
            for b in styling.backgrounds { cuts.insert(b.range.lowerBound); cuts.insert(b.range.upperBound) }
            for u in styling.underlines { cuts.insert(u.range.lowerBound); cuts.insert(u.range.upperBound) }
            let ordered = cuts.sorted()
            for (i, lower) in ordered.enumerated() where i + 1 < ordered.count {
                let segment = lower..<ordered[i + 1]
                var painted = CodeStyle()
                if let part = foreground.first(where: { $0.range.contains(segment.lowerBound) }) {
                    if let id = part.id { painted.foreground = style(id).foreground }
                    if part.face != 0 {
                        if Self.faceItalic(part.face) { painted.italic = true }
                        painted.weight = Self.faceWeight(part.face)
                    }
                }
                for b in styling.backgrounds where b.range.contains(segment.lowerBound) { painted.background = b.color }
                if let u = styling.underlines.first(where: { $0.range.contains(segment.lowerBound) }) {
                    painted.underline = u.underline
                }
                guard painted != CodeStyle() else { continue }
                let lo = max(segment.lowerBound, clamped.lowerBound), hi = min(segment.upperBound, clamped.upperBound)
                if lo >= hi { continue }
                let clip = lo..<hi
                if let last = result.last, last.style == painted, last.range.upperBound == clip.lowerBound {
                    result[result.count - 1].range = last.range.lowerBound..<clip.upperBound
                } else {
                    result.append(CodePaintedRun(range: clip, style: painted))
                }
            }
        }
        return result
    }

    // MARK: Styling a line

    /// How a line's text is coloured: the winning foreground per stretch, tiling the line's bytes, and
    /// the backgrounds in layer order.
    package struct LineStyling {
        package var foreground: [(bytes: Int, style: CodeStyleID?, face: UInt8)] = []
        package var backgrounds: [(range: Range<Int>, color: Color)] = []
        /// The underlines, sorted and disjoint, in the coordinates of ``backgrounds``; the highest layer's wins per
        /// stretch (`CV-AM`). A range that reaches past the line's end (over its line break) draws one space advance
        /// past the last glyph. Not in ``digest``: an underline never reshapes a line.
        package var underlines: [(range: Range<Int>, underline: CodeUnderline)] = []
        /// A digest of the foreground partition: what a cached layout depends on.
        package var digest: UInt64 = 0xCBF2_9CE4_8422_2325
    }

    /// The styling of the bytes `range` (one line, as byte offsets in the whole text). Answered from the row
    /// cache while the synced version and the revision are the ones it was made at (`CV-AH`).
    package func stylingOfLine(_ range: Range<Int>) -> LineStyling {
        refreshRowCaches()
        if let hit = stylingCache[range] { return hit }
        let made = computeStylingOfLine(range)
        if stylingCache.count >= Self.rowCacheLimit { stylingCache.removeAll(keepingCapacity: true) }
        stylingCache[range] = made
        return made
    }

    /// Drops the row caches when the buffer version the layers are synced to, or the revision, moved.
    private func refreshRowCaches() {
        if rowCacheKey?.version != appliedVersion || rowCacheKey?.revision != revision {
            rowCacheKey = (appliedVersion, revision)
            stylingCache.removeAll(keepingCapacity: true)
            needingCache = nil
        }
    }

    private func computeStylingOfLine(_ range: Range<Int>) -> LineStyling {
        stylingComputations += 1
        var styling = computeForeground(of: range)
        if anyLayerHasUnderlines { styling.underlines = underlinesOfLine(range) }
        return styling
    }

    /// The underlines of the line `range`: per stretch the highest layer's, adjacent equal ones joined, and a
    /// run over the line break that starts at the line's end last (`CV-AM`).
    private func underlinesOfLine(_ range: Range<Int>) -> [(range: Range<Int>, underline: CodeUnderline)] {
        var perLayer: [[(range: Range<Int>, underline: CodeUnderline)]] = []
        var cuts: [Int] = [range.lowerBound, range.upperBound]
        var tail: CodeUnderline?
        let total = layers[0].total
        var layerIndex = 0
        while layerIndex < sources.count {
            var found: [(range: Range<Int>, underline: CodeUnderline)] = []
            if isStyled(sources[layerIndex]) {
                for run in sources[layerIndex].tree.runs(in: range) {
                    guard let id = run.payload.style, let underline = style(id).underline else { continue }
                    found.append((run.range, underline))
                    cuts.append(run.range.lowerBound)
                    cuts.append(run.range.upperBound)
                }
                // The line break's first byte: an underlined run that ends there and does not go on into the
                // next line is a run with no characters at the line's end.
                if range.upperBound < total {
                    let after = sources[layerIndex].tree.runs(in: range.upperBound..<min(total, range.upperBound + 2))
                    if let first = after.first, first.range.lowerBound == range.upperBound, first.range.count == 1,
                       let id = first.payload.style, let underline = style(id).underline,
                       after.count == 2 || range.upperBound + 1 >= total {
                        tail = underline
                    }
                }
            }
            perLayer.append(found)
            layerIndex += 1
        }
        cuts.sort()
        var result: [(range: Range<Int>, underline: CodeUnderline)] = []
        var point = 0
        while point + 1 < cuts.count {
            let segment = cuts[point]..<cuts[point + 1]
            point += 1
            if segment.isEmpty { continue }
            var winner: CodeUnderline?
            for runs in perLayer {   // ascending layer order: the last underline wins
                if let run = runs.first(where: { $0.range.contains(segment.lowerBound) }) { winner = run.underline }
            }
            guard let winner else { continue }
            if let last = result.last, last.underline == winner, last.range.upperBound == segment.lowerBound {
                result[result.count - 1].range = last.range.lowerBound..<segment.upperBound
            } else {
                result.append((segment, winner))
            }
        }
        if let tail {
            if let last = result.last, last.underline == tail, last.range.upperBound == range.upperBound {
                result[result.count - 1].range = last.range.lowerBound..<(range.upperBound + 1)
            } else {
                result.append((range.upperBound..<(range.upperBound + 1), tail))
            }
        }
        return result
    }

    private func computeForeground(of range: Range<Int>) -> LineStyling {
        var styling = LineStyling()
        guard !range.isEmpty else { return styling }
        // No layer holds a styled run (the common case until a provider answers): one unstyled part, with
        // no tree walk and no scratch arrays.
        guard anyLayerHasStyles else {
            styling.foreground = [(range.count, nil, 0)]
            styling.digest = Self.digest(ofUnstyled: range.count)
            return styling
        }
        var perLayer: [[(range: Range<Int>, payload: HighlightPayload)]] = []
        var cuts: [Int] = [range.lowerBound, range.upperBound]
        var layerIndex = 0
        while layerIndex < sources.count {
            let runs: [(range: Range<Int>, payload: HighlightPayload)] = isStyled(sources[layerIndex])
                ? sources[layerIndex].tree.runs(in: range).filter { $0.payload.style != nil } : []
            runsVisited += runs.count
            perLayer.append(runs)
            var r = 0
            while r < runs.count {
                cuts.append(runs[r].range.lowerBound)
                cuts.append(runs[r].range.upperBound)
                r += 1
            }
            layerIndex += 1
        }
        cuts.sort()
        var point = 0
        while point + 1 < cuts.count {
            let segment = cuts[point]..<cuts[point + 1]
            point += 1
            if segment.isEmpty { continue }
            var winner: CodeStyleID?
            var italic: Bool?, weight: Font.Weight?
            var l = 0
            while l < perLayer.count {   // ascending layer order: the last foreground wins
                let runs = perLayer[l]
                l += 1
                var k = 0
                while k < runs.count {
                    if runs[k].range.contains(segment.lowerBound) {
                        if let id = runs[k].payload.style {
                            let layered = style(id)
                            if layered.foreground != nil { winner = id }
                            if anyLayerHasFaces {   // `CV-BY`: each face field is won by the highest layer that sets it
                                if let i = layered.italic { italic = i }
                                if let w = layered.weight { weight = w }
                            }
                        }
                        break
                    }
                    k += 1
                }
            }
            let face = anyLayerHasFaces ? Self.faceCode(italic: italic, weight: weight) : 0
            if let last = styling.foreground.last, last.style == winner, last.face == face {
                styling.foreground[styling.foreground.count - 1].bytes += segment.count
            } else {
                styling.foreground.append((segment.count, winner, face))
            }
        }
        for runs in perLayer {
            for run in runs {
                guard let id = run.payload.style, let color = style(id).background else { continue }
                if let last = styling.backgrounds.last, last.color == color, last.range.upperBound == run.range.lowerBound {
                    styling.backgrounds[styling.backgrounds.count - 1].range = last.range.lowerBound..<run.range.upperBound
                } else {
                    styling.backgrounds.append((run.range, color))
                }
            }
        }
        styling.digest = Self.digest(of: styling.foreground)
        return styling
    }

    /// The weights a face code can name, lightest first; a code's weight slot `n > 0` is `faceWeights[n - 1]`, and slot
    /// 0 is the view's own weight (`.regular` among the settings turns a weight off: it is slot 0 too).
    nonisolated static let faceWeights: [Font.Weight] = [.ultraLight, .thin, .light, .medium, .semibold, .bold, .heavy, .black]
    /// The bit of a face code that asks for the italic slope.
    nonisolated static let faceItalicBit: UInt8 = 0x10

    /// The face code of `italic` and `weight` (`CV-BY`): a weight slot in the low bits and the italic bit; 0 is the
    /// view's own face. `false` and `.regular` are 0, as is `nil`.
    nonisolated static func faceCode(italic: Bool?, weight: Font.Weight?) -> UInt8 {
        var code: UInt8 = italic == true ? faceItalicBit : 0
        if let weight {   // the nearest of the nine; `.regular` (nearest of all) is slot 0
            var best = -1
            var distance = abs(Font.Weight.regular.value - weight.value)
            for (index, candidate) in faceWeights.enumerated() where abs(candidate.value - weight.value) < distance {
                best = index
                distance = abs(candidate.value - weight.value)
            }
            if best >= 0 { code |= UInt8(best + 1) }
        }
        return code
    }

    /// Whether `code` asks for the italic slope.
    nonisolated static func faceItalic(_ code: UInt8) -> Bool { code & faceItalicBit != 0 }

    /// The weight `code` asks for, `nil` for the view's own.
    nonisolated static func faceWeight(_ code: UInt8) -> Font.Weight? {
        let slot = Int(code & 0x0F)
        return slot > 0 && slot <= faceWeights.count ? faceWeights[slot - 1] : nil
    }

    /// `digest(of:)` of the single unstyled part `[(bytes, nil)]`, without building the array.
    nonisolated static func digest(ofUnstyled bytes: Int) -> UInt64 {
        var digest: UInt64 = 0xCBF2_9CE4_8422_2325
        digest = (digest ^ UInt64(bytes)) &* 0x0000_0100_0000_01B3
        digest = (digest ^ 0) &* 0x0000_0100_0000_01B3
        return digest
    }

    /// A digest of a foreground partition: what a cached line layout depends on besides its text.
    nonisolated static func digest(of parts: [(bytes: Int, style: CodeStyleID?, face: UInt8)]) -> UInt64 {
        var digest: UInt64 = 0xCBF2_9CE4_8422_2325
        var i = 0
        while i < parts.count {
            digest = (digest ^ UInt64(parts[i].bytes)) &* 0x0000_0100_0000_01B3
            digest = (digest ^ UInt64(parts[i].style.map { Int($0.rawValue) + 1 } ?? 0)) &* 0x0000_0100_0000_01B3
            // A face joins the digest only when set, so a partition with none digests as it always did (`CV-BY`).
            if parts[i].face != 0 { digest = (digest ^ (0x100 | UInt64(parts[i].face))) &* 0x0000_0100_0000_01B3 }
            i += 1
        }
        return digest
    }

    /// `parts` restricted to the bytes `window` (offsets from the line's start).
    nonisolated static func slice(_ parts: [(bytes: Int, style: CodeStyleID?, face: UInt8)], _ window: Range<Int>) -> [(bytes: Int, style: CodeStyleID?, face: UInt8)] {
        var result: [(bytes: Int, style: CodeStyleID?, face: UInt8)] = []
        var position = 0
        for part in parts {
            let lo = max(position, window.lowerBound), hi = min(position + part.bytes, window.upperBound)
            if lo < hi { result.append((hi - lo, part.style, part.face)) }
            position += part.bytes
        }
        return result.isEmpty ? [(0, nil, 0)] : result
    }

    // MARK: Asking the provider

    /// The buffer rows in `rows` that have a stretch unknown or stale in the syntax layer: the range from
    /// the first to the last, `nil` when every row is known.
    package func rowsNeedingHighlights(in rows: Range<Int>, snapshot: CodeSnapshot) -> Range<Int>? {
        refreshRowCaches()
        if let cached = needingCache, cached.rows == rows { return cached.result }
        needingHighlightScans += 1
        let tree = layers[CodeHighlightLayer.syntax.rawValue]
        var first: Int?, last = 0
        let lo = max(0, rows.lowerBound), hi = min(snapshot.lineCount, rows.upperBound)
        let ranges = snapshot.lineRanges(rows: lo..<max(lo, hi))
        for (offset, bytes) in ranges.enumerated() {
            let probe = bytes.isEmpty ? bytes.lowerBound..<min(bytes.lowerBound + 1, tree.total) : bytes
            let missing = tree.runs(in: probe).contains { $0.payload.state != .valid }
            if missing {
                if first == nil { first = lo + offset }
                last = lo + offset
            }
        }
        let result = first.map { $0..<(last + 1) }
        needingCache = (rows, result)
        return result
    }

    /// Whether the provider should be called for `rows` now: it has not been asked the same since the last
    /// change. Records the ask.
    func shouldRequest(_ rows: Range<Int>) -> Bool {
        guard highlightProvider != nil else { return false }
        let key = (rows: rows, version: buffer.version, revision: revision)
        if let last = lastRequest, last.rows == key.rows, last.version == key.version, last.revision == key.revision {
            return false
        }
        lastRequest = key
        return true
    }
}
