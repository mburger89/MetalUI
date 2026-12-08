# Design: native `NSView` hosting for MetalUI (`NSViewRepresentable`)

Read-only exploration of `~/Developer/worktrees/MetalUI/native-view-hosting` (branch `feat/native-view-hosting`, clean, master `3b718d02`), plus `origin/feat/sheet` for the drawn sheet. Line citations are against that checkout.

**Recommended decision prefix:** `NV-`. It is unused: there is no `NV` in `docs/rules/decision-prefixes.md` and no `NV-` ruling in `docs/superpowers/`.
- **Decisions doc:** `docs/superpowers/2026-12-07-native-view-hosting-decisions.md`.
- **Divergence block:** reserve 1135–1144. This is the next block after TXS's 1125–1134 (`docs/rules/divergence-labels.md:23`). Re-check it at merge: labels 259 and 260 are already taken by open branches.
- **Record number:** use the next free one. Master has 486; 484 is `feat/sheet`'s.

---

## 0. Recommendation in one paragraph

Hosted views are real `NSView`s. They live in a lazily created `HostedViewsContainer`, a sibling above `MetalHostView` inside `HostContainerView`.

**One per identity.** Each view is kept per `(GlobalElementID, occurrence)` in a `NativeViewRegistry`. That registry hangs off the window's existing `SurfaceRegistry`, so `Frame` does not grow.

**Placement.** Views are placed from paint, after layout, using the frame's clip and offset, as `GPUSurface` places its quad.

**Z-order: a scene split, not a "presentation" flag.** The scene's draw list is cut at the first hosted view's emission sequence. It is drawn into two layers only on a frame where something painted after that point overlaps a hosted view's visible rect. The prefix goes to the base `CAMetalLayer`; the suffix goes to a lazily created transparent `OverlayMetalView` above the hosted views. This handles popovers, the sheet and its wash, tooltips, drag previews and ZStack siblings over the web view with one rule.

**Frame sync.** Frames whose hosted geometry or split mode changed present with `presentsWithTransaction`. The NSView frames are set in the same Core Animation transaction. A window resize draws synchronously inside AppKit's resize while hosted views exist.

**Input.** The container's `hitTest` asks MetalUI's own hitbox order, through a native hitbox the element registers. An overlay above the web view therefore wins the click, and the web view keeps its wheel events.

**Focus.** Focus is bridged by:
- a `FocusRegistry` focusable entry for the hosted element;
- `selectKeyView(following:)` / `selectKeyView(preceding:)` on the way in;
- a KVO observation of `NSWindow.firstResponder` on the way out.

**Accessibility.** The hosted node is published in place. The AppKit bridge vends the `NSView` itself as that child.

**Cost.** A window with no hosted view runs nothing new: one optional check per frame, no new views, layers or protocol calls.

---

## 1. What exists today (findings)

### 1.1 AppKit host and present path
- **Content view and host view.** `HostContainerView` is the content view (`Sources/MetalUIAppKit/AppKitPlatform.swift:9-14`, `WB-I`). It is not an AX element and has no `hitTest` override.
  - The host view is installed at `:1251-1260`: it is the only subview and the first responder.
  - The rule in `docs/rules/app-shell.md:191` says "`hostView` its only subview". This work amends `WB-I`.
- **`MetalHostView`** (`:18`):
  - It sets the `CAMetalLayer` as its backing layer (`:60-62`, `layerContentsRedrawPolicy = .duringViewResize`).
  - `acceptsFirstResponder` is true (`:69`) and the view is flipped (`:70`).
  - It forwards every mouse, scroll and key event to `onInput`: mouse at `:213-265`, `scrollWheel` at `:366`, `keyDown` at `:454`.
  - `performKeyEquivalent` claims ⌘/⌃ keys only while it is the first responder (`:488-497`).
  - `cursorUpdate` always sets MetalUI's cursor (`:156-158`). `pointerIsInside` is the host bounds (`:162-165`). `setPointerStyle` sets the cursor whenever the pointer is inside (`:1360-1369`).
- **Display link.** `AppKitWindow.startDisplayLink` uses `hostView.displayLink`, added in `.common` mode (`:1412-1420`), and ticks with `targetTimestamp` (`:1542-1560`).
- **Resize.** `syncSurfaceGeometry` resizes the drawable and calls `onResize` (`:1403-1410`, from `setFrameSize` at `:103-106`).
  - `Window`'s `onResize` only bumps `resizeCount` and calls `setNeedsRedraw()` (`Sources/MetalUI/Window.swift:1140-1144`).
  - So a resize is drawn on the next tick. It is not drawn inside AppKit's resize transaction.
- **`MetalLayerSurface`** (`Sources/MetalUIAppKit/MetalLayerSurface.swift`): `isOpaque = false`, `framebufferOnly = true` (`:22-23`). It presents with `commandBuffer.present(drawable)` (`:49-63`).
  - `presentsWithTransaction` is off. Record 268 (`docs/record/268-input-latency-trace.md:21`) says to keep it off for latency and use it "only for live-resize sync".
  - The latency experiments that once toggled it (`docs/superpowers/2026-11-07-frame-timing-decisions.md:63`) are no longer in `Sources`.
- **`MetalWindowRenderer.finishFrame`** (`Sources/MetalUIRender/MetalWindowRenderer.swift:128-213`) runs in this order:
  1. surface draws into the frame's command buffer;
  2. atlas upload;
  3. `renderer.encode(scene, view:…)` (`:176`);
  4. `surface.present` (`:192`);
  5. `commit` (`:203`).
- **`WindowRenderer.finishFrame(scene:atlas:surfaces:)`** is public with no default (`Sources/MetalUIPlatform/Platform.swift:702`). Extending it is a public break, so the split must travel another way (§4.1).

### 1.2 The closest precedent: `GPUSurface` / `MetalView`
- **Element.** `GPUSurface` (`Sources/MetalUI/GPUSurface.swift`) is a `ProposalElement` leaf.
  - Layout: `requestNativeLeaf(key: GPUSurfaceLeafKey())`, proposal-or-10 (`:95-101`, `MV-B`).
  - Prepaint: nothing (`:104-105`, `MV-I`).
  - Paint: `pass.frame.drawSurface(...)` (`:110-113`).
- **`Frame.drawSurface`** (`Sources/MetalUI/Frame.swift:3721-3762`) is the model for placement:
  - it counts the occurrence before the guards;
  - it translates by `activeOffset`, intersects `activeClip`, uses `activeClipRadii` and `activeOpacity`, and inserts on `activeLayer`;
  - it notes the call in the retain log (`TRM-BB`) and appends a request the window hands to the renderer.
- **`SurfaceRegistry`** (`Sources/MetalUI/SurfaceRegistry.swift`) is window-owned (`Window.swift:400`), passed to every `Frame` (`Window.swift:2447`), and keyed by `(GlobalElementID, occurrence)`.
  - It has `rollbackBuild()` for abandoned builds (`:85-88`, called at `Window.swift:2357, 2375, 2545`).
  - It has `endFrame()` (`:97-101`), called once per build at `Frame.swift:4873`.
  - It is the obvious home for a hosted-view registry, because `Frame` cannot grow (§1.7).
- **Retained replay of surface calls** goes through `RetainLog.SurfaceNote` (`Sources/MetalUI/RetainedSubtree.swift:127`) and `Frame.replaySurfaces` (`Frame.swift:3769`). Copying that for hosted views would grow `RetainedRecord`, which is pinned at 248 bytes (`Tests/MetalUITestingTests/MaskEdgeTests.swift:84`). Tainting is the cheaper route; precedents are `"portal"` (`Frame.swift:1223`) and `"pasteButton"` (`Frame.swift:616`).

