import MetalUICore

/// The PAINT-side colour helper: `animated(_:_:for:pass:)`'s sibling, for the
/// one thing that helper structurally cannot do. M4 spec 3
/// (`docs/superpowers/specs/2026-09-03-animation-design.md`) §4's third rule.
///
/// ## Why colour is a different phase, not a shortcut
///
/// Spec §4 requires two `ColorToken`s to interpolate **through their
/// theme-resolved `Hsla`, re-resolved every frame**, and only `PaintPass` has a
/// theme — `PaintPass.theme`'s own doc says it is deliberately absent from
/// `LayoutPass` and `PrepaintPass`, because layout contributes `Style`, which
/// has no colour field at all. `AnimatedStyle.swift` runs in `LayoutPass`. So
/// spec §5's "one choke point" premise is wrong twice over: on site count
/// (four registering sites, not one — Task 4) and on phase count (two, not
/// one — this file).
///
/// ## ONE value is animated, not three fields, and that is the decomposition
///
/// `animatedBackground(_:for:pass:)` — which `Box.paint`, `Stack.paint` and
/// `Text.paint` all call — selects among `focusBackground` / `hoverBackground` /
/// `background` by pointer and focus state before anything is drawn — a
/// left-to-right `??` chain. **This helper animates the resolved RESULT of that
/// chain**, which is a deliberate departure from spec §4's own field list, for
/// two reasons:
///
/// - **hover and focus fades come out free.** CLAUDE.md records a human being
///   unable to read the current static token swap as an affordance at all ("a
///   judgement about two dark greys"); a fade is what makes it legible, and
///   nothing extra had to be built for it.
/// - **animating the three fields separately would interpolate values that are
///   not on screen.** Only one of the three is ever being drawn.
///
/// `hoverAndFocusFadeThroughTheSameEffectiveColourPath` (`AnimationTests.swift`)
/// is what pins the consequence rather than assuming it — it drives a real
/// `Box.paint` through `Frame.render` precisely because the `??` chain is
/// resolved inside the element's paint call and a test resolving the effective
/// token itself would be blind to a mutation there.
/// `everyBackgroundPaintingSiteFadesItsResolvedHoverAndFocusColour`
/// (`BackgroundChainTests.swift`) extends that to `Stack` and `Text`.
///
/// ## The interpolation space: RGB, and it was MEASURED
///
/// Ruling O left this open and it is closed here. `Hsla.h` is normalised
/// `0..<1`, so a naive per-component lerp from `h = 0.95` to `h = 0.05` travels
/// **backwards through 0.5** — a rainbow sweep through cyan and yellow between
/// two neighbouring reds — and "shortest arc" only moves the problem, still
/// sweeping unrelated hues for any pair more than a sixth of the wheel apart,
/// which is most pairs a theme holds.
///
/// **Two throwaway probes outside the repo, each with a positive control whose
/// answer was known in advance** (black → white must read an achromatic grey
/// strictly between the endpoints — the first run of the CoreAnimation probe
/// FAILED that control, reading `from` exactly, and was fixed rather than
/// believed):
///
/// | probe | blue → orange midpoint | RGB prediction | hue prediction |
/// |---|---|---|---|
/// | SwiftUI, via `Color.Resolved.animatableData` | `(0.4893, 0.5107, 0.7078)` | distance `0.2799` | distance `0.7229` |
/// | CoreAnimation, presentation layer, end-to-end | `(0.5005, 0.3238, 0.4995)` | distance `0.0007` | — |
///
/// **Both say RGB; neither says hue.** So there is no arc, no wrap-around, and
/// no shortest-arc rule to get wrong. The `s = 0.10` assertion in
/// `aBackgroundTokenChangedUnderATransactionReadsAMidFlightColour` is that
/// finding pinned: an RGB midpoint of two saturated colours desaturates toward
/// grey, where every hue-space answer stays saturated.
///
/// **The two probes DISAGREE on the encoding, and this file takes
/// CoreAnimation's.** CoreAnimation lerps in gamma-encoded sRGB exactly;
/// SwiftUI lerps in the cube root of linear light (measured at four fractions —
/// black → white reads sRGB `0.1315 / 0.3886 / 0.6813` at `t = 0.25 / 0.5 /
/// 0.75`, matching `srgbEncode(t³)` to four decimals and not matching `t`).
/// `Rgba` already **is** gamma-encoded sRGB, it is the space the compositor
/// blends in (design spec §7.8, CLAUDE.md's `bgra8Unorm`-never-`_sRGB`
/// constraint), and adopting SwiftUI's would introduce the only linearization
/// in the repo. **The cost of being wrong is stated rather than hidden:** a
/// fade's midpoint sits at sRGB `0.5` where SwiftUI's sits at `0.389` — same
/// endpoints, same hue, different pacing. Adopting SwiftUI's is a change to
/// `lerpComponents` below and nothing else.
///
/// ## What this file deliberately did NOT copy from `AnimatedStyle.swift`
///
/// That file's `inFlight` dictionary, its three fast-path gates and its whole
/// `caseTag` decompose/recompose layer exist because it animates **28 fields of
/// two structs**, of two enum types whose cases must not interpolate across
/// each other. This animates **one value**. So there is no dictionary (one
/// optional `ColorAnimation`), no per-field key strings, and no `caseTag`
/// space — `ColorToken` is the only discrete thing here and it is compared
/// natively. What IS copied, because it is about `StateTable` rather than about
/// fields: `peek` before writing, `withState` and never `write` (ruling H), and
/// ruling P's `mark`-when-there-is-nothing-to-write.
@MainActor
func animColorRetentionSlot(for id: GlobalElementID) -> GlobalElementID {
    .child(of: id, at: 0, name: ElementID("$anim-color"))
}

