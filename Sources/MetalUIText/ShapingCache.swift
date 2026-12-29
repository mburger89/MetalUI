import Foundation
import MetalUITextSystem

/// A window-level cache over ``Shaper``, keyed on the CONTENT that determines
/// a shape rather than on element identity (spec §3.2) — `(string, font,
/// width)` for a full shape via ``shaped(_:font:wrappingAt:)``. (Its
/// width-independent min-content memo, `minContentWidth(_:font:)`, went with
/// the legacy engine's tokenizer min-content at stage 9, `LR-FD`.)
///
/// **Deliberately not the `StateTable`.** `StateTable` (spec §4.3) is for
/// state that *cannot* be recomputed from an element's values: scroll offset,
/// hover, an in-progress drag. A shaped line is not that — it is a pure
/// function of its key — so putting this cache there would key on the
/// *element* rather than the *string*, and two elements showing the same text
/// would shape it twice. This type exists precisely so they don't: two
/// callers offering the same `(string, font, width)` share one entry.
///
/// **Owned by the window beside `StateTable`, `@MainActor` for the same
/// reason.** A kernel measure closure (`ProposalMeasureFunction`) is
/// `@Sendable` and non-isolated, but a
/// global-actor-isolated class is implicitly `Sendable`, so *this cache* may
/// be captured by that closure even though the values it hands back may not:
/// ``ShapedText`` wraps a `CTLine` and ``ResolvedFont`` wraps a `CTFont`,
/// neither of which is `Sendable`, and `MainActor.assumeIsolated`'s closure
/// must reduce to a `Sendable` result before returning. Callers must not let
/// a `ShapedText` — or a `ResolvedFont` — escape the isolated block.
///
/// **A `ResolvedFont` cannot be captured by a `@Sendable` closure either**,
/// so it cannot travel from wherever a `Text` element is built to the
/// isolated block that later calls ``shaped(_:font:wrappingAt:)``. What
/// *can* travel is ``FontKey`` — it is `Sendable` — so the font itself lives
/// here, registered ahead of time and looked up by key from inside the
/// isolated block: ``registerFont(_:)`` and ``font(for:)`` exist for exactly
/// that call shape, so Task 4's measure function can capture a `ShapingCache`
/// and a `FontKey` and reconstitute the `ResolvedFont` only once it is
/// already on the main actor.
@MainActor
public final class ShapingCache {
    /// `(string, FontKey, width)`. `width` is compared and hashed by
    /// `bitPattern` where present — the technique the deleted CSS engine's
    /// `LayoutContext.MeasureKey` used for its optional doubles — rather than by `==`,
    /// because IEEE-754 equality is not reflexive for every bit pattern
    /// (NaN) and this cache needs a total, reflexive key comparison instead.
    /// **A near-miss here — two widths a caller considers "the same" landing
    /// on different bit patterns — costs an extra recompute through
    /// ``Shaper``, never a wrong answer**: every miss falls through to the
    /// real typesetter, so a miss can only make the cache slower than optimal,
    /// not incorrect. **That argument covers misses and not false hits:** two
    /// fonts that shape differently under one equal `FontKey` share an entry,
    /// and the second is served the first's shape — reachable, and pinned
    /// wrong on purpose; see `fonts`.
    ///
    /// **`options` is part of the key** (ruling TE-C item 3): a line limit,
    /// truncation mode or alignment is a different layout of the same string,
    /// so `measure`, `placeGlyphs` and `lineRanges` under one set of options
    /// read one entry and agree by construction.
    private struct Key: Hashable {
        var string: String
        var font: FontKey
        var width: Double?
        var options: TextLayoutOptions

        static func == (lhs: Key, rhs: Key) -> Bool {
            lhs.string == rhs.string
                && lhs.font == rhs.font
                && lhs.width?.bitPattern == rhs.width?.bitPattern
                && lhs.options == rhs.options
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(string)
            hasher.combine(font)
            hasher.combine(width?.bitPattern)
            hasher.combine(options)
        }
    }

    private var storage = BoundedTable<Key, ShapedText>()

