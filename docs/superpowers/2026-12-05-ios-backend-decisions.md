# iOS and iPadOS backend — decisions

Rulings for the native UIKit backend (`MetalUIUIKit`), designed in
[`specs/2026-12-05-ios-ipados-design.md`](specs/2026-12-05-ios-ipados-design.md); the boundary
reversal is `PB-B` in [`2026-09-30-platform-boundary-decisions.md`](2026-09-30-platform-boundary-decisions.md).

Prefix **`UK-`**, lettered. **Next unused: `UK-J`.** (`UK-A`..`UK-I` are the stage 1 rulings, in alphabetical order below; this line
moves in the commit that appends a ruling; read the last `## UK-` heading.)

---

## UK-A — package shape, the iOS test host, and one scene

**Decision.**

1. `MetalUIUIKit` is a target and library product built on iOS only (empty elsewhere: its files are
   `#if canImport(UIKit)`); `MetalUIAppKit` builds on macOS only. `MetalUI` depends on exactly one of
   them, so `canImport(MetalUIAppKit)` and `canImport(MetalUIUIKit)` are never both true in one build.
   On iOS `App()` builds the Metal device and pipelines as the macOS `init()` does (`BackgroundPipelines`)
   and opens a `UIKitPlatform(renderer:)`. Root test targets that import `MetalUIAppKit` take it on macOS only.
2. The PTY (`CPseudoTerminal`, `PseudoTerminal`, `PseudoTerminalTypes`, the terminal demo session) is
   compiled out under `TARGET_OS_IPHONE` / `os(iOS)`; the emulator and the rest of `MetalUITerminal` stay.
3. `Examples/iOSDemo` is the iOS test host and demo app: every iOS-only test lives in its `iOSBackendTests`
   target and runs on a simulator through `scripts/ios-ci.sh` (CI job `ios`; `IOS_SIMULATOR` names the
   simulator, so parallel worktrees use their own). `build-app.sh simulator` assembles the `.app` by
   hand; no project generator. The root `MetalUI` scheme must build for the simulator and a device.
4. **One scene** (implemented by Task 3): stage 1 supports one `UIWindowScene`, and so one MetalUI
   window; `UIKitPlatform.run()` owns `UIApplicationMain` with scene lifecycle. iPad multiple windows are later.
5. Present times: the iPhoneOS SDK declares `MTLDrawable.addPresentedHandler` (iOS 10.3); the
   iPhoneSimulator SDK (27.2) header does not, so `UIKitLayerSurface` reports present times on device
   only and the simulator reports none.
6. A layout pass that changes the view's size or scale (rotation, Stage Manager, a fold) resizes the
   drawable, reports `onResize` once, and draws a frame synchronously, as AppKit does in a live resize.

**Amended by stage 5 (`UR-L`, record 524).** The recognizers `UIKitHostView` makes in its `init` (the iPad pointer's hover and
two-finger scroll in `UK-G`, the pinch in `UK-F`) were created before `UIApplicationMain`, because `App.openWindow` drew the first frame
inside `main`, and **never joined UIKit's gesture environment, so they never fired.** Two things changed: `UIKitLayerSurface.nextFrame`
declines every frame until a `UIApplication` exists (the display link draws the first frame once the run loop runs), and the host view
re-adds its own recognizers in `didMoveToWindow`. Pointer hover, trackpad scroll and pinch on a real iPad are human check `IOSNV9`
(an agent cannot run it).

## UK-B — the iOS probe harness and the stage-1 constants

**Decision.** SwiftUI is the design authority on iOS too, so the touch, scroll and safe-area constants
of stage 1 are measured from SwiftUI on the simulator, not recalled.

1. `docs/probes/ios/run-probe.sh <probe.swift> [device]` compiles one SwiftUI file with
   `xcrun -sdk iphonesimulator swiftc -parse-as-library -target arm64-apple-ios18.0-simulator`, wraps it
   in an `.app` (scene manifest, both device families), installs and launches it with
   `simctl launch --console-pty --terminate-running-process`, prints the app's stdout (minus simctl's
   pid line) and shuts down a device it booted. Default device `iPhone 18 Pro`. A cold boot can take
   over a minute when other simulators run.
2. Measured by `swiftui-ios-scroll.swift` (two identical iPhone runs, one iPad run, same constants):
   - **`IOS-S1`** `TouchScrollConstants.decelerationRate = 0.998` per millisecond (`.normal`; `.fast` is 0.99).
   - **`IOS-S2`** `TouchConstants.pressDelay = 0.15` s (`_touchDelayForScrollDetection`, a private method
     read by KVC; `delaysContentTouches` is true).
   - **`IOS-S3`** the bounce rule: `bounces` true; under `.automatic` a scroller bounces on every axis it
     scrolls, even when its content fits (`alwaysBounce` true on those axes, false on the others);
     `.basedOnSize` bounces only on overflow, `.always` as `.automatic`.
   - `IOS-S4` `contentInsetAdjustmentBehavior` is `.automatic`; the adjusted inset at the root is the safe area.
   - `IOS-S5` the scroll pan takes 1 touch minimum.
