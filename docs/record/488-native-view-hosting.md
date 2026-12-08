# 488 — Native view hosting, stage 1: the probe, the portable core and `NSViewRepresentable` (`NV-A`..`NV-C`, `NV-J`, `NV-K`)

Branch `feat/native-view-hosting`, from master `3b718d02`, merged up onto `9d5b51e4` (record 485, popover chaining). Design
(approved): `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md`; decisions
`docs/superpowers/2026-12-07-native-view-hosting-decisions.md`. Bismuth's browser pane (a `WKWebView`) is the first customer.
**Stage 1 of five (design §8): nothing is drawn yet.** `AppKitWindow` does not conform to `NativeViewHosting` (stage 2), so
**on AppKit a hosted element takes the non-hosting fallback**: it lays out, makes and updates its view, and attaches and paints
nothing. The recorder platform, `HeadlessPlatformWindow`, hosts honestly and every test reads it.

## Probe
`docs/probes/swiftui-nsviewrepresentable-app.swift`, a self-driving GUI app (one `NSHostingView` window per arm, closed and
released, quits by itself; no input sent to anything). Arms `R0` order, `R1` update frequency, `R2` sizing, `R3` dismantle
timing, `R4` hidden, `R11` context; two runs of the 702-line output are identical (`diff` empty), the trimmed output and the
findings are in its header. Unrun, and recorded as human check `NVH` (they need a key window, real input, a capture or
VoiceOver): `R5` clip and effects, `R6` z-order, `R7` hit-testing, `R8` focus, `R9` key equivalents, `R10` accessibility, `R12`
scroll chaining, `R13` and `R14` geometry and live resize; `R1`'s real hover is stood in for by a sibling's state change.

What the probe changed in the design (SwiftUI wins, per the brief):
1. **`NV-B` update frequency.** The design guessed "every build; with `Equatable`, skip while equal". SwiftUI updates **only
   when the value changed** (compared field-wise, `Equatable` not needed) **or an `@Environment` the representable declares
   changed**; a parent's re-render, a sibling's state and a window resize ran no update. A value SwiftUI cannot compare updates
   every parent re-render. MetalUI skips an `Equatable` value while equal, counts any other value as changed, and re-runs for
   seven environment fields (it cannot see declarations). Divergence 1135.
2. **`NV-B` dismantle order.** The design detached first. SwiftUI dismantles **with the view still in its superview and
   window**, then the view leaves; on a changed `.id` the new view is made **before** the old is dismantled. MetalUI follows.
3. **`NV-B` window close.** Closing alone dismantled nothing in SwiftUI; the hosting view's release did. MetalUI's window has no
   hosting view to outlive it, so close dismantles (as designed).
4. **`NV-B` lazy rows.** A `LazyVStack` row scrolled out fired `onDisappear` and **kept** its view; MetalUI dismantles it
   (divergence 1136, new).