    /// A styled text's key (ruling RT-F item 5): the whole `StyledText` value
    /// — string and runs, each run's resolved face, kerning, tracking and
    /// offset — with `width` by `bitPattern` and the options, as ``Key``.
    private struct StyledKey: Hashable {
        var text: StyledText
        var width: Double?
        var options: TextLayoutOptions

        static func == (lhs: StyledKey, rhs: StyledKey) -> Bool {
            lhs.text == rhs.text && lhs.width?.bitPattern == rhs.width?.bitPattern && lhs.options == rhs.options
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(text)
            hasher.combine(width?.bitPattern)
            hasher.combine(options)
        }
    }

    /// Styled shapes, in their own dictionary under the same sweep (RT-F item
    /// 5); a lookup counts in ``hits``/``misses`` like a plain one.
    private var styledStorage = BoundedTable<StyledKey, StyledShapedText>()

    /// Records a shape that never reaches this cache, for the trace's `uncached:` list. Nothing in `Sources/` calls it since
    /// `caretOffsets` joined the cache (`TS-F`); a system that shapes outside the cache still can.
    func traceBypass(_ entry: @autoclosure () -> String) {
        if ShapingTrace.active { trace.bypass(entry()) }
    }

    /// The key of a string's caret offsets: what `Shaper.caretOffsets` reads — the string, the font and
    /// `leftToRightWords` (it is one unwrapped line, so no width and no other option).
    private struct CaretKey: Hashable {
        var string: String
        var font: FontKey
        var leftToRightWords: Bool
    }

    /// Caret offsets by `(string, font)`, the same generation stamps and the same bounds as `storage` (`TS-F`).
    private var caretStorage = BoundedTable<CaretKey, [Double]>()

    /// Caret lookups answered from `caretStorage`, and computed by `Shaper.caretOffsets`. Counted apart from ``hits`` and
    /// ``misses`` so a pin on shaped lookups does not move when a text field reads its offsets.
    private(set) var caretHits = 0
    package private(set) var caretMisses = 0

    /// `Shaper.caretOffsets(_:font:)`, once per `(string, font)` while the string is in use (`TS-F`): a field reads its offsets
    /// in prepaint and again in paint, and a key stroke changes the string once, so the line is typeset once per stroke, not
    /// twice. The empty string is `[0]` without a lookup, a trace line or a typesetter.
    public func caretOffsets(_ string: String, font: ResolvedFont) -> [Double] {
        caretOffsets(string, font: font, leftToRightWords: false)
    }

    /// ``caretOffsets(_:font:)`` under `TextLayoutOptions.leftToRightWords` (ruling TE-BA), keyed on it too.
    func caretOffsets(_ string: String, font: ResolvedFont, leftToRightWords: Bool) -> [Double] {
        guard !string.isEmpty else { return [0] }
        registerFont(font)
        let key = CaretKey(string: string, font: font.key, leftToRightWords: leftToRightWords)
        if let idx = caretStorage.dict.index(forKey: key) {
            caretHits += 1
            if ShapingTrace.active { trace.hit() }
            caretStorage.dict.values[idx].generation = currentGeneration
            return caretStorage.dict.values[idx].value
        }
        caretMisses += 1
        if ShapingTrace.active {
            trace.miss(ShapingTrace.quoted(string) + "(caretOffsets " + ShapingTrace.describe(font.key) + ")")
        }
        let offsets = Shaper.caretOffsets(string, font: font, leftToRightWords: leftToRightWords)
        caretStorage.insert(key, offsets, generation: currentGeneration, cost: TextCacheBudget.weight(of: string))
        trimInFrame()
        return offsets
    }

    /// Entry count of the caret dictionary, for tests.
    package var caretStorageCount: Int { caretStorage.dict.count }

