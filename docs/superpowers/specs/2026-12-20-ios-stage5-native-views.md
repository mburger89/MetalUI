# iOS stage 5: native view hosting (`UIViewRepresentable`). Design

**Status:** design for implementation, waiting on the user's answers to §18. Parent: `2026-12-05-ios-ipados-design.md` (stages 1
to 4 are on `mobile`). The macOS feature this ports: `2026-12-07-native-view-hosting-design.md` and its rulings `NV-A`..`NV-K`
(`../2026-12-07-native-view-hosting-decisions.md`, records 488, 490, 492, 493, 494). Plan: `../plans/2026-12-20-ios-stage5-native-views.md`.
Base: `mobile` at `09d82f6b` (line numbers are from it; find by symbol name). Integration branch `ios/native-views`.

Rulings use the new prefix **`UR-`** (free on `mobile`, `master` and every `ios/*` branch, checked 2026-12-20), decisions file
`docs/superpowers/2026-12-20-ios-native-views-decisions.md`, **next `UR-A`**. Divergence labels **1205–1214** (the iOS blocks end at
1204; no branch reserves 1205 or above, checked on `mobile`, `master`, `ios/merge-master`). Record **521 (provisional)**: a parallel
lane merging master renumbers the iOS records 506–509 to 517–520, so this stage's record is 521 once that lands; cite it as
"record 521 (provisional)" until then. Human-check group **`IOSNV`**.

## 1. Goal and scope

An iOS or iPadOS MetalUI app hosts a `UIView` (a `WKWebView`, an `MKMapView`, a `UITextField`, a `PKCanvasView`) with SwiftUI's
`UIViewRepresentable`, at the standard the macOS `NSViewRepresentable` reached in its five stages: the view is placed by MetalUI
layout, clipped, faded, scrolled, drawn under and over MetalUI content in the right z order, takes touches where MetalUI does not
outrank it, joins focus and the keyboard, and is read in place by VoiceOver.

**Reuse.** The portable core is done and stays as it is: `NativeViewRegistry`, `NativeViewCore`, `NativeViewDriver`, the
placements, the `(layer, sequence)` cut and `Scene.paints(over:)`, the renderer's split (`MetalWindowRenderer.overlaySurface`,
`pendingSplit`, `pendingSynced`, `TransactionPresentingSurface`), `Window`'s focus reconciliation and key-equivalent dispatch
(`WindowNativeViews.swift`), the accessibility tree's `nativeViews`. This stage is (a) a public API over `UIView`, (b) `UIKitWindow`'s
conformance to `NativeViewHosting`, and (c) the three things iOS has that macOS does not: **touches** that UIKit delivers to the
hit-tested view only, **first-responder discovery** without KVO, and **UIKit's own animations** during rotation.

**In:** `UIViewRepresentable`, `UIViewRepresentableContext` (with `animate(changes:completion:)`), the UIKit host, safe areas, touch
arbitration with MetalUI scrollers, the overlay split, focus and hardware keys, VoiceOver, the probes, the demo page, the cost pins.
**Out:** §19.

**Constraints.** No macOS, Linux or Windows test, golden, cost pin, `Frame`/`Hitbox`/`Handlers`/`RetainedRecord` byte count or
existing ruling changes, except the amendments §15 names. An iOS app that hosts no view costs exactly what it did (§13). The iOS
floor stays 18. SwiftUI on iOS is the authority; where it was not measured, the default is the macOS ruling and the probe arm that
can overturn it is named.

## 2. What was measured

Scratch probe, 2026-12-20, iPhone Air (iOS 27.2, `A2187CE7-2DB7-48DE-99F3-536B698B0440`), Xcode 27.3, Swift 6.4.4, through
`docs/probes/ios/run-probe.sh`, one run, exit 0. Plan Task L0 commits it as `docs/probes/swiftui-ios-uiviewrepresentable.swift` with
the recorded output and runs it twice more. Window 420 x 912 points, insets top 68, bottom 34. Anything else here that states
UIKit behaviour comes from the SDK headers or Apple's documentation and **says so**.

**The declarations** (`iPhoneSimulator27.3.sdk`, `SwiftUI.swiftmodule/arm64-apple-ios-simulator.swiftinterface:30123–30182`):

```swift
@available(iOS 13.0, tvOS 13.0, *) @available(macOS, unavailable) @available(watchOS, unavailable)
@preconcurrency @MainActor public protocol UIViewRepresentable : View where Self.Body == Never {
  associatedtype UIViewType : UIView
  func makeUIView(context: Context) -> UIViewType
  func updateUIView(_ uiView: UIViewType, context: Context)
  static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator)      // defaulted
  associatedtype Coordinator = Void
  func makeCoordinator() -> Coordinator                                           // defaulted where Coordinator == ()
  @available(iOS 16.0, tvOS 16.0, *)
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize?   // defaulted
  typealias Context = UIViewRepresentableContext<Self>
  // underscored: _identifiedViewTree, _overrideSizeThatFits, _overrideLayoutTraits, _modifyBridgedViewInputs, _layoutOptions
}
@MainActor public struct UIViewRepresentableContext<Representable> where Representable : UIViewRepresentable {
  public let coordinator: Representable.Coordinator
  public var transaction: Transaction { get }
  public var environment: EnvironmentValues { get }
  @available(iOS 18.0, tvOS 18.0, visionOS 2.0, *) @available(macOS, unavailable)
  public func animate(changes: () -> Void, completion: (() -> Void)? = nil)
}
extension UIViewRepresentableContext : Sendable {}
```

macOS's `NSViewRepresentableContext` has no `animate` (`MacOSX27.3.sdk`, `:15532`). `UIViewControllerRepresentable` is at `:30066`.

**The arms** (`Q` = this scratch run; the committed probe renames them `IR0`.. as §12 lists):

| Arm | Representable | Measured |
|---|---|---|
| Q1 | `VStack { Rep; Text("bump \(n)") }`, then `n += 1` | `makeCoordinator`, `makeUIView` (no superview, no window), the view moved into a `UIKitPlatformViewHost<PlatformViewRepresentableAdaptor<Rep>>`, **one** `updateUIView` (superview, no window), `sizeThatFits` `420 x inf` then `420 x 783.23`, then the window. After the bump `updateUIView` ran again with an unchanged value: `Rep` holds a `String` and an `Int` and is not `Equatable`, so SwiftUI could not compare it (the macOS rule of `NV-B`, divergence 1135, holds on iOS). |
| Q1→Q2 | an arm replaced by another | the new view made and updated, **then** the old one dismantled **with its superview and window**, then it left the window. `NV-B`'s order. |
| Q2 | `.frame(200, 100).clipShape(RoundedRectangle(cornerRadius: 12)).opacity(0.5).offset(x: 10, y: 20)` | chain: `ProbeView` (120, 443, 200, 100), alpha 1 → `UIKitPlatformViewHost` same frame, alpha 1 → **`_UIInheritedView` same frame, `clipsToBounds` true, `layer.cornerRadius` 12, no mask, alpha 0.5** → `_UIHostingView`. So one wrapper carries the clip, the radius and the opacity, at the view's frame (the offset moved the frame). `NV-F`'s shape. |
| Q6 | the same without the opacity and the offset | the same wrapper, alpha 1. |
| Q3a | a `UIScrollView` representable, `.frame(200, 200)`, centred | `safeAreaInsets` 0, `adjustedContentInset` 0, offset 0. |
| Q3b | the same with `.ignoresSafeArea()` | frame (0, 0, 420, 912); `safeAreaInsets` (68, 0, 34, 0) and `adjustedContentInset` (68, 0, 34, 0), `contentOffset.y` −68: UIKit's own propagation, untouched by SwiftUI. |
| Q4 | a representable under three 200-point rows in a `ScrollView` | the view is under `PlatformGroupContainer` inside a real `HostingScrollView` (a `UIScrollView`, `clipsToBounds`): `delaysContentTouches` **true**, `canCancelContentTouches` **true**, recognizers `UIScrollViewDelayedTouchesBeganGestureRecognizer` (delays touches began), `UIScrollViewPanGestureRecognizer` (cancels touches in view), two knob long presses, a hover, `_UIDragAutoScrollGestureRecognizer`, `_UIPressGestureRecognizer`. The hosting view itself carries only a hover recognizer. |
| Q5 | `Rep.hidden()` and `Rep.opacity(0)` in a `VStack` | `.hidden()`: made and updated, **never in a window**, dismantled at removal with no window. `.opacity(0)`: in the window, **alpha 0 on the `UIKitPlatformViewHost`**, the view's own alpha 1. `NV-B`'s hidden rule. |

