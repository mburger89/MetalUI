import CoreGraphics
import Foundation
import CoreText
import MetalUITextSystem

/// The Apple path behind the ``TextSystem`` seam (ruling TS-B): CoreText
/// resolves, shapes and wraps through a ``ShapingCache``, and
/// ``GlyphRaster`` rasterizes. Behaviour is exactly what `Text` did before
/// the seam existed; the cache is the one a `Frame` is handed, so every test
/// that inspects it still sees the same entries.
@MainActor
public final class CoreTextTextSystem: TextSystem {
    /// The shaping cache this system measures and places through.
    public let cache: ShapingCache
    /// The fonts glyphs were placed in, by key — the requested fonts and any
    /// fallback font CoreText ran a glyph in — so ``rasterize(_:)`` can draw
    /// a key it placed.
    private var placedFonts: [FontKey: ResolvedFont] = [:]
    /// The glyph array `placeGlyphs` returned last, kept so the next call writes into the same block (`G50`).
    var glyphBuffer = KeptBuffer<TextGlyph>()
    /// `placeGlyphs` calls, the glyphs they returned and the calls that computed a placement rather than
    /// answering from the shape's memo; for probes and tests (`G50`).
    package private(set) var placeGlyphsCalls = 0
    package private(set) var placeGlyphsReturned = 0
    package private(set) var placeGlyphsComputed = 0

    /// The CoreText text system over `cache`, the default on Apple platforms
    /// (`TS-B`).
    public init(cache: ShapingCache = ShapingCache()) {
        self.cache = cache
    }

    /// Resolves `descriptor` through CoreText and returns its key.
    public func resolveFont(_ descriptor: FontDescriptor) -> FontKey {
        let font = cache.resolveFont(descriptor)
        cache.registerFont(font)
        return font.key
    }

    /// The resolved font's metrics.
    public func fontMetrics(_ font: FontKey) -> TextFontMetrics {
        let resolved = registered(font)
        let metrics = resolved.metrics
        return TextFontMetrics(ascent: metrics.ascent, descent: metrics.descent, leading: metrics.leading,
                               lineHeight: metrics.lineHeight,
                               capHeight: Double(CTFontGetCapHeight(resolved.ctFont)))
    }

    /// Measures `string` wrapped at `width` (`nil` is one line per hard break)
    /// under `options`.
    public func measure(_ string: String, font: FontKey, wrappingAt width: Double?,
                        options: TextLayoutOptions) -> TextMeasurement {
        let shaped = cache.shaped(string, font: registered(font), wrappingAt: width, options: options)
        return TextMeasurement(widestLine: shaped.widestLine, totalHeight: shaped.totalHeight)
    }

    /// The caret's x offset before each character and after the last, from
    /// CoreText (`TI-E`).
    public func caretOffsets(_ string: String, font: FontKey) -> [Double] {
        cache.caretOffsets(string, font: registered(font))   // cached by `(string, font)` (`TS-F`)
    }

    /// ``caretOffsets(_:font:)`` under `options.leftToRightWords` (`TE-BA`).
    public func caretOffsets(_ string: String, font: FontKey, options: TextLayoutOptions) -> [Double] {
        cache.caretOffsets(string, font: registered(font), leftToRightWords: options.leftToRightWords)
    }

    /// Each display line's character range when `string` is wrapped at `width`.
    public func lineRanges(_ string: String, font: FontKey, wrappingAt width: Double?,
                           options: TextLayoutOptions) -> [Range<Int>] {
        cache.shaped(string, font: registered(font), wrappingAt: width, options: options).lines.map(\.sourceRange)
    }

    /// The glyphs of `string` laid out at `width`, placed on the device pixel
    /// grid.
    public func placeGlyphs(_ string: String, font: FontKey, wrappingAt width: Double?,
                            options: TextLayoutOptions,
                            origin: (x: Double, y: Double), scaleFactor: Float) -> [TextGlyph] {
        let requested = registered(font)
        let shaped = cache.shaped(string, font: requested, wrappingAt: width, options: options)
        let computedBefore = shaped.placement.placementsComputed
        let placed = shaped.placedGlyphs(at: origin, font: requested, scaleFactor: scaleFactor)
        placeGlyphsCalls += 1
        placeGlyphsReturned += placed.count
        placeGlyphsComputed += shaped.placement.placementsComputed - computedBefore
        // Plain loops, not closures passed to `map`: a closure in `@MainActor` code costs a dynamic
        // isolation check per call (`HP-F`, profile 2026-10-13).
        var glyphs = glyphBuffer.take(minimumCapacity: placed.count)
        for glyph in placed {
            if placedFonts[glyph.font.key] == nil { placedFonts[glyph.font.key] = glyph.font }
            glyphs.append(TextGlyph(key: glyph.key, pixelX: glyph.pixelX, baselineY: glyph.baselineY))
        }
        glyphBuffer.keep(glyphs)
        TextPlacementTap.note(string, glyphs)
        return glyphs
    }

    // MARK: Styled text (ruling RT-F)

