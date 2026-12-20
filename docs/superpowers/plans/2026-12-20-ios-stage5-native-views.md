# iOS stage 5: native view hosting (`UIViewRepresentable`). Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** an iOS or iPadOS MetalUI app hosts a `UIView` through `UIViewRepresentable`, placed, clipped, layered, touched, focused
and read by VoiceOver as the macOS `NSViewRepresentable` is.

**Spec:** `docs/superpowers/specs/2026-12-20-ios-stage5-native-views.md`. **Read it whole first.** §2 holds the measured facts (Q1..Q6),
§12 the probe arms the tasks cite (`IR*`, `UT*`, `UK*`, `UA*`), §13 the cost rules, §15 the divergence block. Read also
`docs/superpowers/2026-12-07-native-view-hosting-decisions.md` (`NV-A`..`NV-K`): this stage ports them, it does not change them.

**Architecture:** the portable core (`NativeViewRegistry`, the cut, the renderer split, `Window`'s focus and key dispatch) is reused as
is. New: a public API over `UIView` (L1), `UIKitWindow`'s conformance to `NativeViewHosting` (L2), a small portable seam for touches
on hosted views (L3), and the UIKit halves of the overlay (L4), touch arbitration (L5), focus and keys (L6) and VoiceOver (L7).

**Tech stack:** Swift 6.4, UIKit, Metal, Swift Testing (root and `iOSBackendTests`), XCUITest through `xcodegen` (developer-only).

## Global constraints

- **Integration branch `ios/native-views`**, worktree `~/Developer/worktrees/MetalUI/ios-native-views`, starting at `mobile`
  `09d82f6b` plus the spec and plan commit. Each lane has its own worktree and branch cut from the integration branch at the commit its
  dependencies merged at (below). Merge back with `git merge --no-ff` in the order of the task graph. Never a bare `git stash`. Do not
  push unless the caller says so.
- **The parallel renumbering.** Another lane merges master into `mobile` and renumbers iOS records 506–509 to 517–520. This stage's
  record is **"record 521 (provisional)"** in every citation; the closeout lane fixes the number if it differs then.
- **No existing test changes a number.** No field is added to `Frame`, `Hitbox`, `Handlers`, `RetainedRecord`, `FocusRegistry`,
  `Scene`, `AccessibilityNode` or `NativeViewPlacement`. `Platform.swift` and `PlatformWindow` are not edited. `NativeViewHosting`'s
  existing requirements are not changed (L3 adds a refining protocol).
- **Cost pins are measured, never raised** (spec §13): a lane that adds a pin first measures it on its base commit, before its first
  change, in the same test, and writes the base commit and numbers in the test's comment and its report. A lane that cannot hold a pin
  stops and reports.
- **Tests can fail** (`docs/practices/verifying-tests-can-fail.md`): every new test is reddened by the mutation this plan names (more
  are welcome), committed before mutating, the mutation reverted. The report lists each mutation and the tests it reddened.
- **Before each commit:** `swift build`; `swift build --build-system native --build-tests`; the task's root filter (`swift test
  --build-system native --no-parallel --filter <Suite>`); `swiftlint lint --strict --baseline .swiftlint-baseline.json` (prints
  nothing). A lane that touches UIKit code or iOS tests also runs `IOS_SIMULATOR=<its UDID> scripts/ios-ci.sh` (builds the root scheme
  for simulator and device, then `iOSBackendTests`).
- **Simulators: always a UDID.** iOS 27.2 and 27.3 both have an "iPhone 17e", "iPhone Air" and "iPad (A16)". Each lane makes its own
  and deletes it at the end: `xcrun simctl create UR-<lane> "iPhone 17e" com.apple.CoreSimulator.SimRuntime.iOS-27-3` (and
  `"iPad (A16)"` where the task says). The integration and closeout lanes use iPhone 17e `CD61B0E0-C210-4FB5-9431-307ABB9B7D8D` and
  iPad (A16) `258C480E-BD1E-4587-9813-F158FA5A4BFF` (both 27.3), one at a time. Shut down what you boot; never touch another lane's
  device. **Stop every background process you start** (xcodebuild, simctl launch, log streams) before reporting.
- **New names are `package` or internal**, except L1's public API, which owes `///` comments and inventory rows. No migration row is
  owed (no public protocol requirement changes).
- **Rulings.** A lane writes its ruling text (`UR-*`) in its report; L9 writes the decisions file. Spare divergence labels are spec
  §15's; a lane takes a label only when the probe arm shows the difference, and says so in its report.
- In files that import UIKit write `MetalUIPlatform.AccessibilityRequest` (name clash, stage 4).
- Commits end with exactly:
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_0195iKYnVfr3fhm1D6HC47hR
  ```

## Lanes, worktrees and the task graph

| Lane | Branch | Worktree (`~/Developer/worktrees/MetalUI/…`) | Cut after | Simulator |
|---|---|---|---|---|
| L0 probes | `ios/nv-probe` | `ios-nv-probe` | spec commit | own iPhone 17e + iPad (A16) |
| L1 API | `ios/nv-api` | `ios-nv-api` | spec commit | own iPhone 17e |
| L2 UIKit host | `ios/nv-host` | `ios-nv-host` | spec commit | own iPhone 17e + iPad (A16) |
| L3 touch, core | `ios/nv-touch-core` | `ios-nv-touch-core` | spec commit | none (root only) |
| L4 overlay | `ios/nv-overlay` | `ios-nv-overlay` | L2 merged | own iPhone 17e |
| L5 touch, UIKit | `ios/nv-touch-uikit` | `ios-nv-touch-uikit` | L2 and L3 merged | own iPhone 17e |
| L6 focus and keys | `ios/nv-focus` | `ios-nv-focus` | L1 and L2 merged | own iPad (A16) |
| L7 VoiceOver | `ios/nv-ax` | `ios-nv-ax` | L2 merged | own iPhone 17e |
| L8 demo and flows | `ios/nv-demo` | `ios-nv-demo` | L1 and L2 merged (page); rebased on L4–L7 for the flows | own iPhone 17e + iPad (A16) |
| L9 closeout | `ios/nv-closeout` | `ios-nv-closeout` | everything merged | the integration UDIDs |

```
 L0 probes ───────────────(findings)────────────────┬──────────────┐
 L1 API ──────────────┐                              │              │
 L2 UIKit host ───────┼─► L4 overlay ───────────────┤              │
                      ├─► L7 VoiceOver ─────────────┤              ├─► L8 flows ─► L9 closeout
                      ├─► L6 focus and keys (+L1) ──┤ (UK arms)    │
 L3 touch, core ──────┴─► L5 touch, UIKit (+L2) ────┘ (UT arms)    │
                      └─► L8 page (+L1) ─────────────────────────────┘
```

- **Wave 1, together:** L0, L1, L2, L3. No two edit the same file. L3 needs no simulator.
- **Wave 2, together, once their cuts are merged:** L4, L5, L6, L7, and L8's page. They edit disjoint files (the Files table) because L2
  writes the stub files they fill.
- **Then** L8's flows (after L4–L7), then L9.
- **Merge order into `ios/native-views`:** L3, L1, L2 (any order among them; L2 last of the three if both L1 and L2 are ready, so its
  conformance meets the API in the first integrated build), then L4, L7, L5, L6 (any order), L8, L9. L0 merges whenever it is done; its
  findings reach L5 and L6 before they finalise their rulings (each waits for the `UT*` or `UK*` arms it cites, or ships the spec's
  default and says so).
- **Critical path:** L2 → L5 (or L6, the longer) → L8 flows → L9. With few agents start L2 and L3 first.
- **The integrator** (the main session) runs, after each merge: `swift build`, the root full run
  `swift build --build-system native --build-tests && swift test --build-system native --no-parallel`, swiftlint, and
  `IOS_SIMULATOR=CD61B0E0-C210-4FB5-9431-307ABB9B7D8D scripts/ios-ci.sh`; after L8 also `iOSBackendTests` on the iPad
  (`IOS_SIMULATOR=258C480E-BD1E-4587-9813-F158FA5A4BFF scripts/ios-ci.sh`) and the flows on both.

## Files

| Lane | New files | Existing files, smallest edit |
|---|---|---|
| L0 | `docs/probes/swiftui-ios-uiviewrepresentable.swift`; `docs/probes/ios/ui/p13-representable-touch/`, `p14-representable-focus/`, `p15-representable-ax/` (each `App.swift`, `Tests.swift`) | none |
| L1 | `Sources/MetalUI/UIViewRepresentable.swift`; iOS tests `UIViewRepresentableTests.swift` | `docs/probes/closeout-inventory-map.tsv` (two rows) |
| L2 | `Sources/MetalUIUIKit/UIKitNativeViews.swift`, `UIKitNativeViewState.swift`; stubs `UIKitNativeOverlay.swift`, `UIKitNativeTouch.swift`, `UIKitNativeFocus.swift`; iOS tests `UIKitNativeViewHostingTests.swift`, `NativeViewCostTests.swift`, `IOSAllocationCounter.swift` | `UIKitWindow.swift` (one stored property, one line in `syncSurfaceGeometry`); `UIKitLayerSurface.swift` (the conformance) |
| L3 | `Sources/MetalUI/NativeViewTouch.swift`; root tests `Tests/MetalUITestingTests/NativeViewTouchTests.swift` | `NativeViewHosting.swift` (append the refining protocol and the verdict); `TouchInput.swift` (one stored `Bool` on `TouchSession`, guards on the press paths); `WindowNativeViews.swift` (one `if let` in `installNativeViewHost`); `HeadlessPlatformWindow+NativeViews.swift` (the recorder conformance); `MetalUITesting`'s `TestWindow+NativeViews.swift` (two `package` verbs) |
| L4 | iOS tests `UIKitNativeOverlayTests.swift` | `UIKitNativeOverlay.swift` (fills the stub) |
| L5 | iOS tests `UIKitNativeTouchTests.swift` | `UIKitNativeTouch.swift` (fills the stub); `UIKitNativeViews.swift` (the §7 safe-area override in `UIKitHostedViewClip` only) |
| L6 | iOS tests `UIKitNativeFocusTests.swift` | `UIKitNativeFocus.swift` (fills the stub); `UIKitHostView.swift` (the press guard); `UIKitWindow+TextInput.swift` (`ensureKeyboardTracker()` factored out); `UIKitSceneDelegate.swift` (the `UIWindow` subclass, only if L0's `UK5`/`UK6` call for it) |
| L7 | root tests in `Tests/MetalUIPlatformTests/TouchAccessibilityMapTests.swift` (append); iOS tests `UIKitNativeAccessibilityTests.swift` | `TouchAccessibilityMap.swift` (the native item); `UIKitAccessibilityBridge.swift` (`object(for:)`, `hitTest`) |
| L8 | `Examples/iOSDemo/Sources/iOSDemo/NativeViewsDemo.swift`; `Examples/iOSDemo/UITests/Flows/NativeViewFlows.swift` | `Examples/iOSDemo/Sources/iOSDemo/main.swift` (one `case`) |
| L9 | `docs/superpowers/2026-12-20-ios-native-views-decisions.md`, `docs/record/521-ios-stage5-native-views.md` | `docs/divergences.md`, `docs/rules/divergence-labels.md`, `docs/rules/decision-prefixes.md`, `docs/ios.md`, `docs/verification/human-checks.md`, `docs/record/README.md`, `CLAUDE.md` + `AGENTS.md` |

iOS tests live in `Examples/iOSDemo/Tests/iOSBackendTests/`; they reach `package` symbols (stage 4's tests already use
`TouchAccessibilityKey`) and `@testable import MetalUIUIKit`. Hosting rigs: `UIKitTestSupport.app(points:scale:content:)` (a real `Window`
over a real `UIKitWindow` in a `UIWindow`, no display link: the test draws with `rig.window.setNeedsRedraw()` and the window's draw entry
the stage-4 tests use; copy their pattern).

## Review focus (for the integrator)

- The window that hosts no view: no container, recognizer, observer, swizzle or `UIWindow` hook work (L2's
  `aUIKitWindowWithNoHostedViewInstallsNothing`), and the root NV and touch pins unchanged.
- Subview and sublayer order (spec §6.1) after L4 and L6 add their views.
- No touch ever reaches both the hosted view and a MetalUI press (L5).
- `left`/`entered` reports never loop with `reconcileNativeFocus` (L6).

---

### Task L0: the probes

**Goal:** measure SwiftUI's iOS behaviour for every arm of spec §12 and commit the probes with recorded output. No source change.

**Files:** create the four probe locations of the Files table. The scratch probe the spec's §2 ran is the seed of the headless one:
`/private/tmp/claude-501/s/701590244775/scratchpad/uivr-probe.swift` if it still exists; otherwise rebuild it from spec §2's table.

- [ ] **Step 1: the headless probe.** `docs/probes/swiftui-ios-uiviewrepresentable.swift`: one `@main` app showing the arms `IR0`..`IR7`,
  `IR9`, `IR13` (spec §12) in turn as the whole root, each waiting 0.8 s for layout, printing one block, then the next; `exit(0)` at the end.
  Helpers from the seed: `chain(_:)` (each ancestor's class, frame in the window, `clipsToBounds`, `cornerRadius`, `cornerCurve`, mask,
  alpha, `isHidden`, `transform`), `find(_:_:)`. `IR9` samples pixels from `window.drawHierarchy(in:afterScreenUpdates: true)` into a
  bitmap at the overlap of a red representable and the thing over it (print RGBA). `IR13` asks
  `UIWindowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))` (add `UIInterfaceOrientationLandscapeRight` to the
  probe's orientations: `run-probe.sh` writes Portrait only, so this arm runs on the iPad with `UIRequiresFullScreen` false, or note
  that it needs a run-probe variant; do not edit `run-probe.sh` beyond an opt-in env var `PROBE_ORIENTATIONS=all`) and logs the hosted
  view's frame and `layer.animationKeys()` every display-link tick for 0.6 s, against a SwiftUI `Color`'s backing layer.
- [ ] **Step 2: run it** on your iPhone 17e and iPad (A16), twice each:
  `docs/probes/ios/run-probe.sh docs/probes/swiftui-ios-uiviewrepresentable.swift <UDID or name>`. Compare runs (`diff`); a line that
  differs between identical runs (timing) is reported, not recorded as a finding.
- [ ] **Step 3: the header** (`SA-O`, like `docs/probes/swiftui-ios-safe-area.swift`): what it shows, HOW TO RUN, FINDINGS per arm
  (name the ruling and divergence label each decides, spec §12's last column), RECORDED (date, runtime, Xcode, devices, runs identical),
  OUTPUT verbatim for each device.
- [ ] **Step 4: the XCUITest probes**, each an `App.swift` (SwiftUI, logs to `$PROBE_LOG` through `ui/Support/AppSupport.swift`, every
  line stamped with `CACurrentMediaTime()`) and `Tests.swift` (an `XCTestCase`; real touches with `tap()`, `press(forDuration:thenDragTo:)`,
  `swipeUp()`, `typeKey`):
  - `p13-representable-touch`: arms `UT1`..`UT7`. For `UT1` the representable `UIButton` subclass logs `touchesBegan`, `touchesCancelled`,
    `isHighlighted` changes with time; the test taps it and the app prints the delay from the `XCUIElement` tap's time (log the test's
    send time too). For `UT2`..`UT4` log the `ScrollView`'s offset (`onScrollGeometryChange`) and the representable's touch phases.
  - `p14-representable-focus`: `UK1`..`UK7`. `UK4`..`UK6` need the hardware keyboard: the test's `typeKey` works with the software
    keyboard up; record which arms needed `ConnectHardwareKeyboard` and how they were run.
  - `p15-representable-ax`: `UA1`..`UA3` through `XCUIApplication().debugDescription` and element queries.
  Run each: `docs/probes/ios/run-ui-probe.sh docs/probes/ios/ui/p13-representable-touch <UDID>` (and p14, p15), twice. Put the recorded
  findings and the log verbatim at the head of each `App.swift`.
- [ ] **Step 5: commit** (`docs/probes/…` only). Delete your simulators.

**Verification:** both run scripts exit 0 twice per device; the header's OUTPUT equals the run. No root or iOS test changes.

**Report:** for each arm, the finding in one line and the ruling or divergence it settles, flagging every arm whose finding differs from
the spec's default (especially `IR2` thresholds, `IR6c`, `IR7`, `IR13`, `UT1b`, `UT3`, `UT4`, `UT5`, `UK4`..`UK7`, `UA1`). Which arms
could not be run and why.

---

### Task L1: the public API

**Goal:** `UIViewRepresentable` and `UIViewRepresentableContext` (spec §4, `UR-A`), the inventory rows, and their lifecycle over a real
`UIKitWindow`. Before L2 lands the window does not conform, so the element takes the non-hosting fallback (`NV-J`): made, updated,
measured and dismantled, never attached. That is exactly what these tests read.

**Files:** create `Sources/MetalUI/UIViewRepresentable.swift`, `Examples/iOSDemo/Tests/iOSBackendTests/UIViewRepresentableTests.swift`;
modify `docs/probes/closeout-inventory-map.tsv`.

- [ ] **Step 1: the file**, a copy of `Sources/MetalUI/NSViewRepresentable.swift`'s structure under `#if canImport(MetalUIUIKit)` with
  `import UIKit`: `UIViewType: UIView`, `makeUIView`, `updateUIView`, `dismantleUIView`, `makeCoordinator`,
  `sizeThatFits(_: ProposedSize, uiView:context:) -> CGSize?`, the defaults, `UIViewRepresentableContext` (`coordinator`, `environment`,
  `transaction` with `internal(set)`), and the driver (`fileprivate var nativeViewDriver`) whose `intrinsics` reads
  `intrinsicContentSize` (`UIView.noIntrinsicMetric` is `nil`) and `contentHuggingPriority(for:)`/`contentCompressionResistancePriority(for:)`
  raw values, and whose `update` returns `uiViewHasResponder(view)`:
  ```swift
  /// Whether `view` or a descendant can become first responder (`UR-H`): what makes a hosted element focusable on iOS.
  @MainActor func uiViewHasResponder(_ view: UIView) -> Bool {
      view.canBecomeFirstResponder || view.subviews.contains { uiViewHasResponder($0) }
  }
  ```
  `requestProposalLayout`, `prepaint`, `paint` forward to `NativeViewCore` exactly as macOS's do.