/// One element's whole `$anim-color` slot.
///
/// `token` is the BASELINE — the effective `ColorToken` this element's last
/// frame declared, kept whether or not anything is animating. **It is a token
/// and not a resolved colour, and that is the load-bearing choice in this
/// file**: it is what lets a *theme* change be told apart from a *declaration*
/// change. A theme swap moves `theme[token]` without moving `token`, so it
/// re-resolves the running animation's endpoints instead of being mistaken for
/// a new transition and snapping — which is spec §4 rule 3's "continuous result
/// rather than a jump", and spec §11's risk row naming cached resolved colours
/// as the optimisation that breaks it.
///
/// **The SETTLED half of that comparison was itself unpinned until fix round 1**
/// (review finding M-5): storing the resolved `Hsla` beside the token and
/// comparing against it instead reddened **0 of 849**, and is not equivalent —
/// a theme swap changes what an unchanged token resolves to, so with any
/// transaction in flight a colour-keyed baseline starts a fade on an element
/// nobody re-declared and holds the display link awake for its whole duration.
/// Right pixels, wasted frames, no diagnostic.
/// `aThemeSwapAloneNeverStartsAFadeOnASettledElement` is the pin; the
/// MID-flight half was already pinned by
/// `aThemeChangeMidFlightMovesBothOfTheAnimationsEndpoints`' `to` arm.
///
/// **Measured cost, because ruling U made this a live question rather than a
/// theoretical one: `MemoryLayout<AnimatedColorState>.stride` is 120 bytes**,
/// of which 112 is the `Optional<ColorAnimation>` — stored inline, so a
/// SETTLED element pays for the whole animation record it is not using.
/// (`AnimatedElementState`, the `$anim` slot, is 248 for comparison — **320**
/// re-measured 2026-09-30, plan task 13 lane 2, when 120 and 112 here were
/// re-taken unchanged.) Only
/// elements that declare a background pay it at all, which is why the `nil`
/// token early-returns before touching the table. **Reducing the settled cost
/// to ~2 bytes is a real follow-on and is deliberately not done here**: it
/// means either boxing `ColorAnimation` in a class (an allocation per
/// animating element, better settled and worse in flight) or splitting the
/// live animation into a second slot written only while one runs. Neither is
/// this task's, and 120 bytes per backgrounded element is three orders of
/// magnitude below the 7.5 KB ruling U existed to remove.
///
/// **Keyed on the declared `Color` since the colour work** (ruling `CR-H`
/// item 3): `color` was a `ColorToken`. A theme swap or a scheme change moves
/// what an unchanged `Color` resolves to without moving the `Color`, so it
/// re-resolves and never starts a fade. Stride re-measured at the branch
/// check (record §75 §11): `AnimatedColorState` **160** (was 120),
/// `Optional<ColorAnimation>` **136** (was 112), `Color` 24 — the 120/112
/// figures above are the token-era ones.
struct AnimatedColorState: Equatable {
    var color: Color
    var inFlight: ColorAnimation?
}

