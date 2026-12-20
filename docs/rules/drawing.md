# Drawing and the renderer

Sharded from `CLAUDE.md` on 2026-10-29; paragraphs are verbatim. "(above)"/"(below)" refer to the
old single-file order: find a prefix with `grep -n '<PREFIX>-' docs/rules/*.md`. Detail, pinning tests and
history for each paragraph: record §69 (same heading), §19, §01; newer ones cite their own record.

**Path zoom** (`PZ-`, record 450). A path under a uniform flattening scale off a rung of the 2^(1/8) ladder (`TextZoom.rungsPerOctave`) is rasterized at the rung with no fraction and drawn resampled by at most 4.4 % (`.linear`), at `Frame.pathImage`; an on-rung scale, no effect and a transform record take the exact arm byte for byte; the ladder adds no cache, timer or ceiling, and `minimumScreenLineWidth(_:)` (class M) resolves a stroke's floor at the rung's scale and takes the CPU path (`PZ-A`..`PZ-F`; divergence 251).

**Hierarchical styles** (`HY-`, record 213). `.secondary` is `HierarchicalShapeStyle`, a factor of the parent style, not `Color.secondary`: `Color.primary`/`.secondary` are `@_disfavoredOverload` and **no sink's overloads change** (a disfavoured `Color` overload ties with the `ColorToken` twins). The parent is read where a colour resolves (`Frame.resolve`, `ColorContext`, `Color.resolve(in:)`, only for a `.hierarchical(_, over: nil)` colour); a **new colour-resolving path calls those, never `Color.resolved` bare** (`TextMeasurer` and `SurfaceText` pass `inherited`). A binding is pinned by pixels (`HierarchicalStylePaintTests`), a spelling by the guard.

**Shape styles and the tint** (`SS-`, record 185). `ShapeStyle` is SwiftUI's protocol (`resolve(in:) -> Resolved`); a third party conforms by composition only, `ResolvedShapeStyle` has no public initialiser and the closed form (`ShapeStyleStorage`: colour, gradient, material) stays internal. **Every colour-taking modifier keeps its concrete `Color`/gradient/`Material` overload (the fast path, the retained key) and gains one `some ShapeStyle` overload; a new colour site does the same**, and a builder-time sink resolves a custom composition in a bare environment (divergence 976). The tint is `EnvironmentValues.tint` (a fingerprint field) read by `Color.accentColor` and by `controlAccent(_:)`, which every built-in control uses; `Color.accent`/`ColorToken.accent` never follow it. A new control that paints the accent calls `controlAccent`, not `theme[.accent]`.

**Path operations** (`PG-`, record 181). `trimmedPath`/`trim` measure true arc length across all subpaths, a closed subpath's closing edge included (Simpson on the exact speed, no libm; the Linux/Windows portable tests pin it to the bit, `PG-A`, `PG-C`); a built-in shape's outline starts where SwiftUI's does (`Path(ShapeGeometry)`, `PG-H`), so a dash or a trim begins there. A shape that animates a number is `Animatable` (public, `VA-`, record 208; `PaintAnimatedShape` is gone): `shapeForPaint` runs its `animatableData` through `animatedVector` in paint, one `VectorTrack` in the `AnimationStore` (`PG-F`, `VA-D`), and a shape with `EmptyAnimatableData` returns before touching it. `TrimmedShape`'s data is the base's then the two fractions times 128 (`VA-E`); a custom shape writes `nonisolated var animatableData` (divergence 215) and its setter never writes an `@Observable`; a retarget restarts the whole vector at rest (divergence 216). A new animated shape number goes in `animatableData`, not a side track. `UnevenRoundedRectangle` is the SDF while every fitted radius is at most half the shorter side and a `Path` (never a clip) past it (`PG-G`).

**Shapes, images, renderer.** **A new drawable capability lands in both
`Sources/MetalUIRender/Shaders/shaders.metal` and
`Backends/SDL/Shaders/replay.hlsl` identically, checked through the SDL
replay-parity harness, or it is a documented renderer constraint** — never a
silent approximation (`TE-AD`). `Shape.geometry(in:)` returns a rounded rect,
an ellipse or (`GX-D`) a `Path`; `path(in:)` and `geometry(in:)` each default to
the other, so a conformer writes one. Proposal-path `.clipShape` clips hitboxes
to the bounding rect; legacy `.cornerRadius` stays paint-only (divergence 47).
An ellipse, path, even-odd or non-antialiased clip, and two crossing rounded clips, paint as a masked group (`CM-A`, `CM-B`; below). Renderer: no semaphore; the atlas is uploaded
**before** encode (`MetalWindowRenderer.finishFrame`). **Never release an SDL
GPU fence the GPU has not signalled** (`retire_fence`). Image textures are
cached per identity and released when a frame stops referencing them
(`TE-AF`). `Text.requestLayout` uses unguarded `MainActor.assumeIsolated` —
layout must stay synchronous on the main actor.

