# Test harness — decisions (`HT-`)

Item 8 of the gpui-gap list (user request 2026-10-02; not a plan task): a
public test harness. Requested by MetalCreator (`metalui-gaps.md` M6-e, M7-b,
TH-a) and the SMK configurator port (`2026-10-06-metalui-gaps.md` MG-17,
MG-12). Spec: `docs/superpowers/specs/2026-10-09-test-harness-design.md`.
Record: `docs/record/91-test-harness.md`. Branch `feat/test-harness` from
`70e9389`.

**Next unused id: `HT-AG`.** (Read the last `## HT-` heading, not this line,
if they disagree.)

Evidence:

- **E1** — `docs/probes/swiftui-xcuitest-test-surface.sh`, run 2026-10-09
  (Xcode-beta, Swift 6.4 `swiftlang-6.4.0.33.1`, macOS 27). X1 (XCUITest's
  element actions) typechecks; X2 (`rightTap()`, separating) does not; S0 finds
  `class ImageRenderer` (2) and `onGeometryChange` (10) in the SwiftUI and
  SwiftUICore interfaces; S1 finds `func simulate`, `Simulat`, `TestHost`,
  `func inject`, `ViewInspect` **0** times each; R1–R3 run ImageRenderer,
  `NSHostingView.fittingSize` and an in-view `onGeometryChange` headless.
- **E2** — gpui's `crates/gpui/src/app/test_context.rs` (zed `main`, read
  2026-10-09 through the web, **not probed**: gpui is a precedent, not an
  authority): `TestAppContext` (`simulate_keystrokes`, `simulate_input`,
  `dispatch_action`, `run_until_parked`, `simulate_window_resize`,
  `simulate_window_scale_factor_change`, `simulate_prompt_answer`,
  `simulate_path_prompt_response`, `pending_prompt`) and `VisualTestContext`
  (`simulate_mouse_move/down/up`, `simulate_click`, `simulate_event`,
  `simulate_modifiers_change`, `simulate_resize`, `debug_bounds(selector)`).
- **E3** — the source at `70e9389`: `App(platform:textSystem:)` and
  `App.openWindow` are public; every `PlatformWindow`/`Platform` requirement,
  `InputEvent` and its payloads, `AccessibilityTree`/`AccessibilityRequest`,
  `PlatformMenu`/`PlatformMenuBar`/`PlatformAlert`/`PlatformFileDialog`/
  `PlatformToolbar`, `Scene` and `GlyphAtlas.dirtyRect`/`clearDirtyRect()` are
  public. `Window.init`, `recordsElementBounds`/`lastElementBounds`,
  `onFrameAdopted`, `animationStore.rasters`, `MenuSession.number` and
  `LayoutTree.lastNativeLayoutWork` are not. The SMK port's
  `PlatformChromeTests` already drives a real `Window` through a hand-written
  `Platform` (MG-17 status at `70ed000`, ~80 lines per app, broken by every new
  defaultless requirement).

---

## HT-A — One library product, `MetalUITesting`, portable, linked by test targets only

**Ruling.**
1. A new target and library product **`MetalUITesting`** (`Sources/MetalUITesting`),
   declared in the manifest's **portable** list (`PC-A`): it depends on
   `MetalUI` and `MetalUIScene` only and imports nothing else — **no AppKit,
   Metal, CoreText or Foundation** (the Linux and Windows root jobs build it;
   macOS cannot see a violation).
2. `MetalUI` does **not** depend on or re-export it. An app adds it to its
   **test target's** dependencies (`.product(name: "MetalUITesting", package: …)`),
   so a production executable never links it.
3. It works from swift-testing and XCTest alike: every API is `@MainActor`
   and synchronous except `runUntilIdle()` (async); errors are thrown
   (`TestHarnessError`), never trapped, so a failing query fails one test.
4. `Tests/MetalUITestSupport` (the typecheck helpers, in no product) and
   `Tests/MetalUITests/Fakes.swift` stay as they are (`CI-N` unchanged):
   `FakePlatformWindow` renders through Metal into a readable texture, which
   the pixel-readback tests need and a portable harness cannot offer.

**Reasoning.** M6-e asks for "a public headless `Window` … in a test-support
product"; MG-17 names the cost of each app writing its own fake. A separate
product keeps the test surface out of `MetalUI`'s census of app API and out of
shipped binaries. Portability is the SMK port's requirement (its tests run on
all three platforms).

**Cost if wrong.** If an app wanted the harness in production code (a
headless renderer for thumbnails), it can still link the product; nothing
stops it. If `MetalUITesting` ever needs Foundation, the rule is relaxed by a
ruling, not silently.

## HT-B — The shape is gpui's TestAppContext/VisualTestContext; SwiftUI has no in-process harness

**Ruling.**
1. **SwiftUI offers no in-process input injection or element query** (E1, S1
   all 0 with S0 found): its headless surfaces are `ImageRenderer` (pixels) and
   a hosting view's size; a SwiftUI app tests its UI **out of process through
   XCUITest**. There is no SwiftUI spelling to align with, so the harness is
   **MetalUI-only** (inventory class `M` for every declaration).
2. Its **structure** follows gpui's test contexts (E2), the framework MetalUI
   is modelled on: an application-level `TestApp` (gpui `TestAppContext`) that
   opens `TestWindow`s (gpui `VisualTestContext`), each a real window over a
   test platform, with simulated input, a simulated clock, `runUntilIdle()`
   (gpui `run_until_parked`), resize and scale simulation, prompt answers
   (`simulate_prompt_answer`, `simulate_path_prompt_response`) and a bounds
   query by a name the element carries (`debug_bounds(selector)` ↔ `.id`, HT-G).
3. Its **action names** are XCUITest's (HT-F), since that is what a SwiftUI
   developer already writes for the same act.
4. **ViewInspector is rejected** as the precedent: it reflects over a SwiftUI
   view value's structure. MetalUI rebuilds the tree every frame and layout,
   hit testing and accessibility exist only in the built frame, so a reflected
   element value answers none of M6-e's questions (routing, layout, menus).

**Cost if wrong.** Names are the only SwiftUI-facing surface; a later Apple
in-process harness would get a re-spelling ruling with deprecations.

## HT-C — Built on the public seams; the only `MetalUI` additions are `package` read-back hooks in new files

**Ruling.**
1. `TestApp` wraps a real `App(platform: HeadlessPlatform)`; `TestWindow`
   wraps the real `Window` that `App.openWindow` returns. **Every injected
   event goes through `PlatformWindow.onInput`** — the closure `Window.init`
   installed, the one a platform calls — and every tick through the closure
   `Window` handed `startDisplayLink`. Commands, the menu bar, the app shell's
   close and terminate, the lifecycle drain and the colour scheme all run as
   in a shipped app.
2. **`Window.swift` is not edited.** Read-back that has no public spelling is
   added as `package` members in **new files** in `Sources/MetalUI`
   (`TestingHooks.swift`: element bounds, frame work; `TestingMenuHooks.swift`:
   menu evaluation) reading internal state from the same module; and two
   `package` widenings in `MetalUILayout` (`NativeLayoutWork`,
   `LayoutTree.lastNativeLayoutWork`). `package` is unspellable outside this
   package, so an app sees only `MetalUITesting`'s public API (guard 3.2).
3. `Window.init` stays internal (guard 3.3): an app opens a window through
   `TestApp`/`TestWindow`, which go through `App.openWindow`.
4. `Window.onFrameAdopted` (internal, one slot, test-only) is **owned by the
   harness** for windows it opens; nothing else in `Sources/` sets it.

**Reasoning.** Driving the real seams is what makes a harness test mean
something about the shipped app (the SMK port's `PlatformChromeTests` reached
the same conclusion by hand). Parallel branches C9 (key dispatch in
`Window.swift`), C12 (menus on SDL) and C13 (`RasterCache`) are live; new files
keep the merge additive.

**Cost if wrong.** If a hook needs a value `Window` does not keep, the lane
adds one internal stored property with a migration-free one-line capture and
says so in the record — not a rewrite.

## HT-D — `HeadlessPlatform`, `HeadlessPlatformWindow`, `HeadlessWindowRenderer` are public and honest

**Ruling.**
1. Three public final classes in `MetalUITesting`, each implementing **every**
   requirement of `Platform`, `PlatformWindow` and `WindowRenderer` with no
   stub: what the window asks is recorded (titles, preferred schemes, pointer
   styles, text input areas, size limits, document-edited, represented paths,
   title-bar styles, drags out, menus, alerts, file dialogs, dismissals,
   toolbars, published accessibility trees, clipboard, icons, menu bar,
   terminate replies), and the platform's events can be simulated (input,
   ticks, resize, scale, appearance, key state, Reduce Motion, close request,
   terminate request, open-URLs).
2. **The renderer presents every frame**: `beginFrame()` returns the window's
   scale factor; `finishFrame` keeps the `Scene`, accounts the atlas upload
   (the dirty rect's area, then `clearDirtyRect()` — what both GPU renderers
   do), counts textures not referenced by the previous frame and their texels,
   records the frame's `SurfaceDrawRequest`s **and runs none of them** (there
   is no GPU context to hand a `GPUSurface` draw; deferred, HT-Q), and returns
   `true`. A test can make the next `beginFrame()` answer `nil`
   (`failsNextFrame`), as `FakeRenderSurface` does.