    /// The font last registered under each key, for ``font(for:)``.
    ///
    /// **Never swept, and the asymmetry with `storage` is deliberate, not a
    /// missing `sweep` call.** ``endFrame()`` sweeps that; this and `resolvedFonts` are plain dictionaries it never visits.
    ///
    /// - **Growth is one entry per distinct ``FontKey``, and no larger than
    ///   `resolvedFonts`.** Every font `Sources/` registers — through
    ///   `Text.requestLayout`, `Text.paint`, or `shaped` re-registering what
    ///   ``font(for:)`` returned — came out of ``resolveFont(family:size:)``,
    ///   and nothing in `Sources/` varies a request per frame (see
    ///   `resolvedFonts` for why no animation can).
    /// - **Sweeping it alone would release no font.** Every value here is also
    ///   held by `resolvedFonts`, so dropping an entry frees one dictionary
    ///   slot and the `CTFont` stays alive. The two move together or not at
    ///   all.
    /// - **`Text.requestLayout`'s measure closure is argued from it.** Its
    ///   `preconditionFailure` on a lookup miss rests on this dictionary never
    ///   losing an entry. Sweeping it means replacing that argument, in the
    ///   same change, with a generational one: a font registered this frame
    ///   is never stale.
    ///
    /// **A hit is not necessarily the font the caller registered, because
    /// `FontKey` does not identify shaping behaviour.** Its four components
    /// are read off the resolved `CTFont` and are not all of it:
    /// `FontResolver.resolve(family: nil, size: 13)` and
    /// `resolve(family: "System Font", size: 13)` produce equal keys, are not
    /// `CFEqual` (the first's descriptor carries CoreText's UI-usage
    /// attribute, the second's a font name), and shape Latin identically but
    /// Arabic, Devanagari, CJK and emoji to different widths. Under one key,
    /// the **last** ``registerFont(_:)`` wins here, and the **first**
    /// ``shaped(_:font:wrappingAt:)`` call for a string wins its entry in
    /// `storage`.
    /// `Text(s)` and `Text(s).font(family: "System Font", size: 13)` reach
    /// exactly those two requests; nothing in `Sources/` spells that name.
    /// Pinned wrong on purpose by
    /// `twoRequestsWithEqualFontKeysShareOneShapeThoughTheyShapeDifferently`.
    private var fonts: [FontKey: ResolvedFont] = [:]

    /// Cache observability, and the only way anything outside this file can
    /// see whether the cache is a cache — a ``shaped(_:font:wrappingAt:)``
    /// that never stores would leave every other behavioural test green while
    /// shaping on every single call. Pinned by `theCacheIsActuallyConsulted`.
    package private(set) var hits = 0
    package private(set) var misses = 0

    /// This frame's lookups for `METALUI_TRACE_SHAPING` (`TS-E`): written only while ``ShapingTrace/active``, written out and
    /// cleared by ``endFrame()``.
    private var trace = ShapingTrace.Recorder()

    /// Every call to ``shaped(_:font:wrappingAt:)``, hit or miss. `hits + misses`
    /// already gives this; it is named separately because the assertion that
    /// matters is the *lookup* count — a hit is not free at 604 ns.
    var lookups: Int { hits + misses }

    /// Entry count, for tests. `storage` stays private.
    package var storageCount: Int { storage.dict.count }

    /// Entry count of the styled dictionary, for tests.
    package var styledStorageCount: Int { styledStorage.dict.count }

    /// True for the duration of one frame's layout-and-paint construction —
    /// the same shape as `GlyphAtlas.isBuildingFrame` and
    /// `LayoutTree.isLayingOut`. Unlike the atlas, nothing here traps while
    /// this is true: a dictionary reclaims a removed entry's storage on the
    /// spot, so there is no "stranded pixels" hazard to guard against (see
    /// ``endFrame()``'s doc comment). The flag exists so `beginFrame()` can
    /// catch re-entrant calls the same way the atlas's does. Internal rather
    /// than `public`, unlike the atlas's: nothing outside this file reads it.
    private(set) var isBuildingFrame = false

    /// Advances by one on every ``beginFrame()``, starting at 1 for the first
    /// frame — the same convention as `GlyphAtlas.currentGeneration`, so 0
    /// stays a generation nothing was ever stamped with. Internal for the
    /// same reason as ``isBuildingFrame``.
    private(set) var currentGeneration = 0

