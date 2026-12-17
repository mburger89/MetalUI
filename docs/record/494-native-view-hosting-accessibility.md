# 494 — Native view hosting, stage 5: accessibility, the demo and the closeout (`NV-I`)

Branch `feat/native-view-hosting-5`, stacked on stage 4 (`feat/native-view-hosting-4`, record 493, head `26ad43be`), which stacks on stages 3, 2
and 1 (records 492, 490, 488). Design: `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md` §4.7, §8 stage 5; decisions
`docs/superpowers/2026-12-07-native-view-hosting-decisions.md` (`NV-I`). **Stage 5 of five.** A client activating the accessibility bridge now
reads a hosted view's own accessibility elements in place of its node, and the view's parent chain climbs back into MetalUI's tree.

## Probe
`docs/probes/swiftui-nsviewrepresentable-ax.swift` (new; arm `R10`), run twice, output identical, recorded in its header. SwiftUI wraps a hosted
view in an ignored `AppKitPlatformViewHost`: **the view is the node itself**, its `AXParent` is the hosting view, a control reports through its cell,
a view that is not an element has no node, `.accessibilityLabel` on the representable reaches the view's element, `.accessibilityHidden(true)` removes
it, siblings keep declaration order (`ZStack`: last first) and the hosting view's hit test reaches the view's own element. The design's shape (a group
node replaced by the view) is SwiftUI's; the one addition is the label reaching the view.

## Design (as built)
- **`AccessibilityTree.nativeViews`** (`package`, empty default, no public API or role): in `hasSameStructure` and in `AccessibilityTreeChanges.structureChanged`.
- **Window.** The hosted element records a group node while collecting (`NativeViewCore.prepaint`, one `Bool` read otherwise); `Window` fills the map
  from `NativeViewRegistry.tokens(for:)` inside the build autoclosure, so only for a window with a client and a native registry.
