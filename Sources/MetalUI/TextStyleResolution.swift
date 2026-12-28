import MetalUICore
import MetalUILayout
import MetalUITextSystem

// The ONE resolution function every text element calls, in layout and in paint
// (spec §3, "Resolution"; rulings TE-B, TE-D, TE-F, TE-H). Pure over the
// element's own request and the environment, so the two phases — which read
// the same environment — resolve the same answer by construction.

/// What a text element asked for itself.
struct TextStyleRequest {
    var font: TextFontRequest = .inherit
    var weight: Font.Weight?
    var italic = false
    /// The text's own style (`TG-A`): a colour, a gradient or a material; `nil` inherits the environment's.
    var foreground: ShapeStyleStorage?
    /// `Text.monospaced()` (ruling RT-E item 3): the system face's
    /// `.monospaced` design. Only a styled `Text` sets it (`RT-F` item 3).
    var monospaced = false
}

/// A text's resolved style: the face to ask the text system for, the glyph
/// colour, and what `.lineLimit`, `.truncationMode` and
/// `.multilineTextAlignment` above it wrote.
struct ResolvedTextStyle: Equatable {
    var descriptor: FontDescriptor
    /// The glyph colour: the style's colour, a gradient's first stop, a material's flat tint. Selection, links and
    /// every reader that wants one colour read this.
    var foreground: Color
    /// The gradient when the style is one (`TG-A`): the glyphs are then its mask, painted by `Frame.drawGradientInk`.
    var gradient: GradientFill? = nil
    var lineLimit: TextLineLimit
    var truncation: TextTruncation
    var alignment: TextLineAlignment
    /// `.lineSpacing(_:)` as a text lays it out (`TE-AZ`): never negative.
    var lineSpacing = 0.0
    /// `.leftToRightWords(_:)` (`TE-BA`).
    var leftToRightWords = false

    /// No limit, tail, leading, the default colour: what an unconfigured text
    /// resolves under a bare environment, for callers that measure a key they
    /// resolved themselves.
    static let unstyled = ResolvedTextStyle(descriptor: FontDescriptor(size: 13), foreground: .textPrimary,
                                            gradient: nil, lineLimit: TextLineLimit(), truncation: .tail, alignment: .leading)
}

/// The default font — what a text resolves when neither it nor the
/// environment names one (ruling TE-F item 1; probe F8, Z2, R2): the system
/// face at 9 pt under `.mini`, 11 under `.small`, 13 otherwise.
func defaultFont(for controlSize: ControlSize) -> Font {
    switch controlSize {
    case .mini: .system(size: 9)
    case .small: .system(size: 11)
    case .regular, .large, .extraLarge: .system(size: 13)
    }
}

/// The resolution (spec §3): the font is the element's own (an explicit font,
/// or the default font for `font(nil)`), else the environment's, else the
/// default font by `controlSize`; then the element's own `fontWeight`, else the
/// environment's, over it, and italic if the font, the element or the
/// environment asks for it. The colour is the element's own token, else the
/// environment's `foregroundStyle`, else `.textPrimary`.
func resolveTextStyle(_ own: TextStyleRequest, in environment: EnvironmentValues) -> ResolvedTextStyle {
    let font: Font
    switch own.font {
    case .explicit(let explicit): font = explicit
    case .defaultFont: font = defaultFont(for: environment.controlSize)
    case .inherit: font = environment.font ?? defaultFont(for: environment.controlSize)
    }
    // A view-level `bold()` (`TM-F`) is the last resort: an own weight, an environment weight or a
    // weight the font names beat it (probe `W`: `.light` stays light under `.bold()`, either order).
    let bold: Font.Weight? = environment.isBold && font.weightOverride == nil ? .bold : nil
    let descriptor = font.descriptor(weight: own.weight ?? environment.fontWeight ?? bold,
                                     italic: own.italic || environment.italic, monospaced: own.monospaced,
                                     design: environment.textRichBox?.fields.design)
    let (foreground, gradient) = resolveForeground(own.foreground, in: environment)
    return ResolvedTextStyle(
        descriptor: descriptor,
        foreground: foreground, gradient: gradient,
        lineLimit: environment.textLineLimit,
        truncation: environment.truncationMode.seam,
        alignment: environment.multilineTextAlignment.seam(in: environment.layoutDirection),
        lineSpacing: environment.lineSpacing > 0 && environment.lineSpacing.isFinite ? environment.lineSpacing : 0,
        leftToRightWords: environment.leftToRightWords)
}

