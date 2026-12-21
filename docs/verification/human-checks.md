# Human checks — the one consolidated list (plan task 15)

**Status: NOT RUN.** Written by an agent at plan task 15's closeout (ruling
`CX-M`, `docs/superpowers/2026-09-30-closeout-decisions.md`; record §66 §4).
**An agent cannot perform any check on this page** — each needs a person at an
unlocked Mac looking at a real window, using a real pointer, trackpad, wheel
mouse or VoiceOver. Every look owed across the project's history is collected
here so none is lost; each item names the record section that owed it. **Plan
task 15's box is ticked only when every box below is ticked (or answered "no,
it looks wrong" with a note) and the Record phase has re-read this file**;
plan task 12's box waits on group L alone (the VoiceOver script).

Each item says what to run, what to look at, what the right answer is, and
where the behaviour is already pinned headless (so a "looks wrong" report can
be turned into a failing test). Report back by ticking the box and writing one
line under **Observed** — "as expected", or what you saw instead.

**How this list was built** (so a reviewer can find a gap): every dated
section of `docs/record/03-verified-on-real-hardware.md`
(`grep -n "^## " docs/record/03-verified-on-real-hardware.md`), every
"open"/"owed" row in it (`grep -n -i -E "open|owed|unobserved|nobody has" …`),
and the frozen human-verification table in `docs/record/19-claude-md-full-2026-09-21.md`
§"Human verification" — each row there that is not closed appears below.

## Before you start

1. **Check the screen is unlocked to a script**:
   `xcrun swiftc -O docs/probes/appkit-screen-lock-state.swift -o /tmp/lockstate && /tmp/lockstate`
   — expect **no** `CGSSessionScreenIsLocked` line and `displayAsleep main: 0`.
2. **Build release**: `swift build -c release`, then run the demo with
   `swift run -c release MetalUIDemo` (920×560 window). Variants:
   `METALUI_NATIVE_LAYOUT_PREVIEW=1` (the proposal preview),
   `METALUI_CONTROLS_DEMO=1` (the controls demo),
   `METALUI_TEXT_INPUT_DEMO=1` (two `TextField`s and a `TextEditor`),
   `METALUI_LOOKS_DEMO=1` (the looks demo, 1180×880: H1, I1, J1, K1–K3, Q1–Q6, S1–S3, T1–T2),
   `METALUI_DND_DEMO=1` (drag and drop: N1–N8),
   `METALUI_METALVIEW_DEMO=1` (MetalView, app-owned GPU surfaces: P1–P8).
3. **Demo keys**: **M** modal (translucent scrim), **Space** theme, **F**/**Esc**
   focus the counter, **=**/**-** count, **A** the animation look, **Q** quit.
   In the preview only **Space** and **Q** have a visible effect.
4. Dark-on-dark dimming is hard to judge by eye — measure before reporting "no
   scrim" (record §03, absolute positioning).

## A. Real-window captures (scripted, needs an unlocked screen)

- [ ] **A1. Default and preview windows, pixel for pixel.** Run
  `docs/probes/window-capture/capture.sh <scratch-dir> 1b093b8 <HEAD>`. Expect
  every a-vs-b stability pair 0, default and preview 0 differing against
  `1b093b8` (unless a later ruling names a change), the default-vs-preview
  control non-zero (958 986 at `1b093b8`). Last taken: `6c961e3` → `1b093b8`,
  0 / 0, 2026-09-30 23:41 PDT (`CX-M` item 2). *Source: record §03, stage 6b
  section onward; task 12 part 2 section.* An agent may run this one when the
  lock probe reads unlocked; the rest of this page needs a person.
  **Since record 200 (`LS-A`) the layer is tagged sRGB: on a wide-gamut display
  a window differs from `1b093b8` (less saturated), and `capture.sh` against
  `1b093b8` will read non-zero for every colour; compare across two commits
  after `LS-A` instead.** **Observed:**

## B. The demo's layout since the proposal engine became production (stage 6b)

Run `swift run -c release MetalUIDemo`. *Source: record §03, "the demo-layout
rows re-opened at engine replacement stage 6b"; record §41 §4, §12.6.* Pinned
headless by the fourteen-image offscreen comparison
(`docs/probes/demo-pixels/compare.sh`) and `theDemoFrameMatchesTheValuesRecordedOnMacOS`.

- [ ] **B1. The sidebar is 196 pt wide** (the CSS engine had shrunk it to 88 pt
  at this 920×560 window). **Observed:**
- [ ] **B2. Press A: the animation panel grows to 320 pt** and its background
  fades `.surface` → `.accent`, both in one spring (0.6 s, bounce 0.2); press A
  again and both reverse. The colour fade is not obvious at a glance — look
  twice (record §03, "Animation verified on 2026-09-10"). **Observed:**
- [ ] **B3. Press M: the modal card's height** fits its content at the lowered
  column's own width (y − 8 / h + 16 against the old engine), centred on a
  translucent scrim that dims the whole window. **Observed:**
- [ ] **B4. The list rows' labels sit vertically centred** in their 28 pt rows
  (they used to sit at the row's top). **Observed:**
- [ ] **B5. Under A, the paragraph in the main pane** wraps to four lines at
  920×560 (it drew five; `TE-Y` item 3, record §03 task-11-part-1 section).
  **Observed:**

## C. The modal, the scrim and scrolling (older open rows)

*Source: record §03, "Absolute positioning and `Deferred` — failures 3 and 4";
record §19's table.* Pinned headless by
`theDemoModalDismissesOnAScrimClickAndSwallowsTheWheel`,
`anOpaqueDeferredScrimSwallowsAWheelEventInsteadOfScrollingTheListBeneath`.

- [ ] **C1. With the modal up (M), scroll the list region**: the modal stays
  put; the wheel over the scrim does **not** scroll the list underneath
  (inverted since `IN-W`); a click on the scrim dismisses the modal.
  **Observed:**
- [ ] **C2. Wheel-mouse distance**: with a *conventional* wheel mouse (not a
  trackpad or Magic Mouse), scroll the 500-row list one detent at a time.
  About a third of a 28 pt row per click means the line→point conversion is
  live (10 pt per line); a thirtieth means it is not. Does it feel like a
  Finder list with the same mouse? Pinned only with synthesized events
  (`aNonPreciseScrollDeltaIsScaledFromLinesToPointsAndAPreciseOneIsNot`).
  **Observed:**
- [ ] **C3. Release and debug feel**: scroll to row 500 in a release and a
  debug build; report any blank row at the bottom edge, a launch hitch, or a
  stutter (record §19, measure performance in debug — "not reported either
  way"). **Observed:**
- [ ] **C4. Reactivity measurement**: run the demo, leave it idle 30 s, press
  **M** twice, quit with **Q**, and copy the printed `frames drawn` /
  `pauses entered` / `observation dirtyings` line here — a measurement, not a
  judgement (reactivity spec §8 item 7, record §19). **Observed:**

## D. The proposal preview

Run `METALUI_NATIVE_LAYOUT_PREVIEW=1 swift run -c release MetalUIDemo`.
*Source: record §19's table (preview row); record §03 2026-09-21 section
(`GR-N`).*

- [ ] **D1. Text rewraps with the window width**; the `layoutPriority(1)`
  panel keeps its width as the window narrows; the wheel scrolls the scroll
  view; the toggle flips colour on click; the dimmed tap under
  `.allowsHitTesting(false)` does nothing. **Observed:**
- [ ] **D2. The grid**: two rows and two columns of 80×24 cells at the right
  of the bottom row; the last cell changes colour on click and lights on
  hover; nothing else moves. Nobody has looked at a grid on screen (`GR-N`).
  **Observed:**

## E. Window state and display scale (task 9, task 12 part 1)

*Source: record §03, task 9 section and task 12 part 1 section.* Pinned
headless by `theAppKitMappingPutsKeyBeforeActiveBeforeInactive`,
`ControlLookTests.swift`, `WindowControlStateTests.swift`.

- [ ] **E1. Key / active / inactive**: open the controls demo, click another
  app, then back. A focused or "on" control's accent (a toggle that is on, a
  slider's fill, a segmented picker's selection) and its focus ring turn grey
  (`.separator`) while the window is not key, and return when it is. Also
  re-run `docs/probes/swiftui-environment-control-state.swift`'s C arms with
  the screen unlocked and compare SwiftUI's own key/active mapping
  (`EV-AB`). **Observed:**
- [ ] **E2. `displayScale` across displays** (needs two displays of different
  backing scale): drag the window from one to the other; text and hairlines
  stay crisp on each, and nothing jumps beyond the rescale. Pinned only
  through `FakeRenderSurface`/`simulateBackingScaleChange`. **Observed:**

## F. Disabled scrolling (task 10 part 1)

- [ ] **F1. A disabled `ScrollView` and the wheel.** MetalUI's still scrolls
  (`aDisabledScrollViewStillScrollsOnTheWheel`, `EV-E`); SwiftUI's answer is
  unmeasured. Build and run `docs/probes/swiftui-data-and-scrolling.swift`'s W
  arms with the screen unlocked: if W0 (the enabled control) scrolls and W1/W2
  (`.disabled(true)`) do not, MetalUI should move `registerScrollRegion`
  inside the disabled gate (`DD-I` item 3). *Source: record §03, task 10 part
  1 section.* **Observed:**

## G. The controls demo (task 10 part 2, task 12 part 1)

Run `METALUI_CONTROLS_DEMO=1 swift run -c release MetalUIDemo`. *Source:
record §03, task 10 part 2 and task 12 part 1 sections.* Pinned headless by
`ButtonTests.swift`, `ControlLookTests.swift`, `InputDispatchTests.swift`,
`FocusTraversalTests.swift`.

- [ ] **G1. Every control by pointer**: a slider press and drag, a stepper's
  two halves, a segmented and a radio-group picker, a toggle, a button.
  **Observed:**
- [ ] **G2. Every control by key**: Tab reaches each control in order
  (shift-Tab back); Space/Return press a button, Space flips a toggle, arrows
  move a slider, a stepper and a picker. **Observed:**
- [ ] **G3. The wheel over a button, a single-line field and a selectable row**
  inside a scroller scrolls it (`DD-Y`, `aClickTargetInsideAScrollViewPassesTheWheelToItsScroller`).
  **Observed:**
- [ ] **G4. List selection**: click selects; ⌘-click toggles; ⇧-click selects
  the range from the anchor; ↓/↑ and ⇧↓/⇧↑ move and extend; an off-screen lead
  scrolls into view. **Observed:**
- [ ] **G5. The pressed, disabled and focused looks**: a button's wash while
  held (and gone when the pointer leaves while held); a disabled control at
  half opacity; the focus ring on each of the five controls when it has focus.
  **Observed:**
- [ ] **G6. Full Keyboard Access**: with System Settings → Keyboard →
  Keyboard navigation **off**, MetalUI's controls still take Space/arrows once
  focused (divergence 80, MetalUI reads no system setting). Note whether that
  feels wrong beside a native app. **Observed:**

## H. Text (task 11 part 1)

- [ ] **H1. `controlSize`'s drawn font**: run `METALUI_LOOKS_DEMO=1 swift run
  MetalUIDemo` (the looks demo, `Sources/MetalUIDemoContent/LooksDemo.swift`);
  its "H1 · controlSize" column's three texts, under
  `.controlSize(.mini/.small/.regular)`, draw at 9/11/13 pt (`TE-Q`, `TE-F`);
  the measured layout is pinned by number, the drawn glyph never seen.
  *Source: record §03, task 11 part 1 section.* **Observed:**

## I. Shapes, strokes, clips and images (task 11 part 2)

- [ ] **I1. Through a real renderer's antialiasing**: in the looks demo
  (`METALUI_LOOKS_DEMO=1 swift run MetalUIDemo`, section "I1 · shapes, clip,
  images"), an ellipse fill and an ellipse stroke band, a capsule, a rounded clip over overflowing content, a
  `.resizable()` image in `.fit` and `.fill`, and `.interpolation(.none)` vs
  the default (nearest vs bilinear: the third image's checker squares hard,
  the fourth's blurred). Pinned only offscreen and through the SDL
  replay-parity harness. *Source: CLAUDE.md "Human verification" task 11 part
  2; record §61.* **Observed:**

## J. Gestures (task 12 part 1)

- [ ] **J1. On a trackpad**: in the looks demo (`METALUI_LOOKS_DEMO=1 swift
  run MetalUIDemo`, section "J1 · gestures"), double-tap the first pad,
  long-press the second (0.5 s), drag on the third — the line below counts
  each. Tap slop, double-tap timing and a long press's duration feel like Finder's or a SwiftUI app's (`GestureTests.swift` pins
  the numbers). *Source: record §03, task 12 part 1 section.* **Observed:**
- [ ] **J2. A real key window's accent and ring** — the probe harness was never
  the active application (`PX23` always read "inactive"); confirm E1's flip
  happens in a real key window. **Observed:**

## K. Transitions and Reduce Motion (task 13)

*Source: record §03, task 13 section.* Pinned headless by
`aMoveTransitionOffsetsByTheElementsOwnSize`,
`aScaleTransitionScalesTheGroupsPrimitivesAboutItsAnchor`,
`underReduceMotionEveryTransitionButIdentityIsAnOpacityFade`,
`propertyAnimationsRunUnchangedUnderReduceMotion`.

Run them in the looks demo (`METALUI_LOOKS_DEMO=1 swift run MetalUIDemo`,
section "K1–K3 · transitions"): each button toggles its tile in and out under
`withAnimation(.easeInOut(duration: 0.8))`.

- [ ] **K1. Transitions on screen**: an insertion and a removal under
  `withAnimation` for `.opacity`, `.move(edge:)`, `.scale`, `.slide`,
  `.offset`, `.push`, `.asymmetric`, `.combined` — the removed element's ghost
  draws above everything on its layer and leaves when the animation ends.
  **Observed:**
- [ ] **K2. Reduce Motion**: System Settings → Accessibility → Display →
  Reduce motion **on**; every transition but `.identity` becomes a cross-fade
  on the same animation, and property animations (the demo's **A**) are
  unchanged. Turn it off again. Measured only by swizzling the getter
  in-process. **Observed:**
- [ ] **K3. `.scale`'s mid-flight glyphs** (the looks demo's `scale` button;
  its tile carries the text "Aa scale me") look softened (a linear-filtered
  resample of the atlas, not a re-rasterization) and snap sharp when the
  transition lands. **Observed:**

## L. VoiceOver (task 12 part 2) — the script

- [ ] **L1. Run [`voiceover-script.md`](voiceover-script.md) end to end** and
  fill its **Observed (human)** cells and sign-off. That script is the whole
  check; it is linked here, not copied. It walks the demo, the controls demo,
  the preview and the text-input demo, including the five control roles
  (divergence 82's partial fold, a stepper's arrows), settable list selection
  and modal isolation. Plan task 12's box is ticked only after this and the
  Record phase's re-read (`IX-AE`). *Source: record §03, task 12 part 2
  section; task 10 part 2 section (VoiceOver on the five roles); record §19's
  bridge row.* **Observed:**

## M. Older milestone rows still open (record §19's frozen table)

- [ ] **M1. The animation look's pixel readings** were taken on the
  pre-`f1944f8` sidebar; re-take them: press A, confirm the width overshoots
  slightly and settles, the colour overshoots too, and the reverse press
  animates back (record §03, "Animation verified on 2026-09-10"). **Observed:**
- [ ] **M2. Tombstones-and-AX §7 item 9** — the regression check nobody has
  run: with VoiceOver on, scroll the demo's list far enough that rows leave
  the window and come back; the cursor and row identity survive. Folded into
  L1's list steps if that script covers it. **Observed:**

## N. Drag and drop (user request 2026-10-01, not a plan task)

*Source: record §68 (drag and drop), rulings `DN-A`…`DN-Z`
(`docs/superpowers/2026-10-01-drag-and-drop-decisions.md`), spec §8.* SwiftUI's
real pointer drags (probe group `P`) were measured at the HID tap; MetalUI's
answers are pinned headless through a fake platform window and a fake
`NSDraggingInfo` — nothing below has been seen on a real display. Run
`METALUI_DND_DEMO=1 swift run MetalUIDemo` ("MetalUI — Drag and Drop",
920×560): four chips (**Apple**, **example.com**, **Custom preview**, **Hold,
then drag**) and a
selectable list on the left, four wells (**Text**, **Links and files**,
**Anything**, **Disabled**) on the right; a well shows its last drop under its
title ("—" before one) and fills with the accent colour while targeted.

- [ ] **N1. In-window drag**: drag **Apple** onto **Text**. A translucent copy
  of the chip (about 70% opacity) follows the pointer with the press point
  under it, drawn above everything; the chip itself stays put; on release the
  copy disappears and **Text** shows "Apple". Drag **Custom preview**: a 60×60
  accent square follows instead of the chip. Pinned by
  `aDraggableBeginsOnTheFirstMoveAndDropsOnADestination`,
  `theDefaultPreviewReplaysTheSourceAboveEverythingAtSeventyPercent`,
  `aCustomPreviewReplacesTheSnapshot`,
  `theDragAndDropDemoDropsAChipOnTheTextWell`. **Observed:**
- [ ] **N2. The `isTargeted` highlight**: drag **Apple** over **Text**, out and
  back in — the well fills on entering, empties on leaving, fills again; move
  from **Text** straight to **Anything** — the first empties before the second
  fills. Press **Escape** mid-drag over **Text**: the preview vanishes, the
  well empties and shows nothing new, and the release clicks nothing. Drag
  **example.com** over **Text**: no fill (a URL is not text); over **Links and
  files**: it fills and takes the drop. Every chip over **Disabled**: no fill,
  no drop (divergence 100 — SwiftUI's disabled destination still takes it).
  Pinned by `isTargetedTurnsFalseBeforeTheNextTrueAndBeforeTheAction`,
  `escapeCancelsADragWithNoDropAndNoClick`,
  `aDisabledSourceDoesNotDragAndADisabledDestinationRefuses`. **Observed:**
- [ ] **N3. A chip dragged out of the window (AppKit)**: drag **Apple** out of
  the window onto a TextEdit document — at the window's edge the translucent
  preview is replaced by AppKit's drag image (a text badge), and the drop
  inserts "Apple"; drag **example.com** onto Finder's or Safari's address bar
  — it carries the URL. The hand-off cannot be run headless (a headless
  `NSDraggingSession`'s tracking loop never returns, `DN-X` item 1), so this
  is the only check of the real session (divergence 101). Pinned up to the
  hand-off by `leavingTheWindowHandsTheDragToThePlatformWhenItCan`,
  `anExternalDragItemCarriesEveryRepresentationAndAnImage`,
  `beginExternalDragNeedsADragEvent`. **Observed:**
- [ ] **N4. Drops from other apps (AppKit)**: drag a file from Finder onto
  **Links and files** — it fills while hovered and lists the `file://` URL;
  onto **Anything** — it shows a byte count; onto **Text** — no fill. Select
  text in TextEdit and drag it onto **Text** — it fills and shows the text.
  Pinned by `aFinderFileDropReachesAURLDestination`, `draggingExitedUnTargets`,
  `anExternalDropFindsTheSameDestinationAndLoadsOnlyWhatItImports`.
  **Observed:**
- [ ] **N5. The same drops on SDL**: `cd Backends/SDL && METALUI_DND_DEMO=1
  PKG_CONFIG_PATH=$PWD/.accesskit swift run MetalUISDLDemo` on macOS and, if
  available, Linux (X11 and Wayland) and Windows. A Finder/file-manager file
  onto **Links and files**, TextEdit/editor text onto **Text**: the drop lands
  where the pointer is (SDL's positions). **While hovering, every well but
  Disabled fills whatever is dragged** — SDL gives no types until the drop, so
  a file over **Text** fills and then refuses at the drop (divergence 102); a
  URL dragged from a browser arrives as text. A chip dragged to the window's
  edge stops there (divergence 101). Pinned by
  `sdlDropEventsBecomeOneDropSession`, `droppedTextIsUTF8PlainText`,
  `ordinaryPointerMotionEndsAnOpenDropSession` (`Backends/SDL`) and
  `anExternalDropWithUnknownTypesTargetsOptimistically`. **Observed:**
- [ ] **N6. A list row**: click a row — it selects; drag another row onto
  **Text** — the well shows "Row n" and the selection does not move. Pinned by
  `aDraggableRowsClickStillSelectsAndItsDragDoesNot`. **Observed:**
- [ ] **N7. (Optional) VoiceOver** reads the chips and wells exactly as it
  would without drag and drop — no drag or drop action, no extra attribute
  (`DN-N`, probe arms A0–A4; a VoiceOver user drags with VoiceOver's own
  mouse-down/up commands, not required here). Pinned by
  `aDraggableAndADropDestinationPublishNothingNew` and
  `accessKitPublishesADraggableAndADropDestinationUnchanged` (`Backends/SDL`).
  **Observed:**
- [ ] **N8. (Optional) A held press**: press and hold **Hold, then drag** (a
  draggable chip with a long press) past half a second without moving, then
  move — no drag begins; a quick press-and-move on it drags (MetalUI's choice,
  `DN-U` item 1; SwiftUI's answer is unmeasured). Pinned by the sixth arm of
  `aDraggableBeatsATapAClickAndALongPressOnItsElementAndItsChildren`.
  **Observed:**

## O. The application icon (user request 2026-10-01, not a plan task)

*Source: record §70 (app icon), rulings `AI-A`…`AI-M`
(`docs/superpowers/2026-10-01-app-icon-decisions.md`), spec §7.* Both demos
assign `app.icon = demoIcon()` before opening a window: six generated square
bitmaps (16 to 512 px) of a **blue (`#2F6FEB`) rounded square with a white
disc in its centre**, hard-edged (no anti-aliasing, `AI-G`). The conversions
and the calls are pinned headless; whether a shell actually shows the icon is
not observable from a test process (no test runs as a `.regular` app with a
Dock tile, and none looks at a taskbar).

- [ ] **O1. The Dock icon (AppKit)**: `swift run MetalUIDemo` (an unbundled
  executable). The Dock tile shows the blue rounded square with the white
  disc from launch — not the generic executable icon, not even briefly after
  the window appears; ⌘-Tab shows the same. Quit with **Q**: the tile goes
  away with the process and no blue icon lingers. This is the only check of
  `AppKitPlatform.run()`'s re-assignment after `setActivationPolicy(.regular)`
  (`AI-E` item 4, unpinned by design, `AI-K`). Pinned up to
  `applicationIconImage` by
  `settingTheIconOnTheAppKitPlatformSetsTheApplicationIconImage`,
  `anIconImageHoldsOneRepresentationPerTextureSmallestFirst`,
  `anIconRepresentationDrawsWithoutASecondPremultiply`,
  `theDemoIconsPixelsAreTheSpecifiedShape`. **Observed:**
- [ ] **O2. The Dock icon (SDL on macOS)**: `python3
  Backends/SDL/scripts/fetch-accesskit.py` once, then `cd Backends/SDL &&
  PKG_CONFIG_PATH=$PWD/.accesskit swift run MetalUISDLDemo`. SDL's Cocoa
  backend turns the window icon into the application's Dock icon: the tile
  shows the same blue square and white disc, not a generic icon (`AI-F` item
  6). Pinned by `sdlsCocoaBackendReceivesTheIconAsTheApplicationIcon`
  (`Backends/SDL`, macOS: SDL's Cocoa backend sets
  `NSApp.applicationIconImage` to the primary texture's size, on an open
  window and a later one) and
  `anIconSurfaceIsRGBA32HoldingTheStraightBytesRowByRow`;
  `settingTheIconAppliesItToEveryOpenWindow` and
  `aWindowOpenedAfterTheIconIsSetGetsIt` pin only that every window is
  handed the icon (their `applied` is the C wrapper's own answer). **Observed:**
- [ ] **O3. Linux (X11, then Wayland)**: the same `MetalUISDLDemo` command on
  a Linux desktop. **X11**: the window's title bar (where the window manager
  draws an icon there) and the task bar or dock show the blue square with the
  white disc (SDL writes `_NET_WM_ICON`). **Wayland**: SDL can set an icon
  only where the compositor offers `xdg-toplevel-icon-v1`; elsewhere — GNOME
  Shell among them, which takes icons from an installed `.desktop` file
  (`docs/packaging.md`) — a generic icon is the expected answer, not a
  failure. Note the desktop, compositor and version either way. The rounded
  square's edge should be clean, with no dark fringe — a fringe would mean
  the backend wanted premultiplied alpha (`AI-F`'s "cost if wrong"; the demo
  icon is hard-edged, so its only partial alpha comes from SDL's own scaling).
  Pinned by `unpremultiplyingRestoresStraightAlpha` and
  `anIconSurfaceCarriesEveryLargerTextureAsAnAlternate`. **Observed:**
- [ ] **O4. Windows**: the same `MetalUISDLDemo` command (with the flags
  `fetch-accesskit.py` prints). The title bar's small icon, the taskbar button
  and Alt-Tab show the blue square with the white disc. With the display
  scaled above 100%, the taskbar icon is sharp (an alternate, not the 16 px
  primary scaled up). Pinned by
  `anIconSurfaceCarriesEveryLargerTextureAsAnAlternate`. **Observed:**

## P. MetalView — app-owned GPU surfaces (user request 2026-10-01, not a plan task)

*Source: record §71 `71-metal-view.md` (written as §69, renumbered, `MV-O` item 4),
rulings `MV-A`…`MV-R` (`docs/superpowers/2026-10-01-metal-view-decisions.md`),
spec §7.* SwiftUI's compositing of an app's Metal layer and `Canvas`'s sizing
and re-runs were measured in a real window (probe
`docs/probes/swiftui-metal-view.swift`, arms C1–C4, D1, R0–R3); MetalUI's
answers are pinned headless — read back from an offscreen target through the
real Metal renderer (and through the SDL renderer in `Backends/SDL`) — and
nothing below has been seen on a real display. Run
`METALUI_METALVIEW_DEMO=1 swift run -c release MetalUIDemo` ("MetalUI —
MetalView", 920×560): a title, a "Viewport draws: n" counter, a large rounded
viewport (520×300) drawn by an app fragment shader with a translucent label
("App-drawn GPU content, UI composited over it") over its top-left corner,
and a **Tint** stepper beside a small rounded swatch (80×40).

- [ ] **P1. The on-screen look**: the viewport shows a smoothly moving
  colour field (sines of position and time) clipped to a 16-point rounded
  rectangle — the corners show the window background, not a square of shader
  colour; the label sits over the shader content at 80% opacity, its text
  crisp; the swatch's corners are rounded too. Nothing flickers or goes black
  on the first frame. Pinned by `aSurfaceFillIsCompositedOnTheFirstFrame`,
  `aSurfaceIsClippedRoundedAndFadedExactlyAsAnImage`,
  `aSurfaceQuadTakesTheActiveClipRadiiOpacityAndLayerAsAnImageDoes`.
  **Observed:**
- [ ] **P2. Continuous smoothness**: watch the viewport for ten seconds — it
  animates at the display's rate (60 Hz, or 120 Hz on a ProMotion display)
  with no stutter, tearing or periodic hitch; the counter climbs at about the
  display's rate. Pinned (the draw-per-tick contract only — the rate and
  smoothness are looks) by `aContinuousSurfaceDrawsOnEveryTickAndAnOnDemandOneOnce`,
  `aContinuousSurfaceKeepsTheWindowAnimatingOnlyWhilePainted`,
  `theMetalViewDemosDrawCountAdvances`. **Observed:**
- [ ] **P3. Idle when paused**: tap the viewport — the animation stops on its
  current picture, the header reads "Paused: …" and the counter stops; Activity
  Monitor's CPU (and GPU History) for the process falls to near idle — the
  display link has paused (`MV-G` item 3). Tap again: it resumes from the
  current time. Pinned by `aContinuousSurfaceKeepsTheWindowAnimatingOnlyWhilePainted`,
  `anOnDemandSurfaceKeepsItsContentsWhenTheWindowRedrawsForAnotherReason`,
  `aSurfaceRegistersNoHitboxOrAccessibilityButTakesATapThroughOnTapGesture`.
  **Observed:**
- [ ] **P4. On-demand redraw**: while paused, click the upper (+) and lower (−) halves of the
  **Tint** stepper — only the swatch changes colour (eight tints), the paused
  viewport and its counter stay unchanged; hovering or clicking elsewhere does
  not change either surface. Pinned by `aChangedValueRedrawsAndAnUnchangedOneDoesNot`,
  `theMetalViewDemoTreeRequestsOneContinuousAndOneOnDemandSurface`.
  **Observed:**
- [ ] **P5. Live resize**: drag the window's corner — larger, smaller, and
  very narrow. The viewport keeps its 520×300 point size where it fits and is
  never stretched, squashed or blurred; no blank or black frame appears while
  dragging; when the window cuts the viewport off, the hidden part is simply
  clipped. Pinned by `aResizedSurfaceGetsANewTargetAtItsNewDeviceSizeAndRedrawsOnce`,
  `aResizeReplacesTheTargetAndARescaleRedrawsWithoutReallocating`.
  **Observed:**
- [ ] **P6. Retina vs 1× scale**: on a Retina display the shader's edges and
  the label are sharp (the target is the bounds × 2, 1040×600 pixels); move the
  window to a non-Retina external display (or set a 1× scaled mode) — it stays
  sharp at 1× with no flash or wrong-size frame during the move, and back again.
  Pinned by `aSurfacesTargetIsItsBoundsTimesTheScaleRounded`,
  `aSurfaceDrawReceivesItsDevicePixelBgraTargetScaleAndTime`. **Observed:**
- [ ] **P7. Colour and gamma**: the shader's colours look the same saturation
  and brightness as the swatch's flat tints and the rest of the UI — no washed
  out or too-dark cast (targets are `bgra8Unorm`, composited in gamma space,
  §7.8, `MV-E` item 4). Pinned by `aSurfaceDrawReceivesItsDevicePixelBgraTargetScaleAndTime`
  (M2e, the sRGB format, reddens it). **Observed:**
- [ ] **P8. The same demo on SDL**: `cd Backends/SDL &&
  METALUI_METALVIEW_DEMO=1 PKG_CONFIG_PATH=$PWD/.accesskit swift run -c release
  MetalUISDLDemo` on macOS and, if available, Linux (X11 and Wayland) and
  Windows ("MetalUI — SDL3 MetalView"). The viewport is a flat colour cycling
  smoothly through hues (the SDL demo draws through `ctx.clear`, not a
  shader), rounded and under the same translucent label; tap pauses it and the
  counter; the stepper recolours only the swatch; resizing and moving between
  displays behave as P5/P6. Pinned by `anSDLSurfaceFillMatchesTheMetalParityLiteral`,
  `anSDLSurfaceIsDrawnBeforeTheSceneAndKeptAcrossFrames`,
  `anSDLSurfaceTargetIsReleasedWhenNoLongerReferenced`,
  `surfaceFramesSubmitOnceAndNeverReleaseAnUnsignaledFence`,
  `theSDLDrawContextCarriesTheFramesCommandBufferAndTarget` (`Backends/SDL`).
  **Observed:**

## Q. Paths, shadows and transforms (user request 2026-10-02, not a plan task)

*Source: record §73 `73-paths-shadows-transforms.md`, rulings `GX-A`…`GX-V`
(`docs/superpowers/2026-10-02-paths-shadows-transforms-decisions.md`), spec
§7.* SwiftUI's paths, strokes, shadows, transforms, hit testing and animation
were measured in a real window (probe `docs/probes/swiftui-paths-shadows-transforms.swift`,
arms PA1–PA9, ST1–ST11, SH0–SH13, T0–T16, H1–H7, X1–X6, N1–N10); MetalUI's
answers are pinned headless (scene bytes, CPU rasters, hitboxes), and nothing
below has been seen on a real display. Run
`METALUI_LOOKS_DEMO=1 swift run -c release MetalUIDemo` and find the section
headed **"Q1–Q6 · paths, shadows, transforms"** (left column, below I1).

- [ ] **Q1. Fills**: the two five-point stars. The left one (nonzero) is solid,
  its centre pentagon filled; the right one (even-odd) has an empty pentagon in
  the middle. Both edges smooth (antialiased), no jagged steps, no gaps where
  the edges cross. Pinned by `evenOddFillStyleEmptiesTheRing`,
  `nonZeroFillsASameDirectionRingAndEvenOddEmptiesIt` (`MetalUIPathTests`).
  **Observed:**
- [ ] **Q2. Strokes and dashes**: the left zig-zag is a 6 pt line with ROUND
  ends and rounded corners; the right one is dashed (12 on, 6 off) with flat
  ends, the dashes following the corners. Both crisp at the window's scale.
  Pinned by `capsEndWhereSwiftUIsDo`, `joinsReachSwiftUIsTips`,
  `dashesWalkTheArcLengthFromThePhase` (`MetalUIPathTests`),
  `aJoinOrDashGoesThroughTheStrokerAndAPlainWidthKeepsTheBand`. **Observed:**
- [ ] **Q3. Shadows, light and dark**: the card ("A card with a shadow") casts
  a soft grey shadow mostly below it (offset 4 down, radius 8); its text also
  casts a faint shadow (a shadow is per leaf, divergence 104). "A shadowed
  text" has a slight, glyph-shaped shadow down-right. Press **Space** to switch
  to the dark theme: the shadows stay the same black at a third alpha (barely
  visible on the dark canvas — SwiftUI's own default). No hard edges, no
  banding, no box-shaped shadow behind the text. Pinned by
  `theShadowBlurMatchesSwiftUIsProfile`, `aTextCastsOneGlyphShapedShadowBelowItsGlyphs`,
  `theDefaultShadowColourIsTheShadowToken`. **Observed:**
- [ ] **Q4. Rotated text and image edges**: "Rotated" turned 30° clockwise is
  legible, its glyphs not chopped at their boxes; the checker image turned 15°
  anticlockwise keeps hard (nearest) squares inside and antialiased outer
  edges — no staircase, no bleed of neighbouring glyphs or texels. Pinned by
  `aRotatedGlyphSamplesItsSlotOnly`, `aRotatedImageKeepsItsFilterAndAntialiasesItsEdges`
  (`MetalUIRenderTests`). **Observed:**
- [ ] **Q5. Crisp path vs soft text under scale**: the small star under
  `scaleEffect(3)` is as crisp as the big stars (re-rasterized); "Aa" under
  `scaleEffect(3)` is visibly soft (resampled from its 12 pt bitmap —
  divergence 106; SwiftUI would draw it crisp). Pinned by
  `aPathUnderScaleEffectIsRasterizedAtTheScaledResolution`,
  `aTextUnderScaleEffectIsResampledNotReRasterized`. **Observed:**
- [ ] **Q6. The rotating square**: click the blue square at the right of the
  row. It turns 45° more on each click, smoothly over about 0.6 s (ease in and
  out). Hover it: it changes colour only while the pointer is over the DRAWN
  diamond — moving into the empty corners of its old square does not hover it,
  and a click there does nothing. Pinned by `theLooksDemoShowsPathsShadowsAndTransforms`,
  `aRotatedSquaresFrameCornerMissesAndItsTipHits`, `hoverAndGestureArenasFollowTheTransform`.
  **Observed:**

## R. Menus, popovers and tooltips (user request 2026-10-02, not a plan task)

*Source: record §74 `74-menus-popovers.md`, rulings `MN-A`…`MN-AG`
(`docs/superpowers/2026-10-02-menus-popovers-decisions.md`), spec §8.* The
probes (`docs/probes/swiftui-menus-popovers.swift`, `docs/probes/swiftui-commands.swift`)
ran in a **locked** session, so a native menu's tracking, a popover's Escape
and outside click, the tooltip and the key-window order of a shortcut are
unmeasured against SwiftUI; MetalUI's answers are pinned headless and nothing
below has been seen on a real display. Run
`METALUI_MENUS_DEMO=1 swift run -c release MetalUIDemo` (AppKit) and, for R2,
`METALUI_MENUS_DEMO=1` with `Backends/SDL`'s `MetalUISDLDemo` on Linux or
Windows.

- [ ] **R1. The native context menu**: a right click and a control-click on the
  card each open a native menu — Copy, Rename, a separator, Colour ▸ (Red,
  Green, Blue), Pinned (✓ once chosen), Delete greyed, Duplicate showing ⌘D —
  looking as a SwiftUI app's does (host the probe's C1 view in a window to
  compare). Choosing an item updates the status line. Pinned by
  `aRightPressOverAContextMenuPresentsItsItemsToThePlatform`,
  `anAppKitMenuIsBuiltFromThePlatformMenu`, `aChosenNativeItemArrivesAsAMenuActionAfterThePopUpReturns`
  (`AppKitMenuTests`; the production `NSMenu.popUp` is pinned by none, `MN-AF`
  item 7). **Observed:**
- [ ] **R2. The drawn menu (SDL)**: on Linux or Windows the same right click
  draws MetalUI's menu: rows highlight under the pointer, Colour opens its
  submenu on hover, ↑ ↓ → ← move, Return chooses, Escape closes a level, an
  outside click dismisses without clicking what it lands on, Shift-F10 and the
  Menu key open the focused element's menu. Pinned by `ContextMenuTests` 1.16–1.28
  and `SDLMenuInputTests`. **Observed:**
- [ ] **R3. The menu bar (AppKit)**: the application menu has About, Hide
  (⌘H), Hide Others, Show All and Quit (⌘Q quits); File has New Note (⌘N) after
  the New item's slot and Close (⌘W); Edit ▸ Copy and Paste reach a focused
  `TextField` (the popover's field) by click and by key; a Demo menu sits
  before Window with Say Hello (⇧⌘H) and Pinned. Pinned by
  `theDefaultMenuBarHasTheStandardMenus`, `theMainMenuMapsStandardActionsToAppKitSelectors`,
  `theEditMenuReachesTheFocusedFieldAsItsKeys`. **Observed:**
- [ ] **R4. One shortcut, one action**: ⌘D (the card's Duplicate, a context
  item — inactive while the menu is closed, C12) and ⇧⌘H (Say Hello) each fire
  once per press, the status line naming them. Re-run
  `swiftui-commands.swift` unlocked with a key window to settle `MN-J` item 4's
  order, and confirm AppKit hands `performKeyEquivalent(with:)` and
  `keyDown(with:)` the same event (`MN-AF` item 8). Pinned by
  `aButtonsShortcutWinsOverACommandsAndFiresOnce`,
  `aKeyEquivalentDeclinedByTheWindowIsNotDeliveredAgainAsAKeyDown`. **Observed:**
- [ ] **R5. The popover**: Show popover presents a rounded panel above the
  button (no arrow — divergence 112), 8 pt from it; drag the window small so it
  cannot fit above: it flips below, and is kept inside the window (divergence
  111). Escape closes it; a click outside closes it **and** reaches what it
  lands on; a click on Show popover closes it (it does not re-open); clicks in
  the field and on Close work. Re-run the probe's P3/P4 unlocked to see whether
  a native transient `NSPopover`'s outside click reaches what it lands on
  (`MN-Y` passes it through on P4a's reading). Pinned by `PopoverTests` 3.1–3.8,
  3.26. **Observed:**
- [ ] **R6. Tooltips**: rest the pointer on "Hover me": after about a second a
  small panel appears below the pointer with the text; a click, a key, the
  wheel or moving off hides it, and it returns only after leaving and coming
  back. "Me too"'s text wraps. Compare the delay and look with a native AppKit
  tooltip (re-run the probe's H7 unlocked; divergence 113). Pinned by
  `TooltipTests` 3.17–3.21, 3.24. **Observed:**
- [ ] **R7. VoiceOver**: VO-Shift-M on the card opens its menu; the popover
  reads as a popover (VoiceOver does not trap focus in it); a hint's text is
  read as help. Pinned by `aShowMenuRequestOpensTheElementsMenu`,
  `thePopoverPublishesAPopoverNodeAndIsolatesNothing`,
  `helpPublishesTheSameTreeAsAccessibilityHint`. **Observed:**
- [ ] **R8. A right click presses nothing**: a right click on Show popover does
  not present the popover (divergence 110; a SwiftUI `Button` would press).
  Pinned by `aSecondaryPressNeverRunsOnClickOrATap`. **Observed:**
- [ ] **R9. Services submenu** (`MN-AO`, record 278): in any macOS app with a text field (`METALUI_TEXT_INPUT_DEMO=1 swift run MetalUIDemo`), the application menu reads About, Services, Hide, Hide Others, Show All, Quit with a separator each side of Services. Does Services open and list the system's services (for a selected text field: Look Up, Search With Google or the like; with nothing selected, "No Services Apply")? Select text in a field and choose a text service (for example "Convert Text to Simplified Chinese" or New Note): does it act on the selection? (Whether a service can read or replace the field's selection depends on the host view answering as a services requestor, which `MN-AO` does not add; note what happens.) SDL (Linux/Windows): no Services item. **Observed:**

## S. Colour and colour scheme (user request 2026-10-02, not a plan task)

*Source: record §75 `75-colour.md`, rulings `CR-A`…`CR-Z`
(`docs/superpowers/2026-10-03-colour-decisions.md`), spec §9
(`docs/superpowers/specs/2026-10-03-colour-design.md`).* The SwiftUI probe
(`docs/probes/swiftui-colour.swift`) read every named static's resolved value
in light and dark, but every session so far ran with the screen **locked**:
no MetalUI colour, no live appearance switch and no forced appearance has been
seen on a real display. MetalUI's answers are pinned headless. Run
`METALUI_LOOKS_DEMO=1 swift run -c release MetalUIDemo` (AppKit; the colour
section is the looks window's bottom row) and, for S4, `METALUI_LOOKS_DEMO=1`
with `Backends/SDL`'s `MetalUISDLDemo` on Linux or Windows.

- [ ] **S1. Colours against a SwiftUI reference, side by side**: beside the
  demo, run a SwiftUI window of the same swatches (save as `/tmp/ref.swift`,
  `xcrun swiftc -parse-as-library /tmp/ref.swift -o /tmp/ref && /tmp/ref`):

  ```swift
  import SwiftUI
  @main struct Ref: App {
      var body: some Scene { WindowGroup { HStack(spacing: 4) {
          ForEach(Array([Color.gray, .red, .orange, .yellow, .green, .mint, .teal, .cyan, .blue,
                         .indigo, .purple, .pink, .brown, .black, .white, .clear, .primary,
                         .secondary, .accentColor, Color(red: 0.2, green: 0.4, blue: 0.6)].enumerated()),
                  id: \.offset) { $0.element.frame(width: 28, height: 28).border(.separator) }
      }.padding() } }
  }
  ```

  Expect each hue to match in hue and lightness, **slightly more saturated**
  in MetalUI (sRGB numbers on a Display P3 layer, divergence 1), the literal
  likewise; `primary`, `secondary` and `accentColor` differ by design — they
  follow MetalUI's theme, not the system's label and accent colours
  (divergence 116). Repeat with System Settings → Appearance on Dark: the dark
  halves (spec §3.2). The `light/dark` swatch is a pale gold in light and a
  blue in dark; the `LooksBrand` swatch a purple in light and a **green** in
  dark (the demo's override of the palette key, `CR-N`). Pinned by
  `everyNamedStaticResolvesToTheProbedValueInBothSchemes`,
  `theSemanticStaticsResolveThroughTheTheme`,
  `theLooksColourSectionPaintsLiteralDynamicAndPaletteColours`. **Observed:**
- [ ] **S2. Live appearance switching**: with the demo open and the toggle on
  System, switch System Settings → Appearance between Light and Dark. The
  content, the title bar and the dynamic and palette swatches flip within a
  frame; **nothing fades** (`CR-H` item 3); the `scheme:` label reads the new
  scheme. Pinned by `anAppearanceChangeRebuildsWithTheNewScheme`,
  `aSchemeChangeNeverStartsAFadeOnADynamicColour`,
  `theWindowFollowsTheApplicationsEffectiveAppearance`. **Observed:**
- [ ] **S3. The scheme toggle**: press "Appearance: System" — it cycles Light,
  Dark, System. Light and Dark force the **whole window** — content and title
  bar — regardless of the system setting (`.preferredColorScheme` is
  window-wide, `CR-L`), and the `scheme:` label follows; System returns to the system's appearance. No
  one-frame flash on a toggle. Pinned by `preferredColorSchemeIsWindowWide`,
  `aLaterPreferenceChangeAppliesOnTheNextFrame`,
  `clearingThePreferenceReturnsToThePlatformsAppearance`,
  `settingAPreferredColorSchemeSetsTheNSWindowsAppearanceAndReportsIt`.
  **Observed:**
- [ ] **S4. SDL (Linux or Windows)**: the system theme switch (GNOME/KDE dark
  style, Windows' app mode) is followed live as in S2. Under the toggle the
  content flips while the **native decorations stay with the system** — SDL3
  has no per-window appearance (`CR-M`). Pinned by
  `setPreferredColorSchemeIsRecordedAndTheSystemThemeStillReports`
  (`Backends/SDL`). **Observed:**

## T. Lifecycle modifiers — onAppear, onDisappear, onChange (user request 2026-10-02, not a plan task)

*Source: record §76 `76-lifecycle.md`, rulings `LC-A`…`LC-S`
(`docs/superpowers/2026-10-03-lifecycle-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-03-lifecycle-design.md`).* Every lifecycle
answer is pinned headless (`LifecycleTests`, `LooksLifecycleDemoTests`, and
`SDLLifecycleTests` in `Backends/SDL`), with the display link driven by
`simulateTick(timestamp:)`; nobody has watched a removal fade end on a real
display link. Run `METALUI_LOOKS_DEMO=1 swift run -c release MetalUIDemo`
(AppKit); the lifecycle section is at the top of the looks window's left
column, beside H1: "Toggle tile", "Toggle fading tile", a stepper, and four counters
(appeared, disappeared, faded, changes), each as text and as a bar 8 points per
count.

- [ ] **T1. A disappearance waits for its fade**: press "Toggle fading tile" to
  show the tile, then press it again. The tile fades out over about 0.8 s; the
  **faded** counter (and its orange bar) moves **when the fade ends**, not on
  the click (`LC-H`, probe `swiftui-lifecycle.swift` `T1`/`T3`). Pressing it
  again during the fade brings the tile back and the counter does not move
  (`T4`; divergence 123). Pinned by `anOnDisappearOutsideTheTransitionAlsoWaits`,
  `reinsertingDuringTheGhostRunsNeitherCallbackAndStartsWithFreshState`,
  `theLooksLifecycleSectionCountsAppearancesDisappearancesAndChanges`.
  **Observed:**
- [ ] **T2. Counters stay paired**: press "Toggle tile" quickly five times on
  and five off (ten presses). At rest the **appeared** and **disappeared**
  counters are equal (5 and 5), the bars equal length, and the window goes
  idle (no busy display link). Press the stepper's + three times: **changes**
  reads 3. Pinned by `anIfThatInsertsContentRunsItsOnAppearOnce`,
  `anIfThatRemovesContentRunsItsOnDisappearOnce`, `aSettledWindowGoesIdle`,
  `theLooksLifecycleSectionCountsAppearancesDisappearancesAndChanges`.
  **Observed:**

## U. Platform services — file dialogs, alerts, window sizing, hover, `Divider`, menu picker (user request 2026-10-02, not a plan task)

*Source: record §77 `77-platform-services.md`, rulings `SV-A`…`SV-AK`
(`docs/superpowers/2026-10-04-platform-services-decisions.md`), spec §9
(`docs/superpowers/specs/2026-10-04-platform-services-design.md`).* **The
demo**: `METALUI_SERVICES_DEMO=1 swift run MetalUIDemo` (AppKit) and the same
flag on `MetalUISDLDemo` (Linux, Windows, or macOS over SDL) open
`servicesDemoContent()` at 960 × 640 with a 900 × 600 minimum: Import…,
Export… and "Open… (async)" buttons with the last outcome as text, a
"Delete…" alert, three hover tiles (colour, an enter counter and an 8-point
bar per enter), `Divider`s in a `VStack`, an `HStack`, a `Column` and a `Row`,
and a 300-option menu picker. Every answer here is pinned headless
(`PresentationTests`, `FileDialogTests`, `AlertTests`, `AlertPanelTests`,
`HoverTests`, `WindowSizingTests`, `AppKitPresentationTests`, `DividerTests`,
`MenuPickerTests`, `MenuPanelScrollTests`, `ServicesDemoTests`, and
`SDLPresentationTests`/`SDLMainQueueDrainTests` in `Backends/SDL`); nobody has
looked at a real panel, sheet, menu or pointer.

- [ ] **U1. AppKit open panel is a sheet**: a button that sets `isPresented`
  for `.fileImporter(allowedContentTypes: [.json])`. The open panel drops as a
  sheet on the window, offering JSON files; Cancel and Open both return the
  sheet and the window is usable (`SV-F`; `appKitOpenDialogIsASheetWithTheDeclaredTypes`).
  **Observed:**
- [ ] **U2. AppKit save panel**: `.fileExporter(item: Data, contentTypes:
  [.json], defaultFilename: "keymap")`. The sheet is named "keymap" with the
  extension handled by the panel and an "Export" prompt; saving writes the
  file (`appKitSaveDialogCarriesTheNameTypesAndExportPrompt`). **Observed:**
- [ ] **U3. Linux and Windows desktop dialogs and the main-queue drain**:
  the same two buttons and an `await fileDialogs.openFiles(…)` from a `Button`
  action under SDL. The desktop's dialog (portal, zenity or the Windows one)
  opens, and the chosen path appears **without moving the pointer** — the
  main-queue drain (`SV-H`; macOS cannot see the drain, only Linux can).
  **Observed:**
- [ ] **U4. AppKit alert sheet**: an `.alert` with a destructive "Delete" and
  a cancel. A sheet; Cancel on the left, Delete on the right in red; Escape
  cancels; with the app **active** and the sheet key, an alert with plain "Save",
  "Discard" and a synthesized Cancel — does Return press Save? (`SV-X`: headless,
  SwiftUI's did not; if an active one does, the drawn alert's rule moves.)
  **Observed:**
- [ ] **U5. Hover**: tiles that change colour under `.onHover`. A tile
  highlights under the pointer and un-highlights when the pointer leaves the
  tile and when it leaves the window (both platforms); of two overlapping tiles
  only the top one highlights over the overlap (`SV-Z`). SwiftUI's own reading
  is unmeasured (probe `H` is a broken instrument). **Observed:**
- [ ] **U6. Window limits**: `openWindow(minSize: 900×600)`. Dragging the
  window edge stops at 900 × 600 on both platforms; raising `minSize` past
  `maxSize` and back leaves the larger minimum in force on SDL (`SV-AG`).
  **Observed:**
- [ ] **U7. A content-following minimum**: `windowResizability: .contentMinSize`
  with content that grows when a toggle is pressed. The window cannot be dragged
  below the content, and the minimum grows with it; `.contentSize` also stops
  the window growing past the content (`SV-L`; divergence 126). **Observed:**
- [ ] **U8. SDL drawn alert**: the demo's "Delete…" under `MetalUISDLDemo`.
  A translucent scrim over the window, a 260-wide panel 24 from the top with
  the bold title and the message; Cancel on the left, Delete on the right, and
  **no** button accented (a destructive button suppresses the default, `SV-X`);
  Return does nothing, Escape cancels; Tab and the arrows move a ring, Space
  presses the ringed button; clicks and keys beneath do nothing; an open drawn
  menu closes when the alert appears; Orca or Narrator announce an alert with
  two buttons (`SV-J` items 2–4). **Observed:**
- [ ] **U9. AppKit menu picker**: the demo's "Key" picker. The button shows
  "Key 42 ⌄", is as wide as the widest option, and opens a native menu of 300
  items with a check on the selection, below the button (`SV-P` item 4;
  SwiftUI's pop-up placement over the button is deferred); choosing writes
  "Selected: n"; VoiceOver reads a pop-up button (`SV-S`). **Observed:**
- [ ] **U10. SDL drawn menu picker scrolls**: the same picker under
  `MetalUISDLDemo`. The drawn menu is clamped to the window less 4 points
  above and below, opens with "Key 42" highlighted and in view, scrolls by the
  wheel and by ↑/↓ (the highlight stays in view), shows ▴/▾ at an edge with
  more rows, and a click chooses the row under the pointer (`SV-Q`).
  **Observed:**
- [ ] **U11. `Divider` look**: the demo's four stacks, in light and dark. A
  1-point hairline in the separator colour — horizontal in the `VStack` and
  `Column`, vertical in the `HStack` and `Row`, spanning the stack's cross
  size (`SV-O`; divergence 127: SwiftUI's is a translucent black or white).
  **Observed:**
- [ ] **U12. The demo's dialogs and hover on both platforms**: U1–U3 and U5
  through the demo's own buttons and tiles — the outcome line names the file;
  each tile's counter and bar grow by one per entry and the tile un-highlights
  when the pointer leaves the window. **Observed:**

## V. Proposal controls — controls in SwiftUI stacks (user request 2026-10-02, not a plan task)

*Source: record §78 `78-proposal-controls.md`, rulings `PE-A`…`PE-Z`
(`docs/superpowers/2026-10-06-proposal-controls-decisions.md`), spec §9
(`docs/superpowers/specs/2026-10-06-proposal-controls-design.md`).* **The
demo**: `METALUI_CONTROLS_DEMO=1 swift run MetalUIDemo` (920 × 560). The
legacy controls are on the left; on the right, "SwiftUI vocabulary": the
probe's form `FM0` — Name and a field, an Enabled toggle and Apply, Speed and
a slider, a menu picker (Mode, bound to the left's Flavor), a divider, a Qty
stepper (bound to the left's Quantity) — and under it the configurator's
status bar `ST0` (a dot, Enabled/Disabled, Qty, Speed %, the flavour, and the
name at the trailing edge). Every frame here is pinned headless
(`aSwiftUIVocabularyFormLaysOutAsTheProbeArrangesIt` 1.5,
`theConfiguratorsStatusBarLaysOutInTheSwiftUIVocabulary` 1.6,
`theControlsDemosSwiftUISectionLaysOutWithoutReports` 3.1) and every
behaviour in a proposal stack against the same tree in a `Row`/`Column`
(`ProposalControlsTests` 1.11–1.19); what nothing headless sees is the look,
the real pointer and keyboard, and VoiceOver.

- [ ] **V1. The form's rows read as `FM0`'s**: the field and the slider fill
  to the form's trailing edge (16 points in), Apply sits at the trailing
  edge, the toggle and the stepper hug their labels, the menu picker hugs
  (as wide as its label and widest option), the divider spans the form; the
  status bar is one 26-point row, its last label at the trailing edge
  (`PE-B`, `PE-D`). **Observed:**
- [ ] **V2. The controls behave as the legacy ones**: click Apply (clears the
  name), the toggle, the slider (drag and click), the stepper's arrows, the
  menu picker (a native menu; choosing a flavour moves the left's Flavor
  selection too); Tab from the left's controls reaches the form's in reading
  order (a click does not focus a control, as SwiftUI's with Full Keyboard
  Access off, `FC-A`; it does focus the field); Space presses the focused button or toggle, the arrows move the
  focused slider and stepper; typing in the field updates the status bar's
  trailing label each keystroke (`PE-I`). **Observed:**
- [ ] **V3. VoiceOver** (an agent cannot): VO-→ through the form announces
  each control as the same control on the left — "Enabled, checkbox", "Apply,
  button", the slider's value, "Qty, 2, stepper", the field's placeholder and
  text, the menu picker as a pop-up button (`PE-I`; divergence 82 for the
  stepper's title). **Observed:**
- [ ] **V4. Narrower than the form**: drag the window narrower (to about 600
  points). The form gives up width from its greedy controls first — the field
  and the slider shrink (headless at a 600-point window: 165 and 161, where
  they are about 324 and 321 at 920) while Apply keeps its ~59 points and the menu
  picker its minimum (divergence 130: SwiftUI's would compress); labels wrap
  to a second line rather than overlap (`PE-D`, `PE-N`). **Observed:**
- [ ] **V5. The stack warning** — **suspended** (`PE-T`, `PE-Y`): spec §9's V5
  asked a debug scratch app with a 12-way inline `switch` to print one stack
  warning; that warning (`PE-L` item 4) is not landed, because four of the
  repository's own demos measure above its 512 KiB threshold. This item is
  re-written when `PE-L` is re-taken. Mark it N/A. **Observed:**

## W. Port gaps, medium — field chrome, `layoutPriority`, environment objects, window toolbar (user request 2026-10-02, not a plan task)

*Source: record §79 `79-port-gaps-medium.md`, rulings `MD-A`…`MD-Z`
(`docs/superpowers/2026-10-07-port-gaps-medium-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-07-port-gaps-medium-design.md`).* **The
demo**: `METALUI_CONTROLS_DEMO=1 swift run MetalUIDemo` (AppKit), and the same
tree in an SDL window for W4. Below the controls, "Port gaps": five fields
240 wide (default, `.roundedBorder`, `.squareBorder`, `.plain`, disabled), a
60-tall `TextEditor`, a 360-wide row ("Label" 80 wide, then a prioritised
grower), and "Environment object: 0" with an Increment button. The window's
toolbar holds Back (leading), a List/Grid segmented picker (centred), an
Advanced checkbox, a Share image button and a search field (trailing).
Pinned headless: the fields' heights, the row's widths, the object's text and
the toolbar's five items (`theControlsDemoShowsThePortGapsSection` 3.16), the
chrome (`TextFieldChromeTests`), the native toolbar's items and actions
(`AppKitToolbarTests`), the drawn strip's geometry, timing and controls
(`ToolbarStripTests` 3.6–3.10); what nothing headless sees is the look, the
real pointer and keyboard, the window's titlebar, and VoiceOver.

- [ ] **W1. Field chrome** (light, then dark — System Settings → Appearance):
  the five fields read as macOS text fields; the default, rounded and square
  ones identical (rounded 6-point corners, a thin border, the surface fill);
  `.plain` bare text; the disabled one's text dimmed to a third, its box
  unchanged; clicking a field draws the accent focus ring, and the ring greys
  when another app is active (`MD-B`…`MD-E`, divergence 132; AppKit's own
  glow is not drawn). **Observed:**
- [ ] **W2. `TextEditor`'s fill** reads as an editor's opaque background in
  both schemes, square-cornered, its ring square when focused (`MD-F`,
  divergence 133). **Observed:**
- [ ] **W3. Toolbar, AppKit**: a unified toolbar under the traffic lights
  holds Back (leading), the segmented picker (centred), Advanced, the Share
  image and a search field (trailing); clicking each acts once (Back and
  Share leave no visible trace; the picker and Advanced keep their state; the
  search field takes text); the window opened 20 points taller than its
  content, the content unchanged; the overflow chevron appears when the
  window is narrowed; with a MetalUI field focused, clicking the search field
  leaves one caret blinking where you type, and clicking back in the MetalUI
  field types there again (`MD-J`, `MD-U` item 3, `MD-X` item 2).
  **Observed:**
- [ ] **W4. Toolbar, SDL** (Linux or Windows; or macOS with the SDL backend):
  the same controls drawn as a 39-point strip across the window's top —
  surface-filled, a separator line under it — Back at the leading edge, the
  picker centred, Advanced, Share and a 160-wide search field at the trailing
  edge; the content sits below the strip (the window is not taller,
  divergence 136); each control works by mouse, Tab reaches the strip's
  controls after the content's, Space presses the focused button, and typing
  in the search field updates it (`MD-K`). **Observed:**
- [ ] **W5. VoiceOver** (AppKit; an agent cannot, `IX-AE`): VO-Shift-↓ into
  the toolbar announces its native items — "Back, button", the picker's
  segments, "Advanced, checkbox", "Share, button", the search field — and the
  Port gaps section's fields announce their placeholders, the disabled one as
  dimmed. **Observed:**

## X. A MetalUI app on Linux and Windows — portable images, `.task`, a consumable SDL backend (user request 2026-10-02, not a plan task)

*Source: record §80 `80-portable-app.md`, rulings `PX-A`…
(`docs/superpowers/2026-10-07-portable-app-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-07-portable-app-design.md`).* Pinned
headless: the generated cross-platform package building against a URL
checkout in the CI image (`aCrossPlatformPackageBuildsItsSDLAppByURL`, `aCrossPlatformPackageBuildsWithoutAccessKit`, `METALUI_RUN_SDL_CONSUMER_BUILD_TEST=1`),
the decoder's bytes on every platform (`ImageDecodingTests`), `.task`'s order,
cancellation and id restarts (`TaskModifierTests` 3.1–3.19), and a main-actor
task progressing and cancelled under the SDL loop (`SDLMainQueueDrainTests`
3.20 on macOS, 3.21 in the Linux container). What nothing headless sees: a
real Linux or Windows desktop, a counting task in a visible window, Orca, and
the configurator's icons.

- [ ] **X1. A generated app on Linux** (Ubuntu 25.10, or a distribution with
  SDL 3.4+): `metalui new Hello --cross-platform` (the URL default), install
  what its README says, `swift run Hello` — a window opens and draws; text is
  legible; resizing works (`PX-H`, `PX-I`, `PX-J`). Then ship it as
  `docs/packaging.md`'s Linux section 4 says — the release binary and
  `MetalUISDLShaders` copied into a new directory — rename or move the
  checkout's `.build`, and run the copy: the window still opens (`PX-P`).
  **Observed:**
- [ ] **X2. A counting `.task`** in that app: a `Text("\(n)")` with `.task {
  while !Task.isCancelled { n += 1; try? await Task.sleep(for: .seconds(1)) }
  }` counts once a second in a real SDL window on Linux and on Windows, stops
  when a toggle removes it, and restarts from 0 when it returns (`PX-F`,
  `SV-H`). **Observed:**
- [ ] **X3. Orca** reads the window's controls with the `AccessKit` trait; with
  `--no-accesskit` the app runs and Orca sees an unlabelled window (`PX-H`
  item 2). **Observed:**
- [ ] **X4. The same generated app on Windows**, built per its README
  (`PX-I`). **Observed:**
- [ ] **X5. The configurator's icons** (light and dark) on Linux look as on
  macOS (`PX-C`; divergence 138 — its icons are untagged). **Observed:**

## Y. Input APIs for viewports and canvases — scroll wheel, magnify/rotate, other buttons, tap location, pointer style (user request 2026-10-02, not a plan task)

*Source: record §81 `81-input-apis.md`, rulings `CI-A`…
(`docs/superpowers/2026-10-08-input-apis-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-08-input-apis-design.md`).* Pinned
headless: the seam on both platforms (`AppKitInputAPITests`,
`SDLInputAPITests`), the gestures and their arenas
(`InputAPIGestureArenaTests`, `InputAPIGestureWindowTests`), the wheel chain
and the pointer style (`InputAPIWindowTests`), and the demo's arithmetic
(`theCanvasDemoPansZoomsAboutThePointerPicksAndShowsACrosshair`, 3.35). What
nothing headless sees: a real trackpad's phases, momentum and pinch, a real
cursor on screen, a real mouse's middle and right buttons, and SDL on a Linux
or Windows desktop. Every check runs `METALUI_CANVAS_DEMO=1 swift run
MetalUIDemo` (AppKit) or, from `Backends/SDL`, `METALUI_CANVAS_DEMO=1 swift
run MetalUISDLDemo` (SDL); the status line under the canvas reports what each
check reads.

- [ ] **Y1. Trackpad scroll pans with momentum** (AppKit): a two-finger scroll
  on the canvas pans it and keeps gliding after the fingers lift; during the
  glide the status line's momentum phase reads `changed`, then `ended`
  (`CI-I` item 1). **Observed:**
- [ ] **Y2. Pinch zooms about the pinch centre** (AppKit): the node under the
  fingers stays under them while the zoom changes (`CI-C`, `startLocation`).
  **Observed:**
- [ ] **Y3. Rotate** (AppKit): a two-finger twist over the "Revolve" node turns
  it, and the status line's rotation is positive for a clockwise twist
  (`CI-C` item 2, probe `Q1`). **Observed:**
- [ ] **Y4. Nested magnify and rotate**: a pinch with a twist over "Revolve"
  (its `RotateGesture` inside the canvas's `MagnifyGesture`) — note whether
  both zoom and rotation change, and what happens when one ends before the
  other (`CI-D` item 3, `CI-AA` item 2: the unmeasured corner).
  **Observed:**
- [ ] **Y5. Every pointer style on AppKit**: over each swatch of the style
  strip the cursor is as named — arrow, horizontal and vertical I-beam,
  crosshair, open and closed hand, pointing hand, zoom in and out, column and
  row resize, the three frame resizes (`CI-H` item 8, probe `P1`–`P19`); the
  crosshair over empty canvas, the pointing hand over a node, the open hand
  over the strip along the canvas's top; **during a fast middle-drag pan that
  leaves the canvas the hand stays closed** (`CI-H` item 6, MetalUI's rule,
  `CI-U` item 3). **Observed:**
- [ ] **Y6. The same strip under SDL** on Linux and on Windows: both hands
  show SDL's move cursor and both zooms the arrow (`CI-H` item 8, a platform
  constraint); the rest as named. **Observed:**
- [ ] **Y7. SDL pinch on Wayland or X11** with a trackpad: the canvas zooms,
  at the speed the macOS SDL build zooms for the same pinch (`CI-K` item 1's
  cumulative-scale reading). **Observed:**
- [ ] **Y8. A real mouse** (both platforms): a middle drag pans; a right drag
  pans and opens no menu; a right-click on a node opens a menu whose first
  item is "Inspect <node>", on the release (`CI-F` item 4, `CI-R`).
  **Observed:**
- [ ] **Y9. Modifiers during a drag**: press ⌥ in the middle of a middle-drag
  pan; the status line's drag modifiers read `⌥` at the next move, not before
  (`CI-G`). **Observed:**
- [ ] **Y10. Windows precision touchpad**: a pinch arrives as ⌃-wheel and the
  demo zooms (there is no `MagnifyGesture` on Windows, `CI-K` item 1).
  **Observed:**
- [ ] **Y11. A notched wheel mouse**: the status line reads `lines` and each
  notch pans 10 points (`CI-I` item 1). **Observed:**
- [ ] **Y12. A style change under a still pointer** (AppKit; `CI-Z` item 5):
  rest the pointer over empty canvas and press **C** without moving it — the
  crosshair turns to the arrow at once, and back on a second **C**
  (`setPointerStyle`'s immediate set, which no agent can drive).
  **Observed:**
- [ ] **Y13. No wheel latching** (`CI-AD`): flick the canvas so it glides, then
  move the pointer onto the style strip mid-glide: note whether the glide
  stops (MetalUI dispatches each wheel event by the pointer), and what a
  native AppKit scroll view (Finder, a long text document) does in the same
  motion — the answer is the input of `CI-AD`'s unbuilt probe.
## RT. Rich text — Markdown, interpolation, attributed strings, decorations (user request 2026-10-02, not a plan task; provisional letter, settled at the merge)

*Source: record §83 `83-rich-text.md`, rulings `RT-A`…
(`docs/superpowers/2026-10-08-rich-text-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-08-rich-text-design.md`).* Pinned headless:
the parser against Foundation's on 2498 sources (`theParserAgreesWithFoundationOnTheCorpus`),
the runs every spelling builds (`LocalizedStringKeyTests`, `AttributedTextTests`),
styled measurement and paint on both text systems (`StyledTextSeamTests`,
`StyledTextOracleTests`, `RichTextTests`, `RichTextPaintTests`,
`RichTextPortableWindowTests`) and the demo drawn headlessly through the
portable system (`theRichTextDemoDrawsThroughThePortableSystem`). What nothing
headless sees: the look on a real display, VoiceOver, the cursor.

- [ ] **RT1. The rich-text demo on macOS**, `METALUI_RICH_TEXT_DEMO=1 swift run
  MetalUIDemo`: every Markdown form reads as styled — bold, italic, bold
  italic, struck, monospaced code, an accent-coloured link and bare URL — in
  light and dark (`RT-B`, `RT-K`). **Observed:**
- [ ] **RT2. Underlines and strikethroughs** at 1× and 2× displays look crisp
  enough beside a SwiftUI `Text(…).underline()` (divergence 152's unsnapped
  band, `RT-J`). **Observed:**
- [ ] **RT3. The mixed-size paragraph**: line spacing looks even and no glyph
  is clipped by its line; the superscript sits above the line without
  touching the line above (`RT-G`). **Observed:**
- [ ] **RT4. The same demo on Linux and Windows** (SDL,
  `METALUI_RICH_TEXT_DEMO=1`, `Backends/SDL`'s demo): matches macOS by eye,
  except code spans, which draw the default face unless the app registered a
  monospaced family (`TE-B`, `RT-O` item 12). **Observed:**
- [ ] **RT5. VoiceOver** on a styled `Text` reads the whole sentence once,
  without Markdown markers; a link is read as plain text (`RT-L` item 1,
  divergence 150). **Observed:**
- [ ] **RT6. Clicking a link** does nothing and the cursor does not change
  (divergence 150). **Observed:**

## VL. Variable-height `List` (user request 2026-10-02, not a plan task)

*Source: record §82 `82-variable-height-list.md`, rulings `VL-A`…
(`docs/superpowers/2026-10-08-variable-height-list-decisions.md`), spec §8
(`docs/superpowers/specs/2026-10-08-variable-height-list-design.md`). The
group's letter is provisional — the merge settles it beside the parallel
branches' groups.* Run `METALUI_LIST_DEMO=1 swift run MetalUIDemo` (AppKit) and,
from `Backends/SDL`, `METALUI_LIST_DEMO=1 swift run $(python3 scripts/fetch-accesskit.py
--print-flags) MetalUISDLDemo` (`PX-I`); do each check in both. Pinned
headless: row sizing at the list's width, windowing by prefix offsets, the row
on top held across measurements, width changes and insertions, `scrollTo` onto
an unmeasured row, selection and focus (`VariableHeightListTests` 2.1–2.18),
the index (`RowExtentIndexTests`), the demo windowed and settling
(`theVariableListDemoSettlesHeadless`). What nothing headless sees: real text
wrapping in a real window, the wheel, the scroll thumb, a live resize.

- [ ] **VL1. Scrolling.** Scroll the list top to bottom and back with the wheel
  and with the thumb: rows of three heights (one line, two lines, a
  paragraph), no gap at the viewport's edges, no row drawn over another
  (`VL-B`, `VL-F`). **Observed:**
- [ ] **VL2. No jump while rows above re-measure.** Resize the window narrower,
  scroll to the bottom, then scroll up quickly: the row at the top of the
  viewport stays put while rows above it are measured anew; the thumb may move
  (`VL-G`). **Observed:**
- [ ] **VL3. The jump.** Press "Jump to row 250": row 250 lands at the top of
  the viewport and stays there over the next frames (`VL-H`). **Observed:**
- [ ] **VL4. Selection.** Click, ⌘-click (ctrl-click on SDL off macOS),
  ⇧-click and ⇧↓ select as in the controls demo's list ("Selected: n"
  follows); ↓ past the viewport's bottom reveals the lead row fully (`VL-J`,
  `DD-Z`). **Observed:**
- [ ] **VL5. Live resize.** Drag the window's width continuously: the text rows
  re-wrap and the top row keeps its place (`VL-E`, `VL-G`). **Observed:**
- [ ] **VL6. A count-2 tap inside a selectable row (`DD-AJ`, Alloy G39).** In a
  `List(selection:)` whose row `Text` has `.onTapGesture(count: 2)` (Alloy's
  session sidebar): a single click on that text selects the row on release,
  also after the double-click interval; a double click selects it and fires
  the double tap once. Compare SwiftUI on macOS, which Alloy reported but no
  probe confirmed. **Observed:**

## WS. AccessKit before the first show (item C11, user request 2026-10-02, not a plan task)

Every SDL window is now created hidden; its AccessKit adapter is made, then the
window is shown (unless `hiddenWindows`), then its renderer claims it (rulings
`WS-A`…`WS-H`, record §86). Run the SDL demo from `Backends/SDL`: `swift run
$(python3 scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo` (`PX-I`; on
Windows the CI `windows` job's flags). Pinned headless: the order on SDL's own
flag (`SDLWindowShowOrderTests` T1–T4, every platform), and on Windows CI a
launch of the demo that must survive 8 s (`WS-E`). What nothing headless sees:
the native window's appearance, focus and a screen reader.

- [ ] **WS1. Windows, interactive desktop.** `MetalUISDLDemo.exe` (AccessKit
  on) opens without a panic; the window appears at 920 × 560, focused, its
  title in the taskbar; Narrator announces the window and reads a button
  (`WS-A`, `WS-B`). **Observed:**
- [ ] **WS2. Linux, X11 and Wayland desktop.** The demo window appears focused
  at its size and draws its first frame; Orca reads the window title (`WS-B`,
  `WS-F` item 3). **Observed:**
- [ ] **WS3. macOS, the SDL demo.** The window appears key and draws its first
  frame; VoiceOver (⌘F5) reads the window through AccessKit's macOS adapter,
  now made before the show (`WS-B`). **Observed:**
- [ ] **WS4. smk_configurator, after its MetalUI pin bump.** The packaged
  Windows app's "Launch the packaged app" CI step passes (`WS-F` item 4).
  **Observed:**

## KF. Key and focus scoping — `onKeyPress`, key regions, focus on press, `onGeometryChange`, `TimelineView` (item C9, user request 2026-10-02, not a plan task)

SwiftUI's `onKeyPress` family on both vocabularies, MetalUI's hover key
regions, focus on a press for `.focusable(interactions: .edit)`, a proposal
`KeyboardModifier` layer, `onGeometryChange` and `TimelineView` (rulings
`KF-A`…`KF-Z`, record §88). Run `METALUI_KEY_FOCUS_DEMO=1 swift run MetalUIDemo`,
and the SDL demo from `Backends/SDL` with the same variable (`swift run
$(python3 scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo`). The status
line shows the last key and its walk (`root › …`). Pinned headless: the
pipeline order, the key chain, the press stage, the geometry and timeline
events (`KeyPressTests`, `HoverKeyRegionTests`, `FocusOnPressTests`,
`KeyboardModifierTests`, `GeometryChangeTests`, `TimelineViewTests`,
`KeyFocusDemoTests`). What nothing headless sees: a real keyboard, a real
pointer, an input method, the display link and the menu bar.

- [ ] **KF-1. Order and the palette.** With a real keyboard (AppKit, and SDL on
  Linux/Windows), hover the canvas with nothing focused and press Tab: the
  palette opens and the walk reads `root › canvas` — the ancestor first. In
  the palette's focused search field ↑/↓ move the highlight (the caret does
  not move) and Return picks ("picked …") without inserting anything; Escape
  closes it (`KF-B`, `KF-C`). **Observed:**
- [ ] **KF-2. Hover routing.** With nothing focused, Tab over the canvas opens
  the palette and Tab elsewhere does not; with the Name field focused, Tab
  moves focus to Depth wherever the pointer rests (`KF-D`). **Observed:**
- [ ] **KF-3. Clicks and focus.** With a field focused, a click on the header
  text leaves it focused (RS1, `KF-G`); a click on the canvas clears it
  (`KF-E` item 5); a click on the viewport focuses it and a key then reads
  `root › viewport` with the viewport's key count going up (`KF-F`, `KF-H`).
  **Observed:**
- [ ] **KF-4. The viewport's size.** On launch the status line's viewport size
  reads 240 × 200 in the first frame; resizing the window does not change it
  (the viewport has a fixed frame) and nothing lags (`KF-J`). **Observed:**
- [ ] **KF-5. The timeline.** The "orbit" label circles the viewport smoothly,
  one turn about every six seconds; closing the demo's other animations, the
  display link runs only while the label is on screen (`KF-K`). **Observed:**
- [ ] **KF-6. Native menu items.** With the viewport focused (its catch-all
  `onKeyPress` answers `.handled`), ⌘Q and ⌘H are swallowed (divergence 188);
  with the viewport not focused they quit and hide as usual. (An app
  command's ⌘-key running the command is pinned headless, A43, `KF-X`.)
  **Observed:**
- [ ] **KF-7. The digit filter.** Typing into the Depth field: letters never
  appear, digits do; an input method's composition (AppKit Japanese IME; SDL
  on Linux with IBus) is unaffected (`KF-Q`, divergence 187). **Observed:**

**KF-AL1** (`KF-AL`, record 356). In a SwiftUI app on macOS, a `Button("x") { }.keyboardShortcut(.tab, modifiers: .shift)` in a key window: press ⇧Tab. Record whether the action runs (probe P3, not observable by an agent). In MetalUI on macOS (`swift run MetalUIDemo` with a `Button` shortcut `("/", modifiers: .shift)`): ⇧/ runs it, on a US layout and on a second layout (switch the input source: the key is the layout's unshifted one).

**KF-AI1** (`KF-AI`, record 363). Probe `P2` was run from an accessory-policy app, not a MetalUI window. In `METALUI_KEY_FOCUS_DEMO=1 swift run MetalUIDemo` on macOS open the Edit menu and the View/Window menus: list every item AppKit added and its key. Confirm only AutoFill, Start Dictation and Emoji & Symbols appear (and Enter Full Screen if the window is full-screen capable), none with a key beyond ⌘Space, ⌃⌘Space and Fn chords, which `KeyboardShortcut.systemReserved(on: .macOS)` already lists. On Linux/Windows draw the bar and confirm F10 opens the first menu and Shift-F10 and the Menu key open a context menu (the keys `standardMenuShortcuts()` lists). **Observed:**

**KF-AK1** (`KF-AK`, record 366). In a MetalUI window on macOS with a `ShortcutRecorder` (a settings row, or the Alloy palette's key setting): press the field, so it reads "Press Shortcut" with the focus ring, then press ⌘Q. Confirm the app does **not** quit and the field shows ⌘Q. Press it again and press ⌘W, ⌘H and ⌘, in turn: none closes, hides or opens anything. Escape alone leaves the old shortcut, ⌫ alone clears it. **Observed:**

**KF-AK2** (`KF-AK`, record 366). With the field recording press ⌘Tab (and ⌘Space): the system takes them, the field records nothing and, if the app lost focus, stops recording once. On GNOME press Super+L and on Windows Alt+F4: both act as the desktop documents and the recorder records neither. Press Tab and ⇧Tab while recording: focus moves to the next and previous control and the field stops recording. **Observed:**

**KF-AK3** (`KF-AK`, record 366). With VoiceOver on, move to the field: it reads "Shortcut, button" and the value (the shortcut as ⇧⌘P, or "None"). Activate it (VO-Space): the value reads "Press Shortcut" and the next chord is recorded and read back. On Windows with Narrator and on Linux with Orca the same. **Observed:**

## AS. App shell — close veto, quit hook, title and edited marker, hidden title bar, open-document events (item C8, user request 2026-10-02, not a plan task)

*Source: record §87 `87-app-shell.md`, rulings `AS-A`…
(`docs/superpowers/2026-10-08-app-shell-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-08-app-shell-design.md`).* Run
`METALUI_APP_SHELL_DEMO=1 swift run MetalUIDemo` (AppKit; AS1–AS8) and, from
`Backends/SDL`, `METALUI_APP_SHELL_DEMO=1 swift run $(python3
scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo` (`PX-I`; AS10).
Pinned headless: the close and terminate state machines and the walk
(`AppShellTests` 2.2–2.15), the drawn alert answering later (2.5), the title,
document and edited marker reaching the platform (`WindowTitleTests`), the
insets and the band press (2.21, 2.21b), open-URL routing (`OpenURLTests`),
the AppKit delegate and window wiring (`AppKitAppShellTests` 1.3–1.11), SDL's
quit, close and window-0 drop (`SDLAppShellTests`, `SDLAppShellAppTests`
3.1–3.3), and this demo (`AppShellDemoTests` 3.4–3.4c). What nothing
headless sees: the native title bar, the sheet, the edited dot, a real drag,
logout, Finder.

- [ ] **AS1. Close with unsaved changes.** Press "Make a change", then the
  red close button: an alert sheet asks "Do you want to save the changes made
  to “Untitled.mcgraph”?". Cancel keeps the window (still edited); Save clears
  the marker and closes; Don't Save closes; with the last window gone the app
  quits (`AS-B`, `AS-C` item 5). A clean window closes at once. **Observed:**
- [ ] **AS2. ⌘Q with unsaved changes.** After "Make a change", ⌘Q shows the
  same alert; Cancel keeps the app running; Don't Save quits (`AS-C` item 2:
  no `App.onTerminateRequest`, so the window is asked). **Observed:**
- [ ] **AS3. Log out with unsaved changes.** Choose Log Out from the Apple
  menu with the document edited: the alert appears and logout waits for it
  (`.terminateLater`); the window keeps drawing meanwhile (type in the name
  field); Cancel cancels the logout (`AS-C` item 9). **Observed:**
- [ ] **AS4. The edited dot.** The close button shows its dot after "Make a
  change" and loses it after "Save"; the top bar's "— Edited" follows
  (`AS-D` item 4). **Observed:**
- [ ] **AS5. A represented document.** In a scratch app with
  `.navigationDocument(URL(fileURLWithPath: "/tmp/x.mcgraph"))` (the demo
  has none): the proxy icon appears beside the title, and ⌘-click on the title
  shows the path menu (`AS-D` item 3). **Observed:**
- [ ] **AS6. Hidden title bar.** The traffic lights sit over the top bar, its
  name starts right of them, and no title text is drawn; the window's title in
  the Window menu and Mission Control is the name field's text (`AS-E`,
  `.navigationTitle`). **Observed:**
- [ ] **AS7. The band drag.** Dragging the top bar's empty area moves the
  window; a double-click there zooms (or minimises, per System Settings →
  Desktop & Dock → "Double-click a window's title bar to"); a press on the
  name field or a button never drags (`AS-J`). **Observed:**
- [ ] **AS8. Full screen.** Enter full screen (green button): the band goes,
  the top bar sits at the very top with its name 12 points from the left
  edge; leaving full screen restores the inset (`AS-E` item 4). **Observed:**
- [ ] **AS9. Open-document events from a packaged app.** Package the demo as
  in `docs/packaging.md` with a `.mcgraph` document type: a Finder
  double-click, `open -a`, a drop on the Dock icon — with the app not running
  and with it running — each lists the file's URL once under "Opened"; `METALUI_APP_SHELL_DEMO=1
  swift run MetalUIDemo /path/to/file.mcgraph` lists it once too (the
  launch-argument recipe, `AS-G` item 6, `AS-M`). No "cannot open files in
  this format" alert appears without an `NSDocumentClass` (measured for
  `open -a` by probe `appkit-open-without-document-class.swift` `W0`/`W2`;
  confirm it for the double-click and the Dock drop).
  **Observed:**
- [ ] **AS10. SDL (Linux, Windows; macOS too).** With the document edited,
  the window manager's close button and Alt-F4 show the drawn alert; Ctrl-C
  in the terminal (SIGINT → `SDL_EVENT_QUIT`) shows it too; Don't Save ends
  the program. A file dropped on the window is a drag (nothing under
  "Opened"); the title shows no edited marker; the window keeps its system
  title bar, and the top bar's name sits 12 points from the left (insets
  zero, `AS-E` item 6). On macOS, a vetoed close of the only window does not
  quit (`AS-L`: the quit-on-last-window hint is off). **Observed:**

## CL. Controls and looks — colour picker, slider editing, progress, keyframes, gradients, blur, materials (item C10, user request 2026-10-02, not a plan task)

*Source: record §85 `85-controls-looks.md`, rulings `LK-A`…
(`docs/superpowers/2026-10-08-controls-looks-decisions.md`), spec §7
(`docs/superpowers/specs/2026-10-08-controls-looks-design.md`). The group's
letter is provisional — the merge settles it beside the parallel branches'
groups.* Run `METALUI_CONTROLS_DEMO=1 swift run MetalUIDemo` (the slider, the
two colour pickers and the progress row) and `METALUI_LOOKS_DEMO=1 swift run
MetalUIDemo` (the keyframes row and the gradients, blur and materials row),
and from `Backends/SDL` the same variables with `swift run
$(python3 scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo` (`PX-I`);
do each check in both where it says so. Pinned headless: the slider's
callback order (`SliderEditingTests`), the picker's well, panel, keys and
colour maths (`ColorPickerTests`, `ColorMathTests`), the progress view's sizes,
values and clock (`ProgressViewTests`), keyframe timelines and the animator's
records, gradient pixels against SwiftUI's probe values, blur per leaf, the
material tints over white and black, and the fourteen offscreen images at 0
differing pixels (none renders the controls or looks sections' new rows). What
nothing headless sees: the looks below, the wheel and pointer feel, a real
window's materials, VoiceOver (**an agent cannot run it**, `IX-AE`).

- [ ] **CL1. The colour well and its panel.** The "Accent" well beside an
  `NSColorWell` (e.g. a Swift playground): same 48 × 24 footprint and rounded
  look; Tab focuses it and draws the control focus ring; a disabled picker is
  dimmed; a click opens the drawn panel anchored to the well, which flips near
  a window edge and closes on Escape and on an outside press (`LK-C`, `LK-D`;
  divergence 165). **Observed:**
- [ ] **CL2. Opacity checkerboard.** With `supportsOpacity`, a selection below
  full opacity shows a checkerboard behind the well's colour and the panel's
  swatch and opacity bar; the "Opaque" picker never does (pinned by nothing:
  review mutation V7). **Observed:**
- [ ] **CL3. Dragging in the panel.** Dragging in the square and the bars feels
  continuous; the square's colours regenerate with the hue (review mutation
  V12 left this unpinned); arrow keys and the hex field commit (`LK-D`).
  **Observed:**
- [ ] **CL4. One undo step per drag.** In MetalCreator with the new
  `Slider(…onEditingChanged:)` and `ColorPicker`, one drag of a slider or the
  panel is one undo step (M5-a, M6-f together; `LK-B`). **Observed:**
- [ ] **CL5. The spinner.** At 32, 16 and 10 points against
  `NSProgressIndicator`'s spinner: size and spoke weight; the step rate looks
  like AppKit's (24 steps per 0.8 s); with Reduce Motion on it still turns
  (`LK-E`, `LK-F`). Also the indeterminate bar's sweep. **Observed:**
- [ ] **CL6. The determinate bar.** Track and fill colours in light and dark,
  in a key window and an inactive one, beside `NSProgressIndicator`
  (`LK-E`). **Observed:**
- [ ] **CL7. Gradients.** A window-background gradient during live resize stays
  smooth (the strip path), and the large diagonal one shows only a first-frame
  raster cost; no visible banding at 8 bits on a P3 display (divergence 1
  applies; `LK-J`). **Observed:**
- [ ] **CL8. Blur.** A blurred text and image at radii 2 and 6 look like
  SwiftUI's at the same radius (`LK-K`). **Observed:**
- [ ] **CL9. Materials.** The six materials over the striped backdrop in both
  schemes: the flat tint versus SwiftUI's blur (divergence 166 is visible by
  design), **and over a uniform backdrop in a real key window**, whether
  SwiftUI's tint matches the ImageRenderer fit (`LK-O` item 2). **Observed:**
- [ ] **CL10. The shake.** The keyframes row's "Shake" reads as a shake at 60 Hz
  and on a 120 Hz display (`LK-H`, `LK-I`). **Observed:**
- [ ] **CL11. VoiceOver.** The well announces its colour; the panel's sliders
  adjust; a determinate progress view announces its fraction; a spinner
  announces busy (`LK-G`; the voiceover script's controls step is unchanged).
  **Observed:**

## PF. Shadow cache — translation-free rasters, `compositingGroup()` (item C13, user request 2026-10-02, not a plan task)

Shadow, blur, path and full-gradient rasters are keyed relative to a floored
device anchor, so a whole-device-pixel move or pan reuses the cached texture;
`compositingGroup()` makes a container one leaf to an enclosing shadow or blur;
`BoxBlur` is faster with byte-identical output (rulings `PF-A`…`PF-N`, record
§90). Pinned headless: work counters (`RasterCache.lastBlurredPixels`,
`lastRasterizedPixels`, `lastTexturesMade`) and texture identity under drags
(`RasterAnchorTests`), the composite's images (`CompositingGroupTests`), the
blur against its 2155f1e copy (L2.1). What nothing headless sees: a real
pointer's sub-pixel positions and the look beside SwiftUI.

- [ ] **PF1. A trackpad drag.** In a MetalCreator-style graph, drag a node with
  `.shadow(radius: 10)` by trackpad at 2×: it moves smoothly; logging the three
  counters per frame shows how many frames hit (a sub-pixel position misses by
  design, `PF-D`). **Observed:**
- [ ] **PF2. `compositingGroup()` beside SwiftUI.** LooksDemo
  (`METALUI_LOOKS_DEMO=1`), "Gradients, blur, materials": the per-leaf pair
  shows the red square's shadow on the blue; the `compositingGroup()` pair one
  shadow under both — as SwiftUI's `P1`/`P2` (`PF-E`). **Observed:**

## OV. Overlays and coordinates — `anchoredOverlay`, point anchors, named spaces, `windowSize` (item C15, user request 2026-10-02, not a plan task)

A chrome-less overlay with its corner at a point, dismissed by any outside
press and Escape; `.popover(attachmentAnchor:)`; named coordinate spaces on
`onGeometryChange`, hover and gestures; `@Environment(\.windowSize)` (rulings
`OV-A`…`OV-T`, record §92). Pinned headless through a fake window
(`AnchoredOverlayTests` B6–B24, `PopoverTests` B1–B5, `CoordinateSpaceTests`
A1–A21). What nothing headless sees: a real pointer, a live resize, the native
context menu over the dismissal. Demo: `METALUI_OVERLAYS_DEMO=1 swift run
MetalUIDemo`. **Not run — an agent cannot.**

- [ ] **OV1. The palette at the pointer.** Click the canvas: the palette opens
  with its top-left corner exactly at the pointer; near the window's right or
  bottom edge it flips to the other side of the pointer on that axis only.
  **Observed:**
- [ ] **OV2. One right-click outside.** With the palette open, right-click the
  "Right-click me" card: the palette closes and the context menu opens on that
  same press; a middle click outside closes it too. **Observed:**
- [ ] **OV3. Keys and Escape.** Click the palette's search field and type: the
  text appears; press Escape with the field focused: the palette closes.
  **Observed:**
- [ ] **OV4. The crosshair.** Move over the canvas: the crosshair from
  `onContinuousHover(coordinateSpace: .named("canvas"))` stays under the
  pointer. **Observed:**
- [ ] **OV5. `windowSize` and a live resize.** Resize the window: the readout's
  window size follows it; an open palette near the edge re-flips in the same
  frame. **Observed:**

## SG. SMK port gaps — the drawn menu bar, the primary modifier, design families, drawn chrome (item C12, user request 2026-10-02, not a plan task; provisional letter, in the manner of `RT`, `AS` and `KF`)

Rulings `SG-A`…`SG-I`, record §89. On Linux and Windows an app declaring
`commands` draws its menu bar in every window (divergence 195); a shortcut
written without modifiers is Ctrl there; `SystemFonts.resolver()` registers
the platform's monospaced and serif families. Run the SDL demo from
`Backends/SDL`: `METALUI_MENUS_DEMO=1 METALUI_SYSTEM_FONTS=1 swift run
$(python3 scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo`. Pinned
headless: the bar's layout, titles, opening, switching, F10, Edit delivery and
the chrome height over a fake platform (`MenuBarStripTests`, 2.3–2.16), a real
SDL window's click path (`anSDLWindowDrawsTheCommandsAndAClickRunsOne`, 2.18).
What nothing headless sees: the bar's look, real pointer and keyboard on a
desktop, the monospaced face on screen, a Windows release build.

- [ ] **SG1. Linux and Windows, the menus demo.** A menu bar shows File (New
  Note), Edit and Demo; clicking a title opens its menu under it; moving the
  pointer across titles switches menus; Left/Right switch; F10 opens Edit;
  Escape closes; Demo ▸ Reset Status (no shortcut) sets the status line.
  **Observed:**
- [ ] **SG2.** Ctrl+Shift+H runs Say Hello; Super/Win+Shift+H does not; the
  Demo menu shows "Ctrl+Shift+H". **Observed:**
- [ ] **SG3.** In the popover's focused text field, Edit ▸ Copy, Paste and
  Select All work; with no field focused the Edit items are greyed out.
  **Observed:**
- [ ] **SG4.** The "Shortcut:" line draws in DejaVu Sans Mono (Linux) /
  Cascadia Mono or Consolas (Windows) — monospaced, not the UI face.
  **Observed:**
- [ ] **SG5.** The bar and a toolbar together (the services demo with
  commands, or an app with both): bar on top, strip below, content below both;
  resizing to the minimum keeps the content's minimum visible. **Observed:**
- [ ] **SG6. Windows ARM64 and x64.** `swift build -c release` of the SMK
  configurator (or the `SG-E` fixture) builds, or fails exactly as `SG-E`
  documents. **Observed:**
- [ ] **SG7.** On SDL (Linux, Windows), File ▸ Close closes the window (a
  window with an `onCloseRequest` that cancels stays open) and File ▸ Quit
  ("Exit" on Windows) ends the app; with two windows open Close closes one.
  **Observed:**

## HT. Test harness — a generated test target on Windows, the portable arm with fonts (item 8, user request 2026-10-02, not a plan task; record §91)

*Nothing here is a look: the harness paints nothing. Two measurements the
agent runs could not take (`HT-V` items 4 and 5).*

- [ ] **HT1. Windows, ARM64 and x64.** `metalui new --cross-platform Probe`
  (any source), then `swift build --build-tests` and `swift test` of the
  generated package on Windows (the UTM VM, or a CI consumer job): the test
  target imports the executable `@testable` and the generated test passes. If
  it does not, `HT-O`'s fallback applies: the manifest declares the test target
  off Windows only. **Observed:**
- [ ] **HT2. Linux with fonts installed.** The same generated cross-platform
  package, `swift test`: the Linux arm (`SystemFonts.resolver()` plus
  `PortableTextSystem`) opens its window and the generated test passes. The
  CI image installs no font package, so this needs a host that has some.
  **Observed:**

## IF. Input follow-ups — modifiers on a tap and a still hover, click count, wheel latch, cancellation (item C16, user request 2026-10-02, not a plan task; provisional letter, in the manner of `RT`, `KF` and `SG`)

Run the canvas demo (`METALUI_CANVAS_DEMO=1 swift run MetalUIDemo`): the pad under
the canvas reads `held … · tap … · drag … · scroll … · cancelled …`. **An agent
cannot post these events.** Ruling `IF-D`, record 93.

- [ ] **IF1.** `onModifierKeysChanged`: the `held` readout follows Shift, Command,
  Option and Control held with the pointer still; compare old/new and `initial`
  with a SwiftUI sample app (the probe's `M` arms did not run, `IF-D`); Command-Tab
  away with Command held and back (reads none, then the keys held on return).
  **Observed:**
- [ ] **IF2.** Shift-click the pad's box: `tap` reports Shift, also when Shift is
  released before the button. **Observed:**
- [ ] **IF3.** Double-click the box: `drag` reads `x2` at the speed set in System
  Settings > Mouse (slow it, then speed it). **Observed:**
- [ ] **IF4.** Flick the canvas to glide, move the pointer onto the style strip: the
  glide stays on the canvas. **Observed:**
- [ ] **IF5.** Hold the middle button on the box, open Mission Control or a native
  menu, release there, return: `cancelled` counts one on the first plain move.
  **Observed:**
- [ ] **IF6.** Command-Tab mid-trackpad-scroll over the box: `scroll` shows a
  cancelled phase once. **Observed:**
- [ ] **IF7.** Pinch, Command-Tab, pinch again at the same spot: the first gesture
  reads cancelled, the second starts from 1. **Observed:**

## BB. Backdrop blur behind a Material (item C21, user request 2026-10-02, not a plan task; record §94)

`.background(.ultraThinMaterial)` and the other five materials blur what is drawn
beneath them, GPU surfaces included, on Metal and SDL (rulings `BB-A`…`BB-T`). Pinned
headless: the records and their runs (`BackdropRecordTests`, `BackdropSceneTests`),
the readback against a restated reference on a real Metal device and on SDL's
offscreen renderer (`BackdropRenderTests`, `SDLBackdropTests`), the counters, and
the parity of the Metal renderer against the SDL replay on fixture frames 9–11.
What nothing headless sees: a presenting window, a moving viewport, a live resize,
Direct3D 12, and SwiftUI's own look (it blurs behind the window in a real window,
divergence 245). Run `METALUI_LOOKS_DEMO=1 swift run MetalUIDemo` (the "Gradients, blur, materials" section ends with six materials as panels over
red/blue stripes and a disc) and, for BB1, a `.background(.regularMaterial)` panel
you place over the MetalView demo's viewport (the demo has none: the GPU-surface
case is pinned headless only, `BackdropRenderTests` 2.2, `SDLBackdropTests` 3.5). **An agent cannot.**

- [ ] **BB1. A panel over a viewport.** Over the MetalView demo's viewport
  (`METALUI_METALVIEW_DEMO=1`, with the panel added), each of
  the six materials blurs the viewport behind it (the stripes melt into one colour
  at about a 52-point radius), light and dark; outside the panel the viewport stays
  sharp. Compare with SwiftUI knowing a real window's material blurs *behind* the
  window (divergence 245), and compare the tint with a window capture
  (`docs/probes/window-capture/capture.sh`). **Observed:**
- [ ] **BB2. A panel dragged over moving content.** No tearing, no ghost of the
  previous position, no one-frame lag between panel and blur. **Observed:**
- [ ] **BB3. Nested panels.** A material over a material is blurred twice (the
  upper one sees the lower's result). **Observed:**
- [ ] **BB4. Resize with a panel up.** Resize the window, also across a Retina to
  non-Retina display: no stale or stretched blur, no flash of the unblurred
  frame. **Observed:**
- [ ] **BB5. Windows (Direct3D 12) and Linux.** The same panels on an SDL window:
  the blur matches Metal's by eye (parity frames 9–11 pass in CI; Windows was not
  run locally, `BB-T` item 9). **Observed:**
- [ ] **BB6. A fading panel.** A panel inserted or removed with a transition
  cross-fades with the live backdrop (the ghost blurs what is there now,
  `BB-G`). **Observed:**

## WD. Window drag — `WindowDragGesture` (item C22, user request 2026-10-02, not a plan task; provisional letter, in the manner of `RT`, `KF` and `IF`)

*Source: record 97 `97-window-drag.md`, rulings `WD-A`...
(`docs/superpowers/2026-10-12-window-drag-decisions.md`), spec section 6
(`docs/superpowers/specs/2026-10-12-window-drag-design.md`).* Run
`METALUI_APP_SHELL_DEMO=1 swift run MetalUIDemo` (AppKit; the hidden-title-bar
section's 40-point handle over a canvas whose `DragGesture` counts its drags and
cancellations; WD1-WD6) and, from `Backends/SDL`, `METALUI_APP_SHELL_DEMO=1 swift
run $(python3 scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo` (WD7).
Pinned headless: the arena (`WindowDragTests`), the headless seam
(`WindowDragHeadlessTests`), AppKit's held press and dispatch-only drag
(`AppKitWindowDragTests` 4.1-4.3), SDL's record-and-`false` (`SDLAppShellTests` 4.4).
**An agent cannot press and drag a real window; `NSWindow.performDrag(with:)` from a
mouse-dragged dispatch is the unproven call (`WD-D`).**

- [ ] **WD1.** Press-drag on the handle **moves the window**, the canvas count does not
  move (`cut off` does not either unless the press began a canvas drag), and the
  window follows to the release. Compare with SwiftUI's own `WindowDragGesture` in a
  scratch app for what the neighbouring gesture reports (divergence 275; the probe's
  delivery was synthetic). **Observed:**
- [ ] **WD2.** A click on a `Button` placed in the handle clicks it; a 3-point wobble
  does not drag; a 6-point move does, with no jump of the window. **Observed:**
- [ ] **WD3.** After a drag, hover, the pointer style and the next press work, also
  after the window moved under a stationary pointer. **Observed:**
- [ ] **WD4.** A secondary press on the handle opens the context menu and drags
  nothing. **Observed:**
- [ ] **WD5.** A double click on the handle: no zoom (`WD-A`); record what real
  SwiftUI does in the scratch app. **Observed:**
- [ ] **WD6.** Full screen and Stage Manager: dragging the handle does nothing
  harmful (full screen: the window does not move). **Observed:**
- [ ] **WD7.** Linux/Windows (SDL): the handle claims the press and moves nothing;
  the system title bar drags the window (divergence 276). **Observed:**

## SL. Text selection — the binding in a real window (item C25, user request 2026-10-02, MetalCreator CT-b, not a plan task; record §96)

*Run with `METALUI_SELECTION_DEMO=1 swift run MetalUIDemo` (macOS 15). An
agent cannot: these are looks, an input method and other platforms.*

- [ ] **SL1.** Double click the title: it becomes a field with the whole
  title highlighted in the accent wash; typing replaces it; Return or Escape
  ends the rename. **Observed:**
- [ ] **SL2.** "Open note": the editor takes focus with the caret at the end
  of the text and the end in view; typing appends. **Observed:**
- [ ] **SL3.** With a Japanese input method, compose in the title field and
  press "Caret to start" in the note block's neighbour (or write the binding
  from a timer): the marked text stays where it is and the commit lands where
  the composition began (`SL-H`). **Observed:**
- [ ] **SL4.** Click, arrows and Shift-arrows in either field update the
  `selection a..<b` readout. **Observed:**
- [ ] **SL5.** The same demo section on Linux (SDL) and Windows. **Observed:**
- [ ] **SL6.** Type in the note, press "Caret to start", type again, then
  undo: the undo removes the typing, not the caret move (`SL-I`).
  **Observed:**

## GT. Text over a GPU surface — measured labels (item C23, user request 2026-10-02, MetalCreator S5-c, not a plan task; record §99)

*No demo changed and the fourteen images read 0 px; the measure and the portable layout cache
are counted headless. This look is shared with MetalCreator's own check S5c-6. An agent
cannot: a camera moving over a real viewport is a look.*

- [ ] **GT1.** In a 20-label sketch (MetalCreator's viewport), labels sized with
  `@Environment(\.textMeasurer)` get chips that hug their text (no 7-points-a-character
  slack); moving the camera shows no label hitching on a Mac and on the SDL backend; labels
  placed from a `MetalView` viewport's pose stay on their anchors during a pan. **Observed:**

## GC. Continuing press cancel — a lost release (item C26, user request 2026-10-02, MetalCreator VI-b, not a plan task; record §100)

*Run `METALUI_CANVAS_DEMO=1 swift run MetalUIDemo` (a drag with `onCancelled` in the readout pad) or an app with a
reporting `DragGesture`. An agent cannot: these need a real lost release.*

- [ ] **GC1.** Start a drag, then take the release away (Mission Control, or open a native menu mid-drag), come back
  and press again on the same element: the interrupted drag reports one `onCancelled` (no `onEnded`) and the new
  press starts a drag. **Observed:**
- [ ] **GC2.** A real double-click on an element with `SpatialTapGesture(count: 2)` still fires the count-2 tap once
  and nothing spurious. **Observed:**

## RF. Resign on press — `.resignsFocusOnPress()` (item C24, user request 2026-10-02, not a plan task; record 98)

Run `METALUI_KEY_FOCUS_DEMO=1 swift run MetalUIDemo` (the root column carries the
modifier). **An agent cannot post these events.** Rulings `RF-A`…`RF-H`; pinned
headless by `ResignOnPressTests` and `ResignOnPressHarnessTests`.

- [ ] **RF-1.** With a real mouse, click the Name field, then the blank padding
  or a gap at the window's edge: the caret goes, typing goes nowhere. **Observed:**
- [ ] **RF-2.** Click Name, then the Depth field: focus moves in one step, the
  caret never flickers to nothing between. **Observed:**
- [ ] **RF-3.** Focus a field, right-click the padding: any context menu opens
  and the field stays focused (`MN-B`). Also check hovering the padding with
  nothing focused and pressing Tab opens nothing (no key routing by hover).
  **Observed:**

## MT. Material follow-ups — Reduce Transparency and the tint read (item C27, user request 2026-10-02, not a plan task; record §101; provisional letter, in the manner of `RT`, `KF` and `IF`)

*Run `METALUI_LOOKS_DEMO=1 swift run MetalUIDemo` (the material section). **An agent cannot toggle the
system's Reduce Transparency setting** (it changes the user's own settings; probe
`swiftui-material-followups.swift` `T0`/`T1` could not move SwiftUI either).* Rulings `MT-A`…`MT-K`;
pinned headless by `ReduceTransparencyTests`, `AppKitReduceTransparencyTests` and `HarnessReduceTransparencyTests`.

- [ ] **MT-1.** AppKit: with the looks demo open, turn System Settings ▸ Accessibility ▸ Display ▸ Reduce
  transparency on and off; every material goes to its flat grey and back with no relaunch and no
  flicker. Compare the grey against a SwiftUI app's `.regularMaterial` panel with the setting on
  (divergence 315, `MT-F`): note the difference per scheme. **Observed:**
- [ ] **MT-2.** AppKit: while the setting is on, Instruments (Metal System Trace) or Activity Monitor's
  GPU history shows no backdrop blur passes in the looks demo. **Observed:**
- [ ] **MT-3.** MetalCreator adoption (`Material.tint(in:)`): a glass panel at the solved tint
  `t = 1 − (1 − g)/(1 − m)` over a grey backdrop hides `g` of it (compare the panel's pixel with
  `1 − g` of the backdrop). **Observed:**

## IM. Input-method driver — what only a real input method shows (item C28, user request 2026-10-02, MetalCreator CT-d, not a plan task; record §102)

*An agent cannot: these need a real input method (Pinyin, Kana, IBus/fcitx, Windows IME) and VoiceOver.*

- [ ] **IM1.** VoiceOver on a `TextField` while a Pinyin/Kana candidate is marked: the field is not re-announced
  per keystroke; the input method announces its candidates (`IM-E`, divergence 325). **Observed:**
- [ ] **IM2.** A real input method on macOS (Pinyin, Kana) and on SDL (IBus/fcitx or Windows IME): the marked text is
  underlined at the caret, a commit writes once, Escape cancels and leaves a selected word intact (`IM-F`); the
  candidate window sits at the caret (the harness sends the platforms' own events, `IM-B`, but cannot see this).
  **Observed:**
- [ ] **IM3.** Cancel over a selection on AppKit's own `NSTextField`, for comparison with `IM-F`. **Observed:**

## GD. Developer guides — a reader's pass (item 10b, user request 2026-10-02, not a plan task; record §103)

*An agent cannot: it needs a person who does not already know the framework.*

- [ ] **GD1.** A person coming from SwiftUI reads each of the six guides in `docs/guides/` once with the demo
  running (`swift run MetalUIDemo`) and marks every step that surprises them or every sentence that did not match
  what they saw (`DG-A`, `DG-B`). The compile check proves the blocks build and the pinned claims hold in a
  headless window (`DG-C`); it cannot see whether a guide teaches. **Observed:**

## IV. Incremental invalidation — what only a real window shows (item C14, user request 2026-10-02, MetalCreator PERF-b, not a plan task; record §104)

*An agent cannot: these need a real window, two displays and VoiceOver.*

- [ ] **IV1.** Drag feel: `METALUI_INVALIDATION_DEMO=1 swift run MetalUIDemo` (and MetalCreator after adoption), bump
  cells and drag a node: no stale frame, no flicker, no node left behind; the left counter reads 1, the right 121.
  **Observed:**
- [ ] **IV2.** Type in a `TextField` placed in a memoized cell while other cells are bumped: caret, selection, focus and
  IME composition behave as in the unmemoized copy (`IV-B`, `IV-C`). **Observed:**
- [ ] **IV3.** Drag the window between a 1x and a 2x display and switch light/dark: text is crisp and correctly sized
  (the layout memo's key holds the scale factor and the text system; theme is paint-only, `IV-E`). **Observed:**
- [ ] **IV4.** VoiceOver reads a memoized subtree as the unmemoized one (the tree equality is pinned by test 2.9; the
  reading is a person's, `IX-AE`). **Observed:**

## SB. Retained subtrees — what only a real window shows (item C14b, user request 2026-10-02, not a plan task; record §109)

*An agent cannot: these need a real window, a pointer, a display of each scale, a screen reader and an eye.*

- [ ] **SB1.** A real-window drag of a retained node looks identical with replay on and off:
  `METALUI_RETAINED_DEMO=1 swift run MetalUIDemo`, drag Fillet around, tick and untick "Replay" mid-drag: no
  flicker, no node left behind, no stale wire; the strip reads 12 hits with replay on and 0 with it off
  (`SB-B`, `SB-F`). **Observed:**
- [ ] **SB2.** Hover and focus rings on a retained node appear and clear the frame the pointer or focus arrives and
  leaves (the key holds "pointer, press and focus are inside", `SB-F` item 4): move the pointer over a node's
  status badge and off again, Tab through the nodes. **Observed:**
- [ ] **SB3.** VoiceOver walks a retained subtree as a fresh one (the accessibility tree equality is pinned by the
  differential, test 1.2; the reading is a person's, `IX-AE`). **Observed:**
- [ ] **SB4.** A light/dark switch, a window resize and a move between a 1x and a 2x display repaint every retained
  subtree (the key holds the theme, the scale, the content size and the whole environment, `SB-F`, `SB-G`).
  **Observed:**
- [ ] **SB5.** An animation inside a retained region plays (an `.animation(value:)` flip, a keyframe shake): the
  occurrence is time-varying while it runs and never replays, and replays again once it settles (`SB-J`).
  **Observed:**
- [ ] **SB6.** A text field inside a retained region edits (lane 1 declares it ineligible, so it behaves as today;
  C14b-3 lifted this for an unfocused field, group RW): caret, selection and IME composition as in an unretained copy. **Observed:**

## RK. Retained build skip — what only a real window shows (item C14b-2, user request 2026-10-02, not a plan task; record §110)

*An agent cannot: these need a real window, a pointer, a screen reader and an eye. They extend group SB to prepaint replay, translated replay and the graft.*

- [ ] **RK1.** A real-window node drag looks identical with the switches off and on: `METALUI_RETAINED_DEMO=1 swift run MetalUIDemo`,
  drag a node with Prepaint and Skip build ticked and unticked mid-drag: no flicker, no stale wire, no node left behind; the readout
  shows prepaint hits, grafts and translated replays with the switches on and 0 with them off (`RK-C`, `RK-S`, `RK-X`). **Observed:**
- [ ] **RK2.** Hover, click and Tab on a replayed or grafted panel act as on a fresh one: the pointer entering a panel runs its
  prepaint that frame (hover ring, tooltip), a click reaches the right element at an overlap, Tab visits the same order (`RK-E`). **Observed:**
- [ ] **RK3.** VoiceOver walks a replayed or grafted panel as a fresh one (equality is pinned, the reading is a person's, `IX-AE`). **Observed:**
- [ ] **RK4.** A window resize, an opacity animation and a light/dark switch around the panels show no stale frame and no stutter beyond
  the single redo frame (`RK-C`, `RK-D`). **Observed:**
- [ ] **RK5.** A trackpad pan with the Prepaint switch on keeps text and shadows sharp and in place at 1x and 2x (translated replay refuses
  a fractional device translation, `RK-G`). **Observed:**

## EE. Environment epoch — an `@Environment` reader that is skipped (item C14-c, user request 2026-10-02, not a plan task; record 120; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: these need a real window, a display and an eye. The demo section is `METALUI_INVALIDATION_DEMO=1 swift run MetalUIDemo` (the "Environment" block under the two trees).*

- [ ] **EE1.** In the Environment block, "Write the key" moves the reader's getter count by 1 and its shown value; "Write an unrelated
  key" by 0; a Light/Dark switch in System Settings by 1 and the reader's text colour is right at once. Then, with the reader
  skipped and retained, drag the window across two displays of different scale and switch Light/Dark while the window is on each:
  no stale colour or size, no flicker (`EE-A`, `EE-B`, `EE-F`; the `displayScale` and `controlActiveState` readings are the
  unrehearsed ones). **Observed:**

## GA. SDL GPU for apps — compute and graphics on a real GPU (items S5 and S6, MetalCreator's SDL-port gaps 1 and 2, not a plan task; record §114)

*An agent cannot: the suites run on this Mac's Metal, on lavapipe in the Linux image and, in CI, on WARP; these need
a physical GPU, a desktop session and a console.*

- [ ] **GA1.** On a Linux or Windows desktop, a window with an instanced, depth-tested, 4x multisampled
  `GPUSurface` draw (`ctx.view`, `SDLGPUGraphicsPipelineDescription`) shows the three triangles with smooth
  edges, and resizing the window rebuilds the multisample and depth textures with no stale or stretched frame
  (the target is MetalUI's and changes size; the draw's own textures are the app's, `GA-H`). **Observed:**
- [ ] **GA2.** The append kernel (`SDLGPUComputeTests`) and the graphics tests (`SDLGPUGraphicsTests`) pass
  on **real GPU hardware** on Windows (D3D12) and on Linux (Vulkan), not only on WARP and lavapipe; run
  `swift test $(python3 scripts/fetch-accesskit.py --print-flags)` in `Backends/SDL` with `METALUI_REQUIRE_GPU=1`
  and read the one summary line (`GA-K`, `GA-N`). **Observed:**
- [ ] **GA3.** A built app that ships its compiled shaders in `MetalUIAppShaders` beside the executable finds
  them after the folder is moved, and a missing folder names every directory tried
  (`SDLGPUShaderLibrary.locate`, `docs/packaging.md` section 4a, like `X1`). **Observed:**
- [ ] **GA4.** In a debug build run in a real console, a draw that calls `SDLGPUDevice.waitForIdle()` and a draw
  that returns with a pass open each stop with a message that names the contract and reads clearly
  (`aWaitInsideADrawTrapsInDebug`, `anOpenPassAtTheEndOfADrawTrapsInDebug`; `GA-I`). **Observed:**

## IC. Image cursors and the headless SDL launch — what only a real pointer shows (items S4 and S8, user request 2026-10-02, MetalCreator SDL-port gap 8 and XP-G9, not a plan task; record §116)

*An agent cannot: a cursor is drawn by the window server and a test cannot see the pointer. The recorders (`mui_cursor_*`) pin what the bridge was asked for; these rows pin what the eye sees. The lock probe read LOCKED at design time.*

- [ ] **IC1.** SDL on Linux and on Windows: the hand and zoom recipe (`IC-H`, `docs/guides/input.md`) shows the supplied
  images, not SDL's move cursor, with the hot spot on the clicked point. `METALUI_CANVAS_DEMO=1`, the "ring" cell, on
  SDL's backend. Note the largest cursor size each platform draws (a bitmap above its limit leaves the current cursor,
  `IC-C` 3). **Observed:**
- [ ] **IC2.** macOS on a 2x display and on a 1x display: the ring cursor is crisp and the same point size on both (a 48 px
  bitmap at scale 2 is 24 pt, `IC-C`, `IC-D`). **Observed:**
- [ ] **IC3.** Every platform: the hot spot lands on the clicked pixel at the four corners of the image (hot spots
  `.zero`, top-trailing, bottom-leading, `.bottomTrailing`; a hot spot outside the unit square clamps, divergence 465).
  **Observed:**
- [ ] **IC4.** Windows (the UTM VM or CI) and Linux: an app shaped like `HeadlessLaunchCheck`
  (`SDLPlatform(options: .headless)`, a `.task`, a stop) exits 0 in CI with no display (`IC-J`, `IC-M`, `IC-Q`).
  **Observed:**

## HP. Hot paths — text and shadows look the same (item P1, user request 2026-10-02, not a plan task; record §111)

*An agent cannot: the fourteen offscreen images are 0 px against `fb9a7e42`; a real display, a scale change and an eye are a person's.*

- [ ] **HP1.** Text placement is unchanged in a real window at 1x and 2x: `swift run -c release MetalUIDemo`, compare
  against a `fb9a7e42` build side by side: paragraphs, mixed-script lines and the rich-text section sit on the same
  device pixels, no glyph a pixel off, no clipped or doubled glyph while the window resizes (the placement memo keys on
  origin, scale and font, `HP-A`, `HP-H`). **Observed:**
- [ ] **HP2.** Scrolling a list and panning a shadowed container keep text and shadows sharp and stationary relative to
  their rows: fractional scroll offsets (trackpad) never leave a stale glyph position (`HP-A` key x/y; the rich-text
  y component is pinned, record §111 s7). **Observed:**
- [ ] **HP3.** A border width, an opacity and a frame still animate smoothly and settle exactly (hover a bordered
  control, toggle a transition): the early-outs return only when nothing is in flight (`HP-C`). **Observed:**

## IB. Image decoding and orientation — what only an eye shows (item S2, user request 2026-10-02, not a plan task; record 113)

*An agent cannot: these need a real window and a person who knows which way up a photograph is.*

- [ ] **IB1.** Draw a JPEG tagged EXIF 6 two ways beside each other, in a real window: decoded through
  `DecodedImage` + `applyingOrientation()` + `ImageBitmap(_:)`, and `Image(_:scale:orientation: .right, label:)`
  over the untagged `ImageBitmap(data:)`. Both read upright and identical (`IB-F`). **Observed:**
- [ ] **IB2.** In a SwiftUI window, `Image(nsImage:)` of the same file reads upright, while MetalUI's plain
  `ImageBitmap(data:)` of it reads sideways (divergence 435, `IB-G`; the sizes are probed headless, the look is
  the eye's). **Observed:**

## CW. Window chrome on SDL — borderless looks, drag, resize and the drawn buttons (item S1, user request 2026-10-02, MetalCreator SDL-port gap 3, not a plan task; record §112; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: these need a real Windows 11 and Linux (X11 and Wayland) desktop, a pointer and an eye.* Run
`METALUI_CHROME_DEMO=1` on `MetalUISDLDemo` (and `MetalUIDemo` on macOS for the AppKit contrast).

- [ ] **CW1.** The demo's looks on Windows 11 and Linux X11 and Wayland: a borderless window, the 32-point bar
  filling its top, the three drawn buttons at the top right (flat 46 x 32 rectangles), the bar's title, button, field
  and handle left of them, nothing under the cluster. **Observed:**
- [ ] **CW2.** Dragging from the empty bar and from the handle at its end moves the window; the cursor, the window's
  position and the focus behave as a titled window's. **Observed:**
- [ ] **CW3.** The bar's button, search field and tap target still work (they are carved out of the drag region,
  `CW-E`): click the button (the count rises), type in the field, tap the target; a click on a control never starts a
  move. **Observed:**
- [ ] **CW4.** Resizing from each edge and corner (6-point border, 12-point corner squares, `CW-G`); the border over a
  scrollbar at the right edge swallows its first 6 points; a fixed-size window (equal min and max) resizes on no
  such axis. **Observed:**
- [ ] **CW5.** Divergence 425: inside the empty band the pointer style, hover and tooltips are lost on SDL (the
  platform takes the events); outside it they work. Record which platforms swallow what. **Observed:**
- [ ] **CW6.** Double-click on the empty band zooms and restores on Windows (`HTCAPTION`, `CW-I`) and does not on
  X11 or Wayland (the region consumes both presses; divergence 427 is taken only if this fails). **Observed:**
- [ ] **CW7.** macOS through SDL: the drawn buttons are three 12-point circles at the **left**, 70 points wide, in
  AppKit's order; `titleBarInsets.left` is 70. **Observed:**
- [ ] **CW8.** Entering and leaving fullscreen: the bar and buttons go, the window is bordered or not as before, the
  last requested style comes back (`CW-B`). **Observed:**
- [ ] **CW9.** A borderless Windows window's shadow and corners (DWM draws them for a borderless window or does
  not; platform, `CW-A`). **Observed:**
- [ ] **CW10.** Close goes through the close veto: with an `onCloseRequest` that answers `.cancel` or `.later` the
  drawn Close button keeps the window and the app's alert shows; minimise and zoom/restore act, and Zoom reads
  "Restore" while maximised. **Observed:**
## CB. Clipboard beyond text — pasting between applications (item S3, user request 2026-10-02, MetalCreator SDL-port gap 7, not a plan task; record 115)

*An agent cannot: these need a real clipboard shared with another application, an unlocked screen and a person.*

- [ ] **CB1.** SwiftUI's own behaviour, the arm the locked screen skipped (`R` of
  `docs/probes/swiftui-clipboard-types.swift`, unlocked screen: no `CGSSessionScreenIsLocked` line): does `copy:` reach a
  `copyable` without focus? does a `Transferable` with a proxy representation also write a string? does a
  `pasteDestination` whose `validator` rejects everything disable Edit ▸ Paste? does `copyable([a, b])` write two
  pasteboard items? **Observed:** (rewrites `CB-B`, `CB-C`, `CB-G` and divergences 455, 456 if SwiftUI disagrees).
- [ ] **CB2.** `METALUI_CLIPBOARD_DEMO=1 swift run MetalUIDemo` (then `MetalUISDLDemo` on Linux X11, Wayland and
  Windows): Tab to the source, copy, paste into TextEdit (the text fallback `graph with 3 nodes` arrives); copy text in
  another application, Tab to the destination and paste (the text import reads its length); copy in the demo and paste
  in a second demo process (the custom type arrives as `3 nodes`). **Observed:**
- [ ] **CB3.** The Edit menu's Cut, Copy and Paste enable and disable with the focus: native menu on macOS, the drawn
  bar on SDL (`METALUI_CLIPBOARD_DEMO=1`, Tab between source, destination and the text field; Cut/Copy on the source,
  Paste on the destination, all three on the field). **Observed:**
- [ ] **CB4.** A 100 MB payload (a `Data` filled in the demo's console) copies and pastes on each platform with no hang
  and the memory returning afterwards (`CB-I`: no cap; X11's incremental transfer is SDL's). **Observed:**
- [ ] **CB5.** Another application taking the clipboard while the demo owns it: the demo's next paste reads the other
  application's data, never stale bytes of its own (`CB-H`; SDL calls the cleanup when it loses the clipboard).
  **Observed:**

## SI. Single-instance launch on SDL — a second launch from a file manager (item S7, user request 2026-10-02, found answering MetalCreator SDL-port gap 5, not a plan task; record 122)

*An agent cannot: these need a real file manager, a second process started by it, and a person. Windows is compiled by CI and reviewed, never run by this item.*

- [ ] **SI1.** Linux, X11 and Wayland: install a `.desktop` file with `Exec=/path/MetalUISDLDemo %F` (a build whose
  `main.swift` calls `launchingSingleInstance`), open one document from the file manager, then a second: the first window
  shows the second document (`METALUI_APP_SHELL_DEMO=1`'s `.onOpenURL` section), no second window appears, and the window
  raises or its taskbar entry flashes. **Observed:**
- [ ] **SI2.** `kill -9` the primary, relaunch: a fresh primary starts (no "stale" refusal); launch again: it forwards.
  **Observed:**
- [ ] **SI3.** Windows 11 (x64 and ARM64), Explorer and a file association: the same as SI1; End Task on the primary, relaunch:
  a fresh primary (the semaphore is gone with its last handle, `SN-P`); also two sessions of one user (fast user switching):
  each has its own primary (`SN-D`). **Observed:**
- [ ] **SI4.** Wayland activation: does `SDL_RaiseWindow` bring the primary forward without a token, or only flash it? Record
  the compositor (`SN-H`, `SN-L`). **Observed:**
- [ ] **SI5.** Two users on one machine (`su` or fast user switching): neither sees the other's primary; a launch by the second
  user while the first runs is its own primary. **Observed:**
- [ ] **SI6.** A primary left running eight hours (screen lock, suspend, resume), then a forward: it arrives. **Observed:**

## RW. Retained read-only state — panels that replay (item C14b-3, user request 2026-10-02, not a plan task; record 121)

*An agent cannot: these need a real window and a person. Scene equality with a fresh window is pinned by the suite and by `METALUI_VERIFY_RETAINED=1`; what is owed is how it looks and feels. Switch the demo's retained subtrees off with `METALUI_RETAINED_DEMO=1`'s switch to compare.*

- [ ] **RW1.** `METALUI_RETAINED_DEMO=1`, the panel strip: scroll its `List` with a trackpad (momentum, then the indicator's fade) and
  with a wheel, retention on and off: the same pixels, no stale offset, no frozen indicator; the strip's counts read a miss while it moves
  and a hit again once it has settled (`RW-H`, `RW-I`). **Observed:**
- [ ] **RW2.** Orbit or drag a node so the panel strip replays for many frames, then click its `TextField`, type, select with the mouse and
  compose with an input method (Japanese or the emoji picker): caret, selection and marked text as in an unretained copy; click away and the
  strip returns to a hit (`RW-J`). **Observed:**
- [ ] **RW3.** Resize the window while the strip replays, then open its `Picker`: the popup opens at the declarer, not at its old
  position (`RW-K`, the anchor replay). **Observed:**
- [ ] **RW4.** Leave a retained field focused-then-blurred and the window idle for several minutes (display sleep included): its caret,
  selection and scroll offset are intact (`RW-E`, the liveness channels). **Observed:**
- [ ] **RW5.** The owner runs MetalCreator's orbit with the graph panel and inspector open: the orbit frame's window CPU against the
  `e85cb07a` reading (20.56 ms), and no panel shows stale content after a node-library scroll, a number entry or a slider drag
  (no agent touches MetalCreator). **Observed:**

## RO. Raster overscan — shadows, blurs and gradients across a clip edge (item P4, user request 2026-10-02, not a plan task; record 124)

*An agent cannot: these need a real window and a person. Pixel equality with 4d91f27f is pinned (fourteen images, 0 px; per-kind byte equality, record 124 §5); what is owed is how a panned region looks on a real display.*

- [ ] **RO1.** Scroll or drag a list whose rows carry a shadow, a blur and a radial or diagonal gradient across the edge of a `.clipped()`
  panel, on AppKit and on SDL, at 1x and 2x: no seam, flicker, popped-in glow or clipped halo as a card crosses the edge, slowly and fast
  (`OS-A`, `OS-F`). **Observed:**
- [ ] **RO2.** Drag one shadowed card's width and a card half outside the panel: the glow is whole when it re-enters, and a card larger than the
  `2^20`-pixel limit still draws (the old keys, `OS-D`). **Observed:**
- [ ] **RO3.** Rotate or scale a shadowed card under a local mask (mode 3): the shadow looks as before (`OS-E`). **Observed:**

## FS. Finer retention scopes — a List row that replays, a shifted or scrolled row that replays translated (item C14-d, user request 2026-10-02, not a plan task; record 126; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: these need a real window and a person (and, for FS1, the owner's MetalCreator). Scene, hitbox and accessibility equality with a fresh window is pinned by the suite and by `METALUI_VERIFY_RETAINED=1`; what is owed is how it looks and feels. `METALUI_RETAINED_TRANSLATION=0` turns the translation off for a comparison.*

- [ ] **FS1.** The owner runs MetalCreator's orbit and pan with the graph panel open: the window CPU per frame against the 25.8 ms reading, and no panel stale after a node drag, a
  library scroll or a number entry (no agent touches MetalCreator; `FS-K` 7). **Observed:**
- [ ] **FS2.** A long `List` of `.equatable()` rows (both `rowHeight:` and the variable-height spelling) scrolled with a wheel and a trackpad, then a row edited while the list
  scrolls: the same pixels as with retention off, no stale or duplicated row, hover and click reach the row under the pointer; VoiceOver reads the rows in order (`FS-N`). **Observed:**
- [ ] **FS3.** `METALUI_RETAINED_DEMO=1`, the shift-and-scroll strip, at scale 1, 2 and a non-dyadic scale: grow and shrink the header, scroll fast with a wheel, change a card's data
  mid-scroll: no tearing, no stale row, no cut-off card at the scroller's edge; the counters read `translated` on 1 and 2 and the refusal name on the non-dyadic one (`FS-M`, `FS-P`). **Observed:**
- [ ] **FS4.** VoiceOver on the shifted strip reads the same rows as with the translation off (accessibility refuses, so this is the unretained path, `FS-F`). **Observed:**

## RG. Retained geometry observers and per-shelf atlas uploads — a reader that follows a real window, text on distant shelves (item C14-f, user request 2026-10-02, not a plan task; record 128; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: these need a real window and a person. Delivered values equal a fresh window's over a script (resize, scroll, shift) and every atlas texel equals the atlas (Metal readback), both pinned; what is owed is how it looks on a real display and on SDL.*

- [ ] **RG1.** `METALUI_RETAINED_DEMO=1`, the geometry card: drag a node, resize the window and scroll with a wheel and a trackpad; the card's reported size follows the real window and the panel it sits in (a size that lags a frame, or
  stays at an old value after the resize ends, is the bug), and nothing is stale after a resize mid-drag (`RG-A`, `RG-C`, `RG-J`). **Observed:**
- [ ] **RG2.** On AppKit (Metal) and on SDL (Linux and Windows): change a text field's font size so first-use glyphs land on shelves far apart in one frame (a heading and a footnote, a CJK run): every glyph is drawn, none
  blank, at scale 1 and 2 (`RG-H`, `RG-O`). **Observed:**
- [ ] **RG3.** SDL on Windows D3D12 (CI cannot see a pixel): the same first-use text draws whole after the packed per-rect atlas copy (`RG-O`; CI compiles it only). **Observed:**
## AT. Accessibility under an effect-translated replay — a canvas pan with the graft on (item C14-g, user request 2026-10-02, not a plan task; record 129; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot run VoiceOver (`IX-AE`) or MetalCreator. Tree equality with a fresh window is pinned by the suite and by `METALUI_VERIFY_RETAINED=1`; what is owed is how it reads and feels.*

- [ ] **AT1.** VoiceOver on a canvas of `.equatable()` nodes under `.scaleEffect` + `.offset` (MetalCreator's graph, or `METALUI_RETAINED_DEMO=1`): pan and zoom the canvas, the VoiceOver focus rectangle follows the
  focused node and socket, stays on it after the pan settles, and reads the same labels as with retention off (`AT-A`). The owner also reads MetalCreator's warm graph pan counters: grafts above 0, redos 0, element
  requests far below 1409 (no agent touches MetalCreator). **Observed:**

## RL. Retained lifecycle and translation carries — callbacks that fire once through a graft, a reader that follows a pan (item C14-h, user request 2026-10-02, not a plan task; record 131; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot run VoiceOver (`IX-AE`), hold a real modifier key or run MetalCreator. Delivery sequences equal a retention-off window's over scripts and published trees equal a fresh window's, both pinned; what is owed is how it reads and feels on a real window. No demo strip was built: use an app with the same shape (MetalCreator's ViewportView) or any `.equatable()` panel with these scopes.*

- [ ] **RL1.** An `.equatable()` viewport with `onModifierKeysChanged` and `onAppear`/`onChange`/`.task(id:)` scopes: hold and release modifiers (Shift, Option, Command) while panning and zooming; each change is reported once, none doubled or missed, nothing re-fires `onAppear` or `initial` while the viewport pans, and the owner reads `retainedIneligibleReasons` 0 for `modifierKeys` and `lifecycle` with grafts above 0 (`RL-A`, `RL-B`). **Observed:**
- [ ] **RL2.** VoiceOver on a scrolling list of `.equatable()` rows carrying an `.onGeometryChange(.global)` observer and accessibility records: scroll and resize; the VoiceOver focus rectangle follows the focused row, the observer's value matches the real frame, and the window never flickers into a rebuild (`RL-E`, `RL-H`). **Observed:**
- [ ] **RL3.** A canvas under `.scaleEffect` + `.offset` with `.equatable()` nodes that register hitboxes inside their own effect: pan at zoom 2 and 0.8; hover and click land on the node under the pointer, and VoiceOver reads the same labels as with retention off (`RL-I`). **Observed:**

## AP. SDL application id - the desktop entry's icon and grouping (item XP-G13, user request 2026-10-21, not a plan task; record 132; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it needs a Linux desktop session. The hint is set before `SDL_Init` and an explicit option beats the single-instance id (`SDLAppIDTests`); what is owed is what the shell does with it.*

- [ ] **AP1.** On GNOME Wayland and on an X11 session, install a `.desktop` entry named after the id (`com.example.MyApp.desktop`, `Icon=` a theme name) and launch an SDL app that passes the id as `Options.applicationID` (or only to `launchingSingleInstance(id:)`): the window shows the entry's icon in the dash and
  groups under the entry, not under the executable name; on X11 `xprop WM_CLASS` names the id. With no id set the old behaviour (generic icon) holds; with `SDL_APP_ID=other.id` exported the override wins (`AP-A`, `AP-B`, `AP-C`). **Observed:**

## LZ. Lazy containers - fast scrolling, an adaptive grid's first frame, VoiceOver and resizing (item L1, user request 2026-10-02, round 2 2026-10-21, not a plan task; record 134; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot run VoiceOver (`IX-AE`), see a flash or hold a wheel. The window, the index, the anchor, the column counts and the one-frame correction are pinned by the suite (`LazyStack*Tests`, `LazyGrid*Tests`, `GridTrackSolverTests`); what is owed is how it looks and reads. Run `METALUI_LAZY_DEMO=1 swift run MetalUIDemo` (and `-c release`).*

- [ ] **LZ1.** Fast-scroll the variable-height `LazyVStack` (trackpad flick and scroll-bar drag) up and down through 10 000 rows: no row jumps, flashes or leaves a blank band, the row on top stays put while rows above it are measured, and the "on screen now" count stays near the viewport plus two rows each side (`LZ-E`, `LZ-G`, divergence 637). **Observed:**
- [ ] **LZ2.** The adaptive `LazyVGrid`'s first frame in a real window: is it visibly a single column for a frame before the real count (`LZ-L`, divergence 638)? Open the demo several times and note whether the flash is seen at all. **Observed:**
- [ ] **LZ3.** VoiceOver on the demo: it reads the realised rows and cells, reaches an off-screen row only after scrolling to it (no list position is announced, `LZ-J`), and a focused cell that scrolls out of the window does not leave a stale focus rectangle. **Observed:**
- [ ] **LZ4.** Resize the window wider and narrower while the adaptive grid is on screen: it re-flows to the new column count with no blank band and no cell drawn at a stale width longer than one frame (`LZ-L`). **Observed:**
- [ ] **LZ5.** The same demo on SDL (Linux, Windows) once `MetalUISDLDemo` carries it (carried: only `MetalUIDemo` wires it), and a wheel over a lazy stack inside a `ScrollView` on both. **Observed:**

## EX. Sample app - Jotter on macOS and SDL (item E1, user request 2026-10-21, not a plan task; record 136; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: the screen was locked and no real window was launched. The app's flows are pinned headlessly (`Examples/Jotter/Tests`); what is owed is how it looks and feels through real panels and menus.*

- [ ] **EX1.** `cd Examples/Jotter && swift run Jotter` on macOS: sidebar rows (title, date, snippet), selection, the detail's title field and editor, the stats strip, the toolbar's six items and the native File/Edit menus look right. **Observed:**
- [ ] **EX2.** The same under SDL on Linux (`swift run --traits SDL,AccessKit Jotter` or the image): the drawn menu bar and toolbar strip, the `Search notes` field, the drag preview. **Observed:**
- [ ] **EX3.** Export then Open a real JSON file through the native panels; the notes come back in order, a garbage file raises the alert and changes nothing. **Observed:**
- [ ] **EX4.** The Theme button and the system Dark mode on both platforms: sidebar fill and text follow. **Observed:**
- [ ] **EX5.** Drag a row to reorder, right-click Duplicate, Delete with the confirmation sheet (Cancel keeps it). **Observed:**
- [ ] **EX6.** New, Duplicate and Delete shortcuts with the title field focused and not (Delete's command-backspace belongs to a focused field, `EX-Q`). **Observed:**

## GB. SDL GPU gaps - anisotropy looks, Windows D3D12, the main-actor readback stall (item S11, user request 2026-10-21, not a plan task; record 137; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it needs three desktops and a real 3D viewport app. The sampler fields, viewport, scissor, write mask, `r32Float`, the blocking readback and the failure reasons are pinned headless on Metal and lavapipe; what is owed is how it looks and behaves elsewhere.*

- [ ] **GB1.** A textured ground plane at a grazing angle with `maxAnisotropy` 1 against 16 on Metal (macOS), Vulkan (Linux) and D3D12 (Windows): distant texels are visibly sharper at 16 (`GB-E`). **Observed:**
- [ ] **GB2.** On a real D3D12 device (CI compiles Windows only; the UTM VM runs the SDL GPU tests when reachable): the viewport and scissor sub-rect, a depth-only prepass (`writesColor: false`), `r32Float` sampling and `downloadSynchronously` give the same pixels and floats as Metal and lavapipe (`GB-B`...`GB-F`). **Observed:**
- [ ] **GB3.** `downloadSynchronously` for a picking readback in a real 3D viewport app: one frame hitch when it is called, no deadlock, and the pipeline-failure text (`compileGraphicsPipeline`) reads usefully for a deliberately broken shader (`GB-F`, `GB-G`). **Observed:**

## RZ. Retained zoom - a zoom that grafts, a focus reader that stays quiet (item C14-i, user request 2026-10-21, not a plan task; record 133; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot run VoiceOver (`IX-AE`), drive a real pointer or run MetalCreator. A zoom's scene, published tree, hitboxes and raster work equal a fresh frame's, pinned; what is owed is how it reads and feels on a real window. The demo's zoom strip (`METALUI_RETAINED_DEMO=1`) is the quickest subject.*

- [ ] **RZ1.** `METALUI_RETAINED_DEMO=1`: step the zoom strip's scale in and out and rotate it; nothing flickers, text and the stroked path stay sharp at each scale (no stale raster at an old scale), hover and click land on the card drawn under the pointer while the zoom moves content beneath a stationary pointer, and the strip's counters show grafts above 0 and redos 0 (`RZ-A`, `RZ-C`, `RZ-D`, `RZ-O`). **Observed:**
- [ ] **RZ2.** An app canvas under `.scaleEffect` + `.offset` with `.equatable()` nodes and VoiceOver on (MetalCreator's zoom-50-warm): zoom with the wheel; VoiceOver's focus rectangle follows the focused node at every scale and the warm frame's element requests are O(changed) (`RZ-E`). **Observed:**
- [ ] **RZ3.** A form of `.equatable()` components each declaring `@FocusState`: Tab through and click between fields; the focus ring and caret follow focus with no lag, a field focused from code takes focus on the next frame, and unfocused components are skipped (`contentRefusals` 0; `RZ-T`). **Observed:**

## GS. `@GestureState` and `phaseAnimator` (item G1, user request 2026-10-02, round 2 2026-10-21, not a plan task; record 135; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: the screen was locked for the whole item, so no real window was driven and the probe arms `G7`, `G7e` and `P5` were not re-taken. The reset paths, the stepping schedule and the work counts are pinned headlessly (`GestureStateTests`, `PhaseAnimatorTests`, `PhaseAnimatorRetainedTests`); what is owed is how it looks, how SwiftUI behaves under Reduce Motion, and the re-take. Demos: `METALUI_CANVAS_DEMO=1`'s drag chip and hold chip (the input follow-ups pad under the canvas demo) and `METALUI_LOOKS_DEMO=1`'s keyframes row (pulse and triggered bar).*

- [ ] **GS1.** Drag the chip and release: it eases home over 0.25 s (`resetTransaction`) on macOS and on SDL, with no jump at the release and none while it follows the pointer. **Observed:**
- [ ] **GS2.** Hold the press chip past 0.5 s and release early: the pressed look turns off at the maturity and again at the release, never sticks. **Observed:**
- [ ] **GS3.** Flip System Settings, Accessibility, Display, Reduce Motion, then re-run `docs/probes/swiftui-gesture-state.swift` `P1`/`P2` and watch the looks demo's pulse: record whether SwiftUI stops or snaps the cycle and what MetalUI does (it keeps stepping and animating, `GS-K`). If SwiftUI differs, the counter-ruling is one `snaps` read in `PhaseRecord` resolution. **Observed:**
- [ ] **GS4.** Start a drag on the chip and Cmd-Tab away, then return: the chip is home (key loss cancels the arena and resets the state, `GC-`, `GS-C`). **Observed:**
- [ ] **GS5.** Leave the looks demo's pulse running for a minute: one core's share while it runs, near 0 % once the window is occluded or the pulse is removed (the display link only while a step is pending, `GS-I`). **Observed:**
- [ ] **GS6.** The same drag chip and pulse on Linux with a real pointer (an SDL window). **Observed:**
- [ ] **GS7.** With an unlocked screen, re-take `swiftui-gesture-state.swift` arms `G7`, `G7e` (the claim behind divergence 645) and `P5` (the nil-animation step) byte for byte against the header's lines (`GS-O`); a line that differs re-rules 645 or the P5 pin. **Observed:**

## BS. Build-time app shaders - a real shadercross through the tool and plugin (item S12, user request 2026-10-02, not a plan task; record 138; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it needs a Windows machine and a Linux x86_64 one. The tool's plan, lookup, marker and the plugin (with a stub shadercross) are pinned headless, and the runs against a real shadercross at the pin on macOS arm64 and Linux aarch64 were byte-identical to the checked-in blobs (record 138, `BS-L`); what is owed is the other platforms.*

- [ ] **BS1.** On a machine with SDL_shadercross built at `1ff05bec573988a98ef9e0260b4da44f512b8367` (Linux x86_64 and Windows x64; macOS arm64 was run by the agent, `BS-L`; recipe in `docs/packaging.md` section 4a): `METALUI_SHADERCROSS=<path> swift package --allow-writing-to-package-directory compile-shaders --source Backends/SDL/Tests/AppShaders --out /tmp/appshaders` (a copy of the sources inside a package) writes blobs whose reflection JSON equals the checked-in one's and that open in the SDL GPU tests (`METALUI_SHADERCROSS=<path> swift test --filter anEnvGatedRunCompilesAFixture`). **Observed:**
- [ ] **BS2.** Linux aarch64 *app*: a Vulkan app on a real aarch64 Linux GPU opens the library built there, and one built without `dxil` (`--formats spv,msl,json`). The compile itself was run by the agent in the image (`BS-L`). **Observed:**
- [ ] **BS3.** A package depending on MetalUI **by URL** (not path) sees `swift package compile-shaders`; if not, `swift run --package-path .build/checkouts/MetalUI MetalUICompileShaders ...` works (`BS-B`). **Observed:**
- [ ] **BS4.** Windows: `shadercross.exe` is found on `PATH` and by `METALUI_SHADERCROSS`, its DLLs beside it load, and the tool's output matches macOS's reflection JSON. **Observed:**

## WR. Windows release build - MetalCreator's xp-2 zip (item XP-G21, 2026-10-21, not a plan task; record 139; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it needs a Windows machine with Swift 6.4.0+Asserts. The asserts snapshot on macOS is the stand-in (`WR-A`).*

- [ ] **WR1.** On Windows with the CI compiler, `swift build -c release` of the root package's `MetalUI` product and of MetalCreator's `MetalCreatorApp` finishes with no "SIL verification failed", and the xp-2 release zip's app paints a shadowed, blurred and rotated legacy element like the debug build. **Observed:**
- [ ] **WR2.** The `root-windows` job's "Release build of MetalUI" step: record its wall time from the first CI run (the lane's expectation was under 10 minutes, unmeasured). **Observed:**

## CP. Clipboard extras - PasteButton, several items, lazy export (item 6, user request 2026-10-21, not a plan task; record 142; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: these need a hosting window that becomes key (probe arm R never did from a command-line process), a person at an unlocked Mac, a second application and a clipboard manager. The behaviour is pinned headless (`PasteButtonTests`, `ClipboardItemsTests`) and on private pasteboards and SDL's C recorders; the SwiftUI side of three rulings is unprobed.*

- [ ] **CP1.** Re-take arm R of `docs/probes/swiftui-clipboard-extras.swift` where its window becomes key (unlocked screen, no `CGSSessionScreenIsLocked` line): how many pasteboard items does `copyable([a, b])` write, what does a paste destination receive from two items, does SwiftUI's `PasteButton` disable on a pasteboard holding nothing it imports, and when does an exporter run on a copy. **Observed:** (retires or rewrites divergences 456, 715's AppKit side, 716 and `CP-B`'s enablement if SwiftUI disagrees).
- [ ] **CP2.** `METALUI_CLIPBOARD_DEMO=1 swift run MetalUIDemo` beside a SwiftUI `PasteButton` on macOS, light and dark: the "Paste" look, focus ring, pressed and disabled states (divergence 717); the button is dimmed until a graph is on the clipboard and pastes both copied graphs. **Observed:**
- [ ] **CP3.** Copy the demo's two graphs and paste into a second MetalUI process (then `MetalUISDLDemo` on Linux X11, Wayland and Windows): both arrive (the pack, `CP-C`); paste into TextEdit or another application and only the first item's fallback text arrives on SDL (divergence 715). **Observed:**
- [ ] **CP4.** An external clipboard manager rewrites the clipboard while the demo window is key and idle: the button's enablement follows at the next press, becoming key or key-down (`CP-G`'s named residue); and the lazy export's closure runs at paste time on AppKit, at copy on SDL (divergence 716). **Observed:**

## DT. `drawText` in a GPU surface (round 2 item 5, 2026-10-21, not a plan task; record 141; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it needs a real window, and the screen was not unlocked for a capture. The Metal text pass reads back pixel-equal to the same `Text` at 1x and 2x (`DrawTextMetalTests`), and the SDL pass reads back equal to the same glyph records drawn directly by the scene (`SDLDrawTextTests`, macOS and the Linux image on lavapipe); what is owed is how it looks and how it behaves live. No demo section was added (the existing surface demo is not one of the fourteen images and gained nothing).*

- [ ] **DT1.** macOS: a `drawText` label beside the same `Text` overlay, at 1x and 2x: the same weight, the position within a device pixel, no halo at the glyph edges. **Observed:**
- [ ] **DT2.** Linux and Windows (SDL): the same as DT1 on a real window (Windows is compiled by CI only, check SI3). **Observed:**
- [ ] **DT3.** A label over a `.continuous` surface: no flicker and no one-frame lag against the app's own drawing while the app animates under it. **Observed:**
- [ ] **DT4.** Resize the window while a label is up: the label stays crisp (the target is recreated and redrawn at the new size) and never shows a stale or stretched frame. **Observed:**

## BG. Presentation extras - `presentationBackground`, `windowBackgroundDragBehavior`, `PointerStyle.shape` (round 2 item 7, user request 2026-10-21, not a plan task; record 144; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: the screen was locked at the design session and no window was captured. Everything here is pinned as values, work and recorded platform calls (`PresentationBackgroundTests`, `WindowBackgroundDragTests`, `ShapeCursorTests`, `AppKitWindowDragTests`, `SDLChromeTests`); the SwiftUI D arms of `swiftui-presentation-extras.swift` rest on a locked-screen recording.*

- [ ] **BG1.** `METALUI_MENUS_DEMO=1 swift run MetalUIDemo`, open the popover with the gradient fill, light and dark: the gradient fills the whole rounded panel, the 1-pt border is kept, the shadow shows under it; then a `Material` panel (divergence-free ruling `BG-P`: a real backdrop blur, **no drop shadow**) and a translucent colour. Compare with a SwiftUI `.popover` + `presentationBackground` side by side (SwiftUI's panel is glass). **Observed:**
- [ ] **BG2.** `METALUI_CHROME_DEMO=1`, Linux X11, Wayland and Windows (SDL): switch `Background drag` on; a press-drag on the empty content moves the window, a press on a button, text field or scroller does not, hover and pointer-style regions inside the background lose their pointer events (divergence 737), and the window does not move while maximised. **Observed:**
- [ ] **BG3.** The same demo on macOS: `Background drag` on moves the window by the empty background through `performDrag` (not `isMovableByWindowBackground`), a double click on the background does nothing, a press on a control does not drag, the title band keeps its own drag and double-click zoom. **Observed:**
- [ ] **BG4.** In a real SwiftUI `App` with `.windowBackgroundDragBehavior(.enabled)`: does a press-drag that starts on a `Button` or a `TextField` move the window (`BG-G`'s unprobed ruling: MetalUI never drags from an opaque target)? And what does `.disabled` do to the hidden title bar's band (`BG-J`)? **Observed:**
- [ ] **BG5.** The chrome demo's star-shaped pointer region (`PointerStyle.shape`, `eoFill`) at 1x and 2x on macOS, Linux and Windows: the black star with a 1-pt white outline is crisp (rasterized at the display scale), the hole of the even-odd star is transparent, the hot spot is its centre, and moving the window to a display of another scale re-sends one cursor at the new scale. SwiftUI has no such cursor on macOS (divergence 735): the look is ours. **Observed:**

## RC. Run-time HLSL compute shaders on SDL_GPU - Windows, packaging, a real desktop GPU (item XP-G25, user request 2026-10-02, not a plan task; record 151; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it has no Windows machine, no signed macOS `.app` run from Finder and no desktop GPU of MetalCreator's class. macOS Metal (MSL) and Linux lavapipe (SPIR-V) were compiled and dispatched by the agent (`SDLGPURuntimeCompile*`), and the pin's DXIL was compared byte for byte with the build tool's blobs.*

- [ ] **RC1.** A Windows x64 machine with `SDL3_shadercross.dll`, `dxcompiler.dll`, `dxil.dll` and the spirv-cross DLL beside the `.exe`: `SDLGPUShaderCompiler.selfTest(for:)` compiles to DXIL and dispatches on D3D12. Then remove `dxil.dll` and re-run: is it needed to sign the DXIL (`RC-U` measured it unneeded on macOS and Linux only)? **Observed:**
- [ ] **RC2.** The Linux tarball (`lib/` beside `bin/`) and an AppImage (`usr/lib`) find the library from their own layout with no `LD_LIBRARY_PATH` (`RC-C`, `RC-N`). **Observed:**
- [ ] **RC3.** An app's `--self-test` on a machine **without** the library prints the named `compilerUnavailable` error listing the paths tried and exits non-zero. **Observed:**
- [ ] **RC4.** A desktop GPU (NVIDIA, AMD, Intel; Vulkan and D3D12): the compile time of MetalCreator's real ~1000-line generated kernel, off the main actor (`RC-V` measured generated kernels only: about 0.4-0.6 s). **Observed:**
- [ ] **RC5.** A macOS `.app` with the four libraries in `Contents/Frameworks` launches from Finder and compiles: hardened runtime or library validation may refuse an unsigned dylib. **Observed:**

## SX. shadercross in `<exe>/lib`, Microsoft's DXC (items XP-G26 and the packaging note, user request 2026-10-02, not a plan task; record 152; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: it has no Windows machine and no packaged tarball from MetalCreator. The lookup order and the preload directory are pinned portably (`RuntimeLibraryLocatorTests`, `SDLGPURuntimeCompilerTests` 13b).*

- [ ] **SX1.** On Windows x64, shadercross at the pin built against Microsoft's DXC release (v1.9.2602: its `dxcompiler.dll` and `dxil.dll`): `SDLGPUShaderCompiler.selfTest(for:)` compiles to DXIL and dispatches on D3D12 (`SX-D`: compatibility is **unmeasured**). **Observed:**
- [ ] **SX2.** A Linux tarball whose libraries sit in `lib/` beside the executable (RUNPATH `$ORIGIN/lib`, no `bin/`/`../lib` layout) finds them as `<exe>/lib` with no `LD_LIBRARY_PATH` and `selfTest` passes; a missing library names `<exe>/lib/...` among the paths tried (`SX-B`, `SX-C`). **Observed:**

## LG. Liquid Glass - `glassEffect`, the container, the glass buttons (item LG, user request 2026-10-23, not a plan task; record 153; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: `ImageRenderer` draws no glass (probe `R`), so no test compares with SwiftUI; the real-window numbers of `swiftui-liquid-glass.swift` `W` are captures of an inactive borderless window. Everything here is pinned as MetalUI's own arithmetic against `GlassReference` (`GlassRenderTests`, `GlassReferenceTests`, `SDLGlassTests`), scene records and counted work (`GlassTests`, `GlassHarnessTests`). Run `METALUI_GLASS_DEMO=1 swift run MetalUIDemo`.*

- [ ] **LG1.** The demo's standalone glasses (regular, clear, tinted) over its striped, coloured backdrop, light and dark, beside a SwiftUI app on macOS 26 with the same shapes over the same photo and text: compare the edge lens depth, the specular rim (upper left), the blur radius (sigma 52 pt is the Material constant, unseparated by the probe) and the 1-pixel outer hairline `LG-Q` carries. The lens and rim are MetalUI's own look (divergence 825), tunable in `GlassLook` alone. **Observed:**
- [ ] **LG2.** `.buttonStyle(.glass)` and `.glassProminent` (padding, the capsule radius, the accent tint, a label that is **not** turned white, `LG-U` 7) and `Glass.regular.tint(_:)` against SwiftUI; SwiftUI's regular tint read a colour-independent grey in the capture (`LG-E`). **Observed:**
- [ ] **LG3.** The container's three circles with the spacing control: the merge threshold (`spacing > 2 × gap`) and the neck against SwiftUI's; `glassEffectUnion` as one blob regardless of distance, where SwiftUI's capture showed one circle between the two (`LG-H`, divergence 826); a non-glass sibling between two members sits **under** the blob. **Observed:**
- [ ] **LG4.** System Settings, Accessibility, Display, Reduce transparency on: glass shapes are an opaque grey with no blur (`LG-F`); SwiftUI's own fallback is unmeasured. **Observed:**
- [ ] **LG5.** The demo on SDL, a desktop GPU: Linux (Vulkan) and Windows (D3D12). Lens, rim and merge look as on macOS (lavapipe reads max delta 3 on parity frames 12 and 13, `BB-J`'s tolerance with no headroom; D3D12 is CI only). **Observed:**
- [ ] **LG6.** A press held on a `.glass` button: the tint lifts by a white wash (alpha 0.12) while the pointer is down over it and drops on release; SwiftUI scales and bounces (carried, `LG-J`, divergence 827); a bare `.glassEffect(.interactive())` on non-control content does nothing. **Observed:**

## TL. Hung SDL test helpers - SIGTERM, orphaned helpers, the run deadline (item HG, user request 2026-10-02 and MetalCreator's report 2026-10-24, not a plan task; record 154; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: a test cannot orphan its own runner. The watcher's decision, the deadline and the environment parse are pinned (`SDLTestProcessGuardTests` TL1-TL6); the end-to-end exit is `docs/probes/sdl-orphan-exit.sh` (`TL-J`).*

- [ ] **TL1.** macOS: in `Backends/SDL`, start `swift test` on a GPU test that blocks (a temporary test waiting on a semaphore), press Ctrl-C: the helper ends within a second and `pgrep -f swiftpm-testing-helper` shows none. **Observed:**
- [ ] **TL2.** The same in the Linux image (`docker run` as in `docs/testing.md`), then `docker stop` the container mid-run: no helper outlives it. **Observed:**

## WG. SDL test guard on Windows (item WG, user request 2026-10-02, not a plan task; record 158; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: the Windows half was written with no Windows machine (the UTM VM was unreachable, `WG-I`) and has never been compiled or run.*

- [ ] **WG1.** The first green Windows CI run of the `windows` job shows TL1, TL3-TL8, WG1-WG3 passed in `MetalUISDLTests` and no exit 70 (a false orphan, `WG-J`). **Observed:**
- [ ] **WG2.** In the UTM VM (or any Windows machine) run `powershell -File docs\probes\sdl-orphan-exit.ps1` and paste its output into the probe header (expect to fix its helper search to walk descendants first). **Observed:**
- [ ] **WG3.** A hung test under a short deadline shows exit 71 and the `METALUI_TEST_DEADLINE_SECONDS` message in the log (a `waitBlocking` with no partner under `METALUI_TEST_DEADLINE_SECONDS=30`). **Observed:**

## Sign-off

Name, date, machine (macOS version, display(s)), build commit:


## TP. SDL precise scroll - `isPrecise` and synthesized phases on a trackpad (item XP-G28, user request 2026-10-02 and MetalCreator's request 2026-10-24, not a plan task; record 155; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: no real trackpad or desktop session exists in the agent's environment, so every statement about what Wayland, X11 or Windows sends is a reading of SDL 3.4.16's source (`TP-A`). The classifier, the expiry and the `Window` rules are pinned with synthesized events (`SDLScrollClassifierTests`, `SDLInputAPITests` 1.16, `SDLShapedScrollWindowTests`). Run the demo `METALUI_CANVAS_DEMO=1` (its canvas prints the scroll's phases and `precise`/`lines`) on each desktop.*

- [ ] **TP1.** Wayland (GNOME and KDE), two-finger trackpad scroll: `isPrecise` true, one `.began`, `.changed` events, one zero-delta `.ended` about 150 ms after the last motion; **log the inter-event gaps** (they measure `quietInterval`, `TP-C`, an unmeasured ruling) and note any gesture split by a pause. **Observed:**
- [ ] **TP2.** X11 (XI2 smooth scrolling), the same as TP1. **Observed:**
- [ ] **TP3.** Windows precision touchpad: the same, including inertia after the fingers lift (expected: precise `.changed`, no momentum phase, divergence 846) and a fast flick (integral deltas must stay precise). **Observed:**
- [ ] **TP4.** A notched wheel on Wayland, X11 and Windows: `isPrecise` false, phase `.none`, no `.ended`. **Observed:**
- [ ] **TP5.** A hi-res wheel (Wayland `value120`, Windows free-spin): record what it reads (expected precise, divergence 845). **Observed:**
- [ ] **TP6.** macOS under the SDL trait (a trackpad and a wheel through `SDLPlatform`): same readings as TP1 and TP4; AppKit's own values are unchanged. **Observed:**
- [ ] **TP7.** A notch within 150 ms after a trackpad stream (expected: the `.ended` first, then the notch as a wheel), and over 50 trackpad gestures the count whose first event was integral and read as a wheel. **Observed:**
- [ ] **TP8.** `SDLPlatform.Options(scrollPrecision: .disabled)` restores `false`/`.none` for every event, trackpad included. **Observed:**


## MA. Menu anchor under render effects - `Menu`, `Picker(.menu)`, popovers (item XP-G29, MetalCreator report 2026-10-26, not a plan task; record 156; provisional letter, in the manner of `RT`, `KF` and `IF`)

*An agent cannot: a real `NSMenu` pop-up runs AppKit's tracking loop and a real window needs an unlocked desktop. The point handed to the platform is pinned (`MenuAnchorTests`, `AppKitMenuTests`); where the pop-up appears on screen is a look. Run `METALUI_MENUS_DEMO=1 swift run MetalUIDemo` (the "Anchor check" strip: a `Menu("View")` under `.offset(x: 40, y: 20)` and a `Picker(.menu)` under `.scaleEffect(1.5, anchor: .topLeading)`, in the right half of a split).*

- [ ] **MA1.** AppKit, real window: click "View" and the Mode picker. Each pop-up opens at its label's **drawn** bottom-leading corner, not at the layout position (about 40 and 20 points up-left of it for "View"). Repeat with the window resized and a different `.offset`. Compare with a real SwiftUI `Menu` under `.offset` in a scratch app (MA-E: SwiftUI's behaviour is MetalCreator's stated expectation, not probed). **Observed:**
- [ ] **MA2.** SDL (`METALUI_MENUS_DEMO=1 swift run MetalUISDLDemo`, which draws its own menu panel), the same two controls: the drawn panel's top-leading corner is the label's drawn bottom-leading corner, clamped to the window. **Observed:**
- [ ] **MA3.** MetalCreator's real app: the `View` menu of `cubeControls` (offset by the cube layout's origin, over the GPU surface in the right pane) opens under its label at about (1000, 410) on the report's window, not at (10, 100). Also drag the cube (the offset moves each frame) and open the menu again: it follows the label. **Observed:**

## EL. Layout and outer effect moved together - the growing header over a zoom (item FS-O, record 157; provisional letter)

- [ ] **EL1.** `METALUI_RETAINED_DEMO=1 swift run MetalUIDemo`, real window, the strip "Growing header over a zoom": press "+4 and zoom" repeatedly. The ten cards move down and grow with no jump or flash, `translated` and `grafted` rise by about ten a press, `redos` stays 0 and `refused` stays "none". With "Replay" off the same presses build every card and the picture is identical. **Observed:**

## HX. Run-time compile without the `SDL` trait - `MetalUIShaderRuntime` (item XP-G27, record 160; provisional letter)

*An agent cannot: a hardened-runtime signed `.app`, a Windows desktop and a Linux machine without SDL3 are not in the agent's environment. The macOS default-build arm is measured (`HX-B`, `HX-I`).*

- [ ] **HX1.** A signed `.app` with the hardened runtime and library validation, built without the `SDL` trait, shipping the five dylibs of `docs/packaging.md` 4b in `Contents/Frameworks`: `RuntimeShaderCompiler.selfTest()` loads and compiles (or note which signing step it needs). **Observed:**
- [ ] **HX2.** Windows, default build: `SDL3.dll` beside `SDL3_shadercross.dll` is loaded by `LoadLibraryW` after `SetDllDirectoryW`, `GetModuleHandleW(L"SDL3.dll")` is the module shadercross bound, and a broken kernel's diagnostics arrive. **Observed:**
- [ ] **HX3.** Linux tarball with no system libSDL3: `libSDL3.so.0` beside shadercross is preloaded `RTLD_LOCAL`, `dlsym(handle, "SDL_GetError")` finds shadercross's instance, a compile succeeds. **Observed:**

## BT. App shaders on `swift build` - `CompileShadersOnBuild` (item BS-D, record 161; provisional letter)

*An agent cannot: a Windows machine and a URL dependency are not in the agent's environment.*

- [ ] **BT1.** A Windows consumer build applying the plugin, both arms (shadercross on `PATH` spelled `Path`, and none with matching checked-in blobs): the PATH spelling, DLLs, CRLF (`eol=lf`) and the `.resources` layout.
- [ ] **BT2.** A dependency on MetalUI **by URL** applying the plugin builds and finds the bundle.
- [ ] **BT3.** A shipped macOS `.app` finds `MetalUIAppShaders` in its resource bundle through `locate(resourceBundle: .module)`.
- [ ] **BT4.** (record 162, XP-G32) On Windows and Linux, a header-only edit (a `.hlsli` under `Shaders/`) reruns the build command: with shadercross it recompiles, without it the copy path refuses naming the changed `INCLUDES.sha256` entry; and `-I` finds a nested include under the host's path spelling. **Observed:**

## VD. SDL desktop video and dialog filter names (items XP-G33, XP-G34, record 163; provisional letter)

*An agent cannot: a real Wayland compositor, a hardware-GL X server and a GTK portal are not in the agent's environment (only Xvfb was measured, `VD-C`).*

- [ ] **VD1.** A Linux tarball or AppImage bundling the image's `libSDL3.so.0` opens a window and draws on a real X11 desktop with `SDL_VIDEO_DRIVER` unset. **Observed:**
- [ ] **VD2.** The same package opens a window on a real Wayland session (libdecor decorations, resize, close) with `SDL_VIDEO_DRIVER` unset. **Observed:**
- [ ] **VD3.** An open and a save dialog on Linux (GTK portal, and zenity if that is the fallback) with a typed filter: the label reads `JSON (*.json)` or `MetalCreator graph (*.mcgraph;*.mcg)`, never a raw identifier, and a type with no description reads `*.mcgraph`. **Observed:**

## WA. Window and application activation - `Window.makeKeyAndOrderFront()`, `App.activate()` (item MF-activate, MetalFlow notification click; decisions `docs/superpowers/2026-10-30-window-activation-decisions.md`; provisional letter)

*An agent cannot: which window is in front, key, or de-miniaturised is a look at the window server; the headless platform only counts the call.*

- [ ] **WA1.** With another application frontmost, trigger a response that calls `app.activate()` then `window.makeKeyAndOrderFront()` (a notification click, or a menu item from a timer-less button that fires after you switch away, as the demo or MetalFlow does). The MetalUI window comes to the front, is key (its title bar is active, typing reaches it), and the other application goes behind. **Observed:**
- [ ] **WA2.** Minimise the window to the Dock, then trigger the same call: the window de-miniaturises and comes forward, key. **Observed:**
- [ ] **WA3.** With two MetalUI windows, call `makeKeyAndOrderFront()` on the rear one: it comes in front of the other and becomes key. **Observed:**
- [ ] **WA4.** (Linux/Windows, SDL) The same call raises the window and restores a minimised one; the window manager may only flash the taskbar entry when it denies focus stealing. **Observed:**

## FO. Folder importer - `.fileImporter(…allowedContentTypes: [.folder])` (MetalFlow "Add repo"; ruling `SV-AM`, record 170; provisional letter)

*An agent cannot: `NSOpenPanel` does not initialise under a locked screen, and SDL's folder dialog needs a desktop portal; only the configuration (`openPanelConfiguration`, `dialogMode`) and the harness flow were measured.*

*Run:* macOS `METALUI_SERVICES_DEMO=1 swift run MetalUIDemo`; Linux/Windows the SDL demo, from `Backends/SDL`: `METALUI_SERVICES_DEMO=1 swift run $(python3 scripts/fetch-accesskit.py --print-flags) MetalUISDLDemo` (run `python3 scripts/fetch-accesskit.py` once first). The Dialogs section has **Import folder…** (`[.folder]`) and **Import folder or JSON…** (`[.folder, .json]`); the outcome line reads "Imported folder [name]" or "Imported [name]" on success.

- [ ] **FO1.** macOS (click **Import folder…** in the Services demo): a `.fileImporter` over `[.folder]` opens a sheet in which ordinary folders are enabled and files greyed out; choosing a git repository folder (and pressing Open while inside it) completes with that folder's URL. **Observed:**
- [ ] **FO2.** macOS (click **Import folder or JSON…**): over `[.folder, .json]` both a folder and a `.json` file can be chosen. **Observed:**
- [ ] **FO3.** Linux (GTK portal or zenity) and Windows (SDL demo; **Import folder…**, then **Import folder or JSON…**): over `[.folder]` the platform's folder picker opens and returns the folder; over `[.folder, .json]` the file dialog opens (files only, divergence 209). **Observed:**

## BY. Button, toggle and picker styles - custom styles, `.borderedProminent`, `.link`, `.switch`, `.button` (round 3 item R3-1; decisions `docs/superpowers/2026-10-31-styles-decisions.md`, record 174; provisional letter)

*An agent cannot: every look here is MetalUI's (SwiftUI's chrome for these styles was not probed and the offscreen capture draws no text), and a pressed look, a knob and a focus ring are looks. Run `METALUI_CONTROLS_DEMO=1 swift run MetalUIDemo` (or a scratch window) with the styles below.*

- [ ] **BY1.** `Button("Save") {}.buttonStyle(.borderedProminent)`: an accent-filled rounded rectangle at the bordered button's size, the label white; it dims under the 12 % wash while pressed and returns on release, and it greys (separator colour) when the window is not key. **Observed:**
- [ ] **BY2.** `Button("Docs") {}.buttonStyle(.link)`: the label alone in the accent colour; it fades to 60 % while pressed. Hovering shows no pointing-hand cursor (carried). **Observed:**
- [ ] **BY3.** A custom `ButtonStyle` whose body is `configuration.label.padding(10).background(configuration.isPressed ? .gray : .accent)`: it fills grey exactly while the mouse is down and over the button, goes back to accent when dragged out, grey again when dragged back in, and the action runs once on release inside only. Tab focuses it (a 2-point ring around the padded body) and Space runs the action. **Observed:**
- [ ] **BY4.** A `PrimitiveButtonStyle` using `configuration.label.onClick { configuration.trigger() }` runs the action on a click; one that never calls `trigger()` does nothing on a click. With VoiceOver, the primitive-styled button is reachable and VoiceOver's press runs the action (BY-C's documented limit: only if the body declares a clickable element). **Observed:**
- [ ] **BY5.** `.toggleStyle(.switch)`: a 38x22 capsule, accent when on and a neutral grey with a border when off, a white knob at the left (off) or right (on) that slides between the ends on a fixed spring (`SR-D`, SR2; divergence 886: SwiftUI's track is 54x24); the label follows. A click, Space and VoiceOver's press each flip it. **Observed:**
- [ ] **BY6.** `.toggleStyle(.button)`: a bordered button that fills with the accent colour and a white label while on, bordered grey off; no pressed look. **Observed:**
- [ ] **BY7.** `.pickerStyle(.inline)` looks like the radio-group column. **Observed:**
- [ ] **BY8.** `.buttonStyle(_:)` / `.toggleStyle(_:)` written on a `Column`/`Row` reach every control inside; a nearer style on one control wins. **Observed:**

## MG. Matched geometry and custom transitions - the looks of the morph (item R3-2; rulings `MG-A`…`MG-G`, record 175; provisional letter)

*An agent cannot: the headless suite pins the rectangles frame by frame; whether the motion reads as a morph, and how a stretched glyph or a rounded corner looks mid-flight, is a look. Run an app with the swap below.*

- [ ] **MG1.** A card `A` (a rounded accent rectangle with a label) in the top-left and a larger card `B` in the bottom-right, one `if selected { B } else { A }` with `.matchedGeometryEffect(id: "card", in: ns)` on both, toggled by a button inside `withAnimation(.easeInOut(duration: 0.4))`: the new card grows out of the old one's frame and settles, with no jump on the first or the last frame; since record 207 the old card fades out while it travels the same way and the new card fades in during the flight (see XF6). **Observed:**
- [ ] **MG2.** The same with a label wider in `B` than in `A`: the label is stretched on the way (divergence 896) and snaps to its natural proportions when the flight lands, with no visible pop at the landing. If the stretch reads badly, record how. **Observed:**
- [ ] **MG3.** Toggle again mid-flight: the view turns round from where it was drawn, with no jump. **Observed:**
- [ ] **MG4.** Click the flying card early in the flight: the click lands on the card's final frame, not where it is drawn (divergence 895). Record whether this is noticeable. **Observed:**
- [ ] **MG5.** A custom `Transition` (scale 0.5 and fade) on an `if`: it grows in and shrinks out about its centre, reads as the built-in `.scale` combined with `.opacity`. **Observed:**
- [ ] **MG6.** With Reduce Motion on in System Settings, the custom transition is a plain fade and the matched swap still flies, the leaver moving and fading as in MG1 (Reduce Motion is not applied to the flight or the leaver's move: unprobed). **Observed:**
## DX. Dialog extras - `.fileDialogConfirmationLabel`/`.fileDialogMessage` and non-`Text` alert buttons (round-3 item R3-6; ruling `SV-AO`, record 179; provisional letter)

*An agent cannot: `NSOpenPanel` does not initialise under a locked screen, and SDL's dialogs need a desktop portal; only the seam (`PlatformFileDialog.prompt`/`message`, `AppKitWindow.panelTexts`, `SDLWindow.dialogLabels`) and the harness flow were measured.*

*Run:* macOS `METALUI_SERVICES_DEMO=1 swift run MetalUIDemo`; Linux/Windows the SDL demo as in group FO. The **Import folder…** button now carries `.fileDialogConfirmationLabel("Use folder")` and `.fileDialogMessage("Pick the repository folder to add.")`; **Import folder or JSON…** carries neither (the control).

- [ ] **DX1.** macOS (click **Import folder…**): the sheet's confirming button reads "Use folder" (not "Open") and the line "Pick the repository folder to add." shows in the panel above the file list; **Import folder or JSON…** still reads "Open" with no message. **Observed:**
- [ ] **DX2.** macOS (click **Export…**): the exporter's confirming button still reads "Export" (no label written above it). **Observed:**
- [ ] **DX3.** Linux (GTK portal or zenity) and Windows (SDL demo, **Import folder…**): the dialog's title bar reads "Pick the repository folder to add." (divergence 935), and the accept button reads "Use folder" where the desktop's dialog honours SDL's accept label (it may not; note which). **Observed:**
## GE. Gesture composition - long press then drag, flick velocity (item R3-5, record 178; decisions `docs/superpowers/2026-10-31-gesture-composition-decisions.md`; provisional letter)

*An agent cannot: the headless suite stamps events itself; real pointer timing, the feel of a flick and a long-press-then-drag on a trackpad are looks.*

- [ ] **GE1.** An element with `LongPressGesture(minimumDuration: 0.5).sequenced(before: DragGesture())`: hold 0.6 s without moving, then drag: it follows from where the pointer was at the first move after the hold (no jump), and a release before 0.5 s does nothing. **Observed:**
- [ ] **GE2.** Drag an element and release it mid-flick: `value.predictedEndLocation` lands where a quarter second more of that motion would (a ball thrown to it looks natural); a drag that stops before release predicts about its own end. **Observed:**
- [ ] **GE3.** On Linux/Windows (SDL) the same flick predicts a comparable distance for the same hand speed (SDL event times are seconds from `mui_now`). **Observed:**
## SP. Scroll extras and `@Bindable` - pinned section headers, `scrollPosition(id:)`, an animated `scrollTo` (item R3-4, round-3 batch; decisions `docs/superpowers/2026-10-31-scroll-position-decisions.md`, record 177; provisional letter)

Run `METALUI_LAZY_DEMO=1 swift run MetalUIDemo` and use the fifth section (bottom row): 40 sections of 100 rows under a header, the title row naming the topmost row, three buttons and a header-title field.

- [ ] **SP1.** Scroll the section with the trackpad or wheel: the current section's header stays at the top of the scroller while its rows pass under it (the header is painted above them and a click on it is not taken by a row), and when the section ends its header leaves with it - the next header slides in over it, it is not pushed up. **Observed:**
- [ ] **SP2.** The title row shows `top row N` and follows the scroll: N is the first row reaching the top edge (a half-visible row counts), changing as rows pass and not flickering at rest; the demo stays smooth through a fast flick over thousands of rows. **Observed:**
- [ ] **SP3.** Press **Row 2500**, **Row 120** and **Row 0**: the list glides to the row (about 0.4 s, eased) rather than jumping, ends with the row at the top, and the title row then reads the same number; a wheel during the glide stops it where it is. **Observed:**
- [ ] **SP4.** Type in **Header title**: every visible header (and the pinned one) renames at once - the `@Bindable` text binding writes the observable and the frame redraws. **Observed:**
- [ ] **SP5.** Resize the window while a header is pinned: the header stays at the top edge with no gap or flash, and no row beneath it shows through. **Observed:**
- [ ] **SP6.** On Linux or Windows (the SDL demo with `METALUI_LAZY_DEMO=1`): SP1-SP4 look the same. **Observed:**

## PG. Path operations - `trim` animation, uneven corners, trimmed and stroked outlines (round 3 item R3-8; decisions `docs/superpowers/2026-10-31-path-ops-decisions.md`, record 181; provisional letter)

*An agent cannot: motion, the look of a growing stroke and the look of an uneven corner are looks, and the offscreen capture is blind to animation. Run a scratch window (or add the views to `METALUI_CANVAS_DEMO=1`) with the views below.*

- [ ] **PG1.** `Circle().trim(from: 0, to: progress).stroke(.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))` with a button that does `withAnimation(.linear(duration: 2)) { progress = 1 }` (and back to 0): the ring is drawn clockwise from the rightmost point (3 o'clock), growing smoothly to a full circle in two seconds with no jump at either end, and shrinking back the same way. **Observed:**
- [ ] **PG2.** The same ring with `.easeInOut` and a second tap mid-flight: it reverses from where it is, without a jump. **Observed:**
- [ ] **PG3.** `RoundedRectangle(cornerRadius: 16).trim(from: 0, to: p)` stroked, animated: the stroke starts at the midpoint of the right edge and runs down, round the bottom, up the left, along the top and back. `Rectangle().trim` starts at the top-left corner running right. **Observed:**
- [ ] **PG4.** `trim(from: s, to: s + 0.25)` animated with `s` from 0 to 0.75: a quarter-length dash chases round the ring (it does not wrap past the end; at `s` > 0.75 it shortens). **Observed:**
- [ ] **PG5.** `UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 10, bottomTrailingRadius: 20, topTrailingRadius: 0)` filled, 120x80: the top-left corner is the largest quarter circle, the top-right is square. `.strokeBorder(.red, lineWidth: 3)` hugs the same corners with no gap. As a `.clipShape(...)` over an image it clips the same. **Observed:**
- [ ] **PG6.** `UnevenRoundedRectangle(topLeadingRadius: 45)` in a 100x60 frame, filled and stroked: the top-left corner is one big arc, 45 points, not shrunk to 30 as a plain rounded rectangle would. **Observed:**
- [ ] **PG7.** `path.strokedPath(StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)).fill(.accent)` on a zig-zag looks like `path.stroke(.accent, style: ...)` of the same style, joins and caps included; filled with a gradient it fills the band. **Observed:**
- [ ] **PG8.** A dashed `RoundedRectangle(cornerRadius: 12).stroke(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))`: the pattern begins at the midpoint of the right edge (not at a corner). **Observed:**

## WI. The X11 window icon (item XP-G37, record 183; decisions `docs/superpowers/2026-11-01-x11-window-icon-decisions.md`; provisional letter)

*An agent cannot: a real desktop shell choosing among the sizes, and Wayland. The `_NET_WM_ICON` contents are checked by CI under Xvfb (`IconCheck`, `WI-E`). Read the property raw: `xprop -f _NET_WM_ICON 32c -id <win> _NET_WM_ICON` (xprop's default printer is silent for a 256 px icon, `WI-A`).*

- [ ] **WI1.** On GNOME on Xorg, an app with `app.icon = [16, 32, 256 px bitmaps of one picture]`: alt-tab and the dock show the picture sharp (the 256 px record, not a scaled-up 16 px one); `xprop -f _NET_WM_ICON 32c -id <win> _NET_WM_ICON | head -c 100` starts `16, 16,` and holds `32, 32,` and `256, 256,` further on. **Observed:**
- [ ] **WI2.** The same with a single 256x256 bitmap (MetalCreator): the icon shows in alt-tab and the dock. **Observed:**
- [ ] **WI3.** On GNOME on Wayland (`SDL_VIDEO_DRIVER=wayland`), the same three-size app: the window shows the icon (SDL's `xdg-toplevel-icon-v1` path, untouched by `WI-B`; unverified before this check). **Observed:**
## SS. Shape styles and the tint - what `.tint(_:)` looks like on every control (round 3 item R3-9; decisions `docs/superpowers/2026-11-01-shape-styles-decisions.md`, record 185; provisional letter)

*An agent cannot: a tinted control's look, the key-to-inactive change and a material or gradient stroke are looks. Run a scratch window (or add the views to `METALUI_CONTROLS_DEMO=1`) with the views below, in a light and a dark window.*

- [ ] **SS1.** `VStack { Button("Go") {}.buttonStyle(.borderedProminent); Toggle("T", isOn: $on).toggleStyle(.switch); Toggle("T", isOn: $on).toggleStyle(.checkbox); Slider(value: $v); ProgressView(value: 0.6) }.tint(.green)`: the prominent button fills green with a white label, the switch and checkbox are green when on, the slider's filled track and the progress bar are green, and nothing is the blue accent. **Observed:**
- [ ] **SS2.** A `ProgressView(value: 0.6)` styled as a ring and an indeterminate spinner/bar under `.tint(.orange)`: the ring's arc and the sweeping bar are orange. **Observed:**
- [ ] **SS3.** A radio `Picker` and a `List(selection:)` under `.tint(.purple)`: the selected radio dot and the selected row are purple. A focused control's ring is purple. **Observed:**
- [ ] **SS4.** Click into another window: the tinted controls turn to the separator grey (`.inactive`), not the tint, and return when the window is key again. **Observed:**
- [ ] **SS5.** Nested tints: `.tint(.red)` outside, a `Slider` with `.tint(.blue)` inside, a second `Slider` with `.tint(nil)`: blue, then the theme accent. **Observed:**
- [ ] **SS6.** `Rectangle().fill(.tint)`, `Text("x").foregroundStyle(.tint)` and a link run under `.tint(.pink)` are pink; `Rectangle().fill(Color.accent)` stays the theme blue. **Observed:**
- [ ] **SS7.** `Rectangle().fill(AnyShapeStyle(LinearGradient(...)))`, a stroked and a `strokeBorder` gradient, and a `Material` fill over a busy backdrop look like their concrete spellings (a material stroke is the flat tint, divergence 975). **Observed:**
- [ ] **SS8.** Open a menu and an alert under `.tint(.green)` on the window: their highlight and default button stay the theme blue (divergence 977). **Observed:**


## GL. Glyph atlas reclaim - a zoom sweep keeps its text (item MF-atlas, MetalFlow; rulings `GL-A`…`GL-J`, record 184; provisional letter)

*An agent cannot: only a real window shows text that is wrong or missing after the atlas has been rebuilt, grown and re-uploaded on the GPU. Use MetalFlow (or a scratch window whose `Text` is `.font(size: 14 * zoom)` with a zoom slider or +/- keys in 1% steps), on a Retina display (scale 2).*

- [ ] **GL1.** Sweep the zoom from 25% to 150% and back, in 1% steps and then quickly (hold the key), twice over: every node card keeps its text at every step, and the readout (`150%`) is always whole, never `15 %`. No card goes blank at any size. **Observed:**
- [ ] **GL2.** While sweeping, no flicker of wrong glyphs (a letter replaced by another) or of blank text between steps; a frame in which the atlas is rebuilt may take a few milliseconds longer but shows complete text. **Observed:**
- [ ] **GL3.** Drag a node (a retained, equatable card) immediately after a long sweep: its text is intact and moves with the card. Repeat after switching the zoom to a size never used. **Observed:**
- [ ] **GL4.** Remove a node with a transition while the atlas is being rebuilt (sweep, delete): the card either fades out or disappears; it never shows another card's text. **Observed:**
- [ ] **GL5.** Leave the window sweeping for a minute: memory (Activity Monitor) does not climb past about 25 MB above its start (a 4096 x 4096 atlas is 16 MB), and the window stays responsive. **Observed:**
- [ ] **GL6.** On Linux or Windows (the SDL demo with a zoom sweep): GL1-GL3 look the same. **Observed:**

## TM. Text dash patterns and view-level text modifiers - how a dashed line and an inherited modifier look (round 3 item R3-10 part 1; decisions `docs/superpowers/2026-11-01-text-view-modifiers-decisions.md`, record 186; provisional letter)

*An agent cannot: the look of a dashed line at real sizes and the feel of an inherited modifier are looks. Run a scratch window (or add the views below to `METALUI_RICH_TEXT_DEMO=1`), on macOS at scale 2 and on a Linux or Windows SDL window. Compare against the same views in a SwiftUI app side by side where you can.*

- [ ] **TM1.** `VStack(alignment: .leading) { Text("Solid").underline(); Text("Dot").underline(pattern: .dot); Text("Dash").underline(pattern: .dash); Text("DashDot").underline(pattern: .dashDot); Text("DashDotDot").underline(pattern: .dashDotDot) }.font(.system(size: 28))`: five distinct lines; the dash is long with short gaps, the dot is square dots as long as the line is thick times three, the mixed ones repeat dash-dot and dash-dot-dot; each cycle starts at the left edge of the line. **Observed:**
- [ ] **TM2.** The same five with `strikethrough` in a 13 pt font: the dashes read as dashes (not a dotted blur) at scale 1 and 2; the line stays crisp. **Observed:**
- [ ] **TM3.** A long `Text` wrapped over three lines with `.underline(pattern: .dash)`: every line starts with a full dash at its left edge (a centred paragraph: at its own left edge, not the box's). **Observed:**
- [ ] **TM4.** `Text("plain ") + Text("dashed").underline(pattern: .dash)` (a deprecation warning is expected): the first dash under "dashed" is cut short where it joins the line's cycle, then the dashes continue evenly. Two neighbouring runs with the same pattern in different colours show one even rhythm across the colour change. **Observed:**
- [ ] **TM5.** `VStack { Text("A"); Text("B").kerning(0) ; Button("C") {} }.kerning(6).underline(pattern: .dot).bold()`: A, B and the button label are spaced and dotted; bold only where the font has no weight of its own. `Text("D").kerning(1)` inside is spaced by 1 (the Text's own wins). **Observed:**
- [ ] **TM6.** Under `.font(.system(size: 13, weight: .light))` and `.bold()` the text stays light; under `.fontWeight(.light)` and an inner `.bold()` it stays light (SwiftUI's order-independent result). **Observed:**
- [ ] **TM7.** Change an ancestor's `.kerning` with a slider while a retained card (`.equatable()`) holds the text: the card's text re-spaces on every step with no stale frame. **Observed:**
- [ ] **TM8.** On Linux or Windows, TM1-TM3 look the same as on macOS. **Observed:**


## SD. Segmented picker selected fill in dark (record 187; rulings `SD-A`, `SD-B`; decisions `docs/superpowers/2026-11-01-segmented-dark-decisions.md`; provisional letter)

*An agent cannot: window capture was denied in the authoring session, so the native look is unsampled (`SD-A`).*

- [ ] **SD1.** In the dark appearance, a segmented `Picker` (`METALUI_CONTROLS_DEMO=1 swift run MetalUIDemo`) shows its selected segment as a visibly *lighter* pill than the track, the unselected segments flush with the track, next to a SwiftUI/AppKit segmented control in the same appearance (lighter-pill-on-darker-track, as AppKit draws it). In light it is a white pill on the grey track, as before. **Observed:**
- [ ] **SD2.** (`SD-C`, record 260) A selected segment of a segmented `Picker` has a faint 1-pixel outline in light and dark, next to a SwiftUI/AppKit segmented control (which draws a hairline and a soft shadow: MetalUI draws only the hairline). In a theme whose page equals `.surface` (Solarized Light: base3 page and surface, base2 track) the pill is still readable as selected. Unselected segments have no outline. **Observed:**

## PH. Pointer extras - one-way resize cursors and a hidden pointer (round 3 item R3-10 part 2; decisions `docs/superpowers/2026-11-01-pointer-extras-decisions.md`, record 188; provisional letter)

*An agent cannot: only a person at a real pointer sees which cursor is drawn and whether it disappears. Use a scratch window with a column of boxes, one per style: `.pointerStyle(.columnResize(directions: .leading))`, `.trailing`, `.all`, `.rowResize(directions: .up)`, `.down`, and `.pointerVisibility(.hidden)`; on macOS 15 or later, then macOS 14 if available, then Linux and Windows.*

- [ ] **PH1.** macOS 15+: over the `.leading` box the cursor is the column-resize cursor with an arrow to the left only; `.trailing` right only; `.all` both. `.up`/`.down` the same for rows. **Observed:**
- [ ] **PH2.** An empty direction set (`columnResize(directions: [])`) shows the ordinary arrow. **Observed:**
- [ ] **PH3.** Over the `.pointerVisibility(.hidden)` box the pointer disappears; moving out of the box shows it again at once; moving the pointer out of the window while hidden and back in over the box hides it again. It must never stay invisible after leaving the window or switching apps with cmd-tab. Crossing from the box into the title bar shows the system arrow (the transparent cursor is the host view's own, `PH-G`). **Observed:**
- [ ] **PH4.** An inner `.visible` box inside a `.hidden` one shows the pointer; an inner `.automatic` one hides it; with `.pointerStyle(.link)` on the same box the hand shows as soon as the pointer is made visible again. **Observed:**
- [ ] **PH5.** While hidden, drag from the hidden box out of the window and release outside: the pointer is visible again after the release (and stayed hidden during the drag if the box has a drag gesture). **Observed:**
- [ ] **PH6.** Linux and Windows (SDL): `.leading`/`.trailing` show the west/east edge-resize cursor, `.up`/`.down` the north/south one (SDL has no one-arrow divider cursor; the two-arrow forms for `.all`); `.hidden` hides the pointer over the box and `SDL_ShowCursor` brings it back on leaving the box. **Observed:**
- [ ] **PH7.** macOS 14 (if available): the one-way forms show the left/right/up/down resize cursors, the two-way forms the left-right and up-down ones. **Observed:**


## LB. `labelsHidden()` - hidden control labels take no space (round 3, MetalFlow request; ruling `LB-A`, record 189; decisions `docs/superpowers/2026-11-01-labels-hidden-decisions.md`; provisional letter)

*An agent cannot: alignment against a caption above is a look, and VoiceOver's reading of a hidden label needs the real screen reader. Run a scratch window with the views below (or MetalFlow's inspector).*

- [ ] **LB1.** `VStack(alignment: .leading) { Text("Caption"); Picker("", selection: $v) { ... }.pickerStyle(.menu).labelsHidden() }`: the pop-up button's left edge lines up with the caption's, with no 8-point indent; the same picker without `.labelsHidden()` is indented by 8. **Observed:**
- [ ] **LB2.** The same for `.segmented` and `.radioGroup` pickers, a `Toggle("T", isOn:)` (checkbox and `.switch`), a `Stepper("S", value:)`, a `ColorPicker("C", selection:)` and a `ProgressView("P", value: 0.5)`: each control's own view starts at the caption's left edge; the label's text is not drawn anywhere. **Observed:**
- [ ] **LB3.** With VoiceOver on, focus each hidden-label control from LB1/LB2: it reads its title ("Title, pop-up button", "T, checkbox"). **Observed:**
- [ ] **LB4.** An ancestor flips `.labelsHidden()` from a button while the views are on screen (inside an `.equatable()` card): the labels disappear and return at once, the controls move to and from the leading edge. **Observed:**

## AE. App-shell extras - subtitle, a disabled close button, plain-text titles (round 3 item R3-10 part 3; decisions `docs/superpowers/2026-11-01-app-shell-extras-decisions.md`, record 190; provisional letter)

*An agent cannot: the look of a title bar's subtitle and of a greyed close button is a look, and SDL's behaviour needs a real Linux or Windows window.*

- [ ] **AE1.** macOS: a window whose content has `.navigationTitle("Doc").navigationSubtitle("3 items")` shows "Doc" with "3 items" beneath it in the title bar; changing the subtitle in state follows; removing the modifier clears the line. **Observed:**
- [ ] **AE2.** macOS: `.navigationTitle(Text("**Bold** title").bold())` and `.navigationTitle("**Bold** title")` both show `Bold title` (no asterisks, no bold). **Observed:**
- [ ] **AE3.** macOS: `.windowDismissBehavior(.disabled)` greys the red close button, ⌘W and File > Close do nothing, and the window still closes on ⌘Q; removing the modifier restores the button. **Observed:**
- [ ] **AE4.** Linux or Windows (SDL): a window with `.windowDismissBehavior(.disabled)` ignores the system title bar's close button (it stays drawn, divergence 1036), the drawn buttons under `.hiddenTitleBar` close nothing, and a quit still closes it; `.navigationSubtitle` shows nothing (divergence 1035). **Observed:**

## LD. Right-to-left layout direction - mirrored layout (round 3 item R3-10 item 4; ruling `LD-A`, record 191; decisions `docs/superpowers/2026-11-01-layout-direction-decisions.md`; provisional letter)

*An agent cannot: only a person sees whether a mirrored window looks right, feels natural under a trackpad and reads right to VoiceOver. Use the right-to-left section of `METALUI_LOOKS_DEMO=1 swift run MetalUIDemo` (a card with a toolbar-like `HStack`, a `.leading` frame, padded text, an offset badge, a scaled and a rotated chip, a multiline `Text` and a horizontal scroller), beside the same card left-to-right.*

- [ ] **LD1.** The right-to-left card is the left-to-right card reflected about its vertical axis: the `HStack` runs right to left, the `.leading` frame and the leading padding sit on the right, the offset badge moves the other way, the scaled chip grows from its right edge, the rotated chip tilts the other way, and glyphs themselves are not mirrored (Latin text still reads left to right; a two-line `Text` aligns `.leading` on the right). **Observed:**
- [ ] **LD2.** The horizontal scroller opens at its right edge. On a trackpad, swiping to the right (fingers moving right) pulls the content rightwards and shows what lies to the left; swiping left from the opening position does nothing. It feels the same as a left-to-right scroller with its directions swapped, and the fading indicator starts at the right end and travels left. **Observed:**
- [ ] **LD3.** In the right-to-left card, click and hover the offset badge and the scaled and rotated chips: the hover highlight and the click land exactly where the chip is drawn, not at its left-to-right place. **Observed:**
- [ ] **LD4.** With VoiceOver on, move through the right-to-left card: the cursor outlines (VO focus rectangles) sit on the mirrored views, and the reading order is the tree order (unchanged by mirroring; carried, `LD-H`). **Observed:**
- [ ] **LD5.** Linux and Windows (SDL): the same card mirrors identically (LD1) and the scroller's wheel/precise-scroll direction matches LD2. **Observed:**

## DE. `DropDelegate` - validate, proposals and the operation badge (round 3 item R3-10 item 5; decisions `docs/superpowers/2026-11-01-drop-delegate-decisions.md`, record 192; provisional letter)

*An agent cannot: the cursor badge, Finder's reaction to a move and a real drag from another app are looks and system behaviour. Use the demo (`METALUI_DND_DEMO=1 swift run MetalUIDemo`), whose "Delegate" chips are `.copy`, `.move` and `.forbidden` `onDrop(of:delegate:)` destinations.*

- [ ] **DE1.** Drag a file from Finder over the `.copy` chip (cursor shows the green plus, the chip reacts, a drop logs the file), over the `.move` chip (no plus; after the drop Finder may move the original, check the file is where you expect) and over the `.forbidden` chip (the not-allowed cursor, a release does nothing and the chip's exit is logged). **Observed:**
- [ ] **DE2.** Drag selected text from TextEdit onto the `.move` chip: the text arrives, TextEdit removes the selection (a move) or keeps it as the platform decides. **Observed:**
- [ ] **DE3.** Start a MetalUI drag, take it out of the window (it becomes a system drag), bring it back onto the `.move` chip and release: the delegate is validated, entered and performed, and the cursor shows the move operation. **Observed:**
- [ ] **DE4.** Drag a MetalUI draggable inside the window over the delegate chips: the chips react and a drop performs, and the cursor shows no copy or forbidden badge (divergence 1055). **Observed:**
- [ ] **DE5.** Linux (SDL): drag a file from Nautilus onto a delegate chip: it validates while hovering with unknown items (divergence 102), and the drop performs with the file. **Observed:**

## PJ. 3D render effects - the card flip, edges and text under a turn (round 3 item R3-10 item 6; decisions `docs/superpowers/2026-11-02-projection-effects-decisions.md`, record 193; provisional letter)

*An agent cannot: the look of a perspective turn, its antialiased edges, text under it and a real pointer on the projected quad are looks. Use the looks demo (`METALUI_LOOKS_DEMO=1 swift run MetalUIDemo`, section Q7-Q9).*

- [ ] **PJ1.** A card flipping with `rotation3DEffect(.degrees(angle), axis: (0, 1, 0))` looks like SwiftUI's side by side: the near edge grows, the far edge shrinks, no back-face culling at 180 degrees. **Observed:**
- [ ] **PJ2.** The near and far edges are antialiased over about one screen pixel at both depths, with no shimmer while the angle animates. **Observed:**
- [ ] **PJ3.** Text under a 3D turn is resampled and soft, not re-rasterised (divergence 106), and an animating flip does no visible hitch. **Observed:**
- [ ] **PJ4.** Hover and click on a turned view land where its projected quad would be: the near edge outside the layout rectangle hits, the layout area beyond the far edge does not. **Observed:**
- [ ] **PJ5.** With VoiceOver on, the cursor outline of a turned view is the bounding box of its projected quad. **Observed:**
- [ ] **PJ6.** Linux and Windows (SDL): the card flip matches macOS (PJ1, PJ2). **Observed:**

## AD. Accessibility display settings - the panel follows System Settings (round 3 item R3-10 item 7; decisions `docs/superpowers/2026-11-02-accessibility-display-decisions.md`, record 194; provisional letter)

*An agent cannot: the values come from System Settings, which an agent does not touch, and the Media Accessibility and Accessibility readers cannot be swizzled. Use the accessibility demo (`METALUI_ACCESSIBILITY_DEMO=1 swift run MetalUIDemo`): a panel of the seven values, read live. Nothing else in MetalUI reacts to them (divergences 1076, 1078, 1079).*

- [ ] **AD1.** System Settings > Accessibility > Display > Increase contrast: the `colorSchemeContrast` row flips between standard and increased at once, with the app in the foreground. **Observed:**
- [ ] **AD2.** Differentiate without color: the `accessibilityDifferentiateWithoutColor` row flips. **Observed:**
- [ ] **AD3.** Invert colours: the `accessibilityInvertColors` row flips. **Observed:**
- [ ] **AD4.** macOS 26.1 and later: Show borders (Button Shapes) flips the `accessibilityShowBorders` row; on an earlier macOS it stays `false`. **Observed:**
- [ ] **AD5.** Dim flashing lights (Accessibility > Motion or Video): the `accessibilityDimFlashingLights` row flips, live or at the latest when the app is next activated (the Media Accessibility notification's centre is unmeasured). **Observed:**
- [ ] **AD6.** Auto-play animated images (Accessibility > Motion): the `accessibilityPlayAnimatedImages` row flips. **Observed:**
- [ ] **AD7.** With the app in the background, change any of the six; bring the app forward: the panel shows the new value on activation. **Observed:**
- [ ] **AD8.** Linux and Windows (SDL): the panel shows the standard values (standard contrast, four flags false, animated images true) whatever the OS setting (divergence 1075). **Observed:**

## SR. Silent results - the automatic picker, the switch knob and bold control titles (round 4 item R4-1 PR A; ruling `SR-B`..`SR-D`, record 198; decisions `docs/superpowers/2026-11-03-silent-results-decisions.md`; provisional letter)

*An agent cannot: how a pop-up looks next to a segmented control, whether the knob's motion reads like the real switch's, and a bold label are looks. Run the controls demo (`METALUI_CONTROLS_DEMO=1`) or a scratch window with the views below.*

- [ ] **SR1.** A `Picker("Flavor", selection: $v) { ... }` with no `.pickerStyle` draws the title, then a pop-up button as wide as the widest option, like the same picker with `.pickerStyle(.menu)`; with `.pickerStyle(.segmented)` it is the recessed capsule it used to be. In a toolbar the automatic picker is a pop-up. **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: automatic and `.menu` rows are pixel-identical (0 of 5700 pixels differ) and the pop-up width is constant across selections; MetalUI's pop-up is 132 px, SwiftUI's 145 px. Not covered: the toolbar sentence. **Finding A:** `Picker("Flavor", ...).pickerStyle(.segmented)` draws its title one letter per line beside the capsule (window 420 wide, three options, widest "Strawberry mint"); also with `.frame(width: 380)` and with a separate `Text` in an `HStack`. SwiftUI keeps it on one line. **Answered by R4-3a** (`SR-G`, record 210): the options row was rigid at `n x widest`; it now takes the offered width down to its floor and the title is squeezed last. Look again: the title on one line in the 420 window and in a 380 frame, the pill and a segment's text centred, the third segment's edge at the capsule's end. **Observed:** Agent reading of layout (`SegmentedPickerSizingTests`), not a person's look; no capture was taken (the screen was locked).
- [ ] **SR2.** `.toggleStyle(.switch)`: click it. The knob slides to the other end in about a third of a second with a very small overshoot, and the SwiftUI switch beside it (same size or not; SwiftUI's is 54x24, MetalUI's 38x22) moves in about the same time. A binding written from code (no click) slides too; under `withAnimation(.linear(duration: 2))` it still takes about a third of a second; inside `.transaction { $0.disablesAnimations = true }` it jumps. Reduce Motion on: note whether SwiftUI's knob still slides (unmeasured; MetalUI's does). **Observed:**
- [ ] **SR3.** `Button("**bold**") {}`, `Toggle("**bold**", isOn:)`, `Stepper`, `Picker`, `ColorPicker` and `ProgressView` with that title: each draws a bold `bold`, no asterisks; the same title held in a `String` variable draws the asterisks. VoiceOver reads `bold`. **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: all six controls draw bold `bold` from a literal and literal asterisks from a `String` variable, as SwiftUI does. Not covered: the VoiceOver sentence.
- [ ] **SR4.** A right-to-left window (`.environment(\.layoutDirection, .rightToLeft)`) with a `.switch` toggle: the knob sits inside its track (at the track's right end off, left end on). **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: the right-to-left knob sits inside the track, off at the right end and on at the left, the same sides as SwiftUI; the left-to-right control flips.
- [ ] **SR5.** A labelled `.pickerStyle(.segmented)` picker in a window narrowed from 420 down past 280 (`METALUI_CONTROLS_DEMO=1`, or a window of your own): the title wraps to two lines at about 300, is one letter wide near 280, and below that the capsule stops shrinking at its floor (270 wide) and runs past the window edge, with the title gone to nothing. SwiftUI does the same (probe `swiftui-segmented-sizing.swift` SG3e: title 20x32 at 300, 1x96 at 280, the picker 279x96 below). Note whether the overflow reads acceptably, whether the segments shrink evenly until the short ones stop at their text, and whether the pill follows the selected segment while it shrinks. **Observed:**

## LS. The layer colour space - colours match SwiftUI's (round 4 item R4-1 PR C; ruling `LS-A`, `LS-C`, record 200; decisions `docs/superpowers/2026-11-03-layer-colour-space-decisions.md`; provisional letter)

*Record 200's window gate (`docs/probes/appkit-layer-colourspace.swift`) ran on 2026-11-04 on an sRGB display (1920x1080, scale 1.0) and is met: `S == C == L1` and `L2 != L1`. Do LS1 on a Display P3 panel, and run the probe there first (`appkit-screen-lock-state.swift` must read unlocked; if `S != L1` the ruling is wrong, stop and tell the next session). An agent cannot: a P3 panel and the looks are a person's.*

- [ ] **LS1.** A MetalUI view filled `Color(red: 0x38/255, green: 0xBD/255, blue: 0xF8/255)` beside a SwiftUI `Color(.sRGB, red: 0x38/255, green: 0xBD/255, blue: 0xF8/255)` in a scratch window: Digital Color Meter (Display native values, or sRGB) reads the same value on both, and they look the same side by side. Before `LS-A` MetalUI's was visibly the more saturated (arithmetic: red channel 56 against about -73 clipped to 0). **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: MetalUI and SwiftUI `.sRGB` both read (56, 189, 248); SwiftUI `.displayP3` reads (0, 192, 254). Not covered: a P3 panel and Digital Color Meter.
- [ ] **LS2.** The materials and glass demos (`METALUI_LOOKS_DEMO=1`, `METALUI_GLASS_DEMO=1`), light and dark: the frosted tints and the glass lens look like the SwiftUI ones they were fitted to (their tables were read through sRGB contexts, so the layer now means what was measured; no refit is expected). **Observed:**
- [ ] **LS3.** `METALUI_METALVIEW_DEMO=1`: the surface's colours are not oversaturated and still match the P7 reading. A `MetalView` shader tuned for P3 is expected to desaturate. **Observed:**
- [ ] **LS4.** AppKit against SDL (`Backends/SDL`, macOS) on the same display: the same hex looks the same. **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: SDL on macOS reads (56, 189, 248), the same as AppKit and SwiftUI. Not covered: a P3 panel.

## DS. Default spacing at a text edge - stacks and grids space text as SwiftUI does (round 4 item R4-2 PR B; rulings `DS-E`..`DS-H`, record 203; decisions `docs/superpowers/2026-11-03-default-spacing-decisions.md`; provisional letter)

*An agent cannot: the layout figures are pinned headless (the form is 182.04 tall, FM0's own), but whether the gaps look the same beside a real SwiftUI window needs an unlocked session and a person. Run `appkit-screen-lock-state.swift` first (expect unlocked).*

- [ ] **DS1.** `METALUI_CONTROLS_DEMO=1`: the SwiftUI-vocabulary form (the section `swiftUIVocabularySection`) beside the same form written in SwiftUI (record 203's `theFormMatchesFM0` lists its rows: `Text`+`TextField`, `Toggle`/`Spacer`/`Button`, `Text`+`Slider`, a menu `Picker`, a `Divider`, a `Stepper`): the rows sit at the same heights within a point (row gaps 8.151, 4.742, 8.151, 8, 8; 182 tall), and no row looks tighter or looser than its SwiftUI twin. **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: all eight items are offset by a constant 59 px (window centring); name field to stepper is 150 rows in both. Precision is 1 px, so sub-point differences are not resolved.
- [ ] **DS2.** A `VStack` (default spacing) of mixed fonts beside the same stack in SwiftUI: a 13 pt `Text`, a 26 pt `Text`, a colour block, a 48 pt `Text`, a second 13 pt `Text`, a bordered `Button` (probe `DS1`, `DS9`, `DS7`): the text lines are flush where SwiftUI's are (0 between two texts), the block is 4.742 / 9.484 / 16.125 above a text and 8.151 / 16.302 / 28.711 below one, the button keeps 8; a row `HStack { icon; Text }` above and below a `Text` and above a second such row (4.742 / 8.151, `DS9b`). A `LazyVStack` of the same views is expected to differ (divergence 51). **Observed:** Agent reading of window captures, 2026-11-04, sRGB display at scale 1, not a person's look: gaps are within 1 px of SwiftUI at 13, 26 and 48 pt; the button gap is 8; text over text is 0; eight repeated units match over 272 px and 314 px. Not covered: `LazyVStack`. **Finding B:** MetalUI text boxes read 31 rows at 26 pt and 57 at 48 pt, SwiftUI 30 and 56; 13 pt is 16 in both; a mixed stack reads 230 rows against 226. **Answered by R4-3b** (record 212): it is divergence 86 (`ceil(a + d + l)` is 31 and 57 where SwiftUI's line is 30 and 56; the stack is three line heights taller, 229.43 against 226.43, stored 230), kept, owner none. Look again only to judge whether 1 px per large line is noticeable.
- [ ] **DS3.** The same stack on Linux or Windows (`Backends/SDL`, portable text): the gaps follow the rule on that platform's font metrics (MetalUI's ruling, `DS-F`, there is no SwiftUI to compare): flush text, a block 5.8 above and 10.4 below a 13 pt Noto Sans line, and nothing overlapping or doubled. **Observed:**

## XF. The default fade - an `if` fades like SwiftUI's (round 4 item R4-3 PR B2; rulings `XF-H`..`XF-L`, record 206; decisions `docs/superpowers/2026-11-03-default-transition-decisions.md`; provisional letter)

*An agent cannot: the ramp and the order are pinned headless (alpha 0.33 inserted and 0.67 removed at 0.4 of 1.2 s, the ghost first in its container's run), but how a fade looks needs an unlocked session and a person beside a real SwiftUI window. Run `appkit-screen-lock-state.swift` first (expect unlocked). `METALUI_LOOKS_DEMO=1` has an `if` under `withAnimation` (the **A** key's conditionals).*

- [ ] **XF1.** `if show { Rectangle().fill(.red).frame(width: 100, height: 60) }` toggled by a button under `withAnimation(.linear(duration: 1.2))`, beside the same view in SwiftUI: the rectangle fades in and out over the same time with the same ramp, the siblings move at once (divergence 96), and nothing flashes at the end of either fade. **Observed:**
- [ ] **XF2.** A full-window scrim (`Color.black.opacity(0.4)`) shown by an `if` **above** content in a `ZStack` and then removed: it vanishes **under** the content immediately (the leaver drops to the bottom of its container's run, measured in SwiftUI too, `XF10b`) while its alpha fades; confirm it does not read as a bug in either window and that the two look alike. **Observed:**
- [ ] **XF3.** A `VStack` of rows with one removed (`ForEach` element, or an `if`) under `withAnimation`: the row fades out under the sibling that snapped into its place (divergence 96), the same as SwiftUI's. **Observed:**
- [ ] **XF4.** A card (a rounded `Rectangle` fill with a `Text` on it) inserted by an `if`: at half alpha both the fill and the text are at half alpha, **per primitive** (205: the text does not read through the fill as it would in a composited group); compare with SwiftUI's. **Observed:**
- [ ] **XF5.** An `if`/`else` swap (two different cards in one place) under `withAnimation(.linear(duration: 1.2))`: the old branch fades out as the new one fades in, both at half alpha at the middle; compare the dip in the middle with SwiftUI's (the one thing the probe could not read, `XF-E` 3). **Observed:**
- [ ] **XF6.** The matched swap of MG1 with no `.transition` on either card, beside the same view in SwiftUI: both cards fly, the old card fades out as it travels to the new card's centre keeping its own size, the new card fades in as it grows out of the old one's frame, both at half alpha at the middle, and nothing pops at the end; repeat with `properties: .position` (the old card keeps its size) and with `isSource: false` on the old card (S12: the new card is at its place at once and the old one travels to it). **Observed:**
- [ ] **XF7.** (R4-3c, record 211, `XF-N`) XF6 again, but after the window has been idle for about a second beside an unchanged sibling card in its own `.equatable()` component (so the swapped card's paint is a replay): the leaver still travels to the new card as it fades and the new card still grows out of it, exactly as on the first swap after launch. Before record 211 the swap after idle showed no flight. **Observed:**

## VA. `Animatable` on a custom shape - data interpolates and a trim draws on (round 4 item R4-3 PR D; rulings `VA-A`..`VA-M`, records 208 and 209; decisions `docs/superpowers/2026-11-04-animatable-decisions.md`; provisional letter)

*An agent cannot: the interpolated values are pinned headless (`AnimatableTests`), and probe arm `VA6d` (`docs/probes/swiftui-animatable.swift`) was written but not run because the screen was locked. How the motion looks needs an unlocked session and a person beside a real SwiftUI window. Run `appkit-screen-lock-state.swift` first (expect unlocked).*

- [ ] **VA1.** A custom `Shape` with `nonisolated var animatableData` (say a bar whose width is the data), its value changed under `withAnimation(.linear(duration: 1.2))`, beside the same shape in SwiftUI: both move over the same time with the same ramp, and the shape redraws every frame rather than jumping at the end. **Observed:**
- [ ] **VA2.** `Circle().trim(from: 0, to: value)` changed under `withAnimation`, and a trim of a trim: the stroke draws on smoothly in both windows, with no jump at the start or end. **Observed:**
- [ ] **VA3.** Change the target mid-flight under a spring (divergence 216): MetalUI restarts from rest at the current position. Compare with SwiftUI's retarget and note how visible the difference is. Run probe arm `VA6d` on the same unlocked session and record its output in the probe header. **Observed:**
- [ ] **VA4.** (R4-3 PR E, record 209, `VA-I`) A counter and a custom shape under a spring: a `struct Counter: Component, Animatable` (`nonisolated var animatableData`) whose `content` draws a bar `100 + x` wide and prints `x`, beside a custom `Shape` whose data is the same number, both changed under `withAnimation(.spring(duration: 0.6, bounce: 0.3))`, beside the same pair in SwiftUI: the printed number counts through the in-between values (not 0 then 200), the bar and the shape move together with the same overshoot, and nothing stutters or freezes with the counter under `.equatable()`. **Observed:**

## HY. Hierarchical styles - a level of a tinted parent looks like SwiftUI's (round 4 item R4-4 PR A; rulings `HY-A`..`HY-D`, record 213; decisions `docs/superpowers/2026-11-04-hierarchical-styles-decisions.md`; provisional letter)

*An agent cannot: the alphas are pinned headless (`HierarchicalStylePaintTests`) against probe readings taken with `ImageRenderer`; how a level reads on real type and shapes under a tinted parent needs eyes, in both schemes.*

- [ ] **HY1.** Real type under a tinted parent, beside the same views in SwiftUI, light and dark: a `VStack` of five `Text` lines `.primary` to `.quinary` inside `.foregroundStyle(.red)`, and again inside `.tint(.green)` with `.foregroundStyle(.tint)`. Each line steps down in the parent's own hue (alpha 1, .5, .25, .18, .18), not toward grey. **Observed:**
- [ ] **HY2.** The same five levels with no parent, and as `Rectangle().fill(.secondary)` swatches on white and on black: grey steps of the theme's text colour. Compare the steps and the contrast of `.quaternary` and `.quinary` with SwiftUI's; MetalUI's text colour is the theme token (divergence 116), so the grey differs by that and nothing else. **Observed:**
- [ ] **HY3.** `Color.secondary` explicit, and `foregroundColor(.secondary)`, inside the red parent: still grey in both. **Observed:**

## FC. Click-to-focus - a press focuses a `.focusable()` element as SwiftUI's click does (round 4 item R4-4 PR B; rulings `FC-A`..`FC-D`, record 214, and PR C's `FC-E`..`FC-H`, record 215; decisions `docs/superpowers/2026-11-04-focus-click-and-seat-decisions.md`; provisional letter)

*An agent cannot: the probe's instrument injects `NSEvent`s into a hosting view, so a real mouse, Full Keyboard Access (it cannot be switched on from the process), a click inside a `ScrollView` or `List` (the instrument does not reach the content there), the first click in an inactive window and how a focus ring looks need a person.*

- [ ] **FC1.** Turn Full Keyboard Access on (System Settings, Keyboard). In SwiftUI and in MetalUI: does a click on a `Button` focus it, and on a `Toggle` and a `Slider`? Does Tab reach the `Button`? MetalUI's answer with it off is SwiftUI's (a control takes no click focus, `C1`, `C3`, `C4`); with it on SwiftUI may focus a click (divergence 80 keeps that half). **Observed:**
- [ ] **FC2.** Click a `.focusable()` element inside a `ScrollView` and inside a `List` with a real mouse, in SwiftUI and MetalUI: does focus follow the click, and does the scroll or the row selection still work? **Observed:**
- [ ] **FC3.** A first click on a `.focusable()` element in an inactive window: does it focus (and activate) at once, as SwiftUI's? **Observed:**
- [ ] **FC4.** The look of the ring on a click-focused `.focusable()` element beside the same view in SwiftUI (the ring is the element's own to draw in MetalUI, `isFocused`); a click-focused `Button.focusable()`. **Observed:**
- [ ] **FC5.** Launch an app whose window has a `.focusable()` view first (and one with a `TextField` first) with a real keyboard, on AppKit and on SDL, and type at once: does the `.focusable()` hold focus (ring, `onKey`/`onKeyPress` hear the keys) as SwiftUI's does, without a click? Does a launch-visible `TextField` take the keys in SwiftUI where MetalUI's does not (divergence 186 narrowed)? Does the window being inactive at launch change either? **Observed:**
- [ ] **FC6.** In MetalCreator and MetalFlow at launch: the `Keymap` plain-letter bindings and the hover-region keys, with the seated `.focusable()` (MetalCreator's viewport, MetalFlow's canvas) holding focus: do they still fire as intended, and does Tab from launch reach the second stop? **Observed:**

## LI. Text links - a link run opens its URL, shows the hand and is a link to VoiceOver (round 4 item R4-4 PR D; rulings `LI-A`..`LI-G`, record 216; decisions `docs/superpowers/2026-11-04-text-links-decisions.md`; provisional letter)

*An agent cannot: the probe `docs/probes/swiftui-text-links.swift` clicks a hosting view with injected `NSEvent`s and reads the accessibility tree in process, but it never opens a browser, a synthetic `mouseMoved` does not change `NSCursor.current`, the link element's press path raises in process, and VoiceOver, Full Keyboard Access and a real browser are a person's (`IX-AE`). Run `METALUI_RICH_TEXT_DEMO=1 swift run MetalUIDemo` (the Markdown section and the `linked` word) on macOS, and the SDL demo on Linux and Windows.*

- [ ] **LI1.** Move the pointer over a link and off it, in SwiftUI and in MetalUI: does the cursor become the pointing hand over the run only (also over a second line of a wrapped run), and the arrow beside it? (Inferred from platform behaviour, `LI-F`; pinned only as what the window sends the platform.) **Observed:**
- [ ] **LI2.** Press and hold on a link: does SwiftUI show a pressed look (dimmed run) where MetalUI shows none? Does a click open the default browser on the right URL, once, on AppKit, on SDL under Linux and under Windows? **Observed:**
- [ ] **LI3.** VoiceOver (AppKit) and an AccessKit client (SDL): is each link found as a link (the rotor's Links list), labelled with its text, activated by VO-Space, and is a wrapped run one link? MetalUI publishes an `AXLink` child per run with a press; SwiftUI's link element offers no `AXPress` in process (probe `AX2`), so compare what VoiceOver actually does. **Observed:**
- [ ] **LI4.** With Full Keyboard Access on, does Tab reach a link in SwiftUI (MetalUI's links take no focus)? Does `.textSelection(.enabled)` still open a link on a real click (the probe's `LK13` did not)? Does `.disabled(true)` open a link as SwiftUI's probe read it (divergence 218)? **Observed:**

## VF. `ViewThatFits` - the first child that fits, and only that one is alive (record 217; rulings `VF-A`..`VF-J`; decisions `docs/superpowers/2026-11-06-view-that-fits-decisions.md`; provisional letter)

*An agent cannot: the probe `docs/probes/swiftui-view-that-fits.swift` measures SwiftUI headless (a locked screen, `performKeyEquivalent`, the accessibility tree in process), and the headless tests drive the harness, but a resize by hand, a real shortcut key, VoiceOver, an AccessKit client and a drag by hand across the three platforms are a person's. Needs MetalCreator's rewritten `SketchToolbar` (its `docs/metalui-gaps.md` TB-a) built against this branch.*

- [ ] **VF1.** Resize MetalCreator's sketch bar across every threshold, on macOS, on Linux (SDL) and on Windows (SDL): is it ever truncated, and does `More` hold exactly the tools that no longer fit? **Observed:**
- [ ] **VF2.** At every width, does each tool's key fire its tool once (never twice, never not at all)? (`anUnchosenCandidatesShortcutDoesNotFire`.) **Observed:**
- [ ] **VF3.** VoiceOver (AppKit) and an AccessKit client (SDL): are only the buttons of the visible row found, and does the tree follow a resize? **Observed:**
- [ ] **VF4.** Open `More`, then resize across a threshold, and toggle `Mirror`'s label with the menu open: what happens to the open menu (the presentation is retracted when its row becomes unchosen; unmeasured in SwiftUI)? **Observed:**
- [ ] **VF5.** Does the window drag handle (the greedy `Color.clear` at the row's end) drag the window at every width, and does a click on a tool near it still reach the tool? **Observed:**

## GO. Group opacity - an opacity outside `compositingGroup()` composites (record 218; rulings `GO-A`..`GO-H`; decisions `docs/superpowers/2026-11-06-group-opacity-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-group-opacity.swift` measures SwiftUI through `ImageRenderer` (a locked screen), the tests read scene structure and Metal or SDL pixels offscreen, but a real window on a GPU, a real fade over time and the SwiftUI window capture `W1`/`W2` (recorded not run) are looks.*

- [ ] **GO1.** Run the looks demo (`METALUI_LOOKS_DEMO=1`) on Metal: does the half-opaque group read as one translucent shape (no lower square showing through the upper), the group inside a group fainter again, and the rotated one clean at its edges? **Observed:**
- [ ] **GO2.** The same on Linux (Vulkan) and Windows (Direct3D 12), and parity frame 16 (`--expect 17`) in CI: any seam at the group's box edge, any pixel of the box showing as a halo? **Observed:**
- [ ] **GO3.** Fade a group in and out (a `.transition(.opacity)` on a `compositingGroup()`): is the fade smooth with no pop where the group starts or ends compositing (opacity 1 draws inline, below 1 offscreen)? **Observed:**
- [ ] **GO4.** `W1`/`W2`: the `GO0` pair in a real `NSHostingView` window against MetalUI's, by window capture (`docs/probes/window-capture/`) on an unlocked screen: does SwiftUI composite the group in a live window as `ImageRenderer` reads, and does a plain `.opacity` on a container stay per leaf there? **Observed:**

## GF. A filter over a group - a shadow or blur over an offscreen group looks like SwiftUI's (record 219; rulings `GF-A`..`GF-H`; decisions `docs/superpowers/2026-11-06-group-filter-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-group-filter.swift` measures SwiftUI through `ImageRenderer` (a locked screen, no platform view), the tests read scene structure and Metal or SDL pixels offscreen, but a real window on a GPU, a real flip or fade over time and a platform view's blur are looks.*

- [ ] **GF1.** Run the looks demo (`METALUI_LOOKS_DEMO=1`) on Metal, Linux Vulkan and Windows Direct3D 12: does the blurred surface read as one soft square, the flipping card's shadow follow the projected card, the fading shadow fade with its group as one (no darker shadow showing through the faded squares), and the mixed-marks group cast one shadow under both its parts? **Observed:**
- [ ] **GF2.** Tap the flipping shadow card: is there a visible pop in the shadow's softness when the flip starts (the CPU triple box becomes a GPU Gaussian, divergence 105)? **Observed:**
- [ ] **GF3.** `W1` (not run, the screen was locked), the other half of divergence 167: a layer-backed `NSViewRepresentable` under `.blur(radius: 6)` in a real `NSHostingView` window against MetalUI's blurred `GPUSurface`, by window capture (`docs/probes/window-capture/`) on an unlocked screen: does SwiftUI blur a platform view at all? Retire 167 if it does, and say what MetalUI should do if it does not. **Observed:**
- [ ] **GF4.** Tap the fading shadow card repeatedly: is the fade smooth, with no flash where the group starts or stops compositing? **Observed:**
- [ ] **GF5.** Parity frame 17 (`--expect 18`) on Linux Vulkan and Windows Direct3D 12 in CI: any seam at a group's box edge, any halo, any shadow offset by a pixel? **Observed:**

## CM. Shape clips as masked groups - an ellipse, a path and crossing rounded clips look like SwiftUI's (record 220; rulings `CM-A`..`CM-H`; decisions `docs/superpowers/2026-11-07-clip-mask-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-clip-mask.swift` measures SwiftUI through `ImageRenderer`, the tests read scene structure and Metal or SDL pixels offscreen, but a real window, a real scroll and a GPU on Linux or Windows are a person's.*

- [ ] **CM1.** Run the looks demo (`METALUI_LOOKS_DEMO=1`) and find the clip-mask strip: does the ellipse read as a smooth ellipse (no jagged or doubled edge), the triangle and the even-odd ring clip to their outlines (the ring's centre clear), and the crossing clips cut the inner corner by the outer's rounding? **Observed:**
- [ ] **CM2.** Scroll a rounded `ScrollView` inside a rounded card so its content crosses the card's corner: is the corner exact while scrolling (no square corner flashing, no seam at the group's box edge)? **Observed:**
- [ ] **CM3.** An ellipse-clipped avatar with a `.shadow`: is the shadow elliptical (not a box), and does it stay one soft shape while the avatar is hovered or resized? **Observed:**
- [ ] **CM4.** Parity frame 18 (`--expect 19`) on Linux Vulkan and Windows Direct3D 12 in CI: any seam or halo at a masked group's edge, any difference in the ellipse's anti-aliased edge from Metal's, any path raster misplaced? **Observed:**

## TG. A gradient `foregroundStyle` on text - the gradient runs across the glyphs like SwiftUI's (record 221; rulings `TG-A`..`TG-G`; decisions `docs/superpowers/2026-11-07-text-gradient-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-text-gradient.swift` measures SwiftUI through `ImageRenderer`, the tests read scene structure and Metal or SDL pixels offscreen, but a real window, a hovered or resized text, and a GPU on Linux or Windows are a person's. Not run.*

- [ ] **TG1.** Run the looks demo (`METALUI_LOOKS_DEMO=1`) and find the text-gradient strip: does the linear label run from the accent to orange across its letters (not a flat colour), the radial label centre on its ink, the wrapped text read as one continuous top-to-bottom gradient over both lines, and the rich text's gradient run (with its underline) share one gradient with the coloured run left alone? **Observed:**
- [ ] **TG2.** Is the shadowed gradient label's shadow the shadow colour (no gradient in it) and the turned label's gradient turned with its letters, with no seam or halo at the letters' edges? **Observed:**
- [ ] **TG3.** Resize a window holding a gradient label, and edit a counter text under a gradient (a digit changing width): any flicker, a one-frame flat colour, or a gradient that jumps? **Observed:**
- [ ] **TG4.** Hover and select (drag over) gradient text inside a `TextField`-adjacent label: selection stays the selection colour (the field's own text is not a gradient, divergence 975's residue) and a `.foregroundStyle(.secondary)` below a gradient parent keeps the gradient dimmed, as SwiftUI's? **Observed:**
- [ ] **TG5.** Parity frame 19 (`--expect 20`) on Linux Vulkan and Windows Direct3D 12 in CI: any seam or halo at a letter's edge, any difference in the glyph coverage from Metal's? **Observed:**

## TZ. Text under transforms - zoomed text is sharp and a clip between rotations turns like SwiftUI's (record 223; rulings `TZ-A`..`TZ-F`; decisions `docs/superpowers/2026-11-07-text-zoom-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-text-under-transform.swift` measures SwiftUI through `ImageRenderer` (not the on-screen renderer), the tests read scene structure and Metal or SDL pixels offscreen, but a real window, a live zoom and a GPU on Linux or Windows are a person's. Not run.*

- [ ] **TZ1.** Run the looks demo (`METALUI_LOOKS_DEMO=1`) beside the same words in a SwiftUI app: does 14 pt text at `scaleEffect` 2 and 1.5 look as sharp as real 28 and 21 pt text (no soft, blurred stems), and the 0.5 text as crisp as real 14 pt? **Observed:**
- [ ] **TZ2.** Tap the zooming word (1 to 3 over a second): does it grow smoothly, with no pop, shimmer or jump in weight when the raster changes rung, and does it settle sharp? **Observed:**
- [ ] **TZ3.** Run the strip on Linux and Windows (SDL): the same as TZ1 and TZ2, and no glyph missing or clipped at a rung change (the atlas grows)? **Observed:**
- [ ] **TZ4.** The two clips between 30-degree rotations: do the square and the rounded clip turn with the outer rotation (square and rounded corners, no axis-aligned box showing the inner content's corners)? **Observed:**
- [ ] **TZ5.** Rotated text (`rotationEffect`) is still the upright raster resampled (divergence 106's residue): is it visibly softer than SwiftUI's at 30 degrees, and acceptable? **Observed:**
- [ ] **TZ6.** Parity frame 20 (`--expect 21`) on Linux Vulkan and Windows Direct3D 12 in CI: any glyph halo, a missing glyph after the atlas grows, any difference from Metal's at the nested clips' edges? **Observed:**

## DA. `defaultScrollAnchor` - a transcript starts at the bottom and follows it like SwiftUI's (Alloy gap G6; rulings `DSA-A`..`DSA-I`, record 224; decisions `docs/superpowers/2026-11-07-default-scroll-anchor-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-default-scroll-anchor.swift` reads SwiftUI's offsets through an offscreen hosting window and the tests read the headless harness, but how a streaming transcript looks and feels under a real trackpad (a flicker on append, a jump when a block above expands, momentum into the bottom) is a person's. Not run.*

- [ ] **DA1.** In a window with a `ScrollView { LazyVStack { ForEach(blocks) } }.defaultScrollAnchor(.bottom)` of a few thousand variable-height blocks, appended every frame or two, does it open at the last block, and does the last block stay glued to the bottom edge while the blocks stream in, with no one-frame flash of older blocks or blank space? **Observed:**
- [ ] **DA2.** Scroll up with the trackpad while blocks keep arriving: does the content under your eyes stay put (no creep, no jump)? Then scroll back to the bottom (including by momentum): does following resume without a click? **Observed:**
- [ ] **DA3.** With the transcript pinned, expand and collapse a block above the viewport: does the last block stay at the bottom edge? Scrolled up, expand a block above the viewport: does the content you are reading stay put? **Observed:**
- [ ] **DA4.** Resize the window taller and shorter while pinned and while scrolled up: pinned stays at the bottom, scrolled up keeps its place? **Observed:**
- [ ] **DA5.** `ScrollViewReader.scrollTo(someEarlierBlock)` while pinned: does it release (the next append does not yank back), and `scrollTo(lastBlock, anchor: .bottom)` pin again? **Observed:**

## CC. Continuous rounded corners - SwiftUI's curve, not a circle (record 226; rulings `CC-A`..`CC-I`; decisions `docs/superpowers/2026-11-07-continuous-corners-decisions.md`)

*An agent cannot: the probe `docs/probes/swiftui-continuous-corners.swift` reads SwiftUI's Beziers and renders through `ImageRenderer`, the tests read Metal and SDL pixels offscreen, but side-by-side looks, a real window and a GPU on Linux or Windows are a person's. Not run.*

- [ ] **CC1.** Put a default `RoundedRectangle(cornerRadius: 20)`, a `Capsule()` and a `strokeBorder` of widths 1, 6 and 20 beside the same views in a SwiftUI app: does the curve match (no flat spot where the corner meets the side, the capsule's ends not a semicircle), and does the thick border keep a square outer corner when its radius is smaller than half the width? **Observed:**
- [ ] **CC2.** Parity frame 21 (`--expect 22`) on Linux Vulkan and Windows Direct3D 12 in CI: any seam, thickening or shimmer along a corner, any difference from Metal at a rotated or `rotation3DEffect` rect? **Observed:**
- [ ] **CC3.** A material and a `glassEffect` over a continuous shape (the probe cannot draw either): does the blur or glass edge follow the curve? A multi-member glass and a `clipShape(RoundedRectangle)` are still circular (divergence 90, carried). **Observed:**
- [ ] **CC4.** A 200-rect list of rounded cards under scroll or animation on the Mac you care about: any frame-time cost from the continuous fill (4.48 against 3.00 ms on 10,000 overlapping rects)? **Observed:**

## CV. The read-only code view - a generated 100 000-line file scrolls smoothly, with colours, bars, tints and virtual rows (Alloy gap G1; record 227; rulings `CV-J`..`CV-V`, editing `CV-W`..`CV-AD`, find `CV-AE`; decisions `docs/superpowers/2026-11-07-code-view-decisions.md`)

*An agent cannot: the tests count work (rows shaped and painted, allocations, tree nodes visited) and read scene structure through the headless harness, but how scrolling and momentum feel on a trackpad, whether colours read in light and dark, what VoiceOver says and how sharp the text is at 1.25x are looks. Run `METALUI_CODE_DEMO=1 swift run MetalUIDemo` (and `-c release`).*

- [ ] **CV1.** Scroll the main view from top to bottom with a trackpad (momentum on) and with the wheel, then sideways on a long line: does it stay smooth at every position (no stutter, no blank rows at the edge, no flash of unstyled text where the colours fill in), and do both scroll indicators fade in and out like a `ScrollView`'s? **Observed:**
- [ ] **CV2.** Press "Line 50 000": does that line land in the middle of the main view and of the narrow side view, with its colours? Press "Insert a line at the top" while scrolled down: does the text you were reading stay exactly where it was (and the bars and tints with it)? **Observed:**
- [ ] **CV3.** Look at a green hunk with its three red removed rows above it: are the red rows tinted across the full width with a red bar and a `-` in the number column, and no line number? Drag across them and copy: is only the real text selected and copied (the red rows never highlight)? **Observed:**
- [ ] **CV4.** Scroll either view: does the other follow on the same rows with no lag, no jitter and no ping-pong at the end of the file? **Observed:**
- [ ] **CV5.** Colours: the keyword, number, string and comment colours, the three author bars, the green tint and the selection colour, in light and in dark mode: are all readable, and the selection visible over a coloured token? **Observed:**
- [ ] **CV6.** VoiceOver on the main view: does it announce a text area and read the visible rows (not the whole file, and without a long pause on a file with 20 KB lines)? It cannot read the selection or the caret (a named limit, `CV-U`). **Observed:**
- [ ] **CV7.** On Windows at 125% and 150% and on Linux (SDL): is the text sharp (rows and glyphs on whole device pixels, no soft rows), do the gutter and bars line up, and does the wheel scroll both axes? **Observed:**
- [ ] **CV8.** Memory: open the demo and read the process footprint before and after: is it near the file's 4 MB plus the screenful, not hundreds of MB? **Observed:**
- [ ] **CV9.** (Editing, record 228.) Click into the main view and type, hold a letter, press Return on an indented line, Tab, Shift-Tab with several lines selected, and Delete: does the caret stay a crisp one-point bar that follows the text with no lag or flicker, does Return keep the indent and the file's line ending, does the view scroll just enough to keep the caret in sight (and not jump to the middle), and does a held key scroll smoothly? The caret does not blink yet (run 2). **Observed:**
- [ ] **CV10.** Keys on a Mac: arrows, Option-arrows (words), Command-arrows (line and document ends), Home and End (first non-blank, then column 0), Page Up and Page Down (the caret moves a page), Shift with each, Option-Delete, Command-Delete, Command-A, Command-C/X/V, Command-Z and Shift-Command-Z. On Windows and Linux the same with Control in place of Command and Option (Control-Y redoes). Is every one what the platform's editors do? **Observed:**
- [ ] **CV11.** With the caret in the view press Tab (a tab), then Control-Tab: does focus leave the view, and does Shift-Tab from the next control come back to the same caret with nothing selected? Is Tab in a read-only view (`codeViewEditable(false)`) still a focus move? **Observed:**
- [ ] **CV12.** With nothing selected press Command-C on a line and paste it elsewhere (and into another app); paste text copied from a Windows editor (CRLF) into an LF file and back: is the whole line copied with its break, and is the file's line ending kept? **Observed:**
- [ ] **CV13.** (Record 228 run 2.) Input method, Japanese (Hiragana) and Pinyin: type a few syllables in the middle of a line: is the marked text underlined at the caret, with the selected clause doubly, and does the candidate window sit under the caret (not at the view's corner), following it as the text grows and as the line scrolls horizontally? Does Return/a candidate commit it exactly once, Escape remove it with nothing inserted, and does clicking elsewhere or switching focus end it? Is nothing marked ever visible to Undo (one undo removes the whole committed phrase)? **Observed:**
- [ ] **CV14.** The blink: with the view focused and idle, is the caret on for half a second and off for half a second, solid straight after a key press, a click or an arrow, and unblinking when the window is inactive? Watch Activity Monitor or `top` for a minute with the view focused and idle: is the CPU effectively zero (two wakes a second, no display link)? **Observed:**
- [ ] **CV15.** Drag from the middle of the main view past its bottom edge, then its top, then sideways, and hold the pointer still outside: does it scroll at a speed that grows with the distance, extend the selection with it at the edge, stop at the file's ends, and stop at once when the button is released or the pointer comes back in? Does it feel the same on a ProMotion and a 60 Hz display? **Observed:**
- [ ] **CV16.** In the demo's diff hunk: does pressing the coloured bar of a removed (red) row and of an added hunk run the click callback (the demo has none: attach one to see it), and does a right click on either open the context menu you attached, while a right click in the text opens none and a press on the numbers beside a bar-less row still selects the line? Is the bar's click target comfortable (the column of the bar and four points towards the numbers)? **Observed:**
- [ ] **CV17.** (Find, record 229.) In a large file give the view a few hundred matches (assign `decorations.findMatches = buffer.snapshot().ranges(of: "let")` from a scratch app, the demo has no find bar) and scroll: are the matches readable behind the text in light and dark, is the current one (orange) clearly apart from the others (yellow), and is the selection still visible over a match? Does scrolling stay as smooth as without matches, with 10 000 of them? **Observed:**
- [ ] **CV18.** Press Command-G repeatedly (Control-G on Windows and Linux), then Shift-Command-G: does each press select the next (previous) match, wrapping at the ends, and does the view jump to centre a match that was far off screen in one step, with no flicker or intermediate scroll? With no matches does the key do nothing? Edit the text above a match: does its highlight stay on the same word? **Observed:**
- [ ] **CV19.** (Underlines, record 271, `CV-AM`, `CV-AN`.) Give a few ranges a `CodeStyle(underline: .wavy(red))` in the `.diagnostics` layer (and one straight, one dotted), on a Windows machine through SDL at scale 1, 2 and 1.25 (and on the Mac at 1 and 2): is the squiggle a tight, even wave 1.5 points either side of its centre line and 4 points per period, 1 point thick, sitting under the text like Zed's and not touching the next row's glyphs? Does it keep its phase (no shimmer) while you scroll sideways and up and down, look the same on two rows that start at different columns, and stay crisp at 1.25? Is a zero-width diagnostic in the middle of a line one character wide, and at a line's end one space wide past the last glyph? Is the dotted line's pattern steady when scrolling? **Observed:**
- [ ] **CV20.** (Text anchors, record 282, `CV-AQ`, `CV-AR`.) From a scratch app give a `CodeView` a `.popover(isPresented:attachmentAnchor: .range(word))` and a `.suggestionOverlay(isPresented:attachmentAnchor: .caret)`, at scale 1, 2 and 1.25: does the popover sit just above or below the word, centred on it, and the list just below the caret with its leading edge on it, with no gap or overlap at any scale? Type: does the list follow the caret without a visible lag, and does it flip above the line near the window's bottom? Scroll the word out of view: does the popover stay at the view's top or bottom edge, and come back to the word when it scrolls in? Press on the word: does the popover close and the caret land there? **Observed:**
- [ ] **CV21.** (Text hover, record 283, `CV-AS`.) From a scratch app give a `CodeView` `.onTextHover(delay: .milliseconds(300))` that opens a `.popover(isPresented:attachmentAnchor: .range(word))` on `.active` and closes it on `.ended`, on the Mac and on Windows (SDL): does resting on a word open the popover after a delay that feels like a tooltip's and not sooner, does moving across words before the delay open nothing, and does moving to another word with it open call `.moved` straight away? Move the pointer from the word to the popover: does it stay open for the trip (the gap is 8 points) and while you select text in it and scroll it, and close a moment after the pointer leaves it, without feeling sticky or abrupt? Does a press, a key, scrolling the wheel and Escape close it at once? Is the CPU at zero while the pointer rests (no display link)? **Observed:**
- [ ] **CV22.** (Per-view selections, record 329, `CV-AY`, `CV-AZ`; the demo's split arm, `METALUI_CODE_DEMO=1`.) Two views of one buffer, each with its own selection state. Click in one and then the other: does each keep its own caret? Type in the left: does the right's caret move with the text (and stay put when the typing is above it) without the right view scrolling? Press Command-Z in the right: does its caret jump to the change the left made, and does the left follow the text? Command-G with find matches in the right: does only the right scroll to the match? In the left, start an input-method composition (Japanese or Pinyin) and, from the right, make an edit by any means (a menu action, a programmatic change in a scratch app): does the composed text end up committed in the left at the caret, with no stuck underline? Is the shared-caret behaviour of two views with no state unchanged? **Observed:**
- [ ] **CV23.** (Inactive selection, record 331, `CV-BB`; the demo's split arm, `METALUI_CODE_DEMO=1`.) Select a word in the left view, then click into the right view: does the left's selection turn light grey (dark grey in dark mode) and the right's stay the accent colour? Click back: do they swap? With a selection in the focused view, click another app or press Command-Tab: does the selection go grey, and blue again when the window is key? Put the focus in a text field beside the view: does the view's selection go grey? Compare with the same in TextEdit or Xcode: same grey?
- [ ] **CV24.** (Chained text anchors, record 332, `CV-BC`, `CV-BD`.) From a scratch app give a `CodeView` a `.suggestionOverlay(isPresented:attachmentAnchor: .caret)` and, chained after it, a `.popover(item:attachmentAnchor: .range(word))` opened by `onTextHover`, then the same two in the other order. With both open: does the list sit under the caret and the popover on its word, neither displaced to the view's corner, and does typing move only the list? Press Escape: does only the popover close, and the second Escape reach your key handler? Rest on a word with only the list open, then leave the text: does the hover end at once (no grace), and with the popover open as well, does it wait a moment while you travel to the popover? **Observed:**
- [ ] **CV25.** (Several carets, record 344, `CV-BG`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) give a `CodeView` three carets on three visible lines (`selections = [...]`) and a fourth far below. Do three carets appear, and blink together, all on and all off, with no drift between them? Type a character: does it land at every caret and does the blink restart (all solid)? Make one of the selections a range: does it draw its highlight and no caret at its head (as Xcode)? Click another view or switch the window away: do all the highlights go grey, and back? Start an input-method composition (Japanese kana): is the underlined text drawn at one caret only, the other carets staying bars, and does committing insert at every caret? Does the view scroll only to the primary when you type? Compare with Xcode's multiple insertion points. **Observed:**
- [ ] **CV26.** (Motion and editing over several carets, record 345, `CV-BH`, `CV-BI`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) give a `CodeView` carets on five lines of different lengths (use ⌥-click once G4 lands, or set `selections`). Do the arrows, ⌥-arrows, Home, End and Page keys move every caret, wrap at line ends and merge carets that meet? Press ↓ through a short line and on: does each caret return to its own column (compare VS Code and Xcode)? Does Shift-arrow extend every selection? Type, Backspace, ⌥-Backspace, Return (indentation kept per line), Tab and Shift-Tab: does each land at every caret, is a run of typing one undo step, and does ⌘Z restore every caret? Copy with carets on three lines, then paste with three carets: one line each? Paste a two-line text over three carets: the whole text at each? Cut: does each caret's line go? Press Escape: do the extra carets disappear and the primary keep its selection; with one caret does Escape still reach your handler? Is typing at 10 000 carets (select every line) still smooth? **Observed:**
- [ ] **CV27.** (⌥-click and ⌥-drag, record 353, `CV-BK`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) with a `CodeView` of several lines of different lengths: ⌥-click on three lines, one after another. Does each add a caret (the last one the primary) and keep the others? ⌥-click on one of them: does it disappear, and does ⌥-clicking the only caret leave it? ⌥-drag down over lines including a short one and an empty one: does a column of selections follow the pointer, clamped to each line, replacing the earlier carets (compare Xcode and VS Code)? Drag up and to the left: do the heads sit left of the anchors and does typing land at every one? Hold the drag below the view: does it scroll and extend the column? With a `onTextClick(.primary)` handler, does ⌥⌘-click still add a caret and ⌘-click still call the handler? On Linux or Windows, does Alt-click reach the view (or does your window manager take it)? **Observed:**
- [ ] **CV28.** (Folded rows, record 354, `CV-BM`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) give a `CodeView` a `CodeFoldState` (`.foldState(state)`) over a 200-line file and fold a function (`state.fold(10..<30)`), a nested one inside a bigger one, and a range with a diagnostic marker (`CodeGutterMarker("!", severity: 2)`) in its body. Do the hidden rows vanish with no gap, the line numbers jump, and each header end in a `⋯` after its last character? Does the header's marker show the body's most severe one (compare Xcode's and VS Code's folded gutter)? Click the `⋯`: does the fold open without moving the caret? Press ↓ from the header and ↑ from the line below the fold: do they skip the hidden rows; ← at the start of the line below and → at the end of the header? Select a range spanning the fold with Shift-↓: does it extend over it without opening it? Scroll with the wheel: is the scrollbar proportioned to the shown rows, and does folding a range above the view keep the same text at the top? With VoiceOver on (macOS) or Narrator (Windows): is each `⋯` a button named "Folded lines a to b"? Does a fold change cost nothing visible (no flicker) on a 100 000-line file? **Observed:**
- [ ] **CV29.** (Fold chevrons, record 358, `CV-BN`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) give a `CodeView` a `CodeFoldState` with `foldableRanges` for a few functions, `.foldState(state)` and `.foldGutter()`. Does a two-character lane sit between the line numbers and the text, and do the text and numbers stay put as the pointer enters and leaves the gutter? Move the pointer over the gutter: do ▾ appear on the first line of each foldable range and go when it leaves (compare VS Code's `mouseover`)? Click a ▾: does the range fold, the chevron become a ▸ that stays visible with the pointer away, and the caret stay where it was? Click the ▸: does it open? Type a line above a foldable range: does its chevron move with it? With VoiceOver on, is each chevron a button named Fold line n or Unfold line n, valued expanded or collapsed? **Observed:**
- [ ] **CV30.** (Region cursors, record 368, `CV-BO`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) give a `CodeView` line numbers, a fold state with foldable ranges, `foldGutter()` and `onTextClick(modifiers: []) { _ in }`; fold a range. Move the pointer from the text to the line numbers and back, over a chevron, over the `⋯`, past a line's end and over a word: is it the I-beam over text and past line ends, the arrow over the gutter, the pointing hand over a chevron, the `⋯` and a word (only with the plain `onTextClick`; with the default ⌘ one a word shows the I-beam), with no flicker and no cursor change inside one region? Scroll sideways on a long line: does the gutter stay an arrow? Compare with Xcode and TextEdit. **Observed:**
- [ ] **CV31.** (Popover field focus, record 371, `CV-BW`, probe arm PF1 `docs/probes/swiftui-popover-focus.swift`.) In a scratch app present a SwiftUI `.popover` holding a `TextField` and NO `@FocusState`, on an UNLOCKED screen. Does the field become first responder as the popover opens (type at once: does the text land in it)? If yes, MetalUI's `popover` should seat focus on its first `TextField` (a follow-up). Run `/tmp/popover-focus` from the probe header and paste its output. **Observed:**
- [ ] **CV32.** (PF2.) Focus a `TextField` in the presenter, open the popover and dismiss it (click outside and Escape, in turn). Is the presenter's field first responder again (type: does the text land in it), and does its `@FocusState` read true? This is what `MN-AS` assumes. **Observed:**
- [ ] **CV33.** (PF3.) Put `.onKeyPress(.escape) { print("field"); return .ignored }` on the popover's `TextField` and press Escape with it focused. Does "field" print before the popover closes, or does the popover close without it? MetalUI today closes without (`escapeDismissesWithTheFieldFocused`); if SwiftUI runs the field's handler, record a divergence or reorder the stages. **Observed:**
- [ ] **CV34.** (Gutter tooltips, record 370, `CV-BT`.) In a scratch app give a `CodeView` two tagged `gutterBar` decorations and a `gutterMarker`, `gutterHelp { hit in "tag \(hit.tag ?? 0)" }` and a `.help("view")`. Hover a bar, wait: does "tag N" appear after about a second below the pointer? Move to the other bar: does the bubble hide and the new one appear after the delay? Move along one bar: does it stay? Hover the marker, then the text: does the marker answer, and the text show "view"? Compare with Xcode's gutter tooltips. **Observed:**
- [ ] **CV35.** (Change lane, record 375, `CV-BS`.) In a scratch app (or the code demo, `METALUI_CODE_DEMO=1`) give a `CodeView` line numbers, a fold state with `foldGutter()`, and from one owner `changeBar: .added(green)` on a few rows, `.modified(blue)` on others and `.deletedAbove(red)` on one, and from another owner a `gutterBar` over the same rows. Does a narrow lane appear between the numbers and the chevrons, with the author bar beside it on the same rows and the text moving only once when the first change bar arrives? Is the red mark a small triangle on the row's top edge pointing into the text (compare VS Code's gutter)? Click a green bar: is the whole run reported (a tooltip or a log in the handler), and does a click just outside the lane still hit? Fold a range with a change inside it: does the header show a blue bar? Does `changeLane(false)` hide the bars? **Observed:**
- [ ] **CV36.** (Snippet session, record 377, `CV-BQ`, `CV-BR`.) In a scratch app give a `CodeView` over a buffer with a code line and call `buffer.selectionState.insertSnippet(CodeSnippet(parsing: "for ${1:item} in ${2:items} {\n\t${3:body}\n}$0"), replacing: caret..<caret)` with the view `indentUsingSpaces(true).tabWidth(4)`. Does the first `item` appear selected with the others faintly tinted, the body indented by the line's indent plus four spaces? Tab through the stops: does each become the selection (tint moving off it), and does the last Tab put the caret after the `}` and remove every tint? ⇧Tab at the first stop on an indented line: does it outdent like a normal ⇧Tab? Insert with `${1:x}` twice (mirrors) and type: do both change together, and does Esc keep both carets while ending the tint, a second Esc leaving one? Click outside a placeholder: does the tint go? Undo right after the insertion: is the text gone and the tint with it? Compare with VS Code's snippet mode. **Observed:**

## SYM. Symbol images - SF Symbols in a MetalUI app (Alloy gap G3; record 230; rulings `SYM-A`..`SYM-O`; records 230 and 232; decisions `docs/superpowers/2026-11-07-symbol-images-decisions.md`)

*An agent cannot: the probe compares pixels of a drawing against `ImageRenderer` and the tests read the raster's texels, but how a symbol looks beside the same SwiftUI symbol, in dark mode and on a 1x display, and what VoiceOver says, are looks.*

- [ ] **SYM1.** Put `Image(systemName: "star")`, `magnifyingglass`, `doc.text`, `globe` and `xmark.circle.fill` at body, `.title` and 48 pt beside the same views in a SwiftUI app, at 1x and 2x: is the MetalUI symbol the same size and weight, and is the edge difference (divergence 227: up to a device pixel lower, slightly different edge coverage) acceptable? **Observed:**
- [ ] **SYM2.** Dark mode and a coloured `foregroundStyle`: do the default colour (theme text, not exactly `labelColor`), a red tint and `.hierarchical` on `doc.on.doc` read like SwiftUI's? **Observed:**
- [ ] **SYM3.** A symbol beside text in an `HStack(alignment: .firstTextBaseline)`: does it sit on the text's baseline like SwiftUI's (`star`, `chevron.right`, `doc.badge.plus`, whose box is narrower than its image)? **Observed:**
- [ ] **SYM4.** `.scaleEffect(2)` on a symbol: it is soft (divergence 229); is it tolerable for the Alloy icons? **Observed:**
- [ ] **SYM5.** VoiceOver on `Image(systemName: "doc.on.doc")`: "Copy, image"? A name outside the table (`bolt`) reads "flash" in lower case (divergence 228). **Observed:**
- [ ] **SYM6.** (Superseded by SYM7 once PR 2 is merged: before it, Linux and Windows drew nothing.) **Observed:**
- [ ] **SYM7.** The bundled Lucide icons (record 232; rulings `SYM-I`, `SYM-J`; divergences 230, 231). On the Linux VM and on Windows (SDL), draw `Image(systemName:)` for the 30 Alloy names at body, `.title` and 48 pt, regular and `.bold()`, light and dark, at 1x and 2x: are they crisp (strokes whole-pixel at 1x where the box allows), the same weight beside text as the macOS symbols, sat on the text's baseline in an `HStack(alignment: .firstTextBaseline)`, and is `play.fill` a solid triangle the size of `play`? Then `Icon.bundled("cpu")` under `.symbolRenderingMode(.hierarchical)` (monochrome, divergence 231) and a custom two-level `Icon` (secondary at half). **Observed:**
- [ ] **SYM8.** MetalCreator's toolbar symbols (record 279; ruling `SYM-Q`; divergence 230). On SDL (Linux VM and Windows), at 1x and 2x, draw `arrow.uturn.backward` beside `arrow.uturn.forward`, `square.and.arrow.up`, `plus.magnifyingglass`, `minus.magnifyingglass`, `sidebar.left`, `rectangle.lefthalf.inset.filled`, `rectangle.bottomhalf.inset.filled`, `house` and `camera` at body and 26 pt: are the glyphs recognisable as those SF symbols, is the redo the exact mirror of the undo, and do the two panels read as "left / bottom half filled" (a solid strip under the outline, no gap or bleed past the rounded corners)? Then a segmented `Picker` of `Image(systemName:)` segments: glyph centred, selected segment highlighted. **Observed:**

## SOC. Suggestion overlay and image types - a composer's list while typing, an image from the clipboard (Alloy gaps; record 234; rulings `SOC-A`..`SOC-H`; decisions `docs/superpowers/2026-11-07-suggestion-overlay-decisions.md`)

*An agent cannot: the tests drive a headless window; how the list looks over a real field, a real mouse press and a real clipboard are looks and platform facts.*

- [ ] **SOC1.** A `TextField` at the bottom of a window with a `.suggestionOverlay` of five rows (`ForEach` of `Button`s with a background): type `/` and keep typing, press up/down/Return/Esc with an `onKeyPress` that routes them: does the field keep its caret and blink, do the other keys type, does the list sit above the field and flip below when the window is dragged short? **Observed:**
- [ ] **SOC2.** Click a row with the mouse: does the row run and the field keep its caret (no focus ring flicker)? Click outside: does the list stay (the app owns it)? Scroll the wheel over a list in a `ScrollView`: does it scroll and not the view beneath? **Observed:**
- [ ] **SOC3.** VoiceOver: are the rows reachable as ordinary buttons beside the field, not announced as a popover? **Observed:**
- [ ] **SOC4.** Copy an image (a screenshot to the clipboard on macOS; an image from a browser on Linux; a snipping-tool capture on Windows) and read it with `Clipboard.readData(of: .png)` and `read(ImageData.self)`: macOS and Linux should answer PNG or TIFF; Windows is expected to list nothing (SDL does not translate `CF_DIB`). Drag a `.png` file and a browser image onto `dropDestination(for: URL.self)` and `(for: ImageData.self)`: the file is a `URL`, the browser image (macOS only) is `ImageData`. **Observed:**

## BM. Block Markdown - a streamed chat reply reads as paragraphs, lists, quotes, code and tables (Alloy gap G2; record 235; rulings `BM-E`..`BM-J`; decisions `docs/superpowers/2026-11-07-block-markdown-decisions.md`)

*An agent cannot: the tests read the accessibility tree, frames and glyph colours of a headless window, and count work; how the stream looks on screen at the bottom of a transcript, how the wheel feels over a block, what VoiceOver says and how the colours read in light and dark are looks. Run `METALUI_MARKDOWN_DEMO=1 swift run MetalUIDemo` (also under SDL).*

- [ ] **BM1.** Let the demo stream a reply (it starts on its own; "Stream another reply" streams more) while the window is pinned at the bottom: does the newest text appear without flicker, and does the bottom edge stay put (no jump when a paragraph wraps to a new line, a list starts, the fence opens and the table arrives)? Is the half-typed structure (a lone `-`, `#`, `|`) tolerable for a frame? **Observed:**
- [ ] **BM2.** Wheel vertically over the code block and over the table (wrapping on, the default): does the transcript scroll under the pointer? Switch "Wrap code" off: the block gets a horizontal scroller; does a horizontal wheel scroll the block, and does a vertical wheel over it scroll the transcript (since record 236 / `XS-F` it does; before, `BM-H` carried the transcript stopping while the pointer was over the block)? **Observed:**
- [ ] **BM3.** VoiceOver (macOS) over a reply: are headings read as headings (the level is not published), list items read in order (ordered markers read, bullets do not), the code block as a group named "swift" whose lines are readable, links as links, table cells in reading order? **Observed:**
- [ ] **BM4.** Click the link in the first paragraph: does it open `https://example.com` in the browser? **Observed:**
- [ ] **BM5.** Light and dark: the quote bar and text, the code box and the highlighter's colours, inline code spans, the table rules, the headings. Do the defaults read well, or does `MarkdownTheme()` need other tokens? **Observed:**
- [ ] **BM6.** (record 240, `BM-K`/`CB-S`) The demo's code blocks show a small copy glyph at the top right corner. Click it, then paste into another app (TextEdit, a terminal): is the whole block, every line and nothing else, what lands? Is the glyph legible on the box in light and dark, big enough to hit, and does the cursor/hover tell you it is clickable (it has no hover look; is that tolerable)? Do the code lines stay put when it is pressed? (record 248, `BM-L`) After a press the glyph turns into a checkmark for about 1.5 s and then back; is the swap noticeable but calm, the checkmark the same size and weight as the copy glyph, and does a second click during it keep the checkmark (restart) rather than flicker? VoiceOver: does it announce "Copied" after the press? **Observed:**

## XS. Per-axis wheel routing and the two-axis scroller - a code block in a transcript no longer eats the wheel (Alloy gap G5, PRs 1-3; records 236 and 237; rulings `XS-E`..`XS-G`; decisions `docs/superpowers/2026-11-07-two-axis-scroll-decisions.md`)

Run `METALUI_MARKDOWN_DEMO=1 swift run MetalUIDemo` with "Wrap code" off, on a trackpad and then a Magic Mouse. Nothing here is seen by the suite (momentum in particular: the probe could not deliver it).

- [ ] **XS1.** Over the code block, wheel vertically: does the transcript scroll under the pointer (it used to stop)? Scroll sideways: does the block scroll and the transcript stay? **Observed:**
- [ ] **XS2.** A diagonal two-finger swipe over the block that starts mostly sideways: does it stay with the block for the whole swipe and its glide, with no vertical drift of the transcript? Mostly vertical: does it stay with the transcript, with no sideways drift of the block? Compare with a SwiftUI `ScrollView` pair if in doubt. **Observed:**
- [ ] **XS3.** Scroll a tall block (or a tall inner list) to its end and keep going: does the transcript take over at the edge, mid-gesture too, and does the first swipe back go to the block again? **Observed:**
- [ ] **XS4.** A mouse with a plain wheel (and a horizontal wheel or shift): vertical over the block moves the transcript, sideways moves the block. **Observed:**
- [ ] **XS5.** On Linux/Windows (SDL): a touchpad and a wheel mouse do the same as XS1-XS4. **Observed:**
- [ ] **XS6.** (PR 2-3, record 237) `METALUI_LAZY_DEMO=1 swift run MetalUIDemo`, the "LazyVStack, both axes" pane: two-finger drag diagonally: does it move one axis at a time (the dominant one, locked for the whole swipe)? Both thumbs appear, each stopping short of the shared corner; the counter stays near the viewport plus overscan while the pane moves sideways. **Observed:**
- [ ] **XS7.** (`XS-S`, unmeasured) Scroll the two-axis pane vertically only: do BOTH thumbs light and fade together, or should only the vertical one? Compare with a SwiftUI two-axis `ScrollView` on a machine with overlay scrollers. **Observed:**
- [ ] **XS8.** (`XS-R`, unmeasured) Flick the two-axis pane mostly vertically and let it glide: does the momentum stay on the vertical axis (no sideways drift), as in SwiftUI? **Observed:**
- [ ] **XS9.** A two-axis pane nested in a vertical scroller: scroll to its bottom edge and keep going: the outer must NOT take over (a two-axis scroller swallows, `N9c`); a one-axis one does. **Observed:**
- [ ] **XS10.** Right-to-left (`.environment(\.layoutDirection, .rightToLeft)`) two-axis pane: opens at the right edge; sideways scrolling follows the fingers; vertical is unaffected. **Observed:**
- [ ] **XS11.** `scrollTo` and `.defaultScrollAnchor(.bottomTrailing)` on a two-axis pane land on both axes; `ScrollView([])` shows its content and scrolls nothing (does a wheel over it pass to an outer scroller, `XS-Q`?). **Observed:**

## TBS. Tab strip - an editor's closable, reorderable file tabs (Alloy gap G4; record 238; rulings `TBS-A`..`TBS-I`; decisions `docs/superpowers/2026-11-07-tab-strip-decisions.md`)

*An agent cannot: the tests read frames, rects and the accessibility tree of a headless window; how the strip looks beside a real editor, how a drag feels under a real mouse and what VoiceOver says are looks. Run `METALUI_TABS_DEMO=1 swift run MetalUIDemo` (also under SDL).*

- [ ] **TBS1.** Light and dark: does the strip read as a native editor tab bar (the selected tab the colour of the panel under it, hairlines between tabs, the title legible at 12 points, the unselected tabs quieter)? Hover a tab: is the wash visible but light? **Observed:**
- [ ] **TBS2.** Hover a clean tab and click the x; hover a dirty tab (the dot becomes the x) and click it; middle-click a tab. Does each close exactly the one under the pointer and leave the selection to the demo's handler? Does the x hover wash sit centred? **Observed:**
- [ ] **TBS3.** Drag a tab across its neighbours slowly and fast: does the accent bar track the landing edge, does the dimmed tab read as the one in hand, and does releasing reorder once? Drag within the tab and release: nothing. **Observed:**
- [ ] **TBS4.** With a dozen tabs, scroll the strip with a trackpad swipe (sideways) and with the wheel (vertical should scroll the page beneath, not the strip); press the demo's next-tab key at the end of the strip: does the selected tab glide into view? **Observed:**
- [ ] **TBS5.** VoiceOver: is the strip a group named Tabs, each tab a button announced with its title, selected state and "edited", and each x a "Close <title>" button? Is a real tab-group role missed? **Observed:**
- [ ] **TBS6.** Linux and Windows (SDL): the x is the bundled Lucide icon; is it crisp at 9 points beside the 12-point title? **Observed:**
- [ ] **TBS7.** (`TBS-N`, record 299) A `TabStrip` with `.stripBackground(.clear)` inside a glass bar: does the glass show through the bar with no band, the hairline still closing the strip? With `.selectedTabFill(.color(...))` and `.selectedTabShape(.capsule)`, is the pill the chosen colour and legible against the ink, light and dark, and does a material bar read as glass? **Observed:**
- [ ] **TBS8.** (`TBS-R`, record 429) With `.selectedTabShape(.capsule)` and `.selectedTabFill(.color(...))`, does the selected tab's x sit wholly inside the pill with clear space to the curve, balanced against the title's left padding, with its hover wash inside too? Same for `.roundedRectangle(radius: 6)`. Does the x keep its place when you select another tab, and does `.rectangle` look as before? **Observed:**

## HL. Model-driven tooltip - a graph canvas explains the socket under the pointer (MetalCreator gap; record 239; ruling `MN-AJ`; decisions `docs/superpowers/2026-10-02-menus-popovers-decisions.md`)

*An agent cannot: the tests read the shown text and the clock of a headless window; whether the bubble feels right while the pointer sweeps across many small targets, and where it lands next to the cursor, are looks.*

Run MetalCreator (or any app with a `.help { location in ... }` surface under `.allowsHitTesting(false)` children).

- [ ] **HL1.** Rest the pointer on a socket dot: does its tooltip appear after about a second, below the pointer? Slide to the next dot: does the old bubble vanish at once and the new one come after another second (no flicker, no stale text)? **Observed:**
- [ ] **HL2.** Move within one dot's hit area: does the bubble stay still while the pointer moves slightly (it does not follow, it is placed once)? **Observed:**
- [ ] **HL3.** Click a socket while its bubble shows (starts a wire): does it hide and stay hidden while you drag? On release over another socket, does that socket's text come back after the delay? **Observed:**
- [ ] **HL4.** Wheel/pinch over the canvas, then press a key: each hides it. Move off the canvas to a panel with its own `.help`: does the old one go and the panel's come after the delay? **Observed:**
- [ ] **HL5.** (`MN-AJ` item 6, unmeasured) With a bubble showing, move the pointer out of the window entirely: does it stay up? (It does by the code; if it looks wrong, add `.pointerExited` to the hide arm.) **Observed:**

## MIP. A `Menu` opened from code - a composer's `/model` opens the model menu (Alloy gap G9; record 241; ruling `MN-AK`; decisions `docs/superpowers/2026-10-02-menus-popovers-decisions.md`)

*An agent cannot: the suite drives a headless platform that answers `presentMenu` at once; whether a real `NSMenu.popUp` opened from the frame's tail tracks properly is a look. There is no demo: the menus demo's tree sits at the 1 MB thread budget (`everyProductionTreeBuildsOnAOneMegabyteThread` went SIGBUS with one extra section), so build a throwaway app (`metalui new`) with `@State var open = false`, `Button("Open model menu") { open = true }` and `Menu("Model", isPresented: $open) { Button("Sonnet") {}; Button("Opus") {} }`, on macOS and under SDL.*

- [ ] **MIP1.** macOS: press "Open model menu" (mouse, then Space on the focused button). Does the native menu open below the "Model" label exactly as a click on "Model" does, the app staying responsive, no second menu stacking and no hitch or flicker in the frame that opened it (`popUp` is modal inside `beginFrame`; `MN-AK` item 8)? Choose an item, then open again, then dismiss with Escape and with an outside click: does it open every time? **Observed:**
- [ ] **MIP2.** SDL (Linux/Windows): the same; the drawn panel opens below the label, Escape and an outside click close it, and the next press of the button opens it again. **Observed:**
- [ ] **MIP3.** With the menu open, hover items and open nothing else; click the "Model" label itself: does it behave as a click on any pull-down (closes on SDL, re-opens on macOS)? **Observed:**

## EC. The caret after an external text change, the offsets binding, a paste destination under a focused field (Alloy gaps G11 and G10; record 242; rulings `SL-P`, `SL-Q`, `CB-T`; decisions `docs/superpowers/2026-10-12-text-selection-decisions.md`, `docs/superpowers/2026-10-14-clipboard-types-decisions.md`)

*An agent cannot: the tests type through the headless window and read the text; where the caret is drawn after the change, whether the reveal scrolls a long editor to it and a real clipboard's image reaching a destination are looks. Run any app with a `TextEditor` whose text a button rewrites (the Alloy composer is the real case).*

- [ ] **EC1.** Focus a `TextEditor` and a `TextField` mid-text, then rewrite the bound text from a button (a longer text, a shorter one, an appended mention). Is the caret drawn at the end of the new text on the very next frame, not at the old offset for one frame? Does typing continue there? **Observed:**
- [ ] **EC2.** In a tall `TextEditor` scrolled to the top, append text from code past the visible area: does the editor scroll to the caret at the end? **Observed:**
- [ ] **EC3.** With a selection binding attached (`selection:` or `selectedOffsets:`), repeat EC1: the caret stays where the binding says (clamped), as SwiftUI's does. **Observed:**
- [ ] **EC4.** Copy a screenshot (image only) and press the paste key in a focused `TextEditor` under a `pasteDestination(for: ImageData.self)`: does the destination run and the text stay unchanged? Copy text and paste: does the text arrive? Copy a Finder file (a URL) under an `ImageData`-only destination: text of the path or nothing, never an image? **Observed:**

## TBH. Hidden title bar with an app-chosen band and buttons' inset (MetalCreator gap AS-a; record 249; ruling `AS-R`; decisions `docs/superpowers/2026-10-08-app-shell-decisions.md`)

*An agent cannot: the tests move the real buttons of a window that is never key and never full screen and read their frames; key changes of an active app, full screen enter and exit, a live drag-resize and how it looks are human. Run `METALUI_CHROME_DEMO=1 swift run MetalUIDemo` and the window opens with a 68-point band and the buttons at x 27; the "Title bar metrics" button switches it.*

- [ ] **TBH1.** The three traffic lights are vertically centred in the 68-point band, the close button's left edge about 27 points from the window's left (the system's is about 9), the spacing between the three as in a normal window. Hover them (the symbols appear) and click minimise and zoom. **Observed:**
- [ ] **TBH2.** Click another window and back, three times: the buttons stay where they are, grey when inactive and coloured when active, with no jump. **Observed:**
- [ ] **TBH3.** Drag the window's edge and corner slowly for several seconds (a live resize), including over a very narrow width: the buttons do not flicker or jump to the system position, even for one frame. **Observed:**
- [ ] **TBH4.** Enter full screen (green button or ctrl-cmd-F): the system lays the buttons out in the menu-bar reveal as for any window, and `titleBarInsets` reads zero (the demo's band disappears). Move the mouse to the top to reveal them. Exit: the buttons return to centre y 34, x 27 with no stray frame. **Observed:**
- [ ] **TBH5.** Press the demo's "Title bar metrics" button off and on: off gives the system layout (small band, buttons at the corner), on gives the 68 band again, the bar below the buttons growing and shrinking with it. **Observed:**
- [ ] **TBH6.** Set the system appearance to dark and repeat TBH1 and TBH4: the band's backdrop and the buttons read correctly in a dark window. **Observed:**
- [ ] **TBH7.** Change the window title from the demo's button while the window is key and not: the buttons do not move. **Observed:**
- [ ] **TBH8.** (record 401, `AS-U`) With the demo window open, drag-resize it slowly from each of the four corners and each of the four edges, then quickly back and forth, for several seconds each; also resize with the window's green button's zoom and with a window-snapping gesture if available. The three buttons must not move at all (not for one frame, not 20 points higher or left): watch them against a fixed point, or record the screen and step through it frame by frame. A real drag is not something an agent can do; the tests step `setFrame` on an off-screen window. **Observed:**



## VT. A vertical `TextField` - the composer (Alloy gap G18; record 255; rulings `VT-D`, `VT-E`, `VT-F`; decisions `docs/superpowers/2026-11-09-vertical-text-field-decisions.md`)

*An agent cannot: the tests drive the headless window and read the field's height, its stored scroll and the target; how the window routes a real trackpad's wheel to a focused field and its outer scroll view, how an unfocused field looks and the clip's edge are looks. Build any app with `TextField("Message", text: $draft, axis: .vertical).lineLimit(1...8).onSubmit { send() }` inside a `ScrollView`.*

- [ ] **VT1.** (assumption H1, divergence 236) Type or paste a dozen lines so the field scrolls inside itself, click into it and roll the wheel or trackpad: does the text scroll under the pointer, and at its first or last line does the outer `ScrollView` take over without a hitch? Click outside it and roll over it: does only the outer view move? **Observed:**
- [ ] **VT2.** (assumption H2, divergence 236) Scroll the field's text with the wheel, click another field, look at the first one: does it show its first lines (not the lines you scrolled to), as SwiftUI's does? Click back in: does it come back at the caret? **Observed:**
- [ ] **VT3.** (the 2-point clip, divergence 236) With the field overflowing and focused, are the glyphs of the top and bottom line cut a little inside the border (about 2 points) and not at the border or beyond it? No scroll indicator is drawn. Check `.textFieldStyle(.plain)` too. **Observed:**
- [ ] **VT4.** Return sends (the draft is submitted once and not changed), Shift-Return and the keypad Enter too; Option-Return and Control-Return add a line break. Cmd-Return does nothing. On Linux or Windows: Enter sends, Shift-Enter sends, Alt-Enter adds a line break, Ctrl-Enter is left to the app. **Observed:**
- [ ] **VT5.** Typing the eighth, ninth and tenth line grows the field one line each up to eight and then keeps the caret in view as it scrolls, with no flicker of the field's height. Delete back: it shrinks one line at a time down to one. **Observed:**
- [ ] **VT6.** Replace the text from code (a button that clears it, one that sets a long text): the field shrinks to one line on clear; on a long text it shows the end with the caret there (SwiftUI does not scroll, divergence 235). **Observed:**

## WB. Window container background (Alloy gap G40; record 285; rulings `WB-A`..`WB-I`; decisions `docs/superpowers/2026-11-13-window-backdrop-decisions.md`)

*An agent cannot: the tests read the effect view, its material, blending and state, and the window's flags on an unordered window, and the headless window's requests; what the compositor draws behind a real window, how each material level compares with SwiftUI's, and Reduce Transparency and inactive looks need the screen. Run `METALUI_CHROME_DEMO=1 swift run MetalUIDemo` and press "Window backdrop".*

*Re-run WB1..WB3 after record 444 (`WB-I`): the effect view now sits in a container content view, no longer in the frame view; the look should be unchanged, and a run from Xcode should log no `adding an unknown subview` warning.*

- [ ] **WB1.** With the backdrop on, is the desktop (move a bright window behind it) visible **blurred** through the window, behind the bar and the text, with the bar's own surface still opaque? Compare the look with a SwiftUI window using `.containerBackground(.regularMaterial, for: .window)`: is the blur strength and tint close (the level mapping of `WB-B` is unmeasured; note which level, if any, looks wrong)? **Observed:**
- [ ] **WB2.** Turn the backdrop off and on three times: the window goes back to the ordinary opaque look when off, with the title bar, shadow and corners unchanged, and the content does not jump or flicker. **Observed:**
- [ ] **WB3.** Make the window inactive (click another app): the blur loses its vibrancy as a system window does (`.followsWindowActiveState`, `WB-E`); click back: it returns. **Observed:**
- [ ] **WB4.** System Settings > Accessibility > Display > Reduce Transparency on, with the backdrop on: the window background is a flat opaque light grey (dark: dark grey) with nothing showing through, both immediately and after toggling the demo button; off again: the blur returns without relaunching. **Observed:**
- [ ] **WB5.** Switch the system between light and dark with the backdrop on: the material follows the scheme. **Observed:**
- [ ] **WB6.** On Linux or Windows (SDL), with the backdrop on: the window is a flat opaque grey, no desktop shows (divergence 241), and light/dark follows the scheme. **Observed:**

## CMG. Content under a glass bar - tabs and a header over a code view, a composer over a chat (Alloy gap G43; record 287; rulings `CMG-A`, `CMG-C`, `CMG-D`, `CMG-E`; decisions `docs/superpowers/2026-11-13-content-margins-decisions.md`)

*An agent cannot: the tests drive the headless window and read positions and drawn quads; whether the content really shows through a translucent bar, how the inset thumb looks and whether a reveal feels right are looks. Build a window whose root is a `ScrollView` of 40 rows under a 44-point glass bar (`.glassEffect`) at the top and a 60-point one at the bottom, with `.contentMargins(.top, 44, for: .scrollContent)` and `.contentMargins(.bottom, 60, for: .scrollContent)`.*

- [ ] **CMG1.** At the top the first row starts just below the top bar; scroll down a little: do the rows pass visibly **under** the translucent bar (blurred, not cut off at its edge)? At the very end the last row stops just above the bottom bar, fully readable. **Observed:**
- [ ] **CMG2.** Add `.contentMargins(.vertical, 44, for: .scrollIndicators)` and scroll: the thumb stays between the bars, never under them, and its travel feels proportional. Without it, is the thumb drawn under the bars (as SwiftUI's is)? **Observed:**
- [ ] **CMG3.** A button that calls `scrollTo(row, anchor: .top)` and one with `.bottom`: the row lands just below the top bar and just above the bottom one, not under either. **Observed:**
- [ ] **CMG4.** With `defaultScrollAnchor(.bottom)` and a bottom bar that grows as you type (a multi-line composer), the last row stays just above the bar as it grows and shrinks, with no jump and no frame where it is hidden behind it. Scroll up a little first: the rows in view do not move while the bar grows. **Observed:**
- [ ] **CMG5.** (PR 2, `CodeView`) A caret moved to the first or last visible line by the arrow keys, and a find (Cmd-G) that lands near an edge, reveal the line outside the bars, never behind one. **Observed:**


## BR. Capsule shapes for controls (Alloy gap G46; record 294; rulings `BY-L`, `BY-M`, `SD-E`, `TBS-M`; decisions `docs/superpowers/2026-10-31-styles-decisions.md`, `2026-11-01-segmented-dark-decisions.md`, `2026-11-07-tab-strip-decisions.md`)

*An agent cannot: the tests read the radii of the drawn rects, the glass records and the ring; whether the pills look right, in both schemes, is a look. Build a window with a bordered, a prominent and a glass `Button`, a `Menu`, a menu `Picker`, a segmented `Picker` and a `TabStrip`, each once without and once with `.buttonBorderShape(.capsule)` (and `.segmentedPickerShape(.capsule)`, `.selectedTabShape(.capsule)`), in light and dark.*

- [ ] **BR1.** A bordered and a prominent `Button` under `.buttonBorderShape(.capsule)`: the fill, the 1-point border and the pressed wash are one clean pill with fully round ends and no square corner showing at the ends; the label is not crowded by the curve (the padding is unchanged; if it is, say so). Press and hold: the wash follows the pill. Tab to it: the 2-point focus ring is a pill too. **Observed:**
- [ ] **BR2.** `.roundedRectangle(radius: 10)` and `.circle` (a square icon button): the corners are 10 and a true circle. Without the modifier every control looks as it did. **Observed:**
- [ ] **BR3.** `.glass` and `.glassProminent` under `.roundedRectangle`: the glass is a rounded rectangle (not a pill) and its highlight and lift on press follow the shape; under `.capsule` it is unchanged. **Observed:**
- [ ] **BR4.** A `Menu` and a menu `Picker` under `.capsule`: pill buttons, the pull-down still opens anchored under them; the plain, borderless and link buttons and the radio-group picker do not change. **Observed:**
- [ ] **BR5.** A segmented `Picker` under `.segmentedPickerShape(.capsule)` (and `.buttonBorderShape(.capsule)` alone, which must not change it): the track and the selected segment are pills and the selected segment keeps its hairline edge; in dark the thumb is lighter than the track. A `TabStrip` under `.selectedTabShape(.capsule)`: the selected tab is a pill inset in the bar, the hover wash too, no tab dividers; the default strip is unchanged. **Observed:**

## OG. A project tree - a content `List` of folders and files in `.sidebar` rows (hierarchical lists, Alloy's project tree; records 314, 315 and 317; rulings `OG-A`, `OG-B`, `OG-E`, `OG-F`, `OG-G`, `OG-H`, `OG-J`, `OG-L`, `OG-M`, `OG-N`, `OG-P`; decisions `docs/superpowers/2026-11-15-outline-disclosure-decisions.md`)

*An agent cannot: the tests read geometry in points, hit regions and the drawn quads; the highlight COLOUR, the chevron's look and whether the reveal feels right need the screen, and SwiftUI's sidebar selection colour was never measured (the probe's snapshot of the selected row was opaque black). Build a window holding a `ScrollView` over `List(tree, children: \.kids, selection: $sel) { Text($0.name) }` for a tree three levels deep (a few folders, each with files), and beside it, in a second window, the same tree as a SwiftUI `List(tree, children: \.kids, selection: $sel)` with `.listStyle(.sidebar)`; light and dark.*

- [ ] **OG1.** Select a row in each: is the MetalUI highlight (the tint, else the accent; inset 10 from each side, 8 point corners, the row's full 32 points) close to the SwiftUI one in colour and shape, in a key window and in a window that is not key (the probe measured only the shape)? Note the colour you see for SwiftUI in both states. **Observed:**
- [ ] **OG2.** The disclosure chevrons (MetalUI: the secondary level, a glyph swap, 5 x 8 right and 8.5 x 5 down at the probe's position): is their grey, weight and size close to the SwiftUI sidebar's, in light and dark? Collapse and expand a folder: does the glyph change at once as SwiftUI's does? **Observed:**
- [ ] **OG3.** Click a folder's chevron: it toggles and the selection does not move. Click its name: it selects and does not toggle. ↑ and ↓ move one visible row at a time, past a collapsed folder's children, and the row you land on scrolls into view when it is off screen (nearest edge). Collapse a folder holding the selected file: nothing is highlighted, the next ↓ selects the first row and ↑ the last, as in SwiftUI. **Observed:**
- [ ] **OG4.** Layout against SwiftUI side by side: rows 32 points, the first row 10 below the top, labels at 25 / 37 / 49 points for depths 0 / 1 / 2, a file next to a folder aligned with the folder's name (it keeps the chevron's space). **Observed:**
- [ ] **OG5.** Expand a deep folder from code, select a file in it and `scrollTo` it in one go (a "Reveal" button): the row is on screen with the folder open as soon as the window redraws, with no intermediate frame showing it off screen or the folder closed (divergence 1085: SwiftUI itself does not manage this). **Observed:**
- [ ] **OG6.** VoiceOver on a content `List` of folders and files (macOS, Control-Option-arrows): the list reads as an outline and each row as an outline row with its level ("level 1", "level 2") and, on a folder, expanded or collapsed; VO-Shift-arrows or Control-Option-Right on a collapsed folder's row expands it, Left collapses it, and the rows it discloses are read as its children; a folder's row offers the disclosure triangle inside its cell and pressing it (VO-Space) toggles the folder. With the list disabled none of that acts. Compare with the same tree in SwiftUI (`List(_:children:)`). **Observed:**
- [ ] **OG7.** Orca on Linux (SDL, the `AccessKit` trait): the list is a tree, each row a tree item that announces its level and expanded or collapsed state; Right and Left on a tree item expand and collapse it (AT-SPI expand and collapse), and the folder's rows are read nested under it. A folder scrolled out of the window leaves its visible children hanging under the tree. **Observed:**
- [ ] **OG8.** Narrator on Windows (SDL, the `AccessKit` trait): the same as OG7 through UI Automation: a tree with tree items at the right level, the expand/collapse state announced, and Narrator's expand and collapse actions toggling the folder. **Observed:**
- [ ] **OG9.** A secondary click on a row of a list with `.contextMenu(forSelectionType: String.self, menu:, primaryAction:)` (macOS, a real right-click and, separately, a control-click): the menu opens for that row, and the probe's one unmeasured half, whether AppKit selects the row under a real right-click first, is what you see: MetalUI never selects on a secondary press (`OG-N`), SwiftUI's `NSOutlineView` may; note which, and whether the menu's set was the clicked row or the selection. Then double-click a file row (it selects, the action runs once, a folder row does not open or close) and press Return with a row selected (the action runs with it, a folder does not toggle). Mark the checkbox with what SwiftUI showed beside it.
- [ ] **OG10.** `METALUI_OUTLINE_DEMO=1 swift run MetalUIDemo` (a content `List` over 100 000 paths, 8 x 25 x 500, the first folder of the first open): scroll the list hard with the trackpad and the scroll bar, then leave the window alone and watch its CPU in Activity Monitor; open and close a folder of 500 files; press "Rename first file", "Add a file" and "Expand top level" (each shows at the next frame; the first two on the first open folder). Is the scroll as smooth as a 100-row list, does the window use no CPU while nothing moves, and does each button show its change at once (the Expand button walks the whole tree once, 8 folders of 25, so it is the one that may stutter)? Note the frame rate you see while scrolling and the idle CPU. **Observed:**
- [ ] **OG11.** Expand and collapse a folder with a chevron click and with the arrow keys, in a MetalUI content list and in the same tree in Finder's sidebar or Xcode's navigator (SwiftUI `List`): do the rows below slide over about a quarter of a second with the same quick start and soft landing (MetalUI: CSS `ease`, fitted to the probe's first 90 ms only)? Do the new rows fade in and, on collapse, do the old rows fade out where they were as the rows below slide up? Turn Reduce Motion on: only a cross-fade, no slide. A write from code with no animation (a button setting the binding) must snap in both. **Observed:**

## HS. Split view dividers as accessibility elements (Alloy; record 324; ruling `HS-K`; decisions `docs/superpowers/2026-10-30-split-view-decisions.md`; probe `docs/probes/swiftui-split-divider-ax.swift`)

*An agent cannot: the tests read the published tree and the AppKit and AccessKit attributes; what VoiceOver does with a splitter (its keyboard resize, what it speaks) needs a person with VoiceOver on.*

- [ ] **HS1.** macOS, VoiceOver on, a MetalUI `HSplitView` of three panes, beside a SwiftUI `HSplitView` of the same: move the VoiceOver cursor onto a divider. Does it read "splitter" with a value (the pane's width in points) and the same orientation hint? Interact with it (VO + Shift + Down) and use VoiceOver's resize keys (VO + Shift + arrows, or Up and Down in the interaction): does the divider move in MetalUI as it does in SwiftUI, by the same step, stop at the panes' minimums, and is the new value spoken? SwiftUI's splitter offers no increment or decrement (the probe), so whatever VoiceOver sends must be a value write. **Observed:**
- [ ] **HS2.** Linux (Orca) or Windows (Narrator), the `AccessKit` trait: a divider is announced as a splitter (a separator-like control) with its value; the screen reader's set-value or arrow control moves it within the panes' limits; a divider of two fixed panes is announced as unavailable. **Observed:**


## TRM. The terminal's key capture (Alloy gap 3; record 338; rulings `TRM-D`, `TRM-U`..`TRM-Y`)

*An agent cannot: the tests drive `Window` over a fake platform; whether AppKit offers a key to the window before the key-view loop or the menu, what the input context does with Option, and an input method's behaviour need a real window and a person at the keyboard. Use a window with a focused `keyCapture(optionAsMeta: true)` layer that logs every key it hears (the terminal demo once it exists, else a throwaway `onKeyPress` that returns `.handled`).*

- [ ] **TRM1.** macOS, the capture layer focused: press ⌃Tab, ⌃⇧Tab, ⌘Q (not excepted), ⌘W, ⌘H, ⌘Space and F10. Does the layer hear each (the log shows it) and does the main menu or the key-view loop stay out of it (the app does not quit, the window does not close, focus does not leave)? Then make the layer answer `.ignored` and press ⌘Q: the app quits. **Observed:**
- [ ] **TRM2.** macOS with `optionAsMeta: true` and a US layout: ⌥e then e logs two keys with `e` (no dead-key accent), ⌥b logs `b` with the option modifier (not the letter from the Option layer), and the character palette (⌥ plus the Fn key) does not open. Focus a plain `TextField` outside the layer: ⌥e then e types the accent again. **Observed:**
- [ ] **TRM3.** macOS with a Japanese or Chinese input method and a focused text target inside the capture layer: while a composition is underlined, Return, arrows and space go to the input method, not the capture handler; after the commit, capture hears keys again. On Linux (X11 and Wayland, SDL) and Windows: Alt+letter reaches the handler as a key with the option modifier and types no text when `optionAsMeta` is on. **Observed:**
- [ ] **TRM4.** macOS (Menlo or SF Mono) at scale 1 and 2, a `TerminalView` running a shell: do box-drawing lines, `ls --color`, vim's status line and a powerline prompt look continuous (no seams between cells), is the text sharp and the cursor on the cell grid, and does a window resize snap to whole cells with `stty size` following? **Observed:**
- [ ] **TRM5.** Focus the view, run `printf '\e[5 q'` (blinking bar): does it blink at about once a second, stop blinking and stay solid 30 s after the last output, and start again on output? Click another control: does the cursor become a hollow block with no blinking and no CPU use (Activity Monitor)? Make the window inactive: hollow as well? **Observed:**
- [ ] **TRM6.** `yes | head -100000` and `cat` of a large file in the view: does it stay responsive and keep up with the output (a surface-only frame per display frame, no beach ball), and does the selection highlight read well in the default palette? **Observed:**
- [ ] **TRM7.** macOS, a `TerminalView` running a shell, with a Japanese (Kana) and a Chinese (Pinyin) input method: type a word. Is the marked text underlined at the cursor, in the cell grid, with the candidate window directly under it (and on the right edge of a wide character, not mid-cell), is nothing sent to the shell until the candidate is chosen, and does Return or Esc while composing go to the input method? After the commit, does the text appear once and do keys reach the shell again? **Observed:**
- [ ] **TRM8.** macOS, `optionAsMeta: true`: in a shell with readline, does ⌥B and ⌥F move by word, ⌥. insert the last argument, ⌥Backspace delete a word, and ⌥E not start a dead-key accent? With it off, does ⌥E then E type an accent and ⌥Arrow still move by word? Is ⌘K or another menu shortcut still run by the app, and ⌘Q quit? **Observed:**
- [ ] **TRM9.** Paste into a shell: ⌘V on macOS (and Edit > Paste), Ctrl+Shift+V on Linux and Windows. With bracketed paste on (zsh, fish, vim insert mode) does a multi-line paste arrive as one block that is not run, and with it off (`printf '\e[?2004l'`) as typed lines? Does a clipboard holding an escape sequence (`printf '\e[31mred'`) paste with the ESC removed? On Linux and Windows is Ctrl+V still the shell's literal-next? **Observed:**
- [ ] **TRM10.** `printf '\e[?1004h'; cat` then click another control and back (and make the window inactive and active): does `^[[O` appear on losing focus and `^[[I` on gaining it, and nothing with the mode off? In vim with `FocusGained` autocommands does it fire? Does the cursor stop blinking after 30 s idle and start again on the next keystroke? **Observed:**
- [ ] **TRM11.** macOS, a shell in the view: drag over text (selects, both end cells), ⌥-drag (a rectangle), double-click a path or URL (whole word), triple-click (the line), ⇧-click (extends the nearer end), click (clears). ⌘C then paste elsewhere: is it the selected text? Drag past the bottom and top edge with scrollback: does it scroll at a pleasant pace and stop on release? **Observed:**
- [ ] **TRM12.** Hold ⌘ (Ctrl on Linux and Windows) over a URL or `file:line` your `onLink` recognises: does it underline, show the pointing hand, and does ⌘-click open it? Release ⌘, leave the view: does it clear? `printf '\e]8;;https://example.com\a link \e]8;;\a\n'` the same. **Observed:**
- [ ] **TRM13.** `htop`, `vim` with `:set mouse=a`, `less` (mouse on) and `tmux` with mouse on: clicks, drags, the wheel and (htop) hover behave as in Terminal.app; ⇧-drag selects text locally. **Observed:**
- [ ] **TRM14.** Scroll a long `cat` with a trackpad and a wheel mouse: is a notch about three lines and a trackpad one-to-one? In `vim` and `less` (alternate screen, no mouse mode) does the wheel move the text? Does output while scrolled back keep the view? **Observed:**
- [ ] **TRM15.** macOS, a shell in a `TerminalView` that is not focused (click another control first): does a click, a drag-select, a ⌘-click on a URL and a click inside `vim` with `:set mouse=a` each focus the terminal (the cursor turns from a hollow to a solid block) and still do their usual job? Does a click on another control move focus away? With `cursorStyle: TerminalCursorStyle(shape: .bar, blinking: false)`: is the prompt cursor a bar; does `printf '\e[2 q'` make it a block, `printf '\e[0 q'` and `reset` bring the bar back, and does changing the parameter in a running app redraw the cursor? **Observed:**
- [ ] **TRM16.** On a real Linux keyboard (X11 and Wayland sessions) and a Windows one, a shell in a `TerminalView` running `cat -v` (or `showkey -a`): press Insert, F13-F20 if the keyboard or a remapper has them, and Shift+Insert; ⌃Space and ⌃` (each should print `^@`); the keypad digits, `/ * - + .` and Enter with Num Lock on (the digits, once each, and Enter `^M`; no doubled characters), then `printf '\e='` (application keypad): does keypad Enter now print `^[OM`, and do the digits still print as digits (the accepted limitation)? Num Lock off: do the keypad keys act as End, Home, the arrows, Insert and Delete (`^[[F` and so on, not digits)? **Observed:**
- [ ] **TRM17.** macOS, `METALUI_TERMINAL_DEMO=1 swift run MetalUIDemo`, then `vim` on a file: does the editor draw its full screen (status line, `~` lines, colours with `:syntax on`), do hjkl, arrows, `i`, Esc, `:wq` and ⌃F/⌃B work, is the cursor shape right per mode (`:set t_SI=...` or the default block), and does the window title follow vim's title? After `:q`, is the shell screen restored with its earlier output intact? Does `less` on a long file page with space, b, `/search` and `q`, and restore the screen? **Observed:**
- [ ] **TRM18.** `htop` (or `top`) in the demo: does it redraw about once a second with no flicker or torn rows, do its colours and bar graphs draw (box-drawing and block characters continuous), do F-keys and the mouse (click a row, wheel) work, and does resizing the window re-layout it? Is the CPU use of the demo reasonable (Activity Monitor) and near zero once `htop` is quit and the shell idles? **Observed:**
- [ ] **TRM19.** The demo with a Japanese (Kana) and a Chinese (Pinyin) input method at a shell prompt and inside vim insert mode: marked text underlined at the cursor cell, candidate window beneath it, nothing sent until commit, the committed text arriving once; does the wide-character cursor cover two cells? **Observed:**
- [ ] **TRM20.** macOS, VoiceOver on, the demo focused: does VoiceOver announce a text area named after the window title (or "Terminal"), and does reading it (VO + A, or VO arrows into the area) give the visible rows' text with no trailing spaces? Run `ls` and `date`: is the new output readable on the next read, without the app rebuilding (a value-changed notification, not a flood)? Does typing at the prompt stay responsive with VoiceOver running? The cursor position is not exposed (`TRM-BH`): note whether VoiceOver's reading is usable anyway. On Linux (Orca) or Windows (Narrator) with the `AccessKit` trait: the same. **Observed:**
- [ ] **TRM21.** The demo's window: does it open at a sensible size with a login-style shell in the home directory, does `echo $TERM` print `xterm-256color`, does `exit` leave `[process ended]` and an idle window (no CPU), does a window resize update `stty size`, and do ⌘Q and ⌘W still quit and close? **Observed:**
- [ ] **TRM22.** macOS and a real Linux keyboard (X11 and Wayland), a shell in a `TerminalView` with Num Lock on: in `vim` (insert mode, then `:set nocompatible` and an application keypad, e.g. `printf '\e='` first) do the keypad digits, `/ * - + .` and Enter send the application sequences (`cat -v` prints `^[Op`..`^[Oy`, `^[OM` for Enter) while `printf '\e>'` brings back plain digits; in `htop` and `mc` do the keypad keys act as the program's keypad bindings (mc: keypad `+`, `-` and `*` select, unselect and invert files); does moving focus to another field and typing a keypad digit there still type the digit, and returning to the terminal restore the application keys; with an input method active (marked text composing), does the keypad still pick candidates? **Observed:**
- [ ] **TRM24.** (`TRM-BO`) A shell in a `TerminalView` that has printed a URL the host's `onLink` (or an OSC 8 link) recognises: on macOS rest the pointer on the link and press and release ⌘ without moving it; on Linux and Windows the same with Ctrl. Does the pointer become the pointing hand while the modifier is held and the underline appear, and go back (underline gone) on release, with no pointer move? Does holding ⌘/Ctrl over plain text change nothing? Does ⌘/Ctrl-click still open the link? On Linux/Windows, is the release of Ctrl seen (SDL's modifier set on a modifier key up)? **Observed:**

## SCF. SecureField - VoiceOver and secure keyboard entry (Sift's gap G1; record 393; rulings `SCF-B`, `SCF-C`, `SCF-E`, `SCF-F`; decisions `docs/superpowers/2026-11-19-secure-field-decisions.md`; probe `docs/probes/swiftui-secure-field.swift`)

*An agent cannot: the tests record the platform hook and read the published tree; whether the system's secure input is really on (the menu bar's lock, another app's event monitor), what VoiceOver speaks and what an input method does need a person at a real Mac.*

- [ ] **SCF1.** macOS, `METALUI_TEXT_INPUT_DEMO=1 swift run MetalUIDemo`: click the "Password" field and type `hunter2`. Seven bullets are drawn, the caret moves one bullet per arrow press, ⌥← goes to the start, ⌘A selects all the bullets. In another Terminal window run `ioreg -l -w 0 | grep SecureInput` (or `ioreg -l | grep kCGSSessionSecureInputPID`): while the field is focused the demo's PID is listed, and after clicking another field, after ⌘Tab to another app and after closing the window it is not. **Observed:**
- [ ] **SCF2.** Same field with text: ⌘C and ⌘X do nothing and the Edit menu's Cut and Copy are greyed; paste a copied word with ⌘V (Paste is enabled) and it inserts as bullets; ⌘Z undoes the paste. Does anything you copy from the field reach the clipboard (try pasting into TextEdit after ⌘A, ⌘C)? It must not. **Observed:**
- [ ] **SCF3.** VoiceOver on, focus the field: it is announced as a secure text field (compare with a SwiftUI `SecureField`, the probe's arm `A`), its value reads as bullets or "blank", never `hunter2`; typing speaks nothing of the typed text. On Linux (Orca) and Windows (Narrator), the AccessKit build: it is announced as a password field and the text is not spoken. **Observed:**
- [ ] **SCF4.** macOS with a Japanese (Kana) input method selected: focus the field and type `nihon`. No marked text is underlined, no candidate window opens; the raw keys are typed (divergence 1117). Does the emoji palette (⌃⌘Space) insert an emoji as one bullet? **Observed:**

## TCM. Table cell mode - the ring, the editor and the tint (Alloy's CSV editor, Sift's grid; record 394; rulings `TCM-D`, `TCM-F`, `TCM-G`, `TCM-I`; decisions `docs/superpowers/specs/2026-11-20-table-cell-mode-design.md`)

*An agent cannot: the tests read the scene's rectangles and the harness text system; how the ring, the editor chrome and the tint look in light and dark, and how the editor feels under an input method, need a person at a real Mac.*

- [ ] **TCM1.** macOS, `METALUI_TABLE_DEMO=1 swift run MetalUIDemo`, switch on "Cell mode": click a cell. A 2-point accent ring sits inside the cell box, above the text, on every cell you click, in light and dark. Click the window's title bar or another app: the ring turns thin and grey. Is the ring legible against the selected row's grey fill and the stripes? **Observed:**
- [ ] **TCM2.** Arrow keys, Tab, Home, End and Page Down move the ring; the cell is always fully visible and never under the frozen "#" column or the header. Hold ↓: the ring keeps up and the table scrolls without a jump. **Observed:**
- [ ] **TCM3.** Return on a cell in a column other than "#": an editor opens over the cell with the caret at the end of the text. Type, Return: the edit commits and the ring moves down. Escape cancels. Does the editor's border and size look like part of the table (not a floating field)? Type a character instead of Return: the text is replaced by it. **Observed:**
- [ ] **TCM4.** Edit a cell, scroll it out of view with the wheel and back, then press Return: the typed text is intact and committed once (the log line above the table names it). Edited cells are tinted orange: is the tint readable on a selected row? **Observed:**
- [ ] **TCM5.** With an input method (Japanese Kana) selected, begin an edit and type `nihon`: the marked text shows in the editor and Return confirms the conversion before it commits. Does Return commit the cell while a conversion is still open? **Observed:**


## TBL. Table (records 389-392; rulings TBL-E, TBL-N..TBL-T, TBL-R, TBL-S, TBL-AA, TBL-AB; probe `docs/probes/swiftui-table.swift`)

*An agent cannot: the tests read the published tree, the AppKit element attributes and AccessKit's nodes, the harness's pointer style and the laid-out frames. What VoiceOver, Orca and Narrator actually say and do over them, and how scrolling, resizing and clicking feel at a real Mac, Linux desktop and Windows PC, need a person. All of it is `METALUI_TABLE_DEMO=1 swift run MetalUIDemo` (1 000 000 rows by 200 columns); the VoiceOver steps are also in `docs/verification/voiceover-script.md`, section 5.*

- [ ] **TBL1.** macOS with VoiceOver (⌘F5), the demo with the table focused (click a row). VO announces a table with 1 000 000 rows and 200 columns (an `AXTable`; SwiftUI's own is an outline with no counts, divergence 1107). VO plus the arrow keys move cell by cell, each cell read with its column header. VO+Space on a sortable header sorts and VO announces the direction (ascending or descending). Selecting a row announces "selected". Scroll with VO running: the VO cursor stays on realised rows and never lands on a blank band. In cell mode (switch on "Cell mode"), the active cell is the VO focus when the table has the keyboard focus, and begins an edit with Return: VO reads a text field inside the cell. **Observed:**
- [ ] **TBL2.** The same on Linux with Orca and on Windows with Narrator, built with the `AccessKit` trait: the table is announced with its rows and columns (the header row counts as one), arrows read cell by cell with their headers, a sortable header activates. **Observed:**
- [ ] **TBL3.** A trackpad and a wheel through 1M x 200. No blank bands appear at any speed. The header stays put while scrolling vertically and moves with horizontal scrolling. The "#" column stays at the leading edge. A diagonal flick locks to one axis. **Observed:**
- [ ] **TBL4.** macOS, `METALUI_TABLE_DEMO=1 swift run MetalUIDemo`: hover each header's trailing edge. The pointer becomes the left-right resize arrows over about 6 points (3 on each side of the line), also over the left edge of the NEXT header, and only on the header, never over the rows; the "#" column (fixed width) shows no resize pointer. Drag a divider: the column follows the pointer, stops at its minimum and maximum without the pointer ever "slipping" (drag back and the width follows again at once), and the later columns move with it. A press on the right half of a divider does not sort that column. Drag a header's title across other headers: nothing reorders (SwiftUI's do not either). In cell mode, begin an edit, then resize the column: the editor stays over its cell with its text. **Observed:**
- [ ] **TBL5.** Click headers: the indicator appears on the clicked column, the second click flips it, and the demo's data is re-sorted by the app (the table never sorts the data itself). A column with no sort comparator ignores the click. **Observed:**
- [ ] **TBL6.** Click a row, then Modifiers.primary-click (⌘ on macOS, Ctrl elsewhere) and Shift-click others: the selection toggles and extends as in a `List`. Page Up, Page Down, Home and End scroll without moving the selection; Return runs the primary action; double-click runs it too; the context menu opens on a right click with the selection (or the row under the pointer). **Observed:**

## TXS. Text selection - `Text.textSelection(.enabled)` (Alloy's plugin log; record 399; rulings `TXS-A`..`TXS-H`; decisions `docs/superpowers/2026-11-23-text-selectability-decisions.md`; probe `docs/probes/swiftui-text-selection-enabled.swift`)

*An agent cannot: the probe's synthetic pointer cannot make a selectable SwiftUI `Text` select (its `NSTextInteraction` gesture recognisers never act on a synthetic event), so everything a real pointer does to SwiftUI's `Text` is unmeasured and is the person's, side by side with a SwiftUI app that has `Text("...").textSelection(.enabled)` (a long multi-line string, a link, a field) and `METALUI_TEXT_SELECTION_DEMO=1 swift run MetalUIDemo`. The tests drive MetalUI's own pointer and the real clipboard and read the scene, the tree and the menu. Each item below is a ruling that stands provisionally until it is checked; the one-line change that reverses it is named.*

- [ ] **TXS1.** (`HC-TXS-1`, `TXS-B`) A `TextField` focused with text in it; click a selectable `Text`. In SwiftUI, does the field keep its caret and focus? Does ⌘C then copy the field's text or the `Text`'s selection? MetalUI blurs the field on the press and ⌘C copies the `Text`'s selection (probe `F1p`/`F1q` measured the proxy only). If SwiftUI keeps the field's focus, delete the `focus(nil)` in `Window.dispatchTextSelection`. **Observed:**
- [ ] **TXS2.** (`HC-TXS-2`, `TXS-D`) Drag selects and ⌘C copies exactly the dragged range; a double click selects a word; a triple click selects what - the visual line, the paragraph (MetalUI: the visual line, a fourth click the paragraph)? Does a drag after a double click extend by words (MetalUI: yes, `TextEditing`'s granularity)? Click once then ⌘A: the whole `Text` only? **Observed:**
- [ ] **TXS3.** (`HC-TXS-3`, `TXS-E`) A right-click on an unselected word: does it select the word, and what does the menu offer? MetalUI offers `[Copy, Select All]` (Copy off with no selection), does not select the word, and a declared `.contextMenu` wins over it (divergence 1128); SwiftUI shows Look Up, Translate, Search With Google, Share, Font... and replaces a declared menu. **Observed:**
- [ ] **TXS4.** (`HC-TXS-4`, `TXS-C`) A selectable `Text` with `onTapGesture`, and one inside a container with `onTapGesture`: does a single real click fire the tap? Does a drag select without firing it? A link in a selectable `Text`: does a single click open it, or only a double click (probe `L1`: a single synthetic click did not)? MetalUI's selection hitbox wins over a tap and a link on the same `Text`. If a real click fires the tap, make `Frame.skipsRegistration(forHandlers:)` true for a `Text` with pointer handlers (one place). **Observed:**
- [ ] **TXS5.** (`HC-TXS-5`, `TXS-F`) Select, then click empty space: still selected (MetalUI keeps it)? Click a `TextField` or another selectable `Text`: cleared? Click a non-focusable button: still selected? **Observed:**
- [ ] **TXS6.** (`HC-TXS-6`, `TXS-F`) The selection's colour when the window (and the app) is not key: SwiftUI's active, a grey, or none? MetalUI keeps the selection and draws it in `.separator` (the inactive fill). **Observed:**
- [ ] **TXS7.** (`HC-TXS-7`, `TXS-A`) `.disabled(true)` and `.allowsHitTesting(false)` on a selectable `Text`: does a drag still select (the probe found the selection view still exists, `E1c`, `E1d`)? MetalUI registers no region under either. **Observed:**
- [ ] **TXS8.** (`HC-TXS-8`) The I-beam over a selectable `Text` in SwiftUI (MetalUI draws none, divergence 374's row); with Full Keyboard Access on, is the `Text` a Tab stop (probe `F2` ran with it off)? **Observed:**
- [ ] **TXS9.** (`TXS-G`) VoiceOver on a MetalUI window with a selectable `Text` selected: VO+A reads it, "selected text" is the range, and the text area attributes are present on every selectable `Text`, unselected ones included. A client cannot move the selection (divergence 1127). Orca and Narrator on the `AccessKit` build: the `Text` reads as plain static text (divergence 1125). **Observed:**

## PSN. Scroll offset pixel snap (record 426; ruling `DSA-J`; decisions `docs/superpowers/2026-11-07-default-scroll-anchor-decisions.md`; probe `docs/probes/swiftui-scroll-offset-pixel-snap.swift`)

*An agent cannot: the author's only display is 1x, so the 2x grid of SwiftUI's scroll position is unmeasured (the probe's injected 2x leaves the window's backing scale at 1), and a real Retina trackpad scroll cannot be built offscreen.*

- [ ] **PSN1.** (`DSA-J`) On a Retina Mac run `/usr/bin/swift docs/probes/swiftui-scroll-offset-pixel-snap.swift 2>&1 | grep -v 'warning:\|^ *[0-9]* |\|^ *|\|note:\|WARNING: Application performed a reentrant\|Connection\]'`. The first line should say `backingScaleFactor=2.0`. In arm `F4a`, does `scrollPosition.y=100.3` report `clip=100.500` (half-point steps, which MetalUI's grid gives) or `clip=100.000` (whole points)? Does the bottom anchor of arm `F1` over 399.5 report `99.5` or `99.0`? If whole points, change `ScrollChrome.snap`'s grid for the scroll position to whole points at every scale (one function) and say so in `DSA-J`. **Observed:**
- [ ] **PSN2.** (`DSA-J`) `swift run MetalUIDemo` on a Retina Mac, a scroller with rows and a trackpad: scroll slowly (a few pixels at a time) and then flick. Rows should never look blurred between scroll steps, and a slow scroll must still move. In SwiftUI the same scroll gives crisp rows. **Observed:**

## XSV. Text editor wheel passthrough (record 430; ruling `XS-V`; decisions `docs/superpowers/2026-11-07-two-axis-scroll-decisions.md`)

*An agent cannot: a real trackpad gesture with momentum, and how AppKit's own text view behaves, are not injectable.*

- [ ] **XSV1.** (`XS-V`) `swift run MetalUIDemo` with a `ScrollView` holding a short `TextEditor` (a few lines), a trackpad: start a two-finger scroll with the pointer over the editor and flick. The page should scroll as if the editor were not there, momentum included, and never stick when the editor passes under the pointer. Then use an editor with many lines: a scroll begun over it moves its lines; once it is at its end, does the rest of the same gesture move the page (MetalUI's rule, as for a nested `ScrollView`) or does AppKit's `NSTextView` in a scroll view keep it on the editor until you lift? **Observed:** (not run).

## MSI. `CommandGroup(replacing: .saveItem)` (record 433; ruling `MN-AT`)

*An agent cannot: the tests read the model's menus, not the real `NSApp.mainMenu` or a key event the window server routes.*

- [ ] **MSI1.** (`MN-AT`) On macOS, an app whose `commands` replace `.saveItem` with Close Tab ⌘W, Close Window ⇧⌘W and Save ⌘S: File shows exactly those three; each key runs its own action once, and the standard Close never runs. Replace `.saveItem` with nothing: File has no Close, ⌘W does nothing, and the title-bar close button still closes the window.

## FD. A file dialog's starting directory (record 432; ruling `SV-AQ`; decisions `docs/superpowers/2026-10-04-platform-services-decisions.md`; probe `docs/probes/swiftui-file-dialog-directory.swift`)

*An agent cannot: `NSOpenPanel` does not initialise under a locked screen and SDL's dialogs need a desktop portal; only the seam, `AppKitWindow.directoryURL` and `SDLWindow.dialogLocation` were measured, and the probe's panels read `directoryURL`, not what the user sees.*

- [ ] **FD1.** macOS, Linux (GTK portal and zenity) and Windows: from a window with a menu command (or the Services demo) call `window.fileDialogs.openFiles(allowedContentTypes: [], directory: <an existing folder other than the last one used>)`. The open dialog should list that folder first. Note per platform whether it does, and whether a `directory:` that does not exist falls back to the system's own without an error. **Observed:**
- [ ] **FD2.** The same with `saveFile(defaultFilename: "notes.txt", directory: <folder>)` (Save As beside a file): the dialog starts in the folder with the name field "notes.txt". On SDL the location passed is `<folder>/notes.txt` (divergence 936); note on Linux and Windows whether the name lands in the name field and the folder is shown. **Observed:**
- [ ] **FD3.** `.fileDialogDefaultDirectory(folder)` written after a `.fileImporter` and `.fileExporter`: both start in the folder; written on the content inside the presenter, neither does. **Observed:**

## SCRK. A focused field's Page keys reach the scroller around it (record 456; rulings `KF-AN`..`KF-AQ`; probe `docs/probes/swiftui-scroll-keys.swift`)

*An agent cannot: the tests send key events to a headless window, not the window server's keys on a focused real window, and the probe's SwiftUI arms were run with Full Keyboard Access off.*

- [ ] **SCRK1.** In a window with a single-line `TextField` inside a long `ScrollView` (Alloy's composer inside a scrolled pane, if it has one): click the field and press Page Down and Page Up. The scroller moves by its height less 20 points, instantly, with the scroll indicator showing, and the field's text and caret do not change. Home and End move the caret, Space types. **Observed:**
- [ ] **SCRK2.** In a `TextEditor`, a `CodeView`, a `Table`, a focused `Button` and a view with `.focusable()`: Page Up, Page Down, Home, End and Space never move the scroller around them (the editor, code view and table take their own keys). **Observed:**
- [ ] **SCRK3.** With macOS Full Keyboard Access on (System Settings, Keyboard, Keyboard navigation), run a real SwiftUI `ScrollView { ... }.focusable()` and press Page Down and Space: the probe could not see this arm (`SK8`). If SwiftUI pages here, `KF-AN`'s "SwiftUI takes no key" holds only with the setting off. **Observed:**
## SCRT. A draggable thumb and a paging track (record 455; rulings `XS-W`..`XS-AA`; decisions `docs/superpowers/2026-11-07-two-axis-scroll-decisions.md`)

*An agent cannot: a real hold repeats from the hardware button state, and the user's System Settings are not the agent's to change.*

- [ ] **SCRT1.** (`XS-Y`, divergence 253) `swift run MetalUIDemo` with a long `ScrollView`, a mouse or trackpad: rest the pointer in the right 17 points of the viewport after the thumb has faded. Nothing should appear (SwiftUI's overlay scroller reveals and widens; MetalUI does not, by choice), and a click there should reach the content. Scroll, then press the thumb within a second: it drags. **Observe:** that nothing reveals, widens or redraws under a resting pointer.
- [ ] **SCRT2.** (`XS-W`) In Alloy, drag the thumb of the streaming transcript while a reply grows: the thumb should stay under the pointer, the pin to the bottom should release as a wheel releases it, and dragging back to the end should re-engage it. **Observe:** any jump of the content under a still pointer.
- [ ] **SCRT3.** (`XS-X`) Press and hold in the track below the thumb: one page at once, a short wait, then repeated pages until the thumb reaches the pointer. **Observe:** the cadence against Finder's (0.35 s then 0.05 s are defaults).
- [ ] **SCRT4.** (`XS-X`) Toggle System Settings > Appearance > "Click in the scroll bar to": Jump to the next page / Jump to the spot that's clicked, and press in the track. Jump puts the thumb's centre at the pointer and Option-click pages instead; the next page reverses it.

## SCRP. `onScrollPhaseChange` (record 460; ruling `SP-R`; probe `docs/probes/swiftui-scroll-phase.swift`)

*An agent cannot: the probe could not post a trackpad's momentum or a resting touch, and the tests drive a headless window, not a real trackpad and thumb.*

- [ ] **SCRP1.** In Alloy's Settings (or any window with an index that scrolls a pane with `scrollPosition(id:anchor: .top)` and a readout of the last phase): click an index entry, the pin holds and the readout never shows `interacting`; drag the pane's thumb, or press in its track, or wheel it: the pin releases at once and the readout reads `interacting`, then `idle` at the release (a notch a tenth of a second after).
- [ ] **SCRP2.** (`decelerating`, unmeasured) A real trackpad flick over a scroller with the modifier: the readout reads `interacting`, then `decelerating` for the coast, then `idle`, with no `idle` between the first two. **Observe:** whether SwiftUI's own `onScrollPhaseChange` reads the same on this Mac (the probe's momentum arm could not be posted), and whether a finger resting on the trackpad ever reads `tracking` there (MetalUI reports nothing, divergence 254).

## LRC. A tap gesture on a List row's label (record 480; ruling `DD-AK`; instrument `docs/probes/swiftui-list-row-click-app.swift`, results not recorded)

*An agent cannot: synthetic events never reach a SwiftUI tap inside a List cell, so SwiftUI's side of `DD-AK` is Alloy's report, not a measurement. Build and run per the app's header; read `rowclick.log`. A, B, C are the plain, `simultaneousGesture(TapGesture())` and `onTapGesture` columns; X is the column. Click on the label text, not the chevron. Collapse all and clear the selection between steps.*

- [ ] **LRC1.** Single-click `X.G1` (nothing selected) in A, B, C. **Observe:** in A the row selects and does not expand; in B the row selects, a tap line is logged and the group toggles open; in C whether the row selects and whether the tap fires. MetalUI selects in B and does not in C.
- [ ] **LRC2.** Click `X.G1` again (now selected), and a third time. **Observe:** in B whether the tap fires every click and toggles each time; in C likewise; whether any log line appears in A.
- [ ] **LRC3.** Click the chevron of `X.G2` in each column. **Observe:** it toggles and logs `isExpanded` only; no selection, no tap.
- [ ] **LRC4.** Double-click `X.L`, then `X.G1`. **Observe:** one `primaryAction` line with the id on the second click; how many tap lines and where the group ends (open or closed) in B and C.
- [ ] **LRC5.** Single-click `X.L`, then ⌘-click `X.G1`, then ⌘-click `X.G1` again. **Observe:** the selection extends to both then drops `X.G1`; the tap fires in B and C each time.
- [ ] **LRC6.** Single-click `X.G1` (G2 collapsed), then ⇧-click `X.L`; then with G2 open, click `X.G1` and ⇧-click `X.G2/b`. **Observe:** the range selects; the tap fires in B and C.
- [ ] **LRC7.** Right-click a group label and a leaf in each column. **Observe:** the menu opens; the selection does not change.

## SHT. `.sheet` on a real window (record 484; rulings `SV-AX`, `SV-BA`; probe `docs/probes/swiftui-sheet.swift`)

*An agent cannot: the probe's windows never became key (a headless run), so the Escape key reaching `cancelOperation:` and Tab inside a real sheet are unmeasured; `MetalUIDemo` has no sheet (open Bismuth's, or any app with `.sheet`).*

- [ ] **SHT1.** In a SwiftUI app (the probe's `Plain` host) and in a MetalUI app, present a sheet with one `TextField`, one plain `Button` and no cancel button. **Observe:** focus starts in the field; Escape closes the sheet in both; Tab cycles the field and the button and never reaches the window behind. Repeat with a `Button("Cancel").keyboardShortcut(.cancelAction)`: Escape runs the button. Repeat in a SwiftUI sheet with `.interactiveDismissDisabled()`: Escape does nothing there (MetalUI does not offer the modifier).
- [ ] **SHT2.** Compare the two sheets' size and place with a 240 x 120 content, a `Text` with 20 padding, and a flexible `Color`: centred over the window, 100 x 80 at least, 470 wide when flexible; compare the dimming wash and corner radius in light mode (the probe measured dark mode only).

## NVH. Native view hosting (record 488; rulings `NV-A`..`NV-K`; probe `docs/probes/swiftui-nsviewrepresentable-app.swift`)

*An agent cannot: the arms below need a key window, real pointer or keyboard input, a screen capture or VoiceOver, none of which the probe or a headless test can produce. Stage 1 (record 488) ships the lifecycle, the registry and the placement with a recorder platform; stage 2 (record 490) shows the view on AppKit (container, clip, hit testing, cursor, frame sync) but has no demo yet (`METALUI_NATIVE_VIEW_DEMO=1` is stage 5), so **NVH11 to NVH13 are run in a scratch app that hosts a `WKWebView` in a split beside MetalUI content; NVH1 to NVH10 are the design's checks and the probe arms still to run against real SwiftUI**. Run the probe arms first (extend the probe app; its header says how), then the MetalUI checks once the stage that owns them lands.*

- [ ] **NVH1.** (probe `R5`, unrun) In SwiftUI, an `NSViewRepresentable` under `.clipShape(RoundedRectangle(cornerRadius: 20))`, `.clipped()`, a scrolled `ScrollView`, `.offset`, `.scaleEffect(0.5)`, `.rotationEffect`, `.opacity(0.5)` and `.shadow`. **Observe:** the superview chain (classes, `masksToBounds`, `cornerRadius`, `mask`, transform) and the frame; whether a scale resizes the view or scales its pixels. Decides divergence 1137 (reserved) and `NV-F`.
- [ ] **NVH2.** (probe `R6`, unrun) `ZStack { Rep; Color.red.opacity(0.5) }`, `.overlay(Badge)`, a `.popover` anchored over the view, a `.sheet`, a `.help` tooltip; capture with `docs/probes/window-capture/capture.sh`. **Observe:** which draws above the native view and whether a sheet dims it. Decides `NV-D`.
- [ ] **NVH3.** (probe `R7`, unrun) A ZStack overlay over the view with and without `allowsHitTesting(false)`, `.disabled(true)`, `.onTapGesture`, `.contentShape`. **Observe:** which receives the click and the wheel.
- [ ] **NVH4.** (probe `R8`, unrun; needs Full Keyboard Access on and off) A `TextField`, a representable `NSTextField` and a `TextField`: Tab and Shift-Tab order; a click into the representable and a `@FocusState`; a click on the SwiftUI field. **Observe:** whether `@FocusState` follows, whether the representable resigns, whether a `@FocusState` write focuses it. Decides `NV-H`.
- [ ] **NVH5.** (probe `R9`, unrun) With an `NSTextView` representable first responder: a `Button` `.keyboardShortcut("k")`, an ancestor's `onKeyPress`, ⌘A, ⌘C and a ⌘-shortcut both claim. **Observe:** which fires.
- [x] **NVH6.** (probe `R10` ran in stage 5, record 494, `swiftui-nsviewrepresentable-ax.swift`: no wrapper group, `AXParent` the hosting view, label applies, hidden removes; VoiceOver itself is NVH19) The accessibility path from the window to the `NSView`: roles, any wrapper group, the view's `AXParent`; whether `accessibilityLabel` and `accessibilityHidden` on the representable apply; the children order against SwiftUI siblings. Decides `NV-I`.
- [ ] **NVH7.** (probe `R12`, unrun; a trackpad) The wheel in an `NSScrollView` representable inside a SwiftUI `ScrollView`, at the content edge. **Observe:** whether the outer scroller takes the overflow. Decides divergence 1143 (reserved).
- [ ] **NVH8.** (probe `R13`, `R14`, unrun; a window drag-resize) Whether the frame is pixel-aligned, whether the view is a direct subview of the hosting view, its `autoresizingMask`, and whether it is resized in the same Core Animation transaction as SwiftUI's content (log `CATransaction` and `CACurrentMediaTime` in `setFrameSize`). Decides `NV-E`.
- [ ] **NVH9.** (stage 2 landed; needs the NVH11 scratch app) A display with another scale, full screen, minimise and a dark-mode switch with a `WKWebView` beside Metal content. **Observe:** the web view stays on its placement (frames snap to the backing grid), no stale frame after the change.
- [ ] **NVH10.** (stages 4 and 5, not yet built; the overlay checks are NVH14 and NVH15) A popover, a tooltip, a sheet with its wash, a drag preview and a ZStack badge over the web view; click into the page and type, click the composer and the page resigns, Tab in and out; IME in the page; drag text from the page to the composer; VoiceOver reads the page in place. **Observe:** each against the SwiftUI arms above.
- [ ] **NVH11.** (stage 2, `NV-E`; a scratch app: a window with a `WKWebView` filling the right half through `NSViewRepresentable` and MetalUI text and buttons on the left) Drag the window's edge and corner slowly and fast, several seconds, with the page showing a changing background. **Observe:** no lag, tear, gap or one-frame skew between the web view's edge and the Metal content, no flash of the old size; then type in a MetalUI field while a page animation runs and compare the typing latency with the same app without the web view (record 268: an unchanged frame presents async).
- [ ] **NVH12.** (stage 2, `NV-E`, `NV-G`; the same app with a MetalUI split divider) Drag the divider across the web view and back, slowly and fast. **Observe:** the web view's frame and the divider move together with no one-frame skew; a divider abutting the view still takes the drag; the wheel and clicks over the page reach the page, and over the divider and the MetalUI pane reach MetalUI.
- [ ] **NVH13.** (stage 2, `NV-G`) Move the pointer from a MetalUI button (pointing hand) onto a link in the page (WebKit's pointing hand), onto page text (I-beam), onto a margin, and back; then onto a MetalUI control beside the page. **Observe:** over the page the page's cursor stands and MetalUI's is never set, beside it MetalUI's shows, and neither flickers on entry or exit (a MetalUI popover over the page is drawn in the overlay layer, `NV-D`, from stage 3: NVH14).
- [ ] **NVH14.** (stage 3, `NV-D`; the scratch app of NVH11 with a `WKWebView` filling the right half and a page showing a busy colour) Open, one at a time, over the page: a `.popover` whose panel lies over it, a `.help` tooltip on a MetalUI control hovered over it, a sheet and its 0.2 wash, a drag preview dragged across it, a ZStack badge, a `Menu` and a `.presentationBackground(.material)` popover; then a split divider abutting the page. **Observe:** each draws **above** the page; the wash visibly dims the page and not just the MetalUI half; the material shows a flat tint (divergence 1143), not a blur; clicks on the panel and the badge stay MetalUI's and the page keeps the rest; the divider abutting the page does not make the overlay (the window's frame cost does not change with it: `splitFrames` in a debug build, or Instruments' drawable count); the badge and the popover stay sharp at the page's edge and under a 2x display's scale. Compare with SwiftUI's own z-order from the probe arm `R6` (NVH2).
- [ ] **NVH15.** (stage 3, `NV-D`, `NV-E`, design §10) Toggle the split on and off rapidly: open and close a popover over the page ten times a second with the page animating, with the window still, while live-resizing it and while dragging a split divider with the popover open. **Observe:** the overlay never shows a frame older than the page beside it: no stale popover flashing for a frame after it closed, no popover that appears one frame after the page behind it moved, no reorder of the two layers, no tear at the page's edge. If one shows, present every frame synchronously while a split is on (the design's fallback) and re-run.
- [ ] **NVH16.** (stage 4, `NV-H`; the scratch app of NVH11 with a `WKWebView` right of a MetalUI text field and a button) Click the field, then Tab: the page's first focusable element takes focus (a link or input ring) and typing goes to the page; Tab through the page to its last element and once more: focus leaves to the MetalUI button; Shift-Tab from the button re-enters the page at its **last** element, Shift-Tab again through to the first and once more leaves to the field; click the field while the page is focused (the page resigns, the caret shows); click into the page and press ⌘K with a `Button.keyboardShortcut("k")` (it fires, the page does not see it), ⌘A and ⌘C with none (the page takes them); open a drawn alert over the focused page (typing goes to the alert, the page loses focus). **Observe:** each, and compare with the same layout in SwiftUI (probe `R8`, `R9`).
- [ ] **NVH17.** (stage 4, `NV-H`) Type with an input method (Japanese or Pinyin) into a page text input, with an ancestor `onKeyPress` and a Button shortcut present. **Observe:** composition works, neither handler sees the composing keys, and a ⌘ shortcut still fires after the composition commits.
- [ ] **NVH18.** (stage 4, `NV-H`, probe `R8` with Full Keyboard Access on and off, System Settings, Keyboard) With Full Keyboard Access on, Tab through the scratch app: **Observe:** which hosted views are Tab stops (`canBecomeKeyView` changes for buttons and checkboxes), that MetalUI skips none it should not, and that with it off the page and fields still take Tab.
- [ ] **NVH19.** (stage 5, `NV-I`; `METALUI_NATIVE_VIEW_DEMO=1 swift run MetalUIDemo`, VoiceOver on, VO-→ from the window) **Observe:** VoiceOver reads the chat (heading, transcript, message field) and then the page's own content in place (the heading, the paragraph, "Press me", "Type in the page"), **each once** (never a second copy at window level), then the Popover and Alert buttons; VO-↑ from a page element reaches the web area and the window; the VO cursor on the page follows a click in it and the message field's focus follows a click in the chat. Fill the section 6 table of `docs/verification/voiceover-script.md`.
- [ ] **NVH20.** (stage 5, `NV-I`; the demo) Run `NVH2`'s popover and the Alert over the page with VoiceOver on. **Observe:** VoiceOver moves into the popover or alert (its elements outrank the page's), the page is not read through it, and closing returns to the page. Hit testing by pointer with VO (VO-Shift-F5 style "what is under the cursor") answers the page's element over the page and the popover's over the popover.
- [ ] **NVH21.** (stage 5, the demo, merge-up with `.sheet`; `METALUI_NATIVE_VIEW_DEMO=1 swift run MetalUIDemo`) Click into the page's text field so the page holds the keyboard, then press the "Sheet" button over the page. **Observe:** the sheet opens over the page with its 0.2 wash over the page too; the page's caret stops and typing goes to the sheet's field, not the page; a click on the wash over the page does nothing in the page; the page is still painted under the wash. Press Escape, then repeat and press Close: **Observe:** the sheet closes and the page's text field is first responder again (typing reaches the page). Repeat NVH14 and, with VoiceOver on, NVH20 with the sheet: **Observe:** VoiceOver moves into the sheet and does not read the page behind it (as it does not read MetalUI's own content behind a sheet), and returns to the page when the sheet closes.

## ASW. A headless start and a later reopen (record 500; ruling `AS-W`; probe `docs/probes/appkit-activation-policy-reopen.swift`)

*An agent cannot: `run()` is never entered by a test, and the probe's launches ran with another app frontmost, so the Dock icon and menu bar appearing are not observed.*

- [ ] **ASW1.** In a MetalUI app that sets `app.activationPolicy = .accessory` before `run()` and opens no window, launch it from Terminal with another app in front. **Observe:** no Dock icon, no menu bar change, the front app keeps focus.
- [ ] **ASW2.** With `app.onReopen = { _ in app.activationPolicy = .regular; open a window }`, click the app in Finder or run `open -a` on it. **Observe:** the Dock icon appears, the window opens in front and the app's menu bar shows.

## ASX. The app stays running after its last window closes (record 502; ruling `AS-X`; probe `docs/probes/appkit-terminate-after-last-window.swift`)

*An agent cannot: `run()` is never entered by a test, and the probe cannot click the Dock icon.*

- [ ] **ASX1.** In a MetalUI app that sets `app.terminatesAfterLastWindowClosed = false`, close its only window with the red button. **Observe:** the app keeps running, its Dock icon and menu bar stay, Activity Monitor shows about 0 % CPU.
- [ ] **ASX2.** With `app.onReopen = { _ in open a window }`, click the Dock icon. **Observe:** a new window opens in front.
## IOS. iOS and iPadOS stage 1 (record 520; rulings `UK-A`..`UK-I`, `PB-B`; run instructions `docs/ios.md`)

*An agent cannot: the tests drive a headless window and a simulator that cannot click its own I/O menu, feel a finger's physics, rotate a real device, fold an iPhone Duo, sign with your team or open an iCloud folder. Items marked "device" need a physical iPad or phone. Build the demo with `Examples/iOSDemo/build-app.sh simulator`, or open it from an Xcode project with your team's signing (`docs/ios.md`).*

- [ ] **IOS1.** (device, `TS1`, `UK-E` item 1; divergence 1159) Drag slowly in the demo's long scroller: the content follows the finger one to one, and the first 10 points arrive as one step when the slop is passed. **Observe:** whether that step is visible or distracting against a SwiftUI `ScrollView` on the same device.
- [ ] **IOS2.** (device, `TS2`, `UK-E` item 3; divergence 1158) In a scroller with a view carrying `DragGesture(minimumDistance: 2)`: dragging that view moves the gesture and the scroller stays; with the default `DragGesture()` the scroller scrolls. **Observe:** that the 2-point case does not feel stolen or sticky.
- [ ] **IOS3.** (device, `TS3`, `IOS-S1`, `IOS-S3`) A fling coasts and stops where a native list's does; a drag past the top or bottom rubber-bands and springs back; flinging into an edge overshoots and settles; a tap on a coasting scroller stops it without pressing anything. **Observe:** the coast's length and the edge's feel (rate 0.998 per millisecond, coefficient 0.55 approximated, divergence 261).
- [ ] **IOS4.** (device, `TS4`, `UK-E` item 6) After a drag past the edge, the spring-back lasts about half a second with no bounce. **Observe:** whether the timing matches a native list.
- [ ] **IOS5.** (`UK-D`) Tap a button inside a scroller: it fires and highlights after about 0.15 s; a button not in a scroller highlights at once; a small control (20 points) is hit a few points beyond its edge. Long press (0.5 s) on a view with a context menu: the drawn menu opens at the finger and lifting on a row chooses it (divergence 260). **Observe:** that the delay and the 0.5 s feel natural.
- [ ] **IOS6.** (`UK-F`) Pinch with two fingers on a view with a `MagnifyGesture`: it scales with the fingers and does not click anything underneath. **Observe:** the first touch's press is cancelled and no stray tap lands.
- [ ] **IOS7.** (iPad with a trackpad or mouse, `UK-G` H1) Hovering a control changes its hover state and shows its tooltip; the pointer over text shows the I-beam (`H5`). **Observe:** the I-beam shape and size.
- [ ] **IOS8.** (iPad with a trackpad, `UK-G` H2) A two-finger scroll scrolls and glides on lift; pressing during the glide stops it. **Observe:** the glide against a native list (the momentum is MetalUI's own, rate 0.998).
- [ ] **IOS9.** (iPad with a hardware keyboard, `UK-G` H3) A ⌘ shortcut fires its command; typing letters reaches a focused field once each (never twice); the arrows, Page keys and Tab behave as on macOS. **Observe:** a doubled letter would mean the key arrives as a key event and as text.
- [ ] **IOS10.** (iPad trackpad, `UK-G` H4) A trackpad pinch magnifies a `MagnifyGesture` view, and a two-finger touch on the glass does not do the pinch twice. **Observe:** whether the trackpad's pinch passes the recognizer's `.indirectPointer` filter (the simulator could not post it).
- [ ] **IOS11.** (device, `UK-C`) Send the app to the background (Home), wait, return: the same process resumes, drawing resumes with no stale frame, an animation that was running is not "caught up", and `@Environment(\.scenePhase)` read `.background` then `.active`. A phone call or the control centre reads `.inactive`. **Observe:** a flash of old content or a frozen frame on return.
- [ ] **IOS12.** (device, `UK-H`, landscape not probed) Rotate the iPhone to landscape: the content sits inside the notch and home-indicator safe areas, backgrounds and scrollers still go under the bars, and a `safeAreaInset` bar sits on the edge. On the iPad, resize the window under Stage Manager and rotate it. **Observe:** a content edge under the notch, a gap, or a frame drawn at the old size during the rotation.
- [ ] **IOS13.** (iPhone Duo or any foldable, `UK-A` item 6) Fold and unfold: the window re-lays out to the new size and draws a frame at once; no letterboxing or stale frame. **Observe:** the scroll position and the focused element across the fold.
- [ ] **IOS14.** (device or simulator, `UK-I`) `METALUI_SERVICES_DEMO=alert`: the alert shows its buttons in order, the destructive one red, Cancel cancels, and the action runs before the binding flips. A confirmation dialog is an action sheet anchored at the window's centre on an iPad. **Observe:** that tapping outside a sheet on an iPad answers (a popover needs a `.cancel` action to dismiss).
- [ ] **IOS15.** (device, `UK-I`) `METALUI_SERVICES_DEMO=folder`: the system folder picker opens with an Open button; choosing a folder returns its path, and reading a file inside it works. An export saved from `fileExporter` lands as an empty file that the app then fills. **Observe:** whether the saved file appears in Files at once.
- [ ] **IOS16.** (device, your team's signing, `docs/ios.md`) Run the demo on your own iPad and on the iPhone Duo (a signed Xcode project depending on the MetalUI package, or `build-app.sh`'s output re-signed with your team): it launches, draws at the screen's scale, and a rotation or a Stage Manager resize re-lays it out. **Observe:** any launch failure from the shader resource bundle or the scene manifest.
- [ ] **IOS17.** (device, Foil, `docs/ios.md` "Folder access and bookmarks") In Foil on the iPad, open its iCloud Drive vault through the folder picker, quit the app, relaunch it: the vault reopens from the saved bookmark with no picker. **Observe:** a vault that needs the picker again, or a note not yet downloaded that reads empty (it may need `NSFileCoordinator`).

## IOSNV. iOS and iPadOS stage 5, native views (record 524; rulings `UR-A`..`UR-L`; spec §17; probes `docs/probes/ios/ui/p13`..`p15`; run instructions `docs/ios.md`)

*An agent cannot: a real device's 120 Hz scroll with a hosted view in a scroller, real fingers on a map, a rotation and Stage Manager on hardware, VoiceOver in a real web page, an input method in a hosted field, or an iPad's pointer and trackpad. Run on the iPad first, then an iPhone. The demo is `METALUI_DEMO=native` (`Examples/iOSDemo/build-app.sh simulator`, or your team's signing).*

- [ ] **IOSNV1.** (device, `UR-F`, `UR-D`) Scroll the demo page by dragging on the web view, on the map and on MetalUI rows, slowly and with flings. **Observe:** the page scrolls from any of them (a vertical drag on the map pans the map: `UT4`), the hosted views move with MetalUI's pixels with no lag or one-frame skew at 120 Hz, no tear at a web view's clipped edge, and momentum continues past them. Whether every scroll frame presenting with the transaction (spec §20 risk 1) drops frames on a ProMotion iPad.
- [ ] **IOSNV2.** (device, `UR-F`, `UT1`, `UT7`) Tap the web page's button, the `UISwitch`, a map annotation, quickly and with a short hold; drag the `UISlider` from its thumb **vertically** as well as sideways. **Observe:** each reacts like the same control in a SwiftUI app (the 0.15 s delay inside a scroller, no flash on a flick); a vertical drag from the thumb is the one case SwiftUI was not measured on.
- [ ] **IOSNV3.** (device, `UR-D`, divergence 1210, `IR13`) Rotate the iPad and the iPhone with the web view showing, and resize the app in Stage Manager and Split View. **Observe:** the web view and MetalUI content stay together through the rotation (no gap, no stale frame, no flash), and whether the snap of divergence 1210 is visible against SwiftUI's animated wrapper (the iPad's `IR13` could not be run).
- [ ] **IOSNV4.** (device, `UR-G`) Open the popover, the sheet and the alert over the web view; long press MetalUI content over it. **Observe:** each draws above the page, the sheet's wash dims it, the bubble's arrow and edge are sharp at the page's edge; open and close the popover quickly ten times (no stale popover for a frame).
- [ ] **IOSNV5.** (device, `UR-H`, `UK1`..`UK3`) Tap the hosted `UITextField`, type, tap a MetalUI `TextField`, back. **Observe:** the keyboard stays up between them, the caret moves, `@FocusState`'s indicator in the demo follows; dictation and an input method (Japanese) work in the hosted field.
- [ ] **IOSNV6.** (device, `UR-H`, divergence 1213, `UK7`) Tap into the web page's text input and the hosted field at the bottom of the screen. **Observe:** the layout makes room as for a MetalUI field (`UT-H`), the input is not under the keyboard, and the gap above the keyboard (112 points here, none in SwiftUI).
- [ ] **IOSNV7.** (iPad with a hardware keyboard, `UR-H`, `UK4`..`UK6`) Tab from a MetalUI field into the hosted field and on into the page, through the page and out; ⌘K with the demo's shortcut while the page or the field has focus; ⌘A and ⌘C in the field. **Observe:** each against `UK4`..`UK6`: the shortcut runs, ⌘A and ⌘C stay the field's, and whether a `WKWebView` keeps Tab inside its page until its last element.
- [ ] **IOSNV8.** (device, `UR-I`, divergence 1211, `UA2b`) VoiceOver on: swipe through the demo. **Observe:** the web page's heading, paragraph, button and input are read in place, once, between the MetalUI content before and after; the map's annotations; the hosted field takes a double tap and typing; the popover and the sheet are modal (the page is not read behind them); three-finger scroll pages the MetalUI scroller from inside the page; and a view under `.accessibilityHidden(true)` is **not** read (SwiftUI's stayed in XCUITest's tree; VoiceOver was not measured).
- [ ] **IOSNV9.** (iPad with a trackpad or mouse, `UR-F`, `UR-L`) Hover links in the page (the page's pointer effects), two-finger scroll over the page and over MetalUI content, right click in the page; then, with **no hosted view on screen**, hover MetalUI content and two-finger scroll a MetalUI list, and pinch with two fingers. **Observe:** the page takes its own and MetalUI takes the rest, neither both; and that MetalUI's hover, trackpad scroll and pinch work at all (the host view's recognizers were never registered before `UR-L`, so this is the first time they can be seen to).
- [ ] **IOSNV10.** (device, `UR-D`) Dark mode switched with the page showing; the app to the background and back. **Observe:** no stale frame, the hosted views where they were.

## IOSVO. iOS and iPadOS stage 4, VoiceOver (record 523; rulings `UV-A`..`UV-F`; script `docs/verification/voiceover-ios-script.md`)

*An agent cannot: the simulator's VoiceOver does not call `accessibilityActivate()` from a double tap, cannot post Switch Control without leaving an alert that needs a reboot, and cannot speak. Items marked "device" need a physical iPhone or iPad. The harness (`docs/probes/ios/voiceover/run.sh`, `docs/ios.md`) walks the demo with real VoiceOver on the simulator and logs what the app was asked; it hears nothing.*

- [ ] **IOSVO1.** (device, `UV-A`, `IOS-A4`, spec risk 1) Walk the walk demo (`METALUI_DEMO=a11y`) with VoiceOver on and **double tap** "Open sheet", "Wi-Fi" and "Quantity 2, Increment": each activates. **Observe:** whether `accessibilityActivate()` is what ran (the `AX` trace with `METALUI_TRACE_ACCESSIBILITY=1`) or UIKit's simulated touch at the activation point; either way the control must work and the log must say which. A button that only moves the cursor is a defect.
- [ ] **IOSVO2.** (device, `UV-D`) The **two-finger scrub** closes a sheet, an alert and a menu, and the cursor returns to the element that opened it (`UV-E`). **Observe:** the cursor landing on the top of the page instead, or the scrub doing nothing in a screen with no presentation.
- [ ] **IOSVO3.** (device, `UV-A`, V3) **Switch Control** on, scan the walk demo: it reaches every element in order, selects a button and opens the sheet. **Observe:** its reads were never measured; note an element it cannot reach or reaches twice. (In the simulator `run.sh` refuses it without `ALLOW_SWITCH_CONTROL=1`, and the device then needs a reboot.)
- [ ] **IOSVO4.** (device, `UV-A`, V5) **Voice Control**: "Show numbers" numbers every control of the walk demo, "Tap Open sheet" and "Tap Wi-Fi" work. **Observe:** how long after turning it on the labels appear (the bridge starts on the first read and the probe could not make Voice Control read in the simulator).
- [ ] **IOSVO5.** (device, `UV-A`, V4) **Full Keyboard Access** with a hardware keyboard: Tab moves through the elements and Space presses a button; with no assistive client on, Tab still moves MetalUI's own focus and Space presses. **Observe:** Tab belonging to both focus engines.
- [ ] **IOSVO6.** (device, `UV-B`, `UV-C`) Read the walk demo, the controls demo and the default demo end to end with VoiceOver and compare **what is spoken** with `docs/verification/voiceover-ios-script.md`. **Observe:** any element read twice, nameless, in the wrong order, or a control whose trait (button, toggle, adjustable, header, selected, expanded) is not spoken; the slider saying "0.4" where SwiftUI says "40 percent" is divergence 1196, and `Page n of m` is MetalUI's wording (1199).
- [ ] **IOSVO7.** (device, `UV-D`) A long list: swipe to its end and back, then **three-finger** page down and up. **Observe:** the cursor never standing off-screen, the screen scrolling by itself with room under the cursor, a page moving one whole screen, the status after a page ("Page 2 of N"), which row VoiceOver lands on after a page swipe (unsettled in the probe), and the first reveal moving 5 points more than later ones in SwiftUI (not reproduced).
- [ ] **IOSVO8.** (device, `UV-E`) A **streaming** list for 30 seconds with VoiceOver on. **Observe:** that speech is readable and not interrupted every frame (the 0.5 s limit is a guess), and that the last change is spoken at the end.
- [ ] **IOSVO9.** (device, `UV-E`, record 523) With `METALUI_TRACE_ACCESSIBILITY=1` and `FrameTiming`, run the same stream with VoiceOver off and on and record the frame times. **Observe:** any slower frame while VoiceOver is on; the post count in 30 seconds.
- [ ] **IOSVO10.** (iPad, `UV-C`) The walk on an iPad in portrait, in landscape, in Split View and under Stage Manager at a narrow width. **Observe:** frames following the window (they are converted when asked), the cursor after a rotation.
- [ ] **IOSVO11.** (device) Foil and Alloy on the iPad with VoiceOver: open a vault or a file, read a note, open a menu and a sheet. **Observe:** the outline of a note (a folder says expanded or collapsed), a content `List` outside a scroller reading as empty (`AB-X` rule 1, carried), and text navigation (`IOSVO12`, `IOSVO13`).
- [ ] **IOSVO12.** (device, `UV-F`, probe `IOS-P12`) The text field's echo and movement. In the `text` demo (`METALUI_DEMO=text`) with VoiceOver on: focus the "Name" field and double tap, type "abc", then swipe up or down with the **text rotor** (characters, words, lines) and move the cursor by character, select a word with the selection rotor, then delete. **Observe:** each typed character echoed ("a", "b", "c"), the field saying its label then value then "text field, editing", movement by character reading the right letters, selection and delete working, and the log of focus and value changes (`METALUI_TRACE_ACCESSIBILITY=1`: a `POST layoutChanged` naming the view when the field takes the focus and the plain element at a blur, not a storm). A secure field must speak bullets for every character and the movement must not read the real letters. The experiment chose the view as the element; **if VoiceOver cannot move by character here, the fallback is `accessibilityTextInputResponder` (iOS 18.1) behind an availability guard.**
- [ ] **IOSVO13.** (device, `UV-F`) The lines of an unfocused editor. In the `text` demo's `TextEditor` (several lines, not focused): swipe to it, set the **rotor to Lines** and swipe down and up; two-finger swipe up ("read all") from the top of the page. **Observe:** the lines rotor offering lines, each line read as one line (a wrapped line as drawn), the frame of the line outlined where it is, the whole text read by read-all, and the same editor focused (keyboard up) moving by line through the text input view; while the keyboard is up the page does not scroll twice when the cursor reaches the field (`UV-F` item 6).

## IOST. iOS and iPadOS stage 2, text input (record 521; rulings `UT-A`..`UT-N`; probes `docs/probes/ios/ui/`; run instructions `docs/ios.md`)

*An agent cannot: the simulator has no Chinese or Japanese keyboard that installs from the command line, no dictation, no Scribble, no floating or split iPad keyboard, no real hardware-key repeat, no finger to feel a handle, a loupe or a glide, and XCUITest cannot grab a selection handle. Items marked "device" need a physical iPhone or iPad. Build the demo with `Examples/iOSDemo/build-app.sh simulator` or your team's signing; `METALUI_BLOCK_EDITOR_DEMO=1` is the block editor (200 blocks under `joinedTextSelection`), `METALUI_TEXT_INPUT_DEMO=1` the field gallery.*

- [ ] **IOST1.** (device or simulator with the Pinyin keyboard added by hand, `UT-B`, `UT-D`) Type Pinyin ("nihao") into a `TextField`, a `TextEditor` and a block of the block editor: the marked text is underlined by MetalUI, the candidate bar works, choosing a candidate commits one undo step, and the field's binding sees the composed text only after the commit. **Observe:** the underline's position and thickness against a native `UITextField`, and that a controlled field that rewrites text does not abort the composition (spec risk 3).
- [ ] **IOST2.** (device, `UT-D`) The same with the Japanese Kana keyboard (romaji and flick). **Observe:** conversion by the space bar, the candidate bar's position over a field near the keyboard, and Backspace inside the composition.
- [ ] **IOST3.** (device, `UT-D`) **Dictation** (the microphone key) into a field and into a block of the editor: the words arrive, the field keeps the caret after them, and a long dictation scrolls the reveal. **Observe:** replacement of interim text and that one dictation is one undo step.
- [ ] **IOST4.** (iPad with a hardware keyboard, `UT-F`, divergence 1168) Hold an arrow, Backspace and a letter in a field: the letter repeats as UIKit does, the arrows and Backspace repeat on MetalUI's own timer. **Observe:** the 0.4 s delay and 0.05 s interval against a native `UITextField` on the same device, and that a key held while text is marked goes to the input method.
- [ ] **IOST5.** (iPad with Apple Pencil, `UT-G`, divergence 1170) **Scribble** into a focused field (it works through the `UITextInput`) and into an unfocused one (it does not, by design). **Observe:** that writing in a focused field does not jump the caret and that the ink is replaced by text.
- [ ] **IOST6.** (iPad, `UT-B`, `UT-H`) The **floating** keyboard (pinch the keyboard) and the **split** keyboard: the window's bottom line follows the keyboard's overlap (nothing for a floating one), the reveal does not scroll for it, and the field keeps focus. **Observe:** the layout while the keyboard is dragged, and a floating keyboard over the field.
- [ ] **IOST7.** (device, `UT-E`) Handles and loupe by finger: double tap a word, drag both handles, long press and drag the loupe, tap in a selection for the menu. **Observe:** the handle's touch size, the loupe following the Metal text without lag, and the system edit menu's position over the selection (UIKit's, `L1`).
- [ ] **IOST8.** (device, `UT-E`, divergence 1167) In a `TextEditor` taller than its frame: scroll by finger, fling, hit the end, drag past it. **Observe:** the coast against a native `UITextView`, that the drag does **not** hand over to the page mid-gesture or bounce, and the first points when the finger crosses the slop.
- [ ] **IOST9.** (device, `UT-I`, divergence 1173) Focus a field behind the keyboard, type at the end of a growing editor, rotate to landscape with the keyboard up. **Observe:** the 112-point margin and the 0.25 s glide feel, the caret staying visible in a field taller than the room, and that a finger on the scroller cancels the reveal.
- [ ] **IOST10.** (device, `UT-I`, divergence 1169, 1174) `scrollDismissesKeyboard(.interactively)`: fling over the keyboard, a drag that begins on the keyboard, a slow drag that ends over it. **Observe:** that the keyboard goes when the finger lifts over it, not before, and that a trackpad scroll on an iPad dismisses nothing.
- [ ] **IOST11.** (iPad with a hardware keyboard, `UT-D`, `P5`) Return in a vertical `TextField` and a `TextEditor`: the on-screen Return breaks the line, a hardware Return in the vertical field submits and resigns, ⌥↩ breaks the line. **Observe:** whether ⌥↩ does what SwiftUI's does (not probed).
- [ ] **IOST12.** (device, `UT-H`) Open a sheet and a popover from a view, focus a field inside each with the keyboard up, then dismiss. **Observe:** the sheet shrinking to the room and the popover staying above the keyboard (`P9`), the drawn alert staying where it was, and the keyboard's real animation steps (about 25 frames, divergence 1166) with no visible lag in a lazy list.
- [ ] **IOST13.** (device, `UT-E`, `P1`) Tap at many places across a word in an unfocused and a focused field. **Observe:** the word-start versus word-end threshold (`b(ws+2) + 2.0` points) against the probe's table; the iPad's flips from 15 to 16 one tap later than the iPhone's.
- [ ] **IOST14.** (device, `UT-K`) Drag a selection handle **across three blocks** of the block editor, then past the edge of the screen and hold, then lift; hold with a second finger and lift it. **Observe:** that scrolling stops at once on lift (and on a system cancel such as a notification swipe), that lifting the second finger stops it and moving the handle re-arms it, and that no frame skips.
- [ ] **IOST15.** (device, `UT-K`, `UT-J`) Select across blocks and **type over** the selection; paste over it; open the edit menu on a spanning selection (it offers one Select All of the focused block, as the desktop's). **Observe:** the replaced text, one undo step, and the caret.
- [ ] **IOST16.** (device, `UT-K`, divergence 1172) Backspace at the start of a block in an app that uses `onKeyPress(.delete)` to join; dictate and use the Japanese keyboard over a spanning selection; autocorrect a word inside one block. **Observe:** a join, the composition landing in the caret's block after the range is removed, and one undo step for the correction.
- [ ] **IOST17.** (device, `UT-K`) Fling the block editor's page with the keyboard up. **Observe:** no churn of keyboard or caret notices (no flicker of the handles) and that the caret's block scrolled out keeps the keyboard.
- [ ] **IOST18.** (device, record 521) The first keyboard rise after launch over the 200-block editor. **Observe:** the cold first frame of about 130 ms (FrameTiming, one frame, every run) as a visible hitch, and every later frame at or under 16 ms.
- [ ] **IOST19.** (device, `UT-L`) A **real shell** in the terminal demo on iOS (it has no pty: the demo uses a loopback), and typing into the terminal through XCUITest (its element reports no keyboard focus, so `typeText` fails). **Observe:** that the keyboard reaches a terminal bound to a remote session and what the terminal's accessibility element should say.
- [ ] **IOST20.** (device, `UT-M`) Run an XCUITest on your own app with `typeText` into a MetalUI `TextField` and a `TextEditor`. **Observe:** that it types, that a second field takes the typing after a tap, and that `accessibilityTraits` of the focused field includes the editing trait only while it is focused.

## IOS3. iOS stage 3: SwiftUI's iOS look, control by control (record 522; rulings `UC-A`..`UC-L`; decisions `docs/superpowers/2026-12-17-ios-control-styles-decisions.md`; probes `docs/probes/swiftui-ios-*.swift`, `docs/probes/ios/`)

*An agent cannot: a probe cannot hold a button, a finger or a menu open, hear a haptic or choose a system text size, and the screenshots are one iPad at 2x. Build the demo with `Examples/iOSDemo/build-app.sh simulator` and launch it with `SIMCTL_CHILD_METALUI_TOUCH_CONTROLS_DEMO=1`; `docs/probes/ios/screenshot-probe.sh docs/probes/ios/swiftui-ios-control-gallery.swift <device or UDID> <dir> controls states` photographs SwiftUI's own beside it (`GALLERY_DARK=1` for dark). Items marked "device" need a physical iPad or phone.*

- [ ] **IOS3-1.** (`UC-F`, divergence 1179) Hold a bare, a bordered and a prominent button down beside SwiftUI's. **Observe:** MetalUI's 60 % label and 12 % wash against the system's pressed highlight (SwiftUI's could not be held in a probe).
- [ ] **IOS3-2.** (device, `UC-D` item 5, divergence 1178) Long-press a row with a `contextMenu` and keep the finger down. **Observe:** the menu appears under the finger, or at the latest as it lifts, and its haptic (a light tap) plays; lifting and tapping a row runs its action once; a destructive item is red; rotating with a menu open leaves no menu session.
- [ ] **IOS3-3.** (device, `UC-L` item 3, divergence 1191) Drag a slider's thumb, then press the track beside it, in a scrolling list of sliders. **Observe:** the thumb stays under the finger at the distance it was grabbed and never jumps; a press on the track scrolls the list; the thumb's shadow and edge against SwiftUI's.
- [ ] **IOS3-4.** (device, `UC-H`, divergence 1190) Drag a split view's divider with a finger, starting 8 points to each side of the line and from 12 points away. **Observe:** the divider is taken within about 10 points and not beyond; a button beside it keeps its own tap.
- [ ] **IOS3-5.** (`UC-C`, divergence 1176) Set the largest accessibility text size (Settings, Accessibility, Display & Text Size, Larger Text) and open the demo page. **Observe:** every text grows, the rows and buttons grow with it and nothing clips or overlaps; a `.custom` font stays fixed.
- [ ] **IOS3-6.** (`UC-K`, divergences 1184 to 1186) A segmented control and a menu `Picker` beside SwiftUI's at 1x and 2x, light and dark. **Observe:** the track's height (31 against 32), the selected segment's shadow, the double chevron's size; a menu `Picker` under `.bordered` and under `.tint`.
- [ ] **IOS3-7.** (`UC-E`, divergence 1187) A selected group row of a content `List` beside SwiftUI's sidebar on an iPad. **Observe:** the capsule's inset and radius, the chevron's colour unselected (the accent) and white over the selection.
- [ ] **IOS3-8.** (`UC-G`, divergences 1180, 1189) A rounded-border field beside SwiftUI's, a disabled plain field, and a vertical field growing beside a bordered one. **Observe:** the height and the hairline light and dark, no ring when focused, the disabled plain field's text colour.
- [ ] **IOS3-9.** (`UC-I`, divergence 1182) A popover from an anchor near each edge of an iPad window, and a popover on an iPhone. **Observe:** the 8-point margin at the top and the sides (only the bottom was measured), the arrow at a corner, `arrowEdge: .top` against SwiftUI's side; the page sheet closes with a downward drag and springs back from a short one.
- [ ] **IOS3-10.** (`UC-L`, divergence 1183) Tap the colour well. **Observe:** MetalUI's own panel opens as a popover (iOS's picker is not hosted); the ring's hue order and size against SwiftUI's.
- [ ] **IOS3-11.** (`UC-L`, divergence 1194) A `Stepper` at the end of its range and a disabled one. **Observe:** SwiftUI dims the plus at the end; MetalUI keeps both marks.
- [ ] **IOS3-12.** (device, `UC-F`, `UC-J`) Tap a bordered button, a switch, a button-style toggle and a `Menu` button. **Observe:** each fires once and shows its pressed state; a switch's knob springs.

## QLP. Quick Look preview (record 512; ruling `SV-BD`; probe `docs/probes/swiftui-quick-look-preview.swift`)

*An agent cannot: it needs a real key press and clicks in the Quick Look panel.*

- [ ] **QLP1.** In an app with a button that sets a `quickLookPreview` binding to a `.docx` or `.zip` file, click it. **Observe:** the Quick Look panel opens on the file with its preview, over the window.
- [ ] **QLP2.** With the panel open, press Escape or click its close button. **Observe:** it closes and the binding reads `nil` (a second click on the button opens it again).
- [ ] **QLP3.** With `quickLookPreview(_:in:)` over three files, open the second, then press the panel's right arrow. **Observe:** the third is shown and the selection binding holds it; setting the selection from code moves the panel.
