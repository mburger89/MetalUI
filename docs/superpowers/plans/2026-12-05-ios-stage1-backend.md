# iOS/iPadOS Stage 1 — the UIKit Backend — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the spike (`fc96d527`) into a real UIKit backend: scenes and lifecycle, touch presses and touch scrolling with iOS physics, pinch, the iPad keyboard and trackpad, safe areas, and the platform services Foil and Alloy need. Desktop apps must pay nothing for any of it.

**Architecture:**
- **The backend.** `Sources/MetalUIUIKit` is a `Platform`/`PlatformWindow` conformer over `UIWindowScene` + `CAMetalLayer`, reusing `MetalUIRender` and CoreText unchanged.
- **Raw touches go to the core.** The backend reports raw touches as a new `InputEvent.touch(TouchEvent)`. The core (`Sources/MetalUI`) decides press vs. scroll vs. pinch:
  - It turns presses into the existing mouse pipeline, with the input source marked `.touch` so hover, tooltips and pointer styles stay silent.
  - It drives scrollers through a new touch-scroll model: 1:1 drag, decay deceleration, rubber-band overscroll held out of line.
- **Testing.** Touch semantics are tested on macOS through `TestWindow`. Backend mapping is tested on the iOS simulator through a nested package, `Examples/iOSDemo`.

**Tech Stack:** Swift 6.4, UIKit, Metal, CoreText, Swift Testing, `xcodebuild` for the simulator.

