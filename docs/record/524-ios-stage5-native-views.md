# 524 — iOS stage 5: native view hosting with `UIViewRepresentable` (`UR-A`..`UR-L`)

**Renumbered once, "521 (provisional)" to 524.** The spec and plan cited this record as "521 (provisional)" because another lane was
merging master into `mobile` and renumbering the iOS records 506 to 509; that merge (master `bd953c747`, records 506 to 519 are master's)
made the iOS records 520 (stage 1), 521 (stage 2), 522 (stage 3) and 523 (stage 4), so stage 5 is 524. The citations in this branch's
code, spec and plan were changed in the closeout; counts and coordinates that look like record numbers were not touched.

Branch `ios/native-views` (ten lane branches `ios/nv-*` merged, then `mobile` `e70e54177`). A MetalUI app on iPhone and iPad hosts a
`WKWebView`, an `MKMapView`, a `UITextField` or any `UIView` with SwiftUI's `UIViewRepresentable`, at the standard the macOS
`NSViewRepresentable` reached in its five stages: placed by MetalUI layout, clipped, faded, scrolled, drawn under and over MetalUI
content, touched where MetalUI does not outrank it, in focus and the keyboard, and read in place by VoiceOver. Design
`docs/superpowers/specs/2026-12-20-ios-stage5-native-views.md`, plan `docs/superpowers/plans/2026-12-20-ios-stage5-native-views.md`,
rulings `docs/superpowers/2026-12-20-ios-native-views-decisions.md` (`UR-A`..`UR-L`, next `UR-M`), run instructions `docs/ios.md`.

## What was built

| Lane | Ruling | What |
|---|---|---|
| L0 | probes | `docs/probes/swiftui-ios-uiviewrepresentable.swift` (`IR0`..`IR13`, iPhone 17e and iPad (A16), two identical runs each) and the XCUITest probes `docs/probes/ios/ui/p13-representable-touch`, `p14-representable-focus`, `p15-representable-ax` (`UT1`..`UT7`, `UK1`..`UK7`, `UA1`..`UA3`); `run-probe.sh` gains `PROBE_ORIENTATIONS=all` |
| L1 | `UR-A` | `UIViewRepresentable`, `UIViewRepresentableContext` and `animate(changes:completion:)` (`Sources/MetalUI/UIViewRepresentable.swift`, `NativeViewElement.swift`), over the portable `NativeViewCore` |
| L2 | `UR-B`, `UR-C`, `UR-D` | the UIKit host: container, one clip per view, frame sync with the transaction, the resize draw, the `invalidateIntrinsicContentSize` wrap, `frame(forAlignmentRect:)`; no-host cost pins |
| L3 | `UR-F` core | the portable touch seam: `NativeTouchHosting`, `NativeTouchVerdict`, `Window.handleNativeTouch`, a native `TouchSession` that never delivers a press, the headless recorder |
| L4 | `UR-G` | `UIKitOverlayMetalView` and its surface above the container, shown and hidden with the placements, released after 1 s |
| L5 | `UR-E`, `UR-F` | `UIKitNativeTouchDelayRecognizer` and `UIKitNativeTouchScrollRecognizer` on the container, the arbiter and the hosted view's claim on a drag, the trackpad delegate, `UIKitHostedViewClip.safeAreaInsets` |
| L6 | `UR-H` | first-responder discovery, `@FocusState` both ways, the keyboard tracker for a hosted responder, `MetalUIUIWindow.sendEvent` offering keys to MetalUI before the responder |
| L7 | `UR-I` | `TouchAccessibilityMap` native item, the bridge vending the hosted `UIView` in place, `automationElements`, the hit test |
| L8 | `UR-K` | `NativeViewsDemo.swift` (`METALUI_DEMO=native`) and `NativeViewFlows` (16 XCUITest flows) |
| fixes | `UR-C`, `UR-F`, `UR-H`, `UR-L` | sizing (iOS thresholds, the alignment rect), the touch arbitration measured with real touches, the hardware key recognised by class, no hosted view before the application exists |
| L9 | | the decisions, this record, divergences 1205 to 1213, the human checks `IOSNV`, `docs/ios.md`, the rule shards, the Counts line |

## What the probes changed in the spec

- **Update frequency (`IR1`):** SwiftUI compares a representable's stored fields whether or not it is `Equatable`; the spec read `Q1` as
  "cannot compare a non-`Equatable`". MetalUI keeps `NV-B`'s rule; divergence 1135 says what iOS does.
- **Sizing (`IR2`, `IR4`):** thresholds 750 and 748, not macOS's 263 and 743; `.frame(width: 0)` does not zero a 750-compression view.
- **`UT7`:** a vertical drag from a `UISwitch` scrolls the page, so "a `UIControl` keeps the drag" is wrong; a control keeps it along its
  own axis (a slider from its thumb in any direction).
- **`UK5`:** the first responder's own editing chords win over a SwiftUI shortcut (⌘A), a non-editing chord (⌘K) reaches it first: the
  `UIWindow` subclass of spec §18 Q3 is built, narrowed to what SwiftUI does.
- **`UA2b`:** `.accessibilityHidden(true)` leaves the `UIButton` in XCUITest's tree: divergence 1211, where macOS removed it.
- **`IR7b`:** `context.animate` puts no `CAAnimation` on the view; divergence 1209.
- **`IR6c`:** zero safe area inside a `ScrollView` at every offset: the clip overrides `safeAreaInsets`, the child-view-controller fallback is
  not needed.
- **`IR13`:** the iPhone's wrapper animates over a rotation, the iPad's `requestGeometryUpdate` is refused; divergence 1210.

## Defects the flows found

- **A touch on a hosted view aborted the app.** `App.openWindow` draws the first frame inside `main`, before `UIApplicationMain`.
  Every recognizer that frame made was created while UIKit had no application and **never joined a gesture environment**, so the first
  touch threw `NSInternalInconsistencyException` (`UIGestureEnvironmentUpdate`'s "sourceNode" or "targetNode", or
  `_delayTouchesForEvent:inPhase:` inserting nil). A first fix (`19daa60fc`) re-added the recognizers deep in the hosted subtree; the root
  fix (`962cef1ad`) is that `UIKitLayerSurface.nextFrame` declines every frame until a `UIApplication` exists (`UR-L`). Measured after:
  132 of 132 recognizers have a gesture environment. **This was a stage 1 defect**: the host view's own hover, trackpad-scroll and pinch
  recognizers were never registered (`UK-A` amended; human check `IOSNV9`).
- **Both container recognizers failed 13 ms after touch-down** with no move delivered, because a recognizer on a view below fails one
  above it (a `UISwitch`'s zero-duration long press, a `WKWebView`'s two pans): `canBePrevented(by:)` is false for recognizers inside a
  hosted view and they all wait for our scroll recognizer. The drag was judged by the touched view's internal pans, which a `UISwitch`
  and a web view's content view carry, so every drag was kept: the nearest `UIControl` or `UIScrollView` judges.
- **A hardware key never reached `MetalUIUIWindow.sendEvent`**: it is a `UIPhysicalKeyboardEvent` of raw `type` 4 on iOS 27.3, not
  `.presses`; the class decides (`aHardwareKeyEventIsRecognisedByItsClassNotItsType`). A `.stationary` held modifier no longer keeps the
  claimed key from being swallowed. The keyboard flow also tapped under the keyboard (the demo page gets 320 points below its last row).
- **A `UISwitch` was clipped 1 point each side** (49 intrinsic, 51 drawn): the alignment rect.

## Divergences

Seven added, 1205, 1206 and 1209 to 1213 (`UIViewControllerRepresentable` not offered, a MetalUI gesture does not see a hosted view's
touch, `context.animate`'s curve, the rotation snap, `.accessibilityHidden(true)` and XCUITest, the safe-area zero decided when the
placement moves, the reveal's 112 point gap); 1207, 1208 and 1214 unused. Amended for iOS with no new label: 1135, 1136, 1137, 1139,
1140, 1141, 1142, 1143, 1144, 1145 and 1147; **1138 narrowed** (iOS hosts). 322 live (315 before), next label 268
(`docs/rules/divergence-labels.md`). Every other row holds.

## Costs

**A window that hosts nothing costs what it did, and no pin or ceiling was raised.**

- Desktop: the hosted-view, split-frame and touch-routing pins (`aWindowWithoutNativeViewsCostsWhatItDid`, 35 requests and at most 3549
  allocations; `aDesktopWindowCostsWhatItDidWithTouchRouting`, 45 and 1943 / 2106; `theRedoneWorkFieldsAddNothingToAnIdleFrame`; the
  `Hitbox` stride 736; `RetainedRecord` 248) hold exactly. No field was added to `Frame`, `Hitbox`, `Handlers`, `RetainedRecord`,
  `FocusRegistry`, `Scene`, `AccessibilityNode` or `NativeViewPlacement`; `Platform.swift` and `PlatformWindow` are not edited.
- Touch core (root, `aTouchWindowWithNoHostedViewCostsWhatItDid`): a tap 45 element requests and 4063 allocations, a drag 45 and 13784,
  measured on the base before the lane's first change.
- The UIKit window with no hosted view is pinned as its **excess over a `HeadlessPlatform` control** in the same process (an absolute
  count moves with the simulator's session, the same base read 2132, 2128 and 1926 idle): idle at most 188, a tap at most 380, 46
  element requests, the base's own maximum over 40 readings. One hosted `UIView` frame: 48 requests and at most 2236 allocations.

## Mutations

Each new test carries the mutation that reddens it in its doc comment (69 mentions across `UIViewRepresentableTests`,
`UIKitNativeViewHostingTests`, `UIKitNativeOverlayTests`, `UIKitNativeTouchTests`, `UIKitNativeFocusTests`,
`UIKitNativeAccessibilityTests`, `NativeViewCostTests` and `NativeViewTouchTests`), and each lane reddened them before landing.
Examples: the container made at window init (`aUIKitWindowWithNoHostedViewInstallsNothing`), the clip answering `super.safeAreaInsets`
(`aViewInAMetalUIScrollerSeesNoSafeAreaAndOneOutsideDoes`), the gate on `UIApplication` removed (`noHostedViewIsMadeBeforeTheApplicationExists`),
the key event tested by `event.type` (`aHardwareKeyEventIsRecognisedByItsClassNotItsType`), the hosted frame's mutation
(`aHostedFrameCostsItsPinnedAllocationsOnUIKit`).

## Carried

See the decisions document's "Carried": `UIViewControllerRepresentable` (1205), MetalUI gestures that see a hosted view's touches (1206),
a vertical drag from a slider's thumb in SwiftUI, the compression band 746 to 749, the iPad's rotation, VoiceOver itself in a hosted
view, a synced present per scroll step if `IOSNV1` shows dropped frames, a hardware-keyboard-only `UIKeyInput` view.

## Tests

iOS (`Examples/iOSDemo`, `scripts/ios-ci.sh`): `UIViewRepresentableTests`, `UIKitNativeViewHostingTests`, `UIKitNativeOverlayTests`,
`UIKitNativeTouchTests`, `UIKitNativeFocusTests`, `UIKitNativeAccessibilityTests`, `NativeViewCostTests`. Root: `NativeViewTouchTests`
(`MetalUITestingTests`), `TouchAccessibilityMapTests` (`MetalUIPlatformTests`), `KeyboardSafeAreaTests` (+
`aScrollersLastRowCanScrollAboveTheKeyboard`). XCUITest flows (`Examples/iOSDemo/UITests/run-flows.sh`, developer-only): `NativeViewFlows`.
`docs/probes/closeout-inventory-check.sh` now also searches `Examples/iOSDemo/Tests` for a class-A family's test (the iOS tests cannot
live under `Tests/`); the family is `native-view-hosting-ios`. The run totals are in `CLAUDE.md`'s Counts line.

## Human checks

`docs/verification/human-checks.md`, group `IOSNV` (ten): a hosted view in a ProMotion scroll, the controls' taps and a slider's vertical
drag, rotation and Stage Manager against divergence 1210, the overlay over a web view, the hosted field's keyboard, the reveal's gap
(1213), the hardware keys, VoiceOver in a real web page with `.accessibilityHidden(true)` (1211), the iPad's pointer and trackpad with and
without a hosted view (the stage 1 recognizers that never fired), and dark mode with a page showing.
