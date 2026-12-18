# MetalUI on iPadOS and iOS — design

Date: 2026-12-05. Branch `mobile`. Status: draft for the user's approval.
Spike: commit `fc96d527` (`Sources/MetalUIUIKit/UIKitPlatform.swift`, `Spikes/ios/`), throwaway.

## 1. Intent

The user wants their own MetalUI apps on their iPad, and secondly on their
iPhone Duo:

- **Foil** (notes, a block editor over plain `.md` files in an iCloud Drive
  folder) on the iPad, **mostly held in the hands**: finger first, the
  on-screen keyboard, iOS text selection.
- **Alloy** (code editor) on the iPad as a thin client to the user's Mac mini
  over Tailscale, using Alloy's remote workspaces (files, terminals and agents
  run on the server).
- **iPhone Duo**: the same apps. Its simulator profile has
  `com.apple.CoreSimulator.display.resizableScene`, so the window changes size
  (taken to be fold/unfold); it must re-lay out live.

This reverses `PB-A` (2026-09-30, record §65), which ruled iOS/iPadOS out. A
new ruling `PB-B` records the reversal: iOS and iPadOS become supported
platforms; tvOS, watchOS and visionOS stay out.

**Success** is the user using Foil on their iPad in their hands for real notes,
and Alloy connected to the mini, without the apps feeling like Mac apps on a
tablet.

## 2. Goals, non-goals, anti-goals

Goals:
- A native UIKit backend (`MetalUIUIKit`) at the standard of the AppKit one.
- Touch as a first-class input: taps, scrolling with iOS physics, long press,
  pinch, with SwiftUI-on-iOS behaviour as the authority (probes run on the iOS
  simulator, as the macOS probes run against AppKit).
- Text editing through the system: keyboard, autocorrect, dictation, marked
  text (CJK), selection handles, loupe, edit menu.
- SwiftUI's **iOS** look where it differs from macOS (user's choice "B"),
  added control by control as Foil and Alloy need them; 44-point minimum touch
  targets from the start.
- iPad hardware keyboard and trackpad, since the desktop model maps onto them.
- VoiceOver on iOS.