3. **Presentation answers are options** (`HeadlessPlatformWindow.Options`):
   `presentsMenusNatively`, `presentsAlertsNatively`, `presentsFileDialogs`,
   `showsToolbarNatively`, `appliesTitleBarStyle` default **`true`** (AppKit's
   answers: the request is recorded and the test answers it, HT-H);
   `false` gives SDL's answers, so the window draws its menu, alert or toolbar
   strip and the test drives it by input or accessibility.
   `externalDragResult` defaults `false` (SDL's).
4. **Accessibility client at open**: with `Options.accessibilityClientActive`
   (default `true`) the window answers the `onAccessibilityRequest` assignment
   `Window.init` makes by sending `.activate` at once — a screen reader already
   running when the window opens (`WS-` precedent) — so the tree is in the
   first frame and no extra frame is drawn. **Fallback if measured unsafe**:
   activate after `openWindow` returns and draw once; the record says which.
5. **A new defaultless `PlatformWindow`/`Platform`/`WindowRenderer` requirement
   now owes an implementation here too** (CLAUDE.md rule at the Record phase,
   beside "both conformers and every test fake"). A parallel branch adding one
   (C9, C12) breaks this branch's build at merge, not silently: the merge adds
   it. This is the point of MG-17: the cost moves from every app into MetalUI.

**Cost if wrong.** If an option default is the wrong platform's, a test reads
an empty `presentedAlert`; the doc comment and `docs/testing.md` say which
defaults are AppKit's.

## HT-E — A simulated clock; actions draw one frame; `runUntilIdle()`

**Ruling.**
1. A `TestWindow` opens with `startsDisplayLink: true` (the headless window
   keeps the tick closure; nothing fires on its own). The clock `now` starts at
   **0** and moves only by `advance(by:)` (one tick at `now + seconds`) and
   `advanceFrames(_:)` (that many ticks, `1/60` s apart: the display link's
   pacing, M7-b). `tick()` fires one tick at `now`.
2. **Every high-level action** (HT-F) delivers its events stamped `now`, then
   fires one tick at `now` — the frame a display link would draw next. A
   `click` is down + up then one tick (gpui's `simulate_click`); a `drag` is
   down, `steps` dragged events each followed by `advanceFrames(1)`, up, tick.
   `send(_:)` delivers one raw `InputEvent` and draws nothing.
3. `runUntilIdle() async` (gpui `run_until_parked`): repeats `await Task.yield()`
   then `tick()`, **without advancing the clock**, until a round draws no frame
   or the only reason to draw is an active animation (which needs the clock);
   bounded at 64 rounds, then throws `TestHarnessError.notIdle`. A `.task`
   whose work is main-actor and timer-free completes inside it; one awaiting
   real time (`Task.sleep`) does not — a test injects its own clock (deferred,
   HT-Q).
4. Tests never sleep; the harness never reads a wall clock.

**Reasoning.** One frame per action matches the order of real events (input,
then the next tick) and makes "click then assert" one line; the raw `send`
keeps a benchmark's frame count exact. Yield-based settling is the only
in-process way to let main-actor tasks run without a real run loop.

**Cost if wrong.** A test needing a frame between press and release spells it
with `send` + `tick`; nothing is lost.

## HT-F — Action vocabulary: XCUITest's names, AppKit's key routing

**Ruling.**
1. Names from XCUITest (E1, X1), on `TestWindow`, each taking a `TestElement`
   (aimed at the centre of its **visible** frame, the rect its hitbox
   registers at; zero area throws `.notHittable`) or a point:
   `click`, `doubleClick` (clickCount 1 then 2), `rightClick`, `hover`,
   `typeText(_:)`, `typeKey(_:modifierFlags:)` (a `KeyEquivalent` and
   `EventModifiers`), `scroll(byDeltaX:deltaY:)`, `click(forDuration:thenDragTo:)`.
2. MetalUI-only additions where XCUITest has none (gpui's `simulate_*`):
   `drag(from:to:steps:button:modifierFlags:)`, `otherClick`, `magnify`,
   `rotate`, `pressModifiers(_:)` (`.modifiersChanged`), `exitPointer()`,
   `drop(_:at:)`, `send(_:)`.
3. **Key routing mirrors the platforms** (`MetalHostView.keyDown` and SDL's
   `producesText`): while the window has set a text input area (a field is
   focused, `setTextInputArea` non-nil) a key with no ⌘ or ⌃ that produces
   text is delivered as `.textInput`; otherwise `.keyDown` then `.keyUp`.
   `characters` has Shift applied; `charactersIgnoringModifiers` too for a
   letter (AppKit's "ignoring modifiers except Shift"). `typeText` sends one
   such key per `Character`.
4. Every mouse event carries the harness's tracked modifier state (`pressModifiers`)
   unioned with the call's `modifierFlags`, and moves the pointer first with a
   `.mouseMoved` when it is not already at the point (a real pointer travels).

**Cost if wrong.** A routing mismatch shows as a test passing headless and
failing on a platform; pinned by test 1.9 (a plain-letter keymap binding is
silent while a field is focused, CLAUDE.md "Text input").

## HT-G — Queries: the accessibility tree (XCUITest's model) and `.id` frames (gpui's `debug_bounds`)

**Ruling.**
1. **Elements are found through the published `AccessibilityTree`** — the
   model XCUITest queries (identifier, label, role) and the one tree both
   platform bridges publish: `element(identifier:)`, `element(label:)`,
   `elements(role:)`, `elements(where:)`, `focusedElement`. A `TestElement` is
   a value snapshot of one node in the last published tree (`id`, `role`,
   `label`, `value`, `identifier`, `hint`, `frame`, `visibleFrame`,
   `isEnabled`, `isSelected`, `isFocused`, `children`). No match throws
   `.noElement`, several throw `.ambiguous` (listing them) for the singular
   queries.
2. **Layout frames by `.id(name)`**: `frame(ofID:)` / `frames(ofID:)` read the
   window's `Frame.recordElementBounds` record of the last build — every
   element, not only accessible ones — matching ids whose last component is
   `.named(ElementID(name))`. Window content space, logical points. This is
   MG-12's "the inspector is 248 wide".
3. `recordsLayout` (default `true`) turns recording on for the harness's
   windows; `accessibilityClientActive` (default `true`) the tree. A benchmark
   turns both off so a frame does only production work; a query then throws
   `.notRecorded`.
4. `performAccessibilityAction(_:on:)` sends an `AccessibilityRequest`
   (press, increment, decrement, focus, showMenu) as a screen reader would;
   `focus(_:)` is `.focus`.

**Reasoning.** Identifier/label/role queries are what a SwiftUI developer
already knows; using the published tree means a query that works is also a
VoiceOver fact. `.id` gives every element a name without forcing an
accessibility identifier onto layout boxes.

**Cost if wrong.** A layout box with no `.id` and no accessibility node is
unfindable; the test adds `.id` (no state cost beyond what `.id` already
means — a test that adds `.id` changes identity, said in `docs/testing.md`).

## HT-H — Presentations, menus and the menu bar are read at the seam and answered as a platform does

**Ruling.**
1. **No mirror types**: the harness exposes the seam values the window handed
   its platform — `presentedAlert: PlatformAlert?`, `presentedFileDialog:
   PlatformFileDialog?`, `presentedMenu: PlatformMenu?`, `toolbar:
   PlatformToolbar?` — the latest not yet answered or dismissed.
2. Answers are the queued `InputEvent`s a platform sends:
   `respondToAlert(button:)` (title or index) → `.alertResult`;
   `respondToFileDialog(choosing:)`, `cancelFileDialog()` → `.fileDialogResult`;
   `chooseMenuItem(_ path: String...)` (titles, submenus by path) /
   `dismissMenu()` → `.menuAction`; `performToolbarItem(_:action:)` →
   `.toolbarAction`. Each then ticks (HT-E). Choosing a disabled item throws
   `.disabledMenuItem`.
3. **Menu bar (TH-a)**: `TestApp.menuBar` returns `PlatformMenuBar.content()`
   — evaluated afresh, as AppKit does at each open — and
   `performMenuBarItem(_ path: String...)` calls `perform(id)` on that
   evaluation, then ticks every window.
4. **Menu content outside any window (TH-a)**: `MenuEvaluation(@MenuContentBuilder content:)`
   evaluates content into `items: [PlatformMenuItem]` numbered by
   `MenuSession.number` (the window's own numbering; a copy would drift) and
   `perform(_ path:)` runs an item's action directly. No window: no
   `StateDispatch`, so it suits model-driven menus (MetalCreator's View ▸
   Theme), not a `@State` write.

**Cost if wrong.** A menu shown drawn (option off) is driven by clicks on its
accessibility nodes instead; both paths are tested (2.10, 2.15).

## HT-I — Warm frames and work counters (M7-b)

**Ruling.**
1. A `TestWindow` is one `Window` for its life, so its `StateTable`,
   `ShapingCache`, glyph atlas, `AnimationStore` (and its `RasterCache`) and
   texture identities persist across frames: **every frame after the first is
   warm**, by construction, unlike `renderFrame`.
2. `lastFrameWork: FrameWork` (and `frameWork` history, cleared by
   `resetFrameWork()`) per presented frame, summing its builds (a frame may
   build up to three times, `LC-E`, `CR-Q`, `MD-K`): `builds`,
   `layoutMeasureCalls`, `layoutCacheHits`, `layoutCacheMisses` (each build's
   root run, `SA-M`), `rasterizedPixels`, `blurredPixels` (`RasterCache`'s
   per-frame counters), and from the renderer `atlasUploadPixels`,
   `newTextures`, `newTexturePixels`, `rects`, `glyphs`, `images`.
3. **Counted, never timed** by MetalUI. A client's benchmark reads its own
   clock around `advanceFrames`/actions; MetalUI's own tests assert counts.
4. Not counted, deferred (HT-Q): shaping (`ShapingCache` lives in macOS-only
   `MetalUIText`; the portable system has its own caches), GPU time.

**Cost if wrong.** A counter that C13 renames (`RasterCache` is its file) is
re-pointed at merge; the hook file is the only reader.

## HT-J — Text system: CoreText by default on Apple; required elsewhere, thrown not trapped

**Ruling.** `TestApp`/`TestWindow` take `textSystem: (@MainActor () -> any
TextSystem)?`. `nil` is CoreText on Apple platforms (as `App`); off Apple
`nil` throws `TestHarnessError.textSystemRequired` (XP-B: there is no CoreText;
`Window.init`'s trap is never reached). The harness ships no fonts. MetalUI's
own harness tests pass `PortableTextSystem` over `Tests/Fonts/NotoSans-Regular.ttf`
on every platform so their text literals agree on all three.

**Cost if wrong.** An app on Linux writes one more argument.

## HT-K — Colour scheme, scale and environment at open

**Ruling.** `colorScheme:` (default `.light`) is the **platform's** appearance
the window opens with, so a `.dark` window's first frame is dark (palette keys,
`Color(light:dark:)`, the dark theme — MG-12 item 1); `setAppearance(_:)` is a
system switch. `scaleFactor:` (default 1) sets the drawable scale.
`setControlActiveState(_:)`, `setReduceMotion(_:)`, `resize(to:)`,
`setScaleFactor(_:)` simulate the platform. The real `Window` is public as
`window` for `preferredColorScheme`, `keymap`, `environment`, themes.

## HT-L — No pixels

**Ruling.** The harness exposes the last `Scene` (rects, glyphs, images,
transforms, draw list; device pixels) — the observable `DemoFrameDeterminismTests`
already pins across platforms — and **no rendered pixels**: MetalUI has no CPU
rasterizer of a `Scene` (Metal and SDL GPU only). Deferred, owner none; a
pixel test stays a `FakePlatformWindow` test inside MetalUI.

## HT-M — Plain-import guards (`SA-P`)

**Ruling.** Three `typecheckFile` guards with a plain import, each mutated red
once (spec 3.1–3.3): an outside test file can open a `TestWindow`, act, query
and answer (positive); it cannot reach the `package` hooks; it still cannot
construct a `Window`. `MetalUITests` gains a dependency on `MetalUITesting`
so its module is built where `#filePath` expects.

## HT-N — Proof by migration, plain imports

**Ruling.** Four existing tests move, names kept, from `@testable` fakes to the
public harness in the portable target `Tests/MetalUITestingTests` with
**plain** imports (`import MetalUI`, `import MetalUITesting`): a click, a
lifecycle appearance, an alert answer, a context-menu choice (spec 3.5–3.8).
The old copies are deleted, so the count does not move for them. If one's
assertion needs an internal, the lane swaps in another test from the same file
and the record names the swap. Everything else stays on `FakePlatformWindow`.

## HT-O — Scaffold: a generated test target over the harness

**Ruling.** `metalui new` generates `Tests/<Name>Tests/<Name>Tests.swift` and a
`.testTarget` depending on the app's executable target and `MetalUITesting`
(`@testable import <Name>`, one swift-testing test clicking the starter's
button and reading its label). Cross-platform packages pass the system-fonts
`PortableTextSystem` off Apple. `MetalUITesting` joins the refused names
**only after** a generated package of that name is built and fails (`SC-H`).
The env-gated build test builds tests and runs them. **If** a testable
executable cannot be imported on Windows (measured on the VM where one exists,
else stated unmeasured), the generated manifest declares the test target off
Windows only and the record says so.

## HT-P — Lanes: three, sequential, disjoint files

**Ruling.** Lane 1 (host: product, platform, window, input, clock,
lifecycle, layout frames, frame work), lane 2 (inspection: accessibility
queries, element actions, presentations, menus, menu bar, toolbar,
`MenuEvaluation`), lane 3 (proof: guards, migrations, scaffold, docs). Files
in spec §6. Lane 2 extends lane 1's types only through extensions in its own
files.

## HT-Q — Deferred, each with a reason and an owner

1. **Pixels** (HT-L) — no CPU renderer; owner none.
2. **`GPUSurface` draws headless** — no GPU context to hand the closure
   (`MV-`); requests are recorded, not run; owner none.
3. **Shaping counters** — `ShapingCache` is macOS-only `MetalUIText`; owner
   none (a portable counter needs a `TextSystem` hook, a seam change).
4. **Virtual time for `Task.sleep`/clocks in `.task`** — Swift's clocks are not
   MetalUI's; the app injects one; owner none.
5. **IME composition helper** — `send(.textComposition(…))` works; a named
   helper waits for a request; owner none.
6. **Multiple-window key switching** — `setControlActiveState` per window
   covers the observable; a platform-level "key window" model waits for a
   request; owner none.
7. **An in-window menu bar** — SDL draws none (`MN-I` item 3, C12's
   territory); `TestApp.menuBar` reads the seam regardless.

## HT-R — Critic revisions (2026-10-09), each checked against the source at `70e9389`

**Ruling.** The committed design is kept except where named here; the spec
is corrected in the same commit.
1. **The window lookup reads `App.windows`, not `Window.liveWindows`.**
   `liveWindows` is `private static` in `Window.swift` (line 1113), so a
   `package` hook in a new file cannot read it without editing `Window.swift`
   (HT-C 2). `App.windows` is internal and `App.openWindow` appends the window
   (`App.swift` line 148) before its first `drawFrameIfNeeded()` (line 161), so
   `App.testingWindow(for:)` finds it from the renderer's first `beginFrame()`.
2. **`TestElement` is `Equatable`, not `Sendable`.** Its `id` is
   `AccessibilityNodeID`, a public struct wrapping `AnyHashable` and declared
   `Hashable` only; a cross-module public struct is not implicitly `Sendable`,
   so the spelled conformance would not compile under Swift 6. Every harness
   API is `@MainActor`, so nothing needs to send one.
3. **Test 1.35 states no literal.** The design's "6 leaves, one proposal each:
   6" contradicted the stack algorithm (`CN-B`…: a stack measures a child more
   than once, flexibility probes included). The lane derives the per-frame
   measure/hit/miss literals before the run (`SA-M`). Its mutation was
   "`onFrameAdopted` captured only on the first build", which a one-build drag
   frame cannot see; it is now "the frame accumulator not reset at
   `finishFrame`", plus a stale-read arm.
4. **Every lane-2 test names a mutation.** 2.15, 2.17, 2.22, 2.23, 2.25 had
   none; each now names one on the harness declaration it exercises (2.12
   stays the named control for 2.11).
5. **Guard 3.4 is dropped.** `MenuContent`'s requirement is SPI (`MN-D` item 1),
   already pinned by `anOutsideTypeCannotConformToMenuContent`; `MenuEvaluation`
   adds no way to conform, and its proposed mutation ("generic over `Any`")
   would not compile the implementation, so the guard could never be red for a
   real reason. Guards +3, lane 3 +5 tests.
6. **`HeadlessPlatform.run()` returns at once** (said, not implied): a test
   never enters a run loop; the clock is the harness's (HT-E).
7. **Merge debt with C12** named in spec §9: `MenuSession.number` and
   `MenuContent`'s SPI are read by `TestingMenuHooks.swift` alone.

Checked and **kept**: the probe was re-run byte for byte (X1 exit 0, X2 exit 1
with `rightTap`, S0 2/10, S1 all 0, R1–R3 as recorded); every seam type the
spec names (`DropItem`, `AccessibilityActions`, `KeyEquivalent`,
`EventModifiers`, `PlatformMenuBar`, `MouseButton`, `CloseRequestReply`,
`ToolbarActionEvent`, `PlatformPointerStyle`, `SurfaceDrawRequest`,
`Scene.textures`, `Window.setNeedsRedraw`/`needsRedraw`/`hasActiveAnimations`/
`framesDrawn`) exists and is public; `RasterCache.lastRasterizedPixels`/
`lastBlurredPixels` and `NativeLayoutWork` exist (internal, read through
`package` hooks); `MetalUI` re-exports `MetalUIPlatform`, so `MetalUITesting`
conforms to `PlatformWindow` without a direct dependency. No Apple type in the
surface, no platform requirement added, no renderer primitive, no C enum, no
`Window.swift` edit, no pixel change.

**Cost if wrong.** If `App.windows` is ever filled after the first draw, 1.25
reddens and the recorded fallback (set the flag after `openWindow`, draw once)
applies.

## HT-S — Lane 1's measured corrections (2026-10-10)

**Ruling.** Lane 1 (the host) measured these against the source at `70e9389`
plus its own commits; the spec (§2.3, §3.1, §4.1) is corrected in the same
commit.
1. **`runUntilIdle()` returns after four consecutive quiet yields**, not after
   the first round that draws nothing: a `.task`'s continuation and an
   observation hop each need a main-actor turn of their own, so one quiet
   yield can come before the work it waits for. A round is `await
   Task.yield()`, then one tick at `now` when the window is dirty (a window
   dirty only through a running animation counts as quiet: it needs the
   clock). Still bounded at 64 rounds, then `.notIdle(rounds: 64)`. Measured:
   test 1.20's model suspends twice and completes; 1.21's phase-time write
   throws.
2. **`sequenced(before:)` does not exist** in MetalUI (`Gesture.swift` offers
   `exclusively(before:)` and `simultaneously(with:)` only), so test 1.15 puts
   a `DragGesture` and a `.simultaneousGesture(LongPressGesture(…))` on one box.
3. **The gesture arena stamps a press at the first tick after it**
   (`GestureArena.tick`'s `awaitingStamp`: a mouse event carries no
   timestamp). So `click(at:forDuration:thenDragTo:)` delivers the press, draws
   the press's frame at `now`, and only then advances; test 1.14 ticks after
   its raw press. Measured: without that tick 1.14's long press had not run at
   0.6 s (stamped at 0.4) and 1.15's `held` was `false`.
4. **`frame(ofID:)` is the laid-out rect**, in window content space, **before
   any scroll offset or render effect** — what `Frame.recordElementBounds`
   records. Measured (test 1.12): after a −50 wheel delta every row's presented
   rect moved up 50 while `frame(ofID: "row3")` stayed at y 150. The visible
   rect is the accessibility element's (lane 2's `visibleFrame`). Test 1.12 now
   reads the scene's rects for the scroll and pins `frame(ofID:)` unchanged.
   Owner of a scrolled frame query: none (the window keeps scroll offsets per
   scroller, not per element; a `package` hook could compose them later).
5. **Test 1.11's separating half is a raw key reader.** `KeyboardShortcut` and
   `Keystroke` both match case-folded, so "Shift not applied to the
   characters" leaves a ⌘⇧S shortcut firing; 1.11 also reads an unclaimed ⇧A
   at the window's fallback `onInput` (`"A"` in both character fields).
6. **Test 1.13 uses `DragGesture()`** (minimum distance 10):
   `DragGesture(minimumDistance: 0)` reports a change at the press, 9 for 8
   steps (measured).
7. **Test 1.5 separates the leading move at the window's fallback `onInput`**:
   a press recomputes hover too (`Window.swift`'s `.mouseDown` arm), so hover
   alone cannot see the move.
8. **Test 1.37 is two names under `#if canImport(Darwin)`**; off Apple
   `TestApp.init`'s `#else` branch throws whatever `App.hasDefaultTextSystem`
   answers, so the mutation runs on the Apple arm.
9. **A static text's string is its node's `value`**, not its `label` (test 1.2).
10. **`TestApp.windows` holds its windows weakly** and is a computed get-only
    property (spec §2.3 said `private(set) var`): a `TestWindow` keeps its app,
    so a `TestApp` ↔ `TestWindow` cycle would keep a dirty `Window` alive in
    `Window.liveWindows` and make `withAnimation`'s "a frame build is pending"
    answer for later tests in the same process.
11. Small additions: `HeadlessPlatformWindow.options` is a public `var`, it
    records `performTitleBarPress` in `titleBarPresses` (answering `false`),
    and `HeadlessWindowRenderer.scaleFactor` is `public internal(set)`;
    `MetalUITestingTests` also depends on `MetalUIScene` (it reads
    `MUIRect`). `lastFrameWork`/`frameWork` are computed get-only.

**Cost if wrong.** Each item is pinned by the test it names; a later
`sequenced(before:)` or a timestamped mouse event re-spells 1.14/1.15 only.


## HT-T — Lane 2's measured corrections (2026-10-10)

**Ruling.** Lane 2 (inspection) measured these against the source at
`70e9389` plus the branch's commits; the spec (§2.5, §3.2, §4.2) is corrected
in the same commit.
1. **`element(label:)` matches a static text by its string.** A `Text`
   publishes its string as the node's `value` with no `label` (`HT-S` item 9;
   `AccessibilityTreeBuilder`'s `.staticText` node), while XCUITest's `label`
   of a static text is its text. So the label query matches a node's `label`,
   or, for a `.staticText` with no label, its `value`. `TestElement.label`
   stays the node's raw label (a snapshot, not a reinterpretation). Measured:
   tests 2.2 and 2.26 find `Text("Hello")` and `"pressed 1 times"` by label.
2. **A presentation getter answers `nil` when the option makes the window
   draw it.** `presentedAlert`, `presentedMenu`, `presentedFileDialog` and
   `toolbar` read `HeadlessPlatformWindow.options` at the call: with
   `presentsAlertsNatively`/`presentsMenusNatively`/`showsToolbarNatively`
   off the window draws (an `.alert` node, `.menuItem` nodes, the `$toolbar`
   strip) and the test drives it through the tree (2.10, 2.15, 2.22); with
   `presentsFileDialogs` off the window completes the dialog as failed. Only
   the latest request is read (one is in flight per window, `SV-B`); it is
   answered once the harness sends its result or the window dismisses its
   token. The answered tokens live in one internal stored property on
   `TestWindow` (`answered`) — the only lane-1 file lane 2 edits.
3. **A standard menu-bar item is not performed.** `PlatformMenuBar.perform`
   never sees a `standardAction` item (Quit, Copy …: the platform's own
   command), and the headless platform has none to run, so
   `performMenuBarItem` throws `.noMenuItem` for one. Owner: none (a test of
   Quit drives `HeadlessPlatform.simulateTerminateRequest()`).
4. **A popover is in the tree one tick after the frame that opens it.** A
   popover anchors to the last frame's bounds, so the open frame asks for one
   more (`window.needsRedraw` true after `TestWindow.init`) and the next
   display-link tick draws it (test 2.23 pins both halves). The harness keeps
   `HT-E`'s "an action draws one frame"; a test ticks.
5. **A `Button`'s node is its chrome, not its `.frame` wrapper.** The
   accessibility frame of `Button("Save").frame(width: 80, height: 30)` is
   the 52 × 24 bordered button centred in the 80 × 30 frame (Noto Sans
   through the portable text system, so equal on every platform); 2.1's and
   2.5's literals are re-derived from that.
6. **`performAccessibilityAction` takes an `AccessibilityActions` set**:
   each member runs, in the order press, increment, decrement, show-menu, then
   one frame; it answers whether the window handled every one (`false` for an
   empty set). `focus(_:)` is `.focus`, then one frame. Both throw only
   `.notRecorded` (accessibility off).
7. **`MenuEvaluation.perform` runs the action directly** and refuses a
   disabled item (`.disabledMenuItem`) or a non-command item (`.noMenuItem`);
   `item(_:)` returns any item on the path, disabled or a submenu.
   `testingEvaluateMenu` hands back only enabled actions.

**Cost if wrong.** Each item is pinned by the test it names; if `Text` ever
publishes its string as a label, item 1's fallback is dead code and 2.2 stays
green.

## HT-U — Lane 2's verifier findings, measured (2026-10-10)

**Ruling.** Lane 2's verifier ran the root package in `swift:6.4-noble` and
the named mutations; the spec (§4.2) is corrected in the same commit.
1. **`performMenuBarItem` marks every window dirty before its tick.** A
   menu-bar action runs outside window input, so a model write reaches a
   window only through the observation hop (`markDirtyFromObservation`),
   which is synchronous on macOS only: on Linux a swift-testing `@MainActor`
   test runs off the main thread and the hop is a later `Task`, so the tick
   found the window clean and drew nothing (2.18 red in the image). The
   harness's promise "then draws a frame in every window" (`HT-E`) now holds
   on every platform; a toolbar or menu answer needs no change, since it
   arrives as window input, which dirties the window itself. Test 2.27 pins
   it on macOS with a plain-class model (no observation at all).
2. **The editing shortcuts are the platform's**: `TextEditing` uses ⌘ on
   macOS and ⌃ elsewhere, so a test that copies or selects all sends
   `.command` under `#if os(macOS)`, else `.control` (2.25). The harness adds
   no helper.
3. **A popover's node is not another root.** It sits inside the window's
   one root, so "the query walk visits only `roots.first`" and "only the last
   root" both leave 2.23 green; 2.23's mutation is "the walk skips the
   children of a `.popover`", which reddened 2.23 alone.
4. **Three claims gain pins**: `presentedAlert` reads a token the window
   dismissed as answered (2.29), a standard menu-bar item is refused (2.28),
   and `respondToAlert(button:)` refuses a shared title as `.ambiguous`
   (2.30).

**Cost if wrong.** If the observation hop ever becomes synchronous off macOS,
item 1's `setNeedsRedraw` costs nothing (one frame either way).

## HT-V — Lane 3's measured corrections (2026-10-10)

**Ruling.** Lane 3 (proof and documentation) measured these against the
branch at `cafc337`; the spec (§3.3, §4.3) is corrected in the same commit.
1. **Two of the four migrations are swaps** (`HT-N`'s rule). 3.7's
   `anAlertResultWritesIsPresentedFalseThenRunsTheAction` asserts the
   action's owner through `StateDispatch.owner`, and 3.8's
   `aChosenItemRunsItsActionFromInputUnderStateDispatch` reads
   `Window.stateTable` — both internal — so they stay where they are and
   `AlertTests`' 2.23b `aStaleAlertAnswerNeverReachesTheNextAlert` and
   `ContextMenuTests`' 1.3 `aMenuActionWithAStaleTokenRunsNothing` moved
   instead, each keeping its named mutation. 3.5 and 3.6 moved as named. The
   moved tests use plain-class models plus `setNeedsRedraw()` and a tick,
   never `@Observable` (the hop is asynchronous off macOS, `HT-U` item 1),
   `.frame` for the old `cssWidth`, and 3.8 a two-item menu for the C1 shape
   (the token is what it pins). 3.5's original named no mutation; its
   recorded one is "`runClick` called twice in `dispatchClick`".
2. **Refused names, measured** (`SC-H`; a `--local` package generated as
   `Probe`, renamed by hand, built on macOS): `MetalUITesting` fails at graph
   load (`multiple packages … declare targets with a conflicting name:
   'MetalUITesting'`) and was already refused by the `MetalUI` prefix;
   **`Testing` passes `swift build` and fails `swift build --build-tests`**
   (`unknown attribute 'Test'`: the test file's `import Testing` reaches the
   app's module), measured twice, the second in a fresh build directory, so it
   joins the refusal set and leaves the look-alike list. **`XCTest` is not
   refused**: its first failure was an instrument fault (a `Testing` module
   left in the shared build directory by the run before it); in a fresh build
   directory it built and its generated test passed.
3. **A keyword app name is imported in backticks.** `class`, `func` and
   `Self` (accepted names since `SC-H`) failed `swift build --build-tests`
   with the import unescaped (`expected identifier in import declaration`)
   and built and passed with `` @testable import `class` `` (`Self` likewise),
   so `testSource` escapes a name in `swiftKeywords`.
4. **The generated test target is declared on every platform.** Whether a
   testable executable imports on Windows is **unmeasured**: the UTM VM was
   stopped and `ssh metalui-win` timed out, and starting it was out of this
   lane's budget. Owner: the first Windows run of a generated package (a CI
   consumer job or the VM); if it fails, `HT-O`'s fallback applies (the
   manifest declares the test target off Windows only).
5. **The cross-platform test's Linux arm** (`SystemFonts.resolver()` plus
   `PortableTextSystem`) is compiled and run only where the env-gated tests
   run it, and this lane ran it in neither Linux image: it needs installed
   system fonts, and `Backends/SDL/linux/Dockerfile` installs no font package
   (unmeasured there; owner: a Linux consumer run with fonts). The env-gated
   `aGeneratedPackageBuildsAgainstThisCheckout` (3.11) builds and runs both
   packages on macOS, the cross-platform one on its CoreText arm.

**Cost if wrong.** Each item is pinned by the test it names (3.9 for the
backticks, 3.10 for the refusals); a Windows failure costs one manifest
condition and a migration note.

## HT-W — Lane 3's mutations, measured (2026-10-10)

**Ruling.** Each lane-3 row of spec §4.3 was mutated once on `6d3da45`
from a copy, native build, full unfiltered `--no-parallel` run, source
restored, `git status --short` empty after each. Every one reddened its
test (3141 tests per run):
1. **3.1's mutation needs a companion edit to be measurable.** Making
   `TestWindow.click(_ element:modifierFlags:)` `internal` also stops
   `MetalUITestingTests` compiling (its files import the harness plainly),
   so the build fails before the guard runs. The measured spelling makes it
   `internal` **and** switches those twelve files to `@testable import
   MetalUITesting` for the run: then only the plain-import guard can see the
   change, and it reddened exactly
   `anOutsideTestFileCanDriveATestWindowWithAPlainImport`.
2. 3.2 (`testingElementBounds` made `public`): exactly
   `anOutsideFileCannotReachTheTestingHooks`. 3.3 (`Window.init` made
   `public`): exactly `anOutsideFileStillCannotConstructAWindow`.
3. 3.5 (`runClick` called twice in `dispatchClick`): 113 tests, the moved
   `aClickInsideTheBoundsRunsTheHandler` among them. 3.6 (`previous[key] ??
   returned[key]` → `returned[key]` in `LifecycleStore`): 41 tests, the moved
   `anIfThatInsertsContentRunsItsOnAppearOnce` among them. 3.7 (drop `token ==
   result.token` from `handleAlertResult`): exactly
   `aStaleAlertAnswerNeverReachesTheNextAlert`. 3.8 (skip the menu session's
   token comparison): exactly `aMenuActionWithAStaleTokenRunsNothing`.
4. 3.9, drop the test file: `aGeneratedPackageHasATestTargetOverTheHarness`
   and `theDefaultPackageIsMacOSOnlyAndDependsOnTheRepositoryByGitURL` (the
   file listing). Never escape a keyword:
   `aGeneratedPackageHasATestTargetOverTheHarness`, plus the five
   `AppKitPresentationTests` sheet issues of `CI-AF`, which that one run also
   read (an environment flake, not the mutation: no other run here read them).
5. 3.10, drop the `MetalUI` prefix refusal: `metalUITestingIsARefusedName`
   and `aNameThatIsNotAModuleNameIsRefusedWithItsReason`. Drop the `Testing`
   entry: exactly `metalUITestingIsARefusedName`.

**Cost if wrong.** None to the code; the spec's 3.1 row now names the
companion edit, so a re-run of the mutation measures the guard and does not
stop at a build failure.


## HT-X — The merge with master `f2fe54a` (2026-10-10)

**Ruling.** Master published §88–§90 while this branch was open; merging it
made three things true, each pinned.
1. **`Platform.setMenuBar(_:) -> Bool` (`SG-A`) is a new defaultless
   requirement** and `HeadlessPlatform` implemented the old `Void` spelling
   (the root package stopped compiling at the merge). The honest answer is a
   public option, **`HeadlessPlatform.showsMenuBarNatively`**, default `true`
   (AppKit's answer: nothing is drawn, `TestApp.menuBar` reads the seam); off
   (SDL's answer) the window draws the 25-point bar strip under `$menubar` and
   a test drives it through the tree like any drawn menu. Pinned by 2.31
   `aMenuBarThePlatformDeclinesIsDrawnAndDrivenThroughTheTree`, mutation
   `setMenuBar` answers `true` regardless of the option. `HT-Q` item 7 ("an
   in-window menu bar — SDL draws none") is **discharged**: C12 built it.
2. **`Scaffold.swift` conflicted**: master's `SG-D` makes
   `MetalUIPortableText`/`MetalUISystemFonts` unconditional because a test
   target naming them conditionally fails on macOS; the generated test target
   (`HT-O`) had copied the condition. The merge lists them unconditionally on
   the executable and the test target; `docs/testing.md` says so.
3. **`.keyboardShortcut`'s default modifier is the primary one** (`SG-B`:
   `Modifiers.primary`, ⌘ on Apple and ⌃ elsewhere). Three lane tests
   wrote `.command` (`typeKeyWithCommandFiresAKeyboardShortcut`,
   `menuEvaluationReadsContentOutsideAnyWindow`,
   `aContextMenuIsReadAndAnItemChosenByTitle`) and failed in the noble image
   at the merge (`.command` is Super there); they now write `.primary`,
   value-identical on macOS. Test 2.25's rule (`HT-U` 2) was this one.
4. **Count debt**: every count in `CLAUDE.md` is the merge's (record §91 §12).

**Cost if wrong.** A third platform answer for `setMenuBar` adds nothing: the
option is one Boolean.

## HT-Y — A closed window is idle; `runUntil(timeout:_:)` waits for an effect (2026-10-31)

**Ruling.** Report: MetalFlow's three quit tests (`quitWithDirtyDraftSaveThenQuits`,
`dirtyDraftAndRunningRunsAsksBothInOrder`, `closingTheWindowWithRunningRunAsksAndSuspends`) threw
`.notIdle(rounds: 64)` a few times a day, only under machine load. Record §171.
1. **`runUntilIdle()` counts a closed window as clean.** Measured in a copy of MetalFlow at its
   pre-`49144ee` tests against this branch with a per-round trace: every failing run printed
   `..c!c!c!…` — two quiet yields, then 62 rounds where the window was dirty, the tick drew nothing
   and the window was closed. Each test answers its last alert with work that hops off the main
   actor (a detached save, an actor's `suspend`) and then approves the termination or close;
   `App.replyToTerminateRequest(true)` closes every window (`endEverything`), and a closed window
   draws nothing more (`AS-B` item 4, `drawFrameIfNeeded`'s first line), so the model's last writes
   left `needsRedraw` `true` for good. Load decided only whether the hop landed inside the four
   quiet yields (4 of 10 runs failed under 24 `yes` processes on 12 cores, 1 of 14 alone) or
   after them. With the fix, 0 of 15 under the same load. `needsRedraw` itself is
   unchanged (a closed window's flag is honest: the frame is owed, never drawn); the harness
   decides what idle means. The quiet yields still run, so main-actor work queued behind the
   close completes. The 64-round bound and the four quiet yields (`HT-S` item 1) stand.
2. **`runUntil(timeout: Duration = .seconds(10), _ condition: () throws -> Bool) async throws`**:
   each round draws one tick if the window is dirty and open, then reads `condition` (returns when
   it holds, so a condition about the window reads the frame its last write drew), then checks the
   deadline, then `await Task.yield()`. It never moves `now`. Past `timeout` it throws the new
   **`TestHarnessError.timedOut(after: Duration)`**. `timeout` is a `ContinuousClock` reading and the
   harness's only wall-clock read (amending `HT-E` item 4): it bounds a failure only, so a slow
   machine waits longer and never fails sooner. This is the harness spelling of what MetalFlow wrote
   by hand (`waitUntil`, 200 000 yields, drawing nothing): work off the main actor is invisible to
   `runUntilIdle()` by construction (`HT-E` item 3), so a test waits on the effect it asserts.

**Reasoning.** A raised round cap would not have helped: the closed window's flag never clears, so
any cap is reached. gpui's `run_until_parked` parks on an empty foreground queue, which a closed
window does not refill; treating the closed window as having no frame to draw is the same answer.
A round-bounded `runUntil` would reintroduce the load dependence (the off-actor work takes an
unknown number of yields); a real-time bound is the only one a busy machine cannot trip early.

3. **`runUntil` settles with `runUntilIdle()` once the condition holds** (added after Linux CI,
   PR #158, job "Root package (Linux)", Swift 6.4 noble: `runUntilWaitsForLateWorkAndDrawsIt` read
   the box 10 wide, not 50). A condition about the model can hold before the window knows it is
   dirty: when the write's invalidation is an observation hop (`Window.markDirtyFromObservation`'s
   off-main arm, which Linux takes for a main-actor write too, "the observation hop is asynchronous
   off macOS"), the hop is queued behind `runUntil`'s next turn, so "draw, then read the condition"
   returned with the frame undrawn. Reproduced on macOS by writing from another thread while the main
   actor waits (`runUntilDrawsAWriteWhoseInvalidationHops`): red 3 of 3 on the item-2 spelling, green
   after. The settle is bounded by its own 64 rounds, not by `timeout`; a closed window is clean to
   it (item 1), so `runUntil` still returns when an approved termination closes the window.

**Mutations** (branch `fix/run-until-idle-load`; the item-3 spelling, `HarnessSettleTests`; the item-2
spelling's table at `e719fb0a` is superseded):
- `isDirtyAndOpen` without `&& !platformWindow.isClosed` → reddens
  `runUntilIdleReturnsWhenAnApprovedTerminationClosesTheWindowMidSettle`,
  `runUntilIdleTreatsAClosedDirtyWindowAsIdle`, `runUntilReturnsWhenAnApprovedTerminationClosesTheWindow`.
- `runUntil` without `await Task.yield()` → reddens `runUntilWaitsForLateWorkAndDrawsIt`,
  `runUntilDrawsAWriteWhoseInvalidationHops`, `runUntilDrawsWhileItWaitsForADrawnCondition`,
  `runUntilReturnsWhenAnApprovedTerminationClosesTheWindow` (each times out).
- `runUntil` without its per-round draw → reddens `runUntilDrawsWhileItWaitsForADrawnCondition`
  (only a condition about the drawn window can see it now: the closing settle draws a model write).
- `runUntil` without its closing `runUntilIdle()` → reddens `runUntilDrawsAWriteWhoseInvalidationHops`.
- The deadline arm `return` instead of `throw` → reddens `runUntilThrowsTimedOutWhenTheConditionNeverHolds`.
- **The condition read before the draw stays green: not observable.** With the closing settle, reading
  first only finds a drawn condition one round later and a model condition's frame is drawn by the
  settle; the item-2 table's row for it (reddening `runUntilWaitsForLateWorkAndDrawsIt`) no longer
  holds. The order is kept as the cheaper one.

**Cost if wrong.** A test that wanted `runUntilIdle()` to fail on a closed dirty window has no such
signal; `platformWindow.isClosed` says it directly.

## HT-Z — Work only the clock can finish never dirties the window (2026-10-31)

**Ruling.** Report: MetalFlow — `runUntilIdle()` threw `.notIdle(rounds: 64)` straight after
`window.scroll` over a `ScrollView` in a `VStack`; `advance(by: 5)` first made it settle. The
documented contract ("a running animation does not count: it needs the clock", `HT-E` item 3,
`HT-S` item 1) was false for three clock-driven effects. Record §173.
1. **The scroll indicator's fade is a live animation.** Measured with a per-round trace (a throwaway
   test, not kept): after a −2000 wheel, every tick at `now == 0` drew a frame and left
   `needsRedraw == true` with `hasActiveAnimations == false`; the same tree under
   `.scrollIndicators(.hidden)` was clean from the first round; `advance(by: 1.1)` cleaned it.
   `ScrollChrome.paintIndicator` asked for its fade frames with `requestAnotherFrame()`, which
   `Window` honours with `setNeedsRedraw()` — the fade's age is `PaintPass.timestamp −
   lastScrollTime`, and a frozen clock never ages it. It now raises `noteActiveAnimation()`, as the
   framework's rule for live animation says (CLAUDE.md "Always"; `identity-state.md`): the link
   keeps drawing (`drawFrameIfNeeded`'s guard reads `hasActiveAnimations`), a frame per tick as
   before, ending on the frame the alpha reaches 0, and `needsRedraw` stays `false`. There is no
   framework scroll momentum: momentum is the platform's event stream (`ScrollLatch`), so nothing
   else was clock-driven in a scroll.
2. **A pending gesture or tooltip timer keeps the link without dirtying.** The same trace shape,
   measured: a held `onLongPressGesture(minimumDuration: 0.5)` and a hovered `.help` each threw
   `.notIdle(64)`: `Window` ended every frame with `setNeedsRedraw()` while
   `gestureArena?.needsTicks` or `tooltipTracker.isPending` (`IX-C` item 4, `MN-P` item 2). Both are
   replaced by `Window.awaitsATimer` (internal), read live by `drawFrameIfNeeded`'s guard
   (`needsRedraw || hasActiveAnimations || awaitsATimer`): each tick still reaches
   `advanceGestures`/`advanceTooltip` ahead of the frame and still draws one frame while pending
   (`aPendingGestureKeepsFramesComingOnlyWhilePending`'s `[1, 1, 1, 1, 0, 0, 0]` and
   `thePendingTooltipKeepsTheLinkAwakeOnlyWhilePending`'s `[1, 1, 1, 0, 0]` unchanged), and a
   matured timer dirties through its callbacks as before.
3. **No new API.** The existing contract is now true, so `runUntilIdle()` is unchanged and no
   `settleScroll()`/`runUntilIdle(advancingClock:)` is added: a test that wants the fade finished
   moves the clock (`advance(by: 1)`, the fade being 0.6 s opaque and 0.4 s of ramp), which is the
   harness's existing spelling for time.

**Reasoning.** The harness could not tell the clock's dirt from a change: `needsRedraw` is one
`Bool`, set the same way by both. Teaching it "clock-only" would have kept the window lying about
being dirty; making the window honest fixes the real display link too (`Window.aFrameBuildIsPending`
no longer reads a fade or a held press as a pending build, so an empty `withAnimation` during one
parks nothing — the harm `aFrameBuildIsPending`'s doc comment measured for an animation). The draws
are unchanged, so the display link pauses on the same frames on AppKit and SDL.

**Mutations** (branch `fix/settle-scroll-momentum`, at `49bbee6a`; `ClockOnlySettleTests` is
`Tests/MetalUITestingTests/ClockOnlySettleTests.swift`):
- `ScrollChrome.paintIndicator`: `pass.frame.noteActiveAnimation()` → `pass.requestAnotherFrame()` →
  reddens `runUntilIdleReturnsAfterAScrollWhileTheIndicatorIsStillFading` (`.notIdle`),
  `theIndicatorRequestsFramesWhileFadingAndStopsWhenDone`,
  `theIndicatorStillFadesAndTheWindowReturnsIdleAfterWakingFromAPausedLink`,
  `aNeverScrolledScrollViewPaintsNoIndicatorOnTheWindowsPreTickFirstFrame`,
  `visibleIndicatorsPaintAsAutomaticAndNeverAsHidden`,
  `aProposalScrollViewsIndicatorFadesOnTheSameRampAndIsClippedLikeTheContent`.
  `aHiddenIndicatorsScrollWasAlwaysIdle` stays green: the separating arm.
- `if gestureArena?.needsTicks == true { setNeedsRedraw() }` restored at the end of the frame →
  reddens `runUntilIdleReturnsWhileALongPressIsHeldShortOfItsDuration` only.
- `if tooltipTracker.isPending { setNeedsRedraw() }` restored → reddens
  `runUntilIdleReturnsWhileATooltipIsPending` only.
- The guard without `|| awaitsATimer` → reddens `aPendingGestureKeepsFramesComingOnlyWhilePending`,
  `thePendingTooltipKeepsTheLinkAwakeOnlyWhilePending` (the link would pause mid-press; the harness's
  own tests stay green because its `tick()` fires regardless of the pause).

**Cost if wrong.** A caller that read `needsRedraw` to learn a fade or a held press was in progress
reads `hasActiveAnimations` (the fade) and has no public reading for a pending timer; none was found
outside the tests updated here.

## HT-AA — A natively presented menu swallows keys (2026-11-06)

**Ruling.** Report: MetalCreator, measured on real AppKit: with a pull-down `Menu` open (native
`NSMenu`, tracked modally) six presses of A/D/P, each a `.keyboardShortcut` on a hidden button, never
reached the window; the tool never changed. The headless harness fired the shortcut and left the menu
open (`HT-X` 1: a requirement answers as the platform does).
1. **`TestWindow.typeKey`/`typeText` deliver nothing while `presentedMenu != nil`** (`deliverKey`'s
   first line), and deliver again once the menu is chosen or dismissed. `presentedMenu` is non-`nil`
   only with `presentsMenusNatively` on, so a drawn menu (SDL's answer) is unaffected. Raw
   `send(_:)` stays raw: it is the escape hatch and reaches the window as written.
2. **Escape closes the menu (`dismissMenu()`) and is not delivered. ASSUMED, not measured**: it is
   AppKit's documented menu-tracking behaviour and the only key the ruling gives an effect.
   **A menu's own key equivalents select nothing. ASSUMED**: tracking is modal, so a ⌘C shown beside
   "Copy" in an open context menu is not tested by the harness; a test chooses by title.
3. **SDL read, not changed.** `SDLPlatform.presentMenu` answers `false` (`MN-C` item 3): `Window`
   draws the menu in its own tree and keys reach the window like any key, so the bug does not exist
   there; `aDrawnMenuDoesNotSwallowKeys` pins the headless mirror of that answer.

**Mutations** (`HarnessMenuTests`): `deliverKey` without the `presentedMenu != nil` early return
reddens `aKeyIsSwallowedWhileAMenuIsOpenAndFiresAfterIt` and `escapeClosesAnOpenMenuAndSelectsNothing`;
the Escape arm removed reddens `escapeClosesAnOpenMenuAndSelectsNothing` only.

**Cost if wrong.** A test that typed a key to an open menu and expected the shortcut to fire now
sees nothing; it dismisses the menu first (`dismissMenu()`). If AppKit's Escape or equivalents differ
from the assumption, the harness is a step ahead of or behind it until measured.

## HT-AB — A test window renders to pixels through a macOS-only target (2026-11-09)

**Ruling.** Alloy gap G25: README screenshots of a headless `TestWindow` without the desktop.
`Renderer.renderOffscreen` drew every glyph blank because the window's `GlyphAtlas` was unreachable
(`Window.glyphAtlas` internal, `HeadlessWindowRenderer.finishFrame` dropped it).
1. **Portable half, in `MetalUITesting`.** `HeadlessWindowRenderer.lastAtlas` keeps the atlas of the
   last presented frame (the window's own object, shared), and `TestWindow.glyphAtlas` reads it. Two
   read-only properties, no import change (`HT-A` holds). This alone is Alloy's fallback: an app may
   `upload(testWindow.glyphAtlas!)` and call `renderOffscreen(testWindow.scene, ...)` itself.
2. **Helper, in a new macOS-only target `MetalUITestingSnapshot`** (library product, test targets only,
   in the manifest's `#if os(macOS)` list, `PC-A`): `TestWindow.snapshot() throws -> CGImage`,
   `snapshotPNG() throws -> Data`, `SnapshotError`. It depends on `MetalUITesting` and `MetalUIRender`;
   no existing macOS-only target did, and Metal, CoreGraphics and ImageIO cannot enter the portable
   one. Size is content size times the window's scale factor (there is no `scale:` argument: the
   scale is the window's, set at `TestWindow(scaleFactor:)`, so scene and image cannot disagree).
   sRGB, premultiplied, transparent where nothing paints. A fresh `Renderer` per call, so no state
   leaks between snapshots.
3. **Why both, not the fallback alone.** The fallback makes every app re-derive the device-pixel size,
   the BGRA-to-CGImage wrap and the PNG encoding, and expose a `Renderer` to its tests. The helper
   costs one target. Two properties are the seam the helper stands on and stay public.
4. **Linux and Windows: out of scope.** SDL_GPU has no offscreen readback path in `MetalUITesting`;
   an app there reads `scene` for structure and takes screenshots with the real window
   (`docs/probes/window-capture/`) or its own SDL_GPU readback (`MetalUISDLGPU`, `GB-` rulings).
   `snapshot()` does not exist off macOS.

**Mutation** (`TestWindowSnapshotTests`): `snapshot()` passing an empty `GlyphAtlas` reddens `aSnapshotIsPointsTimesScaleWithTheRectangleAndTheText` (both scales, the glyph arm only); record 254.

**Cost if wrong.** A caller wanting a scale other than the window's opens the window at that scale.
The snapshot reads the last presented frame, so a test ticks first.

## HT-AC — Menu items are chosen by accessibility identifier too (Alloy gap G26; record 258; class `M`, no divergence)

**Ruling.**

1. `TestWindow.chooseMenuItem(accessibilityIdentifier:)`, `TestApp.performMenuBarItem(accessibilityIdentifier:)` and
   `MenuEvaluation.item(accessibilityIdentifier:)` / `perform(accessibilityIdentifier:)` are the id spellings of the title
   ones (`HT-H`), over the identifiers `MN-AL` carries. The search is depth-first through submenus (the menu bar: through every
   menu in order) and takes the first match, as the title walk takes the first title.
2. The refusals are the title variant's: no menu presented throws `nothingPresented("menu")`; no such item, or a match that is
   a submenu, a separator or (menu bar) a standard item throws `noMenuItem`; a match that is disabled, or inside a disabled
   submenu, throws `disabledMenuItem`; a refused choice answers nothing and runs nothing. No new `TestHarnessError` case
   (the enum is exhaustive for callers): the error's path is `["accessibilityIdentifier \"<id>\""]`.
3. `TestWindow.chooseMenuItem(_:)` keeps its variadic title spelling; the label tells the two overloads apart.
   `PlatformMenu.item(accessibilityIdentifier:)` (`MN-AL`) stays the read-only lookup that ignores enablement.

**Reasoning.** An app that sets `.accessibilityIdentifier("fork-<uuid>")` on a menu item (G24) has no title to assert on when
the title is user data; the id is the stable name. Enablement and depth follow the title path so the two cannot disagree.

**Mutation** (`HarnessMenuTests`): dropping the `.submenu` recursion in `MenuPath.resolve(accessibilityIdentifier:)` reddens
`anItemIsChosenByIdentifierIncludingInASubmenu`, `choosingByIdentifierRefusesTheWayChoosingByTitleDoes`,
`menuEvaluationFindsAndRunsAnItemByIdentifier`, `aMenuBarCommandIsPerformedByIdentifier`; dropping the `isEnabled` guard reddens the
second and third; not drawing after a menu-bar id command reddens `aMenuBarCommandIsPerformedByIdentifier`.

**Cost if wrong.** Two items sharing an identifier choose the first, silently.

## HT-AD — `typeText` types a newline as Return and a tab as Tab (Sift gap G16; record 396; class `M`, no divergence)

**Ruling.**

1. In `TestWindow.typeText`, a `"\n"`, `"\r"` or `"\r\n"` Character is delivered exactly as `typeKey(.return)` delivers Return (a
   key press and release of `ControlKeys.returnKey`, `"\r"`), and `"\t"` exactly as `typeKey(.tab)`, whether or not a field has the
   caret. Every other character is unchanged (`HT-F` item 3: committed text while a field has the caret, else a key press).
2. One frame at the end of the call, as before.

**Reasoning.** On macOS pressing Return in a text view arrives as a key event for `"\r"` (`insertNewline:`), not as committed text;
Tab likewise (`insertTab:`). Before this, `typeText("a\nb")` typed `ab`: the `"\n"` is a control character, so it never took the
`.textInput` path, and as a key event carrying `"\n"` nothing handles it. `"\r\n"` is one Swift `Character`, so it is one Return.

**Mutation** (`HarnessInputTests`): removing the newline branch in `typeText` reddens `typeTextTypesANewlineAsReturnInACodeView`,
`aCarriageReturnLineFeedIsOneNewline` and `aNewlineSubmitsASingleLineField`; sending the tab as `.textInput("\t")` reddens
`typeTextTypesATabAsTheTabKey` (a tab was already a key event, so removing the branch changes nothing: that test pins the ruling). No steady-frame cost test: a harness-only change, no shared view code.

**Cost if wrong.** A test that wants a literal newline character as committed text into a focused field cannot get one from
`typeText`; it uses `send(.textInput("\n"))`.

## HT-AE — `TestWindow.drawnTextColors(in:)` reads the colours an element's text was drawn in (Sift gap G19; record 400; class `M`, no divergence)

**Ruling.**

1. `TestWindow.drawnTextColors(in element: TestElement) -> [Hsla]`: the colours of the last presented frame's glyphs whose centre lies in
   `element.frame` (window points times the scale factor, against the scene's device pixels), in paint order, consecutive equal colours
   as one entry (one per styled run). An element with no text answers `[]`; a container answers every text inside it. The colours are as
   drawn: theme and scheme resolved, the opacity in effect folded into the alpha. It reads `allGlyphs`, so text inside an opacity group,
   a blur or a masked clip is reached.
2. **Zero production cost.** Nothing is recorded while a frame draws: the association is made at query time from the scene the
   headless renderer already keeps (`lastScene`) and the element's published frame. `Sources/MetalUI`, `MetalUIScene` and
   `HeadlessWindowRenderer` are unchanged; the new code is one method in `MetalUITesting`. No element-id to glyph-run table was
   needed, so none is recorded on any platform.
3. Not `TestElement.drawnTextColors`: a `TestElement` is a value snapshot of a tree node with no window to read a scene from.
   The spelling is the window's, beside `allGlyphs`, taking the element as the input actions do.
4. Order is paint order within the scene; text in an offscreen group follows the scene's own (`allGlyphs`).
5. Limits: glyph containment is by centre, so overlapping elements (a label drawn over another's frame) both see the glyph; compare with
   `Hsla.toRgba()` within a tolerance, not `==`, against a colour written another way (an HSLA round trip moves low bits).

**Mutation** (`DrawnTextColorsTests`): ignoring the frame reddens the one-colour test; dropping the run dedupe or reversing the order
reddens the run test; ignoring the scale factor reddens the 2x arm; reading `scene.glyphs` for `allGlyphs` reddens the offscreen-group test (an ellipse clip) and the container test; dropping the opacity from the alpha reddens the opacity test.
`askingForDrawnTextColorsCostsTheFrameNothing` pins the cost: two identical windows, one asked every frame, sum equal `FrameWork`
(builds, requests, prepaints, paints, memo counters) over four steady frames, equal glyph counts, and `MemoryLayout<MUIGlyph>.stride`
unchanged.

**Cost if wrong.** Text drawn through a `GPUSurface` is not in the headless scene (`HT-Q`) and answers `[]`.

## HT-AF — A standard menu item is performed as AppKit performs it, `drawnText(in:)` reads the strings a frame drew, `images(in:)` its quads (Plexus gaps; record 479; class `M`, no divergence)

No SwiftUI probe: these are harness APIs, and SwiftUI has no in-process test surface (`HT-B`). They are modelled on XCUITest, whose `performClose` /
`typeKey` equivalents act on the key window, and on the harness's own `drawnTextColors(in:)` (`HT-AE`) and `allImages`.

**Ruling.**

1. **`performMenuBarItem` runs a standard item's simulated command (amends `HT-T` item 3).** `HT-T` refused a standard item because `PlatformMenuBar.perform`
   never sees one and the headless platform has no command to run; that stays true, so the item is still never handed to `bar.perform`. The harness runs what AppKit
   runs for it instead, then draws a frame in every open window:
   - **Close** is a close request on the key window (the last window the platform made key, else the last one open): `HeadlessPlatformWindow.simulateCloseRequest()`, so
     `Window.onCloseRequest` is asked and a `.cancel` or `.later` keeps the window (`TestWindow.requestClose()`'s path; AppKit's `performClose`). With no open window the
     item is disabled, as AppKit's is: `.disabledMenuItem`.
   - **Quit** is the platform's terminate request, `HeadlessPlatform.simulateTerminateRequest()`: `App.onTerminateRequest` if set, else the walk asking each window's
     `onCloseRequest` in turn (`SG-M`, `AS-C`); a `.later` stays pending until `replyToTerminateRequest`, which answers the platform (`terminateReplies`). The
     application menu's title carries the process name, so a test finds the item by `standardAction`, or reads `app.menuBar`.
   - **Minimize** and **Zoom** send `.minimize` and `.toggleZoom` for the key window (`TestWindow.windowActions`).
   - **Any other standard item** (About, Hide, Hide Others, Show All, the Edit commands, Bring All to Front) throws the new
     `TestHarnessError.unsupportedStandardMenuItem(path, action:)`, whose description names the action. The edit commands are not simulated: AppKit routes them down
     the responder chain and enables them by validation, which the headless platform does not model, so a test drives them with `typeKey` or the clipboard calls.
   - `performMenuBarItem(accessibilityIdentifier:)` routes the same way. The change to `HT-T`: a standard item no longer throws `.noMenuItem`; it throws the new error or
     runs. Every other `HT-T`/`HT-H` refusal (no such item, disabled, a submenu) is unchanged.
2. **`TestWindow.drawnText(in:) throws -> [String]`, `allDrawnText`, `recordsDrawnText`.** A scene glyph carries an atlas key and no characters, so the strings cannot be
   read after the fact. They are taken from the text system as it places them: `TextPlacementTap` (`MetalUITextSystem`, `package`), a static optional closure that
   `CoreTextTextSystem.placeGlyphs/layOut` and `PortableTextSystem.placeGlyphs/layOut` call with the string and the placed glyphs. **The tap is `nil` in every shipped app and in
   every test window that never asks**: off, a placed run costs one load and a branch, builds no string and allocates nothing. `TestWindow.tick()` installs the sink only for the
   one frame it draws, and only while `recordsDrawnText` is on; the recording is that frame's runs, replaced by the next frame that draws.
   - Turning `recordsDrawnText` on draws one fresh frame and sets `Window.testingRetainedSubtrees` false for as long as it is on, so every frame places all its text again
     (a replayed `.equatable()` occurrence places none); turning it off restores the setting. Frames cost more while recording; a test pinning a frame's cost leaves it off.
   - A run belongs to an element when the pen position of its first glyph lies in the element's frame (x in `[left, right)`, baseline row in `(top, bottom]`, device pixels
     from points times the scale factor), so a container answers every text inside it in the order the frame placed them. Without `recordsDrawnText` the query throws
     `.notRecorded`, so a negative assertion cannot pass on an empty answer.
   - **Covers** every run a text system placed for the frame: `Text`, `ProposalText`, control labels, `TextField` text and placeholder, drawn menus, alerts and tooltips, styled
     and rich text, code lines (`layOut`); the whole string as placed (a truncated text answers its whole string). **Does not cover** text a `GPUSurface` `draw` closure writes
     (not in the headless scene, `HT-Q`) and the position of a run under an effect that moves it (a scale or rotation): it sits where it was placed. Both are limits stated at
     the declaration.
   - Rejected: a `MUIGlyph` string field or a glyph-to-cluster side table (a field on the hot primitive, `MemoryLayout<MUIGlyph>.stride` is pinned 88); recording every frame
     always (an allocation per run in every test window); reading `Text` strings from the accessibility tree (misses `Canvas`-style and control-internal text and needs a
     client active).
3. **`TestWindow.images(in:) -> [MUIImage]`** is `drawnTextColors(in:)`'s rule applied to `allImages`: a quad belongs to the element holding its centre (the brief's
   "painted inside the subtree" is that rule; the harness has no per-element paint attribution to read, and adding one would put a field on the hot record). Query-time only,
   nothing recorded.
4. **Cost.** A window that never asks: four redrawn frames of the demo cost 48 element requests and 6545 allocations, equal to master's `64af4b2e` measured with the tap's two
   bodies emptied (the same on both, twice each); `MUIGlyph` 88, `TextGlyph` 80 and `MUIImage` 64 bytes unmoved.

**Mutations** (`HarnessStandardMenuTests`, `DrawnTextTests`, `ImagesInElementTests`; the list is in record 479): each reddened its named test.

**Cost if wrong.** A test that records drawn text pays the retention-off frame cost and sees a run under a scale effect at its un-effected place; a standard item outside
Close, Quit, Minimize and Zoom is an error, not a no-op.

## HT-AG — The harness's per-element queries read where a thing is drawn, under `.offset`, `.scaleEffect`, rotation and a scroll (Plexus; record 481; amends `HT-AF` items 2 and 3; class `M`, no divergence)

No SwiftUI probe: harness API (`HT-B`). Plexus's canvas puts every node card in a layer with `.offset(x:y:)`; `drawnText(in: card)` answered `[]` for every card while `allDrawnText` held the strings.

**Ruling.**

1. **`drawnText(in:)` attributes a run by where it is drawn.** The tap's pen position is the text system's, before the translation and the effects open around the paint (`.offset` and `.scaleEffect` are paint scopes the scene applies later). `Frame.windowPosition(x:y:)` maps a point through what a primitive that reaches the scene goes through: the translation in force (`activeOffset`, a scroller's content offset) and every open effect scope, innermost first, a flattening effect on the CPU and any other (a rotation, a 3D or projective effect) composed onto a transform record that is then applied; shadow, blur, composite and fade scopes do not move content and a `Deferred` barrier stops the effects outside it, as `processScopes` does. `TextPlacementTap.locate` (`package`, a static optional closure) is set by a `Frame` **only while a sink is installed** (one load and a branch per frame, nothing when off) and cleared after the frame; the sink maps the first glyph's pen through it, and falls back to the pen as placed when there is none. No field was added to a hot record.
2. **`images(in:)` and `drawnTextColors(in:)` apply the scene's transform record.** A scale or offset has moved a quad's and a glyph's bounds already (a flattening map), so their centres were right; a rotation or 3D effect keeps the bounds local and holds the map in `scene.transforms` (`MUIGlyph.transform`, `MUIImage.filter >> 8`), which the centre now goes through (projective included).
3. **`TestElement.frame` was already right** under all of these (the accessibility frame is the effect's bounding box): the new tests assert each query against it for an offset layer, a scaled layer (0.5 and 2, about the centre and `.topLeading`), an offset inside a scale and a scale inside an offset, and a rotation (90 and 30 degrees).
4. **Not covered**: `images(in:)` for a card inside a scrolled `ScrollView` is untested (one card's quad was not found in its frame; not investigated); text a `GPUSurface` `draw` closure writes (`HT-Q`); a glyph inside an offscreen group (a blur, an opacity or masking group) is attributed by its own scene's transform record and not by the group quad's own (`scene.groups`), so a group quad that is itself rotated or scaled by a filtered group is read in the group's coordinates; a run whose map is degenerate or behind the eye is left where it was placed; under a rotation the run is read at its first glyph's pen, which can lie on the rotated frame's bounding-box edge.

**Cost.** A window that never asks: unchanged (`aWindowThatNeverAsksCostsWhatItDid` holds, 48 element requests and at most 6545 allocations); a `Frame` with no sink pays one load of `TextPlacementTap.sink`.

**Cost if wrong.** A test that records drawn text against an element under a rotation edge reads the run in a neighbour; a test asserting a zero-size or fully clipped element's text is unaffected.
