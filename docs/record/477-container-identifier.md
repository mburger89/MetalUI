# 477 - An identifier over a scroller, and a combined button's role (`DA-D`, `DA-E`)

Branch `fix/container-identifier`, on master `64af4b2e`. Plexus (peer app): `.accessibilityIdentifier("inspector")` on a scroller replaced its descendants' identifiers; it wrapped its palette rows (identified `Button`s) in
`.accessibilityElement(children: .combine)` to get unique ids, and those rows then read as static text. It believed SwiftUI keeps a child's own identifier.

## Probe

`docs/probes/swiftui-container-identifier.swift` (two identical runs; summary in its header). SwiftUI does **not** keep the child's identifier under a `VStack`, `Group` or custom view: the container's overwrites every descendant, a
`Button` child stays `AXButton` (`V1`, `G1`, `C1`, `V2`, `G2`, `C2`, `P1`; `DA-A` stands, Plexus's belief is wrong there). It does keep it under a `ScrollView`: the identifier is the `AXScrollArea`'s and the children keep theirs
(`S1`, `S2`, `P2`), **however it reaches the scroller** (`W1`..`W6`: after `.frame`/`.padding`, on a custom view whose body is the scroller, on a stack around it, the outer of two). A combined `Button` keeps `AXButton` and its id (`P3`).
`List` carries it on the `AXOutline` (`L1`, `L2`).

## Cause and design

`SP-N`'s identifier is a member of `ScrollView`/`ProposalScrollView`, so only `ScrollView { ... }.accessibilityIdentifier(_:)` (or after another member such as `.padding`) named the scroller. Through `.frame`, a stack or a component the generic
modifier ran on a plain container and distributed onto the leaves. `AccessibilityTreeBuilder` now records a stand-in for each built-in scroller (hitbox with `scroll` and a non-zero `scrollContent`) that has no node and has recorded
content, only when some plain generic element declared an identifier; distribution gives a stand-in an identifier that reaches it (a `.contain` group, content untouched) and drops it otherwise. Second, `combineElements` keeps an
interactive element's own role when it has no interactive descendant (was always a static text) (`DA-E`).

## Cost

An app with no container identifier: the stand-in search is a bool read while the builder collects its records. `aScrollerWithNoContainerIdentifierCostsWhatItDid` (twelve rows in a scroller, with and without leaf identifiers, with and without a client): 14 element requests and 1765, 2320, 1865, 2357 allocations on master `64af4b2e` and on this branch, exactly (measured by reverting `AccessibilityTreeBuilder.swift` to master). No element request is added in any case (the work is in the tree build). With a container identifier over a scroller and a client the build allocates a little (the stand-in record, the scroller table); no pin.

## Tests and mutations

`ContainerIdentifierTests` (13 functions): the probe arms `S1`, `S2`, `W1`..`W6`, `P1`, `P2`, `P3` (palette, with and without `.combine`), `V1` control, a scroller no identifier reaches, the cost rule.
Mutations: stand-in search always on reddened `aScrollerWithNoContainerIdentifierCostsWhatItDid` (the four cases); the stand-in handing the identifier on to its content reddened `anIdentifierAfterAFrameOnAScrollViewNamesTheScroller`,
`anIdentifierOnAComponentWrappingAScrollViewNamesTheScroller`, `anIdentifierOnAStackAroundAScrollViewNamesTheScroller` and `aScrollViewIdentifierIsNotInheritedByChildrenWithNone`; no stand-ins reddened the same four; combine always a static text reddened
`aPaletteOfIdentifiedButtonsKeepsEachIdAndRole`; a stand-in published with no identifier reddened `aScrollerBesideAnIdentifiedContainerPublishesNoNodeOfItsOwn` (and nothing before that test was added).

## After the merge with master: the demo window's allocation pin

Master's `DrawnTextTests.aWindowThatNeverAsksCostsWhatItDid` (record 479, `<= 6545` over four demo frames) read 6553 on this branch. The demo declares an identifier on a plain container, so the stand-in search ran every frame, and merely
reading `hitboxes` in a new function (or a loop with a `where` over the array) cost one allocation per frame (measured: even `for i in hitboxes.indices where hitboxes[i].layer > 0` in a separate function, +4 over four frames; a function
that only reads `records` costs none). The reachability check (a scroller with content, no node of its own and a handing-down container above it) now rides the one loop `buildResult` already makes over the hitboxes (the `pressable`
loop, moved before step 1b), and runs only when such a container exists; the stand-in records are built only when it finds one. The demo reads 6545 or less again with no pin moved.

## Carried

A stand-in's geometry is the scroller hitbox's clipped bounds, not the unclipped viewport frame. A custom scroller (the public `registerScrollRegion`) has no content size and gets no stand-in. `List`'s own id is the outline's (unmeasured against MetalUI).

## Probe output (second run, full)

```
=== V1 VStack{Text a(id a); Button b(id b)}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=2
  AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c kids=0
=== G1 Group{Text a(id a); Button b(id b)}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=2
  AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c kids=0
=== S1 ScrollView{VStack{Text a(id a); Button b(id b)}}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=2
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
    AccessibilityNode role=AXButton sub=nil label=b value=nil id=b kids=0
=== S1b ScrollView{Text a(id a)}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
=== C1 Rows().id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=2
  AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c kids=0
=== L1 List{Text a(id a); Button b(id b)}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  ListCoreScrollView role=AXScrollArea sub=nil label=nil value=nil disabled kids=1
    SwiftUIOutlineListView role=AXOutline sub=nil label=nil value=nil id=c rows=2 kids=3
      NSOutlineRow role=nil sub=nil label=nil value=nil kids=0
      NSOutlineRow role=nil sub=nil label=nil value=nil kids=0
      NSTableColumn role=nil sub=nil label=nil value=nil kids=0
=== V2 VStack{Text a; Button b}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=2
  AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c kids=0
=== G2 Group{Text a; Button b}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=2
  AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c kids=0
=== S2 ScrollView{VStack{Text a; Button b}}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=2
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a kids=0
    AccessibilityNode role=AXButton sub=nil label=b value=nil kids=0
=== C2 custom{Text a; Button b}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=2
  AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c kids=0
=== L2 List{Text a; Button b}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  ListCoreScrollView role=AXScrollArea sub=nil label=nil value=nil disabled kids=1
    SwiftUIOutlineListView role=AXOutline sub=nil label=nil value=nil id=c rows=2 kids=3
      NSOutlineRow role=nil sub=nil label=nil value=nil kids=0
      NSOutlineRow role=nil sub=nil label=nil value=nil kids=0
      NSTableColumn role=nil sub=nil label=nil value=nil kids=0
=== P1 VStack{ForEach rows Button(id r_i)}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=3
  AccessibilityNode role=AXButton sub=nil label=row0 value=nil id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=row1 value=nil id=c kids=0
  AccessibilityNode role=AXButton sub=nil label=row2 value=nil id=c kids=0
=== P2 ScrollView{VStack{ForEach Button(id r_i)}}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=3
    AccessibilityNode role=AXButton sub=nil label=row0 value=nil id=r0 kids=0
    AccessibilityNode role=AXButton sub=nil label=row1 value=nil id=r1 kids=0
    AccessibilityNode role=AXButton sub=nil label=row2 value=nil id=r2 kids=0
=== P3 ScrollView{VStack{ForEach Button.combine (id r_i)}}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=3
    AccessibilityNode role=AXButton sub=nil label=row0 value=nil id=r0 kids=0
    AccessibilityNode role=AXButton sub=nil label=row1 value=nil id=r1 kids=0
    AccessibilityNode role=AXButton sub=nil label=row2 value=nil id=r2 kids=0
=== K1 VStack{...own ids}.contain.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  AccessibilityNode role=AXGroup sub=nil label=nil value=nil id=c kids=2
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
    AccessibilityNode role=AXButton sub=nil label=b value=nil id=b kids=0
=== K2 ScrollView{...}.contain.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=2
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
    AccessibilityNode role=AXButton sub=nil label=b value=nil id=b kids=0
=== K3 VStack{none}.contain.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  AccessibilityNode role=AXGroup sub=nil label=nil value=nil id=c kids=2
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a kids=0
    AccessibilityNode role=AXButton sub=nil label=b value=nil kids=0
=== O1 Button.id(x).disabled(true) in VStack.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c disabled kids=0
=== O2 Button.disabled(true).id(x) in VStack.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  AccessibilityNode role=AXButton sub=nil label=b value=nil id=c disabled kids=0
=== O3 Text.opacity.id(x) in ScrollView.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=t id=x kids=0
=== O4 Text.id(x).opacity in ScrollView.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=t id=x kids=0
=== W1 ScrollView{Text a(id a)}.frame(w,h).id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
=== W2 ScrollView{Text a(id a)}.padding().id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
=== W3 custom{ScrollView{Text a(id a)}}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
=== W4 VStack{ScrollView{Text a(id a)}}.id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
=== W5 ScrollView{Text a(id a)}.id(s).id(c)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0
=== W6 ScrollView{Text a(id a)}.id(c).frame(w,h)
NSHostingView role=AXGroup sub=AXHostingView label=nil value=nil disabled kids=1
  HostingScrollView role=AXScrollArea sub=nil label=nil value=nil id=c disabled kids=1
    AccessibilityNode role=AXStaticText sub=nil label=nil value=a id=a kids=0```
