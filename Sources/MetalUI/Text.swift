import MetalUICore
import MetalUILayout
#if canImport(MetalUIText)
import MetalUIText
#endif
import MetalUITextSystem

/// The smallest width this module will ever ask the shaper to wrap at.
///
/// **Ruling TX-E, and it is a release crash rather than a note.**
/// `Shaper.shape` preconditions on `width > 0` (spec §3.4: a non-positive width
/// is an ill-formed request, not a narrower line), `precondition` is live in
/// `-O`, and a zero proposal is an ordinary layout state (a compressed stack
/// child, a zero-width frame). So the clamp lives at the measurement's boundary
/// (`proposalTextMeasurement`, and `paint`'s re-wrap), where "as narrow as you
/// can" is a real request — not in the shaper, where it would silently answer a
/// different question than the one asked.
///
/// The value is arbitrary within `(0, one character wide)`: every width below
/// the narrowest glyph produces the same character-per-line answer, measured at
/// 0.001, 0.5, 1 and 5. 0.5 is the value Task 2's positive control already
/// uses.
let smallestWrapWidth = 0.5

/// A run of text: the framework's first leaf.
///
/// **It measures through the frame's text system** (`TS-A`): a lowered leaf
/// whose answer is `proposalTextMeasurement` — wrapped at the proposed width,
/// the widest line and `lines × lineHeight` (`LR-F`, `LR-AU`). Until stage 9 a
/// legacy branch attached a CSS `MeasureFunction` (`textMeasure`, with a
/// tokenizer min-content row, TX-F); both went with the CSS engine (`LR-FC`,
/// `LR-FD`). The max-content answer — one line per hard break, TX-K — is the
/// unwrapped shape's widest line, pinned by
/// `aLabelWithHardBreaksMeasuresItsWidestLineAtMaxContent`.
///
/// **It draws.** ``paint(_:bounds:layout:prepaint:pass:)`` shapes the string at
/// the width layout settled on, walks each line's runs, and hands every glyph to
/// the frame's ``MetalUIText/GlyphAtlas`` — which rasterizes it once and keeps
/// the bitmap for every later frame. That is the unit joining the two halves
/// this milestone built: the shaper, the rasterizer and the packer on one side,
/// `MUIGlyph` and the glyph pipeline on the other.
///
/// **Styled runs since rich text** (rulings RT-E…RT-L): a `Text` holds one
/// plain string or segments (concatenated with `+`, deprecated as in SwiftUI),
/// each with its own font, weight, colour, underline, strikethrough, kerning,
/// tracking and baseline offset; the `Text`'s own fields reach only the
/// segments that left them unset (RT-E item 2). **A plain `Text` takes exactly
/// the calls it took before** (the fast path, `RT-F` item 3): one font, one
/// line height, `lines × lineHeight`; anything styled measures and draws
/// through the text system's styled requirements, its lines each as tall as
/// their tallest run (RT-G).
public struct Text: Element, StyledElement {
    public var style: Style
    public var decoration: Decoration
    public var elementID: ElementID?
    public var handlers: Handlers = Handlers()

    /// What this text shows (spec §1.3): one plain string, or segments as
    /// written.
    var content: TextContent

    /// The rich `Text`-level fields — underline, strikethrough, kerning,
    /// tracking, baseline offset, monospaced (ruling RT-E item 3): the outer
    /// layer, reaching only the segments that left them unset.
    var rich: TextRichFields {
        get { richBox?.fields ?? TextRichFields() }
        set { richBox = TextRichBox.boxing(newValue) }
    }
    /// ``rich``'s storage: one reference, `nil` while none is set (`RT-R` item 4).
    var richBox: TextRichBox?

    /// The rendered string — every segment's, concatenated (`RT-L` item 1).
    /// **Writing it replaces the content with one plain string**, dropping
    /// the segments' own styles (this text's own fields stay). `let`-like in
    /// practice — the measure closure captures a copy at `requestLayout`, so
    /// mutating this afterwards affects the *next* frame's element value,
    /// which is the same rebuild-per-frame model every other element follows.
    public var string: String {
        get { content.string }
        set { content = .plain(newValue) }
    }