**Not measured** (each is an arm of §12): the sizing table under UIKit's priorities; update frequency for `Equatable` and plain-old-data
values; the clip chain under `scaleEffect`, `rotationEffect`, `shadow` and a scrolled `ScrollView`; the safe area of a view scrolled
under the status bar; `context.animate`; z order of a popover, sheet or sibling over the view; every touch arm (a press delay over the
view, a drag that starts on it, its own pan against the scroller's, a SwiftUI gesture on it); focus and the keyboard; accessibility;
rotation.

## 3. Shape

```
 Sources/MetalUI/UIViewRepresentable.swift        public API, #if canImport(MetalUIUIKit)      (new, UR-A)
 Sources/MetalUI/NativeViewTouch.swift            Window's side of a touch on a hosted view     (new, UR-F)
 Sources/MetalUI/TouchInput.swift                 a TouchSession that never delivers a press    (edit, UR-F)
 Sources/MetalUI/WindowNativeViews.swift          installs onNativeTouch                        (one line, UR-F)
 Sources/MetalUIPlatform/NativeViewHosting.swift  NativeTouchHosting, NativeTouchVerdict        (add, UR-F)
 Sources/MetalUITesting/HeadlessPlatformWindow+NativeViews.swift   the touch recorder           (add, UR-F)
 Sources/MetalUIUIKit/UIKitNativeViews.swift      container, clips, conformance, frame sync     (new, UR-D, UR-E)
 Sources/MetalUIUIKit/UIKitNativeOverlay.swift    the overlay view and surface                  (new, UR-G)
 Sources/MetalUIUIKit/UIKitNativeTouch.swift      the delay and scroll recognizers              (new, UR-F)
 Sources/MetalUIUIKit/UIKitNativeFocus.swift      first responder, focus, keys                  (new, UR-H)
 Sources/MetalUIUIKit/UIKitAccessibilityBridge.swift   vends a hosted view in place             (edit, UR-I)
 Sources/MetalUIPlatform/TouchAccessibilityMap.swift   a native item                            (edit, UR-I)
 Sources/MetalUIUIKit/UIKitLayerSurface.swift     TransactionPresentingSurface                  (edit, UR-D)
 Sources/MetalUIUIKit/UIKitWindow.swift           one stored state object, two forwarding lines (edit, UR-D)
 Sources/MetalUIUIKit/UIKitSceneDelegate.swift    the UIWindow subclass (if §10.4 holds)        (edit, UR-H)
 Examples/iOSDemo/Sources/iOSDemo/NativeViewsDemo.swift            the demo page                (new, UR-K)
```

`UIKitWindow` gains **one** stored property, `let nativeViews = UIKitNativeViewState()`, a class that holds everything the stage
needs (container, overlay view and surface, the two recognizers, the focus token, the observers), every field `nil` until the first
view is attached; the stage-2 pattern (`UIKitTextInputState`). Later lanes add behaviour in their own files and never edit
`UIKitWindow.swift` again (plan, Files table).

## 4. The API (`UR-A`, class A)

`public protocol UIViewRepresentable: ProposalElement`, `@MainActor @preconcurrency`, under `#if canImport(MetalUIUIKit)`, in the
shape of `NSViewRepresentable.swift`: `associatedtype UIViewType: UIView`, `associatedtype Coordinator = Void`,
`typealias Context = UIViewRepresentableContext<Self>`, `makeUIView(context:)`, `updateUIView(_:context:)`,
`static dismantleUIView(_:coordinator:)` (defaulted, nothing), `makeCoordinator()` (defaulted where `Coordinator == Void`),
`sizeThatFits(_ proposal: ProposedSize, uiView:context:) -> CGSize?` (defaulted `nil`). `LayoutState == Int` (the occurrence),
`PrepaintState == Void`; `requestProposalLayout`, `prepaint` and `paint` forward to `NativeViewCore` through a `NativeViewDriver` built
the way `nativeViewDriver` builds it on macOS (`intrinsics` reads `UIView.intrinsicContentSize` with `UIView.noIntrinsicMetric` as
"none" and the four `UILayoutPriority` raw values; `update` answers `uiViewHasResponder(_:)`, §10.2).

`public struct UIViewRepresentableContext<Representable: UIViewRepresentable>`: `coordinator`, `environment`, `transaction` (as
macOS), and **`animate(changes:completion:)`**: with `transaction.animation == nil` it runs `changes` then `completion` at once
(SwiftUI's documented contract; to confirm, arm `IR7`); otherwise it runs `changes` inside `UIView.animate(withDuration:delay:options:)`
with the animation's duration and the closest UIKit curve (a spring through `UIView.animate(withDuration:delay:usingSpringWithDamping:...)`
with its damping), `completion` on UIKit's completion. The curve mapping is divergence **1209** unless `IR7` shows SwiftUI uses the same
UIKit curves (then no label).

**Not offered:** `UIViewControllerRepresentable` (divergence **1205**; §18 Q1), the underscored members, `ProposedViewSize` (amend
1139: `sizeThatFits` takes `ProposedSize` on both platforms). `UIViewRepresentable` does not exist on macOS, Linux or Windows,
as SwiftUI's is `@available(macOS, unavailable)`. Every public declaration gets a `///` comment and a row in
`closeout-inventory-map.tsv` (one `F native-view-hosting-ios` row, one `M MetalUI UIViewRepresentable.swift` file row); `zsh
docs/probes/closeout-inventory-check.sh` and `closeout-undocumented.sh` print nothing.

## 5. Lifecycle, update frequency and sizing (`UR-B`, `UR-C`)

`NV-B` and `NV-C` apply unchanged; this ruling records that iOS was measured to match where it was (Q1, Q1→Q2, Q5) and names the arms
still owed (`IR1` update frequency with `Equatable` and plain values; `IR2` the sizing table with UIKit's priorities 250/260/265 and
740/745/750, a `nil` proposal through `.fixedSize()`, `noIntrinsicMetric`). If `IR2` moves a threshold, `NativeViewSizing` is **not**
changed for macOS: an iOS threshold is a second constant chosen by the driver (`UR-C`), so no macOS pin moves.

**`UR-C` ruled (class A, probe `IR2` and `IR4`, iOS 27.3, two identical runs per device).** `NativeViewSizing` takes platform thresholds, so
macOS keeps 263 and 743 and iOS uses **hugging 750 and compression 748**: a hugging priority below 750 fills the proposal (1 to 749
measured), 750 and above keeps the intrinsic size; a compression resistance of 750 or more holds the intrinsic size under a smaller
proposal, 745 and below shrinks to it (746 to 749 unmeasured, 748 splits the band). `.fixedSize()` gives the intrinsic size (0 x 0 with none)
and `.frame(width: 0)` leaves a 750-compression view at its intrinsic width, overflowing (`IR4`). A second iOS rule, found on the demo
page: a hosted view's laid-out frame is its **alignment rect** (UIKit's `intrinsicContentSize` is one), so the host gives the view
`frame(forAlignmentRect:)`; a `UISwitch` answers 49 wide, draws 51 and was cropped 1 point each side.