Non-goals:
- tvOS, watchOS, visionOS (stay under `PB-A`'s reasoning).
- Android, and the SDL backend on iOS (its text input cannot give autocorrect,
  dictation or selection handles at the needed quality).
- Local terminals on iOS: no PTY, no child processes. `MetalUITerminal`'s
  `PseudoTerminal` is compiled out on iOS; the emulator and the terminal view
  still build, so a remote terminal's bytes can be drawn.
- Alloy's iOS transport and Foil's iPad vault access are those apps' work, not
  MetalUI's (see §8). MetalUI supplies the folder picker they need.
- App Store distribution. The user builds for their own devices.

Anti-goals (failure even if it works):
- A second text engine. Editing must go through MetalUI's own text
  layout and rendering; no `UITextView` overlay.
- Desktop regressions: every macOS, Linux and Windows test, golden and
  cost pin stays as it is. An app that does not use iOS pays nothing.
- A Mac app on a tablet: hover-only affordances, tiny hit targets, a
  right-click-only menu, a drawn scroll thumb that has to be grabbed.

## 3. Constraints

- Project rules apply as for any milestone: `CLAUDE.md`, the shards in
  `docs/rules/`, a decisions doc and record per stage, divergences in
  `docs/divergences.md`, inventory rows for every new public declaration,
  `verifying-tests-can-fail.md`, steady-frame cost pins for shared-view
  changes.
- The spike showed the platform-free core compiles for iOS with three changes
  (`Package.swift` conditions, `Task.immediate` availability, an `App.swift`
  branch). iOS deployment floor: 18 (the stdlib `RangeSet` used in
  `TextSelection.swift`); the builder may raise it, not lower it.
- `PlatformWindow` and `Platform` (`Sources/MetalUIPlatform/Platform.swift`)
  are the seam. New capabilities get members with defaults where the AppKit
  and SDL conformers can ignore them (as `EV-AB` and `AB-R` did the opposite
  for the four defaultless members).
- No Retina display on the user's desk and one 1x monitor; simulator
  screenshots are the visual check, real devices are the user's human check.
- Running on the user's devices needs their Apple development team for
  signing; that step is the user's (a human check).

## 4. Approaches considered

**Backend.**
- *Native UIKit + Metal + CoreText* — **chosen.** The spike rendered,
  tapped and scrolled with the existing renderer and text system unchanged.
- *SDL3 on iOS* — rejected: SDL's iOS text input has no `UITextInput`, so no
  autocorrect, dictation, marked-text quality or selection handles, which
  Foil depends on.

**Text editing** (user chose A).
- *A: MetalUI's fields implement `UITextInput`*, with `UITextInteraction` for
  handles, loupe and edit menu — **chosen.** One text engine on every
  platform; Foil's live-Markdown blocks and `CodeView` keep working.
  Cost: `UITextInput` is large and exacting.
- *B: a `UITextView` overlaid on the field while editing* — rejected: two
  engines, a visible shift when editing starts, and Foil's styling and
  `CodeView` would have to be rebuilt in UIKit.

**Look** (user chose B).
- *A: the macOS drawn controls, touch-sized* — rejected: reads as a Mac app.
- *B: SwiftUI's iOS styles where they differ* — **chosen,** control by
  control as the apps need them.

**Who decides scroll vs. press** (my call; see §5.2).
- *The backend, with a UIKit pan recognizer over the whole view* (the spike)
  — rejected: a drag that is not over a scroller (a slider, a Foil block
  being reordered, a kanban card) would become a scroll, and the backend
  cannot know where the scrollers are.
- *The framework* — **chosen:** the backend delivers raw touches; MetalUI,
  which knows the hitboxes and scrollers, decides.

## 5. Stage 1 — the real backend (detailed)

The order the user approved: (1) backend, (2) text input, (3) iOS control
styles, (4) VoiceOver. Only stage 1 is detailed here; stages 2–4 each get
their own spec before they start, from the outline in §6.

### 5.1 Package and app shape

- `MetalUIUIKit` target and product, built only on iOS; `MetalUI` depends on
  `MetalUIAppKit` on macOS and `MetalUIUIKit` on iOS. On iOS, `App()` uses
  `UIKitPlatform` as `App()` uses AppKit on macOS.
- Targets that cannot build on iOS are conditioned out per platform, not
  stubbed: the PTY (`CPseudoTerminal`, `PseudoTerminal`), the demo
  executables, AppKit-only test harnesses. Everything else must build for the
  iOS simulator and device.
- `UIKitPlatform.run()` owns `UIApplicationMain` with **scene** lifecycle
  (`UIApplicationSceneManifest` in the app's Info.plist, a
  `UIWindowSceneDelegate`). Each MetalUI window is one `UIWindowScene`.
- An iOS demo app (`Examples/iOSDemo/` or similar, builder's call) that runs
  the default demo content, built for the simulator by a script, no
  third-party tools required. A short `docs/ios.md` says how an app (Foil)
  packages itself: Info.plist keys, the shader resource bundle, scenes.

### 5.2 Touch input

- New `InputEvent.touch(TouchEvent)` (the case the design spec §8.2
  reserved): touch id, phase (began, moved, ended, cancelled), position,
  timestamp, tap count; one event per touch per change.
- The backend reports raw `UITouch`es for `.direct` touches; it adds no pan
  recognizer of its own.
- The framework turns touches into behaviour, matching SwiftUI on iOS:
  - A press on a control behaves as SwiftUI's does (highlight on touch-down
    inside a scroller only after the scroller's delay, action on lift
    inside, cancel when the finger leaves or when a scroll takes the touch).
  - Movement past a slop along a scrollable axis of an enclosing `ScrollView`
    cancels the press and scrolls; the content follows the finger; release
    hands off to deceleration with iOS's rate; overscroll rubber-bands.
    `onScrollPhaseChange`, `scrollPosition` and the existing scroll pins keep
    working.
  - Gestures (`onTapGesture`, `DragGesture`, `LongPressGesture`,
    `MagnifyGesture`) receive touches with SwiftUI-iOS semantics; a drag
    gesture on a view inside a scroller competes as SwiftUI's does.
  - **No hover from a finger.** `.onHover`, tooltips and hover styling do not
    fire for direct touches.
  - Long press opens `contextMenu` (rendered drawn in stage 1; native
    `UIMenu` presentation may come in stage 3).
  - Two-finger pinch → `MagnifyGesture`.
- Every one of these behaviours is fixed by an iOS-simulator SwiftUI probe
  first (`docs/probes/`, new iOS harness; see §5.6), as macOS behaviour is.

### 5.3 iPad hardware keyboard and trackpad

- Hardware keys: `pressesBegan`/`pressesEnded` → `.keyDown`/`.keyUp` with the
  same key codes and modifiers the AppKit backend produces; key commands and
  shortcuts work.
- Trackpad and mouse (`UITouch.type == .indirectPointer`, a
  `UIHoverGestureRecognizer`, a scroll-type pan with `allowedScrollTypesMask`)
  → the existing mouse, hover, scroll-wheel (with momentum phases) and
  secondary-click events, so the pointer behaves as on the Mac.
  `setPointerStyle` → `UIPointerInteraction` where SwiftUI-iOS has a pointer
  effect.

### 5.4 Window, safe areas, lifecycle

- **Live resize**: Stage Manager, Split View, slide-over and the Duo's
  fold/unfold re-lay out every frame of the change, sized from the view's
  bounds (the spike's screen-sized window goes).
- **Safe areas**: SwiftUI's model — content is laid out inside the safe
  area by default; `.ignoresSafeArea()` and `.safeAreaInset(edge:)` and
  `.safeAreaPadding` work as in SwiftUI; backgrounds extend under the
  bars as SwiftUI's do. Platforms with no safe area report zero insets, so
  desktop layout does not change. Keyboard avoidance belongs to stage 2 but
  the inset plumbing is built here so it can grow a keyboard region.
- **Lifecycle**: `@Environment(\.scenePhase)` (active, inactive, background)
  and `onChange` of it; the display link stops in the background; a
  disconnected scene closes its window; `onOpenURL`. `onTerminateRequest`
  and the menu bar do not exist on iOS and are no-ops.
- Appearance, Dynamic Type size category passthrough (read, not yet acted on
  beyond what SwiftUI-iOS does with fonts — builder raises it if a probe
  shows it matters for stage 1), reduce motion, reduce transparency,
  increase contrast.

### 5.5 Platform services needed by Foil and Alloy in stage 1

- Clipboard: full `UIPasteboard` (text, rich representations, multiple items,
  change notifications).
- File dialogs: `presentFileDialog` → `UIDocumentPickerViewController`, including
  **picking a folder** with a security-scoped URL kept accessible for the
  app (Foil's vault).
- Alerts and confirmation dialogs: `UIAlertController` (alert and action
  sheet styles as SwiftUI-iOS presents them).
- `openURL`; present-time reporting to the extent the iOS SDK allows (no
  `addPresentedHandler`; the builder finds the iOS equivalent or reports
  none).
- Menus, toolbar, title bar, window drag and other desktop-only members stay
  defaults/no-ops, documented as such.

### 5.6 Verification

- The whole existing suite stays green on macOS, plus the Linux/Windows CI
  jobs; no cost pin moves for a desktop app.
- The package builds for the iOS simulator and device in CI (a new job).
- iOS-specific behaviour is tested on the iOS simulator through `xcodebuild
  test` against a test target that runs on iOS (touch routing, scroll
  physics, safe areas, scene phase), with mutations reddening each test per
  the practices doc. Platform-free routing logic is tested on macOS too where
  it lives in shared code.
- An iOS probe harness: a small SwiftUI app run on the simulator that records
  SwiftUI's answers (frames, scroll offsets over a synthesized drag, safe
  area values, press highlighting) the way the macOS probes do. Synthesizing
  touches on the simulator is part of the work (the spike could not; options
  include XCTest UI tests' `XCUICoordinate` gestures).
- Human checks (new group in `docs/verification/human-checks.md`): the
  user runs the demo on their iPad and iPhone Duo — scrolling feel, taps
  inside scrollers, Stage Manager resize, fold/unfold, keyboard and trackpad.

### 5.7 Settled after the builder check (Claude's calls, the user may override)

1. **Touch scrolling is its own offset model, not synthesized wheel events.**
   The finger moves the offset 1:1; a velocity tracker hands off to
   deceleration; the edges rubber-band. Constants come from an iOS-simulator
   probe where one can measure them (`UIScrollView.DecelerationRate.normal`
   and the rubber-band curve as the starting point), else a documented
   approximation plus a human check. It reuses the scroller's existing offset
   state, phase reporting (`onScrollPhaseChange`: a drag is `.interacting`,
   deceleration `.decelerating`) and `scrollPosition`. Overscroll offsets are
   legal only while a touch scroll or its spring-back runs, and are held out of
   line so a desktop scroller costs what it does now.
2. **Arbitration scope for stage 1.** One routing layer in the core that
   turns touches into the existing press, drag and scroll paths. It covers:
   - press vs. scroll by slop along an enclosing scroller's axis;
   - SwiftUI-iOS's `DragGesture` inside `ScrollView` and its `minimumDistance`;
   - the scroller's touch delay before a press highlights;
   - long press opening a context menu;
   - pinch to `MagnifyGesture`.

   `simultaneousGesture` and `highPriorityGesture` keep their current
   semantics on touch. A general multi-touch recognizer graph is not stage 1.
3. **Multitouch.** The first touch is the primary one and owns hit-testing
   and capture, as the pointer does today. A second touch only feeds a
   pinch, targeted at the view the primary touch captured. There is no
   independent per-touch capture in stage 1.
4. **Windows.** Stage 1 supports one scene. iPad multiple windows (two Foil
   pages side by side) is a later item. The demo app is a shell-assembled
   `.app` (as the spike's), so no project generator is needed. Apps such as
   Foil use their own Xcode project with MetalUI as a package dependency, and
   `docs/ios.md` says what that project needs.
5. **Cost.** Safe-area insets, touch state and overscroll are out of line
   (as `ScrollPhaseRegistry` is). No desktop pin, fingerprint field or
   `Frame` byte count moves (anti-goal, §2).
6. **CI and tests.** A new macOS-runner job builds for the iOS simulator and
   device. It runs an iOS test target with `xcodebuild test` on a simulator.
   Existing tests stay macOS/Linux/Windows; they need not build for iOS.
   Touch routing that lives in shared code is also tested on macOS by feeding
   `TouchEvent`s.
7. **Probes don't block.** The iOS probe harness is in scope. A behaviour it
   cannot measure (touch timing and velocity are hard to synthesize) ships as
   a documented approximation with a human check, as `SCRP2` did for
   momentum.
8. **The iPhone Duo** is tested on its simulator locally. In CI it is
   covered by the generic resize tests. Fold/unfold on the real device is a
   human check.
9. **Small points:**
   - Apple Pencil is treated as a direct touch (Scribble belongs to stage 2).
   - A touch never produces hover, including the pointer-over state after
     a touch ends.
   - The floor stays iOS 18.

## 6. Later stages (outline; each gets its own spec)

**Stage 2 — text input.** `TextField`, `TextEditor`, `SecureField`, and
`CodeView` become `UITextInput` responders through one shared adapter over
MetalUI's text state (positions, ranges, marked text, geometry for caret and
selection rects, `firstRect`, `closestPosition`, writing direction);
`UITextInteraction` supplies handles, loupe and the edit menu;
keyboard type, return key, autocapitalization and autocorrection
traits from SwiftUI modifiers; keyboard avoidance through the safe-area
plumbing; hardware-keyboard text goes through the same path. Foil's block
editor (one field per block, selection across fields) is the acceptance
case.

**Stage 3 — iOS control styles.** For each control Foil and Alloy use, a
probe on the iOS simulator, then the iOS style as the platform default on iOS
(e.g. `Toggle` as a switch, `List` rows, buttons, `NavigationStack` bars,
`Menu`/`contextMenu` as native `UIMenu` where SwiftUI uses it, sheets and
popovers as iOS presents them). macOS styles unchanged.

**Stage 4 — VoiceOver.** An accessibility bridge from `AccessibilityTree` to
`UIAccessibilityElement`s (containers, traits, actions, text navigation for
stage 2's fields), as AccessKit does on Linux/Windows; a VoiceOver script for
iOS in `docs/verification/`.

## 7. What the user decided

- iPad first, iPhone Duo second; Foil held in the hands; Alloy as a remote
  client over Tailscale.
- Native UIKit backend; text through `UITextInput` (A); SwiftUI's iOS look,
  control by control (B).
- Order: backend, text input, iOS control styles, VoiceOver; stage 1 first.

## 8. Left to the builder, and to the apps

Builder's calls (stage 1): file layout inside `MetalUIUIKit`; the exact
`TouchEvent` shape; where touch routing lives in the core; the iOS demo and
packaging script; the CI job; ruling ids (`PB-B` and a new prefix for the
iOS backend in `docs/rules/decision-prefixes.md`); divergence labels for what
stage 1 leaves different from SwiftUI-iOS.

Not MetalUI's work, to tell the peer apps when stage 1 lands:
- **Alloy**: its remote transport runs `/usr/bin/ssh` as a child process
  (`~/Developer/Alloy/docs/superpowers/specs/2026-11-27-remote-workspaces-design.md`),
  which iOS cannot do. The iPad build needs an in-process SSH client or a
  direct connection to its daemon over the tailnet.
- **Foil**: its vault is an iCloud Drive folder on the Mac; on the iPad it
  opens the same folder through the folder picker (§5.5) and keeps the
  bookmark.