    /// This text's own font request (ruling TE-B item 2): inherit the
    /// environment's font (the default), the default font whatever the
    /// environment says (`font(nil)`), or an explicit font. Resolution happens
    /// in `requestLayout` and again in `paint`, both through
    /// `resolveTextStyle` and the window's text system, which memoizes the
    /// face — and substitutes rather than failing, so see `FontKey` for why
    /// nothing downstream may be keyed on a name.
    var fontRequest: TextFontRequest = .inherit
    /// `fontWeight(_:)`'s override, over whichever font this text resolves.
    var fontWeight: Font.Weight?
    /// `italic(_:)`: this text draws its font's italic face.
    var isItalic = false

    /// The explicit font's family (`nil`: the system face, or no explicit
    /// font). **Computed since TE-B item 5**: writing it sets an explicit
    /// `.custom`/`.system` font at ``fontSize``, as `font(family:size:)` does.
    public var fontFamily: String? {
        get { fontRequest.familyAndSize.family }
        set { fontRequest = .legacy(family: newValue, size: fontSize) }
    }
    /// The explicit font's size — 13 when this text inherits or asks for the
    /// default font, exactly what an unconfigured `Text` read before (TE-B
    /// item 5). Writing it sets an explicit font. **Must be finite and
    /// positive**: the text system traps on anything else the first frame
    /// this `Text` is laid out, because CoreText would otherwise substitute
    /// 12 or 13pt or keep a NaN.
    public var fontSize: Double {
        get { fontRequest.familyAndSize.size }
        set { fontRequest = .legacy(family: fontFamily, size: newValue) }
    }

    /// The colour the glyphs are tinted with. `nil` means the environment's
    /// foreground style, else ``ColorToken/textPrimary`` resolved against the
    /// frame's theme — so unthemed text cannot end up black in a dark window.
    /// A `Color` since the colour work (`CR-E` item 3). **Computed since `TG-A`** over ``foregroundStorage``: reading it
    /// gives the style's representative colour (a gradient's first stop), writing it stores that colour and so replaces
    /// a gradient written before it. Source-compatible (`docs/migration.md`).
    public var foregroundColor: Color? {
        get { foregroundStorage?.representativeColor }
        set {
            // Not `newValue.map { .color($0) }`: that closure carries a main-actor check, and a text's colour is set while a
            // production tree is built (the one-megabyte-thread harness builds off the main thread).
            if let newValue { foregroundStorage = .color(newValue) } else { foregroundStorage = nil }
        }
    }

    /// This text's own style (`TG-A`): a colour, a gradient (painted across the glyphs' ink) or a material (its flat
    /// tint). `nil` inherits the environment's.
    var foregroundStorage: ShapeStyleStorage?

    /// A text leaf showing `content` verbatim, measured and drawn through the
    /// frame's text system (`TS-A`) — SwiftUI's `Text(_:)` over a
    /// `StringProtocol` value, which never parses Markdown (`M2`).
    /// Disfavoured, so a string literal reaches the `LocalizedStringKey`
    /// overload where one is declared (ruling RT-C).
    @_disfavoredOverload
    public init<S: StringProtocol>(_ content: S) {
        self.init(content: .plain(String(content)))
    }

    /// A text leaf showing `content` exactly as written — never parsed
    /// (ruling RT-C; SwiftUI's `Text(verbatim:)`).
    public init(verbatim content: String) {
        self.init(content: .plain(content))
    }

    /// A text leaf over `content`.
    init(content: TextContent) {
        self.style = Style()
        self.decoration = Decoration()
        self.content = content
    }

    /// Concatenates two texts (ruling RT-E): each side's own fields are pushed
    /// into its segments that left them unset, and the result's own fields
    /// start empty — the outer layer for a modifier written after it.
    /// **Deprecated, as in SwiftUI** (macOS 26.0, with SwiftUI's message).
    /// **An operand that carries anything but text traps** — a style, a
    /// decoration, an id or a handler (`.margin`, `.background`, `.id`,
    /// `.onClick` …), naming the field (divergence 155): SwiftUI's
    /// `some View` modifiers cannot be concatenated, MetalUI's return `Self`.
    @available(*, deprecated, message: "Use string interpolation on `Text` instead: `Text(\"Hello \\(name)\")`")
    public static func + (lhs: Text, rhs: Text) -> Text {
        requireTextOperand(lhs, "left")
        requireTextOperand(rhs, "right")
        return Text(content: .runs(TextContent.joined(lhs.pushedRuns + rhs.pushedRuns)))
    }

    /// This text's segments with its own fields pushed into the unset ones
    /// (ruling RT-E item 2).
    var pushedRuns: [TextRunRequest] { MetalUI.pushedRuns(content, own: styleRequest, rich: rich) }