## 6. The UIKit host (`UR-D`, class M)

### 6.1 The views

- **`UIKitHostedViewsContainer: UIView`**, made by the first `attachNativeView`, a subview of `UIKitHostView` at the host's bounds
  (autoresizing), `isAccessibilityElement = false`, `accessibilityElements = []`, `backgroundColor = nil`, `isOpaque = false`.
- **`UIKitHostedViewClip: UIView`**, one per hosted view, the user's view its only subview (Q2's `_UIInheritedView`): frame = the clip
  in force where the view paints, intersected with the view's frame when no corner is rounded (`NV-F`), `clipsToBounds = true`; equal
  radii are `layer.cornerRadius` (with `cornerCurve = .circular`, the macOS rule of divergence 1141; `.continuous` if `IR5` shows SwiftUI
  uses it for `RoundedRectangle(style: .continuous)`), unequal radii a `CAShapeLayer` mask rebuilt only when radii or size change;
  **`alpha` is the painted opacity, on the wrapper** (Q2, Q5); `isHidden` for a placement with `isVisible == false` (`.hidden()`,
  culled). The user's view sits at its laid-out frame relative to the wrapper; its own `alpha`, `transform`, `clipsToBounds` are never
  touched. Every rect is snapped to the device pixel grid (`traitCollection.displayScale`). `apply` is skipped for a placement equal to
  the last one; the container reorders wrappers (`exchangeSubview`/`insertSubview(_:at:)`) only when the list's order changed.
- **Order, bottom to top** in the host view: the surface's `CAMetalLayer` (a sublayer of the host's layer since stage 1), the
  container, the overlay view (§9), the stage-2 keyboard probe and the stage-3 menu anchor (no pixels, `isUserInteractionEnabled =
  false`), the stage-2 `UIKitTextInputView` (its caret, handles and loupe must stay above everything MetalUI or a hosted view draws).
  The container is inserted with `insertSubview(_:belowSubview:)` under the lowest of those views that exists, else `addSubview`;
  a test reads `hostView.layer.sublayers` and checks the surface layer is below the container's.

### 6.2 Frame sync (amends nothing; `NV-E` on UIKit)

`UIKitLayerSurface` conforms to `TransactionPresentingSurface` (`presentsWithTransaction` set on the frame that needs it and cleared at
the next; `presentScheduled` presents the drawable after the renderer's `waitUntilScheduled`). `prepareNativeFrame(overlay:synced:)`
sets `windowRenderer.pendingSynced`; `applyNativePlacements` runs after `finishFrame` in the same main-thread turn inside
`CATransaction.begin(); setDisableActions(true)` **and `UIView.performWithoutAnimation`**, so neither an implicit layer action nor an
enclosing UIKit animation block moves a hosted view on its own. Synced is exactly `NV-E`'s rule: the placement list changed, or the
frame is drawn from inside a resize.

**Resize, rotation, Stage Manager, Split View, a fold.** Stage 1 already draws synchronously from `UIKitHostView.layoutSubviews`
(`syncSurfaceGeometry`, `UK-A` item 6). With a hosted view attached that draw goes through `Window.drawNativeResizeFrame` (called from
`onResize`, which `syncSurfaceGeometry` already calls before its `tick`), so it is synced and bypasses back-pressure (`FP-X`), and the
`tick` that follows finds the window clean. The rotation's own animation: UIKit runs `layoutSubviews` inside the transition's animation
block; MetalUI's pixels are drawn at the final size at once, so the hosted views go to their final frames at once too (performWithout-
Animation), the two never apart. SwiftUI animates its hosted views with the rotation (to be measured: `IR13`, the view's layer
`animationKeys()` during a rotation). If SwiftUI animates and MetalUI snaps, divergence **1210** (the snap); animating the hosted views
alone would split them from MetalUI's pixels, which is worse. Human check `IOSNV3`.

`syncSurfaceGeometry` also resizes the overlay surface when one exists (one optional line, written by the host lane so the overlay
lane never edits `UIKitWindow.swift`).

### 6.3 `invalidateIntrinsicContentSize`

As `NV-G`'s carried rule: `UIView.invalidateIntrinsicContentSize` is wrapped once per process when the first view is hosted (the
original first, then a handler for a view in the table, removed when it leaves); `Window` is marked dirty unless it is building.
Divergence 1140 is amended to say "macOS and iOS". A UIKit view with `translatesAutoresizingMaskIntoConstraints == true` reports
nothing to its superview when it invalidates (Apple's Auto Layout documentation; the build lane checks it in a test before wrapping,
and if a constraint-free notification exists it uses that instead and 1140 is not amended).

### 6.4 The window that never hosts

`installNativeViewHost()` already sets the platform's closures at `Window` init; on `UIKitWindow` they are stored in
`UIKitNativeViewState` and nothing else happens: no container, no recognizer, no observer, no swizzle, no `UIWindow` hook work until
the first `attachNativeView`. §13 pins it.

## 7. Safe areas (`UR-E`)

Measured (Q3a, Q3b): SwiftUI leaves a hosted view's safe area to UIKit's own propagation: zero inside the safe area, the window's
insets where `.ignoresSafeArea()` puts it under the bars, and a `UIScrollView` representable's automatic content inset follows. MetalUI
gets the same by doing nothing: the wrappers are plain views in the root view controller's view (the host view), whose
`safeAreaInsets` are the window's, so UIKit computes each hosted view's insets from its frame. The rule is **UIKit's propagation,
untouched**, tested by Q3a and Q3b's two layouts in `iOSBackendTests` (the hosted `UIScrollView`'s `adjustedContentInset` 0 and
(top, 0, bottom, 0)).

**The case that differs.** A hosted view inside a **MetalUI** `ScrollView` is a sibling of the scroller's content in UIKit, not inside a
`UIScrollView`; scrolled under the status bar, UIKit gives it a top inset, and a `WKWebView` with automatic adjustment would move its
content as it scrolls. In SwiftUI the view is inside `HostingScrollView` (Q4). Arm `IR6c` measures the hosted view's `safeAreaInsets`
there at three offsets. If SwiftUI's stays zero, the clip for a view inside a MetalUI scroller **cancels** the propagation:
`UIKitHostedViewClip` overrides `safeAreaInsets` to `.zero` when its view is inside a MetalUI scroller, and sets
`insetsLayoutMarginsFromSafeArea = false`. `NativeViewPlacement` is not grown for it: the clip asks the window through its token, a
`package` closure `NativeTouchHosting.isNativeViewInsideScroller` (§8.3) that `Window` installs and answers from the element's hitbox in the
last frame, asked only when the placement moved. If
that override does not reach UIKit's propagation to the subview (an override of the getter is not documented to propagate; the lane
measures it), the fallback is a zero-inset child view controller around the container. Divergence **1212** only if neither works.

