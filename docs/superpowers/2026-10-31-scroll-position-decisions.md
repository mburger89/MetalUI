# Scroll extras and `@Bindable` - decisions

Rulings for round-3 item R3-4: pinned section views, `scrollPosition(id:anchor:)` with `scrollTargetLayout()`, an animated `scrollTo`, `@Bindable`, two-axis scrolling. Prefix `SP-`.
Branch `feat/scroll-position` from master `28a819e9` (record 177). **Next unused: `SP-R`** (`SP-M`..`SP-O` are Alloy's `ScrollView` inset gaps, record 438; `SP-P` is the position's sources and rule, record 452; `SP-Q` is which `ForEach` elements are targets and a binding of another type, record 457; all below).
Probe: `docs/probes/swiftui-scroll-position.swift` (arms V, W, H, O pin sections; P, X, A could not be measured headless; B is `@Bindable`). Carried from: `LZ-N` (`pinnedViews:`/`Section` not built), `MD-H` item 6
(`@Bindable`), `CN-M`, `DD-AB` items 5-6, `CX-I` item 2 (two-axis, `scrollPosition`, animated `scrollTo`).

## SP-A - `scrollPosition(id:anchor:)` binds the topmost scroll target

**Ruling.** `ScrollView` and `ProposalScrollView` gain `scrollPosition(id: Binding<ID?>, anchor: UnitPoint? = nil)`.
*Reading:* the binding holds the first scroll target whose extent reaches the viewport's leading edge (a partly visible target leads: offset 310 over 20-point rows reads the row at 300); with an `anchor`, the target
holding that point of the viewport (`.bottom`/trailing: the last target that starts before the far edge). Where the offset is outside what the targets cover (a lazy container's unrealised range) nothing is read, until
a frame covers it (`SP-C`). *Writing:* a binding value the scroller did not put there scrolls to that target, its leading edge (`anchor`'s point, default `.topLeading`) at the viewport's, resolved as a `scrollTo` is
(`DD-G`, `LZ-O`: an unrealised lazy unit lands in at most two frames), including under `withAnimation` (`SP-F`). An initial non-nil value scrolls on the first frames; a value no target matches does nothing.
**Evidence.** Unmeasured: SwiftUI's `scrollPosition` did not report headless (probe P0-P4: the binding stayed nil through a scrolled clip view, the body never re-ran; X: a write scrolled nothing). The rule is
SwiftUI's documentation (the identity of the view at the scroll position) and is marked unproven; **no divergence is claimed** for which id a partly visible target reports or what `anchor` selects.
**Pins.** `aWheelWritesTheTopmostVisibleTargetAndSettlingFramesWriteNothing`, `aBottomAnchorReportsTheTargetAtTheTrailingEdge`, `writingTheBindingScrollsToTheTarget`,
`writingTheBindingWithABottomAnchorAlignsTheTargetsBottomEdge`, `anInitialValueScrollsOnTheFirstFrames`, `aHorizontalScrollerReportsAlongItsAxis`. **Cost if wrong.** An app reading the id of a half-scrolled row
gets the row SwiftUI might call the next one; the fix is the one comparison in `ScrollPositionRegistry.target`.

## SP-B - scroll targets are `ForEach` elements under `scrollTargetLayout()`

**Ruling.** `scrollTargetLayout(isEnabled: Bool = true)` on any `ElementGroup` wraps it in `ScrollTargetLayout`, layout- and identity-transparent (no cursor index, no node, no id: the `EnvironmentScope` shape without an
environment value, so `EnvironmentValues` and the retained environment epoch are untouched). Inside a scroller that carries `scrollPosition`, every `ForEach` element built under it - eager (`ForEach.prepaintGroup`)
or lazy (a `LazyVStack`/`LazyHStack` unit, legacy or proposal) - reports its extent along the scroller's axis from **prepaint** (`Frame.noteScrollTarget`), in content coordinates. A static child, a `List` row and a
lazy-grid cell are not targets (divergence 916). A nested `ForEach` element is a target too; the outermost one that reaches the edge wins (ties: the longer extent first). Without the wrapper, or without a
position binding above, nothing is noted: a tree with no `scrollPosition` pays one flag read per `ForEach`.
**Pins.** `withoutScrollTargetLayoutNothingIsATargetAndTheBindingStaysNil`, `anEagerStacksForEachElementsAreTargetsToo`, `equatableRowsAreScrollTargetsAndTheReplayAgrees` (the legacy `ForEach` path, also under
`METALUI_VERIFY_RETAINED=1`). **Cost if wrong.** A tree that marks only some `ForEach`es as targets gets all of them under the wrapper.

## SP-C - the binding is written from input, never from a phase

**Ruling.** `Window.scroll(_:by:)` (the wheel) calls `ScrollPositionRegistry.didScroll` after it moves the offset: the binding is written there, from input, when the frame before it covers the new offset. When
it does not (a wheel past a lazy container's window) the entry is flagged and the **frame that realises the new window** reports it once after paint (`Frame.applyScrollResolutions` -> `finishFrame`), as it
reports the scroller a `scrollTo` moved (a scroll no wheel made). Layout, prepaint and paint never write it (pin `idleFramesNeverWriteThePositionBinding`: 20 idle ticks and a redraw write nothing). The registry
(`ScrollRequestQueue.positions`) is window-owned, holds each scroller's targets from its last prepaint and the value the binding last held as far as the scroller knows; an untouched entry is kept (a replayed
retained subtree does not prepaint) until the table passes 256 scrollers.
*An external write* is a binding value that differs from that: the scroller's layout injects its `scrollTo` into the **current** frame (`Frame.injectScrollRequest`), not the window's queue, so a frame abandoned for
a redo (`RK-D`) injects it again and nothing is lost to `restore`. The registry learns the value at the end of the frame that read it.
**Pins.** `idleFramesNeverWriteThePositionBinding`, `aWheelPastTheRealizedWindowIsReportedAfterTheFrameThatRealizesIt`, the pins of `SP-A`. **Cost if wrong.** A write after paint dirties the window once for one more frame; a
hot scroll writes the binding once per change of the topmost target, not per wheel event.

## SP-D - `@Bindable` is a thin wrapper, with no new observation

**Ruling.** `Bindable<Value: AnyObject & Observable>` is a `@MainActor @dynamicMemberLookup @propertyWrapper` whose `projectedValue` is itself and whose `subscript(dynamicMember: ReferenceWritableKeyPath)` returns
`Binding(get:set:)` over the property. A getter read registers with the open `withObservationTracking` (the frame build, `ContentMemo`'s tracked content); a setter write fires the same `onChange` any write to an
`@Observable` fires, and it is not animated (`AN-Z`: only a `State` source applies its transaction). `Bindable(model)` also works as a local, and over an `@Environment(Model.self)` object. This retires `MD-H`
item 6's "not built". **Probe.** B1, B2 (`Bindable(m).name` is `Binding<String>`, writes through). **Pins.** `aBindableProjectsBindingsThatReadAndWriteThroughTheObject`,
`aBindableBindingWrittenFromInputRedrawsTheObservingFrame`. **Cost if wrong.** None known; it holds one reference.

## SP-E - Carried: `List` rows, grid cells, `ScrollPosition`, `scrollTargetBehavior`

**Ruling.** Not built, each a second design: a `List` row as a target (its windowing is `List`'s own, `VL-`; a `List` `scrollTo` exists and a position binding over its rows is the same shape as the lazy stack's
through `rowID`), a lazy-grid cell (rows are lines; a target is a line's first cell), SwiftUI's `ScrollPosition` struct (`scrollPosition(_:)` with `scrollTo(edge:)`, `scrollTo(y:)`), `scrollTargetBehavior`,
`ScrollView`'s `onScrollGeometryChange`. A `List` or grid under `scrollPosition(id:)` writes nothing. **Cost if wrong.** An app binding a `List`'s top row keeps its own `onAppear` bookkeeping.

## SP-F - `scrollTo` under `withAnimation` glides on the frame clock

**Ruling.** `ScrollViewProxy.scrollTo` records the transaction in force (`Animation.pendingTransaction`) in its request; the resolution (`Frame.applyScrollResolutions`) stores `ScrollState.glide` (from, to, the resolving
frame's timestamp, the `Animation`) beside the unchanged target and the display link is kept awake (`noteActiveAnimation`, never `requestAnotherFrame`, `identity-state.md`). Every phase reads the one value
`ScrollChrome.currentOffset(state, now: frame.timestamp)` - layout's `ScrollContext.offset` (so a lazy container windows against it), prepaint's clamp (which stores it, compared, `RW-H`) and paint - so the three
agree on one frame and the glide lands exactly on the target. A refinement carried by a lazy container (`VL-P`) keeps the animation (`Frame.scrollRequestAnimation`). A wheel event ends the glide where it stands
(`Window.scroll` clears it). Outside `withAnimation` the call jumps as before. `scrollPosition` writes glide the same way and report the target at its start.
**Evidence.** Unmeasured (probe A0/A1: `scrollTo` is a broken instrument headless); SwiftUI documents `withAnimation { proxy.scrollTo }` as animated. **Pins.** `scrollToUnderWithAnimationGlidesAndTheControlJumps`
(quarter, half, three quarters, landing; the display link stays awake mid-glide; the control jumps), `aWheelEndsAnAnimatedScrollWhereItStands`. **Cost if wrong.** A glide interrupted by a `scrollTo` made without
animation snaps to its target (the later resolution clears the glide).

## SP-G - `pinnedViews:` pins the current section's header and footer; the header is not pushed off

**Ruling.** `LazyVStack`/`LazyHStack` gain `pinnedViews: PinnedScrollableViews = []` (`.sectionHeaders`, `.sectionFooters`). In a windowed stack the **header** of the section holding the viewport's leading edge is
placed at `max(natural, viewport leading edge)` and the **footer** of the section holding the trailing edge at `min(natural, viewport trailing edge - extent)`, by the container's own placement: a pinned view is a
real node at its pinned place, so its hitbox, accessibility frame and the scroller's anchor correction follow without a paint-time translation. The pinned views are prepainted and painted **last**, above the rows they
cover (pin `aPinnedHeaderIsAboveTheRowsUnderIt`). A header is **not pushed by its section's end**: probe O reads header 0 at 0 until the last point of its section while header 1 slides to it, and at the section
boundary it is gone - the next header overlaps it (so the first spec wording "push off as the next header arrives" is refuted by the measurement; SwiftUI is the authority).
**Evidence.** Probe V1/V0 (header 0 at 0 at offsets 100 and 230 against -100 and -230), H1/H0 (the horizontal axis), O (no push-off), W1. **Unproven**, as in the probe's reading 4: the markers of pinned views of later
sections read stale and the footers of later sections read off screen, so footer pinning is the header's rule mirrored, and a later section's header pin rests on the same rule as section 0's. No divergence is claimed
for them. **Pins.** `aPinnedHeaderStaysAtTheTopWhileItsSectionIsCurrent`, `aPinnedFooterStaysAtTheBottomWhileItsSectionIsCurrent`, `aLazyHStackPinsAlongItsAxis`.

## SP-H - `Section` is transparent; a `ForEach` of sections is read as units

**Ruling.** `Section<Header, Content, Footer>` is a `ProposalElementGroup` over three `ProposalElementGroup`s taking their cursor indices in order (a `Pair` of three): no node, no identity of its own. Inits:
`Section(content:header:footer:)` written `Section { } header: { } footer: { }`, and the header-only, footer-only and content-only forms; the deprecated value forms (`Section(header: Text("x")) { }`) are not offered (a legacy `Text` is not proposal content). In a lazy stack a `Section` flattens into its parts' unit
sources tagged with their role (`LazyRoleSource`); a **`ForEach` whose elements are sections** (the common spelling) is read by `LazySectionForEachSource`: the content closure runs once per element each frame to count
the units (O(sections), never O(rows)), a unit is identified by `LazySectionedUnitID` (section id, part, the part's own id - row ids repeat across sections), realised under the element's named scope with the part's
cursor, and `scrollTo` knows a header by its section's id and a row by its own id. Not for `List`; no title-string inits (`Section("Title") { }`): not built.
**Pins.** `aSectionInAnOrdinaryStackIsItsPartsInSequence`, the stack pins of `SP-G`/`SP-I`. **Cost if wrong.** 100 000 sections cost 100 000 closure calls per frame; group rows into fewer sections or use a `List`.

## SP-I - the stack stays windowed: pinned views outside the window are extra units

**Ruling.** The header (or footer) to pin is found from the viewport's edges through the extent index (`index.index(containing:)`), its units realised if the window does not hold them and appended after the window's
nodes (`LazyStackLayout.sequenceCount` separates the in-sequence nodes from the extras, which take no room in `sizeThatFits`). A pinned stack realises the window plus at most the header and footer units: pin
`aPinnedStackRealizesOnlyTheWindowAndThePinnedViews` (the control's window + exactly 2, three sections of 100 rows). `LazyStackLayout` stays unhashable (`LZ-F`).

## SP-J - pins need a windowed stack; grids are carried

**Ruling.** Pinning happens only when the stack is bounded (`LazyPlanMode.bounded`): a stack made eager by an `if`/`switch`/`for` member (`LZ-B`, divergence 636) or outside a scroller along its axis lays its
sections out in sequence and pins nothing (divergence 915). `LazyVGrid`/`LazyHGrid` have no `pinnedViews:` and no `Section` flattening (a `Section` in a grid is one eager cell group): carried with `SP-E`.

## SP-K - Carried: two-axis scrolling, `ScrollView([.horizontal, .vertical])`

**Superseded by `XS-` (`2026-11-07-two-axis-scroll-decisions.md`, Alloy gap G5, record 236): the per-axis wheel routing is built (PR 1); the two-axis scroller itself is planned (PR 2/3).** The text below is the ruling as it stood.

**Ruling.** Not built. `ScrollAxis` is a public closed `enum` (`.vertical`, `.horizontal`); `[.horizontal, .vertical]` needs an `OptionSet` (a source break for every `switch`), a two-component `ScrollState`, a
kernel viewport that answers both axes unspecified (`requestNativeScrollViewport(child:axis:)` takes one), two scroll regions and a two-axis wheel, and `ScrollContext`/`ScrollerFrame`/lazy planning (all one-axis by
`MP-M`) a second dimension. That is not cheap, and the one-axis nesting `ScrollView(.horizontal) { ScrollView { } }` is not the same. **Cost if wrong.** A canvas/grid app nests two scrollers.

## SP-L - Divergences 915 and 916

**Ruling.** 915: pinned views need a windowed lazy stack (`SP-J`). 916: scroll targets are `ForEach` elements only (`SP-B`). Labels 917-924 stay unused; `docs/divergences.md` and `record/04` carry the rows.

## SP-M - A padding written on a scroller is folded into its layout (record 438, Alloy)

**Ruling.** `ProposalScrollView` and the plain flex `ScrollView` (Alloy's `ChatView` is the latter) gain `padding(_:)` (a length, `Edge.Set` and length, `EdgeInsets`, `Edges<Pixels>`), concrete members that win over `ProposalElementGroup`'s. The padding is stored on the scroller and `requestProposalLayout` registers **one native padding node around the viewport**: no `ModifiedContent` element, no identity level, no element request. `Layout.node` is that node and `Layout.viewportNode` the viewport (on the flex `ScrollView` the padding node is also the one recorded as the scroller's `LoweredItem`, so a lowered container above stretches and grows it); `prepaint` and `paint` read the viewport's bounds with `pass.bounds(of:)` when they differ, so the scroll region, the clips and the thumb are the inset rectangle's. A second padding adds to the first (SwiftUI's nested paddings), and a scroller with none takes the old path untouched (`guard let inset`). *Measured* (`ScrollViewInsetTests`): Alloy's bottom-anchored lazy transcript streams a delta in 38 element requests, unpadded, and 38 with `.padding(.horizontal, 7)` directly on the scroller; the wrapped form (`VStack { ScrollViewReader { ScrollView } }.padding`) costs 40, so the fold saves the 2 Alloy measured as the wrapper and the padding. Row frames, the end-anchored position, a wheel to the top and `scrollTo` with each anchor are the wrapped form's, with a lopsided padding. *Reading:* the same `ProposalElementGroup.padding` is still the answer for every other element; only the scroller, whose own layout can host the node, takes the fold.

## SP-N - `accessibilityIdentifier` on a scroller names its own node (record 438, Alloy)

**Ruling.** SwiftUI (probe `swiftui-scrollview-inset.swift` `I1`..`I3`, run 2026-11-27): a `ScrollView` is an `AXScrollArea`; `.accessibilityIdentifier("transcript")` on it is that area's identifier, its children keep their own and a child with none gets none, where on a `VStack` it overwrites every leaf (`DA-A`). `ProposalScrollView.accessibilityIdentifier(_:)` and `ScrollView.accessibilityIdentifier(_:)` are now concrete members (it wins over the wrapper form): the scroller stores it and, at prepaint, registers **its own accessibility node** at the viewport bounds with the identifier and `.contain`, so `AccessibilityTreeBuilder.distributes` never hands it down (a declared child behaviour is its opt-out) and the rows' ids stay. No wrapper element, so Alloy's `accessibilityElement(children: .contain)` workaround (one element request, measured 39 against 38) is not needed; a scroller without an identifier registers nothing, so the tree and the cost are what they were. The node is a group: see `SP-O`. Every other accessibility modifier written on a scroller keeps the generic wrapper.

## SP-O - Carried: the scroll area publishes as a group; padding on a reader (record 438)

**Ruling.** Divergence 250: the scroller's node is an `AXGroup`, where SwiftUI's is `AXScrollArea`, because `AccessibilityRole` has no scroll-area case and a new one needs the AppKit and AccessKit role maps, the SDL parity tests (not runnable in this sandbox) and every client's role table. The identifier, the containment and the frame (the viewport) are SwiftUI's; a client that searches by `AXScrollArea` is the loser. Also carried: `ScrollViewReader.padding` and `.frame` stay the generic wrapper (+1 request): the reader has no node of its own, so the fold is written on the scroller inside it (`ScrollViewReader { _ in ScrollView { ... }.padding(...) }`), the shape the tests measure. *Measured in Alloy's shape* (`ScrollViewReader { ScrollView { LazyVStack(spacing: 10) } }`, bottom anchor, a delta into the last row, flex `ScrollView`): bare 29 element requests, direct (`.padding(.horizontal, 7).accessibilityIdentifier("transcript")` on the scroller) 29, Alloy's wrapped form (`VStack { ... }.padding(...).accessibilityElement(children: .contain).accessibilityIdentifier(...)`) 32, so the direct form is 3 requests cheaper per delta and costs nothing over the bare scroller.

## SP-P - The position follows the committed offset, ranks targets as SwiftUI does, and keeps an app's own write (record 452, Alloy)

**Ruling.** Alloy reported two gaps. (1) At the end of the content a short last target never became the position, and after a `scrollTo` of it an earlier id was reported. (2) Only the wheel updated the binding. Probe `swiftui-scroll-position.swift` arms `SC1`..`SC5` (run 2026-11-29, a key titled window; the 2026-10-31 P and X arms had run as an accessory app with a borderless one and saw nothing):

- **The rule (`SC2`, `SC3`) amends `SP-A`'s reading.** SwiftUI reports the target whose anchor point (`start + f * length`, `f` the anchor's fraction) is nearest the viewport's anchor point (`offset + f * viewport`): with no anchor a row leads from the middle of its extent (33 over targets of 60, 140, 20 ... reads the second, not the first), where MetalUI read the first target whose end is past the edge. `ScrollPositionRegistry.target` ranks by that distance; the first on a tie, an outer target before an inner one. The `CMG-D` inset and the covered-range guard are as they were.
- **Gap 1 is not a difference (`SC1`).** At the end of the content SwiftUI reads the same as MetalUI did: no anchor and `.top` the first target the end leaves leading (3 of 0...5), `.center` 4, `.bottom` 5, eager and lazy. A target too short to reach the leading edge is the position of a trailing anchor only. What was wrong was the `scrollTo`/write path: a binding written to 5 scrolled to the end and was then overwritten with 3. SwiftUI keeps 5 (`SC4`), and so does MetalUI now: the scroll an app's own binding write causes (`injected`, then `landing` until the glide, if any, has landed) is not reported back; the next move of the scroller reports as usual. For an app to know "at the end of the content" today the bound id of a `.bottom`-anchored `scrollPosition` is the last target at the end of the content (`SC1`); SwiftUI's `onScrollGeometryChange` would give the offset against the content size, but MetalUI has no such modifier (ruled not built above, a second design) and none is built here. Proposed for the app, not built: `onScrollGeometryChange(for:of:action:)` over a `ScrollGeometry` of offset, content size and viewport, written from the same committed offset as this registry.
- **One place for every source (gap 2).** `Window.scroll` no longer calls the registry. Prepaint hands `ScrollPositionRegistry.update` the offset it committed (`resolveSlot`, after the glide, the anchor, the clamp and the pixel snap); one that differs from the previous frame's flags the scroller and `finishFrame` reports it once after the frame, with targets built around that offset. The wheel, momentum, a glide, a content anchor, a clamp, a `scrollTo` and any handler that writes the scroller's `ScrollState` (MetalUI has no scroller thumb to drag and no key that scrolls a plain scroller; `List`, `Table` and `CodeView` keys move through `scrollTo` requests or their own state) are one path. A frame that moves nothing does one subtraction and no write; a scroller with no `scrollPosition` never reaches the registry. The binding is written after the frame, so a wheel step's id is one frame later than the old in-event write (the same frame's redraw is not re-run: the write dirties one more frame only when the id changed).
- **Carried (decision for the app).** SwiftUI's `ScrollViewProxy.scrollTo` left the binding untouched in the probe (`SC4`; a clip view moved by AppKit did too), where the brief for this gap and `SP-C` have MetalUI report where a `scrollTo` lands. Not measured in a user session, so not changed: a `scrollTo` of a last target that cannot reach the leading edge reports the target the end of the content leads (3). An app that wants its own id to stay writes the binding.
**Pins.** `ScrollPositionSourcesTests`: `theReportedTargetIsTheOneWhoseAnchorPointIsNearestTheViewportsAnchorPoint`, `atTheEndOfTheContentAShortLastTargetIsOnlyTheTrailingAnchorsPosition`, `aWheelReportsAndTheFramesAfterItWriteNothing`, `momentumFramesReportEachTargetTheyCrossOnce`, `anOffsetWrittenByAnyHandlerIsReportedAfterTheFrameItMoved`, `aScrollToIsReportedWhereItLandsOnce`, `anAnimatedScrollToIsReportedAtTheLandingNotOnTheWay`, `aBindingWriteOfALastTargetThatCannotReachTheTopKeepsTheWrittenId`, `anAnimatedBindingWriteStaysSilentAndKeepsTheWrittenId`, `theBindingIsNotWrittenWhileTheIdStaysTheSame`, `aScrollerWithoutAPositionCostsTheRegistryNothingAndAnIdleBoundFrameWritesNothing`. **Cost if wrong.** An app's scroll-spy lags one frame behind the wheel, or reads the row above one SwiftUI would call current while a row is half scrolled past.

## SP-Q - Scroll targets are the `ForEach` elements at the layout container's own level; a target of another type is skipped (record 457, Alloy)

**Ruling.** Alloy's Settings scroll-spy (`VStack { ForEach(sections) { VStack { header; ForEach(rows) } } }.scrollTargetLayout()` with an `Int?` binding to the section id) stuck on the first section after record 452: MetalUI counted every `ForEach` under the layout as a target at any depth, so an inner row (a String id) became the nearest target and its write was dropped by the failed cast. Probe `swiftui-scroll-target-depth.swift`, arms `TD1`..`TD5c` (run 2026-11-29, two identical runs):

- **Nested rows are not targets (`TD1`, `TD2`, `TD2b`).** The binding reads 1, 2, 3, 4 at the sections' midpoints, exactly as the control with no nested `ForEach` (`TD1c`), whether the rows have String ids or Int ids from a disjoint range. SwiftUI does not "keep its old value because the type differs": the rows are not candidates.
- **Direct child (`TD4`).** A `ForEach` is a target as a child of the layout's container, through an `if`, a custom view's body or another `ForEach` (whose own elements are then not targets: `TD4e` never reads the outer ids); a `ForEach` in a plain child `VStack` is not (`TD4c`, the binding is never written). MetalUI reads "plain child stack" as a stack level: `Frame.scrollTargetLimit` is the layout's entry depth of `stackAxes` plus one, and `notesScrollTargets` is `stackAxes.count <= limit` (the lazy stack's units, asked before its own push, `count < limit`). The `if`, a component, a scroll view and a `ForEach` push no stack; `Group` does not exist in MetalUI. No allocation, two integer compares per `ForEach`.
- **The outermost layout wins (`TD3`, `TD3b`, `TD3c`).** A `scrollTargetLayout()` on the nested stack inside the outer one changes nothing (`TD3`, Int and String rows), but with no outer layout the same inner layout makes its rows targets (`TD3b`: 101...303, the sections never) and a layout under a plain stack of the scroll content works alone (`TD3c`). SwiftUI's documentation says the same ("configures the outermost layout"). `enterScrollTargetLayout()` opens only when none is open. A position scroller nested inside another's layout is not given its own limit (carried: it would note under the outer's).
- **The binding's type (`TD5`, `TD5b`, `TD5c`).** String ids with an `Int?` binding leave it nil, where a `String?` binding on the same content reads the ids; mismatched targets are skipped, not a stop for the nearest (Int 1, String x, y, Int 4: 1 until 153, 4 from there, where a stuck binding would hold 1 to 250). `ScrollPositionBinding.accepts` (`$0.base is ID`) rides on the entry and `ScrollPositionRegistry.target` ranks only accepted targets; the binding is never written with a nil from a failed cast, and the work is done at the report, not per frame.

Amends `SP-B` (every `ForEach` under the layout) and divergence 916's description of depth; `SP-P`'s rule among targets is unchanged. Class M, no new divergence.

**Pins.** `ScrollTargetDepthTests` (12): `nestedStringRowsDoNotStopTheBindingFollowingTheSections` (Alloy's repro), `nestedIntRowsAreNeverTheBindingsValue`, `aLayoutOnTheNestedStackDoesNotMakeItsRowsTargets`, `aLayoutOnTheNestedStackAloneMakesItsRowsTargets`, `aForEachAtTheContainersLevelIsATargetThroughAnIfAComponentAndAForEach`, `aForEachInAPlainChildStackIsNotATarget`, `aLayoutUnderAPlainStackInTheScrollContentIsTheLayout`, `aLazyStacksNestedRowsAreNotTargetsEither`, `aLazyStackInsideTheLayoutDoesNotMakeItsUnitsTargets`, `targetsOfAnotherTypeNeverReachTheBinding`, `aTargetOfAnotherTypeIsSkippedNotAStopForTheNearest`, `aNestedSectionsFrameCostsNoMoreThanMasters`. `Frame.scrollTargetDepth` is now `scrollTargetLimit` (the classification table renamed it and gained `scrollTargetForEachs`).
