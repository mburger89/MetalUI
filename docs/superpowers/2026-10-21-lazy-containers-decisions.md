# Lazy containers - decisions

Rulings for item L1 (`LazyVStack`, `LazyHStack`, `LazyVGrid`, `LazyHGrid`, `GridItem`; user request 2026-10-02, round 2 2026-10-21).
Spec: [`specs/2026-10-21-lazy-containers-design.md`](specs/2026-10-21-lazy-containers-design.md). Record: `../record/134-lazy-containers.md`
(written). Branch `feat/lazy-containers` from `1bdead8d`. Reserved divergence labels 635-644: **635, 636, 637 taken by this
design, 638 by lane 2 (`LZ-Y`)**, 639-644 unused. Probe: `../probes/swiftui-lazy-containers.swift` (output in its header; a SwiftUI claim below cites its arm).

Prefix **`LZ-`**, lettered. **Next unused: `LZ-AD`.** (Moves in the commit that appends a ruling.)

**Carried.** `DD-F` (window against the scroller), `VL-B`..`VL-Q` (variable rows, `RowExtentIndex`, the anchor), `TB-AH` (bounded
retention), `FI-A`/`FI-B` (ForEach identity), `ID-R`, `PE-V` (a `ProposalScrollView` publishes `ScrollContext`), `GR-L` (lazy grids
deferred to this stage), `CN-H` and divergence 51 (default spacing), `RW-I`, `IV-` (a non-`Hashable` custom layout taints its ancestors).

## LZ-A - SwiftUI's spellings; `pinnedViews:` and `Section` are not offered

**Ruling.** The four containers and `GridItem` take SwiftUI's signatures with MetalUI's `Pixels` lengths and the proposal alignments
`VStack`/`HStack`/`ZStack` use (spec section 2). They are proposal `Element`s (`ProposalElement`), content is
`@ProposalContentBuilder`, and a legacy `Row`/`Column` child is adopted as `LegacyContent` (and makes the container eager, LZ-B).
**Evidence.** The existing proposal containers' shape (`VStack.init`, `NativeElements.swift` 100); probe arms A1-A9, C1-C17.
**Cost if wrong.** A call site written `LazyVStack(pinnedViews:)` does not compile (the typecheck guard G.1 pins that, so adding it
later is additive). A different alignment type would be a source break for every call site.

## LZ-B - A lazy container's unit is a ForEach element or a static leaf; anything else is eager (divergence 636)

**Ruling.** Content is read as a list of **units**: a `ForEach` over proposal content contributes one per element, a `ProposalElement`
leaf one, `Pair` concatenates, `EmptyGroup` none; units are realised on demand through the package protocol `LazyUnitSource`, implemented by
extensions in the new `LazyUnits.swift` (the existing files are not edited). A member that is not one of those (`if`, `switch`, `for`,
a `LegacyContent`, a legacy-row `ForEach`) makes the **container eager**: every unit every frame, laid out as a `VStack`/`Grid` would,
counted in `lazyUnbounded`. A unit that registers 0 nodes adds no extent and no spacing (probe A9); more than one is laid out in
sequence in a stack (A8) and is **one cell** in a grid (divergence 635: SwiftUI makes each view a cell, C14).
**Evidence.** A8, A9, C14. The cursor index a static leaf takes must be known without realising its neighbours, which is why the
member kinds are enumerated (a `ProposalElement` consumes exactly one index through `enteringGroupMember`; an `if` takes one slot and
owes `noteAbsent`/`noteProduced` and animation notes every frame, an `either` two, a `for` one plus `noteLoop`).
**Cost if wrong.** A lazy stack that contains a conditional is eager: correct but unwindowed (observable by `onAppear` counts, so
divergence 636, and by `lazyUnbounded`). `if loading { ProgressView() }` beside a `ForEach` is the common shape this hurts; L1b
(windowing conditional members) is the named follow-up. The grid's one-cell rule differs from SwiftUI only for an element producing
several views.

## LZ-C - Windowing reuses `RowExtentIndex`; the planner glue is mirrored, not extracted from `List`

**Ruling.** The lazy containers use `RowExtentIndex<AnyHashable>` itself (class, Fenwick trees, `forgetMeasurements`, `rebuild(ids:)`,
estimate rules `VL-C`) unchanged. The glue that `List` keeps in `variableWindow`, `rebuildKeepingAnchor` and `prepaintVariableRows`
is **rewritten once over lines** in `LazyCore.swift` (`LazyLinePlanner`), following the same steps in the same order, and `List.swift` is
**not edited**: `List` windowing, `TB-AH` and the `VL-` pins must not move in this item.
**Evidence.** The glue is `List`-typed (`Data.Element.ID`, `ListOrigin`, `builtIDs`); extracting it means touching 1274 lines of a
file whose pins this item must leave green and whose retained replay (`RW-`) is carried by `ListOrigin.sameEntry`.
**Cost if wrong.** Two copies of the anchor arithmetic: a future fix to one must be made in the other. Mitigation: the planner cites
`VL-E`..`VL-H` in its header, mirrors their test shapes (2.6, 2.8), and the follow-up "extract the planner" is named in the spec.
If the item's intent was a literal shared code path, lane 1's first commit can extract it behind `List`'s existing pins instead;
that is a larger, riskier first step, not a different design.