/// One live colour transition.
///
/// **The two ends are asymmetric on purpose.** `toToken` is a token, so the
/// destination re-resolves against every frame's own theme. `from` is a token
/// *when it can be* — the ordinary case, a transition that began from a
/// declared baseline, where spec §4's "re-resolves **both** ends" is honoured
/// exactly — and a fixed `Rgba` when it cannot be: an interruption re-targets
/// from wherever the colour currently IS (spec §7), and a mid-interpolation
/// position is not any token. That exception is the whole of this file's
/// narrowing of spec §4 rule 3.
///
/// **This paragraph claimed both halves of that narrowing were pinned by
/// `aThemeChangeMidFlightMovesBothOfTheAnimationsEndpoints`' two arms, and they
/// were not** — both of that test's arms drive an UN-interrupted fade, so they
/// pin the token/token case and say nothing about the narrowed one. Measured
/// before the sentence was rewritten rather than after: with an interruption in
/// front of it, re-theming the token the fade originally came from left the
/// answer **bit-identical** at `0.735507 / 0.575 / 0.50`, while the identical
/// swap moved an un-interrupted control. So the narrowing was live, correct,
/// documented — and invisible to all 851 tests. The accurate statement, and
/// what each test actually covers:
///
/// - **token/token, both ends re-resolving** —
///   `aThemeChangeMidFlightMovesBothOfTheAnimationsEndpoints`, two arms.
/// - **`from` frozen after an interruption, `to` still re-resolving** —
///   `anInterruptedFadeFreezesItsFromEndAgainstALaterThemeSwap`, whose
///   un-interrupted control is what stops "it did not move" being satisfied by
///   a helper that re-resolves nothing at all.
///
/// **The re-target itself was completely unguarded when this shipped, and that
/// was found by mutation rather than by reading** (review finding I-1). Swapping
/// `from: .fixed(current.value)` for `from: running.from` AND
/// `velocity: current.velocity` for `.zero` reddened **0 of 849** — so
/// `ColorEnd.fixed`, every non-`.zero` path through `RgbaVelocity`, and the
/// sibling no-transaction snap were all declared-but-unverified, which is
/// CLAUDE.md's inert-table shape arriving inside the file that argues hardest
/// against it. `interruptingAColourFadeReTargetsFromItsCurrentValueAndVelocity`
/// closes it in three arms, because the two halves need different curve models
/// to be visible at all: a DURATION curve ignores `initialVelocity` by design,
/// so only a SPRING interrupt can ever see `velocity: .zero`.
///
/// **`to` is the declared `Color`** (ruling `CR-H` item 3; it was `toToken`):
/// a token, dynamic or palette end re-resolves every frame, a literal end
/// resolves to itself.
struct ColorAnimation: Equatable {
    var from: ColorEnd
    var to: Color
    var startTime: Double
    var animation: Animation
    var velocity: RgbaVelocity
}

enum ColorEnd: Equatable {
    /// A declared colour, re-resolved against every frame's context.
    case declared(Color)
    case fixed(Rgba)

    func resolve(in context: ColorContext) -> Rgba {
        switch self {
        case let .declared(color): return context.resolve(color).toRgba()
        case let .fixed(color): return color
        }
    }
}

/// Per-component momentum, carried across frames so a spring interrupted
/// mid-flight re-targets with the velocity it actually has (spec §7). Four
/// `Double`s rather than a `Double`, because four components animate
/// independently and a shared scalar would couple them.
struct RgbaVelocity: Equatable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    static let zero = RgbaVelocity(r: 0, g: 0, b: 0, a: 0)
}

/// The animated background for `id` — the ONE entry point every element that
/// fills its own background calls: `Box.paint`, `Stack.paint` and `Text.paint`.
/// `Column`, `Row` and `List` forward paint to a wrapped `Box` and reach it
/// through that.
///
/// **The pointer and keyboard states are consulted here and in no element's
/// `paint`.** `??` chains left to right, so a declared `focusBackground` wins
/// over a declared `hoverBackground` and both win over the plain one; an
/// element that declares neither takes the same single branch it always did,
/// and an element that declares one but is neither hovered nor focused falls
/// through to `background` rather than painting nothing. Both queries are keyed
/// on the element's own `GlobalElementID` — `registerHandlers` returns no
/// `HitboxID` for a conformer to keep, so the element-keyed `isHovered`
/// overload is the only one a conformer can reach. See `PaintPass.isHovered(_:)`'s
/// two overloads and `Frame.hoveredElement`.
///
/// **One helper rather than the chain written at each site, because the chain
/// was written at one site.** It lived in `Box.paint` alone while `Stack.paint`
/// and `Text.paint` passed `decoration.background` straight to
/// `animatedColor(_:for:pass:)`, so `hoverBackground(_:)` and
/// `focusBackground(_:)` — declared on `extension StyledElement` — compiled on
/// both and painted nothing. The RESOLVED token goes to `animatedColor`, never
/// the three fields separately (this file's top doc). Pinned per site by
/// `everyBackgroundPaintingSiteHonoursHoverAndFocus` and
/// `everyBackgroundPaintingSiteFadesItsResolvedHoverAndFocusColour`
/// (`BackgroundChainTests.swift`), whose arms are genuinely hovered and focused
/// through a real `Window`; `everyBackgroundPaintingSiteAnimatesItsColour`'s
/// arms declare neither and cannot see the chain.
@MainActor
func animatedBackground(_ decoration: Decoration, for id: GlobalElementID,
                        pass: inout PaintPass) -> Hsla? {
    animatedResolvedBackground(decoration, for: id, pass: &pass)?.color
}

/// `animatedBackground`, with **the slot that won** beside the colour (plan
/// task 7, stage 11, `LR-FW` as amended by `LR-GA` item 1) — what
/// `paintDecoration` reads to decide whether the fill escapes the element's
/// opacity scope. One resolution, not a second copy of the precedence:
/// `animatedBackground` is this with the slot dropped.
@MainActor
func animatedResolvedBackground(_ decoration: Decoration, for id: GlobalElementID,
                                pass: inout PaintPass) -> (color: Hsla, slot: PointerStateSlot)? {
    // A `nil` token would return from `animatedColor` without touching the
    // state table; returning here first is the same answer.
    guard let effective = resolvedForPointerState(decoration.focusBackground,
                                                  decoration.hoverBackground,
                                                  decoration.background, for: id, pass: pass),
          let color = animatedColor(effective.value, for: id, pass: &pass)
    else { return nil }
    return (color, effective.slot)
}

