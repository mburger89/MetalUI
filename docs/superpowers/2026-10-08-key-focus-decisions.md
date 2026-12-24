# Key and focus scoping — decisions

Rulings for item C9 of the gpui-gap priority list (user request 2026-10-02;
**not a plan task**), requested by MetalCreator (gaps M4-a, M4-b, M5-b, M5-g,
M5-h and M6's `Panel`/`!Panel` keymap vetoes in its `docs/metalui-gaps.md`).
Prefix `KF-`. Spec:
[`specs/2026-10-08-key-focus-design.md`](specs/2026-10-08-key-focus-design.md).
Record: `../record/88-key-focus.md`. Branch
`feat/key-focus` from `c62d6ba`.

**Next unused id: `KF-AS`.**

## The final spellings (what an app writes)

```swift
// Keys, SwiftUI's family — needs focus, outermost handler first (KF-B, KF-C)
.onKeyPress(.upArrow) { .handled }
.onKeyPress(.tab, phases: .down) { press in .handled }
.onKeyPress(keys: [.upArrow, .downArrow]) { press in .handled }
.onKeyPress(characters: .decimalDigits) { press in .ignored }
.onKeyPress(phases: .all) { press in .handled }
.onKeyPress { press in .ignored }                       // phases [.down, .repeat]
// on a focused TextField typed characters arrive too, as .down (KF-Q, divergence 187)
TextField("Qty", text: $qty).onKeyPress(characters: .decimalDigits.inverted) { _ in .handled }

// Focus on click, SwiftUI's spelling — `.edit` opts in (KF-F)
.focusable(interactions: .edit)
.focusable(true)  /  .focusable()                       // unchanged: Tab and programmatic only

// MetalUI-only: keys follow the pointer while nothing holds focus (KF-D, KF-E)
.hoverKeyRegion()

// Size and position after layout (KF-J)
.onGeometryChange(for: Size<Pixels>.self, of: { $0.size }) { size in viewport.size = size }
.onGeometryChange(for: Bounds<Pixels>.self, of: { $0.frame(in: .global) }) { old, new in … }

// Per-frame and scheduled rebuilds (KF-K, KF-L)
TimelineView(.animation) { context in labels(at: context.date) }
TimelineView(.animation(minimumInterval: 0.1, paused: false)) { context in … }
TimelineView(.periodic(from: start, by: 1)) { context in … }
TimelineView(.everyMinute) { context in … }
TimelineView(.explicit(dates)) { context in … }
let f: (TimelineView<PeriodicTimelineSchedule, ProposalText>.Context) -> Void  // KF-T

// Proposal content: every keyboard modifier merges into ONE layer (KF-H)
MetalView(redraw: .continuous) { … }
    .focusable(interactions: .edit)
    .keyContext("Viewport")
    .onKeyPress("f") { frameAll(); return .handled }    // KeyboardModifier<MetalView>
```

## Evidence

Each probe's header carries its recorded output and how to run it.

- [`../probes/swiftui-key-focus.swift`](../probes/swiftui-key-focus.swift)
  (**new**; arms K0–K12, FC1–FC7, RS0–RS5, G1–G7, T1–T5; macOS 27.0.1,
  Swift 6.4, screen unlocked; runs 10 and 11 byte-identical, 69 lines; the
  instrument's discarded runs are listed in its header).
- [`../probes/swift-builder-for-opaque.sh`](../probes/swift-builder-for-opaque.sh)
  (**new**; arms A1–A8, run twice, byte-identical) — the M4-b (1) builder
  failure reproduced with no MetalUI import.
- [`../probes/swiftui-interaction.swift`](../probes/swiftui-interaction.swift)
  (F3, F4, K0, B4 — re-read here, not re-run; FC1 repeats F3 and agrees).
- gpui: **recalled, not re-read this session** — key events dispatch along the
  focused element's dispatch path (the root's when nothing is focused), a
  capture phase root → focused then a bubble phase focused → root, with key
  contexts on that path; gpui has no hover-scoped key context. Nothing below
  rests on gpui alone: every SwiftUI-facing claim is a probe arm, and the one
  MetalUI-only API (`hoverKeyRegion`) is ruled on MetalCreator's use cases.
- The source at `c62d6ba`: `Window.swift` (the input pipeline,
  `dispatchAction`/`dispatchTextKey`/`dispatchKey`/`dispatchFocusTraversal`,
  `drawFrameIfNeeded`'s lifecycle drain), `Focus.swift` (`FocusRegistry`,
  `focusChain(from:)`), `Keymap.swift` (`matchKeymap`, `contextDepth`),
  `KeyContext.swift`, `Handlers.swift` (18 members), `Hover.swift`
  (`updateHoveredRegions`, the one ranking), `Lifecycle.swift`
  (`LifecycleScope`, `LifecycleStore`), `ProposalContentBuilder.swift`,
  `ElementBuilder.swift`, `GPUSurface.swift`/`MetalView.swift` (proposal
  leaves: no `.focusable()` today), `KeyboardShortcut.swift` (`KeyEquivalent`,
  `EventModifiers`), `SpatialGestures.swift` (`CoordinateSpace`).
- Baseline at `c62d6ba` in this worktree: native build 0 `error:`, the only
  `warning:` SwiftPM's deprecation notice; `swift test --build-system native
  --no-parallel` **2873 tests in 3 suites passed**, the
  `FR-J no-argument frame: succeeded=true` line present.

## KF-A — Scope: six asks, five built, one a toolchain limitation pinned

**Ruling.**

| # | Ask (gap) | Answer | Ruling |
|---|---|---|---|
| 1 | `onKeyPress` on focusable elements and regions (M5-b, M5-h, M6) | **Built**: SwiftUI's family, focus-scoped, outermost first, one stage after the Keymap and before a focused field's editing keys; plus the MetalUI-only `.hoverKeyRegion()` | `KF-B`, `KF-C`, `KF-D`, `KF-E`, `KF-H`, `KF-I` |
| 2 | Focus on click for a surface (M4-a focus half) | **Built**: `.focusable(interactions: .edit)`; plain `.focusable()` keeps divergence 94 (narrowed) | `KF-F` |
| 3 | A press elsewhere resigns text focus (M5-g) | **Not built as asked — SwiftUI does not** (RS1–RS5). The remedies are a click-focusable surface (RS4) and a press in a key region | `KF-G`, `KF-E` item 5 |
| 4 | `onGeometryChange(for:of:action:)` (M4-a size half) | **Built**, through the lifecycle drain: in the first presented frame and the same frame as a resize | `KF-J` |
| 5 | `for` over an opaque helper in a builder (M4-b (1)) | **A Swift 6.4 compiler defect, not fixable in the builder** (A1–A8); a guard pins it, docs give the remedies | `KF-M` |
| 6 | `TimelineView(.animation)` (M4-b (2)) | **Built**, with `.periodic`, `.everyMinute`, `.explicit` and custom schedules | `KF-K`, `KF-L` |

**Deferred, each with a reason and owner** (spec §9): `.focusEffectDisabled()`
(MetalUI draws no generic focus effect; owner: a controls-looks follow-up),
proposal `.onKey`/`.onAction` (no request; the next request that needs them),
`.focusSection()`, `GeometryReader`, named coordinate spaces (`CI-AC`'s
migration), `TimelineScheduleMode.lowFrequency` (MetalUI's windows never
enter it), default focus on show (divergence 186, kept), `onKeyPress` with an
option-modified key (unmeasured; spec §9).

**Cost if wrong.** An ask marked "not built" that SwiftUI does do would leave
MetalCreator a stopgap; each such answer cites its arm.

## KF-B — `onKeyPress`: SwiftUI's surface, SwiftUI's matching

**Ruling.**

1. **Spelling** (both vocabularies, `KF-H`): `onKeyPress(_ key: KeyEquivalent,
   action: () -> KeyPress.Result)`, `onKeyPress(_ key:phases:action:)`,
   `onKeyPress(keys: Set<KeyEquivalent>, phases: = [.down, .repeat], action:)`,
   `onKeyPress(characters: CharacterSet, phases: = [.down, .repeat], action:)`,
   `onKeyPress(phases: = [.down, .repeat], action:)`. `KeyPress` carries
   `key: KeyEquivalent`, `characters: String`, `modifiers: EventModifiers`,
   `phase: KeyPress.Phases`; `KeyPress.Result` is `.handled`/`.ignored`;
   `KeyPress.Phases` is an `OptionSet` with `.down`, `.repeat`, `.up`, `.all`.
   `KeyPress`'s initializer is internal (MetalUI makes them).
   `KeyEquivalent` gains `Hashable` (for `keys:`).
2. **Phases** (K5a, K5b, K5c, K9): default `[.down, .repeat]`; a `KeyEvent`
   with `isRepeat` is `.repeat`, without it `.down`; an `InputEvent.keyUp` is
   `.up`. Both platforms already deliver `isRepeat` and `keyUp`
   (`AppKitPlatform.keyDown`/`keyUp`, `SDLPlatform` line ~900): no platform
   change.
3. **Matching** (K6, K7, K8). `key` is the first grapheme of
   `charactersIgnoringModifiers` (MetalUI's `Keystroke` rule, the arrows and
   function keys in AppKit's private-use area as `KeyEquivalent` already
   spells them); `characters` is the event's `characters`. `onKeyPress(_ key:)`
   and `keys:` compare `key` exactly — case-sensitive, **modifiers ignored**:
   `"a"` fires for `a` and cmd-a and not for shift-A (K8). `characters:` fires
   when every scalar of `characters` is in the set (K7). An option-modified key
   (`characters` "å", `key` "a") is **unmeasured** — the probe sent identical
   strings — so MetalUI's answer (matches `"a"`) is its own until probed.
4. **Return value**: `.handled` claims the event (no later stage sees it);
   `.ignored` continues the walk (`KF-C`).
5. **Runs under `StateDispatch.dispatching(to:)` its own element** (ID-F), from
   input, never in a phase. What it captures outlives the frame (the `onKey`
   retain-cycle note applies).

**Cost if wrong.** A different matching rule would make a binding fire under
modifiers SwiftUI ignores, or not; K8 is the separating arm.

## KF-C — The pipeline: the Keymap, then `onKeyPress` outermost first, then the field

**Amended by `KF-Q`** (typed characters on a focused field arrive as
`.textInput` and get their own offer before `dispatchTextInput`) **and `KF-R`**
(the ⌘/⌃-key order against commands is measured first).

**Ruling.**

1. **SwiftUI's order, measured.** Every `onKeyPress` on the focused view and
   its ancestors runs **before** a focused `TextField`'s editor: a handled key
   is never typed (K4a), ↑ never moves the caret (K4c), Return never submits
   (K4g); an ignored one lets the field act (K4b, K4d). Ancestors too (K4e,
   K4f). A handled key never reaches a `Button`'s `keyboardShortcut` (K10); an
   ignored one does (K11).
2. **Outermost first.** An ancestor's handler runs before the focused view's
   (K2t; three levels K2v: root, mid, inner), a handled ancestor shadows the
   child (K2, K3, K2s), and on one view the later-written modifier runs first
   (K2w). **MetalUI follows it**: the walk is the key chain (`KF-D`) reversed —
   root → focused — and on one element its handlers last-written first.
   **This is the opposite of `onKey`'s bubble** (innermost first, design spec
   §4.3), which is unchanged: the two are different APIs with different
   authorities (SwiftUI for `onKeyPress`, MetalUI's own design for `onKey`).
3. **The new stage** `dispatchKeyPress` sits **after `dispatchAction` (the
   Keymap) and before `dispatchTextKey` (the field's editing keys)**:

   `Keymap → onKeyPress (root → focused) → field editing keys → onKey bubble
   (focused → root, ControlKeys there) → context-menu key → Button shortcut →
   commands → Tab traversal → onInput`.

   The Keymap stays first: it is MetalUI's window-level command layer, offered
   first as AppKit offers menu key equivalents before `keyDown` (`MN-J`'s
   reasoning); SwiftUI has no Keymap. A `keyUp` (phase `.up`) passes the
   earlier key stages unclaimed as today and reaches this stage, then
   `onInput` if unclaimed.
4. **M5-h is answered by the order**: an `onKeyPress(keys: [.upArrow,
   .downArrow])` on the palette's search field (or on the palette around it)
   claims ↑/↓ before `TextEditing.key` moves the caret; MetalCreator's keymap
   stopgap (`PaletteMove`) can go.

**Cost if wrong.** If a real keyboard on AppKit dispatched innermost first, an
app relying on a container's `.ignored` handler running before its child
would see the reverse. Human check KF-1 confirms the order with a real
keyboard; the probe's synthesized `NSEvent`s go through `NSApp.sendEvent`, the
real path.

## KF-D — The key chain: the focus chain, or with nothing focused the hovered key region's

**Amended by `KF-U`**: the chain feeds the Keymap's contexts, action dispatch
and `onKeyPress` — **not** the `onKey` bubble, which keeps `focusChain`.

**Ruling.**

1. **One chain feeds every keyboard stage that walks one** — the Keymap's
   contexts (`matchKeymap(contextsByLevel:)`), action dispatch, `onKeyPress`
   and the `onKey` bubble: **the focus chain when an element holds focus;
   otherwise the chain of the innermost hovered key region** (`KF-E`); empty
   when neither. The field's editing keys and Tab traversal read the focused
   element as today (no focus, no field; traversal starts from nothing).
2. **Focus wins.** A focused element anywhere — inside or outside the hovered
   region — keeps the keys: a keyboard user's Tab-focused toggle or field
   never loses Space to a canvas under a resting pointer. This is what M5-b
   asks ("Tab from a focused inspector field moves focus") and what M6's
   `Panel` veto was approximating.
3. **How Keymap contexts see it.** `matchKeymap` is unchanged: it receives the
   chain's contexts innermost first, so a region's `keyContext("Graph")` is as
   deep as its position and a `KeyBinding("+", ZoomGraph(), context: "Graph")`
   beats a context-free or `!Panel` binding by `contextDepth`'s existing rule
   (a negated predicate's depth is the outermost level). **A region nested in
   a `Panel` contributor makes `!Panel` false while hovered** — MetalCreator's
   viewport `F` (`!Panel`) is then vetoed over the graph canvas, which today
   (window-wide) it is not. Migration note: bind it to the viewport's own
   region context (`"Viewport"`) or contribute `Panel` on the fields'
   container rather than the panel (spec §8).
4. **The focus chain itself does not move**: `focusedElement`,
   `PaintPass.isFocused`, `@FocusState`, accessibility focus and Tab order are
   untouched; the hover chain never focuses anything.

**Cost if wrong.** If focus should yield to hover (gpui-style "the surface
under the pointer"), an app with a click-focused surface and a hovered
neighbour sends keys to the clicked one. Spec §8 shows MetalCreator's mapping
works without it; a `.hoverKeyRegion(priority:)` parameter is the additive
widening if a request needs it.

## KF-E — `.hoverKeyRegion()`: MetalUI-only, found by the one ranking at key time

**Ruling.**

1. **SwiftUI has none** (K1u: the pointer over an unfocused focusable view
   routes nothing; K1v: a hovered non-focusable region with `onKeyPress` hears
   nothing), and gpui has none. MetalUI-only by ruling, inventory class M.
2. **Spelling**: `.hoverKeyRegion(_ isEnabled: Bool = true)` on
   `StyledElement` (returns `Self`) and on proposal content (merges into the
   `KeyboardModifier` layer, `KF-H`). It makes the element a **key region**: a
   non-opaque pointer region (blocks no click, hover, wheel or gesture) inside
   the disabled, `.hidden()` and `allowsHitTesting` gates.
3. **Hovered** exactly by `onHover`'s rule (`SV-N` item 3): the innermost key
   region on the cover's layer whose hit region contains the pointer and from
   which the cover descends, the cover being `topmostHitbox(in:at:where:)` with
   "opaque, a hover region or a key region" — **the one ranking, never a
   second lookup**. A `Deferred` presentation above covers it; an opaque
   sibling drawn above covers it.
4. **Computed on demand** at a key event (and at a press, item 5) from
   `lastHitboxes` and the last pointer position — never per pointer move — so
   a window with key regions does no extra work while the mouse moves, and a
   window without them does none at all (counted, spec test A24).
5. **A primary press inside a key region clears focus** (the M5-g remedy),
   unless the press lands on a text field or a click-focusable element
   (`KF-F`) inside that region — those take focus in their own stage, with no
   intermediate `nil` (a `@FocusState` sees one change, not two). After the
   press nothing is focused, so the region under the pointer takes the keys
   (`KF-D`). A press outside every region changes nothing (`KF-G`).
6. **No `StateTable` entry, no reserved slot, no identity level on
   `StyledElement`** (one `Handlers` member, `KF-I`).

**Cost if wrong.** If apps want a region's keys while unrelated focus is held,
item 2 of `KF-D` is the line to revisit.

## KF-F — Focus on click: `.focusable(interactions: .edit)` opts in; divergence 94 narrows

**Ruling.**

1. **SwiftUI** (FC1–FC7): a click focuses `.focusable()` (FC1 = F3),
   `.focusable(interactions: .edit)` (FC3) and
   `.focusable().focusEffectDisabled()` (FC4); never
   `.focusable(interactions: .activate)` (FC2, FC7) or `.focusable(false)`
   (FC5); a tap gesture on a click-focusable view both focuses and taps (FC6).
2. **MetalUI**: `FocusInteractions` (`OptionSet`: `.activate`, `.edit`,
   `.automatic`) and `.focusable(_ isFocusable: Bool = true, interactions:
   FocusInteractions)` beside `.focusable(_ isFocusable: Bool = true)` (which
   replaces today's `focusable()`; `.focusable()` still compiles and means the
   same, guard G2). **An interactions set containing `.edit` focuses on a
   primary press** — SwiftUI's answer (FC3). `.activate` does not (FC2,
   aligned). `.automatic` — and so plain `.focusable()` — **does not**:
   divergence 94 stands, narrowed to `.automatic` (SwiftUI's macOS automatic
   is FC1's click focus). Moving 94 would move every existing focusable box's
   click behaviour (focus is a MUST-NOT-MOVE); the opt-in is SwiftUI's own
   spelling.
3. **Mechanism**: a click-focusable element registers a **non-opaque** press
   region (it blocks nothing, `DN-E`'s shape); at a primary `mouseDown`, after
   hover and before the text-field stage, a non-claiming stage
   `focusOnPress` focuses the innermost click-focusable element whose region
   contains the press, on the cover's layer, from which the cover descends —
   the one ranking. It claims nothing, so the press still reaches the arena
   (FC6: focus and tap). A text field inside it then focuses itself in the
   later stage (inner wins). A secondary or other-button press focuses nothing
   (`MN-B`, divergence 110). Disabled, hidden and `allowsHitTesting(false)`
   withdraw the region.
4. A click-focusable element is still a Tab stop (it is `.focusable()`); the
   focus ring remains the element's own to draw (`isFocused`).

**Cost if wrong.** If `.automatic` should click-focus, a one-line change at
item 2 plus divergence 94's retirement — and a migration note for every
`.focusable()` box that would start taking focus on click.

## KF-G — A press elsewhere does not resign a focused field (SwiftUI's answer)

**Ruling.** SwiftUI keeps a focused `TextField` focused across a press on a
plain colour (RS1), a tap target (RS2), a `Button` (RS3) and a drag target
(RS5); only a press on another click-focusable view moves focus (RS4). MetalUI
does the same today and keeps it: **no default resign**, no divergence. M5-g's
remedies are both opt-ins: make the canvas click-focusable (`KF-F`, RS4's
answer), or a key region (`KF-E` item 5, which clears focus and gives the
region the keys). `Window.focus(nil)` from a gesture stays legal. The probe's
run 1 read `focused=false` for RS1/RS2 with every earlier window still alive;
runs 2–11 read the answer above once each arm's hosting view is released —
human check KF-3 confirms it with a real mouse.

**Cost if wrong.** If a real click does resign, MetalUI diverges silently;
KF-3 is the check, and the remedy would be a non-claiming stage in
`focusOnPress`'s place.

## KF-H — Proposal content: one `KeyboardModifier` layer that every keyboard modifier merges into

**Built by lane C** (`KF-W` item 1), on lane A's `Handlers.keyboard`.

**Ruling.**

1. `MetalView`/`GPUSurface` (MetalCreator's viewport and canvas) are proposal
   leaves with no keyboard modifiers today. The proposal spellings of
   `.focusable(_:)`, `.focusable(_:interactions:)`, `.onKeyPress(…)` (all five),
   `.keyContext(_:_:)`, `.focused(_:)`, `.focused(_:equals:)` and
   `.hoverKeyRegion(_:)` return **`KeyboardModifier<Self>`**: a wrapper with no
   layout node, its one child numbered from 0 under its id, one identity level
   for its caller (`HoverModifier`'s recipe), registering one `Handlers` at its
   bounds through `pass.registerHandlers` inside the gates.
2. **On a `KeyboardModifier` the same names return `Self`** (a concrete-type
   extension, preferred by overload resolution): a chain of keyboard modifiers
   is one layer and one id — so focusability, the focus binding, the context
   and the handlers all sit on the focus target, as they do on a
   `StyledElement`. Guard G3 pins it (a nested type does not typecheck).
3. **Order-free on that layer — divergence 185.** SwiftUI's `onKeyPress`
   written inside `.focusable()` never hears (K12); MetalUI's on one keyboard
   layer (and on a `StyledElement`, as before) hears in either order. A
   non-keyboard modifier between them (`.padding`) splits the layers, and the
   K12 rule then holds (the inner layer is a descendant of the focus target).
4. Proposal `.onKey`/`.onAction` are **not** offered (no request; `KF-A`).

**Cost if wrong.** A nested-layer spelling would put focus and handlers on
different ids and silently drop K12-ordered handlers; G3 is the guard.

## KF-I — `Handlers` gains one member, a class box

**Ruling.** `Handlers.keyboard: KeyboardAttachment?` — one final class holding
the `onKeyPress` handlers (written order), the focus interactions and the
key-region flag. One pointer (the 1 MB Windows stack; `Handlers` is copied per
element), nil for every element written before this item. **`Handlers` goes
from 18 to 19 members**: `HandlerShape` (`ModifierTests`) and
`HandlerFingerprint` (`OuterModifierMatrixTests`) each gain the field;
`isKeyTarget` includes `keyboard?.keyPresses` non-empty; `isPointerTarget` is
**not** widened (the press/key-region hitbox is non-opaque, registered by its
own condition as `hasDraggable`'s is). The D2 guard
(`everyHandlerRegisteringSiteSuppressesItsClickWhenDisabled`),
`everyHandlerRegisteringSiteHonoursAllowsHitTesting` and
`everyHandlerRegisteringSiteStillPublishesItsAccessibilityPayload` gain the
`KeyboardModifier` arm.

## KF-J — `onGeometryChange`: a transparent scope, noted in prepaint, run in the lifecycle drain

**Ruling.**

1. **Spelling** (every `ElementGroup`, both vocabularies, like `.onAppear`):
   `onGeometryChange<T: Equatable>(for: T.Type, of: @escaping (GeometryProxy)
   -> T, action: @escaping (T) -> Void)` and the `(_ oldValue: T, _ newValue:
   T)` form, returning `GeometryChangeScope<Self>`. `GeometryProxy` offers
   `size: Size<Pixels>` and `frame(in: CoordinateSpace) -> Bounds<Pixels>`
   (`.local`, `.global` — the window's content space, divergence 139's).
   MetalUI's geometry types, as `HoverPhase` and the spatial gestures use; no
   `safeAreaInsets`, anchors or named spaces (inventory R rows).
2. **SwiftUI's semantics, measured**: one call with the initial value
   **before** `onAppear` (G1; the two-argument form passes old == new), then
   one per changed value — per resize step (G5) — never for an unchanged one
   (G3); a group reports **once, the union** (G6: 88 = 50 + 8 + 30); a
   re-inserted view gets the initial call again (G7); `frame(in: .global)`
   includes an `.offset` written outside it (G4a).
3. **Mechanism**: `GeometryChangeScope` is `LifecycleScope`'s shape —
   identity- and layout-transparent, no node, no `StateTable` slot; in layout
   it records its position key (`$geometry<depth>`, a store key, no
   `noteNamed`) and its content's nodes; in **prepaint** it computes the
   union of those nodes' bounds, the global frame as the bounding box of that
   rect moved by the frame's scroll offset (`Frame.activeOffset`, as
   `registerHandlers` moves a hitbox) under the innermost open effect's
   composed affine (`prepaintEffects.last?.composed`, as accessibility frames
   use it, `Frame.swift` ~1952; so G4a's offset is included, a rotation gives
   the bounding box — unmeasured in SwiftUI), and `size` as the untransformed
   layout size; calls `transform` (pure — it must not write) and notes the
   value into the window's `LifecycleStore`. `endFrame` compares with the
   previous build's value and queues events; **`takeEvents` hands geometry
   events before the lifecycle's** (G1's order). No `Window.swift` change.
4. **Timing**: the events run in `Window.drainLifecycle()` — after the build,
   outside every phase and `withObservationTracking`, under `StateDispatch` —
   so a write from the action costs the drain's one settle build inside the
   same `beginFrame()`: **the first presented frame and the frame presenting
   a resize already carry what the action wrote** (M4-a: a viewport's handle
   labels on the first build and during a live resize). A write that changes
   the geometry again reports on the next frame (divergence 121's one level
   per frame). A headless `renderFrame` runs nothing (`LC-` rule).
5. **Work**: a steady frame calls each scope's `transform` once and runs no
   action (counted, spec test B11).

**Cost if wrong.** If SwiftUI distributed over a group, G6 would have read two
calls; it read one.

## KF-K — `TimelineView`: `.animation` through `noteActiveAnimation`, other schedules through one wake

**Ruling.**

1. **Spelling**: `TimelineView<Schedule: TimelineSchedule, Content>(_ schedule:
   Schedule, @ProposalContentBuilder content: @escaping
   (TimelineViewDefaultContext) -> Content)`; `TimelineViewDefaultContext`
   has `date: Date` and `cadence: Cadence` (`.live`, `.seconds`, `.minutes`).
   `TimelineSchedule` is public with SwiftUI's one requirement,
   `entries(from: Date, mode: TimelineScheduleMode) -> Entries`
   (`Entries: Sequence`, `Element == Date`). Built in:
   `AnimationTimelineSchedule` (`.animation`, `.animation(minimumInterval:
   paused:)`), `PeriodicTimelineSchedule` (`.periodic(from:by:)`),
   `EveryMinuteTimelineSchedule` (`.everyMinute`), `ExplicitTimelineSchedule`
   (`.explicit(_:)`). `mode` is always `.normal`; `cadence` always `.live`
   (T5; MetalUI windows never enter low-frequency mode — not inert, the true
   answer).
2. **`.animation`** (T1): the content is evaluated in every build with
   `context.date` the frame's date, and while present and unpaused the
   element calls **`Frame.noteActiveAnimation()`** every build — never
   `requestAnotherFrame()` — so the display link runs exactly while a live
   timeline is on screen and pauses the frame after it leaves.
   `paused: true` evaluates with the date it first appeared and asks for no
   frame (T2). `minimumInterval` steps the date in whole intervals from the
   first appearance (T3) and still runs the link (the date steps; a build per
   frame is MetalUI's model).
3. **Every other schedule** (T4): a per-position cursor in a window-owned
   `TimelineStore` (`AnimationStore`'s, keyed `$timeline<depth>`, never a
   `StateTable` slot) iterates `entries(from: firstAppearance)`: the content's
   date is **the last entry ≤ now** (the schedule's entry, not the clock —
   T4's 0.00, 0.10, …), and the store schedules **one wake** at the earliest
   next entry across the window's timelines: a main-actor `Task` that sleeps
   and then fires the window's own dirty path (`StateTable.onWrite`, the path
   a `@State` write takes) — from outside every phase. A newer earliest entry
   replaces the pending wake; a build with no timeline cancels it. The
   scheduler is injectable (tests record it; **tests never sleep**).
4. **Dates**: the frame's display-link timestamp mapped to a wall-clock `Date`
   by one offset taken at the store's first use (`Date.now − timestamp`), so
   successive dates differ exactly by tick differences; tests set the clock
   (offset 0: `date == timestamp`).
5. **Portable**: Linux and Windows run the same code; the wake relies on the
   SDL loop draining the main queue each iteration (`SV-H`). No platform
   change.

**Cost if wrong.** A periodic timeline that kept the display link running
would draw every vsync for a clock that changes once a minute; item 3 is why it
does not.

## KF-L — `TimelineView` is identity- and layout-transparent

**Ruling.** Like `LifecycleScope`, a `TimelineView` forwards its caller's
parent and cursor and adds no node: content built inside one keeps the ids it
would have outside it, so wrapping an overlay in `TimelineView(.animation)` to
follow a camera (M4-b (2)) resets no `@State`. Its content builder is
`ProposalContentBuilder`, so it is a `ProposalElementGroup` when its content
is (always, through `LegacyContent`) and an `ElementGroup` everywhere. The
content closure is called once per build in layout (the build is the
evaluation). SwiftUI's `TimelineView` identity is not observable from outside;
nothing here is claimed about it.

## KF-M — The `for`-over-an-opaque-helper failure is a toolchain defect; MetalUI pins it

**Ruling.**

1. **Reproduced** on `c62d6ba` with MetalUI (`ZStack { for t in texts {
   label(t) } }`, `label` returning `some Element` or `some
   ProposalElementGroup`, also in a legacy `Column` and with an explicit
   non-opaque outer type) and **without MetalUI** (`swift-builder-for-opaque.sh`
   A1: a twelve-line builder). A2 (a concrete-returning helper) and A3 (the
   opaque values appended to an array by hand) compile.
2. **Cause**: the result-builder transform declares the loop's accumulator with
   the body block's type; a type naming an opaque result type there reads back
   as a new `some G` nothing determines (Swift forums, "Improved Result Builder
   Implementation in Swift 5.8", post 16). It is decided **before** `buildArray`
   is consulted — a non-generic `buildArray([any G])` fails identically (A4) —
   and a wrapper that still names the type fails (A5). Only erasing **every**
   expression compiles (A6), which no typed builder can do for the loop alone:
   it would erase every statement of every block (`MC-H`'s typed copies, the
   `StackMeter` samples, every pinned type guard). **Not fixed in
   `ProposalContentBuilder` or `ElementBuilder`; the ask's "fix the buildArray
   arm" is refuted by A4.**
3. **What ships**: a `typecheckFile` guard (spec test C1) whose failing arm is
   MetalCreator's spelling — it must fail with the opaque-type diagnostic, so
   a toolchain that fixes the transform reddens it and the note can go — and
   whose separating arms compile: `ForEach(texts, id: \.self) { label($0) }`,
   a helper returning a concrete type (`-> ProposalText`, or a `struct Label:
   Element`), and the inline chain. Doc comments on both builders'
   `buildArray` and `docs/api-overview.md` name the remedies.
   SwiftUI's `ViewBuilder` has no `buildArray` at all (A7); `ForEach` is its
   spelling (A8).

**Cost if wrong.** If a library-side fix exists that A4–A6 did not reach, a
later finding supersedes this; the guard's failing arm then turns green and
says so.

## KF-N — Platforms: no new requirement, no shader, SDL source untouched

**Ruling.** Everything above is in `MetalUI` (portable) and uses what both
platforms already deliver (`keyDown` with `isRepeat`, `keyUp`, pointer
events). **No `PlatformWindow`, `Platform` or `WindowRenderer` requirement**,
no shader or renderer change, no new drawable. `Backends/SDL` sources are not
changed except the demo's opt-in root (lane C wires `METALUI_KEY_FOCUS_DEMO`
into `MetalUISDLDemo`), so that change is built and run in CI's Linux image
(`docker build -t metalui-portable …`, the `metalui-sdl-build-key-focus`
volume). The portable tests (`MetalUICrossPlatformTests`) carry the key
pipeline, geometry and timeline arms that Linux and Windows CI run.

## KF-O — Lanes, gates and acceptance

**Amended by `KF-W`** (the proposal `KeyboardModifier` moves from A to C).

**Ruling.** Three lanes on disjoint files, run one at a time in this worktree
in the order A → B → C (spec §7): **A** keyboard and focus (owns
`Window.swift`, `Focus.swift`, `Handlers.swift`, `Box.swift`,
`FocusState.swift`, `KeyboardShortcut.swift`, `Keymap.swift`, `Frame.swift`
(one condition in `registerHandlers`); new
`KeyPress.swift`, `KeyboardModifier.swift`, `HoverKeyRegion.swift`); **B**
geometry and timeline (owns `Lifecycle.swift`, `AnimationStore.swift`; new
`GeometryChange.swift`, `TimelineView.swift`, `TimelineSchedule.swift`,
`TimelineStore.swift` — **no `Window.swift` or `Frame.swift` edit**, ruled in
`KF-J` item 3 and `KF-K` item 3); **C** the builder guard, the demo, the
docs, the census and the SDL demo wiring. Every lane: the full native suite
unfiltered (2873 at `c62d6ba` plus its own tests), 0 `error:`, only the
SwiftPM deprecation warning, `swift build --build-tests` 0 warnings, each new
typecheck guard mutated red once, every named mutation run on the full suite
with the reddened tests named. Lane C additionally: the fourteen offscreen
images at 0 px against `c62d6ba`, `DemoFrameDeterminismTests`' `Expected.swift`
unedited, both inventory scripts print nothing, the census re-recorded,
`Backends/SDL` built and tested locally and in the Linux image.

## KF-P — Critic's review (2026-10-09): what was re-taken, what could not be

**Ruling.** The committed design (`61265bc`) was attacked against the source
at `c62d6ba`, the MacOSX27.0 SDK's `SwiftUI.swiftinterface` and the probes.

1. **Builder probe re-run**: `swift-builder-for-opaque.sh` A1–A8 twice,
   byte-identical to the recorded lines; arms A9–A13 added and recorded
   (`KF-M` item 4).
2. **SwiftUI probe NOT re-run**: the lock probe read
   `CGSSessionScreenIsLocked = 1` and `displayAsleep main: 1`, so no window arm
   can run (an `NSHostingView` probe under a locked session reads focus and
   key routing wrongly — the designer's run 1 shows how). **Lane A re-runs
   K2t, K2v, K4c and K4a byte for byte before its stage commit** (lock probe
   first); a differing line stops the lane and is re-ruled before code.
3. **Spellings checked against the SDK interface**, line by line: the five
   `onKeyPress` overloads (labels, the single-key `phases:` form without a
   default, the other three `= [.down, .repeat]`), `KeyPress`'s four `let`s,
   `Phases`' four members, `Result`'s two cases, `FocusInteractions`' three,
   `focusable(_: = true)` and `focusable(_: = true, interactions:)` — all
   match the spec. Two differ and are ruled: `onGeometryChange` (`KF-S`) and
   `TimelineView.Context` / `TimelineSchedule.Mode` (`KF-T`).
4. **Defects found and fixed**: typed characters on a focused field never
   reach the key stages (`KF-Q`); the ⌘/⌃-key order against commands and ⌘
   shortcuts is unmeasured (`KF-R`); the SwiftUI spellings of
   `onGeometryChange` and `TimelineView.Context` (`KF-S`, `KF-T`); the hover
   chain would drive the controls' keys (`KF-U`); lane B's gaps (`KF-V`); the
   lane cut and guard G4's missing positive control (`KF-W`).
5. **Re-checked and kept**: `KF-M`'s refutation (item 1 above, A9–A13), every
   source symbol the spec cites (`StateTable.onWrite`, `CoordinateSpace`,
   `Frame.bounds(of:)`, `activeOffset`, `prepaintEffects`, `isOrDescends`,
   `lastHoverRegionCount`, the three `everyHandlerRegisteringSite…` guards,
   `KeyEvent.isRepeat` on both platforms, SDL's arrow keys as `\u{f700}`…),
   the lifecycle drain's settle build before `finishFrame` (`KF-J` item 4),
   no platform requirement, no shader, no C enum touched, demo pixels
   untouched (the section is opt-in). The parallel branches: controls-looks
   adds `$keyframes<depth>` and a depth counter to `AnimationStore` (lane B's
   `timeline` member merges beside it); app-shell is design-only so far.

## KF-Q — Typed characters on a focused text field reach `onKeyPress` (amends `KF-C` item 1)

**Ruling.**

1. **The defect.** `KF-C` item 1 promised SwiftUI's K4a/K4b/K4e/K4f/K2x — a
   handled key "is never typed". But neither platform delivers a focused
   field's printable keystroke as `.keyDown`: `AppKitPlatform.keyDown` hands
   a non-command key to the input context first (`insertText` →
   `.textInput`), and `SDLPlatform` drops a text-producing `KEY_DOWN`/`KEY_UP`
   while `textInputCaret != nil` (the text arrives as `SDL_EVENT_TEXT_INPUT`
   → `.textInput`). `.textInput` is handled by `dispatchTextInput`, long
   before the key stages, so the designed `dispatchKeyPress` (keyDown/keyUp
   only) would never see `z` on a focused field — only the input context's
   commands (↑, ↓, Return, Delete, Escape), which arrive as `keyDown` through
   `doCommand(by:)`. A6–A8 (arrows, Return) would pass and hide it.
2. **Fix.** `dispatchKeyPress` also takes `.textInput(text)` when a text field
   is focused, that field holds **no marked text** (no composition in
   progress, `editState(id)`), and `text` is **exactly one grapheme**: it is
   offered as `KeyPress(phase: .down, key: KeyEquivalent(text), characters:
   text, modifiers: [])` along the focus chain, outermost first, **in a stage
   immediately before `dispatchTextInput`** (for `.textInput` only; key
   events keep `KF-C` item 3's place). `.handled` drops the text — nothing
   typed, no undo entry, no `editedText` change; `.ignored` passes it to
   `dispatchTextInput` unchanged. `.textComposition` and a multi-grapheme
   commit (an input method's) are never offered: the input method owns them.
3. **Text input moves only here, and only when a handler exists**: with no
   `onKeyPress` on the focus chain the walk finds nothing and the event
   reaches `dispatchTextInput` byte for byte as at `c62d6ba`. The editing
   table, the caret (`TI-E`), undo (`TI-G`) and the IME path are untouched.
   This is the ruling that names text input (MUST NOT MOVE).
4. **Divergence 187** (this branch's range): a typed character reaches
   `onKeyPress` on a focused field as `.down` only — a held key's repeats are
   `.down` too (`.textInput` carries no repeat flag) and `modifiers` is empty;
   its release reaches a `.up` handler on AppKit (keyUp bypasses the input
   context) but **not on SDL**, which drops the text-producing `KEY_UP`
   (`SDLPlatform` is not changed, `KF-N`). Pin: A41's SDL-shaped arm.
5. **Tests** (lane A, red against the stub, each mutation on the full suite):
   A38 `aHandledKeyPressSwallowsATypedCharacterInAFocusedField` (K4a: text
   `abc` unchanged after `.textInput("z")`; mutation: delete the `.textInput`
   arm); A39 `anIgnoredKeyPressLetsATypedCharacterIn` (K4b: `z`; mutation:
   treat `.ignored` as claimed on that arm); A40
   `anAncestorsKeyPressHearsTypedCharactersBeforeTheFieldsOwn` (K2x: `anc`,
   `field`; mutation: walk innermost first on that arm); A41
   `aCompositionAndAMultiGraphemeCommitAreNeverOffered` (+ the divergence-187
   pins: repeat read as `.down`, no `.up` from a fake platform that drops it;
   mutation: offer every `.textInput`); A42 `aDigitFilterOnAFieldKeepsOnlyDigits`
   (`onKeyPress(characters: .decimalDigits.inverted) { .handled }`: typing
   `a1b2` leaves `12`) and its portable copy in `KeyPressPortableTests`.

**Cost if wrong.** Without it, SwiftUI's most common `onKeyPress` idiom on a
field (a character filter) silently does nothing on both platforms.

## KF-R — The ⌘/⌃-key order against commands and ⌘ shortcuts is measured before it is built

**Ruling.**

1. **Unmeasured in the design.** K10/K11 used a **plain-key**
   `.keyboardShortcut("k", modifiers: [])`, and K4h's cmd-a ran in a probe
   with no main menu. AppKit offers a ⌘-key to `performKeyEquivalent` (window,
   then the main menu) **before** `keyDown`, where SwiftUI's `onKeyPress`
   plausibly lives, so SwiftUI may run a ⌘-key Button shortcut and a menu
   command **before** `onKeyPress` — the opposite of MetalUI's pipeline,
   where `dispatchKeyPress` precedes `dispatchShortcut` and
   `dispatchCommandShortcut` (and `MN-J` offers ⌘/⌃-keys to the whole
   pipeline before the main menu). A catch-all `.onKeyPress { .handled }`
   would then swallow ⌘S in MetalUI and not in SwiftUI.
2. **Probe arms added**: `swiftui-key-focus.swift` KX1 (a ⌘K `Button`
   shortcut vs a focused `.handled` handler), KX2/KX3 (a main-menu ⌘J item vs
   `.handled`/`.ignored`), gated `KF_PROBE_KX=1` so the recorded 69 lines stay
   byte-identical; compiled, not run (`KF-P` item 2).
3. **Lane A runs and records them first, then builds by this table**:
   - KX2 reads `menu` (no `view:`) → **commands first**: `dispatchKeyPress`
     declines a keystroke `dispatchCommandShortcut` would match (one lookup
     against the same table; the command then runs in its own stage);
     test A43 `aCommandsKeystrokeRunsTheCommandNotOnKeyPress`. Divergence 188:
     the standard native-only items (Quit, Hide, Minimize…) are still offered
     to `onKeyPress` first (`MN-J`'s pipeline-first order; MetalUI cannot see
     the native menu's equivalents).
   - KX1 reads `button` only → the same for a ⌘/⌃-modified `Button`
     shortcut (`dispatchShortcut`'s table); a plain-key shortcut stays after
     `onKeyPress` (K10). Test A44.
   - KX2/KX1 read `view:` first → the designed order stands; A43/A44 pin it
     the other way round (the handler claims; the command/button does not
     run).
   - **Lock never clears during the lane** → the designed order ships, the
     arms are recorded as unrun in the record (§88), label 188 stays unused,
     and the KX run is a named human-check prerequisite (KF-6). Not a silent
     deferral: A43/A44 still pin whatever ships.

**Cost if wrong.** Item 3's first row is one lookup; shipping the other order
unmeasured would be a SwiftUI claim with no probe.

## KF-S — `onGeometryChange` is wider than SwiftUI's on concurrency, on purpose

**Ruling.** The SDK declares `of transform: @escaping @Sendable
(GeometryProxy) -> T` with `T: Equatable, T: Sendable` (`@preconcurrency`).
MetalUI keeps the spec's `T: Equatable` and a non-`@Sendable` transform: it
runs on the main actor in prepaint and reads only the proxy, so `@Sendable`
buys nothing, and the wider signature accepts **every** SwiftUI spelling
(a `@Sendable` closure converts; a `Sendable` `T` is an `Equatable` `T`).
Inventory class **A** with the note; no divergence (nothing SwiftUI accepts is
refused). MetalUI's `GeometryProxy` is `Sendable` where SwiftUI's is
`~Sendable` — wider again. Lane B's compile guard gains an arm writing the
transform as an explicit `@Sendable` closure over a `Sendable` `T` (must
compile).

## KF-T — `TimelineView.Context` and `TimelineSchedule.Mode` exist as SwiftUI names them

**Ruling.** SwiftUI nests the context (`TimelineView<Schedule,
Content>.Context`, with `TimelineViewDefaultContext` a typealias of one
specialization's) and its protocol declares `typealias Mode =
TimelineScheduleMode`; a custom schedule ported from SwiftUI writes `mode:
Mode`, and annotated closures write `TimelineView<…>.Context`. MetalUI keeps
`TimelineViewDefaultContext` as the one struct and adds `public typealias
Context = TimelineViewDefaultContext` on `TimelineView` and `typealias Mode =
TimelineScheduleMode` in `TimelineSchedule`, so both spellings compile and
`.Context.Cadence` resolves. SwiftUI's `@_disfavoredOverload init(_:content:
(Context) -> Content)` is then the same signature and is not added. Lane B's
compile guard gains the two arms (`(TimelineView<PeriodicTimelineSchedule,
ProposalText>.Context) -> Void` and a custom schedule spelling `mode: Mode`,
both must compile); the census gains two A rows.

## KF-U — The hover chain feeds the Keymap and `onKeyPress`, never the `onKey` bubble (amends `KF-D` item 1)

**Ruling.**

1. **The defect.** `KF-D` item 1 had `dispatchKey` (the raw `onKey` bubble)
   walk the key chain. The controls' keys live **in that bubble**:
   `Slider`, `Stepper`, `Toggle`, `Button`, `Picker` and a selectable `List`
   register an `onKey` that consults `ControlKeys.swift`. A key region inside
   a `List(selection:)` row (or `Slider().hoverKeyRegion()`) would then move
   the selection or the value with **nothing focused**, and CLAUDE.md's
   "with nothing focused `onKey` sees nothing" would silently break.
2. **Ruling.** The key chain (focus chain, else the hovered region's) feeds
   **the Keymap's contexts, action dispatch and `onKeyPress`** only.
   `dispatchKey` keeps walking `focusChain` exactly as at `c62d6ba`, so
   `onKey` and every control's keys still need focus. A region's raw keys are
   `onKeyPress` (SwiftUI's API) — the request's own spelling.
3. **Test** A45 `aHoveredRegionDrivesNoControlKeysAndNoOnKey` (a selectable
   `List` whose row holds a key region, nothing focused, pointer on the row:
   ↓ leaves the selection unchanged, an `.onKey` on the region's ancestor
   hears nothing, the region's `onKeyPress(.downArrow)` hears it; mutation:
   `dispatchKey` walks `keyChain`).
4. **A press on a selectable `List` inside a key region** clears focus at the
   press (`KF-E` item 5) and the `List` focuses itself at the release
   (`ClickDispatch`, `DD-Z` item 9): two events, two changes — `KF-E` item
   5's "one change" covers only the press-time stages (text field,
   click-focusable). Recorded, not changed.

## KF-V — Lane B's gaps

**Ruling.**

1. **Divergence 120 extends to `GeometryChangeScope`** (the same transparent
   `ElementGroup` as `LifecycleScope`): a `Self`-returning legacy decoration
   after `.onGeometryChange` does not compile, and it cannot be a window's
   root. Lane C amends row 120; lane B's compile guard pins it (a
   `.onGeometryChange(…).padding(4)` on a `Box` must not compile; `.padding(4)
   .onGeometryChange(…)` must).
2. **Both `TimelineView` entries are pinned** (as B14 does for geometry):
   T14 `theTimelinesTypedAndUntypedEntriesAreEachPinned` — a `TimelineView`
   in a legacy `Column` whose content carries `.flexGrow(1)` is consumed by
   the `Column` (untyped entry, nothing reported), and one in an `HStack`
   keeps its proposal nodes; mutation: route the untyped entry through the
   typed one. **Refuted** (`KF-Y` item 2): that mutation is equivalent — the
   item record is not lost — and the untyped entry's live behaviour is pinned
   by T1u instead.
3. **A `$timeline<depth>` key touched twice in one build** (a `TimelineView`
   whose content takes no slot, followed by a sibling at the same cursor)
   gets an occurrence ordinal (`$timeline<depth>#<n>`, `n` the earlier
   touches this build), so the second never iterates the first's schedule.
   T15 `anEmptyTimelineDoesNotShareItsScheduleWithTheNext`; mutation: drop
   the ordinal.
