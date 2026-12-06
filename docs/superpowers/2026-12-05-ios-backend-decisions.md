# iOS and iPadOS backend — decisions

Rulings for the native UIKit backend (`MetalUIUIKit`), designed in
[`specs/2026-12-05-ios-ipados-design.md`](specs/2026-12-05-ios-ipados-design.md); the boundary
reversal is `PB-B` in [`2026-09-30-platform-boundary-decisions.md`](2026-09-30-platform-boundary-decisions.md).

Prefix **`UK-`**, lettered. **Next unused: `UK-B`.** (`UK-B`..`UK-I` are reserved for the stage 1 tasks
that follow; this line moves in the commit that appends a ruling; read the last `## UK-` heading.)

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

---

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