3. Measured by `swiftui-ios-safe-area.swift` (arms `IOS-A1`..`A8`, citations for Task 8): portrait
   insets **iPhone 18 Pro top 62, bottom 34, leading 0, trailing 0** (402 x 874 pt); iPad Pro 11-inch (M5)
   top 32, bottom 20, 0, 0 (834 x 1210 pt). A root view is laid out inside the safe area;
   `ignoresSafeArea` and a ShapeStyle `.background` extend under both bars, a view `.background` does not;
   a `ScrollView`'s UIScrollView fills the window with `adjustedContentInset` = the safe insets;
   `safeAreaInset` content sits on the safe edge with an 8 pt gap before the scroller's content;
   `safeAreaPadding(n)` adds n on every edge; `ignoresSafeArea(edges: .top)` on a child not at the edge
   does nothing.
4. **Approximated, not measurable** (no stage-1 task may cite these as measured):
   - **`IOS-S6`** `TouchConstants.longPressDuration = 0.5` s, the `UILongPressGestureRecognizer`
     default: `.contextMenu`'s driver is a private `_UITouchDurationObservingGestureRecognizer` whose
     timeout is not exposed (allowable movement 10 pt / 3 pt is readable).
   - Touch slop 10 pt (UIKit's `UILongPressGestureRecognizer.allowableMovement` is 10; the pan's own slop
     is private) and the rubber-band coefficient 0.55 (UIKit's documented-by-behaviour value).

**Consequence.** Tasks 5 to 8 cite these arm ids; a different simulator OS may move a private read
(`IOS-S2`), so re-run the probe before changing a constant.

## UK-C — scene phase, background rendering, one scene

**Decision.**

1. `PlatformWindow.scenePhase` / `onScenePhaseChange` (`PlatformScenePhase`: `.active`, `.inactive`, `.background`)
   are protocol requirements with defaults (`.active`, never reports), so no desktop conformer changes. `Window`
   reads the phase at init, follows `onScenePhaseChange` (a guarded `didSet`, as `controlActiveState`), and stamps
   `EnvironmentValues.scenePhase` into the root environment **only while the phase is not `.active`**. The key
   is a custom `EnvironmentKey` (`ScenePhaseKey`): no fingerprint field, no `Frame` field, nothing on a desktop frame.
   `ScenePhase` is `.background < .inactive < .active`, SwiftUI's order.
2. `UIKitSceneDelegate` makes the `UIWindow(windowScene:)` and a `UIKitViewController` whose `view` is the first
   unattached host view. `sceneDidBecomeActive`, `sceneWillResignActive` / `sceneWillEnterForeground` (both
   `.inactive`), `sceneDidEnterBackground` set the phase; `sceneDidDisconnect` is `onClose`; URL contexts
   (connection options and `scene(_:openURLContexts:)`) reach `UIKitPlatform.onOpenURLs`, parked until a handler is set
   as `AppKitApplicationDelegate` parks them. `UIScene.ActivationState` maps `.unattached` to `.background`.
3. **Background rendering.** In `.background` the layer surface hands out no drawable (`beginFrame()` answers `nil`,
   so nothing is encoded) and the display link is held paused whatever the window asks; the way back restores the
   window's last request, and the phase change marks the window dirty so it draws.
4. **One scene** (`UK-A` item 4): a second `openWindow` throws `UIKitPlatformError.oneSceneOnly`.
   `UIApplicationSupportsMultipleScenes` is `false` in the demo's manifest.
5. Traits: `registerForTraitChanges` on the user interface style drives `onAppearanceChange`, and on the display scale
   re-syncs the surface geometry. The Reduce Motion, Reduce Transparency and Darker System Colors notifications drive
   their existing callbacks (Increase Contrast is `colorSchemeContrast: .increased`). The status bar is visible.
6. (Fix round 1.) A closed window and a disconnected scene leave `UIKitPlatform.windows`, so the one-scene guard means
   "a second call while one window exists" and a reconnecting scene can open again. The platform remembers the last
   scene phase and applies it to a window opened later. A resize while backgrounded draws nothing. The accessibility
   observers are removed when the window deinits.

## UK-D — touch events and touch presses

**Decision.**

1. `InputEvent.touch(TouchEvent)` carries one phase (`began`, `moved`, `ended`, `cancelled`) of one finger: a stable
   `id` (`UIKitHostView`'s `TouchIDAllocator` hands out the lowest free id, so two fingers are 0 and 1 and the next
   finger after both lift is 0 again), a window-point position, the platform's `tapCount` and a timestamp on
   `ScrollEvent.timestamp`'s clock. Direct and pencil `UITouch`es are touches; an indirect pointer (`.indirectPointer`)
   stays a mouse event until Task 7. AppKit and SDL never send it and ignore it.
2. `Window.onInput`'s body moved whole into `Window.handleInput(_:)` (a pure move: the input suites ran 541 tests green
   before and after, and the cost test below was equal). A touch is turned into the pointer events it stands for, each sent
   through that same pipeline, so the arena, `Button`, a field, a menu and the drawn alert need no touch code.