**Paths, shadows, transforms (`GX-`, record §73).** **A path is rasterized on
the CPU** by `MetalUIPath` (exact-area coverage, nonzero/even-odd, strokes with
caps/joins/miter/dashes) in **device pixels after the composed transform**, and
reaches the scene as an ordinary `MUIImage` (never a new primitive, no shader
change for paths); it stays a vector (`CapturedPrimitive.path`) until
`insertIntoScene`, and a window-owned `RasterCache` keyed by value hands back
the same `ImageTexture` identity on a hit (a key missing a field draws a stale
raster). **Render effects** (`.rotationEffect`/`.scaleEffect`/`.offset`) are
layout-transparent: a 64-byte `MUITransform` side table indexed from words the
primitives already have (`MUIRect.shape` bits 8…31, `MUIImage.filter` bits
8…31, `MUIGlyph.transform`; **index 0 is identity and never stored**, so no
stride or old scene byte moved); a new effect-aware primitive lands in
`shaders.metal` and `replay.hlsl` identically (`TE-AD`). One
`Frame.paintScopes` stack carries transitions, effects and shadows; an empty
stack is the old fast path. **Hitboxes follow the transform** (local rect +
inverse affine + outer clip; `Hitbox.contains` is the one test hover, gestures
and drag read); accessibility frames are the transformed bounding box
(divergence 107). A handler written after an effect shares it through the
**share floor** (a `ZStack`/overlay/background between stops it, `GX-U`).
Proposal effects are `LayoutModifier` layers (one id level each); legacy ones
return `Self` into `Decoration.renderEffects`, around the whole element
(divergence 108). **Shadows are per leaf** (a text draw's glyphs are one leaf
via `beginLeafGroup`/`endLeafGroup` — a new text-drawing site brackets its
draw), silhouette on the CPU **unless the CPU cannot read the leaf** (a GPU surface, a leaf under a projective record, a leaf
still inside an opacity group: an offscreen group the renderers filter, `GF-`, below), blur sigma = radius, a shadow never hits and a
`Deferred` stops it; **text under a flattening scale is re-keyed to the scale it is drawn at
in `insertIntoScene`'s `.glyph` arm** (`TZ-A`, `TextZoom.swift`: a ladder of `2^(1/8)`, the scale `f` times the map's `sqrt(|det|)` when the map is a similarity, a uniform scale times a rotation in either order (`TZ-G`), 1/4 floor,
256 px cap; a rotation alone, skew, anisotropy and projection stay resampled, divergence 106) and **a clip between two
non-flattening effects is a masked group** (`TZ-B`, `nestedClipMask()`; divergence 109 retired), images are resampled. **A clip pushed inside a flattening effect (`.offset`, uniform
`.scaleEffect`) is local and, once mapped, cut by the clip at the effect's entry**
(`flatteningClipBase`, `cutToEntryClip`; `GX-X`, record §73 §12); **a nested flattening
effect opened before any clip is pushed inside the enclosing one has no entry clip of its own**
— the outermost's cut, after its map, covers it (`Frame.atFlatteningEntry`, `GX-Y`, §13). A new public declaration spelled
`nonisolated public` hides from the census — write `public nonisolated`.

**Shadow cache (`PF-`, record §90).** The shadow, blur, path and full-gradient rasters are keyed
**relative to a floored device anchor** (`RasterAnchor.swift`: anchor `R`, integer offset `S`,
fractional offset `f` stays in the key): the raster is a pure function of its key, cached
canonical and placed at `+S`, so a whole-device-pixel move or pan hands back the **same
`ImageTexture`** and does no CPU work; a sub-pixel move, a raster cut by its clip (mode 2: the key
holds `clip − S`) and a local mask (mode 3: 2155f1e's absolute key) miss as before (`PF-A`,
`PF-B`, `PF-J`). `keyLeaf` keys a mask only when it decides a byte (`PF-I`); **a new raster site
keys through `RasterAnchor`, never an absolute position, and its extent `E` is conservative**
(`BoxBlur.padding`, nested reach). Pixels equal 2155f1e's (0 px, fourteen images; `PF-N` records the
measured 2× rounding). `RasterCache.lastTexturesMade` joins the work counters (`PF-G`); pins count
work, never time. `.shadow`/`.blur` stay **per leaf**; one shadow of a container is SwiftUI's
`.compositingGroup()` (both vocabularies, one `LayoutModifier` layer, `PF-E`): a
`PaintScope.Kind.composite` pushed **only when a shadow or blur scope is open outside it**,
collecting leaves with their clip depths (`captureDepths`) and re-emitting them as one leaf, stopped
by a `Deferred` barrier; alone it changes nothing (an opacity composites since `GO-`, below). `BoxBlur` in `MetalUIPath` runs over unchecked `Int32` buffers, byte-identical to
its reference copy, still importing nothing (`PF-F`). **Its loops stay `while` loops over pointers and its scratch is zeroed by a pointer loop, never `for x in 0..<n` or `append(contentsOf: repeatElement(…))`: in an unoptimized build those cost a test run 6x (`PF-O`, record 513).**