/// Which of an element's three pointer-state slots a resolution chose (plan
/// task 7, stage 11): the fill's or the border's winning slot, whose
/// `Decoration.escapesOpacity` member decides whether that emission sits inside
/// the element's opacity scope.
enum PointerStateSlot: Sendable {
    case plain, hover, focus

    /// The `escapesOpacity` member for this slot's fill.
    var fill: Decoration.OpacityEscapes {
        switch self {
        case .plain: .plainFill
        case .hover: .hoverFill
        case .focus: .focusFill
        }
    }

    /// The `escapesOpacity` member for this slot's border.
    var border: Decoration.OpacityEscapes {
        switch self {
        case .plain: .plainBorder
        case .hover: .hoverBorder
        case .focus: .focusBorder
        }
    }
}

/// The `focus ?? hover ?? plain` selection, **extracted so two chains cannot
/// disagree about precedence** (`OM-L`).
///
/// It was written out inside `animatedBackground` above and nowhere else until
/// `Decoration` gained `border`/`hoverBorder`/`focusBorder`. Two copies of a
/// `??` chain is exactly the shape that produced this file's own worst bug —
/// the chain living in `Box.paint` alone while `Stack` and `Text` passed
/// `decoration.background` straight through, so both modifiers compiled on them
/// and painted nothing. `focusOutranksHoverWhenAnElementIsBoth` and
/// `aFocusRingOutranksAHoverBorderAndABorder` are the two pins, one per chain.
///
/// **`pass` is not `inout`.** `isFocused` and `isHovered` are both non-mutating
/// reads of `Frame`; taking it `inout` would claim a write this makes no use of.
///
/// Since stage 11 it forwards to `resolvedForPointerState`, the one copy of the
/// precedence, which also names the slot that won.
@MainActor
func effectiveForPointerState<T>(_ focused: T?, _ hovered: T?, _ plain: T?,
                                 for id: GlobalElementID, pass: PaintPass) -> T? {
    resolvedForPointerState(focused, hovered, plain, for: id, pass: pass)?.value
}

/// `focus ?? hover ?? plain`, returning the value **and the slot it came from**
/// — the one implementation of the precedence (`OM-L`); every chain reads it
/// through here or through `effectiveForPointerState`.
@MainActor
func resolvedForPointerState<T>(_ focused: T?, _ hovered: T?, _ plain: T?,
                                for id: GlobalElementID,
                                pass: PaintPass) -> (value: T, slot: PointerStateSlot)? {
    if pass.isFocused(id), let focused { return (focused, .focus) }
    if let hovered, pass.isHovered(id) { return (hovered, .hover) }   // `RK-AR`: asked only where a hover value is declared
    if let plain { return (plain, .plain) }
    return nil
}

/// The border to draw for `id`, resolved through the **same** precedence and the
/// **same** selection helper the three background fields use (`OM-L`).
///
/// Returns the theme-resolved colour and the declared widths, or `nil` when no
/// border resolves — in which case `paintDecoration` emits no border rect at
/// all, which is what keeps a background-only element at exactly one rect.
///
/// **Animated since plan task 13** (`AN-AA` as amended by `AN-AH` item 3): the
/// RESOLVED token (the pointer/focus winner, so a hover border fades) runs
/// `animatedColor`'s recipe on a track in the window's **`AnimationStore`**,
/// keyed by `borderColourStoreKey(for:)` — not on an eighth `StateTable` slot
/// and not under `$anim-color`, whose baseline a border change would otherwise
/// retarget (`aBorderFadeDoesNotRetargetTheBackgroundFade`). No `StateTable`
/// entry is minted (`theBorderColourTrackMintsNoStateTableEntry`), so the
/// reserved names stay seven. The store's one-frame drop applies: a paint
/// skipped for a frame loses the track, and the next change from there snaps.
/// The widths interpolate in layout (`animated(_:_:for:pass:)`).
/// `thePaintOnlyDecorationFieldsAnimateAndClipSnaps` pins it (renamed from
/// `theNewPaintOnlyDecorationFieldsSnapRatherThanAnimate`, which pinned the
/// deferral).
///
/// **Returns the winning slot too** (stage 11, `LR-FW`), for `paintDecoration`'s
/// opacity escape.
@MainActor
func resolvedBorder(_ decoration: Decoration, for id: GlobalElementID,
                    pass: PaintPass) -> (color: Hsla, widths: Edges<Pixels>, slot: PointerStateSlot)? {
    guard let resolved = resolvedForPointerState(decoration.focusBorder, decoration.hoverBorder,
                                                 decoration.border, for: id, pass: pass)
    else { return nil }
    let color = storedAnimatedColor(resolved.value.color, at: borderColourStoreKey(for: id), pass: pass)
    return (color, resolved.value.widths, resolved.slot)
}