    /// An entry survives being untouched for this many generations before
    /// ``endFrame()`` will consider it for eviction. A caller who resolves an
    /// entry's key from a slightly different frame than the one right before
    /// it — a windowed `List` re-touching a row it dropped one frame and
    /// picked back up the next, say — should not pay a re-shape for that
    /// alone; this grace is what keeps the sweep from being trigger-happy
    /// about it. `endFrame()`'s own comment records what it costs when this
    /// is too small: an entry evicted while still live re-shapes every frame
    /// forever, which is slower than never evicting at all.
    private static let staleAfterGenerations = 2

    /// The per-dictionary size `endFrame()`'s sweep triggers on — **a
    /// trigger, not a ceiling** (the ceiling is ``entryLimit``/``costLimit``, `TS-F`, applied after this sweep).
    /// `sweep(_:)` guards on `dict.count >
    /// sweepThreshold` and then removes only *stale* entries, so
    /// `count <= sweepThreshold` is not an invariant this type enforces: a
    /// workload whose live, every-frame-touched working set is itself over
    /// this number will settle above it and stay there, by design — the
    /// sweep can never remove something the current frame just touched (see
    /// ``endFrame()``), so it structurally cannot shrink a resident set that
    /// large. That is correct, not a bug: it is what keeps a small threshold
    /// from thrashing a workload whose real working set exceeds it, at the
    /// cost of re-shaping forever instead of caching. The actual invariant
    /// is narrower than "stays under N": *nothing older than
    /// `staleAfterGenerations` survives a frame in which the dictionary was
    /// over this threshold.*
    ///
    /// `storage` is swept against this number (and, until stage 9, the
    /// min-content memo was too, independently). The two font dictionaries,
    /// `fonts` and `resolvedFonts`, are not swept against it or anything
    /// else; `fonts`' doc comment says why.
    ///
    /// **Measured against `demoLikeRows(40)`, the test harness modelled on
    /// the demo's scroller — not against the demo itself, whose own list is
    /// longer and whose visible window is smaller — and under the legacy
    /// engine, whose `textMeasure` also filled the min-content memo; the
    /// figures below are that measurement's, not re-taken since stage 9.**
    ///
    /// Two different quantities, and confusing them is what this paragraph
    /// exists to stop. **Touched per steady-state frame: 64 `storage`
    /// entries and 16 `minContent` ones** — 16 being the windowed row count,
    /// not the data's 40. **Resident** (what actually sits in the
    /// dictionaries) is **207 and 40**, because the first frame builds every
    /// row — a `ScrollView`'s viewport extent is not known until its own
    /// `prepaint` has run once — and nothing ever evicts those entries at
    /// this threshold. 207 is 81% of 256, roughly 1.24x headroom, not the
    /// 3x the touched-per-frame figure alone would suggest.
    ///
    /// The touched figure is measured rather than counted, and the method is
    /// worth knowing because it is the only instrument here: set this
    /// constant to **1** so the sweep fires every frame, and read what the
    /// dictionaries settle to. An entry touched this frame can never be
    /// stale, so the resident set collapses to exactly what the last
    /// `staleAfterGenerations` frames touched — 64 and 16.
    ///
    /// 256 was still chosen over a value closer to 207: spec §6
    /// measured no cost difference between a 276-entry and a 733-entry
    /// cache, so there is room to be generous without chasing a speed
    /// target, and a threshold barely above one measurement is the kind of
    /// number that turns into thrashing the next time the demo changes.
    static let sweepThreshold = 256

    /// An empty cache.
    public convenience init() { self.init(entryLimit: TextCacheBudget.entries, costLimit: TextCacheBudget.cost) }

    /// A cache with its own budget, for a test that has to cross it without shaping thousands of strings.
    package init(entryLimit: Int, costLimit: Int) {
        precondition(entryLimit > 0 && costLimit > 0, "a cache bound is positive")
        self.entryLimit = entryLimit
        self.costLimit = costLimit
    }

    /// The most **stale** entries, and the most stale weight (`TextCacheBudget/weight(of:)`), that `storage`, `styledStorage`
    /// and `caretStorage` hold **together** after a frame (`TS-F`, record 411; `TS-G`, record 421): entries neither the current
    /// nor the previous frame touched. Over it, ``endFrame()`` evicts the least recently touched first across all three; the
    /// entries those two frames touched are the working set and stay however many there are. Inside a frame an eviction runs
    /// once the stale entries are a quarter over.
    let entryLimit: Int
    let costLimit: Int