**Pan rasters (`PN-`, record §118).** Value-identical, no public API, no divergence (labels 485–494 untouched). A path with
**no local mask** whose conservative extent `E` (`RasterAnchor.pathExtent`: bounds with the stroke pad, grown 1) meets the clip, has
area ≤ `RasterAnchor.overscanLimit` (2^20) and lies within half the target's size of it on every side is rasterized over `E`
and keyed `.uncut`, **not by its clip**: the image's content mask cuts at draw time, so a whole-device-pixel pan across a
`.clipped()` edge hands back the same `ImageTexture` and rasterizes 0 pixels (`PN-A`, `PN-B`; amends `PF-J` item 2 for paths only,
bytes measured equal, T2). A placed mask wholly outside the clip draws no image (`PN-G`). Mode 3 keeps today's keys (`PN-C`); shadows, blurs and full
gradients took the same overscan in `OS-` (below). `RasterCache.tint` zero-fills and multiplies only the 8-byte words holding
coverage, byte for byte the reference loop (`RasterCache.lastTintedPixels` counts the pixels multiplied, `PN-D`); R8 coverage with a
shader tint is not built (P3c, `TE-AD`). A cubic whose endpoint moves and a sub-pixel pan miss by design (`PN-E`). Pins count work
(`PanRasterTests`).

**Raster overscan and the pooled scratch (`OS-`, record §124).** Value-identical, no public API, no divergence (labels 545–554 untouched).
`shadowImage`, `blurImage` and the full `gradientImage` call `RasterAnchor.overscanned` as `pathImage` does (`PN-A`; `OS-A`): rastered over
the kind's conservative extent `E` (`RasterAnchor.shadowExtent`/`blurExtent`/`gradientExtent`, the expressions the keys already held, nested
reach and `BoxBlur.padding` included), keyed `.uncut`, the image's content mask cutting at draw time, so a whole-device-pixel pan across a
`.clipped()` edge hands back the same `ImageTexture` and rasterizes 0 pixels. Same predicate and `overscanLimit` as paths (`OS-D`); **mode 3
(a local mask) and the gradient strip keep today's keys** (`OS-E`, `OS-G`; S7 characterizes the miss). **A pin that reads a raster's bounds
reads the extent `E`, not the clip.** `RGBALayer.init(mask:color:)` returns `.empty` for an empty mask (`OS-N`, a latent
`0×12 has a zero side` trap). **`RasterScratch`** (`MetalUIPath`, `package`, imports nothing) is one reusable cell buffer and three `Int32`
buffers owned by `RasterCache` and borrowed `inout` per call, zero-filled on take, an over-`2^22` buffer dropped on return, empty while out so
a nested raster cannot alias (`OS-L`); a call site never holds `&cache.scratch` across a `make` closure. Its win is memory traffic
(allocated bytes -20.6 % on `shadow-drag`), **not time** (`OS-P`). Pins count work, never time (`RasterOverscanTests`, `RasterScratchTests`).

