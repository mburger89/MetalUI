# 492 — Native view hosting, stage 3: the z-order split and the overlay layer (`NV-D`)

Branch `feat/native-view-hosting-3`, stacked on stage 2 (`feat/native-view-hosting-2`, record 490, head `f0f9d362`), itself on
stage 1 (record 488, PR #505). Design: `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md` §4.1, §8 stage 3;
decisions `docs/superpowers/2026-12-07-native-view-hosting-decisions.md` (`NV-D`). **Stage 3 of five.** Content MetalUI paints over
a hosted view (a popover, a sheet and its wash, a tooltip, a drag preview, a ZStack sibling) now draws **above** it, in a second
transparent layer, only on a frame where it overlaps a visible view. Clicks on it already routed correctly (stage 2).

## Probe
None new: stage 3 is MetalUI-only (class M; the divergences are against an expectation of SwiftUI's z-order, probe arm `R6`, still
unrun and human check `NVH2`). The two new human checks are `NVH14` (a popover, tooltip, sheet and wash, drag preview and ZStack
badge over a real web view) and `NVH15` (toggling the split on and off never shows an older frame). The drawn sheet and its
wash are `feat/sheet` (record 484), not on this base: the tests use the drawn alert, whose window-sized scrim on the highest layer
is the same shape.

## Design
- **The cut is `(layer, sequence)`**, not the design's sequence alone (`SceneCut`): `Scene.finalize` sorts by layer ahead of
  emission, so a layer-1 popover emitted before the view still draws after it. A view in a popover cuts within layer 1.
- **Pending through collecting scopes:** a view painted inside a compositing, opacity or mask scope cuts after the **outermost**
  collecting scope's quad (`Frame.noteOverlayCut`; one `defer` in `paintWithCompositingGroup` and `closeMaskScope`, optional-chained,
  nil for a window with no hosted view). A `Deferred` barrier ends the search.
- **Scene** (methods and a `package init`, no stored field): `emissionCount`, `drawListSplit(atSequence:layer:)`,
  `paints(over:fromSequence:layer:)` over the finalized draw list backwards to the cut, half-open, allocation-free (the corner
  arithmetic of `paintedBounds()` is now the scalar `coveredBox` both share), `DrawRun.init`.
- **Registry:** the lowest cut per build (`rollbackBuild` forgets, `endBuild` adopts), the visible device rects into a reused array,
  `overlayCut(in:scale:)`, `resendOverlay`, `sentCut`; the toggle is part of the synced decision and `applyNativeOverlay(visible:)`
  is called after `finishFrame` only on a change. Not run at all for a window with no hosted view or none visible.
- **Renderer:** `runs:` and `degradesBackdrops:` on `encode`, `runs:` on `encodeSinglePass`, `encodeWithBackdrops`,
  `regionTargetPlan` and `encodeWithRegionTargets`; `MetalWindowRenderer` takes the overlay drawable first, returns `false` without
  it, encodes the halves into one command buffer and presents both together (inside the transaction on a synced frame).
- **AppKit:** `OverlayMetalView` (last subview, `hitTest` nil, not an AX element, transparent premultiplied `CAMetalLayer`), made
  by the first split, hidden in the transaction of the frame that does not split, released after 1 s by the renderer's watcher,
  resized in `syncSurfaceGeometry`.
- **Surface-only frames** send the last split again. **Headless:** `HeadlessWindowRenderer.lastSplit`, the drawables, a failing
  overlay drawable; `TestWindow.lastNativeSplit` and companions.
- Files: `Sources/MetalUIScene/Scene.swift`, `Sources/MetalUI/{NativeViewElement,NativeViewRegistry,WindowNativeViews,Window,CompositingGroup,ClipMask}.swift`,
  `Sources/MetalUIPlatform/NativeViewHosting.swift`, `Sources/MetalUIRender/{Renderer,MetalWindowRenderer}.swift`,
  `Sources/MetalUIAppKit/{AppKitNativeViews,AppKitPlatform}.swift`, `Sources/MetalUITesting/{HeadlessWindowRenderer,HeadlessPlatformWindow,HeadlessPlatformWindow+NativeViews,TestWindow+NativeViews}.swift`.
- Docs: `NV-D`; divergences 1142 (between two overlapping views), 1143 (overlay materials), 1144 (same group, painted after);
  259 live, next label 260; human checks `NVH14`, `NVH15`, `NVH10` and `NVH13` narrowed; the `drawing.md` sentence. No public
  declaration (everything is `package`), so no inventory row.

## Tests
`SceneSplitTests` (5, `MetalUIRenderTests`): the emission count and a split being the whole draw list at every cut, a straddling run
cut in two, a cut being a layer and a sequence, `paints(over:)` on the suffix with touching edges excluded on all four sides, and
its reading of a transform and masks. `NativeViewSplitTests` (12 headless, any platform): a ZStack sibling splits (cut, halves,
the layer shown once), a sibling beside or abutting does not (one point of overlap does), content painted before the view does
not, a hidden view splits nothing and is not scanned, a popover over the view splits and one elsewhere does not, the drawn
alert's window-sized wash splits and is in the overlay, a view inside a popover cuts within layer 1, a view inside an opacity group
cuts after the group's quad (no split alone, the sibling after it is the overlay, the quad in the base), the lowest view's cut with
between-content above both, one drawable and no scan without a view, the toggle synced and a steady split async, a dropped frame when
the overlay drawable is missing, a surface-only frame resending the split; plus two cost tests. `SplitFrameTests` (5,
`MetalUIRenderTests`, a real Metal device and texture-backed surfaces, pixels read back from **both** layers): each half in its own
surface with the wash premultiplied and the composite dimming the view to 80 percent, a material in the overlay as flat tint
(no backdrop split or copy), a missing overlay drawable failing the frame with nothing drawn or presented, both layers presenting
together and only a split frame touching the overlay's flag, the idle release after a second and not while splitting.
`AppKitNativeViewHostingTests` +2 (a real unordered `NSWindow`): a popover over a hosted view makes the overlay view as the last
subview, hit-test-transparent, transparent, drawable the host's, shown in the synced frame with both drawables presented in the
transaction, async while steady, resized with the window, hidden by the frame that does not split, released after the idle delay and
made again; and a view with nothing over it makes no overlay.