4. **T9 gets a mutation** (report `.seconds` → T9 reddens); a value pin with
   no named mutation cannot be shown red.

## KF-W — Lanes re-cut; spec test G4 gains its positive control

**Ruling.**

1. **Lane A was too large** (≈ 45 tests, the pipeline, regions, press focus
   and the proposal layer). **The proposal `KeyboardModifier` moves to lane
   C**: `KeyboardModifier.swift`, A5's `KeyboardModifier` arm, A34, A35,
   A36's `KeyboardModifier` arms in the three `everyHandlerRegisteringSite…`
   guards, and guard G3 (renumbered C4–C8 in the spec). Lane A still adds the
   `Handlers.keyboard` member and the `HandlerShape`/`HandlerFingerprint`
   fields. Lanes stay sequential (A → B → C) in one worktree, so C builds on
   A's `Handlers` with no overlap in flight; the demo (lane C) is the
   `KeyboardModifier`'s first consumer.
2. **G4 `keyPressHasNoPublicInitializer`** had no compiling arm: its positive
   control is a fixture reading `press.key`, `press.characters`,
   `press.modifiers` and `press.phase` inside an `onKeyPress` closure (must
   compile); the guard's own arm `KeyPress(phase:…)` must not.

## KF-X — KX recorded: commands before `onKeyPress`, a `Button`'s ⌘-key after it (lands `KF-R` item 3)

