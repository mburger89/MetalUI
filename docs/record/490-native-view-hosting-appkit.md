# 490 — Native view hosting, stage 2: the AppKit host, clip, input and frame sync (`NV-E`, `NV-F`, `NV-G`)

Branch `feat/native-view-hosting-2`, stacked on stage 1 (`feat/native-view-hosting`, record 488, head `fe1e4648`, PR #505).
Design: `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md` §4.2, §4.3, §4.5, §8 stage 2; decisions
`docs/superpowers/2026-12-07-native-view-hosting-decisions.md`. **Stage 2 of five: a hosted `NSView` is now shown by AppKit**,
clipped, hit tested, and presented in step with MetalUI's pixels. Content MetalUI paints *over* a hosted view (a popover, a
sheet, a ZStack sibling) still draws **under** it: the overlay layer is stage 3 (`NV-D`). Its clicks are routed correctly now.

## Probe
None new: stage 2 is MetalUI-only API (class M). SwiftUI's side (`R5` clip chain, `R6` z-order, `R7` hit testing, `R13`/`R14`
geometry and live resize) is still the human checks `NVH1`, `NVH3`, `NVH8`; the new checks for this stage are `NVH11` (live
resize), `NVH12` (split drag) and `NVH13` (cursor). One AppKit measurement was made for the carried item (below).

## Carried from stage 1: `invalidateIntrinsicContentSize` (measured, three candidates)
SwiftUI re-measures when the view invalidates (probe `R2`). On AppKit (scratch probes in this session's scratchpad): a plain
`NSView` (`translatesAutoresizingMaskIntoConstraints == true`) reports **nothing** to its superview or window; with
`translates... = false` and no size constraints the engine reports (the wrapper lays out) **but resizes the view itself**,
overriding MetalUI's frame; with the frame pinned by 999-priority constraints it reports **nothing again** (the pins beat the
intrinsic size, so the solution does not change). So no wrapper override or KVO can hear it, and pins defeat the one signal. The
hook is the method itself: `IntrinsicSizeInvalidation` wraps `NSView.invalidateIntrinsicContentSize`'s implementation once per
process, when the first view is hosted, calling the original and then a handler for a view in an identity table (removed when
the view leaves); `Window` dirties itself unless a frame is being built. Cost: nothing for an app that hosts nothing; one
dictionary lookup per invalidation of any view for an app that does. Divergence 1140 (a subclass overriding without `super`).