/// A text's colour and gradient (`TG-A`): `own ?? environment`, else the default `textPrimary`. A gradient is its first stop
/// as the colour; a material is its flat tint (divergence 975). **A level the text wrote over nothing, under a gradient
/// parent, is the parent's gradient at the level's factor** (`P14`, probe `TG9`).
func resolveForeground(_ own: ShapeStyleStorage?, in environment: EnvironmentValues) -> (Color, GradientFill?) {
    switch own ?? environment.foregroundStorage {
    case nil:
        return (.textPrimary, nil)
    case let .color(color)?:
        if own != nil, color.readsInheritedStyle, case let .gradient(parent)? = environment.foregroundStorage,
           let factor = color.levelFactorOverParent(scheme: environment.colorScheme) {
            let scaled = parent.scalingOpacity(by: factor)
            return (scaled.gradient.stops.first?.color ?? .clear, scaled)
        }
        return (color, nil)
    case let .gradient(fill)?:
        return (fill.gradient.stops.first?.color ?? .clear, fill)
    case let .material(material)?:
        return (ShapeStyleStorage.material(material).representativeColor, nil)
    }
}

extension Text.TruncationMode {
    var seam: TextTruncation {
        switch self {
        case .head: .head
        case .tail: .tail
        case .middle: .middle
        }
    }
}

extension TextAlignment {
    /// The line alignment under `direction` (`LD-D`): `.leading` and `.trailing` swap in a right-to-left
    /// environment, `.center` stands. Glyphs themselves are never mirrored.
    func seam(in direction: LayoutDirection) -> TextLineAlignment {
        switch (self, direction) {
        case (.leading, .rightToLeft): .trailing
        case (.trailing, .rightToLeft): .leading
        default: seam
        }
    }