    /// An explicit font: `.custom(family, size:)`, or `.system(size:)` for a
    /// `nil` family (ruling TE-B item 5, kept) — it wins over the environment's
    /// font and ignores `controlSize`, as it always drew.
    public func font(family: String? = nil, size: Double) -> Text {
        var copy = self
        copy.fontRequest = .legacy(family: family, size: size)
        return copy
    }

    /// This text's own colour, `nil` to inherit — SwiftUI's
    /// `foregroundColor(_:)` with its optional (`CR-E` item 4).
    public func foregroundColor(_ color: Color?) -> Text {
        var copy = self
        copy.foregroundColor = color
        return copy
    }

    /// The token the glyphs are tinted with. The `ColorToken` spelling, kept
    /// (`CR-E` item 1).
    @_disfavoredOverload
    public func foregroundColor(_ token: ColorToken) -> Text {
        foregroundColor(Color(token))
    }

    public struct Layout {
        /// The text's layout node.
        public var node: LayoutNodeID
    }

    /// What this text asked for itself, for `resolveTextStyle` (spec §3).
    var styleRequest: TextStyleRequest {
        TextStyleRequest(font: fontRequest, weight: fontWeight, italic: isItalic, foreground: foregroundStorage)
    }

    public mutating func requestLayout(_ id: GlobalElementID,
                                       pass: inout LayoutPass) -> (LayoutNodeID, Layout) {
        let system = pass.textSystem
        guard let plain = plainTextForm(content, own: styleRequest, rich: rich, viewLevel: pass.environment.textRich) else {
            // The styled path (RT-F item 3): every run resolved once here, the
            // `StyledText` and the paint records captured by value; `paint`
            // resolves again through the same function (RT-E item 2).
            let resolved = resolveRichText(content, own: styleRequest, rich: rich, in: pass.environment,
                                           system: system)
            let node = pass.lowerLegacyLeaf(style, declared: style, site: .text) {
                let leaf = pass.frame.requestNativeLeaf { proposal in
                    MainActor.assumeIsolated {
                        richTextMeasurement(resolved, system: system, proposal: proposal)
                    }
                }
                pass.frame.markTextSpacing(leaf, richTextSpacingEdge(resolved, system: system))   // DS-E
                return leaf
            }
            return (node, Layout(node: node))
        }
        // Resolved and registered by the text system under its `Sendable`
        // key; the closures below capture the key, the resolved style and the
        // system, never a font or the request (`FontKey`'s rule). `paint`
        // resolves again through the same function in the same environment
        // (spec §3) and gets the same key back.
        let textStyle = resolveTextStyle(plain.request, in: pass.environment)
        let key = system.resolveFont(textStyle.descriptor)
        let string = plain.string

        let node = pass.lowerLegacyLeaf(style, declared: style, site: .text) {
            let leaf = pass.frame.requestNativeLeaf(key: TextLeafKey(string, font: key, style: textStyle, system: system)) { proposal in
                MainActor.assumeIsolated {
                    proposalTextMeasurement(string, font: key, system: system, proposal: proposal,
                                            style: textStyle)
                }
            }
            pass.frame.markTextSpacing(leaf, textSpacingEdge(font: key, string: string, system: system))   // DS-E
            return leaf
        }
        return (node, Layout(node: node))
    }