**GPU surfaces — `GPUSurface`/`MetalView` (`MV-`, record §71).** App code
encodes its own GPU work into an offscreen target that MetalUI composites as
an `Image` (clip, radii, opacity, layer, transitions, drag preview), through
the image pipeline with **no shader change on either renderer**. The portable
leaf is `GPUSurface(redraw:value:draw:)`, sized like `Canvas` (the proposal,
10 on a nil axis); its closure takes `any GPUSurfaceContext` and downcasts to
the backend's context (`MetalDrawContext`; `SDLGPUDrawContext` in
`Backends/SDL`); `MetalView` is the macOS-only typed spelling and traps on a
non-Metal context. **The draw contract**: `WindowRenderer.finishFrame(scene:
atlas:surfaces:)` is **defaultless**; each draw runs on the main actor inside
it, into the frame's own command buffer, **before** MetalUI's pass, and must
not commit, enqueue, present or wait (Metal traps, SDL cannot tell). **Redraw**:
`.onDemand` draws on a new target or a changed `value:` — read what the draw
depends on as `value:`, since reads inside `draw` are untracked (divergence
103); `.continuous` draws every painted frame through `noteActiveAnimation()`,
never `requestAnotherFrame()`; a hidden, zero-size, clipped or transparent
surface does no GPU work and releases its target. **Portability split**:
`MetalUIScene` holds only an opaque `SurfaceTarget` (`PS-A`: no Metal, SDL or
closure type); `MetalUIPlatform` holds `SurfaceTargetTable<Handle>`, **the one
per-window target lifecycle every renderer must use** (a copy would drift);
`MetalUIRender` and `Backends/SDL` supply `create`/`release` and composite;
targets are `bgra8Unorm`, never `_sRGB`, premultiplied, clamped to 8192,
**per window** (not on the shared `Renderer`), and are **not** `StateTable`
entries (`SurfaceRegistry`, the seven slots unmoved). **A new backend** adds the
`finishFrame` requirement, composites `.surface` runs as image runs, never adds
a submission for a surface (the fence rule), records a draw only after its
frame commits, and clears a new target. A `FixtureRun` cannot record a surface.
A draw's counter or state must be passed in, never a `@State` the draw writes (a phase
write is silently stale; before `FV-A` a never-written default was also re-seeded every build).

**Surface-scoped redraw** (`TRM-P`..`TRM-R`, record 337). A `GPUSurface` made with a `SurfaceRedrawTrigger` draws, when only the trigger asked, in a **surface-only frame**: `Window` re-encodes `lastScene` and passes the renderer just the invalidated surfaces' requests with `isForced` set (the one thing the table's `update` learned; Metal and SDL need nothing of their own); builds and element requests are 0. Any other reason for a frame takes the full path and forces the same requests, so a trigger is never lost. A surface-only frame is refused (full frame instead) when no scene was presented or the scale, content size, resize count or atlas `layoutGeneration` moved. Frame-path code reads `Window.surfaceRedraw`; a retained record replays its surfaces (`TRM-BB`, record 359): `Frame.drawSurface` notes each call, `Frame.replaySurfaces` re-appends the request at the frame's timestamp and the trigger, and a record whose ids the registry dropped is a miss (`SurfaceRegistry.replays`); no `"surface"` taint.

**Native views (`NV-`, record 488).** `NSViewRepresentable` (macOS) hosts an `NSView` per `(GlobalElementID, occurrence)` in `SurfaceRegistry.native`, a lazily made `NativeViewRegistry` (no stored property on `Frame`, `Hitbox`, `Scene` or a retained record): it makes and updates in layout, records its placement in paint (`Frame.noteNativeViewPaint`, through the flattening effects only), taints every retained recorder (`"nativeView"`) so no ancestor replays it away, and `Window` dismantles what the **last** build of a presented frame did not reach, with the view still attached, after `finishFrame` returned true; a window that cannot host (`NativeViewHosting`, `package`) lays it out and shows nothing. AppKit shows the view from stage 2 (record 490, `NV-E`..`NV-G`): `AppKitWindow` conforms, makes a `HostedViewsContainer` above the host view on the first hosted view and one `HostedViewClip` wrapper per view (clip rect and circular radii, opacity, paint order = z order); the element registers an opaque hitbox so MetalUI's hitbox order decides every click, wheel and cursor; a frame that moved a view presents with `presentsWithTransaction` and a resize draws inside AppKit's `setFrameSize`; `invalidateIntrinsicContentSize` dirties the window. **Overlay (`NV-D`, record 492):** the draw list is cut at `(layer, sequence)` where the lowest hosted view painted and, only on a frame where `Scene.paints(over:fromSequence:layer:)` finds what paints after the cut over a visible view, the suffix is drawn into a transparent `OverlayMetalView` above the views (materials as flat tint, a missing overlay drawable fails the frame and never draws it unsplit, the toggle presents synced). **Accessibility (`NV-I`, record 494):** a hosted element records a group node while a client collects, `Window` fills `AccessibilityTree.nativeViews` (`package`, in `hasSameStructure`) only then, and the AppKit bridge vends the view's own unignored elements in place of that node (`NSAccessibility.unignoredChildren(from:)`); nothing native is vended before activation.