## Change
- `Sources/MetalUIAppKit/AppKitNativeViews.swift` (new): `HostedViewClip` (wrapper: clip rect snapped to the backing grid and
  intersected with the view's frame when no corner is rounded, `masksToBounds`, `cornerRadius` or a `CAShapeLayer` mask, `alphaValue`),
  `HostedViewsContainer` (lazy, flipped, AX-ignored with `accessibilityChildren() == []`, `hitTest` through `nativeHitTest`, in-place
  `sortSubviews` when paint order changed), `IntrinsicSizeInvalidation`, and `extension AppKitWindow: NativeViewHosting`
  (attach, detach, `prepareNativeFrame`, `applyNativePlacements` in a `CATransaction` with actions off, `pointerIsOverNativeView`).
- `AppKitPlatform.swift`: four stored properties on `AppKitWindow` (the container, the hit test, focus and intrinsic callbacks) and a
  test seam for the pointer location; `MetalHostView.cursorUpdate` and `setPointerStyle` skip MetalUI's cursor over a hosted view.
- `MetalLayerSurface` conforms to the new `package` `TransactionPresentingSurface` (`presentsWithTransaction`, `presentScheduled`);
  `MetalWindowRenderer.pendingSynced` selects commit, `waitUntilScheduled`, `drawable.present()` for a synced frame.
- `NativeViewHosting` gains `onNativeIntrinsicSizeChange`; the registry caches the frame's placement list and decides `synced` from it;
  the element's prepaint registers the opaque hitbox; `Window` installs `nativeHitTest` and the callback, draws inside a resize
  (`drawNativeResizeFrame`, once per size, only while a view is attached). The recorder platform records the sync flags.
- `SurfaceRegistry.nativeHostAvailable` (a closure) keeps a window that cannot host from registering the hitbox.
- No stored property on `Frame`, `Hitbox`, `FocusRegistry`, `Scene`, `FrameWork`, a primitive or a retained record; `Window.isDrawingFrame`
  is `private(set)` instead of `private`.
- Docs: `NV-E`, `NV-F`, `NV-G` (amends `WB-I`, also in `2026-11-13-window-backdrop-decisions.md` and `docs/rules/app-shell.md`);
  divergences 1140 and 1141 (256 live, next label 260; 1137 and 1142–1144 of the block unused); human checks `NVH11`..`NVH13`, `NVH9`
  narrowed; the `drawing.md` sentence. No new public declaration, so no inventory row (both scripts print nothing).

## Tests
`AppKitNativeViewHostingTests` (10, a real unordered `NSWindow` and a real `Window` drawing real Metal frames, a plain `NSView`
subclass): the container made by the first hosted view above the host (`[host, container]`, `[effect, host, container]`) and AX-ignored;
the wrapper's frame, the view's relative frame, corner radius, a shape mask for unequal corners and the alpha on the wrapper; paint order
(a `.background` view is the lower subview) and a dropped view leaving cleanly with its observer; `contentView.hitTest` routing (the
view, MetalUI beside and past its edge, MetalUI under an opaque hitbox above it); a real `.popover`'s opaque hitbox taking the click;
the cursor left alone over a view (injected pointer location); `presentsWithTransaction` set only on the first, a moved view and (via
the synced-frame count) resize frames and off for an unchanged one; 30 live-resize `setFrame` steps with the hosted frame equal to the
layout before any run-loop turn (0 off, at least 20 synced frames); `invalidateIntrinsicContentSize` dirtying an idle window and
re-measuring (and an unhosted view not heard); a window with no hosted view making no container and no synced frame, and a static
hosted view idling with an unchanged frame touching no wrapper. `NativeViewHostingTests` +3 (headless, any platform): the synced flag
(first frame, move, drop, resize once per size, an unchanged frame, a window that hosts nothing told nothing), `nativeViewToken(at:)` by
hitbox order (the view, beside it, under an opaque hitbox, under an `allowsHitTesting(false)` overlay, no hitbox on a window that cannot
host) and the intrinsic-size callback.

**Cost.** Stage 1's pins hold exactly: `aWindowWithoutNativeViewsCostsWhatItDid` (35 requests, at most 3549 allocations, no registry),
`aFrameWithAHostedViewCostsItsPinnedAllocations` (36 requests, at most 3878 under `SWIFT_DETERMINISTIC_HASHING=1`, now including the
hitbox and the sync decision, whose list is made once), `aStaticNativeViewIdlesWithNoFrame`; no size pin moved. A window with no hosted
view never casts its surface, sets `presentsWithTransaction`, makes a container or touches `NSView`'s method.

## Mutations
Each applied to the source (disjoint ones in a batch, read per test), the filtered AppKit and headless suites run, then reverted:
- The container's `hitTest` ignoring `nativeHitTest` reddens `theHitTestRoutesByMetalUIsHitboxOrder` and `aPopoverOverTheViewTakesTheClickFromIt`;
  the hitbox not registered reddens those two, `hostedViewsStackInPaintOrder...` (its hit arm) and `theHitTestIsAnsweredFromMetalUIsHitboxOrder`.
- The cursor guard removed reddens `theCursorOverAHostedViewIsLeftToTheView`; the alpha put on the hosted view reddens
  `theFrameClipRadiiAndOpacityAreAppliedToTheWrapper`.
- `IntrinsicSizeInvalidation.install` doing nothing reddens `invalidatingAHostedViewsIntrinsicSizeMeasuresItAgain`; the observer kept in
  `release` reddens `hostedViewsStackInPaintOrderAndADroppedViewLeavesCleanly`; the sort skipped reddens the same test's order arm.
- The container added below the host view reddens `theContainerIsMadeByTheFirstHostedViewAboveTheHostView`; the container's
  `accessibilityChildren` answering `nil` (as `super` would) reddens its accessibility arm.
- `drawNativeResizeFrame` doing nothing reddens `liveResizeStepsPlaceTheHostedFrameBeforeAnyRunLoopTurn` and
  `theSyncedFlagFollowsTheFrameThatMovedAHostedView`; the resize size not remembered reddens the latter.
- `synced` always true reddens `aFrameIsPresentedWithTheTransactionOnlyWhenItMovedAHostedView`,
  `aWindowWithoutHostedViewsTouchesNothingAndAStaticOneIdles` and the headless flag test; `pendingSynced` never set reddens the first and
  `liveResizeStepsPlaceTheHostedFrameBeforeAnyRunLoopTurn`.

## Carried (stages 3–5)
The overlay layer and the z-order split (`NV-D`: a popover, sheet, tooltip or ZStack sibling over a hosted view is drawn under it
until then; materials and drag previews); focus and keys (`NV-H`); accessibility in place (`NV-I`) and the demo; probe arms
`R5`..`R10`, `R12`..`R14`; the `HostContainerView.accessibilityChildren` filter the design listed turned out unnecessary (AppKit lists
only the host view; the container's own `[]` is the guard); divergence labels 1137 and 1142–1144.