    /// Entries evicted over the cache's life, by the sweep and the bound, for tests and probes.
    package private(set) var evictionCount = 0

    /// Entries, and weight, held across the three tables.
    package var heldEntryCount: Int { heldEntries }
    private var heldEntries: Int { storage.count + styledStorage.count + caretStorage.count }
    private var heldCost: Int { storage.cost + styledStorage.cost + caretStorage.cost }

    /// What the last finished frame touched, across the three tables: its distinct entries and their weight. The live set
    /// the budget is sized from; a scan, so for tests and probes.
    package func liveSet() -> (entries: Int, cost: Int) {
        let tables = [storage.live(in: currentGeneration), styledStorage.live(in: currentGeneration),
                      caretStorage.live(in: currentGeneration)]
        return (tables.reduce(0) { $0 + $1.entries }, tables.reduce(0) { $0 + $1.cost })
    }

    /// Makes `font` reachable by its ``FontKey`` from inside a later
    /// `MainActor.assumeIsolated` block, for a caller (Task 4's measure
    /// function) that can carry the `Sendable` key across a `@Sendable`
    /// closure but not the font itself.
    ///
    /// **Re-registering under an existing key replaces the stored font, and
    /// that is not always idempotent.** It was once documented as such, on the
    /// claim that `FontKey` identifies the resolved `CTFont` completely. It
    /// does not: two requests can resolve to fonts with equal keys that shape
    /// differently, and then the later registration displaces the earlier
    /// one. See `fonts` for the measured pair.
    public func registerFont(_ font: ResolvedFont) {
        fonts[font.key] = font
    }

    /// The font last registered under `key`, if any — which, when two requests
    /// share a key, may be the other request's font (see `fonts`).
    public func font(for key: FontKey) -> ResolvedFont? {
        fonts[key]
    }

    /// A font **request** — `Text`'s `(fontFamily, fontSize)` — as opposed to
    /// the resolved identity ``FontKey`` describes. `size` is compared and
    /// hashed by `bitPattern`, exactly as ``Key``'s `width` is, so the key is
    /// total and reflexive for every `Double`. For every size
    /// ``FontResolver/resolve(family:size:)`` admits (finite and positive)
    /// bit-pattern equality and `==` agree; the spelling is for totality, not
    /// for a case that reaches a stored entry — a NaN request misses, calls
    /// the resolver, and traps there before anything is stored.
    ///
    /// **Keyed on a family name, and that does not break ``FontKey``'s rule.**
    /// The rule is that nothing *downstream of resolution* — a glyph image, a
    /// shape, a metric — may be keyed on the requested name, because
    /// `CTFontCreateWithName` substitutes. This memo caches the resolution
    /// itself: its key is the resolver's own input, and what it hands back
    /// carries the resolved ``FontKey`` every other cache here keys on. Two
    /// requests that resolve to one face ("NoSuchFontXYZ" and "Helvetica")
    /// are two entries holding equal keys, which is correct for that pair:
    /// probed standalone, they shaped Latin, Arabic, Devanagari, CJK and emoji
    /// to identical widths. Equal keys are not equal behaviour for every pair;
    /// see `fonts`.
    ///
    /// Since ruling TE-C the request also carries the descriptor's weight
    /// (compared by `bitPattern` too), slope and design; the `(family, size)`
    /// spelling is the descriptor with none of them.
    private struct FontRequest: Hashable {
        var family: String?
        var size: Double
        var weight: Double?
        var italic: Bool
        var design: FontDesign

        init(_ descriptor: FontDescriptor) {
            family = descriptor.family
            size = descriptor.size
            weight = descriptor.weight
            italic = descriptor.italic
            design = descriptor.design
        }

        static func == (lhs: FontRequest, rhs: FontRequest) -> Bool {
            lhs.family == rhs.family && lhs.size.bitPattern == rhs.size.bitPattern
                && lhs.weight?.bitPattern == rhs.weight?.bitPattern && lhs.italic == rhs.italic
                && lhs.design == rhs.design
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(family)
            hasher.combine(size.bitPattern)
            hasher.combine(weight?.bitPattern)
            hasher.combine(italic)
            hasher.combine(design)
        }
    }