**Backdrop blur (`BB-`, record §94).** A `Material` is one scene primitive, `PrimitiveKind.backdrop`
(`MUIBackdrop`, 96 bytes, `Scene.backdrops`): the blurred backdrop and the tint together,
`c · o · (T + (1 − T.a) · B)`, so an opacity is a half-weight composite over the **sharp** backdrop
(`BB-A`, `BB-B`); the proposal `.background(material)` is the `LayoutModifier.backgroundMaterial`
case, the legacy `Box`'s lives in `DecorationExtras` (`BB-P`). **A scene with no backdrop takes the old
single pass byte for byte** (every counter 0); one with backdrops renders in segments, split at each
backdrop run, into a per-window frame target and copies it to the drawable, which stays
`framebufferOnly` (`BB-C`). The blur is sigma 52 pt in device pixels: `L` bilinear 2× downsamples until
`sigma_dev / 2^L ≤ 4`, a separable Gaussian, then the quad's read at `(p + ½)/2^L − ½` over the
transformed bounding box clamped to the target — `Scene.backdropRegion` is the one region function,
`BackdropBlurReference` (`MetalUIPath`) the one reference (`BB-D`, `BB-R`). **`shaders.metal` and
`replay.hlsl` hold the same arithmetic** (`TE-AD`; `ReplayFixture` v4, parity frames 9–11); counters
count `L + 2` passes a record, never time (`BB-E`, `BB-S` 1). **It degrades to the flat tint rect
`c · o · T` (`MUIBackdrop.flatTintRect`) by name**: a `Path` fill and a leaf inside a CPU-rasterized
`.shadow`/`.blur`/`.compositingGroup()` (divergence 248), and wherever a renderer cannot blur
(`BB-I`); Reduce Transparency is not honoured (249). **A shader test needs a field that varies on both
axes**: a vertical step let four mutations survive (§94 §6).
**Backdrop memory (`BB-U`, record 290).** A frame with at most four backdrop runs whose regions are at most a
quarter of the frame draws straight into the drawable and into one region-sized target per record (no frame
target, no copy); otherwise `BB-C`'s frame target. A window owns its `BackdropFrameState` and frees it after 1 s
without a frame. Metal-only so far (SDL keeps `BB-T`).

**Material follow-ups (`MT-`, record §101).** `Material.tint(in: ColorScheme) -> Color` is the
fitted table's tint as API (MetalUI-only, class `M`; SwiftUI has no read, probe
`swiftui-material-followups.swift` `A3`/`A4`); a material takes no colour and has no initialiser
(`MT-C`). `EnvironmentValues.accessibilityReduceTransparency` is SwiftUI's read-only key
(`public internal(set)`), stamped by `Window` from two **defaultless** `PlatformWindow` requirements
(`accessibilityReduceTransparency`, `onAccessibilityReduceTransparencyChange`) the reduce-motion way
(guarded `didSet`, never a `Window.environment` write; AppKit's one display-options observer serves both
values; SDL answers `false` and never fires, `MT-E`; `HeadlessPlatform.Options` and
`TestWindow.setReduceTransparency(_:)`, `MT-G`). **Every material site draws through
`Frame.fillMaterial`** (a guard scans for any other `fillBackdrop(` or `material.color` read): off, it is
`fillBackdrop` byte for byte; on, an ordinary rect or path of `Material.opaqueColor(in:)` (the table's
grey at alpha 1) with no backdrop record, so no split, no blur pass, no copy, and a change snaps.
SwiftUI's own fallback is unmeasured (the probe cannot move it), so the grey is a ruling (divergence
315; 249 retired).