## LZ-D - Size and spacing are the probe's, not "widest realised child"

**Ruling.** A lazy stack answers the **proposal** on its cross axis when there is one and the **first unit's first node's** answer at
`(nil, nil)` when there is not; its main axis is its content (the anchor-relative sum, never greedy). Spacing `nil` is
`ProposalSpacing.platformDefault` (8) between units that each contribute a node, uniformly (no per-pair zero-spacing edge: a `Spacer`
or a `Text` neighbour is divergence 51's territory, unchanged). Children align across by `alignment` and overflow centred.
**Evidence.** A1, A3, A3b, A3d, A5, A6, A7 (the premise "widest realised child" is refuted: first), A2/A2c, A10.
**Cost if wrong.** A nil-cross lazy stack (inside a horizontal scroller, which is not windowed on that axis anyway, R5) answers a
different width than SwiftUI if the first-child rule is only the probe's special case; the three-arm separation (first, widest,
smallest) makes that unlikely.

## LZ-E - The window: viewport plus two, a bounded cold slice, and unbounded where SwiftUI is

**Ruling.** Bounded = a scroll context on the container's own axis with a known viewport. Window = anchor - 2 ..< bottom-line + 1 + 2
(`List.overscan`, 2) - divergence **637**: SwiftUI realises exactly the on-screen views (R1: 10 of 1000), MetalUI realises and
`onAppear`s up to 4 more, because the viewport is one frame stale (`DD-F` item 3) and no margin would flash on a fast wheel. Cold
(viewport 0): the first **32 lines**, then one more frame - not every line as `List` does (`MP-I`), because a 10 000-child first frame
must stay O(viewport) (`LazyWindow.coldLines`). Unbounded (no scroller, the other axis, `Deferred`, eager fallback): every line,
measured, counted - SwiftUI does the same in a scroller of the other axis (R5) and outside any scroller (A-arms).
**Evidence.** R1, R2, R5; `DD-F`; `MP-I`. **Cost if wrong.** A first-frame flash of 32 lines of estimate-sized placeholders on a
very tall first viewport (a 32-line cold slice is shorter than the viewport when lines are under viewport/32 tall): the next
frame fixes it (human check LZ1); raising the constant costs cold-frame work linearly.

## LZ-F - `LazyStackLayout` is a custom `ProposalLayout` that taints, with no kernel change

**Ruling.** The realised nodes are registered under one `requestNativeLayout(LazyStackLayout(...))`; the layout is **not** `Hashable`,
so it taints exactly its ancestors for the layout memo (`IV-`, as `VariableRowsLayout`). No registrar parameter, no `LayoutTree`
node kind, no signature line, no `Handlers` member, no `PlatformWindow` requirement.
**Evidence.** `ProposalLayoutContainer` (`requestNativeLayout`) and `VariableRowsLayout`; `everyRegistrarParameterIsInItsSignature`
is not engaged. **Cost if wrong.** A `ScrollView` above a lazy stack loses the layout memo's whole-placement hit (the keyed subtree
placement memo `SB-AD` still serves units inside). A `Hashable` layout keyed by the window would regain it per window at the cost of a
signature change in `MetalUILayout` (a shared file); not worth it before it is measured.

## LZ-G - The anchor, rebuilds by id, and window-local duplicate dedupe

**Ruling.** Prepaint corrects the scroll offset by `D = index.offset(of: anchor) - anchorY` through `noteScrollAnchorAdjustment`
(`VL-G`); a count change or a realised id that differs from the recorded one rebuilds the index by id and keeps the anchor by id
(`VL-E` item 3, `VL-O`); the index is `O(n)` to rebuild and that cost is counted (`rebuilds`), never per frame. Duplicate ids dedupe
**within the realised window** (first wins): a whole-data `Set<ID>` is `O(n)` per frame and would defeat the 10 000-child pin's point.
**Evidence.** `VL-` pins; `ForEach.produceElements` dedupes all data (`FI-A`) because it realises all data.
**Cost if wrong.** Two equal ids far apart both realise (aliased `@State`, a doubled accessibility id); the same limitation as
`List`, which never dedupes (divergence 255).