### 1.3 Presentation layers and scene ordering
- **Scene ordering.** `Scene` is one array per primitive kind with a per-primitive `layer`.
  - `finalize()` sorts by `(layer, order, sequence)`: "Layer sorts ahead of order" (`Sources/MetalUIScene/Scene.swift:564-567`, `:601-660`).
  - Every frame primitive is emitted at `order: 0` (`Frame.swift:3613, 3645, 3671, 3753, 3880`).
  - So **within a layer, draw order is emission order, and the sorted draw list is grouped by layer**. A cut at "layer L, sequence S" is a **contiguous suffix** of `drawList` (`Scene.swift:152`).
- **Layer 1.** `Deferred` and every anchored presentation paint on `Frame.rootLayer == 1` through `pass.deferred` (`Frame.swift:1206-1236`; `Sources/MetalUI/Deferred.swift:147-152`; `Sources/MetalUI/AnchoredPresentation.swift:116, 139`). These are popovers, `.overlay(isPresented:)` presentations, suggestion lists, the colour picker's drawn panel and the drag preview slot (`DragAndDrop.swift:316, 373`).
- **Highest layers.** After the root and the strips, `Frame.renderAfterRootLayout` paints, in order (`Frame.swift:4859-4862`):
  - `paintDragPreview()`;
  - `paintMenuPanel()`;
  - `paintTooltip()`;
  - `paintAlertPanel()`.

  Each sits on `(scene.highestLayer ?? 0) + 1` (`Tooltip.swift:318`, `MenuPanel.swift:188`, `AlertPanel.swift:133`).
