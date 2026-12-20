# Native view hosting (`NSViewRepresentable`) — decisions

Rulings for hosting an arbitrary `NSView` (a `WKWebView` is the first customer: Bismuth's browser pane) inside a MetalUI
window. Prefix `NV-`. Design (approved): `specs/2026-12-07-native-view-hosting-design.md`. Probe:
`docs/probes/swiftui-nsviewrepresentable-app.swift` (arms `R0`..`R4`, `R11`; two identical runs; the other arms
`R5`..`R7`, `R10`, `R12`..`R14` need a key window or real input and wait for their stages and for human check `NVH`; `R8` and `R9` are `docs/probes/swiftui-nsviewrepresentable-focus-app.swift`, run with posted events into the probe's own key window). Record:
`../record/488-native-view-hosting.md`. Branch `feat/native-view-hosting` from `3b718d02`. Divergence block 1135–1154
(`docs/rules/divergence-labels.md`; extended by record 493). Probe `docs/probes/swiftui-nsviewrepresentable-ax.swift` (arm `R10`, stage 5, two identical runs).

**Stage 1 (record 488) is the probe, the portable core and the public API; stage 2 (record 490, `NV-E`, `NV-F`, `NV-G`) is the
AppKit host: the container and wrappers, clip, hit testing, the cursor, frame sync and the intrinsic-size hook; stage 3 (record
492, `NV-D`) is the z-order split and the overlay layer.** **Stage 4 (record 493, `NV-H`) is focus and the keyboard; stage 5 (record 494, `NV-I`) is accessibility, the demo and the closeout.** Records: `../record/490-native-view-hosting-appkit.md` (branch
`feat/native-view-hosting-2`), `../record/492-native-view-hosting-overlay.md` (branch `feat/native-view-hosting-3`), `../record/493-native-view-hosting-focus.md` (branch `feat/native-view-hosting-4`).

**Next unused id: `NV-L`.**

## NV-A — the public API is `NSViewRepresentable` and `NSViewRepresentableContext`, macOS only (class A)

SwiftUI's protocol with its hooks: `makeNSView(context:)`, `updateNSView(_:context:)`, `static dismantleNSView(_:coordinator:)`,
`makeCoordinator()` (`Coordinator` defaults to `Void`) and `sizeThatFits(_:nsView:context:)` (macOS 13). The context carries
`coordinator`, `environment` and `transaction`. The protocol refines `ProposalElement`, so a representable is placed by
MetalUI layout like any element, with `LayoutState == Int` (its occurrence) and `PrepaintState == Void`. It is declared under
`#if canImport(MetalUIAppKit)` and does not exist on Linux and Windows (`NV-J`).

Probe `R0`: SwiftUI's order is `makeCoordinator`, `makeNSView` (no superview, no window; the environment is there), **one**
`updateNSView` (superview set, window not yet), then `sizeThatFits` with the proposal, `0x0`, `infxinf` and `nilxnil`.
MetalUI makes and updates in layout, before measurement, in that order.

`R11`: the context's environment carries `colorScheme`, `isEnabled`, `layoutDirection` and `font` in make and update;
`transaction.animation` is set in an update made inside `withAnimation` and `nil` under a plain change; a frame change under
`withAnimation` animates the `NSView`'s frame (MetalUI animates the layout that places it).

Differences, each a divergence: `sizeThatFits` takes MetalUI's `ProposedSize` where SwiftUI's takes `ProposedViewSize`, and
`NSViewControllerRepresentable` is not offered (1139). Public declarations owe inventory rows (`docs/probes/closeout-inventory-map.tsv`).

## NV-B — identity, lifetime and update frequency

**Key.** `(GlobalElementID, occurrence)`, the occurrence counting the hosted elements with that id reached by layout this
build (`SurfaceRegistry`'s rule), so siblings sharing one `.id` (divergence 72) are separate views. **Home.** One
`NativeViewRegistry` per window, created lazily as `SurfaceRegistry.native`: no stored property on `Frame`, `Hitbox`,
`FocusRegistry`, `Scene` or a retained record (the size pins hold), one optional per window, one check per frame for a window
that never hosts a view.

**Update frequency** (probe `R1`, six representables). `updateNSView` runs once after the make, then **only when the value
changed** — SwiftUI compares the fields it can, so a parent's re-render, a sibling's state change and a window resize ran
none — or when an `@Environment` the representable **declares** changed. A representable whose fields SwiftUI cannot compare
(an enum holding a `CGSize`) updated on every parent re-render. MetalUI: an `Equatable` representable is skipped while it
equals the last updated value; a value that is not `Equatable` counts as changed; and since the declaration of an
`@Environment` is not visible to the registry, the environment re-runs the update when `isEnabled`, `colorScheme`,
`layoutDirection`, `locale`, `dynamicTypeSize`, `displayScale` or `controlSize` changed (never for a resize). Divergence 1135
(the design guessed "every build unless `Equatable`"; the probe shows SwiftUI skips for comparable values).

**Dismantle** (probe `R3`). `dismantleNSView` runs **with the view still in its superview and window**, then the view leaves:
MetalUI dismantles, then detaches (the design said the reverse; follow SwiftUI). Order on an `if` removal: the parent's
update, `dismantleNSView`, `onDisappear`. On a changed `.id` the new view is made and updated **before** the old one is
dismantled. Removal is decided from the **last** build of a presented frame (several builds make one: the scheme settle, the
lifecycle build, a redo) and carried out after `finishFrame` returned true, inside `StateDispatch.dispatching(to:)` so a write
it makes is its element's. Closing the window dismantles every view (SwiftUI does when the hosting view is released: a close
alone dismantled nothing, `R0`). A `LazyVStack` row scrolled out kept its view and fired `onDisappear` (`R3`); MetalUI
dismantles a row its lazy container stops building (divergence 1136).

**Hidden** (probe `R4`). `.hidden()` makes and updates the view and never puts it in a window, no dismantle;
`.opacity(0)` and `.opacity(0.5)` keep it in the window with the alpha on a wrapper superview (the view's own alpha stays 1);
`.frame(width: 0)` keeps it in the window at 0 wide. MetalUI: built and **not painted** (`.hidden()`) is kept with
`isVisible == false`; painted and **culled** (opacity 0, clipped out, scrolled out, zero size) is kept with
`isVisible == false` and its frame; not built in the last build is dismantled.

**Abandoned builds** (`RK-M`). `rollbackBuild()` clears the per-build scratch (occurrences, alive set, painted placements)
and keeps the entries: a redo finds the view the attempt made and makes, updates and dismantles nothing again.

**Retained subtrees.** A hosted element taints the paint and prepaint recorders and the content-memo journal with
`"nativeView"` (`Frame.taintRetention`, `PrepaintLog.taint`), so no ancestor replays it away (a replayed subtree would make the
view look removed); siblings keep their retention. No `RetainedRecord` or `RetainLog` field is added.

## NV-C — sizing

Layout is one unkeyed native leaf (its ancestors re-measure each build). Its measure: a non-`nil` `sizeThatFits` answer is the
size whatever the proposal (probe `R2`); otherwise per axis, a view with no intrinsic size (`NSView.noIntrinsicMetric`, a
`WKWebView`) takes the proposal and **0 on a `nil` proposal** (`.fixedSize()` gave `0x0`, a `ScrollView` a 0 height — not
`GPUSurface`'s 10); a view with an intrinsic size takes it on a `nil` proposal, **stretches to a larger proposal unless
content-hugging is high** (default 250 stretches; 260 stretches, 265 keeps) and **keeps its intrinsic size under a smaller one
unless compression resistance is low** (default 750 keeps; 740 shrinks, 745 keeps). The two bands left (261–264, 741–744) are
unmeasured: MetalUI splits them at 263 and 743. `invalidateIntrinsicContentSize` re-measures in SwiftUI (frame `120x40` →
`200x60`, `sizeThatFits` asked once more); MetalUI re-measures on the next build, and **stage 2 dirties the window for it** (`NV-G`).

## NV-J — one portable seam, a public API on macOS only, a fallback elsewhere

`package protocol NativeViewHosting: AnyObject` in `MetalUIPlatform` is the whole seam, with `AnyObject` views: attach,
detach, `prepareNativeFrame`, `applyNativePlacements` (every attached view in paint order, unpainted ones last with
`isVisible == false`, **sent only when the list changed**), `nativeHitTest`, `onNativeFocus`, `focusNativeView`,
`resignNativeFocus`. Stage 1 uses attach, detach and the placements; the rest is declared so the seam is whole.
`PlatformViewRepresentable` is the same five hooks over `AnyObject`, `package`, so the registry, the lifecycle and the
placement run and are tested on every platform. **`HeadlessPlatformWindow` conforms as a recorder.** `AppKitWindow` conforms
from stage 2 (`NV-E`..`NV-G`), so the AppKit fallback of stage 1 is gone.

SDL's window does not conform. A window that conforms and answers `hostsNativeViews == false` (a test's switch) is the same.
A hosted element there lays out by its sizing rules, registers nothing and shows nothing; its view is made and dismantled as
usual and never attached (divergence 1138). `NSViewRepresentable` itself is not public off macOS: Bismuth wraps its browser pane
in the same `#if`. No public `PlatformViewRepresentable`: there is no native view system on SDL to host.

## NV-K — tests

Headless, on every platform, over a fake `AnyObject` view and `HeadlessPlatformWindow`'s recorder (`TestWindow`'s `package`
queries: placements, attach and detach events, counts): lifecycle order; the `Equatable` skip and the environment re-run;
`withAnimation` in the context; dismantle on `if`, on `.id` and on close, with the attached count at dismantle time; a redo
frame; duplicate ids; hidden, culled and removed; placements with a laid-out rect, a rounded clip, an `.offset` and a scroller;
paint order; a retained ancestor; the non-hosting fallback; the sizing table and its layout. On macOS a real `NSView` through
the public protocol. **Cost:** `aWindowWithoutNativeViewsCostsWhatItDid` pins element requests exactly and allocations at most
master's, measured on a detached worktree of `3b718d02`; `aStaticNativeViewIdlesWithNoFrame`;
`aFrameWithAHostedViewCostsItsPinnedAllocations` pins this branch's measured numbers under `SWIFT_DETERMINISTIC_HASHING=1`
(a hosted element has no master). The existing size pins hold: `theRedoneWorkFieldsAddNothingToAnIdleFrame`, the `Hitbox`
stride 736, `RetainedRecord` 248.

## NV-E — frame sync: a transactional present only for a frame that moved a hosted view, and a synchronous draw inside a resize (class M)

A window with a hosted view tells its platform, before `finishFrame`, whether the frame is **synced** (`NativeViewHosting.prepareNativeFrame(overlayFromSequence:synced:)`; the overlay cut is stage 3's and is always `nil` here). Synced is exactly: the placement list this build produced differs from the one last sent (a view attached, moved, resized, re-clipped, re-rounded, faded, shown, hidden, reordered or about to leave) **or** the frame is drawn from inside a resize. Nothing else: a static web view beside streaming chat content presents async, so typing and streaming keep record 268's latency. `NativeViewRegistry.attachNewViews` makes the list once and `finishFrame` sends that same list, so the decision costs no second allocation.

AppKit side: `MetalWindowRenderer.pendingSynced` (set by `AppKitWindow.prepareNativeFrame`, consumed and cleared by `finishFrame`) switches the frame's present to commit, `waitUntilScheduled()`, `drawable.present()` (the `package` `TransactionPresentingSurface`, `MetalLayerSurface`), with `CAMetalLayer.presentsWithTransaction` **on for that frame and off again at the next one** (read back in `aFrameIsPresentedWithTheTransactionOnlyWhenItMovedAHostedView`); the `FP-F` presented handler is attached to the same drawable. `AppKitWindow.applyNativePlacements` then runs in the same main-thread turn inside `CATransaction.begin(); setDisableActions(true) … commit()`, which is nested in the implicit transaction the present joins: the drawable and the `NSView` frames land in one Core Animation commit. A window that never hosts a view never casts its surface (`transactionLeftOn` is `false`) and never sets the flag.

**Resize.** `Window.drawNativeResizeFrame` (called from `platformWindow.onResize`) draws the frame **inside the callback**, which is inside AppKit's `setFrameSize`, when a view is attached and the content size or scale differs from the last one drawn this way (`setFrameSize` runs several times per step); the frame is synced. So in `setFrame(_:display:)` steps the hosted view's frame is the layout's before any run-loop turn (`liveResizeStepsPlaceTheHostedFrameBeforeAnyRunLoopTurn`, 30 steps, 0 off). Windows without hosted views keep the tick. **Not yet measured:** whether the toggle ever shows an older frame and how `waitUntilScheduled` behaves on the main thread through a long live resize (human checks `NVH`, design §10). A split-pane drag is ordinary input and needs nothing more: one build gives the view's frame and MetalUI's pixels.

## NV-F — clipping: one wrapper per hosted view, the clip's rect and radii, the opacity on the wrapper (class M; divergence 1141)

`HostedViewClip` (`AppKitNativeViews.swift`), a flipped, layer-backed `NSView` per hosted view inside `HostedViewsContainer`: its frame is the clip in force where the view paints (`Frame.activeClip`, the intersection of every ancestor clip and scroll viewport, after the flattening effects) **intersected with the view's own frame when no corner is rounded** (a window-sized masking layer per view is for nothing); `layer.masksToBounds`; equal radii are `cornerRadius`, unequal radii a `CAShapeLayer` mask built in the layer's own geometry and rebuilt only when radii or size change; `alphaValue` is the painted opacity (**on the wrapper, as SwiftUI puts it: probe `R4`**, the view's own alpha stays 1); the user's view is its only child at its laid-out frame relative to the wrapper. Everything is rounded to the backing pixel grid (a web view's text blurs off it). Wrapping leaves the app's view unmutated (`masksToBounds` on the view would clip to the view, not to the ancestor clip). `apply` is skipped for a placement equal to the last one. The wrapper's `hitTest` returns the hosted view or `nil` (its own area is MetalUI's). Paint order is z order: `HostedViewsContainer.apply` sorts the wrappers by their rank in the list (`sortSubviews`, in place, so no view leaves its window) only when they are out of order.

Probe `R5` (the superview chain SwiftUI builds under a clip, an offset, a scale) is still unrun and stays human check `NVH1`; this ruling takes the flattening-effect rule stage 1 shipped (`Frame.windowRect(of:)`).

## NV-G — input: MetalUI's hitbox order decides, the cursor stands over a view MetalUI does not outrank (class M; amends `WB-I`)

The hosted element's prepaint registers an **opaque** hitbox over its bounds (`NativeViewCore.prepaint`; not on a window that cannot host, `NV-J`), so the one ranking `(layer, registration order)` (`topmostHitbox`) places the view against every popover, scrim, ZStack sibling and tooltip, and nothing beneath the view hovers or scrolls. `Window` installs `nativeHitTest`: the token of the hosted view whose element owns `topmostHitboxOwner(at:)` (two siblings sharing an id: the one whose sent frame holds the point). `HostedViewsContainer.hitTest` answers `nil` fast outside every shown wrapper, otherwise asks `nativeHitTest`, then returns the wrapper's hit (the view or a descendant) or `nil`, which lets AppKit fall through to `MetalHostView`. An overlay with `allowsHitTesting(false)` has no hitbox, so the view keeps its clicks and its wheel (momentum included: AppKit routes scroll by `hitTest`). Hidden and culled views are hidden wrappers, which `NSView.hitTest` skips. Drag and drop destinations follow `hitTest`.

**Cursor.** `MetalHostView.cursorUpdate` and `AppKitWindow.setPointerStyle` do not set MetalUI's cursor while the pointer is over a hosted view MetalUI does not outrank (`AppKitWindow.pointerIsOverNativeView`, from the same hit test), so the view's own tracking areas decide. Pinned with an injectable pointer location (`pointerLocationOverride`); the real arbitration against WebKit is human check `NVH13`.

**`WB-I` amended** (`2026-11-13-window-backdrop-decisions.md`): the content view's subviews are `[effect?, host, container?]`; the container is made by the first hosted view, is AX-ignored and answers `accessibilityChildren() == []`, so the native subtree appears at window level nowhere (stage 5 vends it in place). The design's extra `HostContainerView.accessibilityChildren` filter was dropped: AppKit already lists only the host view there, the container's own empty answer is the guard (mutation: the container answering `super` reddens `theContainerIsMadeByTheFirstHostedViewAboveTheHostView`).

**Carried from stage 1 (`NV-C`): `invalidateIntrinsicContentSize`.** Measured on AppKit: an `NSView` with `translatesAutoresizingMaskIntoConstraints == true` (the default) reports nothing to its superview or window when it invalidates, and pinning it with constraints so the engine reports stops reporting as soon as the pins' priority beats the view's hugging and compression ones (they must, or the frame is not MetalUI's). So the one hook is the method itself: `IntrinsicSizeInvalidation` wraps `NSView.invalidateIntrinsicContentSize`'s implementation **once per process, when the first view is hosted**; the wrapper calls the original, then a handler only for a view in its table (identity, removed when the view leaves). `Window` marks itself dirty from it (not while a frame is being built: that build measures it anyway), and the unkeyed leaf re-measures every build, so the view's new size lands on the next frame (`invalidatingAHostedViewsIntrinsicSizeMeasuresItAgain`). Cost: nothing for an app that hosts no view (the method is untouched); one dictionary lookup per invalidation of any view for an app that does. Divergence 1140: a subclass that overrides the method without calling `super` is not heard.

## NV-D — z-order: the draw list is cut where the lowest hosted view painted and drawn into a second, transparent layer above the views, only on a frame where what paints after the cut overlaps a visible view (class M; divergences 1142–1144)

A hosted view is a real `NSView` above `MetalHostView`, so everything MetalUI paints over it (a popover, a sheet and its wash, a
tooltip, a drag preview, a ZStack sibling) would draw **under** it. The rule is one for all of them, not a list of
presentations: **the scene is cut at the point in its draw order where the lowest hosted view painted, and everything at or after
the cut that covers a pixel of a visible hosted view is drawn into an overlay layer.** A frame where nothing does is one drawable
and presents as before.

**The cut is a layer and a sequence** (`SceneCut`), not the sequence alone the design wrote: `Scene.finalize` sorts by layer ahead
of emission order, so a popover panel emitted *before* a hosted view still draws after it. A view painted on layer 0 at sequence
`S` puts every layer-1 primitive and every layer-0 primitive at or after `S` in the overlay; a view painted inside a popover (layer
1) cuts within layer 1, leaving layer 0 and the panel's own chrome in the base. `Frame.noteNativeViewPaint` records it
(`noteOverlayCut`, a method, no stored property) on `NativeViewRegistry`, the lowest across the window's views, per build, forgotten
by `rollbackBuild`, adopted by `endBuild`.

**Inside a scope that collects its leaves** (a compositing or opacity group, a mask scope) the primitives reach the scene when the
**outermost** such scope closes, so the cut is **pending** and resolves to `scene.emissionCount` after that close: `paintWithCompositingGroup`
and `closeMaskScope` each end in one `surfaceRegistry.native?.resolvePendingCuts(...)`, a `defer`, nil for a window that hosts no view.
A `Deferred` barrier ends the search for the scope (what is outside it does not see the content); suspended scopes and pass-through
scopes (`.offset`, shadow, effect) are not collecting. So what the group painted after the view stays beneath it and what is painted
after the group is above (divergence 1144).

**The scan** is `Scene.paints(over:fromSequence:layer:)` on the finalized scene: it walks the draw list **backwards, only the
suffix**, stops at the first primitive that draws before the cut (every frame primitive has order 0, so draw order is `(layer,
sequence)` order), and tests each primitive's box (its bounds under its transform record through four corners, cut by its content
mask or the record's outer mask; a nested group is its quad) against the views' visible device rects (placed rect cut by its
clip, scaled), **half-open**: an abutting divider does not split. It allocates nothing (the corner arithmetic of `paintedBounds()`
was factored into the scalar `coveredBox`, which `paintedBounds()` shares), exits at the first overlap and is **not run at all**
for a window with no hosted view, nor for one whose views are all hidden or culled. `Scene.drawListSplit(atSequence:layer:)`
returns the two halves of the draw list as runs of the same arrays; a run straddling the cut is cut in two (same kind, same
texture or target). `DrawRun` gets a `package init`.

**Renderer.** `Renderer.encode`, `encodeSinglePass` and `encodeWithBackdrops` (and the region-target plan) take `runs:` (default
`scene.drawList`), and `encode` a `degradesBackdrops:` flag for the overlay half. `MetalWindowRenderer` gains `overlaySurface`,
`pendingSplit` and `onOverlayReleased`. **`finishFrame` acquires the overlay drawable first and returns `false` without it** — the
window stays dirty and the frame is never drawn unsplit, which would put the popover under the view. Base and overlay are two passes
in **one command buffer**: the base half with the frame's backdrops as before, the overlay half through the single pass (a clear to
transparent, premultiplied source-over), where a material or glass in it draws its **flat tint** (`BB-I`; divergence 1143): the
pixels beneath are a native view's and cannot be sampled. The overlay half leaves the window's backdrop state alone (the base half's
frame target and pool are not freed by it). Plain rects composite correctly, so **the sheet's 0.2 wash dims the web view**. A split
frame's two drawables present together: on the command buffer for an async frame, inside the transaction (both `presentScheduled`) for
a synced one; only a split frame touches the overlay layer's `presentsWithTransaction`. Each offscreen group is rendered by each
half's `encode` (twice on a split frame that has groups; a carried optimization).

**The toggle is synced** (amends `NV-E`'s decision): the platform is told `synced` for a frame whose split state differs from the one
last sent, so the overlay layer is shown or hidden **in the transaction the pixels arrive in**: `NativeViewHosting.applyNativeOverlay(visible:)`,
called after `finishFrame`, **only when the state changed**, in a `CATransaction` with actions off, next to `applyNativePlacements`. A
steady split (placements and cut unchanged) presents async. A **surface-only frame** (`drawSurfaceOnlyFrame`) sends the last split
again (`resendOverlay`), the scene being the same.

**AppKit.** `OverlayMetalView` is made lazily by the first split frame (`AppKitWindow.ensureOverlay`, from `prepareNativeFrame`), as the
**last subview of the content view** (above the container), sized as the host view, its layer a second `MetalLayerSurface`'s
transparent `CAMetalLayer` (`isOpaque = false`, premultiplied), `hitTest` answering `nil` and not an accessibility element (children
`[]`). `syncSurfaceGeometry` resizes its drawable with the host's. It is **hidden** by the frame that does not split and **released
after `idleReleaseDelay` (1 s)** with no split frame, by the renderer's watcher (`MetalWindowRenderer.watchOverlayForIdle`, `watchForIdle`'s
pattern, `BB-U`), which drops `overlaySurface` and calls `onOverlayReleased`; the window removes the view. A window that hosts a view
with nothing over it never makes any of it.

**Headless.** `HeadlessWindowRenderer` records the cut and the base and overlay runs (`lastSplit`), the drawables a frame took (1 or 2)
and can fail the overlay drawable; `HeadlessPlatformWindow` records every cut and every show or hide; `TestWindow.lastNativeSplit`,
`nativeOverlayCuts`, `nativeOverlayVisibility`, `lastFrameDrawables`, `splitFrames`.

**Protocol** (`package`): `prepareNativeFrame(overlayFromSequence: Int?, synced:)` became `prepareNativeFrame(overlay: SceneCut?, synced:)`
and `applyNativeOverlay(visible:)` was added.

**Not measured:** SwiftUI's own z-order of a sheet, popover or sibling over a representable (probe arm `R6`, human check `NVH2`) and
whether the toggle ever shows an older frame or a reorder (design §10; human checks `NVH14`, `NVH15`): the design's fallback, a synced
present for the whole time a split is on, is the place to go if `NVH15` shows one.

## NV-H — focus and the keyboard: a Tab stop when the view has a key view, a key equivalent goes to the window's shortcut stage first (class A; divergence 1145)

**Probe** `docs/probes/swiftui-nsviewrepresentable-focus-app.swift`, arms `R8` and `R9`, two identical runs (events posted with `NSApp.sendEvent` and clicks with `NSWindow.sendEvent` into the probe's own key window; Full Keyboard Access, a real web page and an input method are unmeasured, human check `NVH`). `R8`: SwiftUI's key loop is one loop: `TextField`, a representable `NSTextField`, a representable focusable plain `NSView` and a `TextField` are visited in tree order and wrap, and Shift-Tab is the reverse. `.focused($focus, equals:)` on a representable follows the native first responder on a click, on Tab and on Shift-Tab; a click on a SwiftUI field resigns the representable; a `@FocusState` write focuses it (`focus = nil` leaves the window itself first responder). A focusable view reads `window.keyViewSelectionDirection` as `selectingNext` on Tab in and `selectingPrevious` on Shift-Tab in, direct on a click and a write; leaving by Tab resigns with `next` or `previous`. `R9`, an `NSTextView` first responder: a `Button`'s `.keyboardShortcut` with ⌘ fires and **wins over the text view's own select-all and copy** (selection 0, the view's `performKeyEquivalent` never called), exactly as with a SwiftUI `TextField`; a plain key reaches the view **and** an ancestor's `onKeyPress`, which sees it first (`.handled` kept it from the view); a `Button` shortcut with no modifier did not fire. **The design's §4.6 order (native responder first, then shortcuts) is the opposite of SwiftUI's: SwiftUI's stands.**

**Registration.** A hosted element registers `Handlers.isFocusable` through the one gate every element passes (so `.disabled` and a hidden ancestor keep it out) when its view subtree has a key view (`canBecomeKeyView` of the view or a descendant, with `acceptsFirstResponder` standing in for a view with a hidden ancestor; asked on make and on each update only, `NativeViewDriver.acceptsKeyFocus`), **or** while it holds the first responder. No `FocusRegistry` field: `Entry.acceptsKeyFocus` and `Entry.holdsFocus` live on the registry's entry, and `.focused($state, equals:)` finds the element as it finds a control.

**MetalUI to native.** `Window.reconcileNativeFocus()` after `finishNativeViews()`, one optional check for a window with no hosted view. A focused hosted element whose view does not hold the first responder gets `NativeViewHosting.focusNativeView(token:direction:) -> Bool`; `moveFocusInTabOrder` (Tab's one move, shared with the report below) records `forward` or `backward` on the registry for it, anything else is `direct`. AppKit: `forward` is `hostView.nextKeyView = view; selectKeyView(following: hostView)`, `backward` `view.nextKeyView = hostView; selectKeyView(preceding: hostView)` (so a `WKWebView` that reads the direction enters at its first or last element), `direct` `makeFirstResponder(view)`; a view that is not itself a key view is entered through its first (last) key descendant. A request no view takes (`false`: hidden, nothing accepts) is skipped in the direction of travel, `direct` clears. A view that holds the first responder while the focus is elsewhere (a click on a MetalUI field, a `@FocusState` write, `nil`) is resigned: `resignNativeFocus()` is `makeFirstResponder(hostView)`. **The drawn alert is modal**: it resigns the view and clears its element's focus, and `nativeViewToken(at:)` answers `nil` while it is up (no pointer to the view). A sheet seats focus inside itself, which the same rule resigns; that arm is checked at merge-up with `feat/sheet`.

**Native to MetalUI.** `NSWindow.firstResponder` is observed by KVO, **installed by the first attached view** (`AppKitWindow.firstResponderObservation`, `nil` before, with the content view's `nativeKeyEquivalent`). The observation is idempotent and ignores the transient state where AppKit passes through the window itself while a field editor resigns (read once more after a run-loop turn when it really ends there). `entered(token)` when the first responder is in a hosted view (a text field's field editor is its subview): the element is focused, the other views' `holdsFocus` cleared, the key views re-pointed (`view.nextKeyView = hostView`, `hostView.nextKeyView = view`, design §4.6); a hand-over between two hosted views is one `entered`. `left(token, direction)` when it goes anywhere else, with `selectingNext` as `forward`, `selectingPrevious` as `backward` and anything else `direct`: forward focuses the next element of the tab order, backward the previous, wrapping (`TI-J`); direct clears (the click that caused it then focuses what it hit, the resign being reported before the press). A report for an element that no longer holds focus changes nothing.

**Keys while a hosted view is first responder** (`NativeViewHosting.onNativeKeyEquivalent`, `HostContainerView.performKeyEquivalent`, which AppKit calls first for every key). Offered to the window **before** the hosted responder sees the key, once per event, not while the view's input method is composing: a ⌘ or ⌃ key runs the `Button` shortcuts then the app's commands; a plain key runs `onKeyPress` along the focus chain. A claim ends it, otherwise AppKit goes on to the hosted view and the menu. The keymap, a field's editing keys and the raw `onKey` bubble are not offered (divergence 1145). Edit-menu actions reach the hosted view through the responder chain, which does not pass through `MetalHostView`.

**Cost.** A window that hosts no view installs no observation and no key hook and makes no focus call; a hosted view with no key view registers nothing (the frame is stage 3's, pinned); the observation costs one comparison per first-responder change.

**Not measured:** Full Keyboard Access (it changes which controls are key views), Tab in and out of a real web page (human check `NVH16`), an input method in the page (`NVH17`).

## NV-I — accessibility: the hosted view is vended in place of its node, and its parent chain re-enters MetalUI's tree (class A; no divergence)

**Probe** `docs/probes/swiftui-nsviewrepresentable-ax.swift`, arm `R10`, two identical runs (macOS 27.2). SwiftUI wraps a hosted view in an ignored
`AppKitPlatformViewHost`, so **the `NSView` is the node itself**: no group between the hosting view and it, its `AXParent` is the hosting view, and
the climb is view, hosting view, window, application (`R10.1`, `R10.7`). A control reports through its cell (`NSButtonCell`, `AXButton`). A view that is not
an accessibility element has **no node at all** (`R10.2`); one that is keeps its own role, label and children (`R10.3`). `.accessibilityLabel` on the
representable **applies to the view's element** (`outer`, `R10.4`) and `.accessibilityHidden(true)` removes it (`R10.5`). It sits among its SwiftUI siblings
in declaration order, and in a `ZStack` the last declared first, as any node (`R10.1`, `R10.6`). The hosting view's hit test reaches the view's own element.
The design's "a group node that the bridge replaces" is therefore SwiftUI's shape; one thing it did not say is that the label reaches the view.

**The tree.** While a client collects, the hosted element records an ordinary group node at its own id (`NativeViewCore.prepaint`, `Frame.recordAccessibility`;
one `Bool` read otherwise), so a modifier's label, hint and identifier distribute onto it and `.accessibilityHidden(true)` drops it. `Window` fills the new
`AccessibilityTree.nativeViews: [AccessibilityNodeID: NativeViewToken]` (`package`, empty by default, no public API, no new role) from
`NativeViewRegistry.tokens(for:)` **inside the accessibility build's autoclosure**, so it runs only for a window with a client **and** a native registry. It
takes part in `hasSameStructure` and in `AccessibilityTreeChanges.structureChanged`: a node gaining or losing its view makes a client re-read children.
SDL's `AccessKitTree` never reads it.

**The bridge** (`AppKitAccessibilityBridge`, active only): `vended(_:)` answers, for a node with a shown view (wrapper not hidden, in a window),
`NSAccessibility.unignoredChildren(from: [view])` **in place** of the node's element, so a view that is not an element offers the elements below it and one with
none offers nothing (`R10.2`); a node whose view is hidden or not yet attached is its own element, so a client still sees the group. `rootElements()` and an
element's `children` flat-map it. The node's label is set on the view's one exposed element when it differs (`setAccessibilityLabel`, `R10.4`; the app's own
label stays when no modifier labels the node). `hitTest(screenPoint:)` ranks nodes as before and answers `view.accessibilityHitTest(point)` for a native one,
and `focusedElement()` the first responder's `NSAccessibility.unignoredAncestor(of:)` while the view holds it (the field editor answers its field).

**The parent chain.** `HostedViewClip` (ignored) overrides `accessibilityParent()` to the bridge's `accessibilityParent(forNativeView:)`: the element of the
native node's parent, or the host view for a root node **and before activation** (verified: AppKit asks the ignored wrapper, so the web view's unignored-ancestor walk
climbs back into MetalUI's tree, view, element, host view, window).

**`AB-B` kept.** Nothing native is vended before a client activates the bridge: no tree is built, `nativeViews` is empty, the container is not an element and
answers no children (stage 2, `NV-G`, kept as the guard; the design's extra `HostContainerView.accessibilityChildren` filter stays dropped since AppKit lists only
the host view there), the overlay answers none. The native subtree appears **only in place**, after a client's read of the host view activates the bridge and a frame
publishes, which is also SwiftUI's own order (an `NSHostingView` listed no children before `AXEnhancedUserInterface`, `swiftui-accessibility-bridge.swift`), so
design §9 item 9 is **not a divergence** and takes no label.

**Cost.** A window with no hosted view adds one nil check inside the collecting build and nothing otherwise (`aCollectingWindowWithNoHostedViewAddsNoElementRequest`);
a hosted element adds one record while collecting. **Not measured:** what VoiceOver reads of a real `WKWebView` through this chain (human check `NVH`).