5. **`NV-B` hidden.** `.hidden()` makes and updates the view and never puts it in a window; `.opacity(0)` keeps it in the
   window with the alpha on a **wrapper superview** (the view's own alpha stays 1); `.frame(width: 0)` keeps it at 0 wide. None
   dismantles. MetalUI: built-not-painted and painted-and-culled are both kept with `isVisible == false`.
6. **`NV-C` sizing**, per axis (the design guessed `GPUSurface`'s rule): no intrinsic size takes the proposal and **0 on a
   `nil` proposal** (not 10); an intrinsic size stretches to a larger proposal unless content hugging is above 260 (default
   250) and is kept under a smaller proposal unless compression resistance is below 745 (default 750); a non-`nil`
   `sizeThatFits` is the size; `invalidateIntrinsicContentSize` re-measures (stage 2 carries the window dirtying). The
   bands 261–264 and 741–744 are unmeasured and split at 263 and 743.
7. **`R0` order and `R11`.** `makeCoordinator`, `makeNSView` (no superview, no window, environment present), one
   `updateNSView`, then `sizeThatFits` (proposal, `0x0`, `infxinf`, `nilxnil`). The context's environment carries
   `colorScheme`, `isEnabled`, `layoutDirection` and `font`; `transaction.animation` is set in an update made under
   `withAnimation`; a frame change under `withAnimation` animates the frame.

## Change
- `Sources/MetalUIPlatform/NativeViewHosting.swift` (`package`): `NativeViewToken`, `NativeViewPlacement`, `NativeFocusDirection`,
  `NativeFocusEvent`, `NativeViewHosting` (the whole seam, stage 1 uses attach, detach and the placements) and a
  `hostsNativeViews` requirement defaulting to `true` (a window that says `false` is treated as one that does not conform).
- `Sources/MetalUI/NativeViewRegistry.swift`: the per-window registry, entries by `(GlobalElementID, occurrence)`, the build,
  last-build and sent-placement state, `attachNewViews`, `finishFrame` (placements only when changed, then dismantle then
  detach what the last build did not reach), `dismantleAll`; `NativeViewEnvironmentKey`.
- `Sources/MetalUI/NativeViewElement.swift`: `NativeViewDriver` (a representable's hooks type-erased), `NativeViewIntrinsics`,
  `NativeViewSizing`, `NativeViewCore` (layout, prepaint, paint), `Frame.windowRect(of:)` and `Frame.noteNativeViewPaint(id:occurrence:bounds:)`
  (method only), and the portable `package protocol PlatformViewRepresentable` over `AnyObject` views.
- `Sources/MetalUI/NSViewRepresentable.swift` (`#if canImport(MetalUIAppKit)`): `NSViewRepresentable` and
  `NSViewRepresentableContext`, class A, doc-commented, inventory family `native-view-hosting` (`closeout-inventory-check.sh`
  and `closeout-undocumented.sh` print nothing).
- `SurfaceRegistry.native` (one optional, lazily made; `rollbackBuild` and `endFrame` forward), `WindowNativeViews.swift`
  (`attachNativeViews` before `finishFrame`, `finishNativeViews` after it returned true, `dismantleNativeViews` from `noteClosed`,
  four `package` counters), `HeadlessPlatformWindow` conforms as a recorder (`HeadlessPlatformWindow+NativeViews.swift`),
  `TestWindow`'s `package` queries (`nativeViewPlacements`, `nativeViewEvents`, `attachedNativeViews`, counts).
- No stored property on `Frame`, `Hitbox`, `FocusRegistry`, `Scene`, `FrameWork`, a primitive or a retained record. A hosted
  element taints the paint and prepaint recorders and the content-memo journal with `"nativeView"`.
- Docs: decisions `NV-A`, `NV-B`, `NV-C`, `NV-J`, `NV-K` (`NV-D`..`NV-I` reserved for stages 2–5); the `NV-` row in
  `docs/rules/decision-prefixes.md`; divergence block 1135–1144 reserved, **1135, 1136, 1138 and 1139 used**
  (`docs/divergences.md`: 254 live, the "Not offered" row for `NSViewRepresentable` retired, `MV-F` item 6 amended); a sentence
  in `docs/rules/drawing.md`; human-check group `NVH`.

## Tests
`NativeViewHostingTests` (22) and `NativeViewRepresentableTests` (2, macOS), over a fake `AnyObject` view and the recorder:
lifecycle order (`R0`); the `Equatable` skip and the non-`Equatable` update (`R1`); the environment re-run and a resize that
runs none (`R1`); the transaction in the context (`R11`); dismantle on `if` removal with the view still attached, on a changed
`.id` (the new view made first) and on close (`R3`); a redo frame making and dismantling nothing; two hosted siblings sharing
one `.id`; hidden, culled and removed (`R4`); placements with a padded rect, a rounded clip with radii, an `.offset` and a
scroller (translation and viewport clip); a lazy row scrolled out; paint order against layout order (`.background`); no
placement sent for an unchanged frame; a retained ancestor (`.equatable()`); the non-hosting fallback; the sizing table and its
layout; a real `NSView` through the public protocol (hook order, the coordinator, intrinsic size and priorities).

**Cost.** Measured on a detached worktree of master `3b718d02` with the same fixture (a text, a button, a 12-row scroller in a
200 x 200 window, four warm frames, one steady frame): **35 element requests and 3549 allocations**; this branch: **35 and
3549**, equal. `aWindowWithoutNativeViewsCostsWhatItDid` pins 35 exactly and 3549 as a ceiling, and that no registry exists.
With one hosted `Equatable` view in the same window: **36 requests, 3878 allocations** under `SWIFT_DETERMINISTIC_HASHING=1`
(+1 request, +329 allocations: the driver's closures, the environment snapshot, the measure closure; a hosted view has no
master), pinned `<=` by `aFrameWithAHostedViewCostsItsPinnedAllocations`; its frame sends one placement list and the unchanged
frames after it none; `aStaticNativeViewIdlesWithNoFrame` (30 ticks, no frame, no send). No pin or ceiling moved:
`theRedoneWorkFieldsAddNothingToAnIdleFrame`, the `Hitbox` stride 736 and `RetainedRecord` 248 are in the full run.

## Mutations
Each applied alone to the source (or in a batch of disjoint ones, read per test), the filtered `NativeViewHostingTests` and
`NativeViewRepresentableTests` run under `SWIFT_DETERMINISTIC_HASHING=1`, then reverted:
- `isUpToDate` answering `false` reddens `anEquatableRepresentableIsUpdatedOnlyWhenItsValueChanges`,
  `anEnvironmentChangeRunsAnUpdateAndAResizeDoesNot` and `anAbandonedRedoFrameMakesAndDismantlesNothing`.
- The environment key dropped from the skip test reddens `anEnvironmentChangeRunsAnUpdateAndAResizeDoesNot`.
- Detaching before dismantling reddens `aViewRemovedByAnIfIsDismantledWhileStillAttachedThenDetached` and
  `aChangedIdMakesTheNewViewBeforeDismantlingTheOld`.
- Removal skipped in `finishFrame` reddens those two and `aLazyRowScrolledOutIsDismantledAndRemadeOnReturn`.
- `noteClosed` not dismantling reddens `closingTheWindowDismantlesEveryHostedView`.
- The occurrence fixed at 0 reddens `twoHostedViewsSharingAnIdAreTwoViews`.
- Every placement `isVisible` reddens `hiddenAndCulledViewsAreKeptAndNotShownWhileARemovedOneIsDismantled` and
  `aScrollerMovesThePlacementAndClipsIt`.
- `activeOffset` left out of the placement reddens `aScrollerMovesThePlacementAndClipsIt`; the flattening map skipped reddens
  `aPlacementIsTheLaidOutRectWithItsClipAndRadii`.
- The host check ignoring `hostsNativeViews` reddens `aWindowThatCannotHostLaysTheElementOutAndShowsNothing`.
- The hugging threshold at 5000 reddens `theSizingRuleIsSwiftUIs`, `aHostedViewIsSizedByItsAnswerThenItsIntrinsicSize` and
  `anNSViewIsSizedByItsIntrinsicSizeAndPriorities`; `noIntrinsicMetric` read as a size of -1 reddens the last alone.
- Placements listed in layout order reddens `placementsAreInPaintOrder`; the changed-list guard removed reddens
  `anUnchangedFrameSendsNoPlacementAndAMovedViewSendsOne`.
- `rollbackBuild` dropping the entries reddens `anAbandonedRedoFrameMakesAndDismantlesNothing`.
- `Transaction()` passed to the hooks reddens `anUpdateInsideWithAnimationSeesTheAnimation`.
- The taints removed (layout, paint) reddens `aRetainedAncestorDoesNotReplayAHostedViewAway`.
- A registry made eagerly (`var native = NativeViewRegistry()`) reddens `aWindowWithoutNativeViewsCostsWhatItDid`; one array in
  `noteNativeViewPaint` reddens `aFrameWithAHostedViewCostsItsPinnedAllocations`; `setNeedsRedraw()` after the finish reddens
  `aStaticNativeViewIdlesWithNoFrame`.
- A fresh coordinator in `makeNSView`'s context reddens `anNSViewRepresentableRunsItsHooksInOrderWithAContext`.

## Carried (stages 2–5)
`AppKitWindow` conforming (`HostedViewsContainer`, `HostedViewClip`, the hit test, cursor suppression) and the frame sync
(`NV-E`..`NV-G`); the z-order split and overlay layer (`NV-D`); focus and keys (`NV-H`); accessibility (`NV-I`); the demo
(`METALUI_NATIVE_VIEW_DEMO=1`) and `docs/api-overview.md`; probe arms `R5`..`R10`, `R12`..`R14` (human check `NVH`); dirtying
the window when a view's intrinsic size changes; divergence labels 1137 and 1140–1144.