- **The drawn sheet** (`origin/feat/sheet`) is an `AnchoredPresentation` with `placement: .sheet` and `isModal`:
  - in prepaint, a window-sized opaque hitbox (`SheetChrome.scrimID`) under the panel's hitbox;
  - in paint, a window-sized `SheetChrome.scrim` fill (black at 0.2) on layer 1 before the panel (see that branch's `AnchoredPresentation.swift` diff);
  - `Window.reconcileSheets()` seats focus inside the sheet.
- **On AppKit, menus and alerts are native windows** (`presentMenu` → `NSMenu.popUp` at `AppKitPlatform.swift:1449-1482`; sheets at `AppKitPresentations.swift`). They already sit above any `NSView` and need nothing.
- **Conclusion: everything that must sit above a hosted view is already later in the sorted draw list.** That covers popovers, overlays, the sheet and its wash, tooltips, the drawn menu, the drawn alert, the drag preview and ZStack siblings painted after the view.

### 1.4 Hit-testing and input
- **Hitbox order.** Hitboxes rank by `(layer, registration index)` in exactly one place: `topmostHitbox(in:at:where:)` (`Sources/MetalUI/Hitbox.swift:316-321`). `Window.topmostHitboxOwner(at:)` (`Window.swift:4354-4356`) answers from `lastHitboxes` (`Window.swift:542`, set at `:2570`).
- **Opaque presentation hitboxes.** Anchored presentations insert an opaque hitbox (`AnchoredPresentation.swift:116-120`, `MN-Z`), and the sheet a window-sized one. These already decide that "the overlay wins".
- **Dispatch.** AppKit sends mouse-down and scroll events to the view `hitTest` returns. At present that is always `MetalHostView`.

### 1.5 Focus
- **`FocusRegistry`** (`Sources/MetalUI/Focus.swift:33`) is rebuilt each prepaint.
  - `register(_:id:)` puts `isFocusable` ids into `tabOrder` in tree order (`:84, 126-137`).
  - Registration goes through `Frame.registerHandlers` (`Frame.swift:2007-2031`), behind the disabled and hidden gates.
- **Focus state.** `Window.focusedElement` (`Window.swift:618-642`) and `focus(_:)` (`:778-782`). Tab is `dispatchFocusTraversal` (`:4248-4279`): it moves within `lastFocusRegistry.tabOrder` and wraps (`TI-J`).
- **Size pin.** `FocusRegistry` is size-sensitive: `theRedoneWorkFieldsAddNothingToAnIdleFrame` moved when it grew one array (CLAUDE.md, record 476 line). **Do not add fields to it.**

### 1.6 Accessibility
- **Bridge.** `AppKitAccessibilityBridge` (`Sources/MetalUIAppKit/AppKitAccessibility.swift:106`) publishes a value tree (`publish`, `:192-225`). It vends `AppKitAccessibilityElement`s lazily (`element(for:)`, `:237`).
- **Parent and children.** An element's `children` maps node ids to elements (`:702-706`). Its `parent` is the parent element, or the host view for a root (`:696-700`).
- **Host view.** It is an `AXGroup` whose `accessibilityChildren` and `accessibilityHitTest` activate the bridge. `accessibilityFocusedUIElement` does not activate it (`:810-855`, `AB-B`).
- **Hit test and focus.** `hitTest(screenPoint:)` ranks published visible frames by `(layer, order)` (`:253-267`). `focusedElement()` is at `:272-275`.
- **Tree type.** `AccessibilityTree` / `AccessibilityNode` (`Sources/MetalUIPlatform/AccessibilityTree.swift`) is platform-neutral. Adding an `AccessibilityRole` case is a public break, so avoid one.

### 1.7 Cost pins the design must not move
- `theRedoneWorkFieldsAddNothingToAnIdleFrame`: 222 allocations, at most 19,322 + 56 bytes, `FrameWork` stride 560 (`Tests/MetalUITestingTests/FrameWorkRedoneWorkTests.swift:124-152`). A stored property on `Frame` (a class allocated per frame, `Frame.swift:33`) shows up in those bytes.
- `MemoryLayout<Hitbox>.stride == 736` (`ScrollPhaseCostTests.swift:77`).
- `RetainedRecord` at 248 bytes (`MaskEdgeTests.swift:84`).
- **Therefore** there are no new stored properties on `Frame`, `Hitbox`, `FrameWork`, `FocusRegistry`, `Scene`, `RetainedRecord` or primitives. The only new per-window storage is one optional reference on `SurfaceRegistry`. That is a window-owned class, and `Window` passes its own instance to every frame (`Window.swift:2447`).

---

## 2. Architecture

```
NSWindow.contentView = HostContainerView                (WB-I; AX children filtered, §4.7)
 ├─ NSVisualEffectView            (only with a material backdrop; existing)
 ├─ MetalHostView                 base CAMetalLayer: draw list [0, cut)  (or all of it when not split)
 ├─ HostedViewsContainer          lazily created; flipped; hitTest routes through MetalUI's hitboxes; AX-ignored
 │   ├─ HostedViewClip (token 1)  frame = clip rect; layer.masksToBounds; cornerRadius/mask; alphaValue
 │   │   └─ <user NSView>         frame = laid-out rect relative to the clip
 │   └─ HostedViewClip (token 2)  … in paint order = z-order among native views
 └─ OverlayMetalView              lazily created; CAMetalLayer: draw list [cut, end); hitTest → nil; not AX;
                                  isHidden unless this frame is split; released after 1 s unused (BB-U's pattern)
```

**Frame flow, appended to `Window.drawFrameIfNeeded` (`Window.swift:1892-2167`).** All new steps are behind `if let native = surfaceRegistry.native`.

1. **Build.** The representable's `requestProposalLayout` makes or updates the view and registers it alive. `prepaint` registers its native hitbox, focus entry and AX record. `paint` records its placement and its cut sequence in the registry.
2. **After `reconcilePresentations()`** (`Window.swift:2095`), call `reconcileNativeViews(scene:)`. It:
   - attaches views made this frame;
   - computes placements, the overlap test and the split;
   - decides `synced`;
   - calls `host.prepareNativeFrame(...)`.
3. **`finishFrame`** (`Window.swift:2155`) encodes the base part and, when split, the overlay part into one command buffer.
   - Synced: commit, `waitUntilScheduled`, then `drawable.present()` for each layer.
   - Not synced: today's `commandBuffer.present`.
4. **On success,** call `host.applyNativePlacements(...)` inside `CATransaction.begin(); setDisableActions(true) … commit()`. That is the same run-loop turn and the same implicit transaction as the drawables.
5. **Detach and dismantle** the views the last build did not produce. This runs outside every phase, at `LC-E`'s place.
6. **`reconcileNativeFocus()`:** make or resign the native first responder to match `focusedElement`.

---

## 3. Public API (macOS only, `#if canImport(MetalUIAppKit)`)

File: `Sources/MetalUI/NSViewRepresentable.swift`. The `MetalUI` target already imports AppKit under that guard (`Sources/MetalUI/App.swift:1-2`; `Package.swift:78-80`).

```swift
#if canImport(MetalUIAppKit)
import AppKit

/// SwiftUI's `NSViewRepresentable` (ruling `NV-A`): an `NSView` placed by MetalUI layout, kept per identity,
/// drawn by AppKit between MetalUI's base layer and anything MetalUI paints over it (`NV-D`).
@MainActor @preconcurrency
public protocol NSViewRepresentable: ProposalElement {
    associatedtype NSViewType: NSView
    associatedtype Coordinator = Void
    typealias Context = NSViewRepresentableContext<Self>

    func makeNSView(context: Context) -> NSViewType
    func updateNSView(_ nsView: NSViewType, context: Context)
    static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator)
    func makeCoordinator() -> Coordinator
    /// SwiftUI's macOS 13 hook. `nil` (the default) uses the view's intrinsic size (`NV-C`).
    func sizeThatFits(_ proposal: ProposedSize, nsView: NSViewType, context: Context) -> CGSize?
}

extension NSViewRepresentable {
    public static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator) {}
    public func sizeThatFits(_ proposal: ProposedSize, nsView: NSViewType, context: Context) -> CGSize? { nil }
    // requestProposalLayout / prepaint / paint defaults bind LayoutState == Int (the occurrence) and
    // prepaint state Void, as GPUSurface binds Void (GPUSurface.swift:95-113).
}
extension NSViewRepresentable where Coordinator == Void { public func makeCoordinator() -> Coordinator { () } }

/// SwiftUI's `NSViewRepresentableContext` (`NV-A`).
@MainActor
public struct NSViewRepresentableContext<Representable: NSViewRepresentable> {
    public let coordinator: Representable.Coordinator
    public internal(set) var environment: EnvironmentValues   // pass.environment (Passes.swift:1057)
    public internal(set) var transaction: Transaction         // frame.transactionTop (Frame.swift:545)
}
#endif
```

**Portable core.** `Sources/MetalUI/NativeViewElement.swift`, no AppKit:
- `package protocol PlatformViewRepresentable` has `AnyObject` views and the same five hooks, type-erased.
- `NSViewRepresentable`'s defaults forward to it.
- The registry, layout, paint and lifecycle can then be tested headlessly and on Linux CI with a fake `AnyObject` view.

**Sizing (`NV-C`).** Layout uses an unkeyed native leaf: `pass.requestNativeLeaf(measure:)`, `Passes.swift:55`. Unkeyed leaves make their ancestors unmatchable in the layout memo, so the view is re-measured every build. The measure closure:
1. uses `sizeThatFits` if it returns non-nil;
2. otherwise, per axis, uses `intrinsicContentSize` when it is not `NSView.noIntrinsicMetric`;
3. otherwise uses the proposal, or 10 on a nil axis (GPUSurface's rule, `MV-B`).

Hugging and compression priorities are probe-dependent (R2) and may refine step 2.

**When `updateNSView` runs (`NV-B`).**
- After `makeNSView`, and on every build of the element. MetalUI rebuilds the tree each frame.
- **When `Self: Equatable`**, it is skipped while the value equals the last updated value and the representable's declared `@Environment` readings are unchanged. Use the comparison `ContentMemo` replay uses (`Sources/MetalUI/EnvironmentReading.swift:4`).
- This is a divergence unless probe R1 shows SwiftUI also updates on unrelated re-renders.

---

## 4. Decisions

### 4.1 Z-order (`NV-D`)

**Recommendation: one transparent overlay `CAMetalLayer` above the hosted views. It is used only on frames where content painted after the first hosted view overlaps a hosted view.**

This refines your lean. The trigger is not "a hosted view plus an open presentation". It is "the draw-list suffix after the cut overlaps a hosted view's visible rect". The same rule:
- covers non-presentation content (a ZStack overlay on the web view, a loading spinner);
- does **not** split when a popover or tooltip opens far from the web view, or when content painted after the web view (the chat pane, if it paints later) sits beside it.

**Mechanics:**
- **The cut.** `cut` is the scene emission sequence when the lowest hosted view paints. Add `package var emissionCount: Int { nextSequence }` on `Scene`; it is a method, with no storage.
  - The layer is implicit. Layer 0 then layer 1 and up, both sorted by sequence, so any later layer is wholly in the suffix.
  - A hosted view painted inside a Deferred or popover cuts within layer 1. That still works: layer-0 content and the popover panel painted before it stay in the base layer.
- **Inside a collecting scope.** If the hosted view paints inside a scope that collects leaves (compositing or opacity group, mask), the leaves reach the scene at the scope's close. The cut is held "pending" and resolved to `scene.emissionCount` after that scope inserts its quad. This adds one optional-chained check at composite-scope close, `surfaceRegistry.native?.resolvePendingCut(...)`. It is not per primitive.
  - Pass-through scopes (`.offset`, shadow) insert immediately (`Frame.swift:4157-4194`). They need nothing.
- **Overlap test.** Add `package func paints(over rects: [MUIBounds], fromSequence: Int) -> Bool` on `Scene`. It walks only the suffix, with the per-primitive bounds, mask and transform logic factored out of `paintedBounds()` (`Scene.swift:384`). It exits early and allocates nothing.
  - Rects are the hosted views' visible device rects.
  - Edges touch half-open: a split-view divider abutting the web view does not split.
- **Split.** Add `package func drawListSplit(atSequence:) -> (base: [DrawRun], overlay: [DrawRun])` on `Scene`. It splits a run that straddles the cut; `DrawRun` gets a `package init`.
- **Renderer.** `encodeSinglePass` and `encodeWithBackdrops` (`Renderer.swift:357, 699`) take an explicit `runs` array, defaulting to `scene.drawList`.
  - `MetalWindowRenderer` gains `package var overlaySurface: (any RenderSurface)?` and per-frame `package var pendingSplit: Int?`.
  - When split, it acquires the overlay drawable **late**, at `finishFrame`; the split is only known after paint, the "late drawable" shape of `FP-` (frame-timing decisions :63). It encodes `base` into the base view and `overlay` into the overlay view with `.clear` to transparent.
  - If the overlay drawable is unavailable, `finishFrame` returns `false`: the window stays dirty and retries. Drawing unsplit would put the popover under the web view.
- **Seam.** The split reaches the renderer through the hosting seam (§5), `host.prepareNativeFrame(split:synced:)`. The AppKit window forwards it to its own `MetalWindowRenderer`. `WindowRenderer.finishFrame` keeps its public signature (`Platform.swift:702`).
- **Surface-only frames** (`drawSurfaceOnlyFrame`, `Window.swift:2189`) re-send the last split.
- **Backdrops in the overlay** (a `.presentationBackground(.material)` popover over the web view, glass) draw their flat tint. This follows the `BB-I` precedent "a renderer that cannot blur one draws its flat tint". The native pixels are not sampleable, and compositing the base frame target under the overlay for a blur is a possible later addition. Divergence.
  - Plain rects (the sheet's 0.2 wash, shadows as group quads) composite correctly: the overlay is premultiplied over the web view, so **the sheet's wash dims the web view**.
- **Release.** The overlay view is hidden in the same transaction when a frame is not split. It is removed after `idleReleaseDelay` (1 s) with no split frame, following `MetalWindowRenderer.watchForIdle` (`MetalWindowRenderer.swift:27-50`, `BB-U`).

**Alternatives considered:**
- **(a) Your lean: a split only while a hosted view and a presentation both exist.** It is correct for presentations but misses ZStack and `.overlay` siblings over the hosted view. It also pays for two drawables whenever any tooltip is open anywhere. The overlap-gated suffix is strictly better, for one O(suffix) scan per frame while hosted views exist.
- **(b) Presentations as native child windows.**
  - This is closest to SwiftUI's own popovers, which are `NSPopover`.
  - It re-architects every drawn presentation, which is ruled in-window (`MN-M`, `SV-AU`).
  - It needs one window and drawable per presentation, and cross-window focus and key-window handling that breaks `Window`'s single-window focus model.
  - Child windows lag their parent in a live resize.
  - Presentations would become separate AX windows.
  - The sheet's wash would need a window-sized child window. ZStack siblings would still be unsolved.
  - Rejected.
- **(c) `CALayer` masks cutting holes in the native view, with MetalUI drawing overlays in the base layer.** It fails for anything translucent: the sheet's 20 % wash would erase the web view instead of dimming it, and shadows, antialiased corners and materials have no representation. Rejected; it could only ever be a fallback for opaque rects.
- **(d1) Snapshot the native view into a Metal texture** (`cacheDisplay`, `CARenderer`, `WKWebView.takeSnapshot`). It is not live: WebKit renders out of process and its snapshots are async. Rejected.
- **(d2) A raw `CAMetalLayer` sublayer of the container instead of an `OverlayMetalView`.** AppKit may reorder sublayers of a layer-backed view when subviews change. A last-subview `NSView` with `hitTest → nil` is safer for one extra `NSView`, created only on first split.
- **(d3) N+1 layers, one per gap between hosted views.** This is exact for interleaved content between two overlapping hosted views. Deferred: with one overlay such content paints above both views. Divergence; rare.

**Non-presentation MetalUI content above a hosted view** (ZStack sibling, `.overlay {}`, a badge) is handled by the same rule, so it is **not a divergence**. The divergence that remains is content painted between two hosted views that overlap each other.

### 4.2 Frame sync (`NV-E`)

**Recommendation: present with the Core Animation transaction only on frames that need it, and draw synchronously on resize while hosted views exist.**

- `MetalLayerSurface` gets:
  - `var presentsWithTransaction: Bool`, forwarded to the layer;
  - `func presentScheduled(onPresented:)`, which calls `drawable.present()` after the caller has committed and called `waitUntilScheduled()`.
- `MetalWindowRenderer.finishFrame` branches on `pendingSynced`:
  - synced: attach the `FP-F` handler, `commit`, `waitUntilScheduled`, `presentScheduled` for base then overlay;
  - otherwise: today's `commandBuffer.present` then `commit`.
- **Synced** = any of:
  - hosted placements changed (frame, clip, radii, opacity, visibility, order, attach or detach);
  - split mode toggled on or off;
  - the frame was drawn from a resize callback.

  Both layers get the flag. A static web view beside streaming chat content presents async: **no added latency** for typing or streaming. This is record 268's concern.
- **Placements** are applied after `finishFrame` returns, in the same main-thread turn, inside an explicit nested `CATransaction` with actions disabled. A nested transaction is flushed with the outer implicit one, so the drawables and NSView frames land in one commit.
- **Resize.** While `surfaceRegistry.native` holds attached views, `platformWindow.onResize` (`Window.swift:1140`) also calls `drawFrameIfNeeded()` immediately when `!isDrawingFrame`. That is inside AppKit's `setFrameSize` (`AppKitPlatform.swift:103-106`), so the window frame, Metal content and hosted frames join AppKit's own transaction. This is gpui's macOS approach: synchronous draw in the resize callback with transactional present.
  - The overlay layer's drawable size is synced in `syncSurfaceGeometry` (`AppKitPlatform.swift:1403`).
  - Windows without hosted views keep today's path.
- **A split-pane drag** is ordinary input: the next tick builds one frame. Its hosted frame and its Metal content come from the same build and the same transaction, so there is **no frame of skew between the web view and MetalUI**. Pointer-to-pixels latency is unchanged.
- **Risks:**
  - Toggling `presentsWithTransaction` between frames. Presents complete in command-queue order on one queue, so they should not reorder; this is human check `NV-H1`.
  - `waitUntilScheduled` and `nextDrawable` stalls during live resize.
  - Keep a `package` switch `NativeViewSync.always` for diagnosis.

**Alternatives considered:**
- Always use `presentsWithTransaction` while hosted views exist: simpler, but it costs every frame.
- Never use it: the web view drifts a frame from Metal content during a split drag.
- Set NSView frames from the display link before building: you cannot know the frames before layout.

### 4.3 Clipping (`NV-F`)

**Recommendation: one `HostedViewClip` wrapper per hosted view.**
- Its `frame` is `activeClip` in window points, already the intersection of every ancestor clip and scroll viewport (`Frame.swift:1240-1290`, `pushedClip`).
- It sets `wantsLayer = true` and `layer.masksToBounds = true`.
- The user's view is a child at `bounds.origin - clip.origin`, sized to its laid-out bounds.
- Corner radii come from `activeClipRadii`:
  - uniform radii use `layer.cornerRadius` (plus `cornerCurve = .continuous` where the clip shape is continuous);
  - a subset of equal corners uses `maskedCorners`;
  - non-uniform radii use a `CAShapeLayer` mask, rebuilt only on change.
- The wrapper's `alphaValue` is `activeOpacity`.
- Its own `hitTest` returns `nil` outside the child.
- **Scroll containers.** The placement translates by `activeOffset`, exactly as `drawSurface` does (`Frame.swift:3736-3739`). Scrolling a MetalUI `ScrollView` that contains a web view is then a placement change each frame, and those frames are synced.
- **Render effects.** Flattening effects (`.offset`, uniform `.scaleEffect`) map the rect, as `Frame.windowPosition` maps a point (`Sources/MetalUI/FrameTextProbe.swift:14-40`). Factor that into a method-only `Frame.windowRect(of:)`.
  - Non-flattening effects (rotation, 3D, blur, shadow, masks other than a rounded rect) are not applied to native pixels: divergence.
  - A scale changes the view's frame size, not a pixel scale: divergence, pending probe R5.
- **Rounding.** Frames are rounded to the backing grid (`backingAlignedRect`) to avoid blurry web text.

**Alternatives considered:**
- `masksToBounds` on the user's own view: wrong. It clips to the view, not to the ancestor clip, and it mutates the app's view.
- A single shared clip view: cannot express different clips per hosted view.

### 4.4 Identity and lifetime (`NV-B`)

**Recommendation:** `NativeViewRegistry` (`Sources/MetalUI/NativeViewRegistry.swift`, `@MainActor final class`, portable). It is created lazily as `SurfaceRegistry.native: NativeViewRegistry?`, one new stored optional on a per-window class.

- **Key:** `(GlobalElementID, occurrence)`. Occurrences are counted per build, as `SurfaceRegistry.occurrence(for:)` counts them (`SurfaceRegistry.swift:49-53`), so duplicate `.id`s (divergence 72) get separate views.
- **Entry:** `final class`. It holds:
  - `token: NativeViewToken`, minted per window and never reused;
  - `view: AnyObject`;
  - `coordinator: Any`;
  - `dismantle: @MainActor (AnyObject, Any) -> Void`;
  - `lastValue` and an Equatable comparator;
  - `aliveInBuild: Bool`;
  - `placement: NativeViewPlacement?`.
- **Make and update** run in `requestProposalLayout`, like SwiftUI, before measurement. An abandoned build (`RK-M`) keeps the entry. `rollbackBuild()` forwards to clear only per-build scratch.
- **Alive vs painted:**
  - Built this build means alive.
  - Painted with a non-empty visible rect means visible.
  - Built but not painted, or culled (`.hidden()`, clipped out, scrolled out, zero size, opacity 0), sets `isHidden = true` and keeps the view. This is SwiftUI's `.hidden()` semantics, pending probe R4.
  - Not built in the **final** build of the presented frame means detached, then dismantled. Several builds can happen per presented frame (`Window.swift:2041-2080`). `SurfaceRegistry.endFrame` runs per build, so removal is decided in `Window.reconcileNativeViews` from the last build's alive set.
- **Dismantle order:** `removeFromSuperview`, then `dismantleNSView(view, coordinator:)` inside `StateDispatch.dispatching(to: id)`, then drop the references. It runs outside every phase, at `LC-E`'s place, after the frame without the view is presented.
  - On window close, `noteClosed()` (`Sources/MetalUI/WindowShell.swift:367-371`) dismantles every entry.
- **Retained subtrees.** A hosted element taints the retained record and the prepaint log with reason `"nativeView"` (`RetainedSubtree.swift:185`; precedents `Frame.swift:616, 1223`). It also taints the content-memo journal (`StateTable.swift:808`), so no ancestor replays it without a fresh build. A replayed subtree would otherwise make the view look removed.
  - Sibling subtrees, such as the chat pane, keep their own retention.

### 4.5 Input (`NV-G`)

**Clicks and the wheel.**
- The hosted element's `prepaint` inserts `pass.insertHitbox(visibleRect, id: id, opaque: true)`, a raw opaque hitbox as `MN-Z` uses.
- `Window` installs `host.nativeHitTest = { [weak self] point in … }`. It returns the token whose element is `topmostHitboxOwner(at: point)` (`Window.swift:4354`), else `nil`.
- `HostedViewsContainer.hitTest(_:)`:
  1. returns `nil` fast when the point is outside every wrapper;
  2. otherwise asks `nativeHitTest(windowPoint)`;
  3. returns `wrapper.hitTest(...)` (descending into the web view) or `nil`, so AppKit falls through to `MetalHostView`.
- **Results:**
  - A popover, sheet scrim, tooltip or ZStack overlay over the web view outranks it in MetalUI's own order, so MetalUI gets the click and the wheel.
  - An overlay with `allowsHitTesting(false)` has no hitbox, so the web view gets them.
  - The hosted hitbox is opaque, so MetalUI never hovers or scrolls what lies beneath.
- **Wheel and momentum** inside the web view reach the web view directly, because AppKit routes scroll by `hitTest`. No chaining to an enclosing MetalUI `ScrollView` (divergence, pending probe R12).

**Cursor.**
- `AppKitWindow.setPointerStyle` (`AppKitPlatform.swift:1360-1369`) and `MetalHostView.cursorUpdate` (`:156`) skip `cursor.set()` when `nativeHitTest(pointer) != nil`, so WebKit's cursor stands.
- Window-level tracking areas still feed MetalUI's hover. Human check `NV-H3`.

**Drag and drop.** The destination follows `hitTest`, so the web view receives drops over itself and MetalUI receives them elsewhere.

**Hidden view.** `NSView.hitTest` already skips hidden views; a hidden hosted view registers no hitbox.

### 4.6 Focus bridge (`NV-H`)

- **Registration.** The hosted element registers `Handlers` with `isFocusable` through `pass.registerHandlers` (`Passes.swift:482`). It does so when the view subtree has a key view (`nsView.canBecomeKeyView`, or a descendant's, computed on make and update), **or** while it holds the first responder. It takes its place in `tabOrder` with no `FocusRegistry` change.
  - `@FocusState` and `.focused($x, equals:)` on the representable then work as on any focusable.
  - The disabled gate applies (`Frame.swift:2007`).
- **MetalUI → native.** `Window.reconcileNativeFocus()` runs after the frame.
  - If `focusedElement` is a hosted id whose view is not first responder, it calls `host.focusNativeView(token, direction:)`. The direction is set by `dispatchFocusTraversal` (`Window.swift:4248`): `.forward` or `.backward`, else `.direct`. AppKit then:
    - `.forward`: `hostView.nextKeyView = nsView; window.selectKeyView(following: hostView)`;
    - `.backward`: `nsView.nextKeyView = hostView; window.selectKeyView(preceding: hostView)`;
    - `.direct`: `window.makeFirstResponder(nsView)`.

    `WKWebView` reads `window.keyViewSelectionDirection` in `becomeFirstResponder`, so Tab focuses the page's first element and Shift-Tab its last.
  - If a hosted view holds first responder but `focusedElement` is not its id (a `@FocusState` write, a sheet seating focus), it calls `host.resignNativeFocus()`, which is `makeFirstResponder(hostView)`.
- **Native → MetalUI.** AppKit observes `window.firstResponder` by KVO, installed on first attach (zero cost before). It reports `onNativeFocus`:
  - `.entered(token)` when the new responder is the hosted view or a descendant. `Window` calls `focus(hostedID)`, so the composer loses focus and `setTextInputArea(nil)` follows.
  - `.left(token, direction)` when it becomes `MetalHostView`, with the direction from `window.keyViewSelectionDirection`.
    - `.selectingNext` focuses the element after the hosted id in `tabOrder`, wrapping per `TI-J`.
    - `.selectingPrevious` focuses the one before.
    - `.directSelection` (a click on MetalUI) clears focus if it was the hosted id; the click then focuses the composer as usual.
- **Click sequencing.** A click on MetalUI content makes `MetalHostView` first responder inside `NSWindow.sendEvent` before `mouseDown` (`acceptsFirstResponder`, `AppKitPlatform.swift:69`), so the resign is reported before the press.
- **Leaving by Tab.** On `.entered`, AppKit re-points `nsView.nextKeyView = hostView` and `hostView.nextKeyView = nsView`. Only one hosted view is first responder at a time, so a single host view can be both neighbours. WebKit's `selectKeyView(following: self)` at the page's last element then lands on the host view with `.selectingNext`. A plain `NSView` that ignores Tab reaches the same path through `NSWindow.selectNextKeyView`.
- **Key equivalents while a hosted view is first responder.** `MetalHostView.performKeyEquivalent` (`:488`) is extended:
  - first it offers the event to the hosted responder (`hostedResponder.performKeyEquivalent`);
  - if that declines, it offers only the window-level shortcut stage (Button `.keyboardShortcut`s, commands), never the focus-chain `onKeyPress` or editing handlers.

  The final rule waits on probe R9. Cut, Copy and Paste reach the web view through the responder chain unchanged.
- **Modal sheet.** It seats focus in the sheet (`feat/sheet`'s `reconcileSheets`), so the web view is resigned. Its scrim hitbox makes `nativeHitTest` answer MetalUI, so the web view cannot be clicked.

### 4.7 Accessibility bridge (`NV-I`)

- **The node.** The hosted element emits an ordinary AX record: role `.group`, any `accessibilityLabel` and so on from modifiers, its frame. The tree builder needs no change.
- **The map.** `Window`, after the frame and only while collecting, fills `package var nativeViews: [AccessibilityNodeID: NativeViewToken]` on `AccessibilityTree`. That is a package stored property with an empty default and no public API. It is included in `hasSameStructure`.
- **AppKit bridge:**
  - Children: `AppKitAccessibilityElement.children` (`AppKitAccessibility.swift:702`) and `rootElements()` (`:247`) vend the hosted `NSView` in place of a native node's element. The view is resolved through `NSAccessibility.unignoredChildren(from: [nsView])`, so an ignored container is skipped.
  - Hit test: `hitTest(screenPoint:)` (`:253`) returns `nsView.accessibilityHitTest(point)` when the best node is native.
  - Focus: `focusedElement()` (`:272`) returns the window's first responder's unignored ancestor when the focused node is native.
- **Parent link.** `HostedViewClip` is AX-ignored and overrides `accessibilityParent()` to return `bridge.element(for: parentOf(nativeNode))`. Before activation it returns the host view. The web view's unignored-ancestor walk therefore climbs back into MetalUI's tree.
- **No duplicate exposure (`AB-B` kept).**
  - `HostedViewsContainer` is AX-ignored with `accessibilityChildren() → []`.
  - `HostContainerView.accessibilityChildren()` returns `super`'s answer without the container and overlay views. It is unchanged when they do not exist.
  - The native subtree therefore appears **only** in place, after a client's read of the host view activates the bridge and the next frame publishes.
- **SDL's `AccessKitTree`** ignores `nativeViews`.

**Alternative rejected:** a new `AccessibilityRole.nativeView` case. It is a public break on an exhaustive enum (`AccessibilityTree.swift:32-110`).

### 4.8 SDL and the portable story (`NV-J`)

- **Public API** `NSViewRepresentable` / `NSViewRepresentableContext`: `#if canImport(MetalUIAppKit)`. It does not exist on Linux or Windows, and Bismuth wraps its browser pane in the same `#if`. This is the clearest option, and matches `App.swift`'s existing guards.
- **The seam** is `package protocol NativeViewHosting: AnyObject` in `MetalUIPlatform`, portable, with `AnyObject` views.
  - `AppKitWindow` conforms (`Sources/MetalUIAppKit/AppKitNativeViews.swift`).
  - `HeadlessPlatformWindow` conforms as a recorder.
  - SDL's window does not conform. `Window` checks `platformWindow as? NativeViewHosting` once, on the registry's first use.
  - On a non-hosting platform (SDL on macOS), a hosted element lays out by its sizing rules, registers nothing and paints nothing. Its view is dismantled and never shown, with one debug log naming `NV-J`. Divergence row.
- **Package, not public.** No inventory rows and no migration entry for third-party `PlatformWindow` conformers. Revisit if a third backend wants it.

**Rejected:** a public `PlatformViewRepresentable` for SDL. There is no native view system there to host.

### 4.9 Test strategy (`NV-K`)

**Headless (`TestWindow` over `HeadlessPlatformWindow`, any platform)**
Uses the portable `PlatformViewRepresentable` with a fake `final class FakeView`; on macOS also real `NSView`s with no window.
- **Lifecycle:** order make → update; update on each build; with `Equatable`, no update while equal; dismantle on `if` removal, on `.id` change (old dismantled, new made), on window close; no make or dismantle across an abandoned (redo) frame; occurrence handling with duplicate `.id`s.
- **Placement:** the recorder holds every attach, detach, placement list and synced flag. Test layout rect, clip with radii, scroll offset, `.offset`, hidden vs culled vs removed, paint order across two hosted views.
- **Split:** `HeadlessWindowRenderer` records the cut sequence and the base and overlay run counts:
  - a popover over the view splits; a popover elsewhere does not;
  - a ZStack sibling over the view splits; an abutting divider does not;
  - the sheet splits;
  - a hosted view inside a popover cuts within layer 1;
  - a hosted view inside a compositing group cuts after the group quad.
- **`Scene` unit tests:** `drawListSplit` over straddling runs; `paints(over:fromSequence:)` with transforms and masks.
- **Input:** `nativeHitTest` answers the hosted token, `nil` under an overlay, and the token under an `allowsHitTesting(false)` overlay.
- **Focus,** simulated with `TestWindow.simulateNativeFocus(.entered/.left(direction))`:
  - Tab into the hosted id asks `focusNativeView(direction: .forward)`;
  - a left-forward event focuses the next `tabOrder` element;
  - direct-left clears it;
  - `@FocusState` reflects it;
  - a sheet resigns it.
- **AX:** the published tree maps the node to the token.
- **Cost:**
  - Existing pins unchanged: `theRedoneWorkFieldsAddNothingToAnIdleFrame` at 222 allocations and its bytes, `Hitbox` stride 736, `RetainedRecord` 248.
  - A new `aWindowWithoutNativeViewsCostsWhatItDid`: same element requests and no more allocations than a same-process master-shaped control, the `aWindowWithNoBackdropCostsTheSameSteadyFrameAsBefore` pattern.
  - `aStaticNativeViewIdlesWithNoFrame`: the display link pauses and nothing is sent.
  - `anUnchangedNativeFrameSendsNoPlacementAndPresentsAsync`.
  - Pinned allocations for one frame with a hosted view under `SWIFT_DETERMINISTIC_HASHING=1`.

**Real `NSWindow`, off-screen** (`MetalUIPlatformTests` / AppKit suites, as `appKitTitleBarButtonsAreAtTheirPlacementOnEveryFrameOfALiveResize` does)
- View order: host, container, overlay. Hit routing through `contentView.hitTest`.
- Frames set and the overlay layer hidden within one turn, with `presentsWithTransaction` set only on synced frames (read the layer).
- KVO events for `makeFirstResponder`.
- `keyViewSelectionDirection` seen by a recording `NSView` in `becomeFirstResponder` on forward and backward entry and on leaving.
- `performKeyEquivalent` order.
- AX: an element's `accessibilityChildren` contains the `NSView`; the wrapper's `accessibilityParent` is the MetalUI element; `HostContainerView`'s AX children exclude the container.
- Live resize: in `setFrame(_:display:)` steps the hosted frame equals the layout before any run-loop turn.
- A real `WKWebView` is not used in automated tests.

**Human checks (group `NV-H`, in `docs/verification/human-checks.md`), with a demo `METALUI_NATIVE_VIEW_DEMO=1`** (chat-like pane plus `WKWebView` in an `HSplitView`, `#if canImport(WebKit)`):
1. Live resize and split drag: no lag, tear or one-frame skew between the web view and Metal content.
2. Popover, tooltip, sheet and wash, drag preview and a ZStack badge over the web view. Materials show their tint.
3. Cursor over the web view, and over overlays above it.
4. Click into the page and type; click the composer and it resigns. Tab and Shift-Tab in and out of page content.
5. Wheel and momentum stay in the page.
6. VoiceOver reads page content in place, and hit-test and focus follow.
7. IME in the page.
8. Drag text from the page to the composer.
9. Move to a display with another scale; full screen; minimise; dark mode switch.
10. Toggling sync between frames never shows an older frame.

---

## 5. Internal interfaces (new files and changes)

**`Sources/MetalUIPlatform/NativeViewHosting.swift`** (new, portable)
```swift
package struct NativeViewToken: Hashable, Sendable { package let rawValue: UInt64 }
package struct NativeViewPlacement: Equatable {
    package var token: NativeViewToken
    package var frame: Bounds<Pixels>      // laid-out rect, window points, top-left, after .offset/scroll
    package var clip: Bounds<Pixels>       // activeClip, window points
    package var clipRadii: Corners<Pixels>
    package var opacity: Float
    package var isVisible: Bool
}
package enum NativeFocusDirection: Sendable { case direct, forward, backward }
package enum NativeFocusEvent: Sendable { case entered(NativeViewToken), left(NativeViewToken, NativeFocusDirection) }

@MainActor package protocol NativeViewHosting: AnyObject {
    func attachNativeView(_ view: AnyObject, token: NativeViewToken)        // hidden until placed
    func detachNativeView(token: NativeViewToken)
    /// Before finishFrame: the overlay cut (scene sequence) or nil, and whether this frame presents with the CA transaction.
    func prepareNativeFrame(overlayFromSequence: Int?, synced: Bool)
    /// After a successful finishFrame, in the same turn; paint order = z order. Sent only when changed.
    func applyNativePlacements(_ placements: [NativeViewPlacement])
    var nativeHitTest: (@MainActor (Point<Pixels>) -> NativeViewToken?)? { get set }
    var onNativeFocus: (@MainActor (NativeFocusEvent) -> Void)? { get set }
    func focusNativeView(token: NativeViewToken, direction: NativeFocusDirection)
    func resignNativeFocus()
}
```

**`Sources/MetalUIScene/Scene.swift`** (methods only):
- `package var emissionCount: Int`
- `package func drawListSplit(atSequence: Int) -> (base: [DrawRun], overlay: [DrawRun])`
- `package func paints(over rects: [MUIBounds], fromSequence: Int) -> Bool`
- `DrawRun` gets a `package init`.

**`Sources/MetalUIRender/Renderer.swift`:** a `runs:` parameter on `encode`, `encodeSinglePass` and `encodeWithBackdrops`; `degradesBackdrops:` for the overlay range.

**`Sources/MetalUIRender/MetalWindowRenderer.swift`:**
- `package var overlaySurface: (any RenderSurface)?`, `package var pendingSplit: Int?`, `package var pendingSynced: Bool`;
- in `finishFrame`: the late overlay acquire, the two encodes, and the synced present path;
- a package `presentsAfterScheduling` hook on `RenderSurface`, with a default of today's behaviour.

**`Sources/MetalUIAppKit/MetalLayerSurface.swift`:** `presentsWithTransaction` and `presentScheduled(onPresented:)`.

**`Sources/MetalUIAppKit/AppKitNativeViews.swift`** (new):
- `HostedViewsContainer`, `HostedViewClip`, `OverlayMetalView`;
- `extension AppKitWindow: NativeViewHosting`;
- the `firstResponder` KVO;
- in `AppKitPlatform.swift`: edits to `HostContainerView.accessibilityChildren`, `MetalHostView.performKeyEquivalent` and `cursorUpdate`, and `AppKitWindow.setPointerStyle` and `syncSurfaceGeometry`.

**`Sources/MetalUIAppKit/AppKitAccessibility.swift`:** native-node vending in `children`, `rootElements`, `hitTest` and `focusedElement`.

**`Sources/MetalUIPlatform/AccessibilityTree.swift`:** `package var nativeViews: [AccessibilityNodeID: NativeViewToken] = [:]`.

**`Sources/MetalUI/`:**
- `NativeViewRegistry.swift` (new);
- `NativeViewElement.swift` (new: the portable `PlatformViewRepresentable` and the shared layout, prepaint and paint);
- `NSViewRepresentable.swift` (new, macOS);
- `WindowNativeViews.swift` (new: `reconcileNativeViews`, `reconcileNativeFocus`, the `onResize` synchronous draw, the native focus handler, dismantle on close);
- `SurfaceRegistry.swift` (`var native: NativeViewRegistry?`; `rollbackBuild` forwards);
- `Frame.swift` (method-only `noteNativeViewPaint(...)`, `windowRect(of:)`, and the pending-cut resolve at composite-scope close).

**`Sources/MetalUITesting/`:**
- `HeadlessPlatformWindow+NativeViews.swift` (the recorder);
- `HeadlessWindowRenderer` records the split;
- `TestWindow` package queries `nativeViewPlacements`, `lastNativeSplit`, and `simulateNativeFocus(_:)`.

---

## 6. Cost accounting

| Situation | Cost |
|---|---|
| No hosted view, ever | One `surfaceRegistry.native == nil` check per frame. No `NSView`, layer, KVO or protocol call. `SurfaceRegistry` +8 bytes per window (no per-frame allocation in `Window` paths). Pins unchanged. |
| Hosted view, idle | No frame is drawn (the link pauses). Zero CPU. |
| Hosted view, frame drawn, placements unchanged, no overlap | One `[NativeViewPlacement]` comparison and an allocation-free suffix overlap scan. Single drawable, async present. |
| Placements changed / split toggled / resize | `presentsWithTransaction` and `waitUntilScheduled` for that frame. |
| Split frame | A second drawable (overlay, window-sized) and a second render pass in the same command buffer. The overlay is freed after 1 s unused. |
| Hosted element itself | One `pass.environment` snapshot per build (counted, `EV-O`), make/update, an unkeyed leaf, a hitbox, a focus entry, an AX record while collecting. |

---

## 7. SwiftUI probe plan

Add `docs/probes/swiftui-nsviewrepresentable-app.swift`, a GUI app. Its header records the output and how to run it (`SA-O`). Use a logging `NSView` subclass: it logs `setFrameSize`, `viewDidMoveToWindow` / `viewDidMoveToSuperview`, `becomeFirstResponder` / `resignFirstResponder` with `window.keyViewSelectionDirection`, `isHidden` and `alphaValue` changes, and `layout`, each with a monotonically increasing counter. Arms:

- **R0 order.** Calls of `makeCoordinator`, `makeNSView`, `updateNSView`, `sizeThatFits` at first appearance. Is `update` called right after `make`? Are `superview` and `window` set during `make` and during the first `update`?
- **R1 update frequency.** Update counts for:
  - a parent `@State` change the representable does not read;
  - a change it does read;
  - an unrelated sibling hover;
  - a window resize;
  - `colorScheme` and `isEnabled` changes;
  - the same with an `Equatable` representable.
- **R2 sizing.**
  - Proposals passed to `sizeThatFits` (nil, 0, ∞, concrete) and how often.
  - Without `sizeThatFits`: an intrinsic-size view with hugging and compression priorities 250/750/1000; a `noIntrinsicMetric` view (WKWebView-like) under `.fixedSize()`, in an `HStack`, in a `ScrollView`.
  - `invalidateIntrinsicContentSize` → re-measure?
- **R3 dismantle timing.** Relative to `onDisappear`; whether the view is still in a superview or window inside `dismantleNSView`; on `if` removal, `.id` change (old dismantled before or after the new make), window close, `LazyVStack` scroll-off.
- **R4 hidden.** `.hidden()`, `.opacity(0)`, `.frame(width: 0)`: in the hierarchy? `isHidden`, `alphaValue`? Dismantle?
- **R5 clip and effects.** Under `.clipShape(RoundedRectangle(20))`, `.clipped()`, a scrolled `ScrollView`, `.offset`, `.scaleEffect(0.5)`, `.rotationEffect`, `.opacity(0.5)`, `.shadow`: record the superview chain (classes, `masksToBounds`, `cornerRadius`, `mask`, transform) and the frame.
- **R6 z-order.** `ZStack { Rep; Color.red.opacity(0.5) }`, `.overlay(Badge)`, `.popover` anchored over it, `.sheet` (a native window: is the parent dimmed?), `.help` tooltip. Capture with `docs/probes/window-capture/capture.sh`.
- **R7 hit-testing.** A ZStack overlay with and without `allowsHitTesting(false)`; `.disabled(true)` on the representable; `.onTapGesture` on it; `.contentShape`.
- **R8 focus and Tab.** `TextField`, representable `NSTextField`, `TextField`:
  - Tab and Shift-Tab order;
  - a click into the representable: does `@FocusState` (with `.focused`) update?
  - a click on a SwiftUI `TextField`: does the representable resign?
  - a `@FocusState` write to the representable: does it become first responder?
  - Full Keyboard Access on and off.
- **R9 key equivalents.** With an `NSTextView` representable first responder: does a `Button` `.keyboardShortcut("k")` fire? Does an `onKeyPress` on an ancestor see keys? Which wins ⌘A, ⌘C and a ⌘-shortcut both claim?
- **R10 AX.** The AX path from window to the `NSView`: roles, any wrapper group, `AXParent` of the `NSView`. Do `accessibilityLabel` / `accessibilityHidden` on the representable apply? Children order relative to SwiftUI siblings.
- **R11 Context.** The environment visible in make and update (`colorScheme`, `isEnabled`, `font`, `layoutDirection`). `transaction.animation` inside `withAnimation`. Does SwiftUI animate the `NSView`'s frame?
- **R12 scroll chaining.** The wheel in an `NSScrollView` representable inside a SwiftUI `ScrollView`, at the content edge.
- **R13 geometry.** Is the frame pixel-aligned? Is the `NSView` a direct subview of the hosting view or inside a wrapper? `autoresizingMask`.
- **R14 live resize.** Is the `NSView` frame set within the same CA transaction as SwiftUI's content? Log `CATransaction` and `CACurrentMediaTime` stamps in `setFrameSize` against the hosting view's layout. This is partly a human check.

---

## 8. Staged implementation plan (5 PRs)

**Stage 1: probe and portable core (no AppKit visuals).**
- Run probe R0–R4, R8 (code-level), R11. Decisions doc `NV-A`, `NV-B`, `NV-C`, `NV-J`, `NV-K`.
- `NativeViewHosting.swift` (protocol and types), `NativeViewRegistry.swift`, `NativeViewElement.swift` (`PlatformViewRepresentable` with layout, prepaint and paint; taints; placement from paint; `noteNativeViewPaint`).
- `NSViewRepresentable.swift` (public API forwarding to the core).
- `SurfaceRegistry.native`; `WindowNativeViews.swift` (attach, place, detach, dismantle; close; non-hosting fallback).
- `HeadlessPlatformWindow` recorder and `TestWindow` queries.
- **Tests:** lifecycle, identity, hidden vs removed, abandoned frame, placements with clip, scroll and offset, retained-ancestor safety, cost pins, a non-hosting platform.
- **Docs:**
  - the decisions doc; the `NV-` row in `decision-prefixes.md`;
  - inventory rows (class A for `NSViewRepresentable` and `NSViewRepresentableContext`);
  - retire the `docs/divergences.md:383` row and amend `MV-F` item 6;
  - reserve 1135–1144; the record.

**Stage 2: AppKit host, clip, input and frame sync.**
- `AppKitNativeViews.swift`: `HostedViewsContainer`, `HostedViewClip` (rect, radii, mask, opacity), `AppKitWindow: NativeViewHosting`, `hitTest` routing through `nativeHitTest`, cursor suppression.
- `MetalLayerSurface.presentsWithTransaction` and `presentScheduled`; `MetalWindowRenderer` synced path; synchronous draw on resize; CATransaction application.
- Amend `WB-I`. Rulings `NV-E`, `NV-F`, `NV-G`.
- **Tests:** real `NSWindow` hierarchy and hit routing, layer flags per frame, live-resize steps, the headless synced-flag decision.
- Human checks `NV-H1`, `H3`, `H5`, `H9`.

**Stage 3: Z-order split and overlay layer.**
- `Scene.emissionCount`, `drawListSplit`, `paints(over:fromSequence:)`.
- `Renderer` with `runs:` and `degradesBackdrops:`.
- `MetalWindowRenderer` overlay surface and late acquire; `OverlayMetalView` with idle release.
- Pending cut through composite scopes. Headless renderer split recording.
- Ruling `NV-D`; divergences (interleaved overlap, overlay materials, effects).
- **Tests:** split math, popover, sheet, ZStack, divider, in-popover and in-group cuts; a single drawable when there is no overlap; overlay release; cost pins.
- Human check `NV-H2`, `H10`.

**Stage 4: focus and keyboard.**
- Focusable registration rule.
- `reconcileNativeFocus` and `focusNativeView` / `resignNativeFocus` with `selectKeyView`.
- `firstResponder` KVO and `onNativeFocus` handling (forward, backward, direct).
- `dispatchFocusTraversal` direction capture.
- `performKeyEquivalent` extension per probe R9; sheet interplay.
- Ruling `NV-H`.
- **Tests:** headless simulation; real-window direction recording; `@FocusState`; click resign order.
- Human checks `NV-H4`, `H7`.

**Stage 5: accessibility, demo and closeout.**
- `AccessibilityTree.nativeViews`, filled by `Window` while collecting.
- AppKit bridge vending, hit test and focus; `HostedViewClip.accessibilityParent`; `HostContainerView` AX children filter.
- Ruling `NV-I`.
- Demo `METALUI_NATIVE_VIEW_DEMO=1` (WKWebView, `#if canImport(WebKit)`).
- Remaining probe arms R5–R7, R9, R10, R12–R14 folded into divergence rows.
- `docs/api-overview.md`, a `docs/guides` entry, the `docs/verification/voiceover-script.md` addition, the `docs/rules` shard sentences (drawing, input-focus, app-shell), CLAUDE.md counts line.
- **Tests:** activation laziness (nothing native vended before `.activate`), in-place children, parent chain, hit test, focus.
- Human check `NV-H6`.

---

## 9. Expected divergences (block 1135–1144)

1. **Update frequency.** `updateNSView` runs on every build of the representable. With `Equatable`, it runs only when the value or its declared `@Environment` readings change. Final wording waits on R1.
2. **Interleaved content between two overlapping hosted views** paints above both (one overlay layer).
3. **Materials and glass** painted above a hosted view draw their flat tint (`BB-I`). They blur neither the native pixels nor the MetalUI content beneath.
4. **Render effects on a hosted view:** only translation (scroll, `.offset`) and opacity apply. A uniform `.scaleEffect` resizes rather than scales. Rotation, 3D, blur, shadow, compositing group and non-rounded-rect masks do not touch native pixels. Clips are rects with corner radii. Content inside the same compositing group that paints after the view stays beneath it.
5. **Transitions and drag previews:** a removal transition has no native ghost (the view leaves at once), and a drag preview does not capture native pixels.
6. **SDL:** `NSViewRepresentable` does not exist on Linux and Windows. On macOS under the SDL backend a hosted element lays out and shows nothing.
7. **Scroll chaining:** a wheel the native view does not consume does not scroll an enclosing MetalUI `ScrollView` (if R12 shows SwiftUI chains).
8. **Keys while a native view is first responder:** only Button shortcuts and commands run. `onKeyPress`, keymaps and focus-chain handlers do not. Final wording waits on R9.
9. **Accessibility:** the native subtree is exposed only after a client activates the bridge (`AB-B`), and in place, never at window level.
10. **`NSViewControllerRepresentable`** is not offered. `NSViewRepresentable.sizeThatFits` takes `ProposedSize` (MetalUI's spelling) where SwiftUI's takes `ProposedViewSize`.

---

## 10. Risks and open questions for implementers

- **The `presentsWithTransaction` toggle and two-layer ordering** (`NV-H10`). If it shows a reorder, fall back to synced presents for the whole time a split is on.
- **Cursor arbitration** between `MetalHostView`'s window-wide tracking area and WebKit's. The design relies on AppKit routing `cursorUpdate` by `hitTest`; verify with `NV-H3`.
- **WebKit's leave-by-Tab path** (`selectKeyView(following:)` from `WKWebView` at the page edge): verify on a real page.
- **Associated-type inference** for `NSViewRepresentable`'s `ProposalElement` defaults. If inference is fragile, declare `typealias LayoutState = Int` in the extension, or use a public opaque `NativeViewSlot`.
- **The suffix overlap scan cost** on very large suffixes (a long transcript painted after the browser). Pin it allocation-free. If it shows in traces, cache "no overlap" per placement and scene-serial.
- **`waitUntilScheduled` on the main thread during live resize** with three drawables in flight. Watch for stalls; `maximumDrawableCount` is untouched.

### Critical files for implementation
- /Users/maxburger/Developer/worktrees/MetalUI/native-view-hosting/Sources/MetalUIAppKit/AppKitPlatform.swift
- /Users/maxburger/Developer/worktrees/MetalUI/native-view-hosting/Sources/MetalUIRender/MetalWindowRenderer.swift
- /Users/maxburger/Developer/worktrees/MetalUI/native-view-hosting/Sources/MetalUIScene/Scene.swift
- /Users/maxburger/Developer/worktrees/MetalUI/native-view-hosting/Sources/MetalUI/Window.swift
- /Users/maxburger/Developer/worktrees/MetalUI/native-view-hosting/Sources/MetalUI/SurfaceRegistry.swift (with `Frame.swift:3721` `drawSurface` as the placement model)
