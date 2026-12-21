# 520 — iOS and iPadOS stage 1: the UIKit backend (`UK-A`..`UK-I`, `PB-B`)

**Renumbered four times.** From 480 to 506 when `mobile` merged master 2026-12-17 (master's own record 480 is `480-list-row-simultaneous-tap.md`), then from 506 to 517 when `ios/merge-master` merged master `7a56125e` on 2026-12-20, because master had published its own records 506 to 516 (`506-shape-background-chaining.md` to `516-nested-content-margins.md`, unrelated work), then from 517 to 518 when it merged master `1601c2154`, whose record 517 is `517-sidebar-row-size.md`, then from 518 to 519 when it merged master `6d92a0ae6`, whose record 518 is `518-terminal-musl.md`, then from 519 to 520 when it merged master `bd953c747`, whose record 519 is `519-pty-deinit-close.md` (the later merge renumbers). Citations of "record 506" in the iOS sources, tests and docs now read 520; master's own 506 to 519 keep their numbers; its divergence labels 259 to 264 and 267 to 270 became 1155 to 1164 in the same merge (master had published some of the same numbers). Records 521, 522 and 523 are iOS stages 2, 3 and 4 (renumbered from 507, 508 and 509 in the same merge).

Branch `mobile` (tasks 1 to 10 merged from `ios/t1`..`ios/t10`), on master `fb64b793`. The user reversed `PB-A` for iOS and
iPadOS (`PB-B`, 2026-12-05): MetalUI runs on them through a native UIKit backend. tvOS, watchOS and visionOS stay out.
Design: `docs/superpowers/specs/2026-12-05-ios-ipados-design.md`; rulings `docs/superpowers/2026-12-05-ios-backend-decisions.md`
(`UK-A`..`UK-I`, next `UK-J`); how to run and ship an app: `docs/ios.md`.

## What was built

| Task | Ruling | What |
|---|---|---|
| 1 | `UK-A` | `MetalUIUIKit` target and product (iOS only; `MetalUIAppKit` macOS only; `MetalUI` depends on exactly one); `UIKitPlatform`, `UIKitWindow`, `UIKitHostView`, `UIKitLayerSurface` (a `CAMetalLayer`); the PTY compiled out on iOS; `Examples/iOSDemo` (the demo and the iOS test host, `iOSBackendTests`), `scripts/ios-ci.sh` (`IOS_SIMULATOR`), CI job `ios`; a layout pass that changes size or scale resizes the drawable, reports `onResize` once and draws a frame synchronously |
| 2 | `UK-B` | `docs/probes/ios/run-probe.sh` and two SwiftUI probes: deceleration 0.998 per millisecond (`IOS-S1`), press delay 0.15 s (`IOS-S2`), the bounce rule (`IOS-S3`), safe-area insets (`IOS-A1`..`A10`); slop 10 pt, rubber-band 0.55 and long press 0.5 s approximated |
| 3 | `UK-C` | `PlatformWindow.scenePhase`, `ScenePhase` in the environment (a custom key stamped only while not `.active`), `UIKitSceneDelegate`, no drawable and a paused link in the background, traits and accessibility settings, one scene |
| 4 | `UK-D` | `InputEvent.touch`, `Window.handleInput` (a pure move of `onInput`), touches become the pointer events they stand for, `inputSource == .touch`, 44-point acquisition, the 0.15 s press delay, `cancelPress()`, a 0.5 s long press that opens a context menu |
| 5 | `UK-E` | touch scrolling with iOS physics: one-to-one follow, release velocity over 100 ms, `ScrollDeceleration`, rubber-band overscroll held out of line (`OverscrollRegistry`), spring-back, any other writer wins (`yieldTouchScroll`), the anchor adjustment shifts the session |
| 6 | `UK-F` | two-finger pinch as `.magnify` with additive deltas so a `MagnifyGesture` reads `current / start` |
| 7 | `UK-G` | iPad pointer (hover, right click, modifiers), two-finger scroll with the framework's own momentum, trackpad pinch, hardware keys through one pure table, pointer styles; `ScrollDeceleration` and `rubberBand` in `MetalUIPlatform` |
| 8 | `UK-H` | safe areas as SwiftUI's model: `ignoresSafeArea`, `safeAreaInset`, `safeAreaPadding`, `GeometryProxy.safeAreaInsets`, backgrounds and scroller clips under the bars, a per-node safe-line table held on the window's `LayoutMemo` |
| 9 | `UK-I` | `UIPasteboard` clipboard, `UIDocumentPickerViewController` open (in place, security-scoped, left open) and save (a placeholder file), `UIAlertController` alerts and action sheets (`PlatformAlertStyle`), one presentation at a time |
| 10 | `PB-B` | this record, `docs/ios.md`, divergences 259–264 and 267–270, the `IOS` human-check group, CLAUDE.md and the rule shards |

## Divergences and boundary

Ten live divergences, 259–264 and 267–270 (one scene, a drawn context menu, approximated touch constants, `DragGesture` against scroll,
which scroller takes a drag, no `scrollBounceBehavior`, `SafeAreaRegions.keyboard` without effect, no Dynamic Type, presentations
not inset, the iOS platform services); 249 live before, 259 after, next label 271. `docs/divergences.md`'s "Not offered"
row for iOS and iPadOS became tvOS, watchOS and visionOS only, with a row for what stage 1 does not build (`hoverEffect`, the
soft keyboard and `UITextInput`, `UIAccessibility`, `UIMenu`). The opening paragraph of `CLAUDE.md`, `README.md` and spec §2
state the boundary (`PB-B`).

## Costs

A desktop frame pays one nil test per iOS-only registry (`TouchSession`, `OverscrollRegistry`, the safe-area table, the scene
phase key): `aDesktopWindowCostsWhatItDidWithTouchRouting` (idle 45 requests / 2059 allocations, a click 45 / 2222),
`aDesktopScrollerCostsWhatItDid` (83 requests, 2729 idle and 2779 wheel allocations), `theDefaultDemoOnAZeroInsetWindowIsWhatItWas`;
no pin moved, `theRedoneWorkFieldsAddNothingToAnIdleFrame` still 19,378 (the safe-area table moved to `LayoutMemo`
to hold it). On an inset window a wheel step costs 1 request and 26,274 allocations against 22,302 without insets
(fix round 3 narrowed a first version that redid every step: 361 requests).

## Carried

- **The placement-memo bypass:** while a safe-area table exists no placement is restored from the layout memo, so an inset
  window's idle frame costs 1.23x the allocations of one without insets (iOS only). Narrowing plan: stamp the memo entries that
  wrote or read the table, and restore a keyed subtree that holds none.
- **A sideways move between window-edge lines is redone** on an inset window (`UK-H` fix round 5: correctness over the rare
  cost); a per-record "read a depth" bit would narrow it.
- **No fingerprint catches a depth change without a move** (`UK-H` fix round 4, contrived).
- **Present times:** the iPhoneSimulator SDK does not declare `MTLDrawable.addPresentedHandler`, so the simulator reports none
  (`UK-A` item 5).
- **Caps Lock** arrives as a `keyDown` with empty characters; hardware keys send `keyDown` then `.textInput`, which stage 2's
  `UITextInput` must replace or a typed letter arrives twice (`UK-G` item 5).
- **`ScrollDeceleration`** treats `rate == 1` as a line, but `isFinished` is never true for it (latent).
- **Pinch with rotation**, a third finger, a live pinch that never gets its end (recovered by key loss, background or close)
  and a held spring not ticked while a finger rests (`UK-E`, `UK-F` Carried).
- **A parent's `DragGesture(minimumDistance: 0)` through `.simultaneousGesture`** may disable touch scroll beneath it (the chain
  walk takes the smallest minimum); not compared with SwiftUI.