**Liquid Glass (`LG-`, record §153).** `glassEffect(_:in:)` (both vocabularies; default shape a capsule; **no `isEnabled:`, the SDK has none**), `Glass` (`.regular/.clear/.identity`, `tint`, `interactive`; `Equatable`, not `Hashable`, no initialiser), `GlassEffectContainer(spacing: Pixels?)`, `glassEffectID/Union/Transition`, `Namespace`, `.buttonStyle(.glass/.glassProminent)` (`GlassButtonStyle`, `BY-A`) are SwiftUI's spellings (class A/D; probe `swiftui-liquid-glass.swift`; `ImageRenderer` draws no glass, so no pixel test can compare with SwiftUI). **One primitive:** a glass is a `.backdrop` record whose `MUIBackdrop` grew to **256 bytes** (the first six lanes did not move; a material's tail is zero and `glassFlags == 0` takes the material arithmetic byte for byte); `glass_shade` in `shaders.metal` and `replay.hlsl` hold the same arithmetic as `GlassReference` (`MetalUIPath`), the lens reads a **sharp blit copy** of the frame region, never the pass's own target (`LG-S`); fixture v5, Replay frames 12-14. A container's members **register in prepaint** and the container emits its blobs before its content (four members to a blob, greedy chunks; smooth-min merge at `spacing > 2 × gap`); **its subtree refuses retention by the taint `glassContainer`**; a standalone glass is a plain `fillGlass` paint. `fillGlass` lives beside `fillMaterial` (`MT-I` exempts that file; a second glass-tailed `fillBackdrop(` call is a guard failure). **After editing or restoring `MetalUIShaderTypes.h`, `touch Sources/MetalUIShaderTypes/shim.c`** (the symlink hides it from SwiftPM). **A shader source edit reddens no Swift test** (they run the compiled blobs): edit the blob or rebuild with the pinned shadercross. Divergences 825-829 (830-834 unused); `glassEffectID` accepts and does not morph; the demo root is `METALUI_GLASS_DEMO=1`; looks are group `LG`. Carried: the sharp-copy fallback (clear `glassFlags` bit 1 when `sharp == nil`) and a pin on the coverage's pixel scale (`LG-V`).