The keyboard is stage 2's safe area (`UT-H`) whatever raised it: §10.3.

## 8. Touches (`UR-F`, class A where measured, else M)

### 8.1 Who gets a touch: UIKit's hit test with MetalUI's order

The hosted element's prepaint already registers an **opaque** hitbox (`NV-G`), so `topmostHitbox` ranks the view against every popover,
scrim, sheet, menu, ZStack sibling and the drawn alert. `UIKitHostedViewsContainer.hitTest(_:with:)`:

1. `nil` fast when the point is in no shown wrapper (`isHidden == false`, `alpha > 0.01`, `isUserInteractionEnabled`);
2. otherwise `nativeHitTest(point)` (window points), the token of the view whose element owns the topmost opaque hitbox there;
3. if that is the wrapper's token, `wrapper.hitTest(converted, with: event)` (the view or a descendant, or `nil` if the view does not
   take touches); otherwise `nil`.

`nil` makes UIKit fall through to `UIKitHostView` (MetalUI's touch routing, the press delay, the 44-point targets). So a MetalUI button
over the view takes its taps, the view keeps what nothing outranks it for, and `allowsHitTesting(false)` content over it registers no
hitbox and leaves the view its touches. **MetalUI's 44-point target expansion never reaches into a hosted view's visible rect**: the
opaque native hitbox already occludes the candidates beneath it (`acquireTouchTarget`'s cover rule), and a touch UIKit gave the view never
reaches the core as a press. Arm `UT6` (a ZStack overlay with and without `allowsHitTesting(false)`) confirms the order; its absence of a
divergence is expected.

The iPad's indirect pointer (a click, a right click) is hit-tested the same way. Its hover and two-finger scroll are not: the host view's
`UIHoverGestureRecognizer` and scroll `UIPanGestureRecognizer` (stage 1) see events over subviews too. Over a hosted view the core's
opaque native hitbox already keeps MetalUI's hover and wheel from anything beneath it (`NV-G`), and the host's pan recognizer gets a
`gestureRecognizer(_:shouldReceive:)` answer of `false` when `nativeHitTest` names a view at the event's location, so the hosted view's
own scroll view takes the trackpad scroll and the two never both move. Divergence 1147 is amended to iOS (a scroll the hosted view does
not consume does not chain to a MetalUI scroller).

### 8.2 A hosted view inside a MetalUI scroller: two recognizers that do what `UIScrollView` does

Measured (Q4): SwiftUI's `ScrollView` is a real `UIScrollView` with `delaysContentTouches` and `canCancelContentTouches`, so a touch on a
hosted view inside it reaches the view 0.15 s late (if it has not moved) and a drag past the slop scrolls and cancels the view's touch.
MetalUI's scrollers are drawn, and UIKit gives a touch on the hosted view to the view only. So `UIKitNativeViewState` installs, with the
first hosted view, two recognizers **on the container** (an ancestor of every hosted view, so they see the touches of the views beneath
it, Apple's gesture-recognizer documentation):

- **`UIKitNativeTouchDelayRecognizer`** (`delaysTouchesBegan = true`, never recognizes). At `touchesBegan` it asks the core (§8.3) and
  **fails at once** when the view has no MetalUI scroller around it, so the view gets its touch with no delay (SwiftUI, outside a
  `ScrollView`, adds none: to confirm in `UT1b`). Otherwise it fails after `TouchConstants.pressDelay` (0.15 s, `IOS-S2`, the same number
  `UIScrollView` was measured to use) or when the scroll recognizer begins. UIKit then delivers the held `touchesBegan`, or, if the scroll
  began, cancels the touch for the view.
- **`UIKitNativeTouchScrollRecognizer`** (continuous, `cancelsTouchesInView = true`, `delaysTouchesBegan = false`). It feeds every phase
  of its touch to the core, which answers whether MetalUI's scroller takes it: when the core says it does (the move that passes the 10-point
  slop along a scrollable axis, `UK-E`'s rule, after the delay too, as `canCancelContentTouches` allows), the recognizer goes to `.began`,
  UIKit cancels the hosted view's touches, and the finger drives MetalUI's scroll with its momentum and rubber band. If the core says no
  (no scroller, the wrong axis), it fails.

**Against the view's own recognizers** (a map's pan, a web view's scroll, a slider's track). `UIScrollView`'s rule, from Apple's
`touchesShouldCancel(in:)` documentation: content that is a `UIControl` is not cancelled; anything else is. MetalUI follows it: the scroll
recognizer does not begin while the touch's view is a `UIControl` (a `UISlider`, `UISwitch`). For a view with its own pan the default is
UIKit's: whichever recognizer passes its threshold first wins, the other fails (`canBePrevented(by:)` left at its default). Arm `UT3`
(a `UIScrollView` representable on the scroller's axis, and on the other axis), `UT4` (an `MKMapView`), `UT7` (a `UISlider` and a
`UISwitch`) measure what SwiftUI's nesting does; where it differs the recognizer's delegate is adjusted
(`shouldRequireFailureOf`/`shouldBeRequiredToFailBy`) and nothing else. A remaining difference is divergence **1207**.

**MetalUI's own gestures.** A `.onTapGesture`, `.gesture` or `.contextMenu` on the representable or an ancestor does not see a touch UIKit
gave the hosted view (the core never receives it as a press), as on macOS where the click is AppKit's. SwiftUI's gestures are recognizers
on the hosting view and may see it (arm `UT5`). If they do: divergence **1206** (carried, not built: running MetalUI's gesture arena from
the recognizers' touches is a later stage). A long press on a hosted view opens no MetalUI context menu (part of 1206).

### 8.3 The core side (portable, headless-tested)

`package protocol NativeTouchHosting: NativeViewHosting` in `MetalUIPlatform` (a refinement, so `AppKitWindow` and SDL owe nothing) with
two members, `var onNativeTouch: (@MainActor (TouchEvent) -> NativeTouchVerdict)? { get set }` and
`var isNativeViewInsideScroller: (@MainActor (NativeViewToken) -> Bool)? { get set }` (§7), and
`package enum NativeTouchVerdict { case release, hold, scroll }`. `Window.installNativeViewHost()` sets both on a conformer (one `if let`). `Window.handleNativeTouch(_:)` (`NativeViewTouch.swift`):

- **began:** the touch session is made as for any touch but marked `isNative` (one `Bool` on the `TouchSession` class); its state is
  `.pending` when `acquireTouchTarget`'s `insideScroller` holds for the point, else the session is dropped and the answer is `.release`.
  `.hold` otherwise. The press delay is the UIKit delay recognizer's (§8.2), not the core's: the session stays `.pending` past it, so a later move can still scroll. A native session **never** delivers `mouseMoved`/`mouseDown` (`deliverTouchPress` and `advanceTouch` skip it), opens no
  long-press menu and catches no coasting text; it does catch a coasting scroller (a touch on a gliding list stops it, `UK-E`, and is then
  the view's: answer `.release`).
- **moved:** past the slop, `beginTouchScroll(session, at:)` as for any touch; `.scroll` if it took it, then every later phase is the
  scroll's; `.release` if it cannot (the gesture is the view's for good).
- **ended / cancelled:** a scrolling session ends its scroll (momentum, `UK-E`); otherwise nothing is delivered.

While a native session lives the host view's own touches are a second finger (ignored, `touchBegan`'s `guard touchSession == nil`). The
UIKit side never sends a native touch through `onInput(.touch)`.

**Cost.** A `Bool` read on each press path (`deliverTouchPress`, `advanceTouch`, `touchEnded`); `TouchSession` is a class made per touch (no stride pinned).
`aDesktopWindowCostsWhatItDidWithTouchRouting` (45 requests, 1943 / 2106 allocations) holds exactly; a new root pin for a touch window's
tap (§13).

## 9. The z-order split (`UR-G`; `NV-D` on UIKit)

Nothing changes in the cut, the scan, the renderer or the toggle rule: they are portable. UIKit adds:

- **`UIKitOverlayMetalView: UIView`**, made lazily by the first split frame from `prepareNativeFrame` (`ensureOverlay`), placed **above the
  container and below the text input view** (§6.1), the host's bounds, `isUserInteractionEnabled = false`, `hitTest` `nil`,
  `isAccessibilityElement = false`, `accessibilityElementsHidden = true`. Its layer holds a second `UIKitLayerSurface`'s `CAMetalLayer`
  (`isOpaque = false`, premultiplied, the main surface's pixel format and colour space), assigned to `windowRenderer.overlaySurface`.
- `applyNativeOverlay(visible:)` shows or hides it in the same `CATransaction` with actions off, next to the placements, only when the
  state changed; `onOverlayReleased` (the renderer's 1 s idle watcher, `BB-U`) removes the view.
- The overlay's drawable resizes with the main one in `syncSurfaceGeometry` (§6.2).
- Until this lane lands, the host lane's `prepareNativeFrame` passes no cut to the renderer (the frame draws unsplit, a popover under the
  view), so no frame ever fails for want of an overlay drawable.

What iOS draws over a hosted view that macOS did not: the **compact sheet** and the iPad **popover bubble** (stage 3, `UC-I`), the drawn
context menu (`1178`), the edit menu of a MetalUI text field (UIKit's, above everything: it is a separate window), the keyboard (a separate
window). The first three are MetalUI content and split like any other; divergences 1142–1144 are amended to iOS. A material in the overlay
is a flat tint (1143). Arm `IR9` samples SwiftUI's pixels for a `ZStack` sibling, an `.overlay`, a `.popover` (bubble on iPad, sheet on
iPhone) and a `.sheet` over a representable.

## 10. Focus and the keyboard (`UR-H`; `NV-H` on UIKit)

### 10.1 Native to MetalUI: finding the first responder without KVO

iOS has no public `UIWindow.firstResponder`. The window learns it by **`UIApplication.shared.sendAction(_:to: nil, from:for:)`** with a
selector a `UIResponder` extension implements (`metaluiReportFirstResponder(_:)`, which records `self`): `to: nil` delivers to the first
responder (Apple's `sendAction` documentation). It asks only when a signal says the responder may have changed, and only while a view is
attached:

- `UITextField.textDidBeginEditingNotification`, `…DidEndEditing`, the same two of `UITextView` (any object; filtered to hosted subtrees by
  walking `superview` to a `UIKitHostedViewClip`);
- `UIResponder.keyboardWillShowNotification` and `…WillHide` (a `WKWebView` input or a custom `UIKeyInput` view raises the keyboard without
  the text notifications);
- the end of a touch the scroll recognizer saw (a tap into a web page);
- after every `focusNativeView` and `resignNativeFocus`, and when the host view or the stage-2 text input view becomes first responder.

A responder inside a hosted subtree is `entered(token)`; one that is not, while a hosted view held it, is `left(token, direction)`, the
direction the one recorded by a hardware Tab (§10.4) or `direct`. The observers are made by the first attached view; nothing observes
before. `NV-H`'s "a report for an element that no longer holds focus changes nothing" stands.

### 10.2 MetalUI to native

A hosted element is focusable (`Handlers.isFocusable` through the one gate) when its view subtree has a view whose
`canBecomeFirstResponder` is true (`uiViewHasResponder`, asked on make and update only), or while it holds the first responder; the
iOS reading of `NV-H`'s `canBecomeKeyView`. `focusNativeView(token:direction:)`: the first (for `forward` and `direct`) or last (for
`backward`) descendant in subview order whose `canBecomeFirstResponder` is true gets `becomeFirstResponder()`; `false` when none takes
it. `resignNativeFocus()`: if the stage-2 text input view is first responder or is about to be (a MetalUI text element is focused: it
takes the responder in the same turn and that resigns the hosted view, so the keyboard stays up with no hide and show), nothing;
otherwise the host view becomes first responder (hardware keys come back to MetalUI). `@FocusState` follows both ways through
`Window.handleNativeFocus` / `reconcileNativeFocus`, unchanged. The drawn alert resigns the view (`NV-H`).

Measured by arm `UK1`..`UK3` (a tap into a representable `UITextField` moves `@FocusState`; a write focuses it; a tap on a SwiftUI field
after keeps the keyboard up, counted by keyboard notifications).

### 10.3 The keyboard's safe area with a hosted responder

`UT-H` makes the keyboard a safe area; stage 2 makes `UIKitKeyboardTracker` at the first MetalUI text focus. A hosted `UITextField` raises
the keyboard too, so the tracker is also made when the first view whose subtree `uiViewHasResponder` is attached (before its keyboard can
show, so the first `willShow` is not missed). The root's bottom line follows the keyboard whoever raised it. The **reveal** (`UT-H`'s 112
points above the keyboard) applies to the focused element's frame, which for a hosted element is its laid-out rect. SwiftUI's own
behaviour (does its `ScrollView` scroll a focused representable field into view; does the layout lift) is arm `UK7`; a difference is
divergence **1213**.

### 10.4 Hardware keys

While a hosted view is first responder UIKit gives every `UIPress` to it first, and what it does not handle travels up its responder
chain: clip, container, **`UIKitHostView`** (the container is the host's subview, unlike macOS where the hosted views are siblings of
`MetalHostView`).

- **Before the view** (`NV-H`, probe `R9` on macOS: a ⌘ Button shortcut and the commands ran before the first responder's own ⌘A and ⌘C;
  a plain key reached an ancestor's `onKeyPress` first). On iOS the only public place that sees a press before the first responder is
  **`UIWindow.sendEvent(_:)`**. `UIKitSceneDelegate` makes a `MetalUIUIWindow` subclass (`package`) whose `sendEvent`, while
  `UIKitNativeViewState.focusToken != nil`, offers a `UIPressesEvent`'s began presses to `onNativeKeyEquivalent` (a ⌘ or ⌃ key to Button
  shortcuts and commands, a plain key to `onKeyPress`, never while the responder's `markedTextRange` is non-nil) and drops a claimed press
  and its later phases; everything else goes to `super`. **Contingent on arms `UK5` and `UK6`**: if SwiftUI on iOS lets the hosted
  responder's own ⌘A and ⌘C win, or does not offer plain keys to `onKeyPress` first, the hook keeps only what SwiftUI does, and if nothing
  remains it is not built (no `UIWindow` subclass, §18 Q3).
- **After the view.** `UIKitHostView.pressesBegan`, while a hosted view holds the first responder, handles **Tab and Shift-Tab only**
  (MetalUI's tab order: `left(token, forward/backward)` follows from the resign) and passes every other press to `super` untouched, so a key
  the view left is never handled twice. Whether a `UITextField` passes Tab on is arm `UK4`; a `WKWebView` that keeps Tab inside its page
  until its last element is human check `IOSNV7`.
- Divergence 1145 (the keymap, a field's editing keys and the raw `onKey` are not offered while a native view is first responder) is
  amended to iOS.

## 11. VoiceOver (`UR-I`; `NV-I` on UIKit)

The core already records a group node for a hosted element and fills `AccessibilityTree.nativeViews` while a client collects (`NV-I`).
Stage 4's bridge vends `TouchAccessibilityMap`'s items. This stage:

- **The map** gains a native item: a node in `tree.nativeViews` is an element-position item (`isElement`, no traits, no children of its
  own), so it takes its place in the walk among its siblings (`TouchAccessibilityMap`, pure, tested on macOS).
- **The bridge's `object(for:)`** answers, for a native item whose wrapper is shown and in a window, **the hosted `UIView` itself** (UIKit
  takes a `UIView` in `accessibilityElements` and treats it as an element or as a container by its own properties: Apple's
  `UIAccessibilityContainer` documentation), else the plain element (a hidden or not-yet-attached view is the group, as macOS). So a
  `UIButton` is one element, a `WKWebView` is entered as a container, an `MKMapView` offers its annotations.
- **Label and hidden.** `.accessibilityHidden(true)` drops the node (the core already does); `.accessibilityLabel` on the representable is
  set on the view when it is itself an accessibility element and the label differs (macOS `NV-I`'s rule, `R10.4`); to confirm on iOS,
  arm `UA1`.
- **Hit test.** `bridge.hitTest` ranks nodes as now and answers, for a native node, `view.accessibilityHitTest`'s equivalent: the view's
  own `hitTest` converted, walked up to its nearest accessibility element, else the view.
- **Focus.** `tree.focused` on a hosted element is already the tree's focus; the bridge's text-view vending (`UV-F`) is unchanged.
- **Containers.** Neither the container nor a clip is an element; the host view's `accessibilityElements` is the only way in, so nothing
  native is read before activation (`UV-A`, `AB-B`): no extra guard is needed on iOS because UIKit does not walk the host's subviews while it
  answers `accessibilityElements`. VoiceOver's three-finger scroll on a hosted view goes up the superview chain to the host view, which is
  `UV-D`'s.
- **XCUITest** finds the hosted view's elements through `automationElements` (the same answer), so flows can tap and type into a hosted
  `UITextField` (§14).

**Cost:** nothing without a client (`UV-A`); with one, one dictionary lookup per vended item. No divergence expected; `UA1`..`UA3` decide.

## 12. Measurement

Two probe kinds, the existing conventions (each file's header: what it shows, HOW TO RUN, FINDINGS, RECORDED with date, runtime, Xcode
and device, OUTPUT verbatim, two identical runs where the output is deterministic, `SA-O`).

**Headless: `docs/probes/swiftui-ios-uiviewrepresentable.swift`**, run by `docs/probes/ios/run-probe.sh <file> <device>` on iPhone 17e
and iPad (A16) (pass the device by name; the script resolves the first iOS runtime's). One `@main` app that shows arms in turn, waits
0.8 s, prints and exits 0:

| Arm | What | Decides |
|---|---|---|
| IR0 | lifecycle order, `sizeThatFits` proposals (Q1) | `UR-B` |
| IR1 | update frequency: six representables (plain-old-data fields, a `String` field, `Equatable`, non-`Equatable` with a `CGSize` enum, a declared `@Environment`, none) under a parent re-render, a sibling's state, a resize | `UR-B`, 1135 |
| IR2 | the sizing table: intrinsic sizes, hugging 250/260/265, compression 740/745/750, `.fixedSize()`, `noIntrinsicMetric` | `UR-C` |
| IR3 | dismantle on `if`, `.id`, a `LazyVStack` row scrolled out, the window gone (Q1→Q2) | `UR-B`, 1136 |
| IR4 | `.hidden()`, `.opacity(0)`, `.opacity(0.5)`, `.frame(width: 0)` (Q5) | `UR-B` |
| IR5 | the chain under `.clipShape(RoundedRectangle(12))` and `(…, style: .continuous)`, `.clipped()`, `.offset`, `.scaleEffect(0.5)`, `.rotationEffect(.degrees(30))`, `.shadow`, a scrolled `ScrollView` (Q2, Q6): classes, `clipsToBounds`, `cornerRadius`, `cornerCurve`, `mask`, `transform` | `UR-D`, 1137, 1141 |
| IR6 | safe area: inside (Q3a), ignoring (Q3b), **inside a `ScrollView` at offsets 0, 40, 120 with the view passing under the status bar (`IR6c`)**, inside `.safeAreaInset(edge: .bottom)` | `UR-E`, 1212 |
| IR7 | the context: `colorScheme`, `isEnabled`, `layoutDirection`, `dynamicTypeSize` in make and update; `transaction.animation` under `withAnimation`; `context.animate` with and without an animation: the view's layer `animationKeys()`, the `CAAnimation`'s duration and timing function | `UR-A`, 1209 |
| IR9 | z order, from `window.drawHierarchy(afterScreenUpdates: true)` pixels at the overlap: a `ZStack` sibling at 0.5 opacity, `.overlay`, `.popover` (iPad bubble, iPhone sheet), `.sheet`, `.alert` over a red representable | `UR-G`, 1142–1144 |
| IR13 | rotation (`UIWindowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))`): the hosted view's frame before and after, its layer's `animationKeys()` during, against a SwiftUI `Color`'s | `UR-D`, 1210 |

**Real touches and the keyboard: `docs/probes/ios/ui/p13-representable-touch`, `p14-representable-focus`, `p15-representable-ax`**, each an
`App.swift` and an XCUITest `Tests.swift`, run by `docs/probes/ios/run-ui-probe.sh <dir> <UDID> [Test]` (real touches through
`XCUIElement.tap`, `press(forDuration:thenDragTo:)`, `swipeUp`, the software keyboard on; the app logs to `$PROBE_LOG` with
`CACurrentMediaTime` stamps; developer-only, never CI):

| Arm | What | Decides |
|---|---|---|
| UT1 | a `UIButton` representable inside and outside a `ScrollView`: the delay from touch-down to its `touchesBegan` (`UT1a` inside, `UT1b` outside) and to its highlight | `UR-F` 8.2 |
| UT2 | a drag that starts on a plain `UIView` representable inside a `ScrollView`: the scroll offset moves, the view gets `touchesCancelled` | `UR-F` 8.2 |
| UT3 | a vertical `UIScrollView` representable in a vertical `ScrollView` (scroll inside, at the inner edge: chaining?) and a horizontal one (the cross axis) | `UR-F`, 1207, 1147 |
| UT4 | an `MKMapView` in a `ScrollView`: a vertical drag on the map pans the map or scrolls the page | `UR-F`, 1207 |
| UT5 | `.onTapGesture` on the representable and on an ancestor; a `UIButton`'s action beside it; `.contextMenu` on the representable and a long press | 1206 |
| UT6 | a `ZStack` overlay over the representable with and without `allowsHitTesting(false)` | `UR-F` 8.1 |
| UT7 | a `UISlider` and a `UISwitch` representable in a `ScrollView`: a horizontal drag on the slider, a vertical drag starting on the switch | `UR-F` 8.2 |
| UK1–UK3 | a representable `UITextField` between two `TextField`s with `.focused`: a tap moves `@FocusState`, a write focuses it, a tap on a SwiftUI field after keeps the keyboard up (count of `keyboardWillHide`) | `UR-H` 10.1, 10.2 |
| UK4 | hardware Tab (`typeKey("\t", modifierFlags: [])`, the hardware keyboard on for this arm) from the representable field to the next `TextField`, and Shift-Tab back | `UR-H` 10.4 |
| UK5 | with the representable field first responder: `typeKey("k", .command)` with a `Button.keyboardShortcut("k")`; ⌘A with a shortcut on ⌘A and without | `UR-H` 10.4, §18 Q3 |
| UK6 | an ancestor `onKeyPress` returning `.handled` for "x": does "x" reach the field | `UR-H` 10.4 |
| UK7 | a representable field at the bottom of a `ScrollView`: tap it, the keyboard rises: the layout's bottom, the scroll offset, the field's frame | `UR-H` 10.3, 1213 |
| UA1–UA3 | XCUITest's tree: the representable's `UIButton` among SwiftUI siblings in order; `.accessibilityLabel` and `.accessibilityHidden` on the representable; a non-element `UIView` with element subviews (are they the representable's children in place) | `UR-I` |

VoiceOver itself (the representable read in place, the cursor moving into a `WKWebView`) is the stage-4 harness,
`docs/probes/ios/voiceover/run.sh <UDID> app:<probe.app> testDemoFlow`, against `p15`'s app; optional for this stage, human check
`IOSNV8` otherwise.

**What a probe cannot settle** is §17's human checks: a real device's 120 Hz scroll with a hosted view in a scroller, the feel of a
drag on a map in a page, rotation and Stage Manager on hardware, VoiceOver in a real web page, an input method in a hosted field.

## 13. Cost (`UR-J`)

**A window with no hosted view costs exactly what it did.** Pins are measured on the lane's base commit **before** its change, in the
same test, and recorded in the test and the record; none is ever raised (a lane that cannot hold one stops and reports).

Root (macOS, `swift test --build-system native --no-parallel`), all **unchanged and passing**:
`aWindowWithoutNativeViewsCostsWhatItDid` (35 requests, ≤ 3549 allocations), `aStaticNativeViewIdlesWithNoFrame`,
`aFrameWithAHostedViewCostsItsPinnedAllocations` (36, ≤ 3188), `aCollectingFrameWithAHostedViewCostsItsPublishedNode`,
`aHostedFrameWithNoOverlapCostsStageTwosPin`, `aSteadySplitFrameCostsItsPinnedAllocations` (39, ≤ 3245),
`aWindowWithoutAFocusedHostedViewMakesNoFocusCall`, `aCollectingWindowWithNoHostedViewAddsNoElementRequest`,
`aDesktopWindowCostsWhatItDidWithTouchRouting` (45, 1943 / 2106), `theRedoneWorkFieldsAddNothingToAnIdleFrame`, the `Hitbox` stride 736,
`RetainedRecord` 248.

New, root: **`aTouchWindowWithNoHostedViewCostsWhatItDid`** (`NativeViewTouchTests`): `TouchCostFixture`'s shape with `tap` and a
`touchDown`/`touchMove`/`touchUp` scroll drag through the harness touch verbs, element requests exactly and allocations ≤ the numbers
measured on the integration base (`ios/native-views` after the spec commit) before the touch lane's first change, under
`SWIFT_DETERMINISTIC_HASHING=1`. Mutation: a native check that allocates (a closure per touch), or `isNative` made an optional class.

New, iOS (`Examples/iOSDemo/Tests/iOSBackendTests/NativeViewCostTests.swift`; allocation counting through a copy of
`Tests/MetalUITestSupport/AllocationCounter.swift` in the iOS test target, since `MetalUITestSupport` is no product):

- **`aUIKitWindowWithNoHostedViewCostsWhatItDid`**: an `AppRig` window with the touch cost fixture; an idle redraw and a tap; element
  requests exactly, allocations ≤ the numbers measured on the base before the host lane's first change. Mutation: the container made at
  window init.
- **`aUIKitWindowWithNoHostedViewInstallsNothing`**: after frames, a tap and a hardware key: the host view's subviews and gesture
  recognizers are what stage 4 left, `nativeViews`' every field `nil`, `invalidateIntrinsicContentSize` not wrapped
  (`method_getImplementation` equal to the original), no notification observer added. Mutation: the recognizers installed at init.
- **`aStaticHostedViewIdlesOnUIKit`**: a hosted `UIView` after its first frame: no placement re-sent, no frame drawn over 30 ticks, the
  surface's `presentsWithTransaction` false. Mutation: placements re-sent each frame.
- **`aFrameThatMovesNoHostedViewPresentsAsync`** and **`aScrollStepThatMovesAHostedViewIsSynced`**: the transaction flag read back.
- **`aHostedFrameCostsItsPinnedAllocationsOnUIKit`**: this branch's measured number for one hosted `UIView` frame, pinned `<=`
  (no master to compare; recorded).

## 14. The demo (`UR-K`)

`METALUI_DEMO=native` (and `METALUI_NATIVE_VIEW_DEMO=1`, the desktop switch) in `Examples/iOSDemo/Sources/iOSDemo/main.swift` opens
`NativeViewsDemo.swift`: a MetalUI `ScrollView` holding a title, a `WKWebView` (an inline HTML string with a heading, a paragraph, a
button and a text input; **no network URL**), an `MKMapView` (a fixed region; tiles need the network, the gestures do not), a
`UITextField` between two MetalUI `TextField`s with `.focused`, a `UISwitch` with a MetalUI label, and below them MetalUI rows; over the
web view a "Popover" button (the overlay split), a "Sheet" button (a compact sheet with a field) and an "Alert" button. The app target
imports `WebKit` and `MapKit` (system frameworks, linked by the import; nothing in `MetalUIDemoContent` changes). XCUITest flows
`Examples/iOSDemo/UITests/Flows/NativeViewFlows.swift` drive it (§ plan L7).

## 15. Divergences

**Block 1205–1214, reserved by `UR`.** Taken only when a probe arm shows the difference (a provisional one the arm refutes is not taken):

| Label | Difference | Ruling | Arm |
|---|---|---|---|
| 1205 | `UIViewControllerRepresentable` is not offered | `UR-A` | none (an API fact) |
| 1206 | a MetalUI gesture or context menu on or around a representable does not see a touch UIKit gave the view | `UR-F` | UT5 |
| 1207 | a hosted view's own pan against a MetalUI scroller: the arbitration UIKit's nesting gives `UIScrollView` is approximated | `UR-F` | UT3, UT4, UT7 |
| 1208 | unused unless a hosted-view clip under a drawn sheet's corner (`UC-I`) differs | `UR-G` | IR9 |
| 1209 | `context.animate` maps SwiftUI's animation to the nearest `UIView.animate` curve | `UR-A` | IR7 |
| 1210 | in a rotation the hosted view goes to its final frame with MetalUI's pixels, not with UIKit's animation | `UR-D` | IR13, IOSNV3 |
| 1211 | spare | | |
| 1212 | a hosted view inside a MetalUI scroller receives the safe-area inset of where it is drawn | `UR-E` | IR6c |
| 1213 | the keyboard's reveal of a focused hosted view | `UR-H` | UK7 |
| 1214 | spare | | |

**Amended rows** (the same difference now on iOS too; no new label): 1135 (update frequency), 1136 (a lazy row scrolled out is
dismantled), 1137 (render effects other than translation and opacity do not touch native pixels), **1138 narrowed** (no hosting on
Linux, Windows and under SDL; iOS hosts), 1139 (`ProposedSize`; `NSViewControllerRepresentable`), 1140 (`invalidateIntrinsicContentSize`
heard through a process-wide wrap), 1141 (a clip is a rectangle with circular radii), 1142–1144 (the split), 1145 (keys while a native view
is first responder), 1146 (no native ghost for a removal transition), 1147 (no wheel or trackpad scroll chaining). Each amendment edits the
row's platform column and cites `UR-`. `docs/rules/divergence-labels.md` gets a "1205–1214 reserved by UR" line in the stage's first commit
that takes a label (the reservation itself is in this spec and the decisions file); `CLAUDE.md`'s divergence sentence names the block.

## 16. Rulings

`UR-A` the API; `UR-B` lifecycle and update on iOS; `UR-C` sizing on iOS; `UR-D` the UIKit host (views, order, frame sync, rotation,
intrinsic size); `UR-E` safe areas; `UR-F` touches (hit test, the two recognizers, the core's native session, the view's own recognizers,
MetalUI's gestures, the trackpad); `UR-G` the split on UIKit; `UR-H` focus, first responder, the keyboard's safe area, hardware keys;
`UR-I` VoiceOver and XCUITest; `UR-J` tests and cost; `UR-K` the demo. Next `UR-L`. A lane writes its ruling text in its report; the
closeout lane writes the decisions file and adds the `UR-` row to `docs/rules/decision-prefixes.md` (beside `UV-`).

## 17. Human checks (`IOSNV`, `docs/verification/human-checks.md`)

*An agent cannot: these need a real device, real fingers, a rotation on hardware, Stage Manager, VoiceOver in a real web page, or an
input method. Run on the iPad first (the user's target), then an iPhone. The demo is `METALUI_DEMO=native`.*

- **IOSNV1.** Scroll the demo page by dragging on the web view, on the map and on MetalUI rows, slowly and with flings. **Observe:** the
  page scrolls from any of them (a vertical drag on the map: whatever `UT4` measured for SwiftUI), the hosted views move with MetalUI's
  pixels with no lag or one-frame skew at 120 Hz (ProMotion), no tear at a web view's clipped edge, and momentum continues past them.
- **IOSNV2.** Tap the web page's button, the `UISwitch`, a map annotation, quickly and with a short hold. **Observe:** each reacts like the
  same control in a SwiftUI app (the 0.15 s delay inside a scroller, no flash on a flick).
- **IOSNV3.** Rotate the iPad and the iPhone with the web view showing, and resize the app in Stage Manager and Split View. **Observe:**
  the web view and MetalUI content stay together through the rotation (no gap, no stale frame, no flash), and compare with SwiftUI's
  (`IR13`): whether the snap of divergence 1210 is visible.
- **IOSNV4.** Open the popover, the sheet and the alert over the web view; long press MetalUI content over it. **Observe:** each draws above
  the page, the sheet's wash dims it, the bubble's arrow and edge are sharp at the page's edge; open and close the popover quickly ten times
  (no stale popover for a frame, `NVH15`'s check).
- **IOSNV5.** Tap the hosted `UITextField`, type, tap a MetalUI `TextField`, back. **Observe:** the keyboard stays up between them, the
  caret moves, `@FocusState`'s indicator in the demo follows; dictation and an input method (Japanese) work in the hosted field.
- **IOSNV6.** Tap into the web page's text input at the bottom of the screen. **Observe:** the layout makes room as for a MetalUI field
  (`UT-H`), the input is not under the keyboard.
- **IOSNV7.** With a hardware keyboard on the iPad: Tab from a MetalUI field into the hosted field and on into the page, through the page
  and out; ⌘K with the demo's shortcut while the page or the field has focus; ⌘A, ⌘C in the field. **Observe:** each against `UK4`–`UK6`.
- **IOSNV8.** VoiceOver on: swipe through the demo. **Observe:** the web page's heading, paragraph, button and input are read in place,
  once, between the MetalUI content before and after; the map's annotations; the hosted field takes a double tap and typing; the popover and
  the sheet are modal (the page is not read behind them); three-finger scroll pages the MetalUI scroller from inside the page.
- **IOSNV9.** The trackpad and mouse on the iPad: hover links in the page (the page's pointer effects), two-finger scroll over the page and
  over MetalUI content, right click in the page. **Observe:** the page takes its own, MetalUI takes the rest, neither both.
- **IOSNV10.** Dark mode switched with the page showing; the app to the background and back. **Observe:** no stale frame, the hosted views
  where they were.

## 18. Open questions for the user

1. **`UIViewControllerRepresentable`.** On iOS it is the common case (`SFSafariViewController`, `PHPickerViewController`,
   `UIImagePickerController`, `QLPreviewController`), far more than on macOS. Recommendation: **carry it** (divergence 1205) and do it as a
   follow-up lane on this machinery: a child view controller of the root view controller whose view is the hosted view. Or build it here
   (one more lane, after L2: `addChild`/`didMove(toParent:)`, the appearance callbacks, safe-area forwarding).
2. **Rotation.** If `IR13` shows SwiftUI animating its hosted views with the rotation, is the snap (divergence 1210) acceptable?
   Recommendation: yes; MetalUI's own pixels already snap (`UK-A` item 6), and animating only the hosted views would pull them apart.
3. **The `UIWindow` subclass for keys.** Offering a hardware key to MetalUI's shortcuts before a hosted responder needs
   `UIWindow.sendEvent` (§10.4). It changes the window class stage 1 makes. Recommendation: build it only if `UK5`/`UK6` show SwiftUI does
   this; otherwise leave keys to the hosted view as UIKit does.
4. **MetalUI gestures over a hosted view** (1206). If SwiftUI's `.onTapGesture` on a representable fires, should MetalUI build it now
   (forward the recognizers' touches into the gesture arena as presses that do not hit-test) or carry it? Recommendation: carry.
5. **Demo frameworks.** The demo links `WebKit` and `MapKit` into `Examples/iOSDemo` only. Fine, or should the page go in
   `MetalUIDemoContent` beside the macOS `NativeViewDemo.swift` (which would make that target import both on iOS)?

## 19. Left out

`UIViewControllerRepresentable` (§18 Q1); MetalUI gestures that see a hosted view's touches (§18 Q4); drag and drop between a hosted view and
MetalUI (MetalUI has no iOS drag and drop, `UK-` stage 1); a native ghost for a removal transition (1146); hosting under SDL or on
Linux/Windows (1138); `hoverEffect` on a hosted view; multiple scenes (`UK-A`); `UIHostingController`-style hosting of MetalUI inside UIKit
(the reverse direction).

## 20. Risks

- **A synced present per scroll step.** A hosted view inside a scroller moves every frame, so every scroll frame is synced:
  `waitUntilScheduled` on the main thread at 120 Hz. macOS accepted it for a resize; on iOS it is the common scroll. If `IOSNV1` shows
  dropped frames, the fallback is NV-E's toggle kept, with a synced present only on the first and last frame of a scroll and the view's
  frame applied from the display link's `targetTimestamp` (a later ruling).
- **The first-responder signals miss a case** (a custom `UIKeyInput` view that raises no keyboard: a hardware-keyboard-only editor).
  Then `@FocusState` lags until the next signal. Mitigation: the end of any touch on a hosted view asks too.
- **UIKit's layer order** if a hosted view's own layer is promoted (a `CAEAGLLayer`/`CAMetalLayer` in a game view): it stays inside its
  wrapper, so the order of §6.1 holds; tested with a `MTKView` representable.
- **The safe-area override does not propagate** (§7): the child-view-controller fallback touches the root view controller and must keep
  stage 1's safe-area tests (`WindowGeometryTests`) green.
- **iOS 27.3 vs 27.2.** Both runtimes are installed; probes and tests pass a UDID.