    var seam: TextLineAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// How many lines a text draws at `width` inside `height`, and the options
/// that draw them (rulings TE-H item 2, TE-G item 4): the limit's upper bound
/// (below 1 acts as 1), then — for a finite `height` — `max(1, ⌊(height +
/// spacing) / (lineHeight + spacing)⌋)` (`TE-AZ`) when that is fewer (probe L5, X9). Measurement passes the
/// proposal; paint passes the width it wraps at and the box it was placed in,
/// so the two agree whenever the box is the answer (and a reserved or framed
/// box, being taller, caps nothing more).
struct TextLines {
    var options: TextLayoutOptions
    var measured: TextMeasurement
    var lines: Int
    var metrics: TextFontMetrics
}

@MainActor
func textLines(_ string: String, font: FontKey, system: any TextSystem, wrappingAt width: Double?,
               height: Double?, style: ResolvedTextStyle) -> TextLines {
    let metrics = system.fontMetrics(font)
    var options = TextLayoutOptions(maxLines: style.lineLimit.max.map { Swift.max($0, 1) },
                                    truncation: style.truncation, alignment: style.alignment,
                                    lineSpacing: style.lineSpacing, leftToRightWords: style.leftToRightWords)
    var measured = system.measure(string, font: font, wrappingAt: width, options: options)
    let lineHeight = metrics.lineHeight
    // `n` lines are `n × pitch − spacing` tall (`TE-AZ`), so both counts add the spacing back before dividing.
    let spacing = style.lineSpacing, pitch = lineHeight + spacing
    var lines = lineHeight > 0 ? Swift.max(1, Int(((measured.totalHeight + spacing) / pitch).rounded())) : 1
    if let height, height.isFinite, lineHeight > 0 {
        let heightLines = Swift.max(1, Int(Swift.min((height + spacing) / pitch, Double(Int.max / 2)).rounded(.down)))
        if heightLines < lines {
            options.maxLines = heightLines
            measured = system.measure(string, font: font, wrappingAt: width, options: options)
            lines = heightLines
        }
    }
    return TextLines(options: options, measured: measured, lines: lines, metrics: metrics)
}

/// A text's answer to `proposal` (rulings LR-AU, TE-H, TE-G item 4): a
/// concrete width wraps it, an unspecified width asks for its intrinsic
/// one-line-per-hard-break width; a finite height limits its lines. The width
/// is the widest kept line, never above a finite proposal; the height is the
/// kept lines, padded to the limit's lower bound (probe L2, L3; not for an
/// empty string, X10); the baselines are `round(ascent)` and that plus
/// `(lines − 1) × (lineHeight + lineSpacing)` (B1, `TE-AZ`). The reserved
/// lower bound counts no spacing (probe `swiftui-line-spacing.swift` `L2`).
@MainActor
func proposalTextMeasurement(_ string: String, font: FontKey, system: any TextSystem,
                             proposal: ProposedSize, style: ResolvedTextStyle) -> LayoutMeasurement {
    let wrappingAt = proposal.width.map { Swift.max($0, smallestWrapWidth) }
    let laid = textLines(string, font: font, system: system, wrappingAt: wrappingAt,
                         height: proposal.height, style: style)
    // The answer never exceeds a finite proposal (`LR-AU`; stage-2 probe group
    // Y, and stage 1's T3/T4): the typesetter can hang one character plus a
    // space past a proposal narrower than a word.
    let width = proposal.width.map { Swift.min($0, laid.measured.widestLine) } ?? laid.measured.widestLine
    var height = laid.measured.totalHeight
    if let minimum = style.lineLimit.min, !string.isEmpty {
        height = Swift.max(height, Double(Swift.max(minimum, 1)) * laid.metrics.lineHeight)
    }
    let first = laid.metrics.ascent.rounded()
    let last = first + Double(laid.lines - 1) * (laid.metrics.lineHeight + style.lineSpacing)
    return LayoutMeasurement(size: SizeD(width: width, height: height), firstBaseline: first, lastBaseline: last)
}

extension PaintPass {
    /// A plain text's glyphs, painted as `Text` and `ProposalText` always did, except that a limited text whose widest
    /// kept line is wider than the box it was measured at is cut at that box's trailing edge (`TE-AX`, probe `N3`): the
    /// one-cluster line `TE-T` item 4 keeps when even the token does not fit. SwiftUI clips that cluster at its frame;
    /// unclipped it was drawn whole over whatever sits beside the narrow frame. A text that fits, and any text without
    /// a line limit, takes the first branch and pays nothing but two comparisons — `laid` is the measurement paint
    /// already made. The clip is one-sided in effect: it is generous above and below the lines.
    func drawTextGlyphs<S: Sequence>(_ glyphs: S, color: Hsla, gradient: GradientFill?, laid: TextLines,
                                     origin: Point<Pixels>, width: Double, height: Double) where S.Element == TextGlyph {
        func draw() {
            if let gradient { drawGradientGlyphs(glyphs, fill: gradient, color: color) }   // `TG-C`
            else { drawGlyphs(glyphs, color: color) }
        }
        guard laid.options.maxLines != nil, laid.measured.widestLine > width + 0.5 else { return draw() }
        let reach = Pixels(Float(Swift.max(height, laid.metrics.lineHeight)))
        let box = Bounds(origin: Point(x: origin.x, y: Pixels(origin.y.value - reach.value)),
                         size: Size(width: Pixels(Float(width)), height: Pixels(reach.value * 3)))
        clipped(to: box, offsetBy: Point(x: Pixels(0), y: Pixels(0)), draw)
    }
}