    /// Measures `text` through one `CTTypesetter` over its attributed string
    /// (rulings RT-F, RT-G, RT-H, RT-I), cached by the whole value.
    public func measure(_ text: StyledText, wrappingAt width: Double?,
                        options: TextLayoutOptions) -> StyledTextMeasurement {
        cache.styled(text, fonts: registeredFonts(of: text), wrappingAt: width, options: options).measurement
    }

    /// Lays `text` out as ``measure(_:wrappingAt:options:)`` does and places
    /// every glyph, with its run, and every run segment. The placement and the
    /// finished layout are remembered by the shape for one origin and scale
    /// (`HP-D`).
    public func layOut(_ text: StyledText, wrappingAt width: Double?, options: TextLayoutOptions,
                       origin: (x: Double, y: Double), scaleFactor: Float) -> StyledTextLayout {
        let fonts = registeredFonts(of: text)
        let shaped = cache.styled(text, fonts: fonts, wrappingAt: width, options: options)
        let placed = StyledShaper.placed(shaped, text: text, fonts: fonts, origin: origin, scaleFactor: scaleFactor)
        let box = shaped.placement
        // `layout` is nil whenever `placed` was just recomputed; `layoutOwner` is the system whose
        // `placedFonts` the glyphs' fonts were registered in.
        if let layout = box.layout, box.layoutOwner === self { TextPlacementTap.note(text, layout); return layout }
        box.layoutsBuilt += 1
        var glyphs: [StyledGlyph] = []
        glyphs.reserveCapacity(placed.glyphs.count)
        for (glyph, run) in placed.glyphs {
            if placedFonts[glyph.font.key] == nil { placedFonts[glyph.font.key] = glyph.font }
            glyphs.append(StyledGlyph(glyph: TextGlyph(key: glyph.key, pixelX: glyph.pixelX, baselineY: glyph.baselineY),
                                      run: run))
        }
        let layout = StyledTextLayout(measurement: shaped.measurement, glyphs: glyphs, segments: placed.segments)
        box.layout = layout
        box.layoutOwner = self
        TextPlacementTap.note(text, layout)
        return layout
    }

    /// The registered font of each run of `text`, by a plain loop (`HP-F`).
    private func registeredFonts(of text: StyledText) -> [ResolvedFont] {
        var fonts: [ResolvedFont] = []
        fonts.reserveCapacity(text.runs.count)
        for run in text.runs { fonts.append(registered(run.style.font)) }
        return fonts
    }

    /// `font`'s underline position and thickness, and half its x-height
    /// (ruling RT-J item 2): `CTFontGetUnderlinePosition`,
    /// `CTFontGetUnderlineThickness`, `CTFontGetXHeight`.
    public func decorationMetrics(_ font: FontKey) -> TextDecorationMetrics {
        let ctFont = registered(font).ctFont
        return TextDecorationMetrics(underlinePosition: Double(CTFontGetUnderlinePosition(ctFont)),
                                     underlineThickness: Double(CTFontGetUnderlineThickness(ctFont)),
                                     strikethroughPosition: Double(CTFontGetXHeight(ctFont)) / 2)
    }

    /// Rasterizes the glyph `key` names into a coverage image.
    public func rasterize(_ key: GlyphKey) -> GlyphImage {
        guard let font = placedFonts[key.font] ?? cache.font(for: key.font) else {
            preconditionFailure("CoreTextTextSystem.rasterize: \(key.font) was never placed by this system")
        }
        return GlyphRaster.rasterize(glyph: key.glyph, font: font,
                                     subpixelVariant: key.subpixelVariant, scaleFactor: key.scaleFactor)
    }

    /// Starts a frame for the cache's sweep bookkeeping.
    public func beginFrame() { cache.beginFrame() }
    /// Ends a frame, sweeping cache entries unused for long enough.
    public func endFrame() { cache.endFrame() }
    /// Gives the shaping cache's epoch back, with no sweep (`GL-K`).
    public func abandonFrame() { cache.abandonFrame() }

    /// The font `key` names, which ``resolveFont(_:)`` registered.
    private func registered(_ key: FontKey) -> ResolvedFont {
        guard let font = cache.font(for: key) else {
            preconditionFailure("""
                No font registered for \(key) on this text system's shaping cache. \
                resolveFont registers every font it returns and ShapingCache never \
                removes one, so either the key is not equal to itself (a NaN \
                component) or it came from a different text system.
                """)
        }
        return font
    }
}

extension CoreTextTextSystem: FontDataRegistering {
    /// Registers `data` with CoreText for this process (`CTFontManagerRegisterGraphicsFont`, process scope) and returns
    /// its PostScript name. Registering the same face again fails inside CoreText and is ignored: the name still
    /// resolves.
    package func registerFont(data: [UInt8]) -> String? {
        guard let provider = CGDataProvider(data: Data(data) as CFData), let graphics = CGFont(provider),
              let name = graphics.postScriptName as String? else { return nil }
        var error: Unmanaged<CFError>?
        _ = CTFontManagerRegisterGraphicsFont(graphics, &error)
        error?.release()
        return name
    }
}
