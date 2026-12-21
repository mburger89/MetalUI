# iOS stage 5: native view hosting (`UIViewRepresentable`) — decisions

Rulings for hosting a `UIView` in a MetalUI app on iPhone and iPad, designed in
[`specs/2026-12-20-ios-stage5-native-views.md`](specs/2026-12-20-ios-stage5-native-views.md) (plan
[`plans/2026-12-20-ios-stage5-native-views.md`](plans/2026-12-20-ios-stage5-native-views.md), record
[`../record/524-ios-stage5-native-views.md`](../record/524-ios-stage5-native-views.md)). This stage ports the macOS rulings
`NV-A`..`NV-K` ([`2026-12-07-native-view-hosting-decisions.md`](2026-12-07-native-view-hosting-decisions.md)) to UIKit; stage 1's
rulings are `UK-` ([`2026-12-05-ios-backend-decisions.md`](2026-12-05-ios-backend-decisions.md)), stage 2's `UT-`, stage 3's `UC-`,
stage 4's `UV-`.

Prefix **`UR-`**, lettered. **Next unused: `UR-M`.** (`UR-A`..`UR-L` are below, in order; this line moves in the commit that appends a
ruling; read the last `## UR-` heading.) Divergence labels 1205 to 1214 are the block reserved by `UR`: 1205, 1206 and 1209 to 1213 are
used, 1207, 1208 and 1214 are unused (`docs/rules/divergence-labels.md`). The record was written as "521 (provisional)" until the merge of
master into `mobile` renumbered the iOS records 506 to 509 to 520 to 523; it is **524**.

**Classes:** A matches SwiftUI on iOS, M is MetalUI's own mechanism with no SwiftUI counterpart, D differs (a divergence row).

**Probes** (SwiftUI and UIKit measured on iOS 27.3 on an iPhone 17e and an iPad (A16) simulator, 2026-12-20, two identical runs per device,
Xcode 27.3, Swift 6.4): `docs/probes/swiftui-ios-uiviewrepresentable.swift` (arms `IR0`..`IR13`, headless, `docs/probes/ios/run-probe.sh`)
and the XCUITest probes `docs/probes/ios/ui/p13-representable-touch` (`UT1`..`UT7`), `p14-representable-focus` (`UK1`..`UK7`) and
`p15-representable-ax` (`UA1`..`UA3`), run by `docs/probes/ios/run-ui-probe.sh`. Where the spec and a probe disagree, **the probe is the
authority** and the item says so. The spec's §2 scratch arms (`Q1`..`Q6`) were measured on the iPhone Air, iOS 27.2.

---

## UR-A — the API

**Class A, with divergences 1205 and 1209.** Probe `IR0`, `IR7`; spec §4.

**Decision.**

1. `UIViewRepresentable` and `UIViewRepresentableContext` (`coordinator`, `environment`, `transaction`, and
   `animate(changes:completion:)`) are public under `#if canImport(MetalUIUIKit)`, in the shape of `NSViewRepresentable`:
   `makeUIView(context:)`, `updateUIView(_:context:)`, `dismantleUIView(_:coordinator:)`, `makeCoordinator()` (defaulted where
   `Coordinator == Void`) and `sizeThatFits(_:uiView:context:)` over MetalUI's `ProposedSize`. It does not exist on macOS, Linux or
   Windows, as SwiftUI's is `@available(macOS, unavailable)`. It forwards to the portable `NativeViewCore` through a `NativeViewDriver`.
2. The context's environment carries `colorScheme`, `isEnabled`, `layoutDirection` and `dynamicTypeSize` in make and in update, and each
   change updates the view once (`IR7a`).
3. `animate(changes:completion:)` with no animation in the transaction runs `changes` then `completion` at once. With one it runs
   `changes` inside `UIView.animate` with the animation's duration and the nearest UIKit curve (`linear`, the three eases, a spring with
   damping `min(zeta, 1)`, anything else ease-in-out). `IR7b` measured that SwiftUI puts **no `CAAnimation`** on the view or its wrapper
   and interpolates with the transaction's own `Animation`, so the curve is the nearest UIKit one: **divergence 1209**.