3. **The input source.** `Window.inputSource` is `.touch` while a touch is being turned into events (and `touchSession` is
   non-nil while the finger is down). Under it `updateHover` runs no `HoverAttachment` callback and sets no pointer style,
   `trackTooltip` starts no tooltip (a press still hides one) and `dispatchScrollThumb` declines: a finger hovers nothing
   and has no thumb to drag. `Button`'s pressed look reads `active` and the pointer position, not the hovered set, so it
   works; the position is cleared (`.pointerExited`, no callbacks) when the finger lifts.
4. **Acquisition (44 points).** The primary touch is the first finger down while there is no `touchSession`; a second finger
   is declined here (Task 6). A hit that no click, gesture, text or value hitbox contains lands on the nearest such hitbox
   whose rect, grown to at least 44 x 44 about its centre, contains it, and the delivered point moves onto that hitbox (the
   drag and the release keep the offset). A 20 x 20 button is hit 10 points beyond its edge and not 30.
5. **The press delay (`IOS-S2`, 0.15 s).** A press whose target has an enclosing scroller (the id chain
   `dispatchScrollChain` walks, on the target's layer, containing the point) is held back as pending and delivered as
   `mouseMoved` + `mouseDown` on the display-link tick once 0.15 s have passed within the 10-point slop (`UK-B`, an
   approximation); lifted before that it is delivered as `mouseDown` + `mouseUp` at once; moved past the slop it is delivered
   and then dragged (Task 5 takes the scroll from this hook). Elsewhere the press is delivered at the down. `tapCount` is the
   click count. `needsTicks` keeps the display link running while a press is pending or a long press is armed.
6. **Cancel.** `Window.cancelPress()` abandons the arena (what reported owes `onCancelled`), clears `active`, runs no click
   and clears the pointer; a cancelled touch calls it.
7. **Long press (`IOS-S6`, 0.5 s, an approximation).** A delivered press held within the slop for 0.5 s whose target is inside
   a `contextMenu` and whose arena holds no `LongPressGesture` is cancelled and opens the menu at the finger through
   `rightMouseDown`; the finger then drives that menu (`mouseMoved` and `rightMouseUp`).
8. Cost: the desktop window gains one optional class reference and one enum, and the idle frame and a click on a button in a
   `ScrollView` cost the base commit's (`17df5a3a`) element requests and allocations exactly (idle 45 / 2059, click
   45 / 2222; `aDesktopWindowCostsWhatItDidWithTouchRouting`).

**Carried.** Task 5 takes a pending press that moves past the slop (touch scrolling); Task 6 takes the second finger.

## UK-E — touch scrolling with iOS physics

**Decision.**

1. **Follow.** The scroller takes the touch at the move that passes the 10-point slop (`UK-D`'s *moved* rule, from a held-back press or a delivered one). The content then follows the finger one to one **from the point where the finger went down**, not from where it passed the slop, so a 120-point drag is an offset of 120 (the first 10 points are not lost; a slow drag shows a 10-point step at the slop, human check `TS1`). The target is the innermost scroller of the touch target's chain that scrolls along the movement's dominant axis (`|dy| >= |dx|` is vertical) and whose content overflows it; if none overflows, the innermost one that fits, which bounces (`IOS-S3`, below). A same-axis inner scroller at its edge keeps the touch and bounces; nothing chains outward. A two-axis scroller takes both axes. A custom scroller (no `Hitbox.scrollContent`) takes no touch. A press on a control that tracks the finger itself (a `valueTrack`: a slider) is never a scroll.
2. **Cancelling.** Starting a scroll calls `cancelPress()` (a pending press is simply dropped, a delivered one is abandoned: no click, nothing pressed), and ends the long press's arming. A touch that lands on a coasting scroller stops the coast and is no tap (`TouchSession.caught`).
3. **Drag against scroll.** Deterministic: a `DragGesture` wins when its `minimumDistance` is **below the slop (10)**, the smallest on the target's chain, whether the press was delivered or still held back; otherwise the scroll wins. The default 10 equals the slop, so a default `DragGesture` in a scroller loses to the scroll (SwiftUI's). The arena is untouched. A `.draggable` source yields to the scroll (a lift needs a long press on iOS; not built). Human check `TS2`.
4. **Release.** Velocity is the finger's over the last 100 ms of samples (0 for a finger that rested). Past an edge, it springs back; otherwise it coasts on `ScrollDeceleration` (rate 0.998 per millisecond, `IOS-S1`; finished below 1 point a second, `UK-G`). A coast that crosses an edge hands 0.55 (`rubberBand`'s slope at 0) of its remaining velocity to the overscroll, which springs back. A cancelled touch releases with velocity 0.
5. **Overscroll.** `rubberBand(raw - edge, dimension: viewport)` (coefficient 0.55, `UK-B`), signed in offset space. The stored `ScrollState.offset` stays clamped; the overscroll is held out of line by `OverscrollRegistry` on `StateTable` (`nil` until the first touch scroll) and added when the offset is *presented* (`ScrollChrome.resolvedOffsets`, prepaint and paint, snapped to the device pixel grid), so `ScrollPhase` and the thumb read the clamped offset and `resolveSlot` is untouched; `scrollPosition(id:)` is given the clamped position too (`finishPrepaint` clamps what the scroller frame carries, only while a touch registry exists), so a bounce reports no overscrolled row and its spring writes the binding no more. The thumb's offset is clamped in `paintIndicator`. Each write stamps `lastScrollTime`, which redoes the scroller and lights the indicator.
6. **Spring.** `Animation.spring(duration: 0.5, bounce: 0)`, the codebase's; it is at rest when its own threshold says so or under 0.25 point (its own tail runs about a second). The display link ticks through `awaitsATimer` while anything moves on its own.
7. **Resize.** A change of the window's size during a drag, coast or spring ends the session at the next tick or move; the overscroll is dropped and the stored offset is clamped by the next prepaint.
8. **Phases.** `interacting` at the take, `decelerating` from the release while it coasts or springs, `idle` at the end (`ScrollPhaseRegistry.touchBegan/touchDecelerating/touchEnded`).
9. **Bounce.** MetalUI has no `scrollBounceBehavior`, so none is added: every scroller bounces on every axis it scrolls, even with fitting content, SwiftUI's `.automatic`. `.basedOnSize` is not offered, divergence 1160.
10. **Cost.** Desktop frames are unchanged: an idle frame and a wheel step of a 40-row `ScrollView` cost 83 element requests, 2729 and 2779 allocations, on the base commit and on this one (`aDesktopScrollerCostsWhatItDid`). The registry's nil check is the only per-frame read.