- **AppKit bridge.** `vended(_:)` (shown view: `NSAccessibility.unignoredChildren(from:)` in place of the node's element; hidden or unattached: the node's
  element; the node's label set on the one exposed element), used by `rootElements()` and element `children`; `hitTest` answers `view.accessibilityHitTest`;
  `focusedElement()` the first responder's `NSAccessibility.unignoredAncestor`; `HostedViewClip.accessibilityParent()` answers
  `bridge.accessibilityParent(forNativeView:)` (the node's parent element, the host view for a root or before activation); `HostedViewsContainer` hands the
  wrapper the closure and `AppKitWindow` the bridge its wrapper lookup, both with the first hosted view.
- **`AB-B` kept:** nothing native is vended before activation; the container and overlay stay AX-ignored with no children.
- **SDL:** `AccessKitTree` never reads `nativeViews` (nothing to change; the property is `package`).
- **Demo** `METALUI_NATIVE_VIEW_DEMO=1` (`Sources/MetalUIDemoContent/NativeViewDemo.swift`, registered in `Sources/MetalUIDemo/main.swift`, `README.md`, `CLAUDE.md`):
  a chat pane (transcript, composer `TextField`) beside a `WKWebView` on an inline HTML string in a `HSplitView`, a Popover and an Alert button over the page; no
  network URL; off macOS the window says so. The "Sheet" button was added at the merge-up (below).

## Divergence labels
Used: **1137** (render effects other than translation and opacity, `NV-F`; test `onlyTranslationAndOpacityReachAHostedViewsPlacement`), **1146** (no native
ghost for a removal transition, a drag preview does not capture native pixels, `NV-B`) and **1147** (a wheel the view does not consume does not chain to a
MetalUI scroller, `NV-G`). Rows 1146 and 1147 are expected differences with no probe (R12 and R6 need real input; human check `NVH`). **Design §9 item 9
(accessibility) is not a divergence:** an `NSHostingView` also lists nothing before activation (`swiftui-accessibility-bridge.swift`), so no label. 1148–1154 stay
unused. Live divergences 260 to 263, next label 260.

## Tests
- `NativeViewAccessibilityTests` (new, real `AppKitPlatform` window, 8): nothing native before activation (no tree, empty map, container and overlay not exposed);
  the view vended in place among its siblings and a plain view offering nothing; the parent chain (group element, host view for a root and before activation,
  climb to the window); the hit test; the focus (view, field editor to its field); a label reaching the view and `.accessibilityHidden` removing it; the tree value
  (`nativeViews` in `hasSameStructure` and the diff); a collecting window with no hosted view asks master's element requests and has no registry.
- `NativeViewHostingTests` +1: `onlyTranslationAndOpacityReachAHostedViewsPlacement` (1137).
- Stage 1 to 4 pins and cost tests hold (full run).

## Mutations
Each applied, one filtered run, reverted:
- Roots not vended (`rootElements` mapping `element(for:)`): `nothingNativeIsVendedBeforeAClientActivatesTheBridge`, `theHostedViewIsVendedInPlaceOfItsNodeAmongItsSiblings`.
- Children not vended: `theHostedViewIsVendedInPlaceOfItsNodeAmongItsSiblings`.
- `accessibilityParent()` override removed: `theParentChainFromTheHostedViewReentersMetalUIsTree`.
- Hit test answering the node's element: `theAccessibilityHitTestReachesTheHostedViewsOwnElement`.
- Focus answering the node's element: `theAccessibilityFocusOfAHostedViewIsTheFirstRespondersUnignoredAncestor`.
- Label not applied: `aLabelOnTheRepresentableReachesTheViewAndHiddenRemovesIt`.
- `Window` not filling the map: six of the AX tests (all but the tree-value one and the cost one).
- `hasSameStructure` and `AccessibilityTreeChanges` ignoring the map: `nativeViewsTakePartInTheTreesStructure` (each).
- No AX record from the hosted element: five of the AX tests.
- `Frame.windowRect(of:)` skipping the effect map: `onlyTranslationAndOpacityReachAHostedViewsPlacement`.

## Cost
A window with no hosted view: one `surfaceRegistry.native` nil check inside the collecting build and nothing else (`aCollectingWindowWithNoHostedViewAddsNoElementRequest`:
equal element requests with and without a client, no registry, no map; nothing the stage touches runs on such a window's idle frame). A hosted element adds one AX
record while collecting.

**Pins.** The hosted-frame cost tests (`aFrameWithAHostedViewCostsItsPinnedAllocations`, `aHostedFrameWithNoOverlapCostsStageTwosPin`,
`aSteadySplitFrameCostsItsPinnedAllocations`) had been measured with the harness's default accessibility client, so the new published node showed in them
(3878 to 3915, 3934 to 3978 under `SWIFT_DETERMINISTIC_HASHING=1`; requests unchanged, 36 and 39). Rather than raise them, they now build their window **with no client**
(`accessibilityClientActive: false`) and pin that frame, which stage 5 does not touch beyond a `Bool` read: **3188 and 3245 allocations, lower than the old pins** (the
old pins carried the default client's tree); a new test, `aCollectingFrameWithAHostedViewCostsItsPublishedNode`, pins the collecting frame at 3915 (the +37 of one
node, its geometry and the map; the old stage 4 number for it was 3878). The stage 4 head was not re-measured for the no-client numbers; the no-client path differs from it by
one `Bool` read. A second AX record per element reddens the new test (3917). No other pin or ceiling moved.

## Lint, inventory
`swiftlint lint --strict --baseline .swiftlint-baseline.json`: 0 violations. `closeout-inventory-check.sh` and `closeout-undocumented.sh` print nothing (the demo's
public function is in the demo target, which the census does not list; no other public declaration).

## Full run
Root 8055 tests in 87 suites (8045 at stage 4, +10: `NativeViewAccessibilityTests` 8, `onlyTranslationAndOpacityReachAHostedViewsPlacement`, `aCollectingFrameWithAHostedViewCostsItsPublishedNode`), `--build-system native --no-parallel`. Green except the machine's SF-symbol size and raster tests, the same 12 issues as stage 4 and master (`SymbolImageTests` x4, `RetainedSymbolImageTests`, `anImageScaleChangeAboveAnEquatablePanelRemeasuresIt`, `theSeamForcesTheBundledRouteOnMacOSAndNothingElsewhere`).

## Carried
Human check `NVH` (NVH19 to NVH21: VoiceOver over the demo, the popover and alert, the sheet; the unmeasured arms R5 to R7, R12 to R14 as human
checks NVH1 to NVH8). The sheet button in the demo and the sheet arm of focus and AX were done at the merge-up (below).

## Merge-up (stage 4 at master `53ee7089`, `.sheet`, record 484)
No code changed. `NVX-9` (`aSheetHidesTheHostedViewBehindItFromAccessibilityLikeTheNodesBehindIt`, a real `AppKitPlatform` window and bridge): with a `.sheet` open over a hosted view, `nativeViews` is empty in the published and the bridge's tree and the view is not among the host view's accessibility children, as the nodes behind the sheet are not in the tree (the `.sheet` node isolates it, and `tokens(for:)` keeps only views whose node was built); the sheet's own node and text are; closing the sheet brings the node and the view back. Mutation: `NativeViewRegistry.tokens(for:)` without its `nodes[node] != nil` guard reddened `NVX-9` and `aLabelOnTheRepresentableReachesTheViewAndHiddenRemovesIt`.
The demo (`Sources/MetalUIDemoContent/NativeViewDemo.swift`) has a "Sheet" button over the page: a small sheet with a text field and a Close button; human check `NVH21` is rewritten for it (focus gives way and back, the wash, VoiceOver).