4. `UIViewControllerRepresentable` is not offered: **divergence 1205**, carried as a follow-up on this machinery.

**Evidence.** `aUIViewIsMadeThenUpdatedOnceAndMeasuredAfter`, `theContextCarriesTheEnvironmentAndTheTransaction`,
`animateWithoutAnAnimationRunsTheChangesAtOnce`, `animateMapsAnEaseInOutToTheUIKitCurve`, `animateWithAnAnimationCompletesLater`
(`UIViewRepresentableTests`). Inventory family `native-view-hosting-ios`.

**Amends** `NV-A`, divergence 1139 (platform column).

## UR-B — lifecycle and update frequency on iOS

**Class A, 1135 and 1136 amended.** Probe `IR0`, `IR1`, `IR3`, `IR4`.

**Decision.** `NV-B` and `NV-C` hold on iOS. Measured: the view is made with no superview and no window, moved into SwiftUI's
platform host, updated once before it is in a window, and a replaced branch or a changed `.id` makes and updates the new view **then**
dismantles the old one with its superview and window. `.hidden()` makes and updates the view and never puts it in a window;
`.opacity(0)` leaves it in the window with the alpha on the wrapper. A `LazyVStack` row scrolled out is **not** dismantled and not made
again (`IR3`, divergence 1136 on iOS too). **`IR1` differs from the spec's reading:** SwiftUI compares a representable's stored fields
whether or not it is `Equatable`, so a plain value updates its view once on its own field's change and never on a parent re-render, a
sibling or a resize; a class field holding the same instance is skipped, a new instance each build updates on every build and a closure
field is ignored. MetalUI keeps `NV-B`'s rule (an `Equatable` representable is skipped while equal, anything else updates on every
build that reaches it): divergence 1135 is amended to say what iOS does.

**Evidence.** `anEquatableRepresentableSkipsAnUpdateWhileEqual`, `aNonEquatableOneUpdatesOnEveryBuild`, `aRemovedRepresentableIsDismantledOnce`,
`aChangedIDMakesTheNewViewBeforeDismantlingTheOld`, `aDetachedViewLeavesTheWindowAfterItsDismantle`.

## UR-C — sizing on iOS

**Class A.** Probe `IR2`, `IR4`; spec §5 (`UR-C` text).

**Decision.**

1. `NativeViewSizing` takes platform thresholds. macOS keeps 263 and 743; **iOS uses hugging 750 and compression 748.** A content-hugging
   priority below 750 fills the proposal (1, 249, 250, 251, 260, 265, 300, 500 and 749 measured); 750 and above keeps the intrinsic
   size (a `UISwitch` and a `UIActivityIndicatorView` are 750 by default). A compression resistance of 750 holds the intrinsic size
   under a smaller proposal, 745 and below shrinks to it; **746 to 749 is unmeasured and 748 splits that band.**
2. `.fixedSize()` gives the intrinsic size (0 by 0 with none), and `.frame(width: 0)` leaves a 750-compression view at its intrinsic
   width, overflowing (`IR4`).
3. **The alignment rect** (found on the demo page): a hosted view's laid-out rect is its alignment rect (`intrinsicContentSize` is
   one), so the host gives the view `frame(forAlignmentRect:)` of it. A `UISwitch` answers 49 wide, draws 51, and was clipped 1 point
   each side by the wrapper before.

**Evidence.** `theIntrinsicSizeAndPrioritiesLayItOut`, `aSwitchBesideAFieldKeepsItsIntrinsicWidth` (`UIViewRepresentableTests`),
`aViewsAlignmentInsetsAreOutsideItsLaidOutFrame` (`UIKitNativeViewHostingTests`). Commit `cd3544579`.

**Amends** `NV-C`.

## UR-D — the UIKit host