11. **Any other writer wins.** A wheel step, a `scrollTo` (instant or animated), a `scrollPosition` binding write, a key page and a pointer thumb press or drag end the scroller's touch session and drop its overscroll (`StateTable.yieldTouchScroll(to:)`, called at each write site; one nil test when no touch has scrolled). A writer that reports its own phase straight after (a wheel, a key page, a thumb) passes `reportsPhase` and the scroller goes `decelerating` to `interacting` with no idle between; the others (`scrollTo`, a binding write) leave it idle first, which `register` needs for `animating`. A lazy container's **anchor adjustment does not yield**: it shifts the session (`startOffset`, a glide's `from`) by the delta, so a drag or coast through rows that re-measure above the anchor goes on without a jump (`shiftTouchScroll`).
12. **One session.** A touch scroll of another scroller ends the old session (its overscroll dropped, idle reported); a re-grab of the same scroller mid-spring starts from where it is drawn (the overscroll folded back through the inverse rubber band into `startOffset`). A touch catches a coast only when its target chain contains that scroller (an iPad sidebar beside a coasting detail is tapped normally). The session also ends on `.background`, and when its scroller leaves the frame, and the scroller's limit and viewport are re-read from the latest frame on every move and tick (streaming content moves the edge).

13. **Catching a spring.** A touch whose chain contains the springing scroller freezes it as drawn (`.held`, overscroll kept) and is no tap, as a catch of a coast is; a lift or cancel that did not become a scroll, whatever the touch did meanwhile (a sideways drag, a delivered press), springs back from the held value (`resumeHeldTouchScroll`; backgrounding ends the session whole), a drag continues from it (item 12's fold). Human checks: `TS1` feel of the first 10 points, `TS2` a `DragGesture(minimumDistance: 2)` in a scroller, `TS3` the coast and the edge on a real device, `TS4` the spring's 0.5 s.

**Carried.** A touch with two axes uses the dominant axis only to choose the scroller; a nested fitting inner scroller never takes a drag that an overflowing outer one can; an anchor adjustment while a drag holds the top (or bottom) overscrolled steps the content by about the band's size (the shift moves the raw position, which the rubber band then compresses).

**Cost-pin note.** `aPendingDeadlineDrawsNoFrameFromTheNotchThroughTheIdleTransition` read +83 allocations run alone: not the registry (+7, as on master) but the process's first input instantiating Swift runtime metadata (~50 allocations in `topmostHitbox`, `contextualTarget`, `dispatchFocusTraversal`, in no `UK-E` code), landing on the first window measured; the test now warms the path on a throwaway window first. Warming only the `off` shape left +23: the first window that carries the modifier instantiates about 16 more allocations of metadata (registry, entry, closure types), so both shapes are warmed. Warmed, the delta is +7 and +5 on a second notch of the same windows; a mutation adding 16 allocations to `deliver()` reads +39 and reddens it.

## UK-F — two-finger pinch

**Decision.**

1. **Begin.** A second touch that begins while the primary is `pending` or `pressed` (not scrolling, in a menu, or spent) cancels the primary's press (`cancelPress()`: no click, no hover callback) and sends `.magnify` `.began` (magnification 0) at the midpoint of the two fingers, so the pinch arena forms at the midpoint. The session state is `.pinching`. A second touch during a touch scroll or while a menu is open, and every third touch, is ignored (a coasting scroller has no session: a new finger is a primary one that catches the coast, `UK-E`).
2. **Deltas.** `MagnifyEvent.magnification` is additive and a gesture's value is 1 plus the sum (`CI-C`). The per-move delta is therefore `(distance - lastDistance) / startDistance`, so the sum is `current / start - 1` and `MagnifyGesture` reads exactly `current / start`, whatever the step count. The brief's `distance / lastDistance - 1` summed additively overshoots (100 to 200 pt in seven equal steps reads about 2.17), so it was not used. The start distance is floored at 1 point.
3. **Position and source.** Every event is at the current midpoint of the raw positions (no acquisition offset). Events go through `handleInput` with `inputSource == .touch`, the path the AppKit backend's `.magnify` takes, so hover, tooltips and pointer styles stay silent.
4. **End.** Lifting either finger sends `.ended` once, a cancel of either sends `.cancelled` (the arena's `ends` treats both alike). The remaining finger then does nothing (no press, no scroll, no mouse event) until it lifts; the session is dropped when both have.
5. **Cost.** The pinch state is a field of `TouchSession` (`nil` until a second finger); a desktop window gains nothing.

6. **Lost fingers (review follow-ups).** `Window.cancelTouchSession()` runs on the scene going to `.background`, on the window losing key and on close: the pinch arena is cancelled (`onCancelled`), a press (held back or delivered) is cancelled, a touch scroll is released with velocity 0, a caught spring resumes, and the session is dropped, so no stale `live` pinch resumes after key loss. A `.began` with a new id while a pinch has ended (`live` false) drops that session, so a lost lift never blocks touches. A pinch that starts from a caught touch resumes the held spring first.

**Carried.** Pinch with rotation (`RotateGesture` from two fingers) is not built; a third finger does nothing.

## UK-G — iPad trackpad, mouse and hardware keyboard

**Decision.**

1. **Pointer.** A `UITouch` of type `.indirectPointer` is a mouse event directly: a press carries
   `UIEvent.modifierFlags`, `clickCount` from `tapCount`, and `buttonMask.contains(.secondary)` makes it
   `rightMouseDown`/`Dragged`/`Up` (`buttonNumber` 1). A pointer release sends no `pointerExited`: the
   pointer is still over the view. A finger's touch keeps its stage 1 path. A `UIHoverGestureRecognizer`
   gives `mouseMoved` and, on leaving, `pointerExited`; it reports nothing while a press is down.
2. **Two-finger scroll** is a `UIPanGestureRecognizer` with `allowedScrollTypesMask = .all` and
   `allowedTouchTypes = []`, delivering `.scrollWheel` with phases `began`/`changed`/`ended`, `isPrecise`
   true and the step of the pan's translation as the delta (UIKit's sign is AppKit's natural scrolling).
   iPadOS sends no momentum, so on `ended` `UIKitScrollMomentum` glides from the recognizer's velocity with
   `ScrollDeceleration` (the framework's, `MetalUIPlatform`, so Task 5 reuses it) and emits
   `momentumPhase` `began`/`changed`/`ended` from its own display link. A new `began`, a pointer press or the
   view leaving its window stops it with a zero-delta momentum `ended`.
3. **Deceleration rate** is `UIScrollView.DecelerationRate.normal`, 0.998 per millisecond, a named constant
   (`UIKitScrollMomentum.normalRate`); probe `IOS-S1` confirms it (the controller reconciles at merge). One
   stop threshold: `ScrollDeceleration.finishedBelow` is **1 point per second** and the momentum driver uses
   `isFinished`, so Task 5's touch scrolling stops where this does; the distance left at 1 is
   `1 / 1000 / 0.002` = 0.5 points, so the emitted total is within a point of the glide's whole distance.
   (First version: 15 here and 1 in the driver; fix round 1 made it one.) `ScrollDeceleration` treats
   `rate == 1` as a line and a negative time as 0.
4. **Pinch** is a `UIPinchGestureRecognizer` with `allowedTouchTypes = [.indirectPointer]`, delivering
   `.magnify` with the step's additive magnification (`scale` less the last scale). Whether the trackpad's
   pinch passes that filter is a human check (`UK-G` H4).
5. **Keys.** The host view is first responder and takes `pressesBegan/Ended/Cancelled`. A modifier key is
   `.modifiersChanged` (the held set, from the usages down). Every other key is `.keyDown` (repeat when its
   usage was already down), then `.textInput(characters)` when the window did not claim it, it is printable
   and no ⌘ or ⌃ is held: AppKit's order for a field with no input method. A claimed press is not passed
   to `super`; an unclaimed non-text one is, so the system's key commands see it. Task 8's `UITextInput`
   owns text from here on and must stop this `.textInput` when it lands, or a typed letter arrives twice.
6. **One table** (`UIKitKeyMapping.keyEvent(hidUsage:...)`, pure) spells every special key as `AppKitPlatform`
   passes it: arrows U+F700..F703 (up, down, left, right), F1..F12 U+F704..F70F (F13..F20 U+F710..F717),
   Insert U+F727, forward delete U+F728, Home U+F729, End U+F72B, Page Up U+F72C, Page Down U+F72D, Return
   `"\r"`, keypad Enter `"\u{3}"`, Escape `"\u{1B}"`, Backspace `"\u{7F}"`, Tab `"\t"` and ⇧Tab `"\u{19}"`.
   UIKit's own strings for those keys are ignored. `unshiftedKey` (UIKit has none): a letter's lowercase,
   and a digit or US punctuation key's plain character only when the key's characters are the US shifted
   ones, so another layout leaves it empty. `isKeypad` from the usage.
7. **Pointer style.** `setPointerStyle` goes to the host view, which owns a `UIPointerInteraction`:
   `.iBeam` is `.verticalBeam(length: 20)`, `.verticalIBeam` `.horizontalBeam(length: 20)`, `.hidden`
   `UIPointerStyle.hidden()`; every other style shows the system pointer until stage 3.
8. `ScrollDeceleration` and `rubberBand(_:dimension:coefficient:)` are public in `MetalUIPlatform` (plan
   Task 5's, created here because this task consumes them): `offset(t) = v/1000 * (rate^(1000t) - 1) /
   ln(rate)`, `velocity(t) = v * rate^(1000t)`, finished below 1 point per second;
   `rubberBand = (1 - 1/(excess * coefficient/dimension + 1)) * dimension`, signed like the excess.

9. Edges (fix round 1): a hover that ends or is cancelled during a pointer press still sends `pointerExited`;
   resigning first responder or leaving the window clears the held keys and sends `.modifiersChanged([])`;
   a pan's `.ended` carries the translation since the last `.changed`.

**Human checks (not run; the Simulator's I/O menu cannot be clicked headlessly):** `H1` hover moves the
hover state and shows a tooltip; `H2` a wheel or two-finger scroll scrolls and glides, a press stops it;
`H3` a ⌘ shortcut fires and a typed letter reaches a field; `H4` a trackpad pinch magnifies and a
two-finger touch does not; `H5` the I-beam shows over text.

## UK-H — safe areas

**Decision.** SwiftUI's model, probe `swiftui-ios-safe-area.swift` arms `IOS-A1`..`A9` (18 Pro, iPad and, for `A8d`, `A8e`, `A9a`..`A9c`, the iPhone Air: 420 x 912, top 68, bottom 34).

1. **One idea: a safe line per edge, kept out of line.** (*Amended by the fix section, item 1: the table is held on the window's `LayoutMemo` and cleared in `Frame.computeRootLayout`, not by `reset`.*) `LayoutTree.safeAreaTable` (`package`, an optional class reference, `nil` on every tree that places no safe-area layout) holds, per node, the absolute lines of the safe region for that node and everything below it. A node *touches* an edge when its placed rect sits on that line (0.5 pt); its **unsafe depth** there is the distance from the line to the window's edge, else 0. That function (`LayoutTree.safeAreaDepths`, walking `nativeParents` to the nearest recorded ancestor) answers `GeometryProxy.safeAreaInsets`, the growth of `ignoresSafeArea`, of a shape-style or legacy background and of a scroller's clip. Plain nodes and `.padding` never move a line.
2. **Window insets.** `PlatformWindow.safeAreaInsets` / `onSafeAreaInsetsChange` (defaulted: zero, never reports; `UIKitHostView.safeAreaInsetsDidChange` feeds them; `TestWindow.setSafeAreaInsets`). `Window` stamps them into `rootEnvironment` as the custom key `SafeAreaWindowInsetsKey` **only when not zero**; `Frame.computeRootLayout` then wraps the root in `SafeAreaRootLayout` (a layout node, no element): it fills a finite offer, centres the child at its answer inside the insets (`A3`) and installs the table. A change of insets marks the window dirty.
3. **`ignoresSafeArea(_:edges:)`** is `IgnoringSafeAreaLayout`: the answer is the child's, so the parent never sees growth (`A8c`'s sibling stays); at placement the rect grows by the depths on the named edges, the child is re-measured at the grown size and placed anchored toward the side it grew (`A8c` top, `A8d` bottom, leading by symmetry; a flexible child fills). A node that touches nothing is unchanged (`A8a`, `A8e`); the content of an ignoring node sees depth 0 on the grown edges (`A9b`). Without window insets the modifier adds no node. `SafeAreaRegions.keyboard` is accepted and has no effect until stage 2: **a divergence, 265.**
4. **Backgrounds** (`A4a`/`A4b`) (*amended by the fix section, items 2 and 6: growth is asked for with `growing:`, `paintNode` is set only by `paintLayer`, and only square plain fills grow*): `.background(Color)`/material (`ModifiedContent`), the ShapeStyle and gradient overloads of `BackgroundModifier` (`extendsUnderBars`, an `IgnoringSafeAreaLayout` around the fill only in a window with insets) and a legacy `Box`/`Stack` fill with no border or clip grow at paint time, layout unchanged. `background { view }` does not grow. The paint site sets `SafeAreaTable.paintNode`, consumed by `Frame.backgroundBounds`.
5. **Scrollers** (`A5`, `A6`, `A7b`): no layout change. The viewport already is the safe region (row 0 at the safe line, the last row resting on it); only the **clip** (`Frame.scrollClip`, both `ProposalScrollView` and `ScrollView`) grows by the viewport's depths, so content shows under the bars. Indicator and clamp keep the viewport.
6. (*Amended by the fix section, items 3 and 4: right-to-left placement and translation.*) **`safeAreaInset`** (`SafeAreaInsetLayout`, both edge types, spacing 8 by default, `A6`: bar flush on the edge, content less bar and spacing) and **`safeAreaPadding`** (`SafeAreaPaddingLayout`, `A7`) move the safe line of their content inward; the bar keeps the inherited lines. The layouts are deliberately **not `Hashable`**, so no placement memo restores a subtree holding one without rewriting its table entries.
7. **Cost.** No `Frame` field, no `EnvironmentValues` property (fingerprint 38), no node-enum change. A desktop frame stamps nothing and reads an empty dictionary once; each reader is a nil test. `GeometryProxy` gained a stored `safeAreaInsets` (16 bytes): the geometry, scope-forward, decoration, frame-timing, retained and scroll suites (916 tests) hold every pin unchanged.

**Carried.** Presentations laid out at the full window are not inset (sheets, stage 2). Landscape was not probed (the harness is portrait): a leading single-sided arm is by symmetry.

**Fix round 1 (Task 8 review).**

1. **The table is cleared at the start of every layout** (`Frame.computeRootLayout`): `LayoutTree.reset` has no production caller, so a table kept on the window's memo outlived its frame. A window whose insets drop to zero stops reporting, growing and keeping the desktop fast path.
2. **Growth is asked for, never inherited.** `PaintPass.paintDecoration(..., growing:)` takes the node explicitly; only `Box`, `Stack` and the legacy layer decoration pass it, and only a square, borderless, clip-free plain fill with no glass and no hover or focus colour grows (rounded fills, `Text`, `TextField`, `Slider`, `ProgressView`, `TextEditor`, `CodeView` and list highlights do not). `SafeAreaTable.paintNode` is set only by `paintLayer`, immediately before the layer's `_paint`, and read there by the two `.background` cases of `LayoutModifier` and by the legacy layer decoration (`ModifierLayer._paint`, `ModifiedContent.swift`, which passes it as `growing:`). A desktop frame (no table) takes the old path before anything is computed.
3. **Right-to-left.** The engine reflects a custom layout's placements under `LD-A`, so the safe-area layouts compute physically (lines, depths and edges are physical; `leading` is read from the environment when the node is built) and reflect their own placement request first (`put`), which the engine's reflection undoes. One arm per modifier.
4. **Translation refuses by name** (`safeAreaTable`) wherever a record could hold a depth made at another position: `movedPaintRecord`, `movedPrepaintLedger`, `movedCombinedLedger`, `movedGeometryNotes` and `translatedGeometryNotes` (whose `remade` rebuilds no insets). Only a window with insets pays (a redo).
5. **A scroller turns its scroll-axis safe area into its own inset** (probe `IOS-A10`): its content touches no safe line on that axis (row 0's background does not grow, readers report 0); the cross axis is passed on (landscape was not probed). Done by the scroll viewport's placement writing lines for its content with the scroll-axis edges at minus infinity.
6. Edges are compared **rounded**, within half a point inclusive (a 44.5-point bar puts a line at x.5 that its content must touch), and a growing rect adds the distance from the node's **own edge** to the window's, so it reaches the window exactly (the proxy reports the line's depth, 78.5), so layout (unrounded rects) and paint (stored, rounded rects) agree. With a table no placement is restored from the layout memo (it would skip the table entries the layouts write).
7. `safeAreaPadding(_ edges: Edge.Set = .all, _ length: Pixels? = nil)`: `nil` is "the system default spacing amount" of SwiftUI's documentation, 16 points here. `SafeAreaRegions.RawValue` is `UInt`.
8. **Memo and timing.** On iOS every shape-style or gradient `background` adds a non-Hashable `IgnoringSafeAreaLayout` around its fill, so its ancestors lose their layout memo (a keyed subtree needs every node Hashable); the memo is also bypassed for placement while a table exists. This growth happens **at layout time** (the fill's own node is placed grown) for the shape-style overloads, and **at paint time** for `.background(Color)`, material and the legacy `Box`/`Stack` fills. A desktop frame is unaffected.

**Fix round 2.** Half-point lines are touched (`<=`), growth is measured from the node's own edge, and the audit found no framework control that grows: a bordered, prominent and plain `Button`, a `List` and a `Table` flush with the top line stay inside the safe area (`Section` is transparent and adds no fill).

**Fix round 3: the translation refusal is narrowed (supersedes fix item 4 and the wheel-step half of "Carried").** A wheel step on an inset window cost 361 requests and 80,795 allocations against 1 and 22,302 without insets, so a retained record now refuses by `safeAreaTable` only where the move could change a depth it read (`Frame.safeAreaRefusesMove`): its layout origin moves along an axis on which a safe line is finite for one of its top nodes, or a safe-area layout lies inside the occurrence. Content under a scroll viewport has no line on the scroll axis (probe `IOS-A10`) and a scroll step moves the offset, never the layout origin (`LayoutShift.layoutX/Y` is zero), so a step never refuses; a header that grows above a row in a scroller does not either (its vertical lines are minus infinity). A sibling that moves an occurrence onto a top line still refuses and redoes (the retained top-line test). No bit is stamped on a record: the answer is computed from the live table at the decision, so no stored field was added (no `RetainedRecord` or `CapturedPrimitive` size moved). A geometry note keeps its insets (`GeometryNoteRecord.safeAreaInsets`, the one added field, on a record made per geometry scope), so a note remade by a scroll step or an effect translation reports what it reported. Measured (`anInsetWindowCostsWhatItCosts`, alone in its process): idle 1 request, 17,499 allocations without insets and 21,548 with (1.23x); one wheel step 1 request, 22,302 allocations without and **1 request, 26,274 with (1.18x)**. A row can grow under a scroller across the scroll axis (side insets), and still does after a step (`aRowThatGrewUnderAScrollerRegrowsAfterAWheelStep`).

**Carried.** The placement-memo bypass (idle 1.23x): while a table exists no placement is restored from the layout memo. Narrowing plan: stamp the memo entries that wrote or read the table, and restore a keyed subtree that holds none. The refusal is by lines, so an occurrence that never read a depth but moves across a finite line (a non-scrolling stack under a growing header) still redoes on an inset window; a per-record "read a depth" bit would narrow it further.

**Fix round 4.** The "safe-area layout inside the occurrence" arm is deleted (`safeAreaTableHoldsEntry` and its kernel test): lines are only ever inherited, shifted by a constant, or set to minus infinity, so a layout below an occurrence's top nodes cannot make a depth change that the lines around the top nodes do not. A row under a vertical scroller that holds a nested horizontal `ScrollView`, `safeAreaPadding` or `safeAreaInset`, moved by a sibling above, translates with no refusal and no redo (`aRowHoldingANestedScrollerMovedBySiblingAboveIsNotRedone`). (Reverted by fix round 5: a line on the window edge counts.) The paint refusal is counted and traced by name through `paintTranslation` like the others, so the prepaint path's `recordCannotMove` no longer hides it.

**Carried (fix round 4): no fingerprint catches a depth change without a move.** A retained key is made of rects, interiors and the ambient; a depth that changes while the occurrence's rect does not (a symmetric `safeAreaPadding` change around an overflowing fixed-height child can keep the child's rect while its line moves) is not seen by `safeAreaRefusesMove` (which asks whether the layout origin moved) nor by any key. It is contrived and not covered.

**Fix round 5 (amends fix round 4, item 2).** The window-edge narrowing is reverted: **every finite line on the moved axis refuses again.** A conditional `safeAreaInset` bar on an edge with no system inset moves its content's line from the window's own edge to the bar's edge, and a record made with the bar baked a depth equal to the bar; skipping the window-edge line left that record translated and stale (`aToggledLeadingBarMovesARetainedOccurrenceAndItIsRedone`: bar on, leading 50 and the fill from x = 0; bar off, the occurrence is redone, leading 0 and the fill at its new place). The cost accepted: an occurrence that a sibling moves sideways between two lines on the window's own edges (portrait left 0, right 420) is redone on an inset window. The nested-scroller cost pin stays (its vertical lines are minus infinity, and the move is vertical). The refusal is counted exactly once per frame at the paint path (`aRetainedOccurrenceMovedOntoTheTopLineGrowsAndReports` asserts `== 1`; the prepaint path reports `recordCannotMove` and counts nothing).

## UK-I — platform services: clipboard, file dialogs, alerts

**Decision.**

1. **Clipboard** (`UIKitClipboard.swift`) is `UIPasteboard.general` with the AppKit backend's semantics: a
   write replaces everything, zero-byte `.now` representations are dropped, `false` with the pasteboard
   untouched when nothing remains. A `.later` representation is exported at write time (the pasteboard's
   `items` API takes no lazy provider). An item's identifiers are listed sorted (a dictionary has no order).
   The change handler fires once after an own write and on `UIPasteboard.changedNotification` when
   `changeCount` differs from the last seen. `setClipboardCommands` is a no-op until stage 2 (the Edit menu).
2. **File dialogs** (`UIKitFileDialog.swift`): `UIDocumentPickerViewController`. Open: `forOpeningContentTypes:`
   with `asCopy: false` (in place); `.folder` for a directory request (`PlatformFileDialog.canChooseDirectories`),
   `.item` for no type or `public.data`/`public.item`; `allowsMultipleSelection` and `directoryURL` as asked.
   Save: `forExporting:` a temporary empty file named `defaultFilename`, removed with the answer. The answer
   is `.fileDialogResult` with the picked URLs' **paths**, queued after the delegate returns; each URL has had
   `startAccessingSecurityScopedResource()` called and **it is left open** for the app (Task 10's `docs/ios.md`
   says so and tells apps to keep a bookmark). UIKit has no confirming-button title: `prompt` is not shown;
   `message` is the picker's title when `title` is `nil`.
3. **Alerts** (`UIKitAlert.swift`): `UIAlertController`, buttons added in the seam's order, `isCancel` →
   `.cancel` (the first only; UIKit allows one), `isDestructive` → `.destructive`, `isDefault` → preferred
   action. The pressed button's index is queued as `.alertResult` after the handler returns, so the core runs
   the action before `isPresented` flips (`SV-AS`). `makeAlertController(for:style:)` builds `.actionSheet`
   anchored by a popover at the window centre, but the seam carries no style, so `presentAlert` uses `.alert`
   for every request; a confirmation dialog's sheet needs a `PlatformAlert` field (later).
4. One presentation at a time, as AppKit's one sheet: `presentFileDialog`/`presentAlert` answer `false` while
   one is shown or the view is in no window. The presenter is `hostView.window?.rootViewController`, else the
   host view's responder-chain controller. `dismissPresentation(token:)` dismisses the controller and
   suppresses its answer. The services' state is one stored property on `UIKitWindow` (`services`).