- [ ] **Step 2: `animate(changes:completion:)`** on the context (spec §4): `transaction.animation == nil` runs `changes()` then
  `completion?()`; otherwise `UIView.animate(withDuration:delay:options:animations:completion:)` with the animation's duration and curve.
  Read how MetalUI's `Animation` exposes its duration and curve (`Sources/MetalUICore` or `Sources/MetalUI`, search `struct Animation`);
  map `.linear` to `.curveLinear`, `.easeIn`/`.easeOut`/`.easeInOut` to the matching option, a spring to
  `UIView.animate(withDuration:delay:usingSpringWithDamping:initialSpringVelocity:options:animations:completion:)` with its damping ratio,
  anything else to `.curveEaseInOut`. Put the mapping in one `static func` so a test can read it. Doc comment says the curve is the nearest
  UIKit one (divergence 1209 pending L0's `IR7`).
- [ ] **Step 3: doc comments** on every public declaration (copy macOS's wording, iOS facts from spec §2). Inventory: one `F` row
  `native-view-hosting-ios A swiftui-ios-uiviewrepresentable.swift IR0 aUIViewIsMadeThenUpdatedOnceAndMeasuredAfter 1205 1209 UR-A UR-B UR-C …`
  (follow row 208's columns) and one `M MetalUI UIViewRepresentable.swift .* .* .* native-view-hosting-ios` row next to row 851.
  `zsh docs/probes/closeout-inventory-check.sh` and `zsh docs/probes/closeout-undocumented.sh` print nothing.
- [ ] **Step 4: tests** (`UIViewRepresentableTests`, `#if os(iOS)`, Swift Testing, `@MainActor`), over `UIKitTestSupport.app`:
  1. `aUIViewIsMadeThenUpdatedOnceAndMeasuredAfter`: a logging representable over a `UIView` subclass; one frame: log is
     `makeCoordinator`, `makeUIView`, `updateUIView`, then `sizeThatFits` (spec Q1). *Mutation:* call `update` before `make` in the
     driver's order (swap two closures in the driver) → red.
  2. `anEquatableRepresentableSkipsAnUpdateWhileEqual` and `aNonEquatableOneUpdatesOnEveryBuild` (Q1's bump: a parent `@State` write).
     *Mutation:* `isUpToDate` answering `false` always → the first red.
  3. `aRemovedRepresentableIsDismantledOnce` (an `if`), `aChangedIDMakesTheNewViewBeforeDismantlingTheOld` (Q1→Q2). *Mutation:* `static
     func dismantleUIView` default not forwarding (`dismantle: { _, _ in }`) → red.
  4. `theIntrinsicSizeAndPrioritiesLayItOut`: a view with intrinsic 120 x 40 in a 300-wide `VStack`: laid out 300 x 40 at hugging 250, 120
     wide at hugging 265, and a `noIntrinsicMetric` view takes the proposal and 0 under `.fixedSize()`. *Mutation:* `intrinsics` reading
     `UIView.layoutFittingCompressedSize` instead → red.
  5. `theContextCarriesTheEnvironmentAndTheTransaction`: `colorScheme` and `withAnimation` seen in `updateUIView`.
  6. `animateWithoutAnAnimationRunsTheChangesAtOnce` and `animateMapsAnEaseInOutToTheUIKitCurve` (the static mapping). *Mutation:* run
     `changes` inside `UIView.animate` even with no animation → the first red (a synchronous `completion` check).
  Each reads only the public API plus the rig.
- [ ] **Step 5:** `swift build`, `swift build --build-system native --build-tests` (macOS: the file compiles to nothing), swiftlint, the
  two inventory probes, `IOS_SIMULATOR=<UDID> scripts/ios-ci.sh`. Commit.

**Report:** the test list with each mutation's result; the inventory probes' output; anything in `NSViewRepresentable.swift` that could
not be mirrored.

---

### Task L2: the UIKit host

**Goal:** `UIKitWindow: NativeViewHosting` (spec §6, §7's measured part, `UR-D`, `UR-E`): the container and clips, order, radii and
mask, opacity, frame sync (transactional present, the resize and rotation draw), the intrinsic-size hook, the native hit test; the
state object and the stub files later lanes fill; the cost pins.

**Files:** see the table. Read first: `Sources/MetalUIAppKit/AppKitNativeViews.swift` (the model: `HostedViewClip`,
`HostedViewsContainer`, `IntrinsicSizeInvalidation`, the conformance), `Sources/MetalUIPlatform/NativeViewHosting.swift`,
`Sources/MetalUI/WindowNativeViews.swift`, `Sources/MetalUIUIKit/UIKitWindow.swift`, `UIKitHostView.swift`, `UIKitLayerSurface.swift`,
`UIKitWindow+TextInput.swift` (the state-object pattern).

- [ ] **Step 0: measure the cost pins on the base** (before any source change): write `NativeViewCostTests.swift` and
  `IOSAllocationCounter.swift` (a copy of `Tests/MetalUITestSupport/AllocationCounter.swift`'s `countAllocations`, `#if os(iOS)`), with
  `aUIKitWindowWithNoHostedViewCostsWhatItDid`: an `AppRig` 390 x 844 at scale 3 with the content of root's `TouchCostFixture`
  (`Tests/MetalUITestingTests/TouchRoutingCostTests.swift`, copy it), four warm redraws, then measure (a) an idle redraw and (b) a tap on
  "Go" through `rig.uikit.hostView`'s touch seam the stage-1 `TouchMappingTests` use: `rig.window.lastFrameWork.elementRequests` and
  allocations, third window of three as the root test does. Run it on the base; write the numbers into the test as the pins
  (`== requests`, `<= allocations`, the base commit in the comment). Commit "measured on base".
- [ ] **Step 1: the state object** `UIKitNativeViewState.swift`: a `@MainActor final class` with every field `nil` or empty:
  `container: UIKitHostedViewsContainer?`, `clips: [NativeViewToken: UIKitHostedViewClip]`, `overlayView: UIView?`,
  `overlaySurface: UIKitLayerSurface?` (L4), `delayRecognizer`, `scrollRecognizer: UIGestureRecognizer?` (L5), `focusToken:
  NativeViewToken?`, `observers: [any NSObjectProtocol]` (L6), and the platform closures `nativeHitTest`, `onNativeFocus`,
  `onNativeKeyEquivalent`, `onNativeIntrinsicSizeChange`. `UIKitWindow.swift`: add `let nativeViews = UIKitNativeViewState()` after
  `textInput`, and in `syncSurfaceGeometry` after `surface.resize(…)`:
  `nativeViews.overlaySurface?.resize(pixelSize: …same size…, scaleFactor: CGFloat(scale))`. Nothing else in that file, ever.
- [ ] **Step 2: the views** (`UIKitNativeViews.swift`), spec §6.1: `UIKitHostedViewClip` (token, hosted `UIView`, `apply(_:rank:scale:)`
  that snaps rects to `1/scale`, sets `frame`, `clipsToBounds`, `layer.cornerRadius` + `cornerCurve = .circular` for equal radii, a
  `CAShapeLayer` mask (rebuilt only when radii or size change) for unequal ones, `alpha`, `isHidden`, and the hosted view's frame
  relative to the clip; skips an equal placement), `isAccessibilityElement = false`. `UIKitHostedViewsContainer` (`attach`, `detach`,
  `apply([NativeViewPlacement], scale:)` that reorders subviews only when out of order, `hitTest(_:with:)` of spec §8.1 steps 1–3),
  `isAccessibilityElement = false`, `accessibilityElements = []`, transparent.
- [ ] **Step 3: the conformance** `extension UIKitWindow: NativeViewHosting`: `attachNativeView` makes the container on first use with
  `insertSubview(_:belowSubview:)` under the lowest of `textInput.view`, the keyboard tracker's probe and the menu anchor that exists
  (else `addSubview`), autoresizing, and on that first attach calls the three stub hooks `installNativeTouchRecognizers()`,
  `installNativeFocusObservers()`, `prepareNativeOverlayIfNeeded()` (no-ops in the stub files, each with a comment naming the lane that
  fills it); `detachNativeView`; `applyNativePlacements` inside `UIView.performWithoutAnimation { CATransaction.begin();
  CATransaction.setDisableActions(true); container.apply(…); CATransaction.commit() }`; `prepareNativeFrame(overlay:synced:)` sets
  `windowRenderer.pendingSynced = synced` and `windowRenderer.pendingSplit = prepareNativeOverlay(overlay)` where the stub returns
  `nil` (so no frame fails for want of an overlay drawable until L4); `applyNativeOverlay(visible:)` forwards to a stub;
  `setBypassesBackpressure` like AppKit's; `focusNativeView` → stub returning `false`; `resignNativeFocus` → stub; the four closure
  properties forward to `nativeViews`. Stub files: `UIKitNativeOverlay.swift` (`prepareNativeOverlay(_:) -> SceneCut? { nil }`,
  `applyNativeOverlayVisibility(_:) {}`, `prepareNativeOverlayIfNeeded() {}`), `UIKitNativeTouch.swift`
  (`installNativeTouchRecognizers() {}`), `UIKitNativeFocus.swift` (`installNativeFocusObservers() {}`, `focusHostedView(…) -> Bool
  { false }`, `resignHostedFocus() {}`).
- [ ] **Step 4: the surface.** `UIKitLayerSurface: TransactionPresentingSurface` (`presentsWithTransaction` forwards to `layer`;
  `presentScheduled` presents `currentDrawable` with the `FP-F` handler as `present(_:in:onPresented:)` does, outside the simulator only,
  and clears it). Compare with `MetalLayerSurface`'s in `Sources/MetalUIAppKit`.
- [ ] **Step 5: the intrinsic-size hook**: `UIKitIntrinsicSizeInvalidation` as AppKit's `IntrinsicSizeInvalidation` over
  `UIView.invalidateIntrinsicContentSize`, installed by the first hosted view. First write the test that a plain `UIView` with
  `translatesAutoresizingMaskIntoConstraints == true` gives no other signal (spec §6.3); keep it as a test.
- [ ] **Step 6: tests** (`UIKitNativeViewHostingTests`), over `UIKitTestSupport.app` with the `package` `PlatformViewRepresentable`
  (`Sources/MetalUI/NativeViewElement.swift`) over real `UIView`s (or L1's public API if it merged first):
  1. `theContainerIsMadeByTheFirstHostedViewAboveTheMetalLayer`: no container before; after one view: one container, its layer's index
     in `hostView.layer.sublayers` above the surface layer's, below the text input view after a field is focused. *Mutation:* `addSubview`
     after the text input view → red.
  2. `aRoundedClipIsTheWrappersCornerRadiusAndTheOpacityIsOnTheWrapper` (spec Q2: frame (x, y, 200, 100), `clipsToBounds`, radius 12,
     alpha 0.5 on the wrapper, the view's alpha 1). *Mutation:* alpha set on the hosted view → red.
  3. `unequalRadiiAreAShapeMaskBuiltOnce`. *Mutation:* rebuild the mask on every apply (count path builds) → red.
  4. `hiddenAndCulledViewsAreHiddenWrappers` (spec Q5: `.hidden()` never shown, `.opacity(0)` in the window at alpha 0).
  5. `framesSnapToTheDevicePixelGrid` at scale 3 (a view at x = 10.2 sits at 10.333…).
  6. `theHitTestGivesTheViewWhatMetalUIDoesNotOutrank`: `hostView.hitTest` at the view's centre answers the view; under a MetalUI
     `ZStack` sibling with a hitbox answers the host view; with `allowsHitTesting(false)` on the sibling, the view. *Mutation:* the
     container returning the wrapper's hit without asking `nativeHitTest` → red.
  7. `aFrameIsPresentedWithTheTransactionOnlyWhenItMovedAHostedView`: read `surface.layer.presentsWithTransaction` after a moving frame and
     after a still one. *Mutation:* `synced` always true → red.
  8. `aResizeDrawsTheHostedFrameBeforeReturning` (`UIKitTestSupport.resize`): the clip's frame equals the new layout when `resize` returns.
  9. `invalidatingTheIntrinsicSizeMeasuresItAgain` and `aPlainUIViewReportsNoIntrinsicInvalidationOnItsOwn` (Step 5).
  10. `aHostedScrollViewGetsUIKitsSafeArea` (spec Q3a, Q3b: `adjustedContentInset` 0 inside; the window's top and bottom with
      `ignoresSafeArea()`, on a rig whose host reports safe-area insets as the stage-1 `WindowGeometryTests` set them).
  11. `aDetachedViewLeavesTheWindowAfterItsDismantle` (`NV-B`'s order on UIKit: `window` non-nil inside dismantle).
  Cost (`NativeViewCostTests`, after the change): `aUIKitWindowWithNoHostedViewCostsWhatItDid` (Step 0's pins, unchanged),
  `aUIKitWindowWithNoHostedViewInstallsNothing` (spec §13: subviews, recognizers, `nativeViews` fields, the implementation of
  `invalidateIntrinsicContentSize` equal to the original's), `aStaticHostedViewIdlesOnUIKit`, `aFrameThatMovesNoHostedViewPresentsAsync`,
  `aScrollStepThatMovesAHostedViewIsSynced`,
  `aHostedFrameCostsItsPinnedAllocationsOnUIKit` (measure, pin `<=`, record). *Mutations:* the container made in `UIKitWindow.init` →
  `…InstallsNothing` red; placements re-sent every frame → `aStaticHostedViewIdlesOnUIKit` red.
- [ ] **Step 7:** root `swift build`, native build-tests, the full root `NativeView` filter
  (`swift test --build-system native --no-parallel --filter NativeView`) unchanged and green, swiftlint, `IOS_SIMULATOR=<iPhone UDID>
  scripts/ios-ci.sh`, then the same with your iPad UDID. Commit.

**Report:** Step 0's measured numbers and base commit; the order found in `hostView.layer.sublayers`; whether `UIView.performWithout
Animation` was needed (a test that applies placements inside a `UIView.animate` block and reads `layer.animationKeys()`); the
mutation table; ruling text for `UR-D` and the measured part of `UR-E`.

---

### Task L3: the touch seam, core side

**Goal:** spec §8.3 (`UR-F`'s core): `NativeTouchHosting`, `NativeTouchVerdict`, a `TouchSession` that never delivers a press, the
window's verdicts, the headless recorder, root tests and the touch cost pin. Portable; no simulator.

**Files:** see the table. Read first: `Sources/MetalUI/TouchInput.swift` whole (`TouchSession`, `touchBegan`, `deliverTouchPress`,
`touchMoved`, `touchEnded`, `advanceTouch`, `acquireTouchTarget`, `beginTouchScroll`), `TouchScroll.swift`,
`Sources/MetalUITesting/HeadlessPlatformWindow+NativeViews.swift`, `Tests/MetalUITestingTests/NativeViewHostingTests.swift`'s fixtures,
`TouchRoutingCostTests.swift`.

- [ ] **Step 0: measure the pin on the base**: `NativeViewTouchTests.aTouchWindowWithNoHostedViewCostsWhatItDid`: `TouchCostFixture`'s
  shape (copy it), a `tap` on "Go" and a `touchDown`/`touchMove` x 5/`touchUp` drag of 120 points on the scroller (the harness touch verbs,
  `TestWindow`), requests and allocations of each, third window of three, under `SWIFT_DETERMINISTIC_HASHING=1`. Record and pin
  (`==` requests, `<=` allocations). Commit "measured on base".
- [ ] **Step 1: the seam** (append to `NativeViewHosting.swift`):
  ```swift
  /// What the core answers a touch that UIKit gave a hosted view (`UR-F`, iOS stage 5).
  package enum NativeTouchVerdict: Sendable {
      /// The view keeps it now: no MetalUI scroller around it, the delay is not needed or the scroll cannot take it.
      case release
      /// Keep holding it back: a scroller around the view may still take it.
      case hold
      /// MetalUI's scroller took it: the platform cancels the view's touch and keeps sending the phases.
      case scroll
  }
  /// A platform whose hosted views receive touches the core must see to scroll (`UR-F`): UIKit.
  @MainActor package protocol NativeTouchHosting: NativeViewHosting {
      var onNativeTouch: (@MainActor (TouchEvent) -> NativeTouchVerdict)? { get set }
      var isNativeViewInsideScroller: (@MainActor (NativeViewToken) -> Bool)? { get set }
  }
  ```
  `WindowNativeViews.swift`, `installNativeViewHost()`, after the `onNativeIntrinsicSizeChange` line:
  `if let touchHost = host as? any NativeTouchHosting { touchHost.onNativeTouch = { [weak self] t in self?.handleNativeTouch(t) ?? .release }; touchHost.isNativeViewInsideScroller = { [weak self] token in self?.nativeViewIsInsideScroller(token) ?? false } }`.
- [ ] **Step 2: the session** (`TouchInput.swift`): `var isNative = false` on `TouchSession`; `deliverTouchPress` returns `false` at once for
  a native session (no `mouseMoved`/`mouseDown`); `advanceTouch` neither delivers a native session's press nor opens its long-press menu
  (**no new `State` case**: the session stays `.pending` through the press delay, which is the UIKit delay recognizer's business, not the
  core's; so a move past the slop after the delay can still begin a scroll, as `canCancelContentTouches` allows); `touchEnded` delivers
  nothing for a native session that is not scrolling.
  Read every `switch session.state` and make sure each native path ends in no pointer event. Keep the non-native code paths byte for byte.
- [ ] **Step 3: `NativeViewTouch.swift`**: `extension Window { func handleNativeTouch(_ touch: TouchEvent) -> NativeTouchVerdict;
  func nativeViewIsInsideScroller(_ token: NativeViewToken) -> Bool }` implementing spec §8.3 (began: an orphaned session ends as
  `touchBegan` does; `acquireTouchTarget(at:)` (make it `fileprivate`→internal if needed, no other change) decides `insideScroller`; no
  scroller → no session, `.release`; a coasting scroller caught → `.release`; else a native `.pending` session, `.hold`. moved:
  update the session, past the slop try `beginTouchScroll`; `.scroll` while scrolling, `.release` once it cannot. ended/cancelled: route
  to the scroll's end when scrolling, then drop the session.) `nativeViewIsInsideScroller` finds the element of the token through
  `surfaceRegistry.native` and answers whether its last hitbox has a scroller ancestor (the same test `acquireTouchTarget` uses).
- [ ] **Step 4: the recorder**: `HeadlessPlatformWindow` conforms to `NativeTouchHosting` (stores the two closures); `TestWindow` gains
  `package func nativeTouch(_ phase: TouchPhase, at: Point<Pixels>, id: Int = 0) -> NativeTouchVerdict` calling the closure with a
  `TouchEvent` stamped by the harness clock, and `package func nativeViewIsInsideScroller(_ token:)`.
- [ ] **Step 5: tests** (`NativeViewTouchTests`, root, headless, fixtures from `NativeViewHostingTests.swift`'s `FakeView` and a
  `PlatformViewRepresentable`):
  1. `aTouchOnAViewWithNoScrollerIsReleasedAtOnce` (`.release` at began, no `mouseDown` reached any handler: a `Button` under the view
     never fires; the log stays empty). *Mutation:* answer `.hold` → red.
  2. `aTouchOnAViewInAScrollerIsHeldThenReleasedWhenItCannotScroll` (vertical scroller, a horizontal drag → `.release` past the slop).
  3. `aDragPastTheSlopOnAViewInAScrollerScrollsIt` (`.scroll`, the scroller's offset follows, a fling continues after `.ended`). *Mutation:*
     skip `beginTouchScroll` for native sessions → red.
  4. `aNativeTouchNeverDeliversAPress` over 0.5 s held (the press delay and the long press pass): no `mouseDown`, no context menu opened
     under a `.contextMenu` ancestor. *Mutation:* remove the `deliverTouchPress` guard → red.
  5. `aTouchOnACoastingScrollerStopsItAndIsTheViews`.
  6. `theScrollerIsFoundThroughTheToken` (`nativeViewIsInsideScroller` true inside, false outside).
  7. `aPlainTouchIsUnchanged`: the stage-1 touch tests' shapes (tap a button, scroll a list) through `onInput(.touch)` with a hosted view
     elsewhere in the window: identical logs.
  Cost: `aTouchWindowWithNoHostedViewCostsWhatItDid` (Step 0's pins) and `aDesktopWindowCostsWhatItDidWithTouchRouting` (unchanged:
  45, 1943 / 2106). *Mutation:* make `isNative` an optional class property allocated per session → the touch pin red.
- [ ] **Step 6:** `swift build`, native build-tests, `swift test --build-system native --no-parallel --filter "NativeView|Touch"`,
  swiftlint; then the iOS build check (`xcodebuild -scheme MetalUI -destination 'generic/platform=iOS Simulator' build -quiet`) since
  `UIKitWindow` must still compile. Commit.

**Report:** the pins and base; the mutation table; whether `acquireTouchTarget`'s visibility changed; `UR-F` core ruling text.

---

### Task L4: the overlay on UIKit

**Goal:** spec §9 (`UR-G`): the split draws content over a hosted view above it.

**Files:** fill `Sources/MetalUIUIKit/UIKitNativeOverlay.swift`; create `UIKitNativeOverlayTests.swift`. Read
`AppKitNativeViews.swift`'s `OverlayMetalView`, `ensureOverlay`, `applyNativeOverlay`, and `MetalWindowRenderer`'s `overlaySurface`,
`pendingSplit`, `onOverlayReleased`, `watchOverlayForIdle`.

- [ ] **Step 1:** `UIKitOverlayMetalView: UIView` (spec §9 properties), its layer hosting a second `UIKitLayerSurface`'s `CAMetalLayer` as a
  sublayer sized in `layoutSubviews`. `prepareNativeOverlay(_ cut:) -> SceneCut?`: a non-nil cut makes the overlay on first use
  (`ensureOverlay`: inserted above the container and below `textInput.view` if it exists, sized as the host, surface resized to the host's
  drawable size and scale, `windowRenderer.overlaySurface` set, `windowRenderer.onOverlayReleased` removing the view and clearing
  `nativeViews.overlayView`/`overlaySurface`), returns the cut; `nil` returns `nil`. `applyNativeOverlayVisibility(_ visible:)` sets
  `isHidden` inside `CATransaction` with actions off. Wire `applyNativeOverlay(visible:)` (L2's forward) to it.
- [ ] **Step 2: tests** over `UIKitTestSupport.app` with a hosted `UIView` (red background) and a MetalUI `.popover` or a `ZStack` sibling
  over it:
  1. `noOverlayIsMadeWhileNothingPaintsOverTheView`. *Mutation:* make the overlay on attach → red.
  2. `aPopoverOverTheViewMakesTheOverlayAboveTheContainerAndBelowTheTextView` (subview order).
  3. `aSplitFrameDrawsTwoDrawablesAndShowsTheOverlay` (read the overlay layer's `isHidden`, the renderer's `lastFrameDrawables` if exposed
     to `package`, else the overlay surface's frame count). *Mutation:* return `nil` from `prepareNativeOverlay` → red.
  4. `closingThePopoverHidesTheOverlayInTheSameFrame`; `theOverlayIsReleasedAfterASecondWithoutASplit` (drive the renderer's idle watcher
     through its test seam, as AppKit's tests do).
  5. `theOverlayResizesWithTheWindow` (`UIKitTestSupport.resize`).
  6. `theOverlayTakesNoTouchAndIsNoAccessibilityElement`.
  7. Pixel check where the stage-1 `WindowGeometryTests` read pixels (if they do; else skip and say so): the popover's colour above the red
     view in a composited snapshot (`hostView.drawHierarchy`).
- [ ] **Step 3:** swiftlint, `IOS_SIMULATOR=<UDID> scripts/ios-ci.sh`. Commit.

**Report:** the mutation table; whether the layer order needed any `insertSublayer`; `UR-G` text; anything amended in 1142–1144.

---

### Task L5: touch arbitration on UIKit

**Goal:** spec §8.1 (the trackpad part), §8.2 and §7's in-scroller safe area (`UR-F`, `UR-E`).

**Files:** fill `UIKitNativeTouch.swift`; the §7 override in `UIKitHostedViewClip` (`UIKitNativeViews.swift`); create
`UIKitNativeTouchTests.swift`. Wait for L0's `UT1`..`UT7` and `IR6c` findings if they are ready; otherwise ship the spec's defaults and
say so.

- [ ] **Step 1: the two recognizers** of spec §8.2, installed by `installNativeTouchRecognizers()` on the container, both with a delegate
  object held by `nativeViews` that answers `gestureRecognizer(_:shouldReceive:)` true only for a touch whose `view` is inside a
  `UIKitHostedViewClip`, and `shouldRecognizeSimultaneouslyWith` true between the two of them. **Testability:** put the decision logic in
  methods that take plain values (`began(at:time:) -> NativeTouchVerdict`, `moved(…)`, `ended(…)`, the timer's `fire()`), as
  `UIKitHostView.handleScroll` does, so tests drive them without synthesised `UITouch`es. The delay recognizer fails on a `.release` at
  began and when its timer (`TouchConstants.pressDelay`, read through a `package` constant or duplicated with a comment citing `IOS-S2`)
  fires; the scroll recognizer begins on `.scroll`, ends with the touch, fails on `.release`, never begins while the touch's view is a
  `UIControl` (Apple's `touchesShouldCancel(in:)` default). Touch positions are converted to the host view's coordinates.
- [ ] **Step 2: the trackpad**: set `hostView.scrollRecognizer?.delegate` to a delegate in `nativeViews` that declines (`shouldReceive`
  `false` for an event) when `nativeHitTest` names a view at the recognizer's location (spec §8.1). Check whether the stage-1 recognizer
  already has a delegate first; if so, wrap it.
- [ ] **Step 3: the safe area inside a scroller** (spec §7) only as L0's `IR6c` says: if SwiftUI's hosted view keeps a zero inset under the
  status bar inside a `ScrollView`, override `safeAreaInsets` in `UIKitHostedViewClip` to `.zero` while
  `isNativeViewInsideScroller(token)` (asked in `apply` when the placement moved), set `insetsLayoutMarginsFromSafeArea = false`, and test
  that a hosted `UIScrollView` keeps `adjustedContentInset == .zero` as it scrolls under the top inset. If the override does not propagate
  to the hosted view (measure it), stop and report: the fallback (a child view controller) is the integrator's call.
- [ ] **Step 4: tests** (`UIKitNativeTouchTests`):
  1. `aTouchOnAViewOutsideAScrollerFailsTheDelayAtOnce`. *Mutation:* the delay recognizer never fails early → red.
  2. `aTouchOnAViewInAScrollerIsDelayedThenDelivered` (timer fire → delay recognizer `.failed`).
  3. `aDragPastTheSlopBeginsTheScrollRecognizerAndScrollsMetalUI` (the core's scroller offset moves; the recognizer's state `.began`).
     *Mutation:* the scroll recognizer ignores `.scroll` → red.
  4. `aUIControlIsNeverCancelledByAScroll` (a `UISlider` hosted). *Mutation:* drop the `UIControl` test → red.
  5. `aTouchOnTheHostViewIsNotTheRecognizersConcern` (`shouldReceive` false for a host-view touch and for the text input view's).
  6. `aTrackpadScrollOverAHostedViewMovesNoMetalUIScroller`. *Mutation:* delegate answering `true` → red.
  7. `noRecognizerIsInstalledBeforeTheFirstHostedView` (also covered by L2's cost test; keep it).
  8. Step 3's test if Step 3 was built.
  Real touches are L8's flows (`testDragOnTheWebViewScrollsThePage`); write the flow's expectation in your report for L8.
- [ ] **Step 5:** swiftlint, `IOS_SIMULATOR=<UDID> scripts/ios-ci.sh`. Commit.

**Report:** mutation table; which L0 findings changed the defaults; divergences taken from 1206, 1207, 1212 with their text; `UR-F` and
`UR-E` ruling text.

---

### Task L6: focus and hardware keys

**Goal:** spec §10 (`UR-H`).

**Files:** fill `UIKitNativeFocus.swift`; edit `UIKitHostView.swift` (the press guard), `UIKitWindow+TextInput.swift`
(`ensureKeyboardTracker()`), and `UIKitSceneDelegate.swift` only if L0's `UK5`/`UK6` say so; create `UIKitNativeFocusTests.swift`. Read
`AppKitNativeViews.swift`'s focus half (`installFocusBridge`, `hostedToken(for:)`, `reportFirstResponder`, `focusNativeView`,
`resignNativeFocus`, `offerNativeKeyEquivalent`) and `WindowNativeViews.swift`'s focus half.

- [ ] **Step 1: first-responder discovery** (spec §10.1): `extension UIResponder { @objc func metaluiReportFirstResponder(_ sender:
  Any?) }` recording `self` into a static box; `currentFirstResponder()` sends the action to `nil` and reads the box (cleared before
  each send). `hostedToken(for:)` walks `superview` (for a `UIView`) or `next` to a `UIKitHostedViewClip`. `installNativeFocusObservers()`
  adds the notification observers of spec §10.1 into `nativeViews.observers`, each calling `reportFirstResponder()`, which compares with
  `nativeViews.focusToken` and calls `onNativeFocus(.entered/.left)` once per change (the direction recorded by Step 4's Tab, else
  `direct`). Also call it after `focusNativeView`, `resignNativeFocus`, and from L5's scroll recognizer's touch end (a closure hook in
  `nativeViews`, set here, called there if present: coordinate in your report if L5 merged first).
- [ ] **Step 2: MetalUI to native** (spec §10.2): `focusHostedView(token:direction:)` and `resignHostedFocus()`; the resign skips making the
  host first responder while `textInput.view?.isFirstResponder == true` or a client is set for it.
- [ ] **Step 3: the keyboard tracker**: factor `ensureKeyboardTracker()` out of `setTextInputClient` in `UIKitWindow+TextInput.swift`
  (no behaviour change: the stage-2 tests stay green), and call it on the first attach of a view whose `uiViewHasResponder` is true (spec
  §10.3).
- [ ] **Step 4: keys** (spec §10.4): `UIKitHostView.pressesBegan`/`Ended`: a new closure `hostedResponderIsActive: () -> Bool` (set by
  `UIKitNativeFocus.swift`, default `false`); while true, Tab and Shift-Tab (HID usage 43) are handled as now (they move MetalUI's focus)
  and every other press goes to `super` unhandled. The `UIWindow` subclass (`MetalUIUIWindow`, `package`, `sendEvent` offering began
  presses to `onNativeKeyEquivalent` while `focusToken != nil` and the responder is not composing, swallowing a claimed press's later
  phases) **only if L0's `UK5` or `UK6` shows SwiftUI offers the key to its shortcuts or `onKeyPress` before the hosted responder**; then
  `UIKitSceneDelegate` makes it in place of `UIWindow(windowScene:)`, and the test rig's `host(_:points:scale:)` uses it too. Otherwise
  do not build it and write that in the report.
- [ ] **Step 5: tests** (`UIKitNativeFocusTests`, a real `UITextField` hosted in a rig whose `UIWindow` is key, `makeKeyAndVisible()`):
  1. `becomingFirstResponderFocusesTheElement` (`textField.becomeFirstResponder()` → the window's `focusedElement` is the hosted element,
     and a `@FocusState` binding reads it). *Mutation:* drop the `textDidBeginEditing` observer → red.
  2. `aFocusStateWriteMakesTheFieldFirstResponder`. *Mutation:* `focusHostedView` returning `false` → red.
  3. `focusingAMetalUIFieldResignsTheHostedOneWithoutHidingTheKeyboard` (count `keyboardWillHide` from a real keyboard, or the stage-2
     tracker's notification seam). *Mutation:* `resignHostedFocus` always making the host first responder → red.
  4. `aViewWithNoResponderIsNoTabStop` (a plain `UIView`), and `tabFromTheHostedFieldMovesToTheNextElement` (drive
     `hostView.handleKeyDown(hidUsage: 43, …)` after the field passes it on; read `focusedElement`).
  5. `nonTabKeysFromAHostedResponderAreNotHandledTwice` (a press reaching `pressesBegan` while `hostedResponderIsActive` → `onInput`
     not called). *Mutation:* remove the guard → red.
  6. `theKeyboardTrackerIsMadeByTheFirstResponderView`.
  7. If the window subclass was built: `aCommandShortcutRunsBeforeTheHostedResponder` (call `sendEvent`'s decision function with plain
     values) and `aComposingResponderGetsEveryKey`.
- [ ] **Step 6:** swiftlint, `IOS_SIMULATOR=<iPad UDID> scripts/ios-ci.sh` (a hardware keyboard is an iPad's case) and the same on an
  iPhone. Commit.

**Report:** mutation table; whether the window subclass was built and why; L0 arms used; divergences 1213 and the 1145 amendment; `UR-H`.

---

### Task L7: VoiceOver and XCUITest

**Goal:** spec §11 (`UR-I`).

**Files:** `TouchAccessibilityMap.swift` (the native item), `UIKitAccessibilityBridge.swift` (`object(for:)`, `hitTest`, label), root
tests appended to `Tests/MetalUIPlatformTests/TouchAccessibilityMapTests.swift`, iOS tests `UIKitNativeAccessibilityTests.swift`. Read
spec §11, stage 4's spec §5–§6 (`specs/2026-12-17-ios-stage4-voiceover.md`), `NV-I`, and `AppKitAccessibility.swift`'s native
vending.

- [ ] **Step 1: the map.** A node whose id is a key of `tree.nativeViews` becomes an element-position item (`isElement`, no traits, no
  children vended). Root tests: `aHostedViewsNodeIsAnElementInItsPlaceAmongItsSiblings`, `aHiddenHostedNodeIsAbsent` (the core already
  drops it; the map gains nothing). *Mutation:* ignore `nativeViews` → red.
- [ ] **Step 2: the bridge.** A closure on the bridge, `nativeView: (NativeViewToken) -> UIView?`, set by `UIKitWindow` from
  `nativeViews.clips` (the view when its wrapper is not hidden and is in a window). `object(for:)` answers it for a native item, else the
  element. `hitTest` answers, for a native node, the view's own `hitTest` at the converted point walked up to its nearest
  `isAccessibilityElement` view, else the view. The label rule (spec §11) on publish, only when the label differs.
- [ ] **Step 3: tests** (iOS, activation through the stage-4 seam the existing `AccessibilityElementTests` use):
  1. `aHostedButtonIsVendedInPlaceOfItsNode` (the host view's `accessibilityElements` holds the `UIButton` between its MetalUI siblings).
     *Mutation:* `object(for:)` ignoring natives → red.
  2. `aWebLikeContainerIsVendedAsTheViewItself` (a `UIView` with two element subviews: vended as the view, not flattened).
  3. `aHiddenOrDetachedHostedViewIsItsGroupElement`.
  4. `theLabelOnTheRepresentableReachesTheView`.
  5. `theHitTestAnswersTheViewsElement`.
  6. `nothingNativeIsVendedBeforeActivation`.
  7. `automationElementsIncludeTheHostedView` (XCUITest's path).
- [ ] **Step 4:** root filter `TouchAccessibilityMap`, swiftlint, `IOS_SIMULATOR=<UDID> scripts/ios-ci.sh`. Commit.

**Report:** mutation table; L0 `UA1`..`UA3` findings used; `UR-I`.

---

### Task L8: the demo page and the flows

**Goal:** spec §14 (`UR-K`) and the real-touch flows that pin L5 and L6 end to end.

**Files:** `NativeViewsDemo.swift`, `main.swift` (one `case "native":` beside the others, plus `METALUI_NATIVE_VIEW_DEMO == "1"`
mapping to it as `blocks` and `text` are mapped), `UITests/Flows/NativeViewFlows.swift`. Read `Sources/MetalUIDemoContent/NativeViewDemo.swift`
(the macOS page and its inline HTML) and `UITests/Flows/LayoutFlows.swift` (the flow pattern, `Support.swift`).

- [ ] **Step 1: the page** (once L1 and L2 are merged): spec §14's content. `WebView: UIViewRepresentable` loading an inline HTML string
  (`loadHTMLString(_:baseURL: nil)`), `MapView: UIViewRepresentable` (`MKMapView` at a fixed region, one annotation), `HostedField:
  UIViewRepresentable` (`UITextField` with a coordinator writing a `@Binding`), `HostedSwitch`. Identifiers on every element for the flows
  (`.accessibilityIdentifier`). Build: `Examples/iOSDemo/build-app.sh simulator`; launch with `SIMCTL_CHILD_METALUI_DEMO=native xcrun
  simctl launch <UDID> com.example.iOSDemo`; take a screenshot (`xcrun simctl io <UDID> screenshot`) on the iPhone and the iPad and attach
  their paths to the report.
- [ ] **Step 2: the flows** (after L4–L7 are merged; rebase your branch on the integration branch first): `NativeViewFlows`:
  `testTapIntoTheHostedFieldAndType` (`typeText` reaches the hosted field; `@FocusState`'s indicator follows), `testHostedFieldToMetalUIField
  KeepsTheKeyboard`, `testDragOnTheWebViewScrollsThePage` (the page's first row moves up; the web view's content does not scroll),
  `testTapOnTheWebButtonReachesThePage` (the page's script changes its title; read through XCUITest's web elements), `testPopoverOverTheWebView`
  (the popover's button is hittable over the page and the page's button is not under it), `testRotateWithAHostedView` (the hosted view's
  frame from XCUITest equals its layout after a rotation, `XCUIDevice.shared.orientation`), and `testVoiceOverFindsTheHostedViews` only if
  the stage-4 harness runs it (else skip). Run: `Examples/iOSDemo/UITests/run-flows.sh <UDID> NativeViewFlows` on your iPhone and iPad.
  Then the whole suite once on each (the earlier flows must stay 30 of 30 green).
- [ ] **Step 3:** `IOS_SIMULATOR=<UDID> scripts/ios-ci.sh` on both devices. Commit.

**Report:** screenshots' paths; the flows' results on both devices; anything a flow found that a lane must fix (with the lane named).

---

### Task L9: closeout

**Goal:** the documents (the integrator may run it in the integration worktree instead of a lane).

- [ ] **Step 1: decisions** `docs/superpowers/2026-12-20-ios-native-views-decisions.md`: header (prefix `UR-`, spec, plan, record 521
  (provisional), probes, divergence block 1205–1214, **next unused id** line), one section per ruling `UR-A`..`UR-K` from the lanes' reports,
  each with its evidence (probe arm, test name) and what it amends (`NV-*`, `UK-*`, `UT-*`, `UV-*`).
- [ ] **Step 2: record** `docs/record/521-ios-stage5-native-views.md` (provisional number in its header with the renumbering note); a row
  in `docs/record/README.md`.
- [ ] **Step 3: divergences**: new rows for the labels the lanes took, amendments of spec §15's rows (platform column, ruling), 1138
  narrowed; `docs/rules/divergence-labels.md` gets the "1205–1214 reserved by UR" line (used and unused labels); the live count and next
  label in `divergence-labels.md` and `CLAUDE.md`.
- [ ] **Step 4:** `docs/rules/decision-prefixes.md`: a `UR-` row beside `UV-`. `docs/ios.md`: a "Native views (stage 5)" section and the
  stages line. `docs/verification/human-checks.md`: group `IOSNV` with spec §17's ten checks, the heading naming the record and rulings.
- [ ] **Step 5:** `CLAUDE.md`: a new counts line at the top of the list (date, branch, root tests and suites, the full run, the iOS gate on
  both devices with `iOSBackendTests` counts, the flows, rulings `UR-A`..`UR-K` next `UR-L`, divergences live and next label, no pin raised),
  then `cp CLAUDE.md AGENTS.md`, `cmp CLAUDE.md AGENTS.md`.
- [ ] **Step 6: the full gate**: root `swift build --build-system native --build-tests && swift test --build-system native --no-parallel`
  (green but the known load flakes, each re-run alone), swiftlint, `zsh docs/probes/closeout-inventory-check.sh`,
  `zsh docs/probes/closeout-undocumented.sh`, `IOS_SIMULATOR=CD61B0E0-C210-4FB5-9431-307ABB9B7D8D scripts/ios-ci.sh`,
  `IOS_SIMULATOR=258C480E-BD1E-4587-9813-F158FA5A4BFF scripts/ios-ci.sh`, `Examples/iOSDemo/build-app.sh simulator` and
  `Examples/iOSDemo/UITests/run-flows.sh <each UDID>`. Commit.

**Report:** the counts; anything left for the human checks.