**Spec:** `docs/superpowers/specs/2026-12-05-ios-ipados-design.md` (§5 and §5.7 are this plan's requirements; read both).

## Global Constraints

- iOS deployment floor **18** (`Package.swift` `platforms: [.macOS(.v14), .iOS(.v18)]`); raise only if a build forces it, never lower.
- **No desktop cost moves.** No existing test may change a number. This includes:
  - every existing steady-frame pin: element requests, allocations, bytes, `theRedoneWorkFieldsAddNothingToAnIdleFrame` 19,378 bytes, `MemoryLayout<FrameWork>.stride == 560`;
  - the environment fingerprint (38 fields);
  - the `Frame` stored fields.

  New iOS state lives out of line (an optional class reference that is `nil` on desktop, or a custom `EnvironmentKey`, as `MenuIndicatorKey` does).
- `canImport(MetalUIAppKit)` and `canImport(MetalUIUIKit)` never both hold in one build.
- Project rules from `CLAUDE.md` and `docs/rules/` apply:
  - Swift Testing, with every new test reddened by a reverted mutation (`docs/practices/verifying-tests-can-fail.md`).
  - `swiftlint lint --strict --baseline .swiftlint-baseline.json` prints nothing.
  - Every new public declaration has a `///` comment and a row in `docs/probes/closeout-inventory-map.tsv`.
- **Rulings:**
  - `PB-B` goes in `docs/superpowers/2026-09-30-platform-boundary-decisions.md`.
  - Backend rulings use the new prefix **`UK-`** in a new `docs/superpowers/2026-12-05-ios-backend-decisions.md`. Each task appends its own rulings: `UK-A` first, read the last `## UK-` heading for the next id.
  - Divergences take labels from **258** upward. Check `docs/rules/divergence-labels.md` first, because other branches may have reserved some.
- Before each commit, run on macOS: `swift build` and `swift build --build-system native --build-tests`. The tasks name the test filters to run. Run the full suite once at Task 10.
- SDL backend: `Backends/SDL` is its own package. Any `InputEvent` change must also build there (`cd Backends/SDL && swift build`).
- Commits end with:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_0195iKYnHBX8wKt5GS2ijQcn
  ```
- Simulator for local runs: "iPhone 18 Pro" (`86B76865-109A-4E54-B030-BE4936099CE8`) and an iPad Pro 13-inch (M5). Shut down every simulator you boot before you finish.

## Review Focus

1. **A quick tap on a `Button` inside a `ScrollView`,** lifted before the press delay, still fires once. Test: Task 4 `aQuickTapInsideAScrollerFiresBeforeTheDelay`.
2. **A drag that starts on a `Button` and scrolls** never fires the button and never leaves it highlighted. Test: Task 5 `aScrollThatStartsOnAButtonNeverFiresIt`.
3. **A resize while overscrolled or decelerating** (rotation, Stage Manager, the Duo folding) ends with the offset clamped into the new range, with no stuck overscroll. Test: Task 5 `aResizeDuringOverscrollSettlesInsideTheNewRange`.
4. **Backgrounding mid-gesture or mid-deceleration** cancels the touch (no click), stops the deceleration and encodes no GPU work while backgrounded. Tests: Task 3 `noFrameIsEncodedWhileBackgrounded` and Task 5 `aCancelledTouchMidScrollSettlesWithoutAClick`.
5. **Content shorter than the viewport** bounces as SwiftUI's `.automatic` bounce behaviour does (probe `IOS-S3`) and never takes a non-zero offset at rest. Test: Task 5 `aFittingScrollerBouncesAndRestsAtZero`.

---

### Task 1: Package shape, backend skeleton, iOS test host, CI

**Files:**
- Modify: `Package.swift` (product `MetalUIUIKit`; `MetalUITests` and `MetalUIPlatformTests` keep `MetalUIAppKit` but conditioned `.when(platforms: [.macOS])`)
- Modify: `Sources/MetalUI/App.swift`: the iOS branch builds the device and pipelines exactly as the macOS `init()` does (`BackgroundPipelines`), then `UIKitPlatform(renderer:)`
- Modify: `Sources/CPseudoTerminal/CPseudoTerminal.c` and `Sources/MetalUITerminal/PseudoTerminal.swift`: compiled out under `TARGET_OS_IPHONE` / `os(iOS)`; the emulator and the rest of the target stay
- Split `Sources/MetalUIUIKit/UIKitPlatform.swift` into `UIKitPlatform.swift`, `UIKitWindow.swift`, `UIKitHostView.swift` and `UIKitLayerSurface.swift`. Delete the spike's debug synthesizer, the pan recognizer and the momentum code. Touches keep the spike's mouse mapping until Task 4.
- `UIKitLayerSurface.present(_:in:onPresented:)` reports present times with `MTLDrawable.addPresentedHandler`, which the iOS SDK has from 10.3; check it against the SDK interface.
- Delete: `Spikes/ios/`
- Create the `Examples/iOSDemo/` package:
  - `Package.swift`, following Jotter's pattern: `.package(name: "MetalUI", path: "../..")`.
  - Executable `iOSDemo`, which runs `MetalUIDemoContent`'s default demo.
  - Test target `iOSBackendTests` (Swift Testing).
  - `build-app.sh`: given `simulator`, it assembles `build/iOSDemo.app` as the spike's script did, with `UIDeviceFamily` [1, 2] and all four orientations.
- Create: `scripts/ios-ci.sh`. It builds the root `MetalUI` scheme for `generic/platform=iOS Simulator` and `generic/platform=iOS`, then runs `xcodebuild test -scheme iOSDemo-Package` in `Examples/iOSDemo` on the first available iPhone simulator.
- Modify: `.github/workflows/swift.yml`: new job `ios` on `xcode-27` that runs `scripts/ios-ci.sh`.
- Modify: `docs/probes/closeout-public-api.sh`: add `MetalUIUIKit` to `TARGETS`. If the census builds symbol graphs for macOS only, census this target with the iOS simulator triple and say so in the script.
- Modify: `docs/superpowers/2026-09-30-platform-boundary-decisions.md`: append `## PB-B` (the user reversed `PB-A` on 2026-12-05: iOS and iPadOS supported, tvOS/watchOS/visionOS still out; cite the design spec). Move its "Next unused" line.
- Create: `docs/superpowers/2026-12-05-ios-backend-decisions.md`, prefix `UK-`, with `UK-A` (the package shape and the one-scene rule; see Task 3). Add the prefix to `docs/rules/decision-prefixes.md`.

**Interfaces:**
- Produces:
  - `public final class UIKitPlatform: Platform`, with `public init(renderer: Renderer)`.
  - `final class UIKitWindow: NSObject, PlatformWindow`, with `let hostView: UIKitHostView`.
  - `final class UIKitHostView: UIView`.
  - `Examples/iOSDemo` as the place for every iOS-only test.

- [ ] **Step 1: Write the failing iOS test** `Examples/iOSDemo/Tests/iOSBackendTests/WindowGeometryTests.swift`:
  ```swift
  @Test @MainActor func aWindowsSizeAndScaleComeFromItsView() throws {
      let w = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 3)
      #expect(w.contentSize == Size(width: Pixels(390), height: Pixels(844)))
      #expect(w.scaleFactor == 3)
      #expect(w.surface.layer.drawableSize == CGSize(width: 1170, height: 2532))
  }
  @Test @MainActor func aResizeReportsTheNewSizeOnce() throws { /* resize 390x844 -> 844x390; onResize called exactly once with (844x390, 3) */ }
  ```
  `UIKitTestSupport` (in the test target) hosts the window's `hostView` in a `UIWindow` of the given size, with a trait override for the scale.
- [ ] **Step 2: Run** `scripts/ios-ci.sh`. Expected: the build fails (`UIKitPlatform(renderer:)` missing, the spike layout).
- [ ] **Step 3: Implement** the files above. `layoutSubviews` (rotation, Stage Manager, the Duo fold) resizes the drawable and draws a frame synchronously, as the AppKit backend does during live resize (read its resize path first).
- [ ] **Step 4: Run** `scripts/ios-ci.sh`. Expected: both builds succeed and both tests pass.
- [ ] **Step 5: Run** `Examples/iOSDemo/build-app.sh simulator`, then install and launch on the iPhone simulator. Screenshot to the scratchpad. Expected: the default demo draws.
- [ ] **Step 6: Run on macOS** `swift build --build-system native --build-tests`, `cd Backends/SDL && swift build`, `zsh docs/probes/closeout-inventory-check.sh` and `zsh docs/probes/closeout-undocumented.sh` (all print nothing new). Commit: `UK-A: the UIKit backend's package shape, iOS test host and CI job (PB-B)`.

---

### Task 2: The iOS probe harness and the stage-1 probes

**Files:**
- Create: `docs/probes/ios/run-probe.sh <probe.swift>`. It:
  1. compiles one SwiftUI file with `xcrun -sdk iphonesimulator swiftc -target arm64-apple-ios18.0-simulator`;
  2. wraps it in an `.app` (scene manifest, both device families);
  3. installs and launches it with `xcrun simctl launch --console-pty --terminate-running-process`;
  4. prints the app's stdout. The probe calls `exit(0)` when it is done.

  The device is the first argument, with the iPhone 18 Pro as the default.
- Create: `docs/probes/swiftui-ios-safe-area.swift`, arms `IOS-A1`..`IOS-A8`, each printing frames in global coordinates on iPhone and iPad:
  - `A1`: root `Color` with no modifier.
  - `A2`: root `Color.ignoresSafeArea()`.
  - `A3`: root `VStack { Text; Spacer }`.
  - `A4`: `.background(Color.red)` on a safe-area-bound `VStack`. Does the fill extend under the bars?
  - `A5`: root `ScrollView` of 40 rows: the ScrollView's frame, and the first row's frame at rest.
  - `A6`: `.safeAreaInset(edge: .bottom) { 50-pt bar }` around a `ScrollView`.
  - `A7`: `.safeAreaPadding(20)`.
  - `A8`: `.ignoresSafeArea(edges: .top)` on a child that is not at the edge.
- Create: `docs/probes/swiftui-ios-scroll.swift`, arms `IOS-S1`..`IOS-S6`. It finds the `UIScrollView` behind a SwiftUI `ScrollView` and prints:
  - `S1`: `decelerationRate`.
  - `S2`: `delaysContentTouches`, and the `UIScrollViewDelayedTouchesBeganGestureRecognizer` delay if readable.
  - `S3`: `bounces`, `alwaysBounceVertical` and `alwaysBounceHorizontal` for fitting and overflowing content, with the default `scrollBounceBehavior`.
  - `S4`: `contentInsetAdjustmentBehavior` and `adjustedContentInset` at the root.
  - `S5`: the pan recognizer's `minimumNumberOfTouches`.
  - `S6`: the `UILongPressGestureRecognizer` `minimumPressDuration` behind `.contextMenu`.
- Each probe file carries the standard header (request, date, HOW TO RUN, FINDINGS per arm, a RECORDED footer from two identical runs).

**Interfaces:**
- Produces the measured constants every later task cites by arm id:
  - `IOS-S1` → `TouchScrollConstants.decelerationRate`
  - `IOS-S2` → `TouchConstants.pressDelay`
  - `IOS-S3` → the bounce rule
  - `IOS-S6` → `TouchConstants.longPressDuration`
  - `IOS-A*` → the safe-area tests in Task 8

  Touch slop (UIKit's 10 pt) and the rubber-band coefficient (0.55) cannot be read programmatically. Record them as approximations in `UK-B`.

- [ ] **Step 1:** Write `run-probe.sh` and a trivial probe that prints the safe-area insets of the root view. Run it on the iPhone. Expected: a non-zero top inset is printed and the app exits 0.
- [ ] **Step 2:** Write and run both probes twice on the iPhone and once on the iPad. Expected: byte-identical output across the two iPhone runs.
- [ ] **Step 3:** Append `UK-B`, the stage-1 constants and which are measured vs. approximated. Commit: `UK-B: iOS probe harness; safe-area and scroll probes`.

---

### Task 3: Scenes, lifecycle and window traits

**Files:**
- Create: `Sources/MetalUIUIKit/UIKitSceneDelegate.swift`
  - An app delegate whose `application(_:configurationForConnecting:options:)` returns a configuration with `UIKitSceneDelegate`.
  - The scene delegate makes `UIWindow(windowScene:)` and a root `UIKitViewController` whose `view` is the first unattached `UIKitWindow.hostView`.
  - It maps `sceneDidBecomeActive`, `sceneWillResignActive`, `sceneWillEnterForeground` and `sceneDidEnterBackground` to scene phases, `sceneDidDisconnect` to `onClose`, and URL contexts (connection options and `scene(_:openURLContexts:)`) to `UIKitPlatform.onOpenURLs`. URLs are parked until a handler is set, as `AppKitApplicationDelegate.swift:35-68` does.
- Modify: `UIKitPlatform.openWindow`: a second call while one window exists throws `UIKitPlatformError.oneSceneOnly` (`UK-A`).
- Modify: `Sources/MetalUIPlatform/Platform.swift`, adding `PlatformWindow` members with defaults in the existing defaulted-members extension:
  - `var scenePhase: PlatformScenePhase { get }`, defaulting to `.active`;
  - `var onScenePhaseChange: ((PlatformScenePhase) -> Void)? { get set }`, defaulting to get `nil` and a setter that ignores the value.
  - `public enum PlatformScenePhase: Sendable { case active, inactive, background }`.
- Create: `Sources/MetalUI/ScenePhase.swift`:
  - `public enum ScenePhase: Comparable, Hashable, Sendable { case background, inactive, active }`, SwiftUI's order.
  - `extension EnvironmentValues { public var scenePhase: ScenePhase }` through a custom `EnvironmentKey` whose default is `.active`.
- Modify: `Sources/MetalUI/Window.swift`:
  - Read `scenePhase` at init and subscribe to `onScenePhaseChange` beside the other change callbacks (~L1150).
  - In `buildAndAdoptFrame`, stamp the key into `rootEnvironment` **only when the phase is not `.active`**, so a desktop frame does no new work.
- Modify: `UIKitWindow`:
  - Stop the display link in `.background`.
  - `renderer.beginFrame()` returns `nil` while backgrounded.
  - Traits (`registerForTraitChanges`) drive `onAppearanceChange`.
  - Reduce motion, reduce transparency and increase contrast notifications drive their existing callbacks.
  - The status bar is visible.
- Modify: `Sources/MetalUITesting/HeadlessPlatformWindow.swift`: add `simulateScenePhase(_:)`, and `TestWindow.setScenePhase(_:)`.
- Modify: `Examples/iOSDemo/build-app.sh`: add a `UIApplicationSceneManifest` with `UIApplicationSupportsMultipleScenes` false.

**Interfaces:**
- Produces: `PlatformScenePhase`, `PlatformWindow.scenePhase` / `onScenePhaseChange`, `ScenePhase`, `EnvironmentValues.scenePhase` and `TestWindow.setScenePhase(_ phase: PlatformScenePhase)`.

- [ ] **Step 1: Write failing macOS tests** in `Tests/MetalUITestingTests/ScenePhaseTests.swift`:
  - `theScenePhaseIsActiveByDefault` (a view reading `@Environment(\.scenePhase)` sees `.active`).
  - `aPhaseChangeReachesTheEnvironmentAndOnChange` (`setScenePhase(.background)`: the view reads `.background`; `onChange(of: scenePhase)` fires once with `(.active, .background)`).
  - `aDesktopFrameCostsWhatItDidWithScenePhase`: idle-frame element requests and allocations equal the numbers measured on this branch before the change. Record them in the test with the commit they came from.
- [ ] **Step 2:** Run `swift test --filter ScenePhaseTests`. Expected: compile failure, then failures.
- [ ] **Step 3:** Implement. Then write the iOS tests in `Examples/iOSDemo/Tests/iOSBackendTests/LifecycleTests.swift`:
  - `scenePhasesMapFromActivationStates`, using a pure `PlatformScenePhase(_ state: UIScene.ActivationState)`: `.foregroundActive` → `.active`, `.foregroundInactive` → `.inactive`, `.background` and `.unattached` → `.background`.
  - `noFrameIsEncodedWhileBackgrounded`: after `sceneDidEnterBackground`, `beginFrame()` returns `nil` and the display link is paused.
  - `aSecondWindowThrowsOneSceneOnly`.
- [ ] **Step 4:** Run `swift test --filter ScenePhaseTests` and `scripts/ios-ci.sh`. Expected: PASS.
- [ ] **Step 5:** Launch the demo in the simulator, then background and foreground it (`xcrun simctl launch` another app, then relaunch). Expected: no crash, and drawing resumes. Append `UK-C` (scene phase, background rendering, one scene). Commit.

---

### Task 4: Touch events and touch presses

**Files:**
- Modify: `Sources/MetalUIPlatform/InputEvent.swift`. Add `case touch(TouchEvent)`:
  ```swift
  public struct TouchEvent: Sendable, Equatable {
      public var id: Int                 // stable for one finger, began..ended
      public var phase: TouchPhase       // began, moved, ended, cancelled
      public var position: Point<Pixels> // window points
      public var tapCount: Int
      public var timestamp: Double?      // same clock as ScrollEvent.timestamp
  }
  public enum TouchPhase: Sendable, Equatable { case began, moved, ended, cancelled }
  ```
  Update every exhaustive switch over `InputEvent`: `Window`, `FrameTiming`, `MenuSession`, `Gesture`, `noteModifiers`, AppKit and `Backends/SDL`. SDL ignores the new case.
- Refactor: move the body of `Window`'s `platformWindow.onInput` closure (`Window.swift:1185`) into `func handleInput(_ event: InputEvent) -> Bool`. Behaviour is unchanged, and the closure calls it.
- Create: `Sources/MetalUI/TouchInput.swift`:
  - `final class TouchSession`, held by `Window` as `var touchSession: TouchSession?`, nil until the first touch.
  - `Window.inputSource: InputSource` (`.pointer` or `.touch`, internal), set while a touch is being turned into mouse events.
  - `enum TouchConstants`, with `pressDelay` (`IOS-S2`), `slop` = 10 pt (`UK-B`), `longPressDuration` (`IOS-S6`) and `minimumTarget` = 44 pt.
- Modify: `Hover.swift` `updateHover`, `Tooltip.swift` `trackTooltip` and the pointer-style update. When `inputSource == .touch`, they keep the internal hovered set (so `Button`'s `isActive && isHovered` highlight works), but run no `HoverAttachment` callback, start no tooltip and set no pointer style. `dispatchScrollThumb` ignores touch-sourced events.
- Modify: `Sources/MetalUIUIKit/UIKitHostView.swift`:
  - Direct and pencil `UITouch`es become `.touch` events, with ids from a per-view `[ObjectIdentifier: Int]` freed on ended or cancelled.
  - `isMultipleTouchEnabled = true`.
  - The spike's mouse mapping is removed.
- Create: `Sources/MetalUITesting/TestWindowTouch.swift`, with public `///`-documented helpers:
  - `tap(at:)`
  - `touchDown(at:id:)`, `touchMove(to:id:)`, `touchUp(at:id:)` and `touchCancel(id:)`
  - `advance(by seconds: Double)`, a tick, if `TestWindow` has none
  - `longPress(at:duration:)`

  Add their inventory rows.

**Routing rules** (`Window.handleTouch(_:)`, primary touch = the first touch down while no touch session exists; later touches go to Task 6):
1. **Began.**
   - Hit-test at the point. If no hitbox with a click, gesture, text or value handler contains it, use the nearest one whose rect, grown to at least 44×44 about its centre, contains the point.
   - If that target has no enclosing scroller (the chain `dispatchScrollChain` walks), deliver `mouseMoved` + `mouseDown` (clickCount = tapCount) at once.
   - Otherwise hold the press as *pending*.
2. **Pending press.**
   - Delivered as `mouseMoved` + `mouseDown` when `pressDelay` elapses with the touch within `slop`, on the tick.
   - On `ended` before the delay: deliver `mouseDown` + `mouseUp` at once.
3. **Moved.**
   - The scroll takeover belongs to Task 5. Here, movement goes out as `mouseDragged` once the press has been delivered.
   - A pending press that moves past `slop` with no scroller to take it is delivered as a press, then the drag.
4. **Ended.** `mouseUp`, then the internal hover clears with no callbacks.
5. **Cancelled.** `cancelPress()`, a new internal function: `arena.abandon()`, clear `active`, no click, clear the internal hover.
6. **Long press.** A touch held within `slop` for `longPressDuration`, whose target is inside a `contextMenu` and whose arena has no `LongPressGesture`, cancels the press and opens the context menu at the point through `dispatchContextMenu`'s path.

**Interfaces:**
- Produces: `TouchEvent`, `TouchPhase`, `InputEvent.touch`, `Window.handleInput(_:)`, `Window.cancelPress()`, `TouchConstants`, `InputSource` and the `TestWindow` touch helpers (used by Tasks 5–6).

- [ ] **Step 1: Write failing macOS tests** in `Tests/MetalUITestingTests/TouchPressTests.swift`:
  - `aTapFiresAButtonOnce` (action count == 1).
  - `aTouchRunsNoHoverCallbackAndNoTooltip` (an `onHover` counter stays 0; a `.help` tooltip never shows after 2 s held).
  - `aHeldButtonIsHighlightedAndLiftOutsideDoesNotFire`: `ButtonStyleConfiguration.isPressed` is true while held; a lift 100 pt away fires 0.
  - `aQuickTapInsideAScrollerFiresBeforeTheDelay`: down/up 0.05 s apart inside a `ScrollView`, so the action fires once.
  - `aPressInsideAScrollerHighlightsOnlyAfterTheDelay`: not pressed at `pressDelay - 0.01`, pressed at `pressDelay + 0.01`.
  - `aCancelledTouchFiresNothing`.
  - `aTouchJustOutsideASmallButtonHitsIt`: a 20×20 button, a tap 10 pt beyond its right edge, fires once. A tap 30 pt beyond fires 0.
  - `aLongPressOpensTheContextMenu` (the menu is open after `longPressDuration` and the button did not fire).
  - `aDoubleTapReportsClickCountTwo`.
- [ ] **Step 2:** Run `swift test --filter TouchPressTests`. Expected: fails to compile.
- [ ] **Step 3:** Implement. The existing input suites must stay green: run `swift test --filter "Gesture|Button|Hover|Tooltip|ContextMenu|ScrollThumb"`.
- [ ] **Step 4:** iOS test `TouchMappingTests.touchIdsAreStableAndReused` (a pure id allocator: two fingers get 0 and 1; after both end, the next gets 0). Run `scripts/ios-ci.sh`.
- [ ] **Step 5:** Run `cd Backends/SDL && swift build`. Append `UK-D` (touch routing, input source, the 44-pt acquisition, long press). Commit.

---

### Task 5: Touch scrolling with iOS physics

**Files:**
- Create: `Sources/MetalUIPlatform/ScrollDeceleration.swift`. This is pure math, also used by Task 7's trackpad.
  ```swift
  public struct ScrollDeceleration: Sendable {
      public init(velocity: Double /* points per second */, rate: Double /* IOS-S1, per ms */)
      public func offset(at t: Double) -> Double   // v/1000 * (rate^(t*1000) - 1) / ln(rate)
      public func velocity(at t: Double) -> Double // v * rate^(t*1000)
      public func isFinished(at t: Double) -> Bool // |velocity| < 15 points per second (UK-E)
  }
  public func rubberBand(_ excess: Double, dimension: Double, coefficient: Double = 0.55) -> Double
      // (1 - 1 / (excess * coefficient / dimension + 1)) * dimension, signed like excess
  ```
- Create: `Sources/MetalUI/TouchScroll.swift`:
  - `final class TouchScrollSession`: scroller id, axis or axes, the finger's raw offset, a velocity tracker over the last 100 ms of samples, and the phase (`dragging`, `decelerating(ScrollDeceleration, start)`, `springingBack(start, from)`).
  - `final class OverscrollRegistry`, hosted on `StateTable` as `ScrollPhaseRegistry` is: `[GlobalElementID: (x: Double, y: Double)]`, nil until the first touch scroll.
- Modify: `ScrollChrome.resolveSlot` (`ScrollChrome.swift:295`): when the registry exists and has an entry for this scroller and axis, add it to the clamped offset before the device-pixel snap. With no registry the code path is unchanged.
- Modify: `TouchInput.swift`'s *moved* rule:
  - Past `slop` along an axis of a scroller in the touch's chain, start a touch scroll on the innermost scroller that scrolls in the movement's dominant axis. A same-axis inner scroller at its edge keeps the touch and bounces; nothing chains outward.
  - Starting the scroll cancels a pending or delivered press (`cancelPress()`).
  - **Exception:** if the press's arena holds a `DragGesture` whose `minimumDistance` was exceeded before the scroll slop was, the drag wins and no scroll starts (`UK-E`; human check).
- Modify: `Window`:
  - `func touchScroll(_ id: GlobalElementID, toFingerOffset: Double, along: Axis)` writes `ScrollState.offset` (clamped) and the overscroll, which is `rubberBand(raw - limit, dimension: viewport)`. It clears `glide` and stamps `lastScrollTime` (shows the indicator).
  - `advanceTouchScroll(to:)` is called from the tick beside `advanceScrollPhases`. It keeps the link alive through `noteActiveAnimation`.
  - **Release:** velocity from the tracker. If overscrolled, spring back to the edge over 0.5 s with the `.spring` the codebase already has for glides, `UK-E`. Otherwise decelerate. If deceleration crosses an edge, hand the remaining velocity into the overscroll, then spring back.
  - **Resize during overscroll or deceleration:** the session ends at the next frame and the overscroll is dropped (clamped).
- Modify: `ScrollPhaseChange.swift` `ScrollPhaseRegistry`: `touchBegan(_ id:)` reports `.interacting`, `touchDecelerating(_ id:)` reports `.decelerating`, and `touchEnded(_ id:)` reports `.idle`.
- Bounce rule: a scroller with content shorter than its viewport bounces when `IOS-S3` says SwiftUI's default does, and rests at 0.

**Interfaces:**
- Consumes: Task 4's routing and `cancelPress()`.
- Produces: `ScrollDeceleration` and `rubberBand` (public, in `MetalUIPlatform`), used by Task 7.

- [ ] **Step 1: Write failing tests** in `Tests/MetalUITestingTests/TouchScrollTests.swift` (a 40-row `ScrollView`, rows 44 pt, 400-pt viewport):
  - `theContentFollowsTheFinger`: a drag up by 120 pt over 6 moves gives offset 120 (± device-pixel snap).
  - `aFlingDeceleratesToWhereTheFormulaSays`: release at 1000 pt/s. Advance ticks until finished. The final offset equals `120 + ScrollDeceleration(velocity: 1000, rate: …).offset(at: ∞)` within 1 pt.
  - `aDragPastTheTopRubberBands`: a drag down by 100 pt at offset 0 gives presented offset `-rubberBand(100, dimension: 400)`. After release, the offset reaches 0 within 0.6 s of ticks.
  - `aScrollThatStartsOnAButtonNeverFiresIt` (Review Focus 2): the action count is 0 and `isPressed` is false after the scroll starts.
  - `phasesAreInteractingDeceleratingIdle`: `onScrollPhaseChange` sees exactly that sequence.
  - `scrollPositionFollowsATouchScroll`.
  - `theInnermostScrollerOnTheDraggedAxisTakesTheTouch`: a horizontal scroller inside a vertical one; a sideways drag moves only the inner one.
  - `aResizeDuringOverscrollSettlesInsideTheNewRange` (Review Focus 3).
  - `aCancelledTouchMidScrollSettlesWithoutAClick` (Review Focus 4).
  - `aFittingScrollerBouncesAndRestsAtZero` (Review Focus 5).
  - `aDesktopScrollerCostsWhatItDid`: idle frame and one wheel step of a `ScrollView` with no touch. Element requests and allocations equal those measured before this task. Use `ScrollKeyCostTests`' `measure` pattern and `.enabled(if: !rsVerifying)`.
- [ ] **Step 2:** Run `swift test --filter TouchScrollTests`. Expected: FAIL.
- [ ] **Step 3:** Implement. Then run `swift test --filter "Scroll|Retained|Translation"` with no failures. Run the same filter again with `METALUI_VERIFY_RETAINED=1`: no trap.
- [ ] **Step 4:** Add unit tests in `Tests/MetalUIPlatformTests/ScrollDecelerationTests.swift` for `offset`, `velocity`, `isFinished` and `rubberBand` (`rubberBand(0, …) == 0`; it is monotonic; it stays below `dimension`).
- [ ] **Step 5:** Run the demo in the simulator. Scrolling by real finger can't be posted. Record the human-check items for feel. Append `UK-E` (the model, the constants, the drag-vs-scroll rule, the resize rule). Commit.

---

### Task 6: Pinch

**Files:**
- Modify: `TouchInput.swift`. A second touch beginning while the primary is down and no scroll is under way:
  - cancels the primary's press (`cancelPress()`);
  - delivers `.magnify(MagnifyEvent)` with phase `.began` at the midpoint;
  - then, per move, the additive delta `distance / lastDistance - 1` (`changed`);
  - then `.ended` when either finger lifts.

  A second touch during a touch scroll is ignored. Further touches are ignored.

- [ ] **Step 1: Write failing tests** in `Tests/MetalUITestingTests/TouchPinchTests.swift`:
  - `twoFingersSpreadingFromOneHundredToTwoHundredPointsMagnifyTwice`: `MagnifyGesture`'s final magnification is 2.0 ± 0.01.
  - `aPinchCancelsThePrimarysPress` (the button fires 0).
  - `aSecondFingerDuringAScrollDoesNothing`.
- [ ] **Step 2–4:** Run (expect FAIL), implement, run `swift test --filter "TouchPinch|Magnify|Pinch"` and expect PASS.
- [ ] **Step 5:** Append `UK-F`. Commit.

---

### Task 7: iPad trackpad, mouse and hardware keyboard

**Files:**
- Modify: `UIKitHostView`:
  - **Clicks:** `UITouch.type == .indirectPointer` produces mouse events directly (not `.touch`). `event.buttonMask.contains(.secondary)` gives `rightMouseDown`/`rightMouseUp`/`rightMouseDragged`.
  - **Hover:** a `UIHoverGestureRecognizer` gives `mouseMoved` and `pointerExited`.
  - **Two-finger scroll:** a `UIPanGestureRecognizer` with `allowedScrollTypesMask = .all` and `allowedTouchTypes = []` gives `.scrollWheel` with phases `began/changed/ended` and `isPrecise: true`. On `ended` it runs the momentum itself: a `CADisplayLink` driving `ScrollDeceleration` (rate `IOS-S1`) from the recognizer's velocity, emitting `momentumPhase` `began/changed/ended` deltas. A new `began` stops it.
  - **Pinch:** a `UIPinchGestureRecognizer` restricted to indirect input gives `.magnify`.
  - **Keys:** `pressesBegan/Changed/Ended/Cancelled` (the host view `canBecomeFirstResponder`) give `.keyDown`/`.keyUp`/`.modifiersChanged`.
    - `KeyEvent.characters` and `charactersIgnoringModifiers` come from `UIKey`. Map `UIKey`'s special-key strings and HID usages (arrows, Home, End, Page Up/Down, Delete, Forward Delete, Escape, Tab, Return, F1–F12) to the same characters `AppKitPlatform`'s key path produces for those keys. Read that code first and keep one table.
    - Printable text follows the same order AppKit's backend uses (keyDown, then `.textInput` when unclaimed). Read `AppKitPlatform`'s key handling and mirror it.
- Create: `Sources/MetalUIUIKit/UIKitKeyMapping.swift`, holding the pure table function `keyEvent(hidUsage: Int, characters: String, charactersIgnoringModifiers: String, modifierFlags: UInt, isRepeat: Bool, timestamp: Double) -> KeyEvent`.
- Modify: `setPointerStyle`: map to `UIPointerStyle` through a `UIPointerInteraction` delegate. The I-beam maps to `.verticalBeam`. The rest use the system pointer until stage 3; record that in `UK-G`.

- [ ] **Step 1: Write failing iOS tests** in `Examples/iOSDemo/Tests/iOSBackendTests/KeyMappingTests.swift`:
  - `arrowKeysMapToAppKitsCharacters` (each of the four arrows, Page Up/Down, Home/End: `charactersIgnoringModifiers` equal to AppKit's values, cited from the AppKit source).
  - `commandAndShiftBecomeModifiers`.
  - `aRepeatIsMarked`.

  And in `TrackpadMomentumTests`:
  - `momentumFollowsTheDecelerationFormula`: the sum of emitted momentum deltas for velocity 800 equals `ScrollDeceleration(velocity: 800, rate: IOS-S1).offset(at: ∞)` within 1 pt.
  - `aNewGestureStopsMomentum`.
- [ ] **Step 2–4:** Run `scripts/ios-ci.sh` (expect FAIL), implement, run again and expect PASS.
- [ ] **Step 5:** On the iPad simulator, the Mac's mouse and keyboard act as a connected pointer and keyboard (I/O menu → "Send Pointer/Keyboard to Device"). Check hover, a tooltip, wheel scroll and a shortcut. Screenshot. Append `UK-G`. Commit.

---

### Task 8: Safe areas

- [ ] **Step 1: STOP AND REPORT.** Read the layout engine (`Sources/MetalUILayout`, `placeNative`, the root proposal in `Window`/`Frame`) and the probe arms `IOS-A1`..`A8`. Write a one-page mechanism note covering:
  - how window safe-area insets reach layout out of line;
  - how a node learns the part of the insets that overlaps its frame (as `GeometryProxy.safeAreaInsets` does);
  - how `ignoresSafeArea` grows a proposal;
  - how `.background` extends under the bars;
  - how a root `ScrollView` insets its content.

  Send it to the controller, and wait for approval before coding.
- **Files** (subject to the note):
  - `PlatformWindow`: `var safeAreaInsets: Edges<Pixels> { get }`, defaulting to zero, and `var onSafeAreaInsetsChange: ((Edges<Pixels>) -> Void)? { get set }`, defaulting to a no-op. `UIKitViewController.viewSafeAreaInsetsDidChange` feeds them.
  - `Sources/MetalUI/SafeArea.swift`: public `SafeAreaRegions` (`.container`, `.keyboard`, `.all`), `ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all)`, `safeAreaInset(edge:alignment:spacing:content:)` (vertical and horizontal edge overloads), `safeAreaPadding(_:)` (`EdgeInsets`, `Edge.Set` + length, length) and `GeometryProxy.safeAreaInsets`, each `///`-documented, class A, with inventory rows. `.keyboard` is accepted and has no effect until stage 2, which is a divergence label.
  - `TestWindow.setSafeAreaInsets(_:)`, via `HeadlessPlatformWindow`.
- [ ] **Step 2: Write failing tests** in `Tests/MetalUITestingTests/SafeAreaTests.swift`:
  - One test per arm, `IOS-A1`..`A8`, with insets top 59 and bottom 34 on a 402×874 window (the iPhone 18 Pro values `IOS-A1` printed; use the probe's numbers). Each expects the probe's printed frames exactly.
  - `zeroInsetsLayOutAsBefore`: the default demo's frames are identical with and without the modifier code, and the idle frame's requests and allocations are unchanged.
- [ ] **Step 3–4:** Run (expect FAIL), implement per the approved note, then run `swift test --filter "SafeArea|Layout|Frame"` and expect PASS. Run the full `--filter Retained` under `METALUI_VERIFY_RETAINED=1`: no trap.
- [ ] **Step 5:** Simulator screenshots of the demo on the iPhone (portrait and landscape) and the iPad. Expected: no content under the status bar or the home indicator, and backgrounds reach the edges. Append `UK-H`. Commit.

---

### Task 9: Platform services: clipboard, file dialogs, alerts

**Files** (all in `Sources/MetalUIUIKit/`):
- **Clipboard** (`UIKitClipboard.swift`): all of `PlatformWindow`'s clipboard members over `UIPasteboard.general`: items and type identifiers, representations, change handler (`UIPasteboard.changedNotification`), `setClipboardCommands` as a no-op until stage 2.
- **File dialogs** (`UIKitFileDialog.swift`): `presentFileDialog` → `UIDocumentPickerViewController`.
  - **Opening** uses `forOpeningContentTypes:`, with `.folder` when the dialog asks for directories, and `allowsMultipleSelection` as asked.
  - **Saving** uses `forExporting:` from a temporary file.
  - `directoryURL` is honoured.
  - The result comes back as `.fileDialogResult` with security-scoped URLs. `startAccessingSecurityScopedResource()` is called and left open for the app, which is documented in `docs/ios.md` along with keeping a bookmark.
- **Alerts** (`UIKitAlert.swift`): `presentAlert` → `UIAlertController`. The `.alert` style is used for alerts. `.actionSheet` is used for confirmation dialogs, anchored by a popover at the window centre on iPad. The result comes back as `.alertResult` in the order `SV-AS` fixed (action first). `dismissPresentation(token:)` dismisses the controller.

- [ ] **Step 1: Write failing iOS tests**:
  - `ClipboardTests.textAndItemsRoundTrip`
  - `ClipboardTests.theChangeHandlerFiresOnAWrite`
  - `FileDialogTests.aFolderRequestAsksForFolders` (inspect the presented picker's configuration through a seam: `UIKitWindow.makeDocumentPicker(for:) -> UIDocumentPickerViewController`)
  - `AlertTests.buttonsKeepOrderAndRoles`, through `makeAlertController(for:)`: cancel role → `.cancel`, destructive → `.destructive`, order preserved.
- [ ] **Step 2–4:** Run `scripts/ios-ci.sh` (expect FAIL), implement, run again and expect PASS.
- [ ] **Step 5:** In the simulator, show an alert and the folder picker from the demo. Screenshot. Append `UK-I`. Commit.

---

### Task 10: Closeout: docs, record, rules, full run

**Files:**
- `docs/ios.md`, new:
  - building and running `Examples/iOSDemo` on the simulator;
  - how an app such as Foil makes an Xcode iOS app project that depends on the MetalUI package: `main.swift` with `App()`, the Info.plist scene manifest keys, the shader resource bundle, signing with the user's team for a device;
  - folder access and bookmarks.
- `docs/divergences.md`:
  - remove iOS, touch and safe areas from "Not offered" (cite `PB-B`);
  - add live rows from 258 upward for what stage 1 leaves different: one scene, drawn context menus, approximated slop and rubber-band constants, the drag-vs-scroll rule, `.keyboard` without effect, no `hoverEffect`, no Dynamic Type;
  - update `docs/rules/divergence-labels.md` and both counts in `CLAUDE.md`.
- `docs/verification/human-checks.md`: a new group `IOS` (scrolling feel and fling, a tap inside a scroller, rubber-band, a long-press menu, Stage Manager resize, the iPhone Duo fold/unfold, keyboard and trackpad on the iPad, Foil's folder opened through the picker), with run instructions from `docs/ios.md`.
- `docs/record/472-ios-stage1-backend.md` (check the highest number first) and its `docs/record/README.md` row.
- `CLAUDE.md`, then `cp CLAUDE.md AGENTS.md`:
  - the opening paragraph's boundary sentence now says iOS/iPadOS are supported (`PB-B`) and tvOS/watchOS/visionOS are out;
  - a new Counts line;
  - the iOS commands (`scripts/ios-ci.sh`, `Examples/iOSDemo/build-app.sh`) in Build and test;
  - the rule shards in `docs/rules/` gain one or two sentences for the touch routing and out-of-line cost rule.
- `README.md` and `docs/superpowers/specs/2026-08-24-metalui-design.md` §2: amend the boundary notes with a dated `PB-B` note.

- [ ] **Step 1:** Write the documents.
- [ ] **Step 2:** Run the full suite: `swift build --build-system native --build-tests && swift test --build-system native --no-parallel`. Expected: green, with the test count higher only by this plan's tests.
- [ ] **Step 3:** Run `scripts/ios-ci.sh`, `cd Backends/SDL && swift build`, `swiftlint lint --strict --baseline .swiftlint-baseline.json`, `zsh docs/probes/closeout-inventory-check.sh`, `zsh docs/probes/closeout-undocumented.sh` and `cmp CLAUDE.md AGENTS.md`. Expected: all clean.
- [ ] **Step 4:** Commit: `iOS stage 1: record 472, PB-B, divergences, human checks`. Push the `mobile` branch.