## LZ-H - A scrolled-out child keeps its state the `List` way: `TB-AH`, no `noteLoop`

**Ruling.** The lazy `ForEach`'s slot calls `noteWindowedParent(slot)` (the element scopes' `noteNamed` is then a no-op) and **never
calls `noteLoop`** (`DD-C`'s reset is exactly what a moving window must not trigger); a removed datum's state lingers until the
table's own sweep, as a `List` row's does. Out-of-window children keep `@State` while the table is within `TB-AH`'s bound (>256
entries and more than two generations out: lost). The lazy unit scope mints a named id, so it owes a `noteNamed` call and an arm in
`everyNamingSiteStartsAReturningNameFresh`. No transition ghosts for a removed lazy child (a lazy child that leaves the window is not
removed).
**Evidence.** S1 (SwiftUI retains across a round trip, S2 control); `TB-AH`; `ID-R`. **Cost if wrong.** State of a child left far away
is lost once the table is large (bounded, documented: "keep durable values in data"); SwiftUI's retention looked unbounded in the
one arm run, so this is the existing `TB-AH` divergence family, no new label.

## LZ-I - Work counters: `lazyUnitsRealized`, `lazyLinesRealized`, `lazyUnbounded`

**Ruling.** `Frame.lazyWork` (build-summed, classified `.buildOnly`) counts units realised, lines realised and unbounded fallbacks;
`FrameWork` exposes the three (class M, one public declaration each, doc comments, inventory rows). A pin compares against an eager
`VStack`/`Grid` stand-in of the same data, so "O(viewport)" is a ratio of work, never a time.
**Evidence.** `forEachIdentityWork`'s shape; practices ("performance tests count work"). **Cost if wrong.** A renamed or extra field is
a public-API change of `MetalUITesting` (class M, additive).

## LZ-J - Accessibility exposes realised children only, with no list position

**Ruling.** An off-screen lazy child has no node and no accessibility record, as an out-of-window `List` row; a realised child's
record is its element's own. `AccessibilityNode.logicalIndex` (the `List` row hint, `AB-L`) is **not** published for lazy units (a
position among 10 000 needs an accessibility set-size field both bridges would have to translate). VoiceOver is a human check
(`LZ3`), never claimed (`IX-AE`).
**Evidence.** `List`'s windowed rows (`AB-X`); both bridges translate every neutral field (the `Mirror` count), so a new field is a
shared-bridge change. **Cost if wrong.** A screen-reader user hears no "row 4 of 10 000"; carried to an accessibility follow-up.

## LZ-K - `GridItem` tracks: one pure solver, in `MetalUILayout`

**Ruling.** `GridTrackSolver.resolve(items, available, defaultSpacing: 8) -> (tracks, gaps, origin)` implements the probe's reading:
fixed exact; a flexible item whose minimum exceeds the equal share takes its minimum, the rest share what is left equally, clamped to
each maximum **without giving the excess back** (C4, C6, C15); an adaptive item takes `n = max(1, floor((rest + s)/(min + s)))` columns of
`(rest - (n-1)s)/n` clamped to its maximum, `rest` = available minus the fixed items and the gaps around them (C1-C3, C16, C17); the
gap after a track is its item's `spacing` (C7), the last item's ignored; tracks together are placed by the grid's alignment inside
`available` (C8) and the grid is `max(available, tracks)` wide with the origin at 0 on overflow (C5). At a nil available extent a
track is the widest of the **first line's** cells' answers and an adaptive item is one track (LZ4, C12). **Two adaptive items, or an
adaptive item beside a flexible one** are unprobed: the remainder is shared equally between them, MetalUI's own ruling, pinned as such
and claiming no divergence.
**Evidence.** C1-C17. **Cost if wrong.** A grid mixing adaptive and flexible items lays out differently from SwiftUI; pure and Linux-tested
so a later probe changes one function.

## LZ-L - The grid's column count is built from last frame's width; a mismatch asks for one more frame