**Ruling.**

1. **Measured** (2026-10-09, lane A, screen unlocked — the lock probe printed
   no `CGSSessionScreenIsLocked` line and `displayAsleep main: 0`):
   `KF_PROBE_KX=1` `swiftui-key-focus.swift`, compiled, run twice,
   byte-identical 73 lines, exit 0. The 69 ungated lines are byte-identical
   to the designer's recording, so K2t (`outer, inner`), K2v (`root, mid,
   inner`), K4c (`up,text=z`) and K4a (`f:z[down]`) are re-taken and stand.
   KX1 `view:k[down+cmd]`; KX2 `menu`; KX3 `menu`.
2. **Commands first** (`KF-R` item 3, first row): `Window.dispatchKeyPress`
   declines a `keyDown` that an enabled command shortcut matches — one
   lookup against `commandShortcuts` with the command stage's own
   `KeyboardShortcut.matches`, only when some `onKeyPress` handler is
   registered — and the command then runs in its own stage, unchanged
   (`MN-J`). The handler **never hears** the keystroke, `.handled` or
   `.ignored` (KX3 has no `view:` line). A `keyUp` is not declined
   (unmeasured; the command stage reads `keyDown` only).
3. **A `Button`'s ⌘-/⌃-key shortcut stays after `onKeyPress`** (`KF-R` item
   3, third row for the button: KX1 reads `view:` and no `button`), as a
   plain-key shortcut does (K10). The order in `Window`'s key stages is
   unchanged: keymap → `onKeyPress` → field editing keys → `onKey` →
   context-menu key → `Button` shortcut → commands → Tab.
4. **Divergence 188** (this branch's range) is **used**: the platform's
   native-only menu items, which MetalUI cannot see (Quit, Hide, Minimize,
   Close, the Edit menu's standard actions…), are still offered to the
   pipeline — and so to `onKeyPress` — first (`MN-J`'s pipeline-first order),
   where SwiftUI's main menu runs them first: a catch-all
   `.onKeyPress { .handled }` on a focused view swallows ⌘Q in MetalUI.
   Pin: A43's separating arm (a ⌘-key no command binds reaches the catch-all).
   The row in `docs/divergences.md` is lane C's (with 185–187).
5. **Tests.** A43 is renamed `aCommandsKeystrokeRunsTheCommandNotOnKeyPress`
   and inverted (red against `7d00e5b`: `["all-j", "all-j"]`); mutation: drop
   the decline. A44 `aModifiedButtonShortcutReachesOnKeyPressBeforeTheButton`
   is unchanged (KX1); its mutation is the decline extended to
   `dispatchShortcut`'s table.
6. **A23b's mutation (delete §4.3 step 1, the text-field early return in
   `focusOnPress`) is equivalent and stays** (`LR-X`: the green mutant is a
   correct spelling). The text stage directly after it claims every press
   step 1 matches, with the same `topmostOpaqueHitbox` lookup, and
   `Window.focus(_:)` is a plain assignment: without step 1 a press on a field
   inside a key region writes `focus(nil)` then `focus(field)` within one
   input event, before any frame reconciles `@FocusState` — no observer sees
   the intermediate `nil`. Step 1 is kept as the cheaper path (no region
   walk). Measured on the full suite: nothing reddened but the five
   lock-dependent `AppKitPresentationTests` (see item 8).
7. **A2's mutation** is spelled as the spec names it — the walk iterates every
   id that registered a handler, ignoring the chain — not "every handler at
   each chain level", which keeps an empty chain empty and leaves A2 green
   (measured first, recorded as an instrument error, then re-run).
8. **The screen locked mid-run** (lock probe: `CGSSessionScreenIsLocked = 1`,
   `displayAsleep main: 1` from mutation A23a on): from there every
   mutation run also reads the five `AppKitPresentationTests` sheet tests red
   (`appKitCancelledDialogArrivesAsQueuedInput`,
   `appKitDismissPresentationEndsTheSheetAndAnswersNothing`,
   `appKitOpenDialogIsASheetWithTheDeclaredTypes`,
   `appKitSaveDialogCarriesTheNameTypesAndExportPrompt`,
   `appKitSecondDialogWhileASheetIsUpAnswersFalse`) — the known
   locked-screen failure, green on the unmutated suite with the screen
   unlocked (2926 passed); they are not counted as reddened.
9. Human check KF-6's KX prerequisite is met; it stays a look on a real
   menu bar (a native item's equivalent), which no test sees.
10. **Lane A review fixes** (2026-10-09; the verifier's mutations V1, V4, V9
    reddened nothing on the full suite at `4b80b9d`). Three tests close the
    holes: A21 gains its presentation arm (a key region is not hovered
    through a popover declared inside it — mutation V1, drop `box.layer == cover.layer`
    in `hoveredKeyRegion`); A31b
    `aPressOnAnOpaqueSiblingAboveAKeyRegionChangesNoFocus` (mutation V4,
    drop `cover.id.isOrDescends(from: box.id)` in `focusOnPress`); A31c
    `aPressOnAKeyRegionsOwnPopoverChangesNoFocus` (mutation V1′, drop
    `box.layer == cover.layer` in `focusOnPress`); A26b
    `focusableFalseRegistersNoFocusableAndALaterCallReplacesAnEarlierOne`
    (mutation V9, `isFocusable = true` regardless of the argument, run once
    per overload). Each test was green unmutated. Measured at `ab6871f`,
    each on the full unfiltered native suite (unmutated: 2929 tests in 3
    suites passed, the `FR-J` line present; `git status --short` clean
    after each restore):
    - V1 (`HoverKeyRegion.swift` `hoveredKeyRegion`, the layer test
      dropped): reddened only
      `aKeyRegionUnderAnOpaqueSiblingOrAPresentationIsNotHovered`.
    - V1′ (`focusOnPress`, the layer test dropped): reddened only
      `aPressOnAKeyRegionsOwnPopoverChangesNoFocus`.
    - V4 (`focusOnPress`, the cover-descends test dropped): reddened only
      `aPressOnAnOpaqueSiblingAboveAKeyRegionChangesNoFocus`.
    - V9a (`Box.swift` `focusable(_:)`, `isFocusable = true`): reddened only
      `focusableFalseRegistersNoFocusableAndALaterCallReplacesAnEarlierOne`.
    - V9b (`KeyPress.swift` `focusable(_:interactions:)`, `isFocusable =
      true`): reddened
      `focusableFalseRegistersNoFocusableAndALaterCallReplacesAnEarlierOne`
      and `aPressDoesNotFocusPlainOrActivateFocusables` (its `#require` on
      three focusables). **A popover written on the region's
    own element does not separate the layer test**: its content does not
    descend from the region's id, so the cover-descends test already
    excludes it (measured: green under V1); the arm declares the popover on
    a child inside the region, as the verifier's probe did.