/// **The one paint-side entry point for everything a `Decoration` draws or
/// scopes** — background, border, opacity and clip — wrapped around this
/// element's `content()` (`OM-P`, `OM-V`).
///
/// Its callers are `Box.paint`, `Stack.paint`, `Text.paint`, `TextField` and
/// `TextEditor`'s paint, and the unified `ModifiedContent`'s legacy layer
/// (`ModifierLayer._paint`, reached per layer from `paintLayer`; stage 11,
/// `LR-FV`). A site that called `pass.fill`
/// itself would be silently unbordered, unfaded and unclipped with no
/// diagnostic — the failure `everyBackgroundPaintingSiteHonoursHoverAndFocus`
/// was written for, one field over.
///
/// **TWO per-site guards, because the call has two halves** (`OM-AI`).
/// `everyDecorationPaintingSiteDrawsItsBorder` sees whether a site calls this at
/// all. `everyDecorationScopingSiteContainsItsOwnContent` sees whether the
/// site's own content is inside the `content()` closure — a site that calls this
/// with an EMPTY closure and paints its children afterwards satisfies the first
/// guard completely while leaving those children unfaded, unclipped and drawn
/// over the border. That mutation was applied at `Stack.paint` and `Text.paint`
/// and the whole suite stayed green until the second guard existed.
///
/// **The order, and each step's reason:**
///
/// 1. `pass.opacity(decoration.opacity)` around **everything below**, this
///    element's own fill and border included (`OM-N`) — **except** a fill or a
///    border whose winning slot was written after the opacity
///    (`Decoration.escapesOpacity`; plan task 7, stage 11, `LR-FW` as amended by
///    `LR-GA` items 1–2, probe `swiftui-border-clip-paint` G4/H2): that fill is
///    emitted just before the scope opens, that border just after it closes, so
///    **emission order is unchanged** and only the escaped emission's alpha
///    differs. A hover or focus change that moves the winning slot across the
///    scope snaps that emission's alpha (its colour still interpolates). Opened only when the
///    value is below 1, so an ordinary element pushes nothing — and so an
///    out-of-range value that somehow escaped `Decoration.setOpacity` would
///    never reach `PaintPass.opacity`'s own precondition, which is why
///    `anOpacityAboveOneTraps` uses a value **above** 1 rather than a negative
///    one (`OM-Y`).
/// 2. The **background rect, before the children**, and not at all when no
///    background resolves. Emission order is paint order (`Scene.finalize()`
///    sorts stably at equal `order`), so a fill emitted after its children would
///    paint over them — `aContainerPaintsItsBackgroundBeneathItsChildren`.
/// 3. `content()`, inside `pass.clipped(…)` when `clipsContent` or a `clipShape`
///    names a clip (`Decoration.clipRegion(in:)`).
/// 4. The **border rect, after the children** (`OM-V`). SwiftUI's `.border` is
///    an overlay (probe `swiftui-border-clip-paint` arm B3: a child filling the
///    whole box does not hide it), and MetalUI's children live inside the same
///    box the border is drawn inside. One emission before them would be covered
///    by any filling child — a `Text` with a background, a `Row` stretched by
///    EP-8 — which would make the **focus ring invisible on the exact call it
///    exists for**.
///
/// **Cost**: an undecorated element still emits nothing, a background-only one
/// still emits exactly one rect (the whole of the demo), a bordered one costs
/// two. `anElementWithNeitherABackgroundNorABorderEmitsNoRect` and
/// `aBackgroundOnlyElementStillEmitsExactlyOneRect` are the bounds.
/// **A method on `PaintPass`, not a free function taking `inout PaintPass`, and
/// that is a requirement rather than a style choice.** The caller's `content()`
/// closure has to be free to write `pass` — every one of the four sites calls
/// `content.paintGroup(…, pass: &pass)` inside it. A free function holding
/// `inout PaintPass` keeps an exclusive access open for the whole call, so the
/// closure's write is an overlapping access and the compiler rejects it
/// (measured: four `#ExclusivityViolation` errors, one per site). A
/// **non-mutating method** takes `self` as a borrow instead, which is exactly
/// what `pass.clipped(to:offsetBy:) { … pass … }` has always relied on.
/// `PaintPass`'s only stored property is `let frame: Frame`, so `self` is a
/// handle and the borrow costs nothing.
extension PaintPass {
    func paintDecoration(_ decoration: Decoration, in bounds: Bounds<Pixels>,
                         for id: GlobalElementID, growing node: LayoutNodeID? = nil, content: () -> Void) {
        // Drag and drop's snapshot (`DN-J`, `DN-X` item 2): one push here, for
        // every `StyledElement` site — nothing without an open session.
        capturingDragSnapshot(for: id) {
            // The element's own render effects wrap its background, content and
            // border (ruling `GX-H`; divergence 108), inside the drag capture so
            // a preview carries the transform (`GX-G`).
            withRenderEffects(decoration.renderEffects, bounds: bounds, id: id) {
                paintDecorationUncaptured(decoration, in: bounds, for: id, growing: node, content: content)
            }
        }
    }