**Ruling.** The cells a row holds are decided at build time, before layout knows the width, so `LazyGrid` builds with `columnCount`
= the solver's count for the width stored in `LazyOrigin.crossExtent` by last frame's prepaint (always right with fixed/flexible
items, whose count is static). With an adaptive item and no stored width (the first frame) it builds **one** column of the cold slice;
`LazyGridLayout` resolves real tracks from its bounds and, when the resolved count differs, prepaint calls `requestAnotherFrame()`
(divergence-13's mechanism). The layout of the mismatched frame is the built count's, never a crash.
**Evidence.** `DD-F`, divergence 13 (the same one-frame stale rule for a `List`'s viewport). **Cost if wrong.** An adaptive grid shows
one frame of the wrong column count on its first frame and on a width change (human check LZ2); a fix would publish the cross extent to
`ScrollContext` (a shared type), declined here.

## LZ-M - A grid line is a row; its extent is its tallest realised cell

**Ruling.** A `LazyVGrid`'s lines are rows of `columnCount` cells (a `LazyHGrid`'s columns of `rowCount`); the same `RowExtentIndex`
holds line extents (`extent + line spacing`); a line's extent is the tallest realised cell in it (C10, C11) and unrealised lines
count as the running mean (G2). The grid's row spacing is `spacing:` (default 8).
**Evidence.** C10, C11, G1, G2. **Cost if wrong.** A tall cell realised late shifts later lines by its excess (anchor-corrected).

## LZ-N - Not built: `pinnedViews:`, `Section`, windowed conditional members

**Ruling.** Neither is cheap: `Section` does not exist in MetalUI, and pinning one realised unit to the viewport edge means paint-time
translation with hitboxes, accessibility frames and the anchor correction following it (`GX-U`'s share-floor territory). The probe's
pinned arm (H1) read minY 0 at offset 300 but its control (H0) never reported a frame, so SwiftUI's pinned behaviour is **unproven
here**: no divergence claimed, the absence is listed under "not offered". Windowed `if`/`switch`/`for` members: LZ-B.
**Evidence.** H0/H1. **Cost if wrong.** A sticky-header list is not expressible with lazy stacks (use a `List` or an overlay) until L2.

## LZ-O - `scrollTo` reaches an unrealised ForEach element through the index

**Ruling.** A `ScrollViewReader.scrollTo(id)` whose key is a ForEach id of an **unrealised** unit resolves against
`RowExtentIndex.offset(of:)` with at most one refinement carried into the next frame (`VL-H`, `VL-P`), exactly as a variable `List`
row; keys are noted only while a `scrollTo` is pending (`DD-K`, `notesScrollKeys`), so `O(n)` ids are walked only then. A static
unit is a `scrollTo` target only while realised.
**Evidence.** T10 (`swiftui-data-and-scrolling.swift`: an unrealised lazy row is reachable, 4500). **Cost if wrong.** If the carry
cannot be reproduced for grids lane 2 may defer grid `scrollTo` (named in the record), never ship a target that lands wrong.

## LZ-P - A lazy child is an ordinary occurrence; the container's own state is compared, never plain

**Ruling.** Each realised unit runs the same `requestProposalGroupLayout` / `prepaintGroup` / `paintGroup` an element in a
`VStack` runs, so `.equatable()` skips, retained paint and prepaint replay and the graft apply per unit unchanged (test 2.13, run
under `METALUI_VERIFY_RETAINED=1`). The container's `LazyOrigin` is written only through the compared
`withState(_:initial:unchanged:)` (`RW-I`) so a settled lazy container does not bump a version: no new retained-subtree code (C14-i's
files are not touched); a lazy container that fails to replay is a counted miss, not a trap.
**Evidence.** `RW-G`, `RW-I`, `RW-S`. **Cost if wrong.** A lazy container above a retained subtree misses where `List` hits; the
`everyStateWriteSiteIsClassified` test gains a row per new file so a plain write is caught.

## LZ-Q - Verification, demo and guide

**Ruling.** The demo is `METALUI_LAZY_DEMO=1` (each section its own function; `everyProductionTreeBuildsOnAOneMegabyteThread` gains
it), the guide section and its hand-copied mirrors are `DG-C`/`DG-D`, the human-checks group is `LZ` (not run). The fourteen images stay
0 px (the demo is behind a switch; the containers add no pixel path) and `Expected.swift` is not edited. The Linux image runs
`MetalUILayoutTests` (the solver), `MetalUITestingTests` and the portable tests; `Backends/SDL` is untouched.
**Evidence.** The item's invariants. **Cost if wrong.** None beyond the verification list.

## LZ-R - Critic's pass: the taint is pinned for both layouts; two rejections recorded

**Ruling.** Both `LazyStackLayout` and `LazyGridLayout` are non-`Hashable` and so taint exactly their ancestors in the layout memo
(LZ-F, `IV-`); the spec had pinned this for no test, so tests 2.16 and 3.11 are added (a window or column-count change under a lazy
container must never be served from `LayoutMemo`; mutation: make the layout `Hashable` over a subset). Test 2.4's literal is derived
(ids 98...112). **Rejected:** (a) matching SwiftUI's no-margin realisation - the two-line overscan is kept for scroll continuity of
variable rows and is divergence 637 with a pin; (b) a `Hashable` layout keyed by the window - its key would have to hold every
measured extent, so a hit would be a stale-layout risk for no gain; (c) the probe's A3b arm does not separate first from widest (first
is widest there); A3d and A3 do (50 vs 100, 30 vs 100), so the first-child ruling stands, re-run byte for byte (62 lines identical).
**Evidence.** Probe re-run 2026-10-21 (A3d, C15, R4, S1 identical to the header). **Cost if wrong.** Two extra tests.

## LZ-S - Legacy rows are units too: `.equatable()` rows and legacy `ForEach` stay windowed (amends LZ-B)

**Ruling.** `LegacyContent` over a `ForEach` of legacy rows (a `Box`, a `Button`, an `.equatable()` component: whatever the proposal builder
adopts) or over one legacy element or component is a unit source: each element is realised through the untyped `requestGroupLayout` with
presentations dropped and the nodes minted as `ProposalNodeID`s, exactly as `LegacyContent.requestProposalGroupLayout` does, under the same
identity (`FI-`, the slot at the segment ordinal, the id-named scope). LZ-B as first written made them eager; but `EquatableComponent` conforms
to `ElementGroup` only (no proposal conformance), so a lazy stack of `.equatable()` rows, the retention unit of C14b, would never have been
windowed, and the same holds for every legacy row. What stays eager: `if`/`switch`/`for` members and any group of unknown cursor span.
**Evidence.** `EquatableComponent.swift` (`ElementGroup` only), `LegacyContent` (ProposalContentBuilder.swift 125); tests 2.12 (a `ForEach` of
legacy `Button`s: an unrealised row has no element) and 2.13 (`.equatable()` rows: 13 realised, 13 getter skips, 0 evaluations).
**Cost if wrong.** A legacy row's flex item fields (`.flexGrow`, `.margin`) are reported and trap as they do in a `VStack` (`PE-C`); a lazy
stack of such rows traps on first realisation of one rather than never. Divergence 636's text names the surviving eager shapes.

## LZ-T - A cold slice is a guess: the frame after it realises exactly the window

**Ruling.** When the window was the cold slice (viewport unknown, `LZ-E`) and prepaint sees the viewport, it asks for one more frame even
though the slice contains the real window (`LazyLinePlanner.prepaint`, `builtCold`): otherwise nothing draws the frame that would settle
the container, and it would hold up to 32 lines until something redraws, not O(viewport). A viewport that is still 0 asks for nothing.
**Evidence.** The harness (`aTenThousandChildLazyVStackRealizesOnlyTheWindow`, `theColdFrameRealizesABoundedSliceThenTheViewportWindow`)
read 32 realised after any number of ticks before this; 13 after. **Cost if wrong.** One extra frame per lazy container at first show.

## LZ-U - An eager lazy stack keeps the lazy cross answer

**Ruling.** A container made eager by LZ-B places every child through `LazyStackLayout` (anchor slot 0, no trailing extent), not through a
`VStack`'s node: its main-axis placement and spacing equal a `VStack`'s (test 2.11 compares y at `.leading`), its cross answer is the lazy
rule (the proposal, else the first child's), and the identity of its children is the content's own (`requestProposalGroupLayout` under the
stack's id, as `VStack`). One answer for a lazy stack whether or not it is windowed means a content change from `ForEach` alone to `ForEach`
plus an `if` moves no width. **Evidence.** Probe A3d/A5 (cross rule); `VStack` A0 (widest). **Cost if wrong.** A lazy stack with an `if`
answers a different width than `VStack` at a nil proposal, as one without it already does.

## LZ-V - The windowed parent is belt and braces; the naming-site arm is not added

**Ruling.** A lazy `ForEach` element's scope is minted at its **absolute data index** (`GlobalElementID.child(of: slot, at: unit, name:)`),
not at a window-relative position as a `List`'s rows are, so a name never leaves a position because the window moved and
`noteNamed` has nothing to depart: `noteWindowedParent(slot)` is not load-bearing today (mutation M15, it removed alone, reddens nothing
in the 33-test lazy set; recorded as an equivalent mutant). It stays, as `List`'s does, so that a later position scheme or a change to
`noteNamed` cannot reset a scrolled-out child; what test 2.7 pins is the pair the spec named (windowed parent removed **and** `noteLoop`
called, M14b: row 0 returns with a new serial). `noteLoop` alone is inert under a windowed parent (`queueLoopResets` walks the positions
`noteNamed` recorded, and a windowed parent records none), which is why the unit test needs both halves. The spec's extra arm of
`everyNamingSiteStartsAReturningNameFresh` for the lazy unit scope is **not added**: under a windowed parent a returning `ForEach` id in a
lazy stack is deliberately NOT started fresh (as a `List` row), so the arm would assert the opposite of the test's rule; a static unit
with `.id(_:)` mints through `enteringGroupMember`, whose arms already cover it. **Evidence.** `StateTable.noteNamed`/`queueLoopResets`
(StateTable.swift 322, 447); mutation runs M14, M14b, M15 (record section 134). **Cost if wrong.** A reader who deletes the windowed-parent
line sees no red and may conclude it is dead; this ruling is the answer.

## LZ-W - A `GridItem`'s alignment is optional and the grid's alignment does two jobs (amends LZ-A and spec section 2)

**Ruling.** `GridItem.alignment` is `ProposalAlignment?`, default `nil` (SwiftUI's `Alignment?`), not the spec's non-optional `.center`: a
`nil` item takes the grid's `alignment:` as its cells' alignment in the track, and the grid's `alignment:` ALSO places the tracks
together inside the offered extent. A `LazyVGrid`'s `HorizontalAlignment` is read through `proposalAlignment`, so its vertical factor is
centre (a cell is centred in its row, C10); a `LazyHGrid`'s `VerticalAlignment` has horizontal factor centre (C11). An item's own alignment
overrides both factors for its cells (C9).
**Evidence.** C8 against C8c: two `.fixed(30)` columns with gap 8, grid alignment `.leading`: c0 at 0 and c1 at 38, which a centred 10-wide cell
in a 30-wide track (10 and 48) refutes; default `.center`: c0 at 76 = 66 + 10, c1 at 114. So `.leading` moves the tracks (origin 0, not 66) AND leads
the cells; the spec's first reading ("tracks aligned by `alignment:`") was right about the tracks and silent on the cells, and its test literals
(0 and 38) were the probe's, derived under a rule that gave 10 and 48. C9: an item's own `.topLeading` and `.bottomTrailing` place cells in a
20-tall row at y 0 for both. **Cost if wrong.** A call site writing `GridItem(.fixed(30), alignment: .center)` is source-compatible with the
optional spelling; a non-optional type would have made `nil` unspellable and every default a hidden `.center`. Test 3.2a separates the two
jobs (leading and centre arms), 3.2b the item override.

## LZ-X - A grid cell is a unit: several nodes are one vertical stack, none is an empty cell, an eager grid makes each node a cell (divergence 635)

**Ruling.** A `ForEach` element or static member that registers several nodes is ONE cell: its nodes are stacked along the line axis with
the platform spacing (8) and placed together by the cell's alignment (a `LazyHGrid` cell stacks them along the column, as the grid's lines run).
A unit that registers no node is an **empty cell**: it keeps its column slot and adds no extent and no gap (a line of only empty cells adds
nothing, as a stack's empty unit, A9); a duplicate id inside the window is the same empty cell, so the columns of its line stay aligned. The
eager fallback (LZ-B) has no unit to group by, so there every NODE is a cell, which is SwiftUI's own rule.
**Evidence.** C14b (added by this lane to the probe): two `.fixed(40)` columns, an element of two views a, b then c lay out as a (71, 0), b (119, 0),
c (71, 18), byte for byte three plain cells (C14c), so SwiftUI's cell is the VIEW; C14's single column cannot separate that from one stacked cell
(a 0, b 18, c 36 either way), which the first design took as the evidence. MetalUI's units are the realisation granule (the window is in whole
cells and lines, the index keys a line by its first unit): splitting a unit's nodes across cells would make a cell count unknowable without
realising it. **Cost if wrong.** A `ForEach` whose element yields two views lays out in different cells than SwiftUI's: pinned as divergence 635
by test 3.5 (two columns: c lands in cell 1 of row 0 at (119, 9)); the common shape (one view per element) is identical.

## LZ-Y - The tracks' count is known at build time from the stored width, and stored without a scroller too (amends LZ-L)

**Ruling.** `LazyOrigin.crossExtent` is written by the planner's prepaint inside a scroller on the grid's line axis; a grid outside one (a plain
stack, the other axis, an eager content) writes it through the same compared `withState(_:initial:unchanged:)` in its own prepaint,
**only when an item is adaptive** (a fixed or flexible count is static and needs no memory, so those grids create no state outside a scroller).
Without it an adaptive grid in a `VStack` would have built one column for ever. The next build reads it through `peek` (no read journal entry,
no version bump) and resolves only the count (`builtColumns`); prepaint compares the count `placeSubviews` resolved
(`LazyGridProbe.resolvedCount`, a class so the layout stays a value) with the built one and asks for one more frame when they differ.
**Evidence.** Test 3.8 (first frame one column and 32 cells, 39 after, 65 after widening to 300 with one more frame); `LZ-L`'s `DD-F` item 3
precedent. **Cost if wrong.** The probe box is written by placement, which a placement-memo restore (`SB-AD`) skips: a restored placement leaves
the box `nil`, which reads as a match, never a spurious frame; the layout is tainted for the root memo (`LZ-F`) so its own placement always
runs. A width change costs one frame at the old count, divergence **638** (the spec reserved 635-637 for the design; 638 is the next label of this
branch's reserved range 635-644), human check LZ2.

## LZ-Z - The grid's work counters: cells are units, rows are lines; an eager grid counts every node

**Ruling.** `lazyUnitsRealized` counts cells realised (the window's lines times the line length, the last line possibly short; an
empty duplicate counts no unit), `lazyLinesRealized` the rows (columns) of the window, `lazyUnbounded` a container that realised everything. An
eager grid adds one unit per node, rows by the built count, and one unbounded. A pin on a grid reads both: 26 cells and 13 lines for 20-point rows
in two columns (test 3.6), against an eager `VStack` of `HStack` rows holding the same 10 000 cells, ratio >= 300.
**Evidence.** Test 3.6 (cold 64 cells in 32 lines, warm 26 in 13). **Cost if wrong.** None beyond the pin's literals.

## LZ-AA - An `if`, `if`/`else` or `switch` at a lazy container's own level is windowed through the tree reading (amends `LZ-B`, narrows divergence 636)

**Ruling.** A lazy stack's content whose type holds an `OptionalGroup` or `EitherGroup` at its own level (directly, or through a `Pair`, a tuple or adopted legacy content; `lazyLevelCapableType`, decided from the type alone, cached) is flattened by `LazyTree.swift`'s reading, as a `DisclosureGroup`-holding content already is (`OG-C`): the `if` reserves its one slot (`if`/`else` both slots, the untaken one noted absent), the taken branch's units are realised under it, and every sibling `ForEach` and static member keeps its own source, so a header, rows, a label and more rows read as units and only the window is built. Identity equals the eager `VStack`'s (`ID-B`, `ID-C`). The check does not look inside a `ForEach` element or a `Component`, so a `ForEach` whose elements hold an `if` is still read by `LazyForEachSource` in `O(1)` (the tree reading would evaluate every element per frame), and content with no conditional at its own level takes the path it took. Still eager (divergence 636): a `for` loop (`ArrayGroup`) and an `if` inside a `Section` (a `Section` is flattened without a pass to reserve slots); `LazyVGrid`/`LazyHGrid` read their content without the tree reading, so their `if` stays eager too.
**Evidence.** Probe `swiftui-lazy-mixed-content.swift` `M0`..`M5`, two identical runs: SwiftUI builds a window of 10 for a header + two `ForEach` blocks, an `if` row beside a `ForEach`, `if`/`else`, two `Section`s and an `if` inside a `Section`. MetalUI before: an `if` shape built 150 to 152 rows, 4,537 to 4,593 allocations an idle frame, one unbounded container; after: 13 built, 14 element requests, 1,045 to 1,201 allocations. Single-`ForEach` stack: 14 idle and 16 per wheel step element requests, 1,022 and 1,174 allocations under `SWIFT_DETERMINISTIC_HASHING=1`, master's exactly. **Cost if wrong.** An `if` flipping rebuilds the lazy table (one source per level), not the rows; the tree reading evaluates a conditional's content once a frame, as the eager path does.

## LZ-AB - A lazy container inside a lazy unit windows against the scroller's viewport, not its own top (amends `LZ-E`, `LZ-AA`)

**Ruling.** The enclosing lazy container tells the planner inside each of its units, in place on the scroller's `ScrollContext` (`ScrollContext.nest`, a flag and a `Float` in the padding of the context, no new field on `Frame`, `Hitbox` or a retained record; part of the context's `==`, so a graft that read a nested window is replayed only over the same one), where the viewport's top is in that unit: its own `localTop` less the unit's start in its index (`offset(of:)`, measured or estimated), for the cold frame too (a cold container's units are hinted from `localTop = offset - origin`, or the window's extent less the total when end-pinned). A nested `LazyLinePlanner.plan` then (1) realizes no line while the container is wholly outside the viewport plus its own overscan (leading extent above, trailing below; measured extents kept), (2) otherwise windows by the viewport's intersection with the container, never the clamped scroller offset `LZ-E` copied from `List`, from the hinted top even when that is an estimate (a fresh container draws, never blank), so a wrong estimate costs at most one viewport's lines of spurious `onAppear` (a 200-point viewport of the 24-point fallback estimate and the overscan each side, 14 lines) and prepaint corrects it on the next frame, (3) on a cold frame, where the scroller's viewport is not yet known, takes the window's extent along the axis as the viewport (`Frame.windowExtent(along:)`; no viewport is larger), never `coldLines` and never zero, and (4) lets its anchor adjust the scroller only while the viewport's top is inside it (`VL-G`), since a container wholly above the viewport moved the whole scroller a second time. **A nested container does not store its origin** (`LazyOrigin.offset` stays 0; its prepaint computes the real one when it needs it): the hint is the only origin its plan reads. A first version stored it and read it back in the plan; a replayed `.equatable()` row skipped that compared write, so the next plan windowed by a stale origin and a bottom-anchored transcript showed holes (cells of a grid line in view missing, measured: row 6 lines 6 and 7 at wheel steps 19 to 21), and `METALUI_VERIFY_RETAINED=1` trapped `writeMissed`. A container that is the scroller's content but not at its top (`ScrollView { VStack { tall header; LazyVStack; tall footer } }`) is also windowed by the intersection once it has a stored origin: wholly below or above the viewport plus its overscan it realizes no line, as SwiftUI does (probe `N3`), where master realized the viewport's lines from the clamped offset; nothing else of a non-nested container changes, its cold frame included (the cold slice of `coldLines`, gone at the next frame) and an end-pinned one keeps master's path. Probe `swiftui-nested-lazy-grid.swift` `N1`..`N6`: SwiftUI builds nothing for a grid far below (N3, N5b), the viewport's cells for one at rest (N1, N2, N4), and is itself imprecise for a grid scrolled past (N6: 44 of 60 built), so nothing there is a divergence.
**Carried.** `List.variableWindow` and `List.prepaintVariableRows` still clamp the scroller offset by their own extent (their origin is 0, as `LZ-E` assumed); a lazy container inside a `List` row is windowed by this ruling, a `List` inside a lazy unit is not. A nested container whose data is reordered while it is wholly outside the viewport keeps its stale index until it comes back (it realizes nothing meanwhile). On a cold frame or a first build the hint is only as good as the enclosing container's estimates, so the lines drawn first can be the wrong ones for a frame (the first lines of the last row's grid in an end-pinned transcript, where the last are in view); they are bounded as in (2).
**Cost if wrong.** A nested container is measured at its line estimate while outside, so a row above the viewport can be shorter than its real height until the viewport reaches it (the anchor test pins that nothing in view moves otherwise, and that every cell the viewport holds is live after each step).

## LZ-AC - A data change while the container is not scrolled into keeps no row in place (amends `LZ-G` and `VL-G` item 3, for lazy containers only)

**Ruling.** When the viewport's top is within 0.5 points of the container's leading edge or before it, a data change (a count change, or a realised id that differs from the recorded one) rebuilds the index by id **without** `rebuildKeepingAnchor`: line 0 stays on top, nothing shifts, so an item inserted at the start is drawn on the first frame (`LazyLinePlanner.plan`, stacks and grids). Past that the row on top is kept as before. The measure is the container's, not the scroller's (`rawTop`: the scroller's offset less the container's stored origin, or the nest's value for a container inside a lazy unit), so a header above the stack changes nothing; 0.5 is the tolerance for a device-pixel offset (`DSA-J`), under the probe's smallest scrolled arm, 1 point (`g`). Three containers keep the row even there: a content `List` and an outline `List` (they share the planner, `keepsRowAtTop`; divergence 146 is unchanged); a scroller whose `scrollPosition(id:)` binding holds an id, the app's or one the scroller reported (`d1`, `k`: the id is the anchor); and a scroller following its end, or with a `defaultScrollAnchor` on an end and still AT that end or with nothing to scroll (`ScrollChrome.holdsEnd`, per axis of a two-axis scroller): scrolled away from it, an end-anchored scroller answers like any other (`j1`). The scroller's facts reach the planner as `ScrollContext.holdsRowAtTop` (and `ScrollAxisContext`'s), a `Bool` in existing padding, part of `==`, so the context and `Frame` are no larger.
**Evidence.** `swiftui-lazy-prepend.swift`: `a`, `a2`, `c`, `d0`, `e`, `f`, `h`, `h1`, `n1` and `j1` show the new item, on both axes; `i`, `i5` the same for grids; `b`, `d`, `e2`, `f2`, `g`, `g2`, `h2`, `i6`, `n2`, `n4` keep what is on screen; `d1`, `k`, `i7` keep an id a position binding holds. `LazyPrependTests`.
**Carried (divergence 268).** `n3`: a lazy stack inside a lazy unit, under a header inside that same unit, with the scroller inside the header. SwiftUI shows the new item. A nested container stores no origin (`LZ-AB`) and knows only where the viewport is in its UNIT, so it reads itself as scrolled into and keeps its row. `List`'s own windowing (`List.variableWindow`) is not touched.
**Cost if wrong.** A lazy stack that relied on the row on top staying while not scrolled into (older messages loaded above an unanchored transcript, or a bottom-anchored one scrolled up to its top) now shows the new rows; a scroller following or at its anchored end, and a bound `scrollPosition(id:)`, keep them.