    /// ``resolveFont(family:size:)``'s memo.
    ///
    /// **Never swept, deliberately, and on the same footing as `fonts`.** It
    /// grows by one entry per distinct `(family, size)` request ever made on
    /// this window's cache, and by nothing else: no frame-varying input
    /// reaches either half of the key. `fontSize` is a stored property of
    /// `Text`, not a `Style` field, so no animation drives it, and nothing in
    /// `Sources/` computes a size or a family. `fonts` has the same growth
    /// shape — one entry per distinct resolved ``FontKey``, which is at most
    /// one per request — and is not swept either, so sweeping this memo alone
    /// would re-resolve fonts whose `CTFont` `fonts` still holds. The two
    /// belong together: **if font size becomes animatable (spec §8's hole) or
    /// `fonts` is ever swept, move both into ``endFrame()``'s sweep as
    /// `Entry`-wrapped dictionaries**, and rewrite `Text.requestLayout`'s
    /// guard argument, which relies on `fonts` never losing an entry.
    private var resolvedFonts: [FontRequest: ResolvedFont] = [:]

    /// Entry count of the registered-font map, for tests.
    package var registeredFontCount: Int { fonts.count }

    /// Entry count for the font memo, for tests.
    package var resolvedFontCount: Int { resolvedFonts.count }

    /// ``FontResolver/resolve(family:size:)``, memoized per request.
    ///
    /// **This is the per-frame entry point, and `FontResolver` is not.**
    /// `Text` resolves its font in `requestLayout` and again in `paint`;
    /// uncached, that is two `CTFont` creations per `Text` per frame, and
    /// CoreText does not memoize them. The memo lives here rather than on
    /// `FontResolver` because this type is already `@MainActor` and
    /// window-owned, and reachable from both phases as `pass.shapingCache`;
    /// making `FontResolver` `@MainActor` instead would isolate every
    /// nonisolated test that calls it. Pinned by
    /// `aWarmFrameReachesTheUncachedFontResolverZeroTimes` (a warm frame makes
    /// zero resolver calls, a cold one exactly one per distinct request) and
    /// `everyComponentOfTheFontRequestDiscriminates`.
    ///
    /// The lookup does not re-stamp or register anything: see `resolvedFonts`
    /// for why it is not swept, and `Text.requestLayout` for the one caller
    /// that also needs ``registerFont(_:)``.
    public func resolveFont(family: String?, size: Double) -> ResolvedFont {
        let request = FontRequest(FontDescriptor(family: family, size: size))
        if let font = resolvedFonts[request] { return font }
        let font = FontResolver.resolve(family: family, size: size)
        resolvedFonts[request] = font
        return font
    }

    /// ``FontResolver/resolve(_:)``, memoized per request (ruling TE-C item
    /// 1) in the same never-swept memo as ``resolveFont(family:size:)``, whose
    /// entries are this function's with no weight, slope or design.
    public func resolveFont(_ descriptor: FontDescriptor) -> ResolvedFont {
        let request = FontRequest(descriptor)
        if let font = resolvedFonts[request] { return font }
        let font = FontResolver.resolve(descriptor)
        resolvedFonts[request] = font
        return font
    }

    /// Shapes `string` in `font` at `width`, consulting the cache first.
    ///
    /// Registers `font` under its key as a side effect (see
    /// ``registerFont(_:)``), so a caller that always shapes through this
    /// method never needs to call it separately — only a caller that must
    /// look a font up *before* it has one to shape with (Task 4, across the
    /// isolation boundary) does.
    public func shaped(_ string: String, font: ResolvedFont, wrappingAt width: Double?) -> ShapedText {
        shaped(string, font: font, wrappingAt: width, options: TextLayoutOptions())
    }