    /// `paintDecoration`'s body, outside the drag-snapshot capture.
    private func paintDecorationUncaptured(_ decoration: Decoration, in layerBounds: Bounds<Pixels>,
                                           for id: GlobalElementID, growing node: LayoutNodeID?,
                                           content paintContent: () -> Void) {
        // `UK-H`: a `Box` or `Stack` whose own square plain fill (a colour, gradient or material; no corner radius,
        // border, clip, glass, or hover or focus fill) touches a safe edge paints it under the bars, as SwiftUI's
        // `background(_:)` does. Only the elements that pass `growing` ask, and a desktop frame (no table) takes the old
        // path before anything is computed.
        var bounds = layerBounds
        if let node, frame.tree.safeAreaTable != nil, decoration.growsUnderBars,
           decoration.clipRegion(in: layerBounds).map({ _ in false }) ?? true {
            bounds = frame.grownForSafeArea(layerBounds, node: node)
        }
        // A removal ghost anchored at this element is the first thing drawn in its content, above its own fill and
        // below its children (`XF-F`); every `StyledElement` site reaches it here.
        func content() {
            if frame.hasGhostAnchors { frame.paintAnchoredGhosts(at: id) }
            paintContent()
        }
        // Both resolutions happen before any emission, so the two chains see the
        // same pointer and focus state even though only one of them touches the
        // state table. `resolving` is a copy for `animatedBackground`'s `inout`
        // parameter: `PaintPass` is one `let frame: Frame`, so a copy is the
        // same pass, and `animatedColor`'s signature is what fifty test call
        // sites are written against.
        var resolving = self
        let background = animatedResolvedBackground(decoration, for: id, pass: &resolving)
        let resolved = resolvedBorder(decoration, for: id, pass: self)
        let border = resolved.map { (color: $0.color, widths: $0.widths) }
        let radii = Corners(all: decoration.cornerRadius)

        let gradient = decoration.backgroundGradient
        let material = decoration.backgroundMaterial
        // A legacy glass background (`LG-A`, `LG-J`): its press lift reads this element's own pressed state, the
        // pointer being over it with the primary button held (paint-only, as `Button`'s pressed wash).
        let glass = decoration.backgroundGlass
        let glassPress: Float = (glass?.glass.isInteractive ?? false) && isActive(id) && isHovered(id) ? 1 : 0
        guard decoration.opacity < 1 else {
            paintDecorationBody(bounds, radii: radii, gradient: gradient, material: material,
                                glass: glass, glassPress: glassPress,
                                background: background?.color,
                                border: border, clip: decoration.clipRegion(in: bounds), content: content)
            return
        }
        // Stage 11 (`LR-FW` as amended): a fill or border whose WINNING slot was
        // written after the opacity is outside the scope — emitted in the same
        // position (fill first, border last), so only its alpha changes.
        let escapes = decoration.escapesOpacity
        let fillEscapes = background.map { escapes.contains($0.slot.fill) } ?? false
        let borderEscapes = resolved.map { escapes.contains($0.slot.border) } ?? false
        // A gradient is the plain fill slot (`LK-J` item 8).
        let gradientEscapes = gradient != nil && escapes.contains(.plainFill)
        let materialEscapes = material != nil && escapes.contains(.plainFill)
        let glassEscapes = glass != nil && escapes.contains(.plainFill)
        if fillEscapes || gradientEscapes || materialEscapes || glassEscapes {
            paintDecorationBody(bounds, radii: radii, gradient: gradientEscapes ? gradient : nil,
                                material: materialEscapes ? material : nil,
                                glass: glassEscapes ? glass : nil, glassPress: glassPress,
                                background: fillEscapes ? background?.color : nil, border: nil,
                                clip: nil) {}
        }
        opacity(decoration.opacity) {
            paintDecorationBody(bounds, radii: radii, gradient: gradientEscapes ? nil : gradient,
                                material: materialEscapes ? nil : material,
                                glass: glassEscapes ? nil : glass, glassPress: glassPress,
                                background: fillEscapes ? nil : background?.color,
                                border: borderEscapes ? nil : border,
                                clip: decoration.clipRegion(in: bounds), content: content)
        }
        if borderEscapes, let border {
            paintDecorationBody(bounds, radii: radii, gradient: nil, background: nil, border: border,
                                clip: nil) {}
        }
    }