- **An alert action's handler** is not unit-testable (`UIAlertAction` handlers are not publicly invokable); an iPad action
  sheet's popover dismissal needs a `.cancel` action; an atomic save into a file-provider location is unverified.
- **Stage 2:** the soft keyboard and `UITextInput`, `SafeAreaRegions.keyboard`, menus as `UIMenu`, `UIAccessibility`, multiple
  windows, presentations inset by the safe area, `hoverEffect`, Dynamic Type.

## Tests

iOS (`Examples/iOSDemo`, `scripts/ios-ci.sh`): `iOSBackendTests` (window geometry, lifecycle, touch mapping, key mapping,
trackpad momentum, platform services). macOS: `TouchPressTests`, `TouchScrollTests`, `TouchPinchTests`, `SafeAreaTests`
(`Tests/MetalUITestingTests`), `ScenePhaseTests`, `ScrollDecelerationTests`; each new test was reddened by a reverted mutation
(the task reports). The full-run total and the Counts line are in `CLAUDE.md`.

## Human checks

`docs/verification/human-checks.md`, group `IOS` (`IOS1`..`IOS17`): the slop step, a low-minimum `DragGesture` in a scroller, coast
and edge feel, spring timing, press delay and long press, pinch, hover, tooltip and I-beam, two-finger scroll, shortcuts and typing,
trackpad pinch, backgrounding, landscape and Stage Manager, the iPhone Duo fold, alert and folder picker, signing on the user's
own devices, and Foil's iCloud folder through the picker.

## Merge with master 7a56125e (2026-12-20)

`ios/merge-master` merged master (records 506 to 516, PRs #525 to #535) into the iOS line. Nothing stage-specific in master moved: master's divergences took 263 (`SV-BD`) and 264 (`DA-G`), outside the iOS blocks 1155 to 1204, and master added no decision prefix, so `UK-`, `UT-`, `UC-` and `UV-` stand. Code conflicts were resolved by keeping both sides: master's `.quickLook` input case sits inside `Window.handleInput`, master's `TextEditor` highlights sit beside `hostDrawsCaret` (`UT-C`). The iOS records became 520 to 523 and their citations were rewritten. Live divergences: 313. Root: 8678 tests in 96 suites green; iOS gate green.

## Second merge with master 1601c2154 (2026-12-20)

Master's record 517 (`sidebarRowSize`, `OG-R`, divergence 267) landed meanwhile, so the iOS records moved up by one, to 518 to 521 (this one 517 to 518); the merges of master `6d92a0ae6` and `bd953c747` moved them again, to 519 to 522 and then 520 to 523. In `ListContent.swift` both kept: a content list reads `sidebarRowSize` once and a desktop row's `ListRowMetrics.rowHeight` takes it (24, 32 or 40), a touch list's rows stay 52 (`UC-E`), and the disclosure chevron cell is as tall as the active metrics' row. Live divergences 314, next label 268.

The iOS gap closeout (`ios/gaps3`, `4b7ed75a`) merged after it: its notes sit in records 521 to 523 under the names they have now, and divergence 1203 makes 315 live, next label 268.

## Third and fourth merges with master (2026-12-20)

Master `6d92a0ae6` (PR #536, record 518 `518-terminal-musl.md`, `TRM-BW`) and master `bd953c747` (PR #537, record 519 `519-pty-deinit-close.md`, `TRM-BX`) each took the next record number, so the iOS records moved up by one each time, to 520 to 523. Both changed only `MetalUITerminal`'s `PseudoTerminal` and docs; neither added a divergence label or a decision prefix that clashes with ours (live divergences stay 315, next label 268).