    /// ``shaped(_:font:wrappingAt:)`` under a line limit, truncation mode and
    /// alignment (ruling TE-C item 3), keyed on them too.
    public func shaped(_ string: String, font: ResolvedFont, wrappingAt width: Double?,
                       options: TextLayoutOptions) -> ShapedText {
        registerFont(font)

        let key = Key(string: string, font: font.key, width: width, options: options)
        // `index(forKey:)` plus an in-place `values[idx]` edit, rather than
        // reading the entry out and writing a whole new one back — measured,
        // the read-then-reassign form costs an extra ~0.11ms of a 4.5ms
        // frame from the second hash lookup and the copy. `index(forKey:)`
        // hashes once; `values[idx]` addresses the bucket directly for both
        // the re-stamp and the read below.
        if let idx = storage.dict.index(forKey: key) {
            hits += 1
            if ShapingTrace.active { trace.hit() }
            storage.dict.values[idx].generation = currentGeneration
            return storage.dict.values[idx].value
        }

        misses += 1
        if ShapingTrace.active { trace.miss(ShapingTrace.entry(string, font: font.key, width: width, options: options)) }
        // `leftToRightWords` over a string it does not change is the option off (`TE-BA`): the same code, so the same
        // cost. The key keeps it, the scan is the miss's alone.
        var effective = options
        if effective.leftToRightWords, !LeftToRightWords.applies(to: string) { effective.leftToRightWords = false }
        let result = effective == TextLayoutOptions() ? Shaper.shape(string, font: font, wrappingAt: width)
            : Shaper.shape(string, font: font, wrappingAt: width, options: effective)
        storage.insert(key, result, generation: currentGeneration, cost: TextCacheBudget.weight(of: string))
        trimInFrame()
        return result
    }

    /// `text` (`fonts` one resolved face per run) at `width` under `options`,
    /// consulting the styled cache first (ruling RT-F item 5). Registers every
    /// font, as ``shaped(_:font:wrappingAt:options:)`` does.
    func styled(_ text: StyledText, fonts: [ResolvedFont], wrappingAt width: Double?,
                options: TextLayoutOptions) -> StyledShapedText {
        for font in fonts { registerFont(font) }
        let key = StyledKey(text: text, width: width, options: options)
        if let idx = styledStorage.dict.index(forKey: key) {
            hits += 1
            if ShapingTrace.active { trace.hit() }
            styledStorage.dict.values[idx].generation = currentGeneration
            return styledStorage.dict.values[idx].value
        }
        misses += 1
        if ShapingTrace.active { trace.miss(ShapingTrace.entry(text, width: width, options: options)) }
        let result = StyledShaper.shape(text, fonts: fonts, wrappingAt: width, options: options)
        styledStorage.insert(key, result, generation: currentGeneration, cost: TextCacheBudget.weight(of: text.string))
        trimInFrame()
        return result
    }

    /// Begins one frame's worth of shaping. Every ``shaped(_:font:wrappingAt:)``
    /// call made before the matching
    /// ``endFrame()`` stamps its entry with the generation this call
    /// establishes — the same contract as `GlyphAtlas.beginFrame()`.
    ///
    /// Brackets **layout and paint both**, unlike the atlas's bracket, which
    /// wraps only paint. A `Text`'s measurement shapes during layout
    /// (`proposalTextMeasurement`) and `Text.paint` shapes again at the box's final rounded width — both
    /// touches belong to the same frame, and `endFrame()`'s sweep must see
    /// both as live. `Frame.render` calls this before `requestLayout` runs
    /// and this type's `endFrame()` after `paint` returns, for that reason.
    public func beginFrame() {
        precondition(!isBuildingFrame, "beginFrame called while a frame is already being built")
        isBuildingFrame = true
        currentGeneration += 1
    }