**Class M, divergence 1210; 1137, 1138, 1140 and 1141 amended.** Probe `IR5`, `IR13`; spec §6.

**Decision.**

1. `UIKitHostedViewsContainer` (made by the first hosted view, a subview of the host view, no accessibility, no background) holds one
   `UIKitHostedViewClip` per view; the user's view is the clip's only subview. The clip is the clip rectangle in force, snapped to the
   device pixel grid; equal radii are `layer.cornerRadius` with a `.circular` curve (SwiftUI's is `continuous`, probe `IR5`: divergence
   1141 amended), unequal radii a shape mask built once; **the opacity is the clip's `alpha`** and the view's own `alpha`, `transform`
   and `clipsToBounds` are never touched; a hidden or culled placement is a hidden clip. An unchanged placement touches nothing.
2. Order, bottom to top: the surface's `CAMetalLayer`, the container, the overlay view (`UR-G`), the keyboard probe and the menu anchor,
   the text input view.
3. **Frame sync.** `UIKitLayerSurface` is a `TransactionPresentingSurface`: a frame that moved a hosted view presents with the
   transaction (`NV-E`'s rule), and placements are applied after `finishFrame` inside `CATransaction` with actions off **and
   `UIView.performWithoutAnimation`**, so an enclosing UIKit animation block does not move a view on its own. A resize draws the hosted
   frame before it returns (`onResize` to `drawNativeResizeFrame`), bypassing back-pressure.
4. **Rotation, Stage Manager, Split View.** MetalUI's pixels are drawn at the final size at once, so the hosted views go to their final
   frames at once. SwiftUI's iPhone animates the wrapper's `position` over 0.3 s (`IR13`; the iPad refused `requestGeometryUpdate`, so it
   is unmeasured). Animating the views alone would split them from MetalUI's pixels: **divergence 1210**, human check `IOSNV3`.
5. **`invalidateIntrinsicContentSize`** is heard through a process-wide wrap of `UIView.invalidateIntrinsicContentSize`, made by the first
   hosted view (1140 amended). **A window that hosts nothing** installs nothing: no container, recognizer, observer or wrap
   (`aUIKitWindowWithNoHostedViewInstallsNothing`).
6. The window's one stored property is `UIKitNativeViewState`; every field is `nil` until the first view is attached.
7. iOS hosts: divergence 1138 is narrowed (no hosting on Linux, Windows and under SDL).

**Evidence.** `theContainerIsMadeByTheFirstHostedViewAboveTheMetalLayer`, `aRoundedClipIsTheWrappersCornerRadiusAndTheOpacityIsOnTheWrapper`,
`unequalRadiiAreAShapeMaskBuiltOnce`, `hiddenAndCulledViewsAreHiddenWrappers`, `framesSnapToTheDevicePixelGrid`,
`aFrameIsPresentedWithTheTransactionOnlyWhenItMovedAHostedView`, `aResizeDrawsTheHostedFrameBeforeReturning`,
`invalidatingTheIntrinsicSizeMeasuresItAgain`, `aPlainUIViewReportsNoIntrinsicInvalidationOnItsOwn`,
`placementsAppliedInsideAnAnimationBlockDoNotAnimate` (`UIKitNativeViewHostingTests`), `aStaticHostedViewIdlesOnUIKit`,
`aFrameThatMovesNoHostedViewPresentsAsync`, `aScrollStepThatMovesAHostedViewIsSynced` (`NativeViewCostTests`).

**Amends** `NV-E`..`NV-G`, `UK-A` item 6 (the resize draw).

## UR-E — the safe area in a scroller

**Class A on the value, divergence 1212.** Probe `IR6` (`IR6c`), `Q3a`, `Q3b`; spec §7.

**Decision.** SwiftUI leaves a hosted view's safe area to UIKit's propagation: zero inside the safe area, the window's insets under
`.ignoresSafeArea()` (`Q3b`), and **zero inside a `ScrollView` at every offset, also where the view passes under the status bar**
(`IR6c`: offsets 0, 40 and 120, the view at y -73 on the phone). MetalUI's wrappers are plain views of the host view, so outside a
scroller UIKit's propagation is **untouched**. Inside a MetalUI scroller `UIKitHostedViewClip` overrides `safeAreaInsets` to zero and
turns `insetsLayoutMarginsFromSafeArea` off; whether a scroller encloses the view is asked of the window (`isNativeViewInsideScroller`,
answered from the element's hitbox in the last frame) **when the placement changes**. The override reached UIKit's propagation, so the
spec's child-view-controller fallback is not built. Divergence 1212 records that decision point.

**Evidence.** `aViewInAMetalUIScrollerSeesNoSafeAreaAndOneOutsideDoes` (mutation: the clip answering `super.safeAreaInsets`),
`aHostedScrollViewGetsUIKitsSafeArea`.

## UR-F — touches

**Class A where measured, divergence 1206 (carried); 1147 amended.** Probe `UT1`..`UT7`; spec §8.

**Decision.**

1. **Who gets a touch.** The container's `hitTest` answers a view only where MetalUI's order gives it the topmost opaque hitbox; else
   `nil`, and the touch is MetalUI's (a button over the view takes its taps, `allowsHitTesting(false)` content leaves the view its
   touches, `UT6`). MetalUI's 44-point expansion never reaches into a hosted view.
2. **Native touch sessions come through two container recognizers and never take the `InputEvent.touch` route.** The portable core
   (`NativeTouchHosting`, `NativeTouchVerdict`, `Window.handleNativeTouch`) marks a `TouchSession` native, which **never delivers a
   press**, opens no long-press menu, catches no coasting text and does stop a coasting scroller.
3. **The delay.** Touches are held back **0.15 s inside a MetalUI scroller and not at all outside one** (`UT1`: 0.151 to 0.155 s inside,
   0.001 to 0.006 s outside; a quick tap reaches the view at its release): `UIKitNativeTouchDelayRecognizer` fails at once when no
   scroller encloses the view.
4. **The drag.** A drag past the 10-point slop belongs to MetalUI's scroller unless the hosted view keeps it
   (`UIKitNativeTouchScrollRecognizer`). It keeps it when it is a `UIScrollView` with room to scroll along the drag (`UT3`), a view with
   its own enabled pan (`UT4`: a map wins both axes), or a **control along its axis**: a switch or segmented control horizontally, a
   slider from its thumb in any direction (`UT7`: a vertical drag that starts on a `UISwitch` scrolls the page, so a `UIControl` is not
   kept whole, as the spec had it). **The nearest `UIControl` or `UIScrollView` judges the drag, not the touched view's internal pans**
   (a `UISwitch`'s internals and a web view's content view carry pans that kept every drag in the first version). A vertical drag from a
   slider was not measured in SwiftUI (human check `IOSNV2`).
5. **Failure requirements, measured with real touches** (`NativeViewFlows`, iOS 27.3): UIKit failed both container recognizers 13 ms
   after touch-down because a recognizer on a view below fails one above it (a `UISwitch`'s zero-duration long press, a `WKWebView`'s
   two pans). Our recognizers' `canBePrevented(by:)` is **false** for recognizers inside a hosted view, and **every recognizer inside a
   hosted view waits for our scroll recognizer**, so a switch's long press cannot begin and toggle it before the core decides.
6. **The trackpad.** The host view's two-finger scroll declines over a hosted view (`gestureRecognizer(_:shouldReceive:)`), so the hosted
   view's own scroll view takes it and the two never both move: divergence 1147 amended to iOS.
7. **SwiftUI gestures on the representable** (`UT5`: SwiftUI's `.onTapGesture` fires on a plain `UIView`, `.contextMenu` opens on a 1.2 s
   press) **do not run from hosted touches** here: **divergence 1206**, carried (spec §18 Q4).
8. No recognizer exists before the first hosted view (`noRecognizerIsInstalledBeforeTheFirstHostedView`).

**Evidence (UIKit).** `aTouchOnAViewOutsideAScrollerFailsTheDelayAtOnce`, `aTouchOnAViewInAScrollerIsDelayedThenDelivered`,
`aTheDelayAndTheSlopAreTheCores`, `aDragPastTheSlopBeginsTheScrollRecognizerAndScrollsMetalUI`,
`aControlsInternalPanDoesNotKeepADragAcrossItsAxis`, `everyRecognizerInsideAHostedViewWaitsForTheScrollRecognizer`,
`aScrollViewsContentViewPanDoesNotKeepADragTheScrollViewCannotScroll`, `noRecognizerInsideAHostedViewPreventsOurs`,
`aHostedScrollViewKeepsADragItCanScrollAndHandsOnTheRest`, `aViewWithItsOwnPanKeepsTheDrag`,
`aTrackpadScrollOverAHostedViewMovesNoMetalUIScroller`, `aTouchTheHostedViewHasReachesNoMetalUIPress`. **Evidence (root,
headless).** `NativeViewTouchTests`: `aTouchOnAViewWithNoScrollerIsReleasedAtOnce`, `aTouchOnAViewInAScrollerIsHeldThenReleasedWhenItCannotScroll`,
`aDragPastTheSlopOnAViewInAScrollerScrollsIt`, `aNativeTouchNeverDeliversAPress`, `aTouchOnACoastingScrollerStopsItAndIsTheViews`,
`theScrollerIsFoundThroughTheToken`, `aPlainTouchIsUnchanged`. **Flows** (real touches, both devices): `testTapOnTheSwitchTogglesIt`,
`testHorizontalDragOnTheSwitchMovesItAndNotThePage`, `testVerticalDragFromTheSwitchScrollsThePage`, `testDragOnTheWebViewScrollsThePage`,
`testDragOnAWebViewWithRoomScrollsItsContentAndNotThePage`, `testDragOnTheSliderThumbMovesTheSliderAndNotThePage`,
`testDragOnAnInnerScrollViewAtItsEndScrollsThePage`, `testTapOnTheWebButtonReachesThePage`.

**Amends** `NV-G`, `UK-D` (a native touch is not an `InputEvent.touch`), divergence 1147.

## UR-G — the split on UIKit

**Class M; 1142 to 1144 amended.** Probe `IR9`; spec §9.

**Decision.** The cut, the scan, the renderer's two-drawable frame and the toggle rule are portable and unchanged (`NV-D`). UIKit adds
`UIKitOverlayMetalView`, made by the first split frame and not before, above the container and below the text input view, with a second
`CAMetalLayer` as a **sublayer** (a `UIView`'s own layer cannot be replaced), no touch (`hitTest` is `nil`), no accessibility element;
shown and hidden in the same transaction as the placements, resized with the host in `syncSurfaceGeometry`, and released after 1 s idle
(`BB-U`). `IR9` found SwiftUI composing every layer normally over a hosted view (a `ZStack` sibling, an overlay, a popover, a sheet, an
alert), so 1142 to 1144 hold on iOS with no new label; the compact sheet, the iPad popover bubble and the drawn context menu are
MetalUI content and split like any other. **A popover whose anchor is outside the hosted view** still cuts at the hosted view (the lane's
`b1f730230`).

**Evidence.** `noOverlayIsMadeWhileNothingPaintsOverTheView`, `aPopoverOverTheViewMakesTheOverlayAboveTheContainerAndBelowTheTextView`,
`aSplitFrameDrawsTwoDrawablesAndShowsTheOverlay`, `closingThePopoverHidesTheOverlayInTheSameFrameAndTheOverlayIsReleasedAfterASecond`,
`theOverlayResizesWithTheWindow`, `theOverlayTakesNoTouchAndIsNoAccessibilityElement`, `aHostedViewWithNothingOverItDrawsOneDrawableAFrame`;
flow `testPopoverOverTheWebView`.

## UR-H — focus, first responder and hardware keys

**Class A (`UK1`..`UK7`), divergence 1213; 1145 amended.** Probe `UK1`..`UK7`; spec §10.

**Decision.**

1. **Native to MetalUI.** A hosted `UITextField` joins `@FocusState` both ways (`UK1`, `UK2`). iOS has no public first responder, so it is
   found through **`UIApplication.sendAction(_:to: nil, …)`** with a selector a `UIResponder` extension implements, asked only on a
   signal (text begin and end editing, the keyboard's will show and hide, the end of a touch, after a focus call), **with a subtree walk
   as the fallback.** A responder inside a hosted subtree is `entered`, one that is not, while a hosted view held it, is `left` with the
   direction of a hardware Tab or `direct`. Nothing observes before the first hosted view.
2. **MetalUI to native.** A hosted element is focusable when a view of its subtree can become first responder (asked at make and update).
   `focusNativeView` makes the first (forward) or last (backward) such view first responder. **Moving focus to a MetalUI field resigns the
   hosted one without the keyboard hiding** (`UK3`: no `willHide` between a hosted and a SwiftUI field).
3. **Tab.** While a hosted responder is active **only Tab and Shift-Tab belong to the host view** (`UK4`: the field passes Tab on); every
   other press is untouched, so no key is handled twice.
4. **Before the view.** `MetalUIUIWindow.sendEvent` (a `UIWindow` subclass `UIKitSceneDelegate` makes, spec §18 Q3 answered yes by `UK5` and
   `UK6`) offers a ⌘ or ⌃ chord to `Button` shortcuts and commands first **except ⌘A, ⌘C, ⌘X, ⌘V, ⌘Z and ⇧⌘Z when the responder
   `canPerformAction` them** (`UK5`: SwiftUI's ⌘K shortcut ran, a ⌘A shortcut did not, the field's select-all did), and a plain key to an
   ancestor's `onKeyPress` first (`UK6`: `.handled` keeps it out of the field). **Tab is not offered, and a responder with marked text
   gets every key.**
5. **A hardware key event is recognised by class (`UIPressesEvent`), not by `event.type`:** on iOS 27.3 it is a `UIPhysicalKeyboardEvent`
   whose `type` has the private raw value 4, so the first version never saw a key. A key that is `.stationary` (the ⌘ of ⌘K) does not
   decide swallowing.
6. **The keyboard's safe area** is made by the first view whose subtree can take a responder, whoever raises the keyboard, so the root's
   bottom line follows it. `UT-H` holds while a hosted field has the keyboard: a page scroller's last row scrolls above it. **Divergence
   1213:** SwiftUI's `ScrollView` scrolls a hosted field exactly to the keyboard's top (`UK7`, no gap); the reveal keeps stage 2's 112
   points. Divergence 1145 is amended to say what iOS offers.

**Evidence.** `becomingFirstResponderFocusesTheElement`, `aFocusStateWriteMakesTheFieldFirstResponder`,
`focusingAMetalUIFieldResignsTheHostedOneWithoutHidingTheKeyboard`, `aViewWithNoResponderIsNoTabStop`,
`tabFromTheHostedFieldMovesToTheNextElement`, `nonTabKeysFromAHostedResponderAreNotHandledTwice`,
`theKeyboardTrackerIsMadeByTheFirstResponderView`, `reportsOnlyFireOnAChange`, `aCommandShortcutRunsBeforeTheHostedResponder`,
`aHostedEditingChordStaysTheFields`, `aComposingResponderGetsEveryKey`, `anAncestorsOnKeyPressSeesPlainKeysBeforeTheField`,
`aWindowWithNoHostedResponderTakesTheFastPath`, `aHardwareKeyEventIsRecognisedByItsClassNotItsType` (`UIKitNativeFocusTests`),
`aScrollersLastRowCanScrollAboveTheKeyboard` (root, `KeyboardSafeAreaTests`); flows `testTapIntoTheHostedFieldAndType`,
`testHostedFieldToMetalUIFieldKeepsTheKeyboard`, `testCommandKFiresTheShortcutWhileTheHostedFieldIsFocused`,
`testCommandASelectsTheFieldTextAndFiresNoButton`.

**Amends** `NV-H`, divergence 1145.

## UR-I — VoiceOver and XCUITest

**Class A (`UA1`..`UA3`), divergence 1211.** Probe `UA1`..`UA3`; spec §11.

**Decision.** `TouchAccessibilityMap` gives a node of `AccessibilityTree.nativeViews` an element-position item (no traits, no children of
its own), pure and tested on macOS. The bridge answers, for such an item whose clip is shown and in a window, **the hosted `UIView`
itself** (so a `UIButton` is one element, a `WKWebView` is entered as a container, an `MKMapView` offers its annotations, `UA3`: an
element container's children are the representable's children in place), else the plain group element for a hidden or detached view. A
label on the representable is set on the view (`UA2a`), an identifier lands on it (`UA2c`), the hit test answers the view's element, and
`automationElements` includes the view so XCUITest taps and types into it. Nothing native is read before activation (`UV-A`). **`UA2b`:**
`.accessibilityHidden(true)` does **not** remove the `UIButton` from XCUITest's tree in SwiftUI (VoiceOver itself unmeasured, human check
`IOSNV8`); MetalUI removes the node and the view: **divergence 1211**.

**Evidence.** `aHostedButtonIsVendedInPlaceOfItsNode`, `aWebLikeContainerIsVendedAsTheViewItself`,
`aHiddenOrDetachedHostedViewIsItsGroupElement`, `theLabelOnTheRepresentableReachesTheView`, `theHitTestAnswersTheViewsElement`,
`nothingNativeIsVendedBeforeActivation`, `automationElementsIncludeTheHostedView` (`UIKitNativeAccessibilityTests`),
`TouchAccessibilityMapTests`, root `aLabelOnTheRepresentableReachesTheViewAndHiddenRemovesIt`; flow `testVoiceOverFindsTheHostedViews`.

**Amends** `NV-I`, `UV-B`.

## UR-J — tests and cost

**Class M.** Spec §13.

**Decision.** A window with no hosted view costs what it did, and **no pin or ceiling was raised.**

- The desktop pins (`aWindowWithoutNativeViewsCostsWhatItDid`, the hosted and split frame pins, `aDesktopWindowCostsWhatItDidWithTouchRouting`,
  `theRedoneWorkFieldsAddNothingToAnIdleFrame`, the `Hitbox` stride 736, `RetainedRecord` 248) hold exactly.
- **Touch core** (root, `aTouchWindowWithNoHostedViewCostsWhatItDid`, measured on the base before the lane's first change): a tap 45
  element requests and 4063 allocations, a drag 45 and 13784.
- **The UIKit window with no hosted view** (`aUIKitWindowWithNoHostedViewCostsWhatItDid`) is pinned as its **excess over a
  `HeadlessPlatform` control** run in the same process: an absolute allocation count on the simulator moves with the session (the same
  base read 2132, 2128 and 1926 idle), the excess does not. Idle at most 188, a tap at most 380, 46 element requests: the base's own
  maximum over 40 readings (400 idle and 1000 tap samples). The test target gains `MetalUITesting` as a dependency.
- **One hosted `UIView` frame** (`aHostedFrameCostsItsPinnedAllocationsOnUIKit`): 48 element requests and at most 2236 allocations; a
  mutation of the hosted frame reddens it.
- `aUIKitWindowWithNoHostedViewInstallsNothing`: no container, recognizer, observer or wrap after frames, a tap and a key.

## UR-K — the demo and the flows

**Class M.** Spec §14.

**Decision.** `METALUI_DEMO=native` opens `Examples/iOSDemo/Sources/iOSDemo/NativeViewsDemo.swift`: a MetalUI `ScrollView` over a
`WKWebView` (an inline page, no network) that fits its view, a second web view taller than its view, an `MKMapView`, a `UITextField`
between two MetalUI `TextField`s with `.focused`, a `UISwitch`, a `UISlider`, an inner `UIScrollView`, a ⌘K shortcut button and MetalUI
rows, with a popover, a sheet and an alert over the page and 320 points of room below the last row (the keyboard flow scrolls the
fields above the keyboard). The app target imports `WebKit` and `MapKit`; `MetalUIDemoContent` is unchanged (spec §18 Q5). 16 XCUITest
flows in `Examples/iOSDemo/UITests/Flows/NativeViewFlows.swift` drive it with real touches and keys (15 run; `testVoiceOverFindsTheHostedViews`
is skipped by design, VoiceOver being driven by the host-side harness).

## UR-L — no hosted view before the application exists

**Class M; amends `UK-A`.** Spec §6 (a stage 1 defect found by the flows).

**Decision.** `App.openWindow` draws the first frame inside `main`, before `UIApplicationMain`. Every recognizer that frame made (the
container's two, a hosted scroll view's pan, a web view's) was created while UIKit had no application, **never joined UIKit's gesture
environment**, and the first touch on a hosted view threw `NSInternalInconsistencyException` ("sourceNode" or "targetNode" in
`UIGestureEnvironmentUpdate`, or `_delayTouchesForEvent:inPhase:` inserting nil). Measured with lldb (the recognizers had no
`_gestureEnvironment`) and by a plain UIKit app that could not reproduce it once the application existed. So
**`UIKitLayerSurface.nextFrame` declines every frame until a `UIApplication` exists** (`beginFrame` answers nil, the window stays dirty
and the display link draws the first frame once the run loop runs): no hosted view is made before then. Measured after the fix: every one
of 132 recognizers (host view, container, the `WKWebView` subtree) has a gesture environment.

**This was a stage 1 defect.** The host view's own recognizers (iPad pointer hover, trackpad scroll, pinch) are made in its `init`, which
must run before `UIApplicationMain`, and were **never registered**, so they never fired; the host view re-adds them in
`didMoveToWindow`. `UK-G` (the iPad trackpad, mouse and keyboard) and `UK-F` (the pinch) are amended: pointer hover, trackpad scroll and
pinch recognise only from this fix on. Human check `IOSNV9` (pointer hover and trackpad scroll on a real iPad).

**Evidence.** `noHostedViewIsMadeBeforeTheApplicationExists` (`UIKitPlatform.testingApplicationExists` stands in for the process: the
tests run under a bare `xctest`; removing the gate reddens it), `noRecognizerIsInstalledBeforeTheFirstHostedView`, the flows' tap flows.
Commit `962cef1ad` (the root fix; the first attempt, `19daa60fc`, re-added the recognizers deep and is superseded).

---

## Carried

- **`UIViewControllerRepresentable`** (1205): a child view controller of the root whose view is the hosted view.
- **MetalUI gestures that see a hosted view's touches** (1206): run the gesture arena from the recognizers' touches.
- **A vertical drag from a `UISlider`'s thumb** in SwiftUI (`UT7` measured the horizontal one), 746 to 749 of the compression band, the
  iPad's rotation (`IR13`), `IR7a`'s `.disabled(true)` leaving a hosted view's `isUserInteractionEnabled` on in SwiftUI (what MetalUI does is not pinned), VoiceOver itself in a hosted view.
- **A synced present per scroll step** (spec §20 risk 1): every frame that moves a hosted view presents with the transaction; the fallback
  is the toggle with a synced present only at the first and last frame of a scroll, if `IOSNV1` shows dropped frames on a ProMotion iPad.
- **A custom `UIKeyInput` view with a hardware keyboard only** raises no keyboard: `@FocusState` lags until the next signal (the end of
  any touch on a hosted view asks too).