11. **Three guards are equivalent mutations and stay** (`LR-X`, beside item
    6; they are **not** pinned, and the record must not say they are):
    - V2, `!hoverIsSuppressed` in `hoveredKeyRegion`: the drawn alert is
      modal and the in-window menu session claims every `keyDown`/`keyUp`
      (`dispatchMenuSession`) earlier in the pipeline, and `keyChain` is
      `hoveredKeyRegion`'s only caller — whenever hover is suppressed no key
      reaches the lookup. Kept as the hover rule's own statement (the same
      condition the hover set reads), so a later key stage ahead of the
      menu cannot route keys under a suppressed hover.
    - V7, `keyboardHiddenDepth == 0` in the key/press region gate
      (`Frame.registerHandlers`): `disablingHitTestingIfHidden` is the only
      place that raises it, and it always raises `hitTestingDisabledDepth`
      with it. Kept to mirror the hover and pointer regions' gates.
    - V3, `pointerHandlers.keyboard = nil` (`KF-I`'s strip): the opaque
      pointer box has the same id and region as the key/press region and
      narrower-or-equal gates, so every lookup that walks
      `handlers.keyboard != nil` picks the same ids either way. Kept so each
      element's keyboard box is on exactly one hitbox.
12. **Red-first provenance.** The red runs for A18–A45 are the implementer's
    (against the stub `8e83342`, and A43's against `7d00e5b`); the verifier
    did not re-take them. Its own mutations V5, V6, V8, V10 and V11 reddened
    named tests, which shows those instruments can fail. A21's presentation
    arm, A26b, A31b and A31c were added green (they pin shipped behaviour);
    their failing runs are their mutations'.

**Cost if wrong.** A catch-all `onKeyPress` on a canvas would swallow every
app command's ⌘-key — MetalCreator's palette and viewport both carry one.

## KF-Y — Lane B review: the clock's first offset, two equivalent mutations, two new pins

**Ruling.**

1. **Amends `KF-K` item 4.** The display-link clock offset is taken at the
   **first nonzero timestamp**, as `Date.now − timestamp`, not at the store's
   first use: a window's first frame is drawn before its first tick and
   carries timestamp 0, which is not on the link's timebase, so an offset
   taken there would put every later date `timestamp` seconds in the future.
   Until the offset is taken, a date is the wall clock. Tests that set the
   offset (0) are unaffected. Pin: T16
   `aZeroTimestampFrameDoesNotFixTheClockOffset` (no clock override, ticks 0
   then 5000, the last date within 60 s of now); mutation Tx: delete
   `guard timestamp != 0 else { return now }` in `TimelineStore.date(at:)`.
2. **`KF-V` item 2's premise is refuted.** Routing `TimelineView`'s untyped
   entry through its typed one is **equivalent** (`LR-X`): the `.flexGrow(1)`
   box T14 places inside it is wrapped in `LegacyContent`, whose typed entry
   carries the item record to the enclosing `Column` unchanged, so nothing is
   lost or reported (full suite at `e540c60`: 2963 passed, nothing reddened).
   T14 stays as a value pin of both entries. The untyped entry's **live**
   behaviour was unpinned (mutation T1u, `noteActiveAnimation()` dropped in
   `requestGroupLayout` only, reddened nothing): T1u
   `aTimelineInALegacyColumnKeepsTheLinkRunning` pins it (`.animation` in a
   legacy `Column`, four ticks, four dates, no pause).
3. **Two documented behaviours gain pins.** T5b
   `anEqualEarliestEntryKeepsThePendingWake` (period 1, redraws at 0, 0.2,
   0.4: one wake, no cancel; mutation T5b: delete
   `guard pendingWake?.date != earliest` in `TimelineStore.endFrame()`); B15
   `geometryActionsRunChildrenFirst` (an inner and an outer
   `.onGeometryChange` on one rectangle with an `.offset` between — a
   two-layer chain, `OM-AD` — run `inner, outer`; mutation Bx-order-forward:
   sort `closeGeometry`'s events ascending).
4. **The depth in `$geometry<depth>` separates nothing** (`KF-J` item 3):
   two scopes stacked at one position are kept as two entries by
   `LifecycleStore.noteGeometry`'s occurrence ordinal, in a stable prepaint
   order. Mutation Bx-depth (`$geometry\(depth)` → `$geometry0`) reddened
   nothing on the full suite at `e540c60` (the five lock-dependent
   `AppKitPresentationTests` sheet tests aside, which fail unmutated on a
   locked screen) — **equivalent** (`LR-X`). The depth stays, as `LC-C` item
   2's spelling; `GeometryChangeScopeLayout.key`'s comment says so.
5. **Measured** (2026-10-10, `2ed2e5e`, native build, full unfiltered
   `--no-parallel` suite, screen locked): unmutated 2967 tests, only the five
   lock-dependent `AppKitPresentationTests` sheet tests failing, the
   `FR-J no-argument frame: succeeded=` line present. Each mutation, restored
   from a copy (tree clean after each), reddened exactly one test beyond those
   five: T1u → `aTimelineInALegacyColumnKeepsTheLinkRunning`; Tx →
   `aZeroTimestampFrameDoesNotFixTheClockOffset`; T5b →
   `anEqualEarliestEntryKeepsThePendingWake`; Bx-order-forward →
   `geometryActionsRunChildrenFirst`.

## KF-Z — Lane C: the contextual-type overload, and a shortcut-modified Return in a `TextEditor`

**Ruling.**

1. **A contextual type can select the generic overload** (amends `KF-H`
   item 2's guard). On a `KeyboardModifier` the keyboard modifiers return
   `Self` and overload resolution prefers them, so a chain an app writes with
   no contextual type is one layer. But a chain annotated with the nested
   type — `let x: KeyboardModifier<KeyboardModifier<MetalView>> = MetalView
   { … }.focusable().hoverKeyRegion()` — **compiles**: the annotation selects
   `ProposalElementGroup`'s `hoverKeyRegion` for the last call (measured
   against the lane C stub: `G3`'s separating arm as the spec wrote it
   compiled, `negative succeeded=true`). Nothing an app writes by accident
   reaches it, and excluding a type from a generic extension is not
   expressible in Swift. Guard C8 therefore infers the chain first and
   converts the inferred value: to `KeyboardModifier<MetalView>` it compiles,
   to the nested type it does not (`cannot assign value of type
   'KeyboardModifier<MetalView>'`).
2. **A Return with the platform's shortcut modifier is not an editing key in
   a `TextEditor`** (MetalCreator CM-a; names *text input* from the
   must-not-move list). At `c62d6ba` a focused `TextEditor` inserted a line
   break for ⌘↩ (⌃↩ off macOS) exactly as for Return, so the key never reached
   `onKey`, a `Button`'s `.keyboardShortcut(.return, modifiers: .command)`,
   the app's commands or `Window.onInput`. Now `TextEditing.handleKey`'s
   multi-line branch declines Return (and Enter, `\u{3}`) when the modifiers
   contain the shortcut modifier (`.command` on macOS, `.control` elsewhere —
   the same choice as its ⌘A/⌘C/⌘V table): the key passes on through the
   later stages. Plain Return, ⇧↩ and ⌥↩ still insert a line break (`TI-H`).
   A `TextField`'s Return (submit) is unchanged. **The commit spelling** is
   `.onKeyPress(keys: [.return]) { press in press.modifiers.contains(.command)
   ? commit() : .ignored }` on the `TextEditor` (it runs before the field's
   editing keys, `KF-C`); a declined ⌘↩ now reaches the window. MetalUI's own
   rule — SwiftUI's and `NSTextView`'s ⌘↩ are unmeasured (no probe claim is
   made). Pins: `aTextEditorsOnKeyPressTakesCommandReturnAndPlainReturnStillBreaksTheLine`
   and `aDeclinedCommandReturnInATextEditorReachesTheWindowsOnInput` (red at
   the lane C red commit: `m.log → ["heard"]`, `m.text → "ab\n"`).
   **Migration**: an app that relied on ⌘↩ (⌃↩) inserting a line break in a
   `TextEditor` binds it with `onKeyPress` and inserts the break itself.
3. **The concrete-helper arm of guard C1** is a `Component` whose content is
   proposal (`struct Label: Component`), the spelling an app writes; the
   spec's `struct Label: Element` would need the four `Element` requirements
   by hand. Its fixtures use `.offset(x:)`, not `.padding(2)` (the proposal
   `padding` takes `Edges`; the first draft failed for that, not the opaque
   type).

## KF-AA — Lane C review: the effect-sharing pin, C10's mutations, the commit spelling off macOS

**Ruling.**

1. **A `KeyboardModifier` follows an effect written inside it** (`GX-P`
   item 1; names *hit testing* from the must-not-move list, which does not
   move — this pins what lane C built). Its `prepaint` registers through
   `frame.sharingRegistrationsWithEffects`, so the press-focus hitbox and the
   key region sit where the content is drawn. At review nothing pinned it:
   M14 (call `pass.registerHandlers` directly, outside the sharing) passed
   the full suite (2975). New pin C12,
   `aKeyboardLayerAfterAnOffsetFollowsItForPressAndHover`: a 40-point
   `Rectangle` `.offset(x: 60)` in a 200 window; a press at (100, 100)
   focuses nothing, one at (160, 100) focuses it (`.focusable(interactions:
   .edit)`); with nothing focused a `.hoverKeyRegion()` hovered at (100, 100)
   claims no key and at (160, 100) claims one. **M14 on the full unfiltered
   native suite (2976): reddens only C12** (4 issues — the untransformed
   press focused, the drawn-centre press did not, the untransformed hover
   claimed the key, the drawn-centre hover did not).
2. **C10's mutations, measured.** Since item 2 of `KF-Z` the editor declines
   ⌘↩ itself, so moving `dispatchKeyPress` after `dispatchTextKey` (M9)
   alone leaves the handler hearing ⌘↩ after the text stage: neither C10
   test reddens (the reviewer's run; M9 alone reddens the four `TextField`
   order tests named below). Deleting the shortcut-modified Return arm in
   `TextEditing.key` (M8) alone reddens only
   `aDeclinedCommandReturnInATextEditorReachesTheWindowsOnInput`. The
   handled test's mutation is **M13 = M8 + M9**; on the full suite (2976)
   it reddens exactly `aTextEditorsOnKeyPressTakesCommandReturnAndPlainReturnStillBreaksTheLine`,
   `aDeclinedCommandReturnInATextEditorReachesTheWindowsOnInput`,
   `onKeyPressOnAFocusedTextFieldClaimsUpArrowAheadOfTheField`,
   `portableOnKeyPressOnAFocusedTextFieldClaimsUpArrowAheadOfTheField`,
   `anIgnoredKeyPressLetsTheFieldEdit` and `aHandledReturnDoesNotSubmitTheField`
   (11 issues). The test's doc comment and spec row C10 now say so.
3. **The commit spelling is platform-correct** (amends `KF-Z` item 2's
   spelling). The editor declines the platform's shortcut modifier with
   Return — `.command` on macOS, `.control` on Linux and Windows — and
   MetalUI exposes no public constant for it, so the documented spelling
   tests an app-side `commitModifier` chosen by `#if os(macOS)`:
   `.onKeyPress(keys: [.return]) { press in press.modifiers.contains(commitModifier)
   ? commit() : .ignored }`. Testing `.command` alone never commits off
   macOS. `TextEditor`'s doc comment, `docs/api-overview.md` and
   `docs/migration.md` carry it.
4. **The lane C count is 2975** (the implementation commit's message said
   2974); with C12, 2976.

## KF-AB — Keys during an IME composition (Alloy G14, record 247)

Next unused id: `KF-AC`.

1. **macOS follows AppKit's input-context-first order, and `Window` adds no gate.** `MetalHostView.keyDown` offers a non-⌘ key to `inputContext.handleEvent` while text input is on, so a key the real IME consumes (candidate ↑/↓, Esc cancelling) never reaches `onInput`. A key the IME declines reaches `Window`, and SwiftUI delivers such a key to `onKeyPress` with marked text present: probe `docs/probes/swiftui-onkeypress-marked-text.swift` (marked text in the field editor, ↓ and Esc posted, both heard). **Limit: no real IME was attached**, so the probe shows delivery of a declined key, not what a real IME consumes. A `Window`-level gate would make macOS diverge from SwiftUI; pinned by `aKeyThatReachesWindowDuringACompositionStillReachesOnKeyPress`.
2. **SDL suppresses keys while composing.** SDL sends key events and `TEXT_EDITING` separately, so keys the IME consumes still arrived. `SDLWindow` keeps `isComposing` (non-empty `TEXT_EDITING` text since the last commit, cancel or text input off) and does not forward a key-down or key-up without control or command (`SDLWindow.suppressesKey(composing:modifiers:)`). Neither the Keymap nor `onKeyPress` nor the field sees them; they resume after the composition ends.
3. **Rejected: `KeyPress.isComposing`.** A property would leave every handler to remember to check it, and SwiftUI has none.

## KF-AC — `onKeyPress` on any `ElementGroup` (Alloy; record 316)

Next unused id: `KF-AD`.

1. **The five SwiftUI spellings exist on every `ElementGroup`.** `onKeyPress(_:action:)`, `(_:phases:action:)`, `(keys:phases:action:)`, `(characters:phases:action:)` and `(phases:action:)` in `ElementGroupKeyPress.swift`. A helper returning `some ElementGroup`, a `Pair`, a `ForEach` or a scope (`Box().environment(…)`) can write `.onKeyPress`, as a SwiftUI `View` can. Class A.
2. **One layer, the legacy wrapper's.** Each wraps the group once in `_wrap(ModifierLayer(style: Style()))` — a `ModifiedElement<LayerBase>`, one node and one identity level, what `.padding(0)` makes — and calls the layer's own `StyledElement.onKeyPress`. The result is a `StyledElement`, so every later keyboard modifier (`onKeyPress`, `.focusable()`, `.keyContext`, `.focused`) joins that one layer (`KF-H` item 2's rule, reached through `ModifiedElement` rather than `KeyboardModifier`, which needs a proposal content with one native child). Only the first call on a plain group is the new overload.
3. **Overload resolution is unchanged for existing conformers.** `StyledElement` (returns `Self`), `ProposalElementGroup` (`KeyboardModifier<Self>`) and `KeyboardModifier` (`Self`) are refinements of, or more specific than, `ElementGroup`, so their own spellings win; a legacy `ModifiedElement` is a `StyledElement` and returns `Self`. Pinned by `existingConformersKeepTheirOverload` (each is an `accept(_, as:)` compile-time type assertion).
4. **Routing: handlers sit on the group's layer, which is an ancestor of whatever inside holds focus.** The group does not take focus (`focusable(_:)` is separate, as on a `StyledElement` and in SwiftUI): it hears a key while a descendant is focused, with `KF-C`'s order — outermost first, so the group's handler runs **before** a focused descendant's, and a `.handled` answer from the group shadows the descendant (the existing `StyledElement` order, unchanged; SwiftUI's own order for an ancestor `onKeyPress` is the same reading of K2v). With nothing focused it hears nothing (K1s), except through `hoverKeyRegion` as on any element.
5. **Cost.** A group of N members now sits inside a layer with a default flex-row `Style`, as under `.padding(0)`; members keep their order and ids shift one level under the layer's id, as for any wrapper modifier. (A proposal chain no longer reaches this: `KF-AD`.)

## KF-AD — `onKeyPress` on a proposal chain joins the chain (Alloy; record 319)

Next unused id: `KF-AE` (used by the next ruling).

1. **The finding.** `onKeyPress` on a proposal group (`VStack { … }.frame(…)`, and a `LifecycleScope` over one: `.onChange`) returned `KeyboardModifier<Self>` (`KF-H`), an `Element`: one more group member entered and counted (`Frame.elementRequests`) on every frame, where a chain's own layers (`.frame`, `.padding`, …) are entered once for the whole chain and cost none. It was not a retention bug: nothing is retained without `.equatable()`, a wrapper inside a retained subtree is skipped with its subtree, and a `.frame` written after the same scope costs the same request. The legacy path never paid (a `StyledElement` chain, also through a scope by `ES-A`, takes `onKeyPress` on its own layer).
2. **The fix: fold.** `LayoutModifier.keyboard(KeyboardLayer)` is a chain layer with no layout node and no paint, one identity level (what the `KeyboardModifier` it replaces was), registering the written handlers at its bounds through `sharingRegistrationsWithEffects`. The five `onKeyPress` spellings on `_KeyPressFolding` (a proposal `ModifiedContent` chain; a `LifecycleScope` over one, which forwards inside and stays transparent) return `Self`: the handler joins the chain's outermost layer when that is a keyboard layer, else adds one. Order, phases, filters and the later-written-first rule on one layer are `KF-B`/`KF-C`/`KF-H`'s; the layer does not make the chain focusable. The ids of everything below are unchanged (the layer sits where the `KeyboardModifier` sat).
3. **A `KeyboardModifier` over a folded chain owns its handlers.** `.focusable()`, `.keyContext`, `.focused`, … still return `KeyboardModifier<Self>`, which is the focus target; a handler layer inside it would not be on the focus chain, so `KeyboardModifier.requestProposalLayout` takes the outermost keyboard layer's handlers into its own (written order, the inner first) and leaves the layer empty and registering nothing. `onKeyPress(a).focusable()` therefore still hears `a` when focused, as one `KeyboardModifier` layer did (divergence 185).
4. **Overload resolution.** The `ProposalElementGroup` and `ElementGroup` spellings are `@_disfavoredOverload` (both, so their order against each other is `KF-AC` item 3's): without it a two-call chain `x.onKeyPress(a) { }.onKeyPress(b) { }` was ambiguous between the fold and `KeyboardModifier`'s own member. Receivers that are not a chain (`MetalView`, `GPUSurface`) have only those two and are unchanged.
5. **What still costs a request.** A plain `ElementGroup` that is no chain and no `StyledElement` (a `ForEach`, a `Pair`, a helper over those) keeps `KF-AC`'s one legacy layer: it is a layout node and has no chain to join. Other transparent wrappers (`.accessibilityElement`, `.accessibilityIdentifier` on proposal groups) are `Element`s of their own and also still wrap; folding into them is not done here.

## KF-AE — `onKeyPress` in generic code folds too (Alloy; record 321)

Next unused id: `KF-AF`.

1. **The finding.** `KF-AD`'s fold is chosen by overload resolution on the receiver's static type. Inside `extension ElementGroup { func handlers() -> some ElementGroup { self.onKeyPress(…) } }` the compiler sees only `ElementGroup`, so it took `KF-AC`'s wrapper (`_wrap(ModifierLayer(…))`): one more counted element request on every steady frame (`Frame.elementRequests`; Alloy measured +1 for each call-site shape: a proposal chain ending in `.accessibilityElement(children:).accessibilityIdentifier(…)`, and one holding an `OverlayModifier` over an `EquatableComponent`). Reproduced in-repo at 2275d2a0: +1 for an accessibility wrapper, +1 for an overlay, +1 for a lifecycle scope over a chain. A SwiftUI `extension View { func x() -> some View }` costs nothing.
2. **The fix: dispatch dynamically.** `ElementGroup` gains an associated type `KeyPressed` (default `ModifiedElement<LayerBase>`, `KF-AC`'s wrapper) and a requirement `_addingKeyPress(_: KeyPressRegistration) -> KeyPressed`, with the default implementation `KF-AC` had. The `ElementGroup` `onKeyPress` spellings now return `KeyPressed` and call the requirement, so a generic call reaches the conformer's own witness at run time. Conformers that own a layer return `Self`-shaped types: `ModifiedContent` (either vocabulary; through `ModifierLayerKind._addingKeyPress`: a legacy chain's outermost layer, a proposal chain's `keyboard` layer, `KF-AD`), `LifecycleScope<C>` (`LifecycleScope<C.KeyPressed>`, still transparent), `AccessibilityModifier` (its own `Handlers.keyboard`, registered at its bounds like a `KeyboardModifier`, not focusable) and `OverlayModifier` (its own handler list, registered at its bounds before both sides prepaint). Every other conformer keeps the default wrapper.
3. **Why not the alternatives.** Making the wrapper transparent at build time (registering on the content's outermost layer when built) would need the wrapper to know its content's layer kind at run time through casts and would still change identity for a content with none; the protocol requirement keeps the choice in the type that owns the layer. A retained or replayed wrapper does not remove the request (an unchanged frame still enters the member). The return type is the only API change (item 5).
4. **Non-generic parity.** `AccessibilityModifier` (and `OverlayModifier` when both sides are proposal content) now take `onKeyPress` as a `_KeyPressFolding` / own layer with `Self` back, as `KF-AD`'s chain does: written directly, an accessibility modifier no longer costs the `KeyboardModifier` request either. A `KeyboardModifier` written over either (`.focusable()`) takes the handlers, as over a folded chain (`KF-AD` item 3; `KeyboardLayerHolder`).
5. **API.** `ElementGroup.onKeyPress`'s return type is `KeyPressed`, where it was `ModifiedElement<LayerBase>`: generic code that named the old type must use `G.KeyPressed` (or `some ElementGroup`); concrete receivers named in `KF-AC` item 3's list (`Pair`, `ForEach`, a transparent scope over a non-`StyledElement`) are unchanged. For a `LifecycleScope` over a group with no layer, the wrapper now sits inside the scope rather than outside it (same number of identity levels).
6. **Still costs.** A receiver with no layer (`Pair`, `ForEach`, `EquatableComponent`, a user's group) takes `KF-AC`'s one wrapper (one element, as before). Scope types other than `LifecycleScope` (`TransactionScope`, `CoordinateSpaceScope`, `GeometryChangeScope`, `GlassTagScope`) keep the default wrapper.

## KF-AF — a modifier after a lifecycle scope over a chain joins the chain (Alloy; record 352)

Next unused id: `KF-AG`.

1. **The finding.** On `CodeView…suggestionOverlay(…).onKeyPress(…).onDisappear(…).frame(…).accessibilityIdentifier(…)` a keystroke frame cost +1 element request against the chain without the two handlers; each handler alone before the `.frame` cost 0, both (either order) cost +1, both after the `.frame` cost 0. Reproduced in-repo at 49630aaf (suggestion overlay open, 400 x 200 view): 7 requests with neither, 7 with either alone, **8 with both**, steady and keystroke alike. **Cause:** `onKeyPress` on a group with no layer of its own (a `PopoverModifier`) makes one wrapper chain `ModifiedContent<_, ModifierLayer>`; `onDisappear` then makes a `LifecycleScope` over it; a wrapper modifier after that (`.frame`, `.padding`) went through `LifecycleScope`'s default `_wrap`, which starts a **second** chain around the scope (`ModifiedContent<LifecycleScope<ModifiedContent<…>>, ModifierLayer>`), where the same modifier on the chain alone appends a layer. One more entered element, counted every frame. Not the `onKeyPress` fold itself: it joins through a scope correctly (`KF-AD`), and the proposal vocabulary had the same shape (`.frame(…).onChange(…){…}.padding(…)`).
2. **The fix.** `LifecycleScope` is transparent to a chain: `LayerBase`/`ProposalBase` of `LifecycleScope<C>` are `LifecycleScope<C.LayerBase>`/`LifecycleScope<C.ProposalBase>`, and its `_wrap`/`_wrapLayout` hand the layer to its content's new requirement `_wrapInScope(_:scope:)`/`_wrapLayoutInScope(_:scope:)` (default: scope the group, wrap that; `ModifiedContent`: keep its layers, put the scope around its base, add the layer on top; a scope over a scope nests the writes). A scope over a chain followed by a wrapper modifier is therefore one chain over a scope over the base. The write is carried in an opaque `LifecycleScopeRegistration` (precedent `KeyPressRegistration`). The chain's type (and the scope's own return types: `onDisappear` and the others still return `LifecycleScope<Self>`) are unchanged; only what a **wrapper modifier after** a scope over a chain returns changes, from a chain around the scope to the chain over the scope.
3. **Semantics kept.** Handler order and dispatch (`KF-C`: ancestor first, the later-written first) and each scope's write, store key order and presence (`LC-C`, `LC-F`) are untouched: the scope still registers the nodes of its content (the layers of a chain it used to hold now sit outside it; presence is membership of a build, not a node span, and a span matters only to `ViewThatFits`). **Identity:** a chain written as above has one identity level fewer than before (the second chain's), so the content under it moves one level, as `KF-AD` item 5 did for a group wrapper; `@State` under such a chain is keyed afresh across the upgrade only. A scope over a non-chain group is as before (the wrapper is the one chain either way).
4. **Cost.** The Alloy chain: 7 requests steady and keystroke for neither handler, each alone, both in each order and both after the frame (`HandlerChainFoldCostTests`); a legacy chain 2, a `Pair` with one handler 3, a proposal chain 3, each equal to its twin without the scope (`ElementGroupKeyPressCostTests` A, B). Before: both-before-frame 8, 3 vs 2, 4 vs 3, 4 vs 3. Class `M`, no divergence.

## KF-AG — a shortcut's display text (Alloy; record 355)

1. **The finding.** `MenuPanel.shortcutText` upper-cased a shortcut's key, so a named key (AppKit's private-use characters: the arrows, Home, F1...) drew as a blank box in a drawn menu, and an app had no public way to show a shortcut (a settings list, a palette row, a tooltip). SwiftUI has no API: the system draws menu shortcuts (class M).
2. **API.** `KeyboardShortcut.Platform` (`.macOS`, `.linux`, `.windows`; `Hashable`, `Sendable`, `CaseIterable`) with `static var current` (compile-time `#if`, the conditions of `Modifiers.primary`, `TextEditing.platform` and `MenuPanel.superKeyName`: Apple is `.macOS`, Windows `.windows`, else `.linux`) and `primaryModifiers` (`.command` on macOS, `.control` elsewhere); `KeyboardShortcut.displayText` (equal to `displayText(for: .current)`) and `displayText(for:)`. Alloy's `TextEditing.Platform` spelling is declined: that type is internal and has no Windows case.
3. **One formatter.** `ShortcutText.format` is called by `KeyboardShortcut.displayText(for:)` and `MenuPanel.shortcutText`, so a drawn menu and an app's own text cannot differ. Modifier order is `SG-B` item 5's: macOS `⌃⌥⇧⌘` then the key, no separators; elsewhere `Ctrl+Super|Win+Alt+Shift+Key` (Super on Linux, Win on Windows).
4. **Key names.** macOS: Return `↩`, Escape `⎋`, Tab `⇥` (also ⇧Tab's `U+0019`), Space `Space`, Delete `⌫`, forward delete `⌦`, arrows `↑↓←→`, Home `↖`, End `↘`, Page Up/Down `⇞`/`⇟`, Clear `⌧`. Linux and Windows: `Enter`, `Esc`, `Tab`, `Space`, `Backspace`, `Delete`, `Up`, `Down`, `Left`, `Right`, `Home`, `End`, `Page Up`, `Page Down`, `Clear`. F-keys (`U+F704`...`U+F726`) are `F1`...`F35` on every platform. Any other key is upper-cased only when the result is still one character (`ß` stays `ß`).
5. **Modifiers are shown as stored.** `.primary` resolves when the code is compiled, so another platform's text of a `.primary` shortcut shows the host's modifier (a Mac host's `.linux` text of a `.primary` shortcut reads `Super+P`). `Platform.primaryModifiers` builds another platform's shortcut.
6. **Cost and class.** No view structure changes: the drawn menu's row cost tests are unchanged. Class M, no divergence. The drawn menu's text changes only for a named key (a box before, the glyph or name now).
## KF-AL — a shifted shortcut matches one way on every platform; ⇧Tab; the ⇧⌘P confirmation (Alloy; record 356)

Next unused id: `KF-AH` (`KF-AH`..`KF-AK` are reserved by the later PRs of the shortcut design).

1. **The finding.** Alloy's palette #3 binds ⇧⌘P / Ctrl+Shift+P. On SDL it already works: `[.primary, .shift]` "p" runs once on the host's primary + Shift + P whether or not a `TextField` is focused (the key carries Ctrl/⌘, so it is not text), the event is "p" ignoring modifiers and "P" as characters, an explicit `[.control, .shift]` runs on every host, and plain primary+P and primary+Alt+Shift+P do not (`SDLShiftShortcutTests`). AppKit's "P" with [⌘, ⇧] already matched (lower-cased compare).
2. **⇧Tab.** AppKit reports ⇧Tab as `charactersIgnoringModifiers` "\u{19}"; `Window`'s traversal and `CodeEditing` read it, `KeyboardShortcut.matches` did not, so `KeyboardShortcut(.tab, modifiers: .shift)` could never fire on AppKit. `matches` now reads "\u{19}" as "\t". Class A *if* SwiftUI fires `.keyboardShortcut(.tab, modifiers: .shift)` on ⇧Tab: probe P3 could not be observed by an agent (a SwiftUI shortcut needs a key window and a real key event), so it is **unconfirmed**; human check KF-AL1. Until then it is a MetalUI-side fix that changes no SwiftUI-observed behaviour, no divergence row.
3. **One form for a shifted key (Alloy's binding answer 3).** AppKit keeps Shift's effect in `charactersIgnoringModifiers` (⇧/ is "?", ⇧1 is "!"); SDL reports the unshifted keycode. `KeyEvent.unshiftedKey` (public, default "") carries the layout's key with no modifiers; AppKit fills it only while Shift is held (`UnshiftedKey`: `UCKeyTranslate` over the current keyboard-layout `uchr`, modifier state 0, dead keys off, the ASCII-capable layout when the current source has no `uchr`, control and private-use results answer "", cached per input-source ID and dropped when it changes); SDL sets it to its keycode's character. `matches` accepts the key when the characters path matches **or** the shortcut holds `.shift` and `unshiftedKey` equals its key (case-folded). So `KeyboardShortcut("/", modifiers: .shift)` fires on ⇧/ on both platforms, and a shortcut spelled "?" or "P" with `.shift` keeps firing on AppKit. Not changed: a "?" shortcut on SDL (the keycode is "/", as before), and a shortcut without `.shift` never takes the base key. The recorder (a later PR) reports this form.
4. **Tests.** `ShortcutShiftTests` (root; AppKit-shaped and SDL-shaped events, ⇧/, ⇧1, ⇧⌘P, ⇧Tab, a `Button` in a window), `AppKitUnshiftedKeyTests` (the layout translation on a US/ABC layout), `SDLShiftShortcutTests` (SDL package). Mutations are named on each test.

## KF-AI — which keys are already taken: `ClaimedShortcut`, `conflicts(with:)`, `systemReserved`, `App.standardMenuShortcuts()`/`commandShortcuts()` (Alloy; record 363)

Next unused id: `KF-AH` (`KF-AH` and `KF-AK` are reserved by the later PRs of the shortcut design; `KF-AI` and `KF-AJ` are used).

1. **The finding.** An app that lets its user bind a shortcut needs to know what the key collides with. MetalUI had no way to ask: the standard items were not in `MenuBarModel.shortcuts` (enabled command items only), the desktop's own keys were nowhere, and `KeyboardShortcut` was `Equatable`, not SwiftUI's `Hashable`. All MetalUI-only (class M) except `Hashable`, class A (probe `P1`).
2. **`Hashable`.** `KeyboardShortcut: Hashable`. Equality is as before: the keys equal as characters, so `"P" != "p"` (probe `P1`, recorded in `swiftui-shortcut-modifiers.swift`: `Set<KeyboardShortcut>` compiles and `KeyboardShortcut("P") != KeyboardShortcut("p")` is `true` in SwiftUI too).
3. **`conflicts(with:)`.** Same modifiers exactly, and the same key after: lower-casing (`"P"` conflicts with `"p"`, though they are not `==`); AppKit's ⇧Tab `"\u{19}"` read as `"\t"` (`KF-AL` item 2); and, when the shared modifiers hold Shift, a shifted key read as its unshifted base key (`KF-AL` item 3, Alloy's binding answer 3): `"?"`+⇧ conflicts with `"/"`+⇧, `"!"` with `"1"`. The base keys are the US layout's fixed table, because `conflicts` is a pure function and the matcher's layout translation needs an event; without Shift `"?"` and `"/"` are two keys and do not conflict. Symmetric.
4. **`ClaimedShortcut`** (`Hashable`, `Sendable`): `title` (English, unlocalised), `shortcut`, `source` (`.system`, `.standardMenu`, `.command`, `.codeView`), `identifier` (a command item's `.accessibilityIdentifier`; Alloy filters its own `cmd-<id>` items out by it), and, by Alloy's binding answer 5, `isConditional: Bool` (default `false`) with `condition: String?` (default `nil`: "only with find matches", "only with several selections", "editable only"). Nothing in this PR sets them; `CodeView.builtInKeyBindings` (a later PR) will. There is deliberately no combined helper: the caller concatenates the sources it wants.
5. **`KeyboardShortcut.systemReserved(on: Platform = .current)`** is a fixed list per platform of the desktop's default keys, not read from the user's settings (symbolic hotkeys, gsettings, the registry; that can come later without an API change). Entries name their modifiers outright (⌘ and the Win/Super key are `.command`, Alt is `.option`), never `.primary`, so a platform's list is the same on any host. No two entries of a list conflict (a test sweeps this). Fn chords and Print Screen cannot be written and are left out. The design wrote Linux's Super+Shift+Space and Shift+Super+Space as two entries; they are one chord and appear once. The Linux list also carries the Super+Space / Super+Shift+Space input-source keys, log out (Ctrl+Alt+Delete) and Ctrl+Alt+T.
6. **`App.standardMenuShortcuts()`** walks the bar as it evaluates now (`evaluateMenuBar`) in the platform's arrangement (`.appKit`, or `.drawn` when `menuBarIsDrawn`) and takes the items with a `standardAction` and a key, in menu order, titled as the item is (`"Quit <app>"`). `MenuBarModel` is not changed; the walk is over the `PlatformMenuItem`s. AppKit arrangement: Hide, Hide Others, Quit, Close, Undo, Redo, Cut, Copy, Paste, Select All, Minimize. A `CommandGroup(replacing:)` removes its group's keys. Drawn arrangement: Undo, Redo, Cut, Copy, Paste, Select All (Close and Quit show no key there), then F10 "Open Menu Bar", ⇧F10 and the Menu key "Show Context Menu", before and after `commands` is called (SDL draws the bar from the start). **The context-menu keys are listed whenever the bar is drawn**, which in production means Linux and Windows, where `ContextMenuKeys` opens a menu; an SDL host on a Mac (the test package) lists them although the opener is off there: a conservative over-report, chosen over a second platform seam. The Menu key's text (`U+F735`) is `Menu` in `ShortcutText` (it drew as a blank box).
7. **Probe `P2`, AppKit's own insertions** (`docs/probes/appkit-menu-insertions.swift`, recorded): into a MetalUI-shaped bar AppKit inserts only into Edit: AutoFill, Start Dictation (fn-D alternate), Emoji & Symbols (⌘Space and ⌃⌘Space alternates, fn-E). Both expressible keys are already in `systemReserved(on: .macOS)`; the rest are Fn chords. No Full Screen item appeared (no View menu). So `standardMenuShortcuts()` adds nothing for them. The run was an accessory-policy app, not MetalUI's `Window`: a human check on a real window is owed (`KF-AI1`).
8. **`App.commandShortcuts()`** lists every `commands` item with a key, in menu order, enabled or not (the item owns the key either way and the answer then does not change between calls: Alloy's answer 4, a difference from "enabled only"), submenu items included, with its `identifier`; items with no key are omitted. The key is the lower-cased spelling the bar model holds (`"P"` reads `"p"`; use `conflicts`). A `Toggle` item has no `keyboardShortcut` in MetalUI, so none appears (the design expected toggles with identifiers; a toggle can never hold a key, so it is simply not a claim).
9. **Cost.** Each read is one evaluation of the `commands` content (a test counts the closure's runs); a keystroke still evaluates it once (the command stage is untouched). Both are methods, not properties, and **calling either from inside the `commands` content recurses without end** (documented).
10. **Tests.** `ShortcutClaimsTests`; mutations named on each.

## KF-AJ — the keys a code view takes, as claims: `CodeView.builtInKeyBindings(platform:)` (Alloy; record 364)

1. **The finding.** Alloy binds its own shortcuts next to a code view's keys and needs to know which the view already takes. The table is `CodeEditing.command(for:platform:)`, a pure function with no list form. All MetalUI-only (class M).
2. **API.** `public nonisolated static func CodeView.builtInKeyBindings(platform: KeyboardShortcut.Platform = .current) -> [ClaimedShortcut]`, source `.codeView`, English titles by command (`Move Word Left`, `Select to Line Start`, `Delete Word Backward`, `Insert Newline`, `Indent`, `Outdent`, `Undo`, `Find Next`, `Collapse Selections` ...). `.macOS` runs the table's `.mac` convention, `.linux` and `.windows` its `.other`, so the two give one list.
3. **Built by asking the table**, not by a second hand-written list, so it cannot drift: every named `KeyEquivalent` (Return, Escape, Space, Tab, Delete, forward delete, the four arrows, Home, End, Page Up/Down, Clear), `a`-`z`, `0`-`9`, the 32 ASCII punctuation characters, in that order, each with the 16 modifier combinations in ascending bit order; a key the table answers `nil` is skipped. Computed once per platform family into a static (about 1,300 table calls, once). Shortcuts are in the base-key form of `KF-AL` item 3: letters lower-cased, ⇧Tab as Tab with ⇧ (the AppKit `U+0019` is the table's own spelling and never listed). The table claims no punctuation or digit, so they add no entries today and keep the list correct if it ever does.
4. **Counts:** macOS 63, Linux 46, Windows 46.
5. **Conditional claims (Alloy's answer 5)**: Escape "Collapse Selections" `"only with several selections"`; ⌘G / ⇧⌘G (Ctrl+G / Ctrl+Shift+G) "Find Next" / "Find Previous" `"only with find matches"`; every command that changes the text (Insert Newline, Indent, Outdent, all Delete variants, Cut, Paste, Undo, Redo) `"editable only"`, since a read-only view does not take the key. Movement, selection (Select All included) and Copy are unconditional. Entries are listed whether or not the condition holds now.
6. **Multi-caret.** `CodeCommand` has no multi-caret case other than `collapseSelections`; the ⌥-click and ⌥-drag of `CV-BK` are pointer gestures and not claims.
7. **Not done:** `TextField`'s keys (Ctrl+Y, word motions); a later `TextField.builtInKeyBindings`.
8. **Tests.** `CodeKeyBindingsTests`: fixed counts per platform, round trip through the table, a sweep over a wider key set against the list, macOS and Linux landmarks, `.windows == .linux`, the conditions. Mutations are named on the tests.

## KF-AH — named function keys, F1 to F20 (Alloy; record 367)


1. **API.** `KeyEquivalent.f1`...`.f20`, public statics holding AppKit's `NSF1FunctionKey`...`NSF20FunctionKey`, `U+F704`...`U+F717`. Class M: SwiftUI has no spelling (probe `P1` arm `-D FKEYS`, `swiftui-shortcut-modifiers.swift`: `KeyEquivalent.f1` is refused by the compiler).
2. **Platforms.** AppKit already reports these characters. SDL mapped F1 to F12 (`U+F704`...`U+F70F`); `SDLKeys.named` now adds `SDLK_F13`...`SDLK_F20` (`0x4000_0068`...`0x4000_006F`) to `U+F710`...`U+F717`. F21 and up stay unmapped: Alloy's `NamedKey` stops at F20. `Keymap.namedKeys` gains `f13`...`f20` (`"ctrl-shift-f20"` parses).
3. **Already consistent.** `ShortcutText` names `U+F704`...`U+F726` `F1`...`F35` on every platform (`KF-AG`); `TerminalEncoder.specialKey` encodes `U+F704`...`U+F717` as F1...F20 (the xterm tilde numbers), so no change in either.
4. **No Fn modifier.** `Modifiers` has no Fn bit, so AppKit's `.function` flag never reaches matching; a shortcut cannot require or exclude it.
5. **Cost.** Constants only; no view structure changes. No divergence.
6. **Tests.** `FunctionKeysTests` (root), `sdlFunctionKeysMapToAppKitsCodes` (SDL package); mutations are named on each.
## KF-AK — `ShortcutRecorder`: a field that records a shortcut (Alloy; record 366)

Next unused id: `KF-AM`.

1. **The finding.** Alloy lets a user rebind a command and needs the one control macOS's System Settings, Xcode's Key Bindings and the KeyboardShortcuts and MASShortcut recorders give: press it, press a chord, get a `KeyboardShortcut`. SwiftUI has none, and an app cannot build it without `TRM-U`'s capture (⌘Q would quit instead of record). Class M, no divergence.
2. **API.** `public struct ShortcutRecorder: Component, @MainActor Equatable`; `init(_ shortcut: KeyboardShortcut?, onRecord: @escaping @MainActor (KeyboardShortcut) -> Void, onClear: @escaping @MainActor () -> Void, onCancel: @escaping @MainActor () -> Void)`; `accessibilityLabel(_:)` (default "Shortcut"). It draws the current shortcut itself (`displayText`, Alloy's answer 1). `==` compares the shortcut and the label; **the closures are not compared**, as `TabStrip`'s are not.
3. **Recording is having focus.** A press, Tab or an accessibility activate focuses it; a `@FocusState` is the one source of "recording". Built from `@FocusState`, `.focusable`, `.keyCapture()` and `.onKeyPress(phases: .down)`.
4. **The keys** (`ShortcutRecorderOutcome.of`, one pure function). Any key with a non-empty key is **recorded** (nothing is validated, plain letters too: Alloy's answer 2; the closures return `Void`) as `KeyboardShortcut(base key, modifiers)` and the recorder resigns focus. **One form on every platform** (Alloy's answer 3, `KF-AL`): the unshifted base key lower-cased when Shift is held (`KeyPress.unshiftedKey`, a new internal field filled from `KeyEvent.unshiftedKey`: `⇧/` is `"/"` + `.shift` on AppKit and SDL alike), else the key lower-cased; ⇧Tab's `"\u{19}"` is `"\t"`. **Bare Escape** is `onCancel`, **bare ⌫ or ⌦** is `onClear` (both, since Windows names forward delete "Delete"); with any modifier they record like another key. **Bare Tab and ⇧Tab** are not taken (`.ignored`): focus moves on, which is a cancel; ⌃Tab and ⌥Tab record. Repeats and key-ups are never offered (`.down`), a modifier-only press is not a key event, and a key during an input method's composition is not captured (`TRM-V`; the recorder has no text target, so it never composes).
5. **Ending without a key.** Focus lost (a press on another focusable, Tab, a programmatic move) or the window leaving `.key` calls `onCancel` **once** (a `.onChange(of:)` on the focus state; the window case clears the focus first). A key that ended the recording sets a flag so the focus loss it causes is no cancel: none after a record, a clear or an Escape. The flag is a class held in `@State`, so writing it re-renders nothing.
6. **Not `.edit`.** The brief said `.focusable(interactions: .edit)`. That makes the element a **first-draw seat candidate** (`FC-E`, `I8`: SwiftUI seats an `.edit` focusable too), so a settings window whose recorder is the first focusable would open **already recording**, swallowing ⌘Q. The recorder uses `.activate` (Tab and `focused` reach it, no seat, no press focus) and an `onClick` that sets the focus state, so a press still starts recording. The test `theFirstDrawDoesNotStartARecording` is red with `.edit`.
7. **Menus and buttons do not fire while recording.** The capture stage runs before the keymap, `onKeyPress`'s command decline, `Button` shortcuts, the commands and (AppKit) the main menu: ⌘Q records, a `CommandMenu` ⌘K item and a `Button` ⌘K do not run (test). Keys the system takes first are never seen (⌘Tab, ⌘Space; GNOME Super+L; Windows Alt+F4): human check KF-AK1.
8. **Look.** A `Box` 22 points tall (a flexible frame, min height = max height) and at least 96 wide, `.surfaceSecondary` fill, a 5-point corner, a 1-point `.separator` border and the controls' focus ring (`.focusBorder` in the accent while the window is key); 12-point text in the primary colour for a shortcut, `.secondary` for "Record Shortcut" and "Press Shortcut". The width follows the text (106 for "Record Shortcut", 98 for "Press Shortcut" at the minimum padding). MetalUI's own choice: SwiftUI has no recorder.
9. **Accessibility.** Role `.button` (`.isButton`), label "Shortcut" (replaced by `accessibilityLabel(_:)`), value the display text, "None" or "Press Shortcut", the node focused while recording; an accessibility press starts recording. The nodes sit **inside** the focusable (declarations before `.focusable`), so the focused id is the button's node.
10. **Cost** (`ShortcutRecorderCostTests`). MetalUI never retains an `Equatable` component by itself (no automatic path: `.equatable()` is explicit), so the public `ShortcutRecorder` is a thin component whose content is the internal `ShortcutRecorderField` under `.equatable()` (Alloy's follow-up): **the caller adds nothing**. An idle recorder costs 0 extra element requests on a rebuilt frame (3 requests, the window's own, 2 skips: the field's and the test's probe), the same as an explicit caller `.equatable()` and as a window without one (before: 4 more, 7). The field's `@FocusState` change still re-evaluates it at a start and an end; a keystroke into a `TextField` beside it costs the steady frame, and with `.equatable()` exactly what the window costs without it; starting a recording evaluates the recorder's content once and ending one once (an unrelated `Equatable` sibling is never evaluated); a parent change with `.equatable()` re-enters nothing; a window with no recorder has `keyCaptureCount == 0`.
11. **Tests.** `ShortcutRecorderTests` (18, portable), `ShortcutRecorderCostTests` (4, portable), `ShortcutRecorderInternalTests` (2, the key table and `keyCaptureCount`). Mutations are named on each test and were shown red (record 366).


## KF-AM — `restoresFocusOnDismiss()`: focus returns to where it came from (Alloy palette; record 374)

Next unused id: `KF-AR` (`KF-AN`..`KF-AQ` are record 456's).

1. **The finding.** Alloy's palette is an in-tree overlay: closing it drops focus to `nil` (`IX-I`, probe `F2`), and the editor has to be re-focused by hand (`onChange(of: … == nil) { codeFocused = true }`). SwiftUI's `focusScope`/`resetFocus` re-evaluate **default** focus inside a scope; none returns to the **previous** element. That behaviour comes only from presentations that are separate windows (popover, sheet: `MN-AS`). Class M, no divergence.
2. **API.** `extension ElementGroup { public func restoresFocusOnDismiss(_ enabled: Bool = true) -> RestoresFocusScope<Self> }` (`PresentationScope`'s shape: `ProposalElementGroup`, `Element` and `StyledElement` where the content is, and `id(_:)`, so a legacy decoration after it lands on the content, `ES-A`). `false` is inert (no scope). `focusScope`, `prefersDefaultFocus` and `resetFocus` are not built: they do not answer the request.
3. **Transparent.** No layout node, no identity level, no `@State` or `$focus` move: layout gives the scope a key (its parent, cursor and how many scopes are open around it), prepaint pushes it on a frame-local stack, and every focusable registered meanwhile names its scopes (`FocusRegistry.scopeChain(of:)`, innermost first). A ledger recorded around a scope is refused (`taint`), so a replayed prepaint never skips one; a replay inside a scope registers under the current stack.
4. **Recording** (`Window.restoreRecords`, per scope key). When focus moves from outside scope S to inside it, S records the element focused before (nothing when none was). Focus leaving S another way (a click, Tab, `focus(_:)`, a `@FocusState` write, a frame's drop) discards the record. After each frame the records of scopes that frame did not produce are dropped, so the map is empty while no scope exists and costs one `Bool` check per focus change (`lastFocusRegistry.hasRestoreScopes`).
5. **Restoring** (`Frame.dropFocus`, at `IX-I`'s post-sweep clear and `resolveFocus`'s retention drop). If the dropped element's innermost scope **was not produced this frame** and its recorded element is focusable this frame, focus moves there and one more frame is requested (the ring: the restore is decided after the frame's paint at `IX-I`). Otherwise today's drop: the scope stayed and only the element went (probe `F2`), the recorded element is gone (**nil**, Alloy's answer 9), or no scope. If something else took focus that frame (a `@FocusState` write is applied before the build) there is no drop and nothing to restore. **Nested scopes restore the innermost**: its own record, with no cascade outward when that target is gone.
6. **`@FocusState`** is reconciled after the read-back, so it reads the restored value, a container binding (`FW-A`) included.
7. **Cost.** No scope: an empty dictionary in the registry, one `isEmpty` check per focusable registration and one `Bool` per focus change; no element request moves (`appsWithNoScopeCostWhatTheyCost`, equal to master 9dc1e9a8). A restore costs the one extra frame (`restoreCostsOneExtraFrame`).
8. **Tests** (`RestoresFocusTests`): `noScopeFocusDropUnchanged`, `ifRemovalRestoresToPrevious`, `removingOnlyTheElementWhileTheScopeStaysDrops`, `targetGoneLeavesNil`, `writeInSameTransactionWins`, `leavingScopeByClickDiscardsRecord`, `nestedScopesRestoreInnermost`, `restoreCostsOneExtraFrame`, `focusStateReadsRestoredValue`; mutations are named on each. `focusDropsWhenAnIfRemovesItsElement` is unedited.


## KF-AN..KF-AQ — a focused single-line field's Page Up and Page Down reach the scroller around it (Alloy; record 456)

Next unused id: `KF-AR`.

**The finding (probe `docs/probes/swiftui-scroll-keys.swift`, `SK1`..`SK12`).** SwiftUI's `ScrollView` takes none of these keys: with nothing focused no key reaches it (`SK1`), and with `.focusable()` on the scroller or a `.focusable()` child inside it focused (`SK2`, `SK3`) every Page, Home, End, Space, Shift-Space and arrow key is delivered to the focused view (an `onKeyPress` logs each, `SK2b`, `SK3b`) and none scrolls; with and without `.function` in the flags alike. A `TextEditor` keeps every key (`SK5`). The one SwiftUI path that scrolls is a focused single-line `TextField` (Space types, Home and End move the caret), which declines Page Down and Page Up, and the enclosing scroller takes them (`SK4`, `SK4b`). Alloy first asked for Page, Home, End and Space on a focused scroller; the decision (option b) is to match SwiftUI's measured behaviour and add nothing MetalUI-only: no divergence.

**`KF-AN` — who reaches a scroller.** `Window.keyScrollTarget()` (input time only, counted in `scrollKeyLookups`, after the gate): only while the focus is a single-line text field (a `TextField`: not a `TextEditor`, a vertical field, a `CodeView` or any other focus, `SK2`, `SK3`, `SK5`); then the innermost scroller on the field's focus chain that scrolls vertically and whose content exceeds its viewport (`scrollTakes`: one that fits passes the key on, `XS-E`'s wheel rule; a horizontal one is skipped; a two-axis scroller takes it on its primary vertical slot). Nothing focused, a focused scroller (`.focusable()` on it), a `Button`, a custom focusable view (even one whose `onKeyPress` ignores the key), a `TextEditor`, a `CodeView` and a `Table` page nothing and make no lookup (`SK1`..`SK3b`, `SK5`, `SK6`: no hover routing, no fallback). The stage `Window.dispatchScrollKey` runs after every key stage but Tab (the field, the keymap, `onKeyPress`, `onKey`, the clipboard, shortcuts, commands, F10), before `onInput`.

**`KF-AO` — the keys and the step.** Page Up and Page Down with no modifier (`ControlKeys.scrollKey`); every other key (Home and End stay with the field and move its caret; Space and Shift-Space type), and any modifier, declines it. The step is `ScrollChrome.pageStep(viewport:)` = `max(1, viewport - 20)` (`SK4b`: 80, 180, 380, 313 at viewports 100, 200, 400, 333; with `contentMargins(.vertical, 40)` in 200 it is still 180, so margins are not taken off, as SwiftUI's are not on this path). It is not AppKit's direct `pageDown` step (`viewport - 10`, `SK7`, animated): the field editor's path differs; I did not name the AppKit call. The move is instant, as SwiftUI's (`SK4b`: the offset is final at 0 ms). The base is `ScrollChrome.currentOffset` at the key's timestamp, so a key ends a running `scrollTo` glide where it stands (`SP-F`) and repeats with no frame between add up; the key stamps `lastScrollTime` (the indicator, as a wheel step does) and clears `residue`; the offset write is unbounded and prepaint clamps it (`XS-U`). The bound `scrollPosition(id:)` follows through `SP-P`'s committed-offset path with no registry call. The key is claimed at either end of the content (no chaining outward); that, nested and horizontal behaviour are the plan's defaults (`SK11`, `SK12` could not be measured: a pure AppKit scroll view takes no key).

**`KF-AP` — who keeps their keys.** The field (Home, End, Space and every editing key), a `TextEditor`, a `CodeView`, a `Table`, `List`, a control, `onKeyPress`, `onKey`, the keymap, clipboard handlers, shortcuts and commands all run before the stage and keep every key.

**`KF-AQ` — carried.** No Tab stop for a `ScrollView` (`SK8` could not tell; `DD-T`: no system setting is read). No hover routing. No arrow-key line scroll (SwiftUI's takes none, `SK2b`). With Full Keyboard Access on a real `ScrollView().focusable()` may page (human check `SCRK3`; the probe could not turn the setting on): then `KF-AN`'s narrowing is only SwiftUI's with it off.

Tests: `ScrollKeyTests` (16) and `ScrollKeyCostTests` (3); mutations are named on each and in record 456.


## KF-AR — a focused field yields a chord a command item binds (Alloy's ⌥⌘↓ "Next Repo"; record 501)

Next unused id: `KF-AT` (`KF-AS` amends item 3).

1. **The finding.** Alloy's "Next Repo" item sits on ⌥⌘↓ and "Previous Repo" on ⌥⌘↑. With the composer `TextField` focused neither ran: `MetalHostView.performKeyEquivalent` offers a ⌘ key to the window first (`MN-J` item 3) and `dispatchTextKey` (stage four, `TI-B`) took it before the command stage, because `TextEditing.key` reads any ⌘↓ as move-to-edge whatever else is held (`toEdge` tests `.command` only).
2. **The probe** (`docs/probes/swiftui-menu-chord-field.swift`, `MODE=items` and `MODE=none`, two identical runs each; a real `NSApp.sendEvent` into its own window). **A `CommandMenu` item wins in every arm**, in a `TextField` and a `TextEditor`: ⌥⌘↓, ⌘↓, ⌥⌘↑, a plain ↓ (an item with no modifier) and ⌘← each ran their item and moved no caret. **A disabled item still takes its key**: ⌘→ over a disabled item ran nothing and moved no caret. With no item: ⌘↓ goes to the end, ↓ down a line, ⌘← to the start, ⌘→ to the line end, and **⌥⌘↓ and ⌥⌘↑ do nothing** (they are not ⌘↓ and ⌘↑). Class A.
3. **The rule.** `dispatchTextKey` declines a keystroke that **any** command item binds, enabled or disabled, when ⌘ or ⌃ is held or ⌥ is held on a key that types no text (`Window.mayBeAMenuChord`: an arrow, Home, End, Page, a function key, Delete) (`Window.commandItemOwns`, one `MenuBarModel` evaluation: `shortcuts` and `disabledShortcuts`; the lookup of `KF-X`'s decline, exact modifiers). A declined key falls through to the command stage as before, which runs an enabled item; a disabled item's key is unclaimed, so AppKit's main menu swallows it as in the probe. With no item the field edits as before. Every field kind goes through the stage: single-line, vertical, `TextEditor`, and a code view's session (the check is before its branch). The drawn menu bar (SDL, Linux, Windows) has the same window path and takes the rule.
4. **⌥⌘↑ and ⌥⌘↓ in a field** are not move-to-edge (`TextEditing.key` returns unhandled for ⌘ with ⌥ on an up or down arrow, macOS), so with no item they pass on to the window, as the probe's caret stayed.
5. **Carried, divergence 261.** The probe's plain ↓ with an item on it ran the item; MetalUI's field keeps plain keys (arrows, Return, Delete), because asking the command table for them costs the menu bar's evaluation on every arrow press (the measured cost of the lookup is allocations a keystroke, and the brief's rule is none on the path of a key no item owns). An item on a bare key is rare. **⌥ on a printable key stays the field's too** (a smaller part of 261): ⌥e's accent and the ⌥-letters of Polish, German and other layouts are ordinary typing, and a lookup per such key measured +306 allocations a key (the menu bar's evaluation); in SwiftUI an item on an ⌥-printable chord would win. ⌃ keys do look (⌃A and ⌃E are editing keys a ⌃ item could own): +306 allocations per ⌃ keystroke in an app with commands, measured, not narrowed. An in-window `Button.keyboardShortcut` against a field was not probed (the probe's items are menu items): its order, after field editing (`IX-F`, `B4i`), is unchanged.

Tests: `FieldYieldsMenuChordTests` (10 functions, 22 cases); mutations named on each and in record 501.

## KF-AS — a command item waits out an input method's composition (Alloy regression of `KF-AR`; record 504)

Next unused id: `KF-AT`.

1. **The finding.** `KF-AR`'s yield ran before the field's editing even while the field held marked text. Before it the field kept every key during a composition: `TextEditing.key` returns `handled: true` at once when `state.composition.text` is non-empty ("an input method owns the keys while it composes"), and `CodeEditSession.key` is gated the same way (`isComposing`), so ⌘⇧P and ⌘P never reached the command stage and Alloy's palette and quick-open (`doesNotOpenDuringCompositionInATextField`, `globalKeysWaitOutIMEComposition`) waited. After `KF-AR` ⌘⇧P opened the palette over a half-composed word and `commitMarkedText()` found nothing marked.
2. **The probe** (`docs/probes/swiftui-menu-chord-composition.swift`, two identical runs; marked text set on the field editor with `setMarkedText`, no real input method, `KF-AB`'s limit): SwiftUI's `CommandMenu` item runs while the field holds marked text, for shift+cmd+P and opt+cmd+Down, in a `TextField` and a `TextEditor`. The menu is offered the key first and the composition does not hold it back. Class D, divergence 262.
3. **The rule.** `dispatchTextKey` does not yield while the focused field composes: the order is `mayBeAMenuChord(key)` (free), then `Window.isComposing(target, id)` (`codeSession.isComposing`, else `editState(id).composition.text`), then the command lookup, so plain typing still costs nothing. A composing field takes the key as it did before `KF-AR`; once the composition commits or cancels, `KF-AR` applies. Why diverge: a menu command acting on a half-composed field would commit or lose the composition (Alloy's two tests), and the old behaviour is what apps rely on.

Tests: `aCommandItemWaitsOutAnInputMethodsComposition` (3 cases); mutation in record 504.

## KF-AT — the timeline clock takes its offset again when the wall clock leaves it behind (Bismuth; record 522; amends `KF-K` item 4)

Next unused id: `KF-AU`.

1. **The finding.** `KF-K` item 4 takes one offset, `now − timestamp`, at the first nonzero display-link timestamp and never again. The link's clock (and SDL's tick clock) stands still while the machine sleeps and does not follow a change of the wall clock, so after a wake every date lagged by the time slept. A scheduled timeline's next entry, converted through that offset, was already past on the wall clock the `Task` sleeps on: the wake fired at once, the frame it drew scheduled the same entry again, and **the window drew on every tick** (300 of 300 ticks against about 5). A caret's or surface text's deadline (`noteDeadline`, `CV-AC`) took the same path.
2. **The rule.** On each display-link tick, before its frame, `TimelineStore.reanchorIfDrifted(at:)` compares the wall clock with `timestamp + offset`; more than **0.5 s** apart, either way, the offset becomes `now − timestamp`. Within 0.5 s it is kept, so successive dates still differ exactly by tick differences (`KF-K` item 4's purpose). Class A: SwiftUI's `context.date` is the wall clock. No probe: a sleep cannot be probed headlessly.
3. **Only a tick is checked, not `date(at:)`.** A frame drawn for an input event carries the last tick's timestamp, however old (`FP-M`), and a deadline lies ahead of its frame (`TW-A`): either would move the offset by its own distance from now.
4. **Never a pinned offset.** Setting `clockOffset` (a test) pins it; `useSimulatedClock` (`DX-A`) sets it that way. Anchoring does not.
5. **On a re-anchor**, only when a timeline or a deadline is live: a cursor whose shown date is now ahead of the clock is dropped (an iterator cannot rewind, and a stepped `.animation` would hold its start), so the next build asks its schedule again; a cursor behind is kept and advances to the last entry not after now (`KF-K` item 3, at most 10,000 entries a build, so a long sleep over a short period converges over a few frames); the pending wake is cancelled (its delay was measured before the change) and one frame is asked for, which schedules the next.
6. **Limits, carried.** A schedule whose own start is later than the new time (a `.periodic` from a stored launch date, the clock set back past it) shows the date it was asked again until that start, as `PeriodicTimelineSchedule.entries(from:)` defines. A paused `.animation` timeline that first appeared after the new time takes the new time. A change of the time while the window draws nothing is seen at the next tick, at the latest when the pending wake's sleep ends. `SurfaceRedrawState`'s timed requests hold wall-clock dates directly, so a clock set back delays one already pending by as much.

Tests: `TimelineClockDriftTests` (9); mutations in record 522.

## KF-AU — a frame drawn outside a tick dates its timelines by the wall clock (record 525; amends `KF-K` item 4 and `KF-AT` item 3)

Next unused id: `KF-AV`.

1. **The finding.** A frame drawn for an input at an idle window (`FP-M`) carries the last display-link tick's timestamp, however old: the link was paused. Timeline dates were `timestamp + offset`, so a timeline appearing on that frame got a date as old as the pause. A paused `.animation` timeline kept it for as long as it stayed paused; a periodic row showed it until its wake, already past, drew another frame.
2. **The rule.** Only a tick's frame is dated by its timestamp (`TimelineStore.drawsFromTick`, set by the tick closure around its draw). Any other build (an input's immediate draw, the resize draw of a hosted native view, an app's `drawFrameIfNeeded()`) dates its timelines `max(wallClock(), timestamp + offset)`: now, and never before the last tick's date, whose timestamp is when that frame is to be shown. Class A: SwiftUI's `context.date` is the current date. No probe: an idle display link cannot be probed headlessly.
3. **Only a tick anchors.** A build outside a tick with no offset yet takes none from its old timestamp: a stale one is wrong by the pause, and the next tick would take it again and draw an extra frame.
4. **A pinned offset** (a test's, the simulated clock of `DX-A`) dates every frame from its timestamp, as before. `date(at:)` is unchanged, so deadlines (`noteDeadline`) and surface clocks are untouched.
5. **Limits, carried.** `noteDeadline` on a frame outside a tick still converts the old timestamp: with an offset, a code view's caret or hover deadline is already past and costs one extra tick frame; without one it still anchors from it, which the next tick corrects (`KF-AT`). `Frame.timestamp` itself is still the last tick's on such a frame, so what reads it (animation start times among them) is not changed by this ruling.

Tests: `TimelineInputFrameDateTests`; mutations in record 525.

Items 4 and 5 are amended by `AN-AL` (record 526): where the window draws on input, such a frame's timestamp is the link's time now.

## KF-AV — `.keyboardShortcut(..., repeats: false)` runs once per press (record 527; Plexus; class M)

Next unused id: `KF-AW`.

1. **SwiftUI has no option.** `docs/probes/swiftui-command-repeat.swift` (2026-12-24, two identical runs per mode, screen locked so no key window): every key repeat runs a menu item's action (`CommandMenu`, `CommandGroup`, a replaced and the standard Undo) and an in-window `Button.keyboardShortcut`, 6 of 6; no `keyboardShortcut` overload takes a repeat option and `buttonRepeatBehavior` changes nothing. So the default stays and the option is MetalUI's: no divergence.
2. **The API.** `Button.keyboardShortcut(_:modifiers:repeats:)` and `keyboardShortcut(_ shortcut: KeyboardShortcut?, repeats:)` (the optional takes a plain value too). `repeats: true` is the existing overloads exactly, and the last `.keyboardShortcut` written decides.
3. **With `repeats: false`** the press runs the action once; its autorepeats run nothing and are claimed. Two things claim them. `Window.heldShortcut`, set by the press that ran it, is asked before every key stage and the drawn alert (`swallowsHeldShortcut`, also on the hosted-view path): the action may have disabled or removed its owner, moved focus or put up an alert, and none of them hears the held key (held Return does not answer the alert it opened). A fresh keyDown clears it, never a key release (AppKit sends none while ⌘ is down). And the two shortcut stages claim a repeat of a non-repeating item whose press they never saw (a window the press opened).
4. **The native menu.** A window's `performKeyEquivalent` claims the key first. When no window does, AppKit runs the `NSMenuItem` once per repeat: the item is marked (`PlatformMenuItem.ignoresKeyRepeat`, `package`; `representedObject`) and `AppKitMenuBar.performCommand` drops the action while `NSApp.currentEvent` is a repeating keyDown.
5. **Unchanged.** Precedence: a keymap binding, `onKeyPress` (for a `Button`'s shortcut, `KF-X`), a field's editing keys and `onKey` still come first, for the press and so for its repeats. A disabled item or button claims nothing it did not before. Standard items (Undo, Redo, the pasteboard) have no option.
6. **Limits, carried.** Text input is not a keyDown: a shortcut with no ⌘ or ⌃ whose action focuses a text field still has the held key typed into it (AppKit's input context and SDL's text events carry no repeat flag), as in any app. A native `NSAlert` is another window and takes its keys from AppKit.

Tests: `ShortcutRepeatTests` (16); mutations in record 527.