    /// Ends the frame ``beginFrame()`` began, then sweeps the shape
    /// dictionary, `storage`. The two font dictionaries,
    /// `fonts` and `resolvedFonts`, are deliberately left alone — see `fonts`.
    ///
    /// **Only evicts when a dictionary is over ``sweepThreshold``, and only
    /// entries untouched for ``staleAfterGenerations``.** An entry this
    /// frame touched has `generation == currentGeneration`, which is never
    /// stale, so this can never drop something the frame just built —
    /// unlike `GlyphAtlas.evictUnusedSince(_:)`, which traps if called mid-
    /// frame for exactly that hazard, nothing here needs to trap: eviction
    /// only ever runs between frames, from this one call site.
    ///
    /// **A dictionary reclaims a removed entry's storage immediately.** That
    /// is what makes this safe where the atlas's `evictUnusedSince(_:)` is
    /// not: the atlas's shelf packer never revisits a closed shelf, so
    /// freeing a `GlyphKey` there strands its pixels and the next request
    /// for it packs a *second* copy further down — calling it every frame
    /// would make the atlas fill faster, which is why it has zero
    /// production callers. `Dictionary.removeValue` has no such reclaim
    /// problem: the slot is simply free, and a later re-touch is an ordinary
    /// cache miss followed by an ordinary insert.
    public func endFrame() {
        precondition(isBuildingFrame, "endFrame called without a matching beginFrame")
        isBuildingFrame = false
        if ShapingTrace.active { trace.finish(frame: currentGeneration, system: "coretext") }
        let before = heldEntries
        sweep(&storage)
        sweep(&styledStorage)
        sweep(&caretStorage)
        evictionCount += before - heldEntries
        bound()
        armedEntries = 0
        armedCost = 0
    }

    /// Ends a frame that is built again (`GL-K`): closes the bracket and gives the generation back, with no sweep and no trace line. An entry the
    /// abandoned frame touched keeps its stamp, which the redo's own generation equals, so it is kept as long as the redo's touches keep it.
    /// Without this a redo advanced the epoch twice, and an entry last used the frame before could be swept one frame early.
    public func abandonFrame() {
        precondition(isBuildingFrame, "abandonFrame called without a matching beginFrame")
        isBuildingFrame = false
        currentGeneration -= 1
        armedEntries = 0   // as `endFrame()`: the redo's frame arms its own in-frame trims
        armedCost = 0
    }

    /// Runs an eviction inside a frame once the stale entries of the three tables together are a quarter over their budget: a
    /// frame that misses ten thousand distinct strings is the working set and is kept, but a frame that pushes old entries
    /// out past the budget does not hold them until it ends. A scan finds the stale entries, so after one that evicts nothing
    /// the next waits for a quarter-budget more inserts: a large working set costs one scan per quarter-budget of misses.
    private func trimInFrame() {
        guard heldEntries > max(TextCacheBudget.inFrameLimit(entryLimit), armedEntries)
                || heldCost > max(TextCacheBudget.inFrameLimit(costLimit), armedCost) else { return }
        bound()
        armedEntries = heldEntries + entryLimit / 4
        armedCost = heldCost + costLimit / 4
    }

    private var armedEntries = 0
    private var armedCost = 0

    /// Evicts the least recently touched **stale** entries of the three tables, oldest generation first, until the stale ones
    /// are within the budget. Entries the current or the previous frame touched are the working set and are never evicted
    /// (`TS-G`): bounding them is what made a window with several large views re-shape every frame (record 421).
    private func bound() {
        let before = heldEntries
        defer { evictionCount += before - heldEntries }
        let protectedFrom = currentGeneration - 1
        var stamps: [(generation: Int, cost: Int)] = []
        storage.appendStaleStamps(to: &stamps, before: protectedFrom)
        styledStorage.appendStaleStamps(to: &stamps, before: protectedFrom)
        caretStorage.appendStaleStamps(to: &stamps, before: protectedFrom)
        guard let cut = TextCacheBudget.cut(&stamps, entries: entryLimit, cost: costLimit) else { return }
        let share = TextCacheBudget.shares(of: cut.allowance, among: [storage.count(inGeneration: cut.generation),
                                                                      styledStorage.count(inGeneration: cut.generation),
                                                                      caretStorage.count(inGeneration: cut.generation)])
        storage.evict(olderThan: cut.generation, andUpTo: share[0])
        styledStorage.evict(olderThan: cut.generation, andUpTo: share[1])
        caretStorage.evict(olderThan: cut.generation, andUpTo: share[2])
    }

    private func sweep<K: Hashable, V>(_ table: inout BoundedTable<K, V>) {
        guard table.count > Self.sweepThreshold else { return }
        table.removeOlder(than: currentGeneration - Self.staleAfterGenerations)
    }
}