    /// Steps 2–4 of `paintDecoration`, so the opacity scope can wrap them.
    private func paintDecorationBody(_ bounds: Bounds<Pixels>, radii: Corners<Pixels>,
                                     gradient: GradientFill? = nil,
                                     material: Material? = nil,
                                     glass: GlassBox? = nil, glassPress: Float = 0,
                                     background: Hsla?,
                                     border: (color: Hsla, widths: Edges<Pixels>)?,
                                     clip: ClipRegion?,
                                     content: () -> Void) {
        if let gradient {
            // A legacy gradient background (`LK-J` item 8): under the corner
            // radius, before a pointer-state colour and the border. Snaps.
            paintGradientFill(gradient, .roundedRectangle(bounds, cornerRadii: radii, style: .circular),
                              style: nil, pass: self)
        }
        if let material {
            // A legacy material background (`BB-A`): one backdrop record, under
            // the corner radius, before a pointer-state colour and the border.
            fillMaterial(bounds, material: material, cornerRadii: radii)
        }
        if let glass {
            // A legacy glass background (`LG-A`): one record in its shape over the border box, before a
            // pointer-state colour and the border. A legacy element never merges (`LG-U`).
            paintGlassLayer(glass.glass, shape: glass.shape, bounds: bounds, press: glassPress, mergesInContainer: false)
        }
        if let background {
            fill(bounds, color: background, cornerRadii: radii)
        }
        if let clip {
            clipped(to: clip) {
                content()
            }
        } else {
            content()
        }
        if let border {
            // `color: .transparent` — the fragment shader mixes border against
            // background by an inner-edge selector, so a transparent interior
            // leaves whatever was drawn beneath it (this element's own fill, and
            // its children) showing through the middle while the ring is opaque.
            fill(bounds, color: .transparent, cornerRadii: radii,
                 borderColor: border.color, borderWidths: border.widths)
        }
    }
}

/// The animated effective background colour for `id`, or `nil` when there is
/// nothing to paint.
///
/// `token` is the already-selected effective token — `animatedBackground`'s
/// `??` chain result — **not** `decoration.background`. See this file's top
/// doc. No element calls this directly; the three background sites call
/// `animatedBackground(_:for:pass:)`, which calls this.
///
/// **A `nil` token returns immediately and touches the state table not at all**,
/// which is a memory decision rather than an oversight. Most boxes in a real
/// tree declare no background; minting a slot for each would put this file on
/// the wrong side of ruling U's whole argument. The consequence is that a
/// `token → nil → token` sequence loses its baseline once the slot is reaped,
/// and reads as a first sighting. That is the right answer anyway: exit
/// transitions are out of scope (spec §8) and a box that was painting nothing
/// has no colour to fade from.
@MainActor
func animatedColor(_ color: Color?, for id: GlobalElementID,
                   pass: inout PaintPass) -> Hsla? {
    guard let color else { return nil }

    let context = pass.frame.colorContext
    let declared = context.resolve(color)
    let slotID = animColorRetentionSlot(for: id)
    let now = pass.timestamp
    // The frame's parked transaction first, the lexical one as a fallback —
    // see `animated(_:_:for:pass:)`'s identical line for the whole argument.
    let transaction = pass.transaction ?? Animation.pendingTransaction

    guard let existing = pass.frame.stateTable.peek(slotID, as: AnimatedColorState.self) else {
        // First sighting: establish the resting baseline rather than animating
        // from an undefined prior state — `animated(_:_:for:pass:)`'s ruling Q,
        // and the same choice SwiftUI makes for a value that appears
        // already-placed.
        let baseline = AnimatedColorState(color: color, inFlight: nil)
        pass.frame.stateTable.withState(slotID, initial: baseline) { $0 = baseline }
        return declared
    }

    let (newState, value) = advanceColor(color, from: existing, context: context, now: now,
                                         transaction: transaction)
    let inFlight = newState.inFlight
    if newState != existing {
        pass.frame.stateTable.withState(slotID, initial: newState) { $0 = newState }
    } else {
        // Ruling P: nothing to write, but an entry exists — mark it live so it
        // is not reaped while its element is still being produced every frame.
        // `mark` touches neither `isDirty` nor the stored value, so it costs
        // nothing rulings H or I forbid.
        pass.frame.stateTable.mark(slotID)
    }

    if inFlight != nil {
        // **A colour transition is still interpolating, so the display link
        // must not idle after this frame.**
        //
        // This line said `pass.requestAnotherFrame()` when Task 4b shipped it,
        // and Task 5 changed it rather than adding a second signal beside it.
        // The reason is that `wantsAnotherFrame` and `hasActiveAnimations`
        // would otherwise have been two names for one claim about colour:
        // both would have kept the loop running, the redundancy would have
        // made either one deletable with the suite green, and neither would
        // have been the single answer to "is an animation live" that the
        // binding spec §4.4 guard is written against. They now mean different
        // things and nothing raises both — `wantsAnotherFrame` is
        // `ScrollView`'s indicator fade marking the window DIRTY, this is an
        // `Animation` interpolating. `Window.drawFrameIfNeeded` reads
        // `Frame.hasActiveAnimations` after the whole of `render` — layout,
        // prepaint AND paint — so this paint-phase contribution reaches it
        // with no ordering change, exactly as the `wantsAnotherFrame` read at
        // the same place always did.
        pass.frame.noteActiveAnimation()
    }
    return value
}