**Cost.** Stage 1 and 2's pins hold: `aWindowWithoutNativeViewsCostsWhatItDid` (35 requests, at most 3549), `aStaticNativeViewIdlesWithNoFrame`,
`aFrameWithAHostedViewCostsItsPinnedAllocations` (36 requests, at most 3878), `theRedoneWorkFieldsAddNothingToAnIdleFrame`, the `Hitbox`
stride and `RetainedRecord`. A hosted frame with nothing over it, **scan included**, is **36 requests and 3877 allocations** under
`SWIFT_DETERMINISTIC_HASHING=1`, the stage 2 pin (3878) not exceeded: the scan allocates nothing, the rect list is a reused array.
A window with no hosted view never scans (`nativeOverlapScans == 0`, `SurfaceRegistry.native == nil`). A steady **split** frame is pinned
at **39 requests and 3934 allocations** (`aSteadySplitFrameCostsItsPinnedAllocations`): the same fixture with the block beside the view
is 39 and 3931, so the split itself costs 3 allocations and no request; the plain fixture without the block is 37 and 3829. No `Frame`,
`Hitbox`, `Scene` or retained-record field was added.

## Mutations
Each applied to the source (batched where the tests are disjoint, one filtered run per batch, reverted by a script that restores the files; the list is the union of a batch's reddened tests):
- Scene (B1): the cut taken at the run's end, a closed overlap comparison, the content mask ignored, the layer ignored in the cut. Reddened `aRunThatStraddlesTheCutIsCutInTwo`, `theEmissionCountIsTheNextSequenceAndASplitIsTheWholeDrawList`, `paintsOverTestsTheSuffixAndTouchingEdgesDoNotOverlap`, `aSiblingBesideTheViewOrAbuttingItDoesNotSplit`, `paintsOverReadsTheTransformAndTheMask`, `aCutIsALayerAndASequenceNotASequenceAlone`, `aPopoverOverTheViewSplitsAndOneElsewhereDoesNot`, `aHostedViewInsideAPopoverCutsWithinLayerOne`.
- Registry and window (B2): the pending cut never resolved, the highest view's cut winning, the toggle left out of the synced decision, the surface-only resend removed, the registry made eagerly, the headless renderer ignoring the failed overlay drawable, the visibility sent every frame. Reddened `aHostedViewInsideAGroupCutsAfterTheGroupsQuad`, `theCutIsTheLowestHostedViewsAndBetweenContentPaintsAboveBoth`, `theToggleIsSyncedAndASteadySplitIsNot`, `aSurfaceOnlyFrameResendsTheLastSplit`, `withNoOverlapThereIsOneDrawableAndNoScanWithoutAView`, `aWindowWithoutHostedViewsTouchesNothingAndAStaticOneIdles`, `aSplitFrameWithNoOverlayDrawableIsDroppedNotDrawnUnsplit`, `aSteadySplitFrameCostsItsPinnedAllocations`, `aPopoverOverTheViewMakesTheOverlayViewAndTheIdleReleaseRemovesIt` and the ZStack, wash and abutting-divider tests.
- B3: the cut taken at the view (composite scopes not searched) reddened `aHostedViewInsideAGroupCutsAfterTheGroupsQuad`.
- Renderer (B4): the overlay failure ignored, the overlay presented async on a synced frame, the idle watcher never started, the degrade flag ignored. Reddened `aSplitFrameWithoutAnOverlayDrawableFailsAndDrawsNothing`, `bothLayersPresentTogetherAndOnlyASplitFrameTouchesTheOverlay`, `theOverlaySurfaceIsReleasedWhenNoFrameSplitsForASecond`, `aMaterialInTheOverlayDrawsItsFlatTint`.
- B5: `runs:` ignored reddened `eachHalfOfASplitFrameIsDrawnIntoItsOwnSurface`. B6: the overlay cleared opaque reddened it and `aMaterialInTheOverlayDrawsItsFlatTint`.
- AppKit, one each (B7 to B11): the overlay's `hitTest` calling `super` reddened `aPopoverOverTheViewMakesTheOverlayViewAndTheIdleReleaseRemovesIt` and `aPopoverOverTheViewTakesTheClickFromIt`; never hidden, added below the container, its resize left out of `syncSurfaceGeometry`, and the release callback omitted each reddened the first of those.

## Carried
Stages 4 and 5 (focus, accessibility, demo). Each offscreen group is rendered by both halves' `encode` on a split frame that has
groups (correct, twice the group passes). Whether the toggle ever shows an older frame (`NVH15`) and SwiftUI's own z-order (`R6`,
`NVH2`) are unmeasured. The label block 1135–1144 has no label left for design §9 items 5, 7, 8 and 9: stages 4–5 extend it.
