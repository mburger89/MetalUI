# Native view hosting (`NSViewRepresentable`) — decisions

Rulings for hosting an arbitrary `NSView` (a `WKWebView` is the first customer: Bismuth's browser pane) inside a MetalUI
window. Prefix `NV-`. Design (approved): `specs/2026-12-07-native-view-hosting-design.md`. Probe:
`docs/probes/swiftui-nsviewrepresentable-app.swift` (arms `R0`..`R4`, `R11`; two identical runs; the other arms
`R5`..`R10`, `R12`..`R14` need a key window or real input and wait for their stages and for human check `NVH`). Record:
`../record/488-native-view-hosting.md`. Branch `feat/native-view-hosting` from `3b718d02`. Divergence block 1135–1144
(`docs/rules/divergence-labels.md`).

**Stage 1 (this document's rulings) is the probe, the portable core and the public API; the platform window does not show
the view yet.** Stage 2 (AppKit host, clip, input, frame sync: `NV-E`, `NV-F`, `NV-G`), stage 3 (the z-order split, `NV-D`),
stage 4 (focus, `NV-H`) and stage 5 (accessibility, `NV-I`) are the design's §8 and own the ids their letters were reserved
for.

**Next unused id: `NV-L`.** (`NV-D`..`NV-I` are reserved for stages 2–5.)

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
`200x60`, `sizeThatFits` asked once more); stage 1 re-measures on the next build and does not yet dirty the window for it
(carried to stage 2, which owns the real view).

## NV-J — one portable seam, a public API on macOS only, a fallback elsewhere

`package protocol NativeViewHosting: AnyObject` in `MetalUIPlatform` is the whole seam, with `AnyObject` views: attach,
detach, `prepareNativeFrame`, `applyNativePlacements` (every attached view in paint order, unpainted ones last with
`isVisible == false`, **sent only when the list changed**), `nativeHitTest`, `onNativeFocus`, `focusNativeView`,
`resignNativeFocus`. Stage 1 uses attach, detach and the placements; the rest is declared so the seam is whole.
`PlatformViewRepresentable` is the same five hooks over `AnyObject`, `package`, so the registry, the lifecycle and the
placement run and are tested on every platform. **`HeadlessPlatformWindow` conforms as a recorder.** `AppKitWindow` does
not yet (stage 2): **on AppKit, in stage 1, a hosted element takes the fallback path** — it lays out, makes and updates its
view, attaches and paints nothing.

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