    /// Registers a click target when — and only when — `onClick(_:)` was
    /// called. A `Text` with no handler registers nothing, exactly as a `Box`
    /// with none does; `prepaint` was empty before this and is still empty for
    /// every `Text` in the demo.
    ///
    /// The same call registers focus and emits a declared `handlers.axNode`
    /// (`Frame.registerHandlers` holds all three gates). **The AX half used to
    /// be missing here**: only `Box.prepaint` emitted, so a node declared on a
    /// `Text` was dropped silently. The `text` arm of
    /// `aDeclaredAXNodeIsEmittedByEveryConformerThatRegistersHandlers` pins it.
    ///
    /// **The string reaches an accessibility client** (ruling AB-F): while a
    /// client is active the frame records it beside the handlers, and
    /// `AccessibilityTreeBuilder` publishes it as the text's value, or as a
    /// button's label. Nothing derives an `AXNode` from it, so `Frame.axNodes`
    /// and `StateTable` are the same whether or not a client is active (AB-U).
    /// **An empty string is no text** (arms E0–E2): SwiftUI omits `Text("")`
    /// and publishes `Text(" ")`.
    public mutating func prepaint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                                  layout: inout Layout, pass: inout PrepaintPass) {
        // Through `registerAndScope` since plan task 5's lane 2, exactly as
        // `Box.prepaint` and `Stack.prepaint` are. **The two accessibility
        // arguments are forwarded and are not optional decoration** (`OM-X`):
        // a helper that took only the three-argument form would delete every
        // text leaf's accessibility string. `Text` has no children, so the
        // content closure is empty and the clip scope is a no-op here — it is
        // written out anyway so a future `Text` that draws through the helper
        // gets the same answer the other three sites do.
        //
        // **Link runs register in the content closure** (`LI-A`), so the decoration's clip scopes them as it scopes a
        // child. Only a `Text` with a link run resolves and lays out here; every other `Text` takes the empty closure
        // it always took (`RT-M`, pinned by the work count in `aPlainTextRegistersNoLinkWork`).
        var links: (resolved: ResolvedRichText, box: (origin: Point<Pixels>, width: Double, height: Double),
                    action: OpenURLAction)?
        if hasLinkRun {
            let environment = pass.environment
            links = (resolveRichText(content, own: styleRequest, rich: rich, in: environment, system: pass.frame.textSystem),
                     Text.glyphBox(in: pass.frame, node: layout.node, bounds: bounds), environment.linkAction)
        }
        let frame = pass.frame
        // **Selectable (`TXS-C`, `TXS-H`).** One load of the environment's flag, in place (no counted snapshot): a tree with
        // no `textSelection` takes this branch false for every `Text` and does exactly the work it did.
        let selectable = frame.environmentTop.textSelectionEnabled
        let selectableBox = selectable ? Text.glyphBox(in: frame, node: layout.node, bounds: bounds) : nil
        // The string is read once by a selectable `Text` (a styled one joins its runs on every read) and exactly as before by
        // every other, so the work of a tree with no `textSelection` is unchanged (`TXS-H`).
        let selectableText: String?
        let accessible: String?
        if selectable {
            let text = string
            selectableText = text
            accessible = text.isEmpty ? nil : text
        } else {
            selectableText = nil
            accessible = string.isEmpty ? nil : string
        }
        pass.registerAndScope(handlers, decoration, at: bounds, for: id,
                              accessibleText: accessible,
                              synthesizesAccessibility: true) {
            // The selection first: its accessibility mark is made on the `Text`'s own record, the newest one until the link
            // runs below add theirs, and its hitbox ranks below the links' (a press on a link opens it and selects nothing).
            if let box = selectableBox, let text = selectableText {
                frame.registerSelectableText(id: id, box: box, string: text, handlers: handlers)
                if let session = frame.textSelection, session.id == id {
                    frame.prepaintSelected(session, string: text, box: box) {
                        resolveRichText(content, own: styleRequest, rich: rich, in: frame.environmentSnapshot(),
                                        system: frame.textSystem)
                    }
                }
            }
            if let links {
                frame.registerTextLinks(links.resolved, id: id, origin: links.box.origin, width: links.box.width,
                                        height: links.box.height, action: links.action,
                                        link: frame.environmentTop.textLink)
            }
        }
    }

    /// Where paint lays this text's glyphs: the origin, the width layout **measured** at and the box height
    /// (`paintGlyphs`' own computation, shared with the link regions so the two agree by construction, `LI-B`).
    /// A lowered, padded `Text` has its leaf in `Frame.lowering.textLeaves`.
    static func glyphBox(in frame: Frame, node: LayoutNodeID,
                         bounds: Bounds<Pixels>) -> (origin: Point<Pixels>, width: Double, height: Double) {
        let glyphNode = frame.lowering.textLeaves[node]
        let origin = glyphNode.map { frame.bounds(of: $0).origin } ?? bounds.origin
        let width = max(frame.tree.measuredWidth(frame.lowering.alias(glyphNode ?? node)), smallestWrapWidth)
        let height = Double(frame.bounds(of: glyphNode ?? node).size.height.value)
        return (origin, width, height)
    }

    /// Emits the background, then one sprite per inked glyph.
    ///
    /// ## Why this shapes again rather than carrying the shape from layout
    ///
    /// The measure function was asked about several widths — §4.5's automatic
    /// minimum probes min-content, the flex algorithm probes the offered
    /// extent, and `roundLayout` then rounds the answer to a whole point — so
    /// the width a `Text` *ends up* occupying is not necessarily any of the
    /// widths it was measured at, and it is the one the glyphs must wrap to. So
    /// paint asks for the shape at the final box width. That is a `ShapingCache`
    /// lookup, not a re-typeset, whenever layout happened to ask the same
    /// question — and a genuine miss when rounding moved the width, which is
    /// correct rather than wasteful: shaping at the measured width and drawing
    /// in the rounded box is what would put a glyph outside its own box.
    ///
    /// `Layout` deliberately does not carry the `ShapedText` forward for the
    /// same reason: it would be the shape at a width that is one rounding step
    /// stale, and the staleness would be invisible.
    ///
    /// ## The origin is the box, and today the box has no inside
    ///
    /// Glyphs are laid from `bounds.origin`, the node's **border box**. For a
    /// `Text` those are the same rectangle, because a leaf's `padding` and
    /// `border` reach nothing: `measureNode` returns a leaf's measured size
    /// unchanged where it adds a container's `edges` back on, and `contentBox`
    /// only ever runs on a node with children. So `Text(…).padding(…)` is inert
    /// in layout *and* in paint, consistently — CLAUDE.md's inert table carries
    /// the row. When a leaf's box model is implemented, the origin here becomes
    /// the content box and must come from the engine rather than be re-resolved
    /// here, for the percentage-inset reason recorded at `Frame.fill`.
    public mutating func paint(_ id: GlobalElementID, bounds: Bounds<Pixels>,
                               layout: inout Layout, prepaint: inout Void,
                               pass: inout PaintPass) {
        // Through `animatedBackground`, exactly as `Box.paint` and
        // `Stack.paint` do — see Task 5's note at `Stack.paint` for why this
        // was wired here rather than left as a named hole. That helper
        // resolves the `focusBackground ?? hoverBackground ?? background`
        // chain; `prepaint` registers this text's own hitbox and focus
        // registration, so an `onClick`/`focusable()` `Text` is hovered and
        // focused like any `Box`. Before the chain was hoisted this line passed
        // `decoration.background` and both modifiers compiled here and painted
        // nothing (`BackgroundChainTests.swift`).
        //
        // **This is a `Text`'s BACKGROUND, not its style and not its glyph
        // colour, and the distinction is what keeps it inside spec §8's
        // exclusion rather than in breach of it.** §5 and §8 exclude animating
        // a `Text`'s own *style* because its style participates in
        // MEASUREMENT — animating it means re-running `CTTypesetter` every
        // frame, a different cost question from substituting a number. A
        // background fill participates in neither: it is the same paint-phase
        // rect `Box` and `Stack` emit, at the same bounds layout already
        // computed. The glyph fill below (`foregroundColor ?? .textPrimary`)
        // is genuinely still unanimated — it is not in spec §4's animatable
        // list, and animating text colour is §8's named hole, unchanged.
        //
        // **Through `paintDecoration` since plan task 5's lane 2.** The glyphs
        // are this leaf's `content()`, so they sit between the background and
        // the border and inside the opacity scope and the clip — a bordered
        // `Text` draws its ring over its own glyphs (`OM-V`), and a faded one
        // fades them with its fill rather than leaving them opaque.
        //
        // **Both of those sentences are pinned — by the `Text` arm of
        // `everyDecorationScopingSiteContainsItsOwnContent` — and neither was
        // until the lane's review round** (`OM-AI`). Keeping this call and
        // moving `paintGlyphs` OUTSIDE the closure leaves the border at the
        // right box with the right widths and this element's own fill correctly
        // faded, so `everyDecorationPaintingSiteDrawsItsBorder` cannot see it,
        // while the glyphs read alpha 1.0 where they should read 0.5, escape
        // the clip, and are drawn OVER the ring rather than under it — measured:
        // the border rect lands at paint position 0 and the two glyphs at 1
        // and 2.
        pass.paintDecoration(decoration, in: bounds, for: id) {
            paintGlyphs(id, bounds: bounds, layout: &layout, pass: &pass)
        }
    }

    /// The glyph half of `paint`, as `paintDecoration`'s `content()`.
    private mutating func paintGlyphs(_ id: GlobalElementID, bounds: Bounds<Pixels>, layout: inout Layout,
                                      pass: inout PaintPass) {
        // The same memoized request `requestLayout` made — a dictionary hit,
        // not a second `CTFont` creation.
        let system = pass.textSystem
        let plain = plainTextForm(content, own: styleRequest, rich: rich, viewLevel: pass.environment.textRich)
        // **The width layout MEASURED at, not the rounded box it stored** —
        // the fix for what CLAUDE.md carried as divergence 8, and the reason
        // this reads `pass.measuredWidth(of:)` rather than `bounds`.
        //
        // `roundLayout` stores `round(x + w) - round(x)`, which keeps a row
        // closed on its parent and is not in question here. But that number
        // lands *below* `w` about half the time, and re-asking `CTTypesetter`
        // at it is asking a different question from the one the measure
        // function answered: the last word no longer fits, so layout said one
        // line and this drew two, into a box one line tall. Measured on
        // `"Count N"` at 22pt — at the unrounded width every count is one line,
        // at `floor` of it every count is two.
        //
        // **It is now the same number layout used, so this is a cache HIT
        // rather than a second typeset pass.** That is a side benefit and not
        // the reason: the reason is that the two phases now agree by
        // construction. `ShapingCache.misses` is where a regression would show.
        //
        // The cost, stated because it is real: a glyph may extend up to a point
        // past the rounded box, recovering exactly what rounding removed. That
        // is not the paint-side epsilon this repo measured and rejected — an
        // epsilon is a blind additive fudge and could not be bounded, this is
        // the width the box was measured at.
        //
        // **Lowered, too** (plan task 7, ruling LR-X): a lowered `Text` with a declared size registers a fixed frame around its
        // native leaf, and `layout.node` is the frame, whose measured width is the
        // width the leaf was proposed — the question its shape answered. The
        // leaf's own width is its widest line, which is wider than the frame when
        // the frame is narrower than a word (2.7), and wrapping there draws fewer
        // lines than were measured.
        //
        // **And under a `Style.padding` that node is the LEAF, not the element**
        // (stage 2, lane 4, ruling LR-AH as amended). A lowered padded `Text`
        // registers its leaf inside a native padding, and the element's node is that
        // padding (or a fixed frame above it): the glyphs belong at the leaf's origin
        // and wrap at the leaf's measured width — the element's width less the
        // horizontal insets. Wrapping at the element's width instead — W's, when the
        // text is stretched or grown — would overflow the trailing padding and re-line
        // (critic round 1's finding 5; spec 4.2's stretched arm pins it).
        // `Frame.lowering.textLeaves` is empty for an unpadded text, which keeps
        // painting at `bounds.origin` at `layout.node`'s
        // measured width.
        let box = Text.glyphBox(in: pass.frame, node: layout.node, bounds: bounds)
        let origin = box.origin, width = box.width
        // The selection's highlight, under the glyphs (`TXS-F`): only the selected `Text`'s, from the geometry its prepaint
        // cached; every other `Text` pays one nil check.
        if let session = pass.frame.textSelection, session.id == id, !session.isDropped, !session.isEmpty,
           let geometry = session.geometry {
            pass.fillSelection(geometry.rects(for: session.selection), at: origin)
        }
        // **The line cap is re-derived from the box** (TE-H item 2): `max(1,
        // ⌊(h + s) / (lineHeight + s)⌋)` of the node's final height (`s`: `lineSpacing`, `TE-AZ`), capped by the limit —
        // the leaf's own answer where nothing frames it, so the lines layout
        // measured; a reserved or framed box is taller or is the proposal, and
        // caps nothing layout did not.
        let height = box.height
        guard let plain else {
            // The styled path (RT-J): backgrounds, glyphs and lines inside one
            // leaf group, resolved again through the function layout used.
            pass.drawStyledText(resolveRichText(content, own: styleRequest, rich: rich, in: pass.environment,
                                                system: system),
                                origin: origin, width: width, height: height,
                                hoverUnderlines: hasLinkRun && pass.frame.environmentTop.textLink?.underlinesOnHover == true
                                    ? id : nil)
            return
        }
        let string = plain.string
        let textStyle = resolveTextStyle(plain.request, in: pass.environment)
        let font = system.resolveFont(textStyle.descriptor)
        let laid = textLines(string, font: font, system: system, wrappingAt: width, height: height,
                             style: textStyle)
        let color = pass.resolve(textStyle.foreground)

        let glyphs = system.placeGlyphs(string, font: font, wrappingAt: width, options: laid.options,
                                        origin: (x: Double(origin.x.value), y: Double(origin.y.value)),
                                        scaleFactor: pass.scaleFactor)
        // A gradient foreground style paints across the glyphs' ink (`TG-C`); a colour is today's call byte for byte; a
        // cluster wider than its frame is cut at the frame (`TE-AX`).
        pass.drawTextGlyphs(glyphs, color: color, gradient: textStyle.gradient, laid: laid, origin: origin,
                            width: width, height: height)
    }
}
