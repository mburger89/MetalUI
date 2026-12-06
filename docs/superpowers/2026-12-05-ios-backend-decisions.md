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