**Colour and colour scheme (`CR-`, record §75).** **`Theme.textSecondary`/`textTertiary` (optional, `CR-AD`, record 259) are the text levels over no parent; `Theme.textLevel(_:scheme:)` is their one resolver, read by `Color.secondary` (`.themeLevel`) and the hierarchical level, so a new reader of "secondary text" resolves through `Color.secondary`, never a literal alpha.** `Color` is SwiftUI's **value**
(`Color.swift`: literals are gamma sRGB, drawn on the sRGB layer like a token,
divergence 1; 24 bytes, nonisolated; `opacity(_:)` multiplies; `Color(light:dark:)`,
a palette `Color(Key.self)` and a token `Color(.surface)` never fade on a scheme
switch). Every colour-taking site has a `Color` implementation **and** a
`@_disfavoredOverload` `ColorToken` twin forwarding `Color(token)` — a new site
owes both, or `.background(.surface)` is ambiguous (guards 1.24/1.25); `Element`
stays on `Color`'s `@MainActor` extension, never its primary declaration
(`CR-D`, `CR-W` 2). **One resolution function**, `PaintPass.resolve(_:)`, reads
the element's scoped theme and scheme; no renderer or shader change. An app
palette is a `ThemeColorKey` (`Theme[key]`, part of `Theme`'s equality); the nine
built-in tokens keep the exhaustive switch. **The window stamps
`EnvironmentValues.colorScheme` (never a `Window.environment` write: that
dirties every draw) and selects `lightTheme`/`darkTheme`**; `.preferredColorScheme`
is window-wide, collected during the element walk, and reaches the platform
through the defaultless `PlatformWindow.setPreferredColorScheme(_:)` (SDL records
only, `CR-M`). A scheme from the tree is in the frame that collects it, the first or a later one: two
ordinary builds, the second snapping every change and run at most once (`CR-Q`, `CR-Z`, `CR-AC`). `Appearance`
is a typealias of `ColorScheme`. **The presentation layer is tagged `CGColorSpace.sRGB`, never Display P3** (`LS-A`, record 200: every colour is a gamma sRGB number on a `bgra8Unorm` drawable, so a P3 tag is a wrong tag; `theLayerColourSpaceIsSRGB`); `.displayP3` stays unoffered (`LS-B`), and a new GPU consumer of the drawable assumes sRGB-encoded bytes.

**Hot paths (`HP-`, record §111).** P1, value-identical, no public API, no divergence: every change leaves the fourteen images
0 px and every work counter equal. CoreText placement is cached **per `ShapedText`** in a `PlacementBox` (runs read once; the
finished `[PlacedGlyph]` and the rich layout memoised by origin x/y, scale and requested font as bit patterns — a key missing a
component draws stale glyphs, pinned per component for plain and rich); `GlyphRaster.subpixelPlacement` stays the one rule (PT-C),
run on a miss. `GlyphKey` and `RasterKey` store a hash folded by their initialisers/`add…` (bijections, `==` still compares fields;
`MetalUIScene` stays Foundation-free); a raster hit is one probe; a `LocalizedStringKey` literal parses once per process
(`MarkdownContentTable`, lock-guarded). Settled animation paths return before allocating (`inFlight` empty and every value
bit-equal; NaN and -0.0 take the old path). **A closure passed from `@MainActor` code to a stdlib generic costs a dynamic
isolation check per call: a hot loop uses a plain loop or a nonisolated function** (`HP-C`, `HP-I`). Counters are read-backs
(`PlacementBox`, `AnimationStore.borderKeyBuilds`/`numberTrackRebuilds`, `RasterCache.keyProbes`), pins count work. Carried:
`Frame.swift` hot sites and `RetainedSubtree` (C14b-2), layout pre-sizing, `measureNative` hashing, `ForEach` (P2), path-raster
clip key and R8 coverage (P3: pixels and shaders).

**3D render effects (`PJ-`, record §193).** An effect's map is a `Homography2D` (3x3, `Double`, affine fast path in every operation so affine effects stay bit-identical); a reader that needs an affine asks `.affine` and handles `nil`, and `Affine2D` never gains `g h i`. A view with any corner at `w <= 0` draws nothing. `MUITransform` is 80 bytes: lane 4 `(g, h, i, det3)`, `det3 == 0` means affine (the old code runs byte for byte); `shaders.metal` and `replay.hlsl` carry the projective branches statement for statement (rect, glyph, image; backdrops are degraded to their flat tint at the scope), the replay fixture is version 6 (2-5 load), and a CPU raster under a projective record is made in its creation space and drawn with the record (`PJ-G`, `PJ-L`, `PJ-M`).

**Group opacity (`GO-`, record 218).** An opacity written outside `compositingGroup()` composites through one offscreen group pass on both renderers (divergence 205 retired; 221, 222 added; no shader change): the composite scope is pushed when the entry opacity times the alpha of the transition, fade and effect scopes outside it is below 1, the content paints unfaded (`withOpacityBase`), each leaf leaves the scope with a `GroupMark` (outermost first; scopes outside multiply `groups[0].alpha`, never the colours), and `Frame.insertLeaves` turns each run of one token into a `Scene` the main scene holds as a `PrimitiveKind.group` quad. **A paint path that inserts leaves goes through `insertLeaves`, never `insertIntoScene`** (which bakes a mark away: drag previews); a group holding a `.backdrop` or `.surface` is not marked; a side above 8192 draws per primitive. Metal: `Renderer.encodeGroups`, post-order, pooled targets, a post-NDC translation as the projection (valid because no fragment reads `[[position]]` for a mask: a new shader that does breaks groups). Pins count work (`GroupSceneTests`, `CompositingGroupTests`).

**A filter over a group texture (`GF-`, record 219).** `processScopes`' shadow and blur arms **lift the opacity marks every primitive of the leaf shares** (`Frame.liftSharedMarks`) and build the CPU item from the unfaded leaf (a shadow item gets the same tokens as its content, model F, probe `GF0`; a blur's alpha is its quad's opacity), so `shadowItem` and `blurItem` no longer bake a mark and a fade rasters nothing after its first frame. **`Frame.needsGPU(leaf)`** (a surface, a primitive under a projective record, any mark left) sends the item to `insertFilteredGroup`: the mapped leaf rendered through `insertLeaves` into a fresh `Scene` (masks at or outside the scope replaced by the reach box; **the shadow's offset moves the content, never the quad**, whose origin is the group's projection origin), a box padded by ceil(3 sigma) + 1 and widened to whole multiples of 2^L, and a `Scene.GroupFilter` (kind, sigma, premultiplied tint) the renderer runs over the target: L downsamples, two Gaussians, and for a shadow `group_tint_fragment` (one `TINT_STAGE` in `replay.hlsl`, the same statements, `TE-AD`). A box above 8192 takes the CPU arm (`filtersFlattenedOversize`). **A paint path that inserts a shadow or blur item goes through `insertIntoScene`'s routing, never `shadowImage`/`blurImage` directly**; a new group-content shader still never reads `[[position]]` (only the pass shaders do). 248 stays: a material in any of these draws its flat tint.

**Shape clips are masked groups (`CM-`, record 220).** `ShapeGeometry.clip` returns the bounding rect, radii and an optional `ClipMask` (`.ellipse`, `.path` with its `FillStyle`); a rounded rectangle, circle or capsule has none and stays a per-primitive mask (no group, `groupsMasked == 0`). A mask paints through `Frame.paintWithMask` (a `.composite` `PaintScope` with `mask`, no new `Kind`) and a `GroupMark` carrying `mask`/`maskDepth`; `Scene.insert(…mask:)` keeps it as `groupMasks` (rects, glyphs and images, a precondition; a mark's mask is N primitives, `TG-D`); the renderers multiply the group's target by the mask's alpha with the destination-in `group_tint_fragment` pass, no new shader source (`TE-AD` is met by one blend state, Metal `BackdropPipelines.mask`, SDL `g->mask`). Two rounded clips that cross (`Frame.clipsCross`: the square box reaches a corner cut) are a masked group at a `pushClip` and at a flattening entry (`cutToEntryClip`). **Every site that edits a primitive's geometry maps a mark's mask** (`mapMarkMasks`); a new one owes it. A backdrop in the scope, a group over 8192 and a filtered quad's rounded entry clip keep the bounding box (divergence 224). Hit testing stays the bounding rect (`CM-E`); an opacity outside a clip fades per leaf (`CM-C`). A new masked-group source needs a native arm that counts groups, never a golden. **A mask rect's quad is finite** (`CM-I`): never `unboundedMask` as bounds (a +-1e6 quad interpolates positions with a ~0.06 px error on Vulkan and D3D12 that Metal hides); `unboundedMask` is only a content mask.

**A square clip against a rounded one is per-corner radii (`CM-J`, record 233):** `Frame.intersect`/`clipsCross` give the box the rounded clip's radii on the corners the cut leaves whole and take no group; only a cut through a corner zone, or two rounded clips, mask (`CM-B`).

**A mask scope's leaves cost no walk, no mark and no sort (`CM-K`, record 478).** A leaf emitted under an innermost composite scope with no recorder open is appended to its captures by `Frame.capturesAtCompositeTop`; a mask scope that closes with nothing outside it makes its group directly; `Scene.paintedBounds` uses `while` loops and `finalize` merges the six per-kind runs by hand under 1,024 entries; a new emitter or scope keeps `insertThroughScopes` as the one road for everything else.

**A gradient text is a masked group (`TG-`, record 221).** A gradient `foregroundStyle` on text is one masked group per equal gradient: the content is a `.gradient` over the **ink's** box (`Frame.inkBounds`, not the layout box) and the mask is the glyph run and decoration rects built by `Frame.inkGlyph`/`inkRect` at alpha 1 with no `activeOpacity` (the content carries the fade). `GroupMark.inkMask` selects the oversize fallback (the ink in the first stop, `masksFlattenedOversize`). **Every `mask[0]` site is a loop** (`flagMarkMasks`, `insertMaskedGroup`, `cutToEntryClip`, `RenderEffect.apply`, `CapturedPrimitive.replayed`, the ghost read-back, `movedLeaf`); a new site that reads a mark's mask reads all of it. No shader line moves (`TE-AD`); a mask glyph's quad is glyph-sized, never `unboundedMask` (`CM-I`). A gradient on a material or `border`/`tint` still lowers (divergence 975's residue).

**Continuous corners (`CC-`, record 226).** A `.continuous` rounded rectangle or capsule (the SwiftUI default) is `PrimitiveShape.continuousRoundedRectangle` (kind 2 in `MUIRect.shape`), drawn by `rect_continuous_fragment`, never by `rect_fragment`: **kind 0's shader stays the base's** (the continuous code inside it cost the circular kind 9 %), and `Scene.finalize` breaks a rect run at every change of the kind. The curve is `ContinuousCorner` (`MetalUIPath`, imports nothing); the constants live in it, `shaders.metal` and `replay.hlsl` and a test pins them to each other; **a new corner rule goes through `docs/probes/swiftui-continuous-corners.swift` first** (the pixel arm cannot read 0 px: use its exact-area metric). `strokeBorder` of a continuous shape is the stroke of the inset curve (a non-positive inset radius left square), so `paintShapeStroke` skips the `kept` rule for kind 2. Shadow and blur silhouettes go through `RasterMath.outline`. Carried: a continuous **clip** and multi-member glass are circular (run 2; divergence 90 narrowed). A new `Renderer` stored property needs `swift package clean`.

**Atlas texture and image cache are per window (`PW-A`, record 305).** A window's glyph-atlas texture, its encoded flag and its image texture cache live in its `MetalWindowRenderer.atlasState`, never on the shared `Renderer`: a `Window` owns its `GlyphAtlas` and its slots are UVs into that atlas only. New renderer-level mutable state that depends on a window's scene or atlas goes in `WindowTextureState`.

**Solid rects in a surface** (`TRM-AU`, record 348). `SurfaceTextSink.fillRect` is a glyph instance over a reserved fully covered atlas slot, in the one pass `drawText` uses; no shader or C change. Keep the margin: whole-slot sampling reads neighbouring texels at the quad's far edges.