/// One colour track's step — `animatedColor`'s whole decision, moved here
/// unchanged (plan task 13, lane 2) so the `AnimationStore`'s colour tracks
/// (`storedAnimatedColor`) run the same recipe as the `$anim-color` slot: the
/// token baseline, both ends re-resolved per frame, a mid-flight re-target
/// from the current colour and velocity, a snap without a transaction.
/// Returns the state to store and the colour to paint.
@MainActor
func advanceColor(_ color: Color, from existing: AnimatedColorState, context: ColorContext, now: Double,
                  transaction: Animation?) -> (state: AnimatedColorState, value: Hsla) {
    let declared = context.resolve(color)
    var inFlight = existing.inFlight
    var value = declared

    if let running = inFlight {
        // BOTH ends re-resolve against THIS frame's theme, every frame. This is
        // the line step 6's mutation replaces, and the line that makes the
        // phase choice load-bearing rather than decorative.
        let from = running.from.resolve(in: context)
        let to = context.resolve(running.to).toRgba()
        let current = lerpComponents(running.animation, elapsed: now - running.startTime,
                                     from: from, to: to, velocity: running.velocity)

        if color != running.to {
            // The DECLARED token changed mid-flight. Note the comparison is on
            // the token, never on the resolved colour: a theme swap must not
            // reach here.
            if let transaction {
                // Interruption re-targets from where the colour IS and with the
                // momentum it has (spec §7), not from `running.from`.
                inFlight = ColorAnimation(from: .fixed(current.value), to: color,
                                          startTime: now, animation: transaction,
                                          velocity: current.velocity)
                value = current.value.toHsla()
            } else {
                inFlight = nil
                value = declared
            }
        } else if current.isFinished {
            inFlight = nil
            value = declared
        } else {
            value = current.value.toHsla()
        }
    } else if color != existing.color, let transaction {
        // A genuine declaration change with a transaction in flight. The frame
        // that STARTS a transition reads its own `from` — the baseline, not the
        // target — at elapsed 0.
        inFlight = ColorAnimation(from: .declared(existing.color), to: color,
                                  startTime: now, animation: transaction,
                                  velocity: .zero)
        value = context.resolve(existing.color)
    }
    // Otherwise: unchanged, or changed with no transaction in flight. Both
    // snap — `value` is already `declared`, and the asymmetry between this
    // branch and the one above is the whole of what `withAnimation` buys.

    return (AnimatedColorState(color: color, inFlight: inFlight), value)
}

/// The four components, each through the same `Animation` curve, independently.
///
/// **Clamped to `0...1`, and the reason is a spring, not tidiness.** A
/// `bounce > 0` spring overshoots its target — pinned, by
/// `aBouncySpringOvershootsItsTarget` — so a component genuinely leaves the unit
/// interval mid-flight. `Rgba.toHsla` divides by `1 - |2l - 1|`, which for an
/// out-of-range `l` produces a negative or explosive saturation rather than a
/// colour. Clamping the position (and not the velocity, which must stay real
/// for a re-target to pick up honest momentum) is what keeps an overshooting
/// colour spring on the screen instead of in the weeds.
///
/// **Measured, and it was unguarded until it was.** Deleting the clamp reddened
/// **0 of 848** — a green mutation is a coverage gap or a broken instrument,
/// never a pass — so the mutant was made to show its behaviour before the gap
/// was banked: a `spring(duration: 0.5, bounce: 0.6)` over `probeTheme`'s
/// `background → accent` peaks at a **saturation of 1.2846**, a value that is
/// not a colour, handed straight to `Frame.fill` and into the shader.
/// `anOvershootingColourSpringStaysInsideTheHslaUnitRange` is the pin, and it
/// reddens 42 issues alone under the same deletion.
private func lerpComponents(_ animation: Animation, elapsed: Double,
                            from: Rgba, to: Rgba, velocity: RgbaVelocity)
    -> (value: Rgba, velocity: RgbaVelocity, isFinished: Bool) {
    func component(_ f: Float, _ t: Float, _ v: Double) -> (Float, Double, Bool) {
        let out = animation.value(at: elapsed, from: Double(f), to: Double(t), initialVelocity: v)
        return (Float(min(max(out.value, 0), 1)), out.velocity, out.isFinished)
    }
    let r = component(from.r, to.r, velocity.r)
    let g = component(from.g, to.g, velocity.g)
    let b = component(from.b, to.b, velocity.b)
    let a = component(from.a, to.a, velocity.a)
    return (Rgba(r: r.0, g: g.0, b: b.0, a: a.0),
            RgbaVelocity(r: r.1, g: g.1, b: b.1, a: a.1),
            r.2 && g.2 && b.2 && a.2)
}
