# MetalUI public API — an overview

A map of the public surface by area: what each area holds, how it relates to
SwiftUI, and where to read more. Every public declaration (3836 of them, in
sixteen modules) belongs to one of 213 inventory families; the mechanical map
is `probes/closeout-inventory-map.tsv`, checked by
`probes/closeout-inventory-check.sh` (it prints nothing when every
declaration is classified), and the human-readable table with each family's
evidence is [`record/66-closeout.md`](record/66-closeout.md) §1.

For task-led walk-throughs (layout, state and identity, input, presentations,
drawing, cross-platform) see [`guides/README.md`](guides/README.md); this page
is the reference they link to.

**Classes.** **A** — SwiftUI-aligned: the behaviour matches a measured
SwiftUI answer (a probe arm in `probes/`) and a test pins it; numbered
exceptions are in [`divergences.md`](divergences.md). **M** — MetalUI-only by
design: no SwiftUI counterpart. **X** — deprecated, with its replacement.
**D** — a documented divergence. What SwiftUI has and MetalUI does not is in
[`divergences.md`](divergences.md#not-offered).

Platforms: macOS (AppKit + Metal, the default), Linux and Windows (the
`MetalUISDL` product of the root package, behind its `SDL` and `AccessKit`
package traits, `PX-H`; [`getting-started.md`](getting-started.md) says what
to install). `SDLPlatform(options:)` takes `SDLPlatform.Options`; `.headless` opens hidden
windows that render offscreen, for a CI smoke test with no display
([`testing.md`](testing.md#a-ci-smoke-test-of-the-real-window), `IC-J`). `Options.applicationID` names the window's Linux application id (Wayland `app_id`, X11 `WM_CLASS`) before SDL starts; `launchingSingleInstance(id:)` supplies it when unset (`AP-A`…`AP-F`, `packaging.md`). iOS and the other Apple platforms are out of
scope (`PB-A`).

## App and window — M

`App` (`App(device:textSystem:)` on macOS, `App(platform:textSystem:)` for any `Platform` — the SDL one on Linux and Windows; `openWindow`, `run`), `Window` (theme,
environment, focus, keymap, input), `Frame`, `renderFrame(_:size:scaleFactor:textSystem:atlas:)`
for a headless frame. A window redraws on a display link, only when dirty.
SwiftUI's `App`/`Scene` lifecycle is not offered.

**Window sizing** (`SV-L`, `SV-M`; SwiftUI's `.defaultSize` and
`.windowResizability` scene modifiers become window state, `App` not being a
`Scene`): `App.openWindow(title:size:minSize:maxSize:windowResizability:startsDisplayLink:content:)`
— `size` is the default size — and `Window.minSize`, `Window.maxSize`,
`Window.windowResizability` (M), settable at any time; `WindowResizability`
(A) `.automatic`, `.contentMinSize` (the root's answer at a zero proposal is
the minimum, following the content), `.contentSize` (adds its answer at an
infinite proposal as the maximum). `.automatic` asks the content nothing
(divergence 126). The platform receives the effective limits through
`PlatformWindow.setContentSizeLimits(minimum:maximum:)` only when they change.
`Window.drawnChromeHeight` (M, read-only, `SG-F`) is the height MetalUI draws above
the root — the menu bar's 25 plus the toolbar strip's 39 — and 0 where the platform
shows its own; an explicit `minSize`/`maxSize` is the content's size **below** it
(AppKit's `contentMinSize` excludes its toolbar too), so the platform receives the
height plus the chrome.

## Elements — M

MetalUI's equivalent of `View` is three protocols with gpui's phases:
`Element` (`requestLayout` → `prepaint` → `paint`), `ElementGroup` (zero or
more elements: what a builder closure produces), `StyledElement` (an element
with a `Style`, a `Decoration`, an id and `Handlers` — the legacy modifiers
hang off it), and for the SwiftUI vocabulary `ProposalElement`/
`ProposalElementGroup`. The phase objects are `LayoutPass`, `PrepaintPass`,
`PaintPass` (hover, active and focus are readable only in paint). A custom
leaf registers through `LayoutPass.requestNativeLeaf`; a custom container
writes a `ProposalLayout` (below). `Component` composes elements with its own
state, layout-transparent (a `.frame` on a multi-member one is divergence 56). `Deferred` hoists its content to
the window's top layer — a portal for modals, popovers and tooltips
(divergences 9, 10).

## Builders, identity, state, binding, environment — A

- **`ElementBuilder`** — `@ViewBuilder`'s shapes: blocks, `if`, `if`/`else`,
  `switch`, `for`; each `if`/`for` is one structural slot and content an
  evaluated conditional removes resets on return (`ID-B`, `ID-C`). A block of
  two or more statements is one `TupleGroup` (`buildBlock<each>`, SwiftUI's
  `TupleView`; one statement is itself), so a builder's debug stack frame is
  linear in its child count (`PE-AB`; it was a `buildPartialBlock` chain of
  `Pair`s). `AnyElement` is `AnyView`.
- **`ProposalContentBuilder`** — the builder of every SwiftUI-vocabulary
  container's content (`HStack`, `VStack`, `ZStack`, `Grid`, `GridRow`,
  `ProposalScrollView`, `ProposalLayoutContainer`, a `ProposalLayout`'s
  `callAsFunction`): `ElementBuilder` plus one rule — proposal content keeps
  its type, and any other element, group or `Component` is adopted as
  **`LegacyContent`** (M; made by the builder, never written), identity- and
  layout-transparent, so `HStack { Text("Name"); TextField("Name", text: $name) }`
  composes as SwiftUI's does (`PE-B`, `PE-C`). A legacy item field there
  (`.flexGrow`, `.margin`, …) is reported by name.
- **A `for` loop over a helper returning `some …`** (`for t in texts {
  label(t) }` with `func label(_:) -> some ProposalElementGroup`) does not
  compile in either builder: "underlying type for opaque result type … could
  not be inferred" — a Swift 6.4 result-builder defect no `buildArray` can
  reach (`KF-M`; probe `probes/swift-builder-for-opaque.sh`; guard
  `aForLoopOverAnOpaqueHelperIsAToolchainLimitation`, which turns red when a
  toolchain fixes it). Write `ForEach(texts, id: \.self) { label($0) }`
  (SwiftUI's spelling — its `ViewBuilder` has no `for` at all), a helper
  returning a concrete type (`-> ProposalText`, or a `Component`), or the
  chain inline.
- **Identity** — structural by position; `.id(_:)` on any element group
  overrides it (`ID-G`); a departed name starts fresh (`ID-R`). Two siblings
  with one id share an identity (72).
- **`@State`**, **`Binding`** (SwiftUI's surface, `@MainActor` — 78),
  **`ForEach`** (identity by the id's Hashable value, as SwiftUI; the `List` residue is 255), **`@Environment`**/`EnvironmentValues`/
  `.environment`/`.transformEnvironment`/`.disabled`; `displayScale`,
  `pixelLength`, `controlActiveState`, `controlSize` (76), `backgroundProminence` (`BackgroundProminence`:
  `.standard`, or `.increased` in the content of each selected `List` and `Table` row, and only those; the
  hierarchical styles do not adapt, a selected row's own direct child and an unfocused selection read
  `.increased` too, 244; `OG-Q`), `sidebarRowSize` (`SidebarRowSize`: `.small`, `.medium`, `.large` are 24, 32 and 40 point `List` rows, unwritten the system's Sidebar icon size; the label and icons do not scale, 259; `OG-R`), `dynamicTypeSize`
  (inert as on macOS), `accessibilityReduceMotion`, `accessibilityReduceTransparency` (SwiftUI's
  key, read-only outside; stamped from the platform; while true every `Material` draws an opaque
  grey with no blur, divergence 315; C27, `MT-D`, `MT-F`); `colorSchemeContrast`,
  `accessibilityDifferentiateWithoutColor`, `accessibilityInvertColors`, `accessibilityShowBorders`
  (and `accessibilityShowButtonShapes`), `accessibilityDimFlashingLights`,
  `accessibilityPlayAnimatedImages` (SwiftUI's keys, read-only outside; stamped from
  `PlatformWindow.accessibilityDisplaySettings`; no built-in view reacts, divergences 1075, 1076,
  1078; `AD-A`..`AD-L`) and the writable `legibilityWeight` (`Text` does not read it, 1079); `layoutDirection`
  mirrors layout under `.rightToLeft` (A; a shape's path, gradient unit points, `trim` and
  `UnevenRoundedRectangle`'s corners stay unmirrored, 1045); `colorScheme`, readable while building
  ([Colour](#colour--a--d--m)). `Theme`/`ColorToken`/`.theme(_:)` are
  MetalUI's scoped, paint-only colour tokens (M). An `@Observable` object is
  provided with `.environment(model)` and read with `@Environment(Model.self)`
  (or `… var model: Model?`), keyed by its static type; a missing one traps
  (134, `MD-H`). `ObservableObject` is not offered. **`@Bindable`** (A; `SP-D`, record §177) is SwiftUI's: `$model.property` is a `Binding` over an `@Observable` class, observed through the frame build; `Bindable(model)` also works as a local.
- **`Component.equatable()`** (`where Self: Equatable`, returns `EquatableComponent<Self>`; A, item C14,
  record §104, `IV-B`) — SwiftUI's `View.equatable()`: the component's `content` getter is not run again
  while its value is `==` to the last evaluation's, its own `@State` is unwritten and the `@Observable`
  properties the last getter read are unchanged. No identity level, cursor index or initialiser is added;
  build recursion and layout run as for the bare component; the getter is skipped and, while the occurrence's
  layout, surrounding paint context and pointer/press state are unchanged and the focused element under it is the one it was recorded with (`RK-AQ`), its **prepaint and paint are
  replayed** from a record of their hitboxes, focus registrations, accessibility records and scene primitives
  (record §109, `SB-B`; `FrameWork.contentEvaluations`/`contentSkips`/`contentRefusals`, `elementRequests`/
  `elementPrepaints`/`elementPaints`, `retainedHits`/`retainedMisses`/`retainedIneligible`/
  `retainedSkippedPrepaints`/`retainedSkippedPaints`/`retainedLedgerSnapshots`/`retainedReplayedOps`, M). Their prepaint is replayed too, with a counted redo when a paint-time ambient differs, and an unchanged occurrence skips its build recursion (the graft; record §110, `RK-`; `FrameWork.retainedPrepaintHits`/`retainedPrepaintIneligible`/`retainedRedos`/`retainedBackoffFrames`/`retainedTranslated`/`retainedTranslationRefused`/`retainedGrafts`/`retainedGraftIneligible`/`retainedSkippedRequests`/`retainedGraftedNodes`, M). A component that declares
  `@FocusState`, or reads an `@Environment` value that cannot be compared (a closure, a struct holding one, `\.self`), is evaluated every frame (divergence 346, `IV-D`, `EE-B`, `EE-E`); `@Environment(\.textMeasurer)` is comparable since C14-e (the text system's instance plus the two default styles it resolves, record §127, `CF-A`); a component reading an `Equatable` value, a class or an `@Observable` object through `@Environment` is skipped while what it read is unchanged (C14-c, record §120, `EE-A`; no new declaration). An `.onGeometryChange` scope inside such an occurrence no longer makes it ineligible: its note is replayed into the lifecycle store, the delivery is unchanged, and a translated replay or a graft of an observer refuses by name (record §128, `RG-`; no new declaration, human checks group RG, unrun). A subtree placement restored from the layout memo at another origin is translated (`RG-L`); `GlyphAtlas.dirtyRects` (class M, `MetalUIScene`) lists the regions written since the last `clearDirtyRect()`, and `dirtyRect` is their union (`RG-H`). A pan under a render effect with an accessibility client replays too, the accessibility frames recomputed against the current effect (C14-g, record §129, `AT-A`; no new declaration). The layout memo behind
  it is automatic and has no API (`IV-E`). `METALUI_INVALIDATION_DEMO=1` shows the getter memo and `METALUI_RETAINED_DEMO=1` the replay; human checks: groups IV and SB, unrun. An unfocused `TextField`/`TextEditor`, a `ScrollView`/`List` whose state is unchanged and a closed `Picker`/`Menu`/`.popover` declarer no longer make an occurrence ineligible: a framework read of state is a counted read set, not a write (record §121, `RW-`; one `MetalUITesting` field, `FrameWork.retainedIneligibleReasons`, M; human checks group RW, unrun). A row that moved by layout or scroll replays translated and a static `List` of `.equatable()` rows replays and grafts (record §126, `FS-`; one more `MetalUITesting` field, `FrameWork.retainedTranslationRefusedReasons`, M; `METALUI_RETAINED_TRANSLATION=0` turns the translation off; human checks group FS, unrun).
  Lifecycle and modifier-key scopes (`onAppear`, `onDisappear`, `onChange`, `.task`, `onModifierKeysChanged`) and geometry observers inside an occurrence replay and graft, their callbacks delivered as for an unretained window; translated replays recompute geometry notes, accessibility records and hitboxes opened under the occurrence's own effect (record §131, `RL-`; no API). A change of the effect itself (a zoom: scale, rotation or translation of a `.scaleEffect`/`.rotationEffect`/`.offset` above the occurrence) replays and grafts too, every refusal named in `retainedTranslationRefusedReasons` (`effectNotTranslation` is retired), and an `.equatable()` component declaring `@FocusState` is memoized by its focus slot (record §133, `RZ-`; no API, divergence 346 narrowed; human checks group RZ, unrun). A layout or scroll move and an outer effect change in the same frame replay and graft too (record §157, `EL-`; no API; `effectAndLayoutMoved` is retired and `effectAndLayoutInner` is the one new refusal name; human check EL1, unrun).

## Layout, SwiftUI vocabulary — A

`HStack`, `VStack`, `ZStack`, `Spacer`, `VerticalAlignment` (with text
baselines), `HorizontalAlignment`, `.layoutPriority` — SwiftUI's stack
algorithms (51, 58, 70). The containers take legacy content too — the
controls, `Text`, `Box`, a `Component` — through `ProposalContentBuilder`
(`PE-B`); `ProposalFrame`, `Padding`, `Background`, `FixedSize` and
`nativeOverlay` (MetalUI-only wrappers) still take proposal content only. `Grid`, `GridRow`, `.gridCellColumns`,
`.gridCellAnchor`, `.gridColumnAlignment`, `.gridCellUnsizedAxes` (61–68, 88). **`LazyVStack`/`LazyHStack`/`LazyVGrid`/`LazyHGrid`/`GridItem`**
(A; `LZ-`, record §134): SwiftUI's spellings, windowed against the enclosing `ScrollView`/`ProposalScrollView` (the viewport's lines plus two each side,
divergence 637; the whole content outside a scroller), children of a `ForEach` or static, variable extents through `List`'s own `RowExtentIndex`, an adaptive
`GridItem` resolved by `GridTrackSolver` (635–638); **`pinnedViews: PinnedScrollableViews` over `Section`** on `LazyVStack`/`LazyHStack` (A; `SP-G`…`SP-J`, record §177, divergence 915): a section's header/footer stays at the viewport's edge while the section is current, the stack stays windowed, a `ForEach` of sections is read as units; grids and a `List` take neither. `METALUI_LAZY_DEMO=1`; human checks group LZ, unrun.
`ScrollView`/`ProposalScrollView` over `Axis.Set` (A; `ScrollView([.horizontal, .vertical])`, `XS-A`…`XS-U`, record 237: the wheel goes whole to the dominant axis, small content sits at (0, 0), one thumb per axis, `scrollTo`, `defaultScrollAnchor`, lazy containers and retained replay work per axis), `ProposalScrollView`, `ScrollViewReader`/`ScrollViewProxy.scrollTo(_:anchor:)` (animated under `withAnimation`, `SP-F`), **`.defaultScrollAnchor(_:)`** and **`(_:for:)`** with **`ScrollAnchorRole`** (A; `DSA-A`…`DSA-I`, record 224, divergence 226: `.bottom` starts a transcript at its end and follows it while the scroller is at the end; a wheel or `scrollTo` away releases it; on the scroll view itself, not an ancestor; content that shrinks to exactly the viewport is at its end and content shorter than it is followed only under an end alignment, `DSA-K`, record 543, divergence 270), **`.scrollPosition(id:anchor:)`** with **`.scrollTargetLayout()`** (A; `SP-A`…`SP-C`, divergence 916: the topmost `ForEach` target is written to the binding from the wheel, writing it scrolls; a two-axis scroller tracks its vertical axis, `XS-K`),
`UnitPoint`, `.scrollIndicators`. **`contentMargins(_:_:for:)`** and `ContentMarginPlacement` (A; `CMG-A`…`CMG-F`, record 287, Alloy G43): scroll-content margins inset a `ScrollView`/`ProposalScrollView` (a `List` inside one, and a `CodeView` from PR 2) at its ends while the content still scrolls and draws under them, `.scrollIndicators` insets only the thumb's track, `scrollTo` and `scrollPosition(id:)` measure the viewport minus the margins, a bottom-pinned scroller stays pinned as a margin changes; no safe area (`PB-A`). `ProposalLayout` +
`ProposalLayoutContainer` — SwiftUI's `Layout` without a cache (`SA-A`), over
`MeasurementSubviews`/`PlacementSubviews` and `ProposedSize`.

Modifiers on proposal content (each one layer of one flat
`ModifiedContent<Content, LayoutModifier>`): `.frame` (fixed and flexible;
38), `.padding(Edges<Pixels>)`, `.fixedSize`, `.aspectRatio`/`.scaledToFit`/
`.scaledToFill`, `.background(_ color:)`, `.background(alignment:content:)` (57,
73), `.overlay(alignment:content:)` (73), `.border`, `.opacity` (46),
`.clipShape(_:style:)`/`.clipped`/`.cornerRadius`/`.clip` (an ellipse, a path or two crossing rounded clips is a masked group, `CM-A`, `CM-B`; 224), `.allowsHitTesting`
(41, 44), `.contentShape`, `.onTap`, the gestures, the accessibility
modifiers (`.contentShape(_:_:)` with `ContentShapeKinds` names the shape a
focused `Button`'s ring follows, `IX-AK`), `.font` and the text modifiers, `.transition`, `.animation(_:value:)`,
`.transaction`, `.id`. On legacy content, `.layoutPriority`, `.fixedSize`,
`.gridCellColumns`, `.gridCellAnchor`, `.gridColumnAlignment` and
`.gridCellUnsizedAxes` are spelled on `ElementGroup` and wrap it in
`LegacyContent` first (`PE-F` item 1); `.frame` and `.padding` are the legacy
layers, which lower onto the same kernel. `Pixels.infinity` is SwiftUI's
`.infinity`, so `.frame(maxWidth: .infinity)` compiles (`PE-F` item 2).

The `Native…` names and `.native…` modifiers are deprecated aliases (X) —
except `nativeFrame`, kept undeprecated (`SA-K`).

`HSplitView`/`VSplitView` dividers: `.splitViewDivider(_:thickness:)` (M; hides the line and sets the
gutter, environment-propagated, hit area `max(thickness, 6)`, `HS-I`, record 286); `.splitViewDividerIdentifier(_:)` (M; each
divider, an `AXSplitter` with a settable value, gets the identifier `prefix.index`, `HS-K`, record 324).

## Tables — A / D / M

**`Table`** (A; `TBL-`, record 389, probe `docs/probes/swiftui-table.swift`): SwiftUI's multi-column table over a `RandomAccessCollection` of `Identifiable` rows, virtualised on both axes (rows and columns; 1 000 000 x 200 costs what 1 000 x 20 does). It owns its scroller (a table is greedy and self-scrolling: it answers its proposal on each axis and 0 where it has none, probe `G3`), with a 28-point header pinned to the top and, optionally, frozen leading columns. The six initialisers are SwiftUI's: `Table(_:columns:)`, `Table(_:selection:columns:)` over a `Value.ID?` or a `Set<Value.ID>` binding, and each with `sortOrder:`. **Input (record 390, `TBL-N`..`TBL-Q`, `TBL-Y`, `TBL-Z`):** a click selects (`Modifiers.primary` toggles and ⇧ selects a range in a `Set` table; a `Value.ID?` table ignores them), ↑ ↓ move the lead (⇧ extends) and scroll it into view below the pinned header, Page Up/Down/Home/End scroll without changing the selection, ← → do nothing, Return runs the `contextMenu(forSelectionType:primaryAction:)` action with the selection and a double click with the row, a right-click gives the menu the selection or its row (and `[]` over empty space), and a click on a sortable column's header writes the `sortOrder` binding once (the table never sorts the data; the leading column shows a chevron). There is no type-select (divergence 1109). `ScrollViewReader.scrollTo(rowID)` goes through `tableRowIndex`, and scans without it. A table with no selection and no menu is not a focus stop. **Resize (record 391, `TBL-R`, `TBL-S`, `TBL-AA`):** a drag on a resizable column's divider (6 points over its trailing edge, the column-resize pointer) resizes it within `.width(min:ideal:max:)`; a fixed-width column has no divider and a drag that changes nothing draws nothing. The other flexible columns give the change back when the columns fill the viewport (divergence 1111). Headers do not reorder, as SwiftUI's do not by default, and there is no switch. None of it reads a row beyond the window, except a ⇧ range (its rows) and `scrollTo` without a lookup (a scan). Rows are one uniform height (divergence 1105); cells are one line with tail truncation, a cell larger than its box is clipped to it.

**Columns** (A / D): `TableColumn` with every title spelling (a `LocalizedStringKey`, a string, a `Text`), the `Sort == Never`, `KeyPathComparator`, `value:` and `sortUsing:` forms, `.width(_:)` (fixed, not resizable), `.width(min:ideal:max:)` (default width 100, minimum 10, a surplus split uniformly among the columns with room, never shrunk to fit: probe `W1`..`W4`), `.alignment(_:)` and `TableColumnAlignment` (`.automatic`, `.leading`, `.center`, `.trailing`, `.numeric`); `TableColumnBuilder` (a statement's slot is its identity, so a column keeps its state across an `if` beside it), `TableColumnGroup` and `TableColumnForEach` (the collection is re-read every build, O(columns), and a column is keyed by its element's id). The type shape differs (divergence 1110): `Columns` is `TableColumnGroup<Value, Sort>`, `alignment(_:)` returns a `TableColumn`, and a column's cell content is any `ElementGroup`. Sorting types are Foundation's (`SortComparator`, `KeyPathComparator`, `SortOrder`, `String.StandardComparator`), guarded on macOS, Linux and Windows. `tableColumnHeaders(_:)` hides the header row.

**MetalUI-only (M)**: `tableRowHeight(_:)` (24 points by default), `tableFrozenColumns(_:)` (the first declared columns stay at the leading edge; opaque over the scrolled cells) and `tableRowIndex(_:)` (an id to position lookup that replaces O(n) scans: the selection's lead, a key reveal and `scrollTo`). **The cost**: `Frame.tableWork` and the `FrameWork` fields `tableRowsRealized`, `tableCellsRealized`, `tableColumnsResolved`, `tableDataReads` and `tableColdFrames` count what a build realised and read; at the steady offsets of an 800 x 600 table a frame is one build, 28 rows, 280 cells, 28 data reads and 621 element requests and paints, at any data size. **A paged source** (Sift's `RowRef { ordinal, source }`) needs `count` and `subscript(position)` O(1): the table reads `count` once per build and `data[i]` once per realised row, never the rest. Not offered (`TBL-U`): the rows form (`Table(of:columns:rows:)`, `TableRow`, `DisclosureTableRow`), column customisation, `tableStyle`, `TableColumnAlignment.numeric(_:)`, `SortDescriptor` columns, row drag, `onDelete`/`onMove`, `scrollPosition(id:)` on a table, a header context menu and divider auto-size.

**Cell mode** (M; `TCM-`, record 394): `tableActiveCell(_:)` turns it on and binds the active cell (`TableCell(row:column:)`, the column its declared index); the arrow keys, Tab, Return, F2, Home, End, the page keys and a printable key act on cells, and the cell is revealed on both axes; a focused table draws a 2-point accent ring inside it. `tableCellEditing(_:text:isEditable:onCommit:)` adds an inline editor (Return, F2 or typing begins; Return, Tab and a click elsewhere commit, Escape cancels; `editing` is written when an edit begins and ends, and a caller's `nil` cancels); `tableCellBackground(_:)` fills the whole cell box. `scrollTo(TableCell)` reveals a cell. SwiftUI has no counterpart; a table without `tableActiveCell` is unchanged.

**Accessibility** (M, `MetalUIPlatform`; `TBL-T`, `TBL-AB`, record 392, divergence 1107): a table publishes its logical row and column counts and a header row of `.columnHeader` cells first (sortable ones press and carry the sort direction), then its realised rows, each with its realised cells as their own `.cell` nodes holding the cell's content, so a cell's `accessibilityIdentifier` is findable in every mode. `AccessibilityRole.columnHeader`, `AccessibilitySortDirection` and `AccessibilityNode`'s `columnCount`, `columnIndex`, `headerRowCount` and `sortDirection` are the platform-tree additions. AppKit: `AXTable` with `AXRowCount`, `AXColumnCount`, `AXHeader`, `AXColumnHeaderUIElements`, `AXTableRow` rows, cells with `AXRowIndexRange` and `AXColumnIndexRange`, `AXSortButton` headers; AccessKit: `TABLE` with `column_count`, a `row_count` and `row_index` that count the header row, `COLUMN_HEADER` cells. In cell mode the active cell is the focused and selected cell, and an open editor is a text field inside it.

## Layout, legacy vocabulary — M

`Box`, `Row`, `Column`, `Stack`, `ScrollView` (54), `List` (13, 32, 84;
uniform `rowHeight:` rows, or content-sized rows through `List(_:rowContent:)`
and `estimatedRowHeight:`, 145–147),
`Text`, `Style` (opaque outside the package), `Decoration`/`BorderStyle`, and
the `StyledElement` modifiers: `.padding` and `.frame` (A — SwiftUI's
answers), `.background`/`.hoverBackground`/`.cornerRadius`/`.border`/
`.hoverBorder` (47, 49), `.focusBackground`/`.focusBorder`, the CSS item and
container fields (`.margin`, `.gap`, `.justifyContent`, `.alignItems`,
`.flexGrow`, `.flexShrink`, `.flexBasis`, `.alignSelf`, `.position`,
`.inset`, `.flexDirection` — lowered onto the kernel, unlowerable cases
refused by name), `.hidden` (A), `.opacity` (A), `.clipped`/`.clipShape` (A),
`.allowsHitTesting`/`.contentShape` (A, both spellings), `.onClick` (27), `.onKey`/
`.focusable`/`.onAction`/`.keyContext` (21, 22, 26). Every legacy element
lowers onto the same kernel as the SwiftUI vocabulary. `Row`/`Column` default
to gap 0 (52). The eight sizing modifiers and the `fraction:`/`percent:`
spellings are deprecated toward `.frame` (X). Moving to the SwiftUI
vocabulary: [`migration.md`](migration.md).

## Controls — A

`DisclosureGroup` (`Label: ElementGroup, Content: ElementGroup`; `init(content:label:)`, `init(isExpanded:content:label:)` and the `Label == Text` forms with `LocalizedStringKey` or `StringProtocol`; content evaluated only while expanded, uncontrolled state collapsed initially, the binding written only by input; `OG-A`, `OG-D`; `DisclosureGroupStyle` is not offered), `OutlineGroup` (`OutlineGroup(_:children:content:)` and the `id:` forms over a root element or a collection, `children: KeyPath<Element, Data?>` with `nil` a leaf and a non-nil, even empty, array a group; SwiftUI's five generics, `OutlineSubgroupChildren`; per-group uncontrolled expansion that survives a collapsed ancestor; nested `DisclosureGroup`s in a `VStack`, windowed from an `OutlineIndex` in a `LazyVStack`; `OG-A`, `OG-D`, `OG-K`; the `Binding` forms are not offered), the **content form of `List`** (`List(selection:content:)` over a `Set`, an optional or a disfavoured non-optional binding, `List(content:)`, and the outline `List(_:[id:]children:[selection:]rowContent:)` forms, each literally `List(selection:) { OutlineGroup(...) }`; M for the shape, `List<ListContentRows<SelectionValue>, ListContentBody<Content>>` with the placeholders `ListContentRow`, `ListContentRows`, `ListContentBody` and the alias `ListOutlineBody` in place of SwiftUI's `List<SelectionValue, Content>`; lane 2's lazy tree in `.sidebar` rows, a row's value its `.tag(_:)` else its element id, ↑↓ over the visible rows, a hidden selection kept, the chevron toggles and the row selects, a `scrollTo` in the transaction of an expansion lands in view (divergences 84 amended and 1085; `OG-A`, `OG-E`, `OG-J`, `OG-L`; `.listStyle`, `Section` in a `List` and the `Binding<Data>` forms are not offered; `←`/`→`/`⌥` and accessibility nesting are lane 5)), `Button` (`ButtonRole`, `.keyboardShortcut`; 76, 80), the open style protocols
`ButtonStyle`/`PrimitiveButtonStyle`/`ToggleStyle` with their configurations, `StyleLabel` (M) and the
built-ins (`.automatic`, `.bordered`, `.borderedProminent`, `.borderless`, `.plain`, `.link`, `.glass`, `.glassProminent`;
`.automatic`, `.checkbox`, `.switch`, `.button`), applied by `.buttonStyle(_:)`/`.toggleStyle(_:)` through the environment
(`BY-A`–`BY-K`, 886), `.buttonBorderShape(_:)`/`ButtonBorderShape` (`.automatic`, `.capsule`, `.roundedRectangle`, `.roundedRectangle(radius:)`, `.circle`; read by bordered, prominent and glass buttons, `Menu` and the menu `Picker`; a plain value, not a `Shape`, `BY-L`, `BY-M`), the MetalUI-only `.segmentedPickerShape(_:)` (`SD-E`), a `.tint` filling a segmented picker's selected segment (`SD-F`, 273) and the MetalUI-only `.controlAccentForeground(_:)` for the checkmark and that segment's label (`BY-R`), the MetalUI-only `.segmentedControlTrough(_:)` (`SD-G`), `Toggle`, `Slider`, `Stepper` (80, 82), `Picker`/`PickerStyle`/`.tag`
(81, 82; `.inline` is the radio group, `BY-J`), `List(_:selection:rowHeight:row:)` and the content-sized
`List(_:selection:estimatedRowHeight:rowContent:)` (M; `VL-A`), `TextField` and
`TextEditor` (the `Binding<String>` initialisers A; the controlled
initialisers, submit, undo and paging M). Each composes in both vocabularies
— a `Row`/`Column` and, since `PE-B`, an `HStack`/`VStack`/`Grid` — with
SwiftUI's sizing classes: `TextField` and `Slider` greedy wide, `TextEditor`
greedy on both axes (`PE-D`), the rest hugging; the metrics and the
below-ideal answers are MetalUI's (130, 131), and `List` keeps its
`rowHeight × count` height (84) — a content-sized list answers its measured
rows plus estimates for the rest (147), each row exactly its content's height (145). Style modifiers (`.buttonStyle`,
`.pickerStyle`, `.keyboardShortcut`) return the control: write them on it,
before any wrapper (`PE-R`). `TextField` draws SwiftUI's bordered field by
default and takes `.textFieldStyle(_:)` (`TextFieldStyle`: `.automatic`,
`.roundedBorder`, `.squareBorder`, `.plain`), `TextEditor` an opaque background
and `.textEditorStyle(_:)` — each on the control or on a container, the
innermost winning (`MD-B`, `MD-F`; 132, 133). **`SecureField`** (`SCF-A`..`SCF-H`, D; 1115-1117) is
`TextField`'s one-line editor drawing and publishing one bullet per grapheme: `SecureField(_:text:)`,
`(_:text:prompt:)`, `(text:prompt:label:)`, `.font(family:size:)`, `.foregroundColor`, `.textFieldStyle`, `.onSubmit`.
Copy and cut do nothing, paste and undo work, there is no marked text, and macOS holds secure keyboard entry while it
is focused; its accessibility role is `.secureTextField`. No `axis:` or selection binding.

## Text — A

`Text`/`ProposalText`, `Font` (system sizes, weights, designs, the eleven
text styles, custom families), `Font.Weight`, `Font.Design`, `Font.TextStyle`,
`TextAlignment`, `Text.TruncationMode`, `.font`, `.fontWeight`, `.italic`,
`.foregroundStyle`, `.foregroundColor`, `.lineLimit`, `.truncationMode`,
`.multilineTextAlignment` (60, 86, 87), `.lineSpacing` with `EnvironmentValues.lineSpacing`
(SwiftUI's: between lines only; `TextEditor` takes it, `TextField` ignores it), `.leftToRightWords` with `EnvironmentValues.leftToRightWords` (M, `TE-BA`: every word of a `Text` draws left to right in string order, for commands and paths beside right-to-left text). Text is measured and drawn through
one `TextSystem` chosen per app: CoreText on Apple (`MetalUIText`), the
portable FreeType/HarfBuzz pipeline elsewhere (`MetalUIPortableText`,
`MetalUISystemFonts`) — M. `SystemFonts.designFamilies` (M, `SG-C`) names the
platform's monospaced and serif families per `FontDesign`, and `SystemFonts.resolver()`
registers the first installed one of each lazily (a name; no face is read until a
request resolves); `.rounded` off Apple resolves to the default face.

**Rich text** (rulings `RT-A`…, record §83): styled runs inside one `Text`
on both text systems. A string literal parses SwiftUI's inline Markdown
(`LocalizedStringKey`; bold, italic, strikethrough, code, links, bare URLs and
e-mail addresses) with MetalUI's own parser on every platform; a `String`
value and `Text(verbatim:)` never parse (154: control titles are verbatim).
Interpolation inserts values verbatim in the format's style (151, 156) and
keeps an interpolated `Text`'s or `AttributedString`'s runs; `Text + Text` is
deprecated as in SwiftUI (155: a decorated operand traps). `Text` modifiers:
`bold()`, `underline`/`strikethrough(_:pattern:color:)` with `Text.LineStyle`
(all five patterns, `TM-B`), `kerning`, `tracking`, `baselineOffset`, `monospaced`, and
`Font.monospaced()` (157, 158). **The same eight are view modifiers** (`TM-A`; also `italic`):
over any container they are environment writes that a `Text`, a `Button` label or any
text below reads, under the `Text`'s own value (a `Text`'s `kerning(2)` inside a
`.kerning(5)` is 2; the nearest writer wins; an own underline replaces the environment's
whole; a view-level `bold()` gives way to any weight the text, an environment `fontWeight` or
the font names). A dash pattern's segments are rects cut on the CPU from a cycle of
multiples of the line's thickness, the cycle starting at each line's own start (`TM-C`,
`TM-D`, `TM-E`; probe `text-line-patterns.swift`). `TextField`/`TextEditor` stay plain: the
view-level underline, kerning and the rest do not reach them (`TM-H`); `monospaced(_:)` does (`TM-I`). `fontDesign(_:)` is a
view modifier too: it replaces the design of every font below, a custom font's face included, and between it and `monospaced(_:)`
the nearer writer wins (274). `Text(AttributedString)` reads
`AttributeScopes.MetalUIAttributes` (SwiftUI's key names over MetalUI's types,
per-key dynamic-member subscripts) and Foundation's `link`; on Apple platforms
also `inlinePresentationIntent`. Links are styled in the accent and clickable
(`OpenURLAction`, `\.openURL`: the nearest action runs on a click, the default opens the URL through the window's platform, except a `file:` URL, which it discards as SwiftUI's does (`LI-I`); one `.link` accessibility child per run; inert under `.disabled`, 218); beside it, MetalUI-only `\.revealFile` and `Window.revealFile(_:)` show a file in the system's file viewer (`AS-Y`: selected in Finder on macOS, its folder opened on Linux and Windows; `false` for a missing or non-file URL); underlines and strikethroughs are the face's unsnapped bands (152);
only 34 named entities decode (153) — A / D. The seam is `StyledText` and three
defaultless `TextSystem` requirements (`MetalUITextSystem`) — M.

**Selecting text** (`TXS-A`..`TXS-H`, record 399; A for the API, D for the behaviour; 1125-1128).
`.textSelection(.enabled)` / `.textSelection(.disabled)` over any container, inherited by every `Text` below, the
nearest writer winning, with `TextSelectability`, `EnabledTextSelectability` and `DisabledTextSelectability` as SwiftUI
spells them. A primary press on a selectable `Text` starts a selection (and blurs a focused field), a drag extends it, a
double click takes a word, a triple click a line; ⌘C/Ctrl+C copies exactly the range (the whole string even for a `Text`
truncated by a line limit), ⌘A takes that `Text` whole, Edit > Copy and Select All enable with it; a right-click offers
`[Copy, Select All]` and a declared `.contextMenu` wins (1128). The selection ends when focus moves to an element,
another selectable `Text` is pressed, its `Text` leaves the tree or its string changes (1126); it survives a press on
empty space and the window losing key. An accessibility client reads the range, the selected text and the character
count of every selectable `Text` and cannot set them (1127); AccessKit publishes none (1125). A tree with no
`textSelection` does the work it did, an idle selectable `Text` adds one hitbox, and the geometry is built once per
press (`TXS-H`) — M for `AccessibilityTextSelection`, `AccessibilityNode.textSelection` and
`ClipboardCommands.selectAll`.

**Zoomed paths and the minimum line width** (`PZ-A`..`PZ-F`, record 450; D for the ladder, 251; M for the modifier).
A path or stroke under `scaleEffect` is rasterized on the same 2^(1/8) ladder text uses and drawn resampled by at most
4.4 %, so a zoom step inside a rung rasterizes nothing; exact at a rung scale and with no effect. `.minimumScreenLineWidth(_:)`
over any container (and `EnvironmentValues.minimumScreenLineWidth`, default 0) keeps a path's strokes at least that many
points wide on screen: a floor, not a non-scaling stroke (a wider stroke scales as in SwiftUI); a stroked built-in shape
under it takes the CPU path — M.

**Measuring text.** `@Environment(\.textMeasurer)` is a get-only `TextMeasurer`
(no public initialiser): `resolve(_:)` takes a `Text` or a `ProposalText` in the
environment of the element reading it, and `ResolvedText.measure(in:)` answers
the size layout gives that text under a proposal — a finite width wraps it, a
finite height caps its lines, an infinite axis is unbounded — through
`resolveTextStyle` and the frame's text system, with no layout, no node and no
state. The answer is the unrounded leaf answer (a laid-out frame is that rounded
to whole points), and an empty `Text` is one line of the resolved font tall where SwiftUI's is a constant 14 (295). SwiftUI spells it
`GraphicsContext.resolve(_:)` + `ResolvedText.measure(in:)` in a `Canvas`; the
environment is the carrier here because MetalUI has no `Canvas` context (296) —
M / D. Use it to place a label or a chip over a `GPUSurface` before the labels
exist as elements (rulings `GT-B`…`GT-D`, `GT-I`).

## Shapes and images — A

`Shape` (`geometry(in:)` and, since paths, shadows and transforms, SwiftUI's
`path(in:)` — both defaulted, implement either; one implementing neither
traps naming `GX-D`), `ShapeGeometry` (`.roundedRectangle`, `.ellipse`,
`.path`), `Rectangle`, `RoundedRectangle`/`RoundedCornerStyle` (`.continuous` is SwiftUI's curve, `CC-`; a continuous clip is still circular, 90),
`Circle`, `Capsule`, `Ellipse`, `ShapeView` (`.fill`, `.stroke`,
`.strokeBorder`, each also with a `FillStyle`/`StrokeStyle`),
`.background(_:in:)`; `Image` (`.resizable`, `.interpolation` — 93),
`Image.Interpolation`, `ContentMode`; **`Image(systemName:)`** with `Image.Scale`/`imageScale`, `SymbolRenderingMode` (no `.palette`)/`symbolRenderingMode`, `SymbolVariants`/`symbolVariant` (A; macOS draws SF Symbols through AppKit, Linux and Windows draw a bundled Lucide icon for a mapped name, divergences 227-231, `SYM-`); **`Icon`** with `Icon.Layer` (`.stroke(width:cap:join:)`/`.fill(_:)`, `.primary`/`.secondary`), `Icon.bundled(_:)`, `Image(icon:label:)` and `Image(decorative:)` over an `Icon` (M; vector layers of `Path`s, `MetalUIIconData`); `ImageBitmap` (M, the portable image
type). **Decoding** (`PX-B`…`PX-E`): `ImageBitmap(contentsOfFile:)`,
`ImageBitmap(data:)` and `ImageBitmap(resource:withExtension:subdirectory:bundle:)`
(M; plus `ImageBitmap(data:maxPixelSize:)` and `(contentsOfFile:maxPixelSize:)`, `PX-W`: the same decode area-averaged down so its longest side is at most `maxPixelSize`, never up, trapping below 1) decode PNG and JPEG with MetalUI's own decoder (stb_image, vendored as
`CStbImage`) on every platform — the same premultiplied sRGB bytes on macOS,
Linux and Windows, colour profiles ignored (138); other formats go through
ImageIO on macOS and are `nil` elsewhere; a corrupt or truncated file is
`nil`, never a trap. The `resource:` form decodes each resolved path once per
process, so every frame gets the same texture identity. SwiftUI's
`Image(_:bundle:)` (asset catalogs) is not offered.

**Pixel decoding and orientation** (`IB-A`…`IB-L`, record 113): `DecodedImage` (M) decodes PNG and JPEG
bytes with the same decoder to straight-alpha RGBA8 or 8-bit grey (`init?(data:format:)`,
`init?(contentsOfFile:format:)`; `width`, `height`, `bytesPerRow`, `pixels`), reports the file's EXIF
orientation (JPEG `APP1`, PNG `eXIf`; bounds-checked, damaged is `.up`) and does not apply it;
`applyingOrientation()`, `orientedSize` and `ImageBitmap(_:)` complete the path. `Image.Orientation`
(A) has SwiftUI's eight cases and raw values (plus MetalUI-only `init?(exifValue:)`, `exifValue`,
`swapsAxes`); `Image(decorative:scale:orientation:)` and `Image(_:scale:orientation:label:)` (A, no
default for `orientation`, `IB-K`) draw a bitmap turned by it through `ImageBitmap.oriented(_:)` (M;
one cached texture per orientation). A bitmap decoded from a tagged file still draws its stored
pixels (435).

**Header-only read and bounded decode** (`IH-A`…`IH-P`, record 117): `ImageInfo` (M; `init?(data:)`,
`init?(contentsOfFile:)`) reads a PNG's IHDR or a JPEG's first SOF (all thirteen dimension-bearing
markers) and the EXIF orientation without decoding a pixel: `format`, stored `width`/`height`,
`orientation`, `bitDepth`, `channelCount`, `orientedSize`. PNG and JPEG only, `nil` for anything else or a
damaged header, no size limit of its own; the file form seeks over the pixels through one 64 KiB window.
`DecodedImage.Limits` (`maxInputBytes`, `maxSide`, `maxPixels`, all optional and inclusive) with
`DecodedImage(data:format:limits:)` and `DecodedImage(contentsOfFile:format:limits:)` refuse an oversize
image from the header, before the decoder allocates; `DecodedImage` also refuses a decode whose size
disagrees with the header. Cancelling a decode is not offered (`IH-K`).

**Header-only format sniff** (`IS-A`…`IS-K`, record 130): `ImageFileFormat` (M; `png`, `jpeg`, `gif`,
`tiff`, `bmp`, `webp`, `heif`, `avif`, `unknown`; `CaseIterable`, open, switch with a `default`) and
`ImageInfo.sniffedFormat(of:)`/`sniffedFormat(ofFile:)` name what bytes **start like** from at most their
first 18 bytes, no pixel work, never a trap: a prefix one byte short of a signature, empty or garbage,
BigTIFF and OS/2 bitmaps are `.unknown`; the file form reads a regular file through the one 64 KiB window.
A sniff is not a promise: `.png`/`.jpeg` with a `nil` `ImageInfo` is a damaged picture, any other case
with `nil` an unsupported type, `.unknown` not a picture.

**Paths** (rulings `GX-B`…`GX-E`, `GX-K`): `Path` — SwiftUI's initialisers and
mutators (`move`, `addLine`, `addLines`, `addQuadCurve`, `addCurve`, both
`addArc`s, `addRect`, `addRects`, `addRoundedRect`, `addEllipse`, `addPath`,
`closeSubpath`, `contains(_:eoFill:)`, `offsetBy`, `boundingRect`, and since R3-8 `addRelativeArc`, `applying(_:)`,
`trimmedPath(from:to:)` by arc length, `strokedPath(_:)` and a `transform:` parameter on the add-methods, over
`Transform2D`, divergence 945) over
`Point`/`Bounds`; a `Shape` and a view drawing its own coordinates from its
layout origin; rasterized on the CPU in device pixels after every effect (crisp
under `scaleEffect`), drawn as an image, cached by value. `FillStyle`
(nonzero, even-odd, antialiased), `StrokeStyle` (width, `LineCap`,
`LineJoin`, miter limit, dashes). A plain-width stroke of a built-in keeps the
renderer's exact band. `clipShape` of a path (or an ellipse, an even-odd or a non-antialiased clip) paints through a masked group (`CM-A`; 224 where no mask can be built); a stroke width snaps
(97). `Shape.trim(from:to:)` (`TrimmedShape`, animatable under `withAnimation`, `PG-F`) and
`UnevenRoundedRectangle(cornerRadii:style:)`/`RectangleCornerRadii` (the SDF when its radii fit, a path past
half the shorter side, `PG-G`); SwiftUI's start points for every built-in (`PG-H`). Not offered: SVG strings,
`ContainerRelativeShape`.

**Shadows** (`GX-J`, `GX-Q`): `.shadow(color:radius:x:y:)` on both
vocabularies (a `LayoutModifier` case; on a `StyledElement` it returns `Self`),
default colour `ColorToken.shadow` (black at 0.33 in both themes; `Theme`'s
initialiser takes it as a trailing defaulted `shadow:`). Per leaf — a text draw
is one leaf, a `Box`'s background and border one, a surface its quad (104); a
triple box blur of sigma = radius (105); render only: no layout, hit region or
accessibility change. Colour, radius and offset animate. **One shadow per
container** is SwiftUI's own spelling, `compositingGroup()` (`PF-E`, both
vocabularies; a `LayoutModifier.compositingGroup` layer, on a `StyledElement`
it returns `Self`): an enclosing `.shadow` or `.blur` sees the group as one
leaf — one shadow of the union drawn below the whole group, one blur of the
composite. Alone it changes nothing; render only; **an opacity outside it composites
the group** through one offscreen pass on both renderers (`GO-A`; 205 retired; a shadow or
blur outside an opacity group is cast by, or blurs, the unfaded composite, `GF-A`; a group holding a material,
glass or GPU surface is not composited, 222). Shadow, blur, path and gradient rasters are cached
translation-free, so a whole-device-pixel move or pan reuses them (`PF-A`).
Not offered: `drawingGroup`, inner shadows.

## Colour — A / D / M

**Values (A; 1, 116–118).** `Color` is SwiftUI's value and still a view that
fills its proposal: `Color(red:green:blue:opacity:)`, `Color(.sRGB | .sRGBLinear,
red:…)`, `Color(white:opacity:)`, `Color(hue:saturation:brightness:opacity:)`
— gamma sRGB, stored as written and clamped at resolution (`CR-C`, 118);
`opacity(_:)` multiplies (on a `Color` view it is this value method, `CR-G`);
equality compares components. Statics: the thirteen hues and `gray` are the
macOS 27 light/dark values (117), `black`/`white`/`clear` fixed, `primary`/
`secondary`/`accentColor` through the theme (116). `Color.Resolved` and
`resolve(in:)` give clamped sRGB components. A literal is drawn like a token:
sRGB numbers on an sRGB layer (1, `LS-A`; Display P3 before record 200). No `.displayP3` (`LS-B`), no asset catalog, no
hierarchical style: `.foregroundStyle(.secondary)` is a factor of the parent style, `HierarchicalShapeStyle` (`HY-A`, record 213); `Color.secondary` stays the grey.

**Shape styles and the tint (A / D; 975–977).** `ShapeStyle` is SwiftUI's protocol:
`Color`, `LinearGradient`, `RadialGradient`, `Material`, `TintShapeStyle` (`.tint`)
and `AnyShapeStyle` conform; a third party writes `func f(_ s: some ShapeStyle)`
and conforms by returning an existing style from `resolve(in:)` (`SS-A`, `SS-B`).
`fill`, `stroke`, `strokeBorder`, `background(_:)`, `background(_:in:)`, `border`
and `foregroundStyle` keep their `Color`/gradient/`Material` overloads and take
`some ShapeStyle` beside them (`SS-C`). `.tint(_:)` (a `Color?` or a style; the
nearest wins, `nil` clears) tints `Color.accentColor` and every built-in control's
accent — `.borderedProminent`, `Toggle`, `Slider`, `ProgressView`, a radio
`Picker`, a `List` selection, focus rings, links — while `Color.accent` stays the
theme's token (`SS-D`). `accentColor(_:)` is the deprecated alias. A gradient
`foregroundStyle` on `Text` (or a scope above it) paints across the glyphs' ink
as one masked group per gradient (`TG-A`..`TG-E`, record 221; a material on
text, `border`, `tint` and the text of `TextField`/`TextEditor`/`drawText` still
lower to a colour, 975), and a level (`.secondary`) over a gradient parent keeps
the gradient (`HY-A`, `TG-B`). `Text.foregroundColor` stays a public `Color?`
but is computed over the style storage.

**Theme-backed and dynamic (M).** `Color(.surface)` / `Color.surface` (the
nine tokens as statics, bit-exact), `Color(_ hsla:)`, `Color(light:dark:)`
(MetalUI-only; resolves against the element's `colorScheme`, `CR-O`), and an
app palette: a `ThemeColorKey` type with a `defaultValue`, read with
`Color(Key.self)` and overridden per theme with `theme[Key.self] = …`
(`CR-N`; SwiftUI's answer is an asset catalog). The framework's one built-in key is `SegmentedThumbEdge`, the segmented `Picker`'s selected-segment edge (`SD-D`). `PaintPass.resolve(_:)` turns
any `Color` into the `Hsla` a custom `paint` draws, against the element's
scoped theme and scheme (`CR-H`).

**Everywhere a token went.** `background`, `border`, `fill`, `stroke`,
`strokeBorder`, `shadow(color:)`, `foregroundColor`/`foregroundStyle`,
`Background`, `Rectangle(width:height:color:)`, `onTap(hoverColor:)` and the
legacy `hoverBackground`/`focusBackground`/`hoverBorder`/`focusBorder` take a
`Color` on both vocabularies; each `ColorToken` overload is kept, disfavoured
(`CR-E`). Colours animate as tokens do — RGB interpolation, a theme or scheme
change re-resolves and never fades (`CR-H`). No renderer change (`CR-I`).

**Colour scheme (A / M).** `ColorScheme` (`.light`, `.dark`; `Appearance` is
its typealias) and `@Environment(\.colorScheme)`, readable while building,
stamped from the window's appearance; an appearance change rebuilds
(`CR-J`). `.environment(\.colorScheme, …)` changes a subtree and selects the
window's matching theme variant (`CR-S`). `.preferredColorScheme(_:)` (A) is
window-wide with SwiftUI's reduction and sets the platform window's appearance
— AppKit's `NSWindow.appearance`; SDL's decorations stay with the system
(`CR-L`, `CR-M`). `Window.colorScheme`, `preferredColorScheme`, `lightTheme`,
`darkTheme` and `App`'s three defaults (M): the window's theme is the variant
for its scheme (`CR-K`). At the seam, `PlatformWindow.setPreferredColorScheme(_:)`,
defaultless.

## Render effects — A / D

`.rotationEffect(_:anchor:)`, `.scaleEffect(_:anchor:)` (a `Double` or a
`SizeD`), `.scaleEffect(x:y:anchor:)`, `.offset(x:y:)`, `.offset(_:)` and
`Angle` (paths, shadows and transforms, rulings `GX-G`…`GX-I`, `GX-P`): render
only — the layout is unchanged, hit testing follows the drawn shape and the
accessibility frame is the transformed frame's bounding box (107 at angles off
a right angle). On the proposal vocabulary each is one `LayoutModifier` layer
(`.rotationEffect`, `.scaleEffect`, `.offset` cases); on a `StyledElement`
each returns `Self` and wraps the whole element whatever the written order
(108). A clip between two nested rotations clips to the clip (a masked group,
`TZ-B`; 109 retired); a
handler written outside a padding over an effect hits its own axis-aligned
frame (41). Angle, factors, anchor and offset animate. Text under a uniform
scale is re-rasterized at the scale it is drawn at (`TZ-A`); under a rotation, skew,
non-uniform scale or projection it is resampled (106), as are images; paths and shadows
are re-rasterized. Not offered: `transformEffect`, `projectionEffect`,
`rotation3DEffect`.

## Input, gestures, focus — A / M

`Gesture`, `TapGesture`, `LongPressGesture`, `DragGesture`,
`.exclusively(before:)`, `.simultaneously(with:)`, `.gesture`,
`.simultaneousGesture`, `.highPriorityGesture`, `.onTapGesture`,
`.onLongPressGesture` (A); `KeyEquivalent`, `KeyboardShortcut` (A) — their default
modifier is `EventModifiers.primary` (M, `SG-B`: `.command` on Apple, `.control`
elsewhere; SwiftUI's default, `.command`, is the same value on macOS, and SwiftUI has
no `.primary`, probe `swiftui-shortcut-modifiers.swift`);
`Button.keyboardShortcut(_:modifiers:repeats:)` and `(_:repeats:)` (M, `KF-AV`): with `repeats: false` a held key runs the
button or command item once; the default runs once per key repeat, as SwiftUI's does.
`KeyboardShortcut.displayText` and `displayText(for: KeyboardShortcut.Platform)` (M, `KF-AG`: `⇧⌘P` on
macOS, `Ctrl+Shift+P` elsewhere, named keys as glyphs or names, one formatter shared with the drawn menu;
`Platform` is `.macOS`/`.linux`/`.windows` with `current` and `primaryModifiers`; modifiers show as stored);
`KeyboardShortcut` is `Hashable` (A, `KF-AI`; `"P" != "p"`) and has `conflicts(with:)`,
`KeyboardShortcut.systemReserved(on:)`, `ClaimedShortcut` (`title`, `shortcut`, `source`, `identifier`,
`isConditional`, `condition`), and `App.standardMenuShortcuts()` / `App.commandShortcuts()` (M, `KF-AI`: which keys
the desktop, the standard menu items and the app's `commands` already take; methods, since each evaluates the
`commands` content once, and recursive when called from inside it);
`ShortcutRecorder(_:onRecord:onClear:onCancel:)` (M, `KF-AK`: a field that records the next key chord as a
`KeyboardShortcut` in one form on every platform, the unshifted base key lower-cased plus the modifiers held;
recording is having focus; bare Escape cancels, bare ⌫/⌦ clears, ⌘Q records instead of quitting; `Equatable`, so
`.equatable()` replays it);
`CodeView.builtInKeyBindings(platform:)` (M, `KF-AJ`: the keys a code view takes, as `[ClaimedShortcut]` read from its
key table, with conditions for Escape, find next/previous and the editing keys);
`KeyEquivalent.f1`...`.f20` (M, `KF-AH`: AppKit's `U+F704`...`U+F717`; SwiftUI has no spelling; no Fn modifier);
`@FocusState`/`.focused` (A);
`.restoresFocusOnDismiss(_:)` on every element group (M, `KF-AM`: a transparent `RestoresFocusScope` that gives focus back to the element focused when it entered the scope, when the focused element inside is dropped with the scope; a presented popover is one, `MN-AS`). The keymap — `Keymap`, `KeyBinding`,
`Keystroke`, `KeyContext`, `ContextPredicate`, `Action` — is gpui's (M).

**The clipboard beyond text** (`CB-`, record 115;
[`superpowers/2026-10-14-clipboard-types-decisions.md`](superpowers/2026-10-14-clipboard-types-decisions.md)).
`.copyable(_:)`, `.cuttable(for:action:)` and `.pasteDestination(for:action:validator:)` on every `StyledElement`
and, once, on proposal content (A: SwiftUI's signatures, probe `swiftui-clipboard-types.swift` arm S) over MetalUI's
`Transferable`: the primary-modifier C, X and V and the Edit menu reach the handler of the focused element or its
nearest ancestor, after the keymap, `onKeyPress` and a focused field's own keys (D, 455: enablement by
presence). A copy writes **every** item it is given, one clipboard item each, one representation per exported type, most preferred first, so a type lists
`.utf8PlainText` after its own for a text fallback; a paste imports every item it can, walking the destination's imported
types in order, runs the validator over the array and calls the action once (`CP-C`; divergences 456, 715: SDL carries the
extra items in a private pack mime and another application sees the first only, 716: the encoding is deferred to the read on
AppKit and happens at the copy on SDL).
`Window.clipboard` (M) is the same from code: `write(_:)` (an array writes every item, encoded now), `read(_:)` (the first item),
`readAll(_:)`, `itemCount`, `contentTypes`, `hasContent(of:)`.
`ClipboardRepresentation` and `ClipboardCommands` are the platform seam's (M). On SDL a custom identifier is the mime
type `application/x-<identifier>` with each byte outside `[a-z0-9.+-]` percent-encoded (`ClipboardMime`, `CB-D`).
`PasteButton(payloadType:onPaste:)` (A) and `PasteButton(supportedContentTypes:payloadAction:)` (D: `DropItem` stands for `NSItemProvider`)
are a control composed over `Button` (`CP-B`, divergence 717): enabled while some clipboard item offers a type the payload imports,
redrawn by the platform's change handler only while a button is on screen (`CP-G`), a click delivers every importable item
once; no label (SwiftUI's takes none, probe `-DNEG2`). `EnvironmentValues.clipboard` (M, `CB-S`) is the same `Clipboard` from inside a view: `@Environment(\.clipboard) var clipboard`, then
`clipboard.write("text")` in an action. SwiftUI has no such macOS API (probe `-DNEG1`, `CP-A`); it is read-only, holds the window weakly and is a
no-op clipboard outside a window; write it from input, never a phase. The seam gains `ClipboardItem`, `ClipboardPayload`,
`ClipboardBytes` and four defaultless `PlatformWindow` requirements (`CP-E`, M).

**Input for viewports and canvases** (`CI-`, record §81;
[`superpowers/2026-10-08-input-apis-decisions.md`](superpowers/2026-10-08-input-apis-decisions.md)).
SwiftUI's spellings, probe-backed (`probes/swiftui-input-apis.swift`):
`SpatialTapGesture` (`.location`, the release that ends the tap) and
`.onTapGesture(count:coordinateSpace:perform:)` (A); `MagnifyGesture`
(`.magnification`, `.startLocation`, `.startAnchor`) and `RotateGesture`
(`.rotation`, clockwise-positive) in their own pinch arena from the one
ranking (A; SDL has a pinch on macOS, Wayland and X11, and no rotate);
`CoordinateSpace` `.local` (the default) and `.global` — the window's content
space (D 139); `PointerStyle` and `.pointerStyle(_:)` (macOS 15's spelling:
`.default`, the I-beams, `.rectSelection` — the crosshair — the grab hands,
`.link`, the zooms, the resizes; innermost wins, sent to the platform only on a
change; a paint-only view does not cover it, D 141). `PointerStyle.columnResize(directions:)` and `rowResize(directions:)` (A: `HorizontalDirection.Set` / `VerticalDirection.Set`, one
direction a one-way arrow, none the arrow; on SDL the nearest edge cursor) and `.pointerVisibility(_:)` (A: `.hidden` hides the
pointer over the view, `.automatic` defers to an outer one, independent of the style; a transparent cursor on AppKit,
`SDL_HideCursor` on SDL; `PH-`). Hover effects are not on macOS (`PH-A`). `PointerStyle.shape(_:eoFill:size:hotSpot:fill:outline:)`
(M, D 735: SwiftUI has `shape(_:eoFill:size:)` on visionOS only) draws a `Shape` as a cursor, black with a 1-point
white outline, rasterized at the display scale and sent as an image cursor (`BG-K`...`BG-M`). MetalUI-only by ruling,
where SwiftUI has nothing: `.onScrollWheel { (event: ScrollEvent) -> Bool }`
(deltas precise or lines, phase, momentum phase, modifiers, `location` local;
offered innermost first before each enclosing `ScrollView`, `true` claims),
`DragGesture(minimumDistance:coordinateSpace:button:)` with `MouseButton`
(`.secondary`, `.middle`, `.other(n)` drag in their own arena; a secondary drag
defers the context menu to the release), `DragGesture.Value.modifiers` (D 140),
and the located `.contextMenu { (location: Point<Pixels>?) in … }` (M). At the
seam (M): `InputEvent.rightMouseDragged`/`.otherMouseDown`/`.otherMouseDragged`/
`.otherMouseUp`/`.magnify`/`.rotate`, `MagnifyEvent`, `RotateEvent`,
`InputPhase`, `ScrollEvent.phase`/`.momentumPhase`/`.isPrecise`/`.location` (on SDL `isPrecise` and the phases are synthesized from delta granularity, `SDLPlatform.Options.scrollPrecision`, M, D 845, 846),
`PlatformPointerStyle`, and the defaultless `PlatformWindow.setPointerStyle(_:)`.
The canvas demo: `METALUI_CANVAS_DEMO=1`.

**Image cursors** (`IC-`, record §116;
[`superpowers/2026-10-14-cursors-headless-decisions.md`](superpowers/2026-10-14-cursors-headless-decisions.md);
probe `probes/swiftui-image-cursor.swift`). `PointerStyle.image(_ image: Image, hotSpot: UnitPoint)`,
SwiftUI's macOS 15 spelling (A): the cursor is the `Image`'s bitmap at `pixels / scale` points
(`resizable()` and `interpolation` are ignored), the hot spot a fraction of that size from the top-left,
clamped to the image (D 465). It is cached per bitmap identity — a bitmap rebuilt into an `Image` every
frame is one cursor — on AppKit (an `NSCursor`, sixteen per window) and on SDL (`SDL_CreateColorCursor`,
straight alpha, eight per platform, a 2x bitmap added as an alternate image). SDL has no hand or zoom
cursor, so an app that wants one supplies the bitmap (`IC-H`; `guides/input.md`). `shape(_:eoFill:size:)`
is carried (`IC-G`). At the seam (M): `PlatformPointerStyle.image` and `PlatformCursorImage`
(`texture`, `scale`, `hotSpotX`/`hotSpotY`, `pixelWidth`/`pixelHeight`, `pointWidth`/`pointHeight`).

**Gesture composition** (`GE-`, record 178;
[`superpowers/2026-10-31-gesture-composition-decisions.md`](superpowers/2026-10-31-gesture-composition-decisions.md);
probe `probes/swiftui-gesture-composition.swift`; class A, one D, 925). `Gesture.sequenced(before:)` returns
`SequenceGesture<First, Second>` (`Value`: `.first(_)` / `.second(_, _?)`); a custom gesture is a struct with
`var body: some Gesture` (`Gesture.Body`, `body`, `Never: Gesture`); `onChanged(_:)`, `onEnded(_:)` and
`updating(_:body:)` work on every gesture, composites and custom ones included (`_ChangedGesture`, `_EndedGesture`,
`GestureStateGesture`). `DragGesture.Value` gains `time` (a `Date`), `velocity`, `predictedEndLocation` and
`predictedEndTranslation` (A), fed by `MouseEvent.timestamp` (M). Not built: `GestureMask`/`including:` (`GE-H`).

**`@GestureState`** (`GS-`, record §135;
[`superpowers/2026-10-21-gesture-state-decisions.md`](superpowers/2026-10-21-gesture-state-decisions.md);
probe `probes/swiftui-gesture-state.swift`; class A, one D, 645). `GestureState<Value>` (property wrapper, `@MainActor`):
`init(wrappedValue:)`, `init(initialValue:)`, each with `resetTransaction:` or `reset:`, and `init(resetTransaction:)`/
`init(reset:)` where `Value: ExpressibleByNilLiteral`; `wrappedValue` is get-only and `projectedValue` is the state itself.
`updating(_:body:)` (`(Value, inout State, inout Transaction) -> Void`) is on `DragGesture`, `LongPressGesture`,
`MagnifyGesture`, `RotateGesture`, and on `TapGesture`/`SpatialTapGesture` where it compiles and never runs (as
SwiftUI's), and returns the receiver's own type so it chains with `onChanged`/`onEnded`. The state is an ordinary
`$state<n>` slot (no eighth reserved name) written from the gesture arena under `StateDispatch`, and **resets to its
initial value when the gesture ends, fails or is cancelled** (every `onCancelled` path), before `onEnded`, with the reset
transaction animating the return. Two simultaneously composed gestures writing one state in one event resolve in
declaration order (D 645). Not built: `updating` on a composed gesture, the `GestureStateGesture` type
(`GS-B`, `GS-N`); the closures are `@MainActor`, as every gesture callback is (SwiftUI's are not).

**Input follow-ups** (`IF-`, record §93;
[`superpowers/2026-10-10-input-followups-decisions.md`](superpowers/2026-10-10-input-followups-decisions.md);
probe `probes/swiftui-input-followups.swift`). MetalUI-only by ruling, where SwiftUI's
values and callbacks have nothing (D 235, 236): `SpatialTapGesture.Value.modifiers` (the
last press's keys), `SpatialTapGesture.Value.clickCount` (its platform click count) and `DragGesture.Value.clickCount` (the press's, 1 by default);
`onCancelled(_:)` on `DragGesture`, `MagnifyGesture` and `RotateGesture`, run once for a
leaf that had reported when its arena is dropped (SwiftUI resets `@GestureState` and calls
no `onEnded`; MetalUI resets it too, `GS-C`).
`.onModifierKeysChanged(mask:initial:_:)` (M; SwiftUI's macOS 15 spelling, a transparent
scope whose action runs after the build) reports the held keys with a still pointer; a window
that loses key reports them released. A scroll's events, momentum included, go to the
element under its `.began`, and a scroll whose end never arrives (the window resigned key,
or closed) gets a synthesized `.cancelled`.

**Continuing press cancel** (`GC-`, record §100; no new API, no divergence). A leaf that
reported owes `onCancelled` whatever ends it: a primary press on the element whose press is
still down (a release the app never saw) cancels a reported `DragGesture` and starts a fresh
arena, instead of dropping the drag silently. A real double-click is unchanged.

**Window drag** (`WD-`, record §97;
[`superpowers/2026-10-12-window-drag-decisions.md`](superpowers/2026-10-12-window-drag-decisions.md);
probe `probes/swiftui-window-drag.swift`). `WindowDragGesture` (A; SwiftUI's macOS 15 spelling,
`Value` and `init()`, offered on every platform) attached with `.gesture`/`.highPriorityGesture`/
`.simultaneousGesture` makes its element an opaque pointer target that, after a 5-point move,
asks the platform to move the window and ends, cutting the other members of the press (D 275;
`onCancelled` runs for one that had reported). It wins over gestures on a sibling beneath it
(MetalCreator's full-window viewport under a hidden-title-bar handle) and loses to a `DragGesture`
ahead of it. AppKit only moves the window (D 276); `.opacity(0)` does not disable it (D 277). Not
built: `Scene.windowBackgroundDragBehavior`, `.windowDragArea()`, a double-click zoom. At the seam
(M): the defaultless `PlatformWindow.performWindowDrag() -> Bool`; `MetalUITesting` gains
`HeadlessPlatformWindow.windowDrags`, `Options.performsWindowDrag` and `TestWindow.windowDrags`.
Human checks: group WD, unrun.

**SDL GPU for apps** (`GA-`, items S5 and S6, record §114;
[`superpowers/2026-10-14-sdl-gpu-compute-decisions.md`](superpowers/2026-10-14-sdl-gpu-compute-decisions.md)). All class M,
in `Backends/SDL` behind the `SDL` trait, outside the public census (`GA-L`); SwiftUI has no GPU API. The product
`MetalUISDLGPU` is a thin typed layer over SDL_GPU: `SDLGPUDevice` (`make(debug:preferring:)`, `init(borrowing:)`; `adapterName`, `driverName`, `driverVersion`, `driverInfo`, `isSoftwareRasterizer` and `limits`, guaranteed floors not real limits, `DL-`, record §150),
`SDLGPUBuffer`, `SDLGPUTransferBuffer`, `SDLGPUTexture` (MSAA, depth, mips), `SDLGPUSampler`, `SDLGPUComputePipeline`,
`SDLGPUGraphicsPipeline`, `SDLGPUCommandBuffer` with `SDLGPUComputePass` and `SDLGPURenderPass`, `SDLGPUFence`
(`await fence.wait()` off the main actor), `SDLGPUShaderLibrary`; `SDLGPUDrawContext.view` records into the frame's own
command buffer. Every wrapper has `.raw` and the product re-exports `CSDL`. Shipping an app's own shaders is
`docs/packaging.md` section 4a; the guide is [`guides/drawing-and-gpu.md`](guides/drawing-and-gpu.md). Human checks:
group GA, unrun.

**Run-time compile without SDL** (`HX-`, item XP-G27, record 160). Class M, product `MetalUIShaderRuntime` (a root `Sources/` target, so in the census): `RuntimeShaderCompiler`
(`shared(libraryPath:)`, `isAvailable`, `compileCompute(hlsl:entryPoint:defines:includeDirectory:target:)`, `selfTest(target:)`), `RuntimeShaderTarget`, `RuntimeShaderDefine`,
`ComputeShaderReflection`, `CompiledComputeShader`, `RuntimeShaderSelfTestReport`, `RuntimeShaderCompileError`: the loader `SDLGPUShaderCompiler` uses, available in the macOS default
build with no SDL3 linked (`docs/packaging.md` 4b; one load per process shared by both APIs). `MetalUI` does not depend on it.

**SDL GPU gaps** (`GB-`, item S11, record §137; class M, `Backends/SDL`, outside the census). Graphics, rulings `GB-B`
to `GB-E`: `SDLGPURenderPass.setViewport(x:y:width:height:minDepth:maxDepth:)` and `setScissor(x:y:width:height:)`
(`@discardableResult -> Bool`, top-left target pixels, a bad size answers `false`, the scissor clamps to the target),
`SDLGPUGraphicsPipelineDescription.writesColor` (a depth-only prepass), `SDLGPUTextureFormat.r32Float`, and
`SDLGPUSamplerDescription.maxAnisotropy` with `effectiveMaxAnisotropy` and `SDLGPUSampler.configuration`.
Readback and failure reasons, rulings `GB-F`, `GB-G`, `GB-L`: `SDLGPUFence.waitBlocking()` (blocks the calling thread on the
lock the waiter thread signals, never releases the fence) and `SDLGPUDevice.downloadSynchronously(_:region:)` with
`SDLGPUTextureRegion` (legal on the main actor outside a draw, a debug trap inside one, a precondition on the device's own
worker threads); `SDLGPUDevice.compileGraphicsPipeline(_:)` and `compileComputePipeline(_:)` throw an `SDLGPUError` naming the
stage, and `lastPipelineFailure` records what the unchanged optional `make…Pipeline` verbs refused.
Synchronous render batch, rulings `SY-A`…`SY-H` (record §143): `SDLGPUDevice.submitBatchSynchronously(_:) throws -> SDLGPUFence` records and
submits on the submit worker like `submitBatch` and returns once the buffer is submitted, the fence normally unsignalled; `waitBlocking()` or
`downloadSynchronously` then waits (`GB-F`'s rules).

**Run-time compute shaders** (`RC-`, item XP-G25, record §151; class M, outside the census, additive). `SDLGPUShaderCompiler.shared(libraryPath:)`
loads libSDL3_shadercross at run time (never linked; an absent library throws `SDLGPUShaderCompileError.compilerUnavailable` listing every path tried;
lookup order explicit path, `METALUI_SHADERCROSS_LIB`, beside the executable, `<exe>/lib` (`SX-B`, record §152), the loader path); `compileCompute(...)` turns HLSL, an entry point and
`SDLGPUShaderDefine`s into the device driver's format (`SDLGPUShaderTarget(driver:)`: SPIR-V, MSL, DXIL) with the compute reflection, throwing DXC's own
diagnostic text on failure; `selfTest(for:)` (`async throws`) is the call for an app's `--self-test`. `SDLGPUShaderBlob.init(name:stage:bytes:format:...)`
with `SDLGPUShaderBlob.Format` builds a validated blob from bytes (a cached compile), and the device's `compileComputePipeline(_:)`/`makeComputePipeline(_:)`
take it like a directory blob. Compute only; compile off the main actor (a 1000-line kernel is about half a second); the app owns any cache.
Packaging and licences: `docs/packaging.md` §4a, `THIRD-PARTY-NOTICES.md`.

**Build-time app shaders** (`BS-`, item S12, record §138; class M, outside the census). The root package exports the
executable `MetalUICompileShaders` and the command plugin `CompileShaders` (`swift package --allow-writing-to-package-directory
compile-shaders`), both over the portable `MetalUIShaderCompile`; they compile `*.vert|frag|comp.hlsl` through a shadercross found
by flag, `METALUI_SHADERCROSS` or `PATH` into `.spv/.msl/.dxil/.json` blobs, replacing `compile-app-shaders.py`.
`SDLGPUShaderLibrary(directory:)` also opens a marker-free build product, and `init(directory:verifyingSources:)` checks
`SOURCE.sha256` only when present. The recipe and the shadercross pin are `docs/packaging.md` section 4a. Human checks: group BS, unrun.

**Window chrome on SDL** (`CW-`, item S1, record §112;
[`superpowers/2026-10-13-sdl-chrome-decisions.md`](superpowers/2026-10-13-sdl-chrome-decisions.md);
probe `probes/swiftui-window-chrome.swift`). All class M: SwiftUI has no window-control API. On SDL
`.hiddenTitleBar` makes the window borderless (`CW-B`); `Window.drawsWindowControls` (default `true`) draws a
close, minimise and zoom cluster where the platform has no native buttons and zeroes the cluster inset when off
(`CW-C`, `CW-D`); `Window.minimize()`, `Window.toggleZoom()` and `Window.isZoomed` are the verbs an app-drawn
control calls (close is `performClose()`, through the `AS-B` veto). The band and each `WindowDragGesture` handle
become platform drag regions carved around everything that needs the pointer (`CW-E`, D 425, D 426), and a
borderless window resizes from a 6-point edge (`CW-G`). At the seam: four defaultless `PlatformWindow`
requirements (`setWindowDragRegions(_:) -> Bool`, `performWindowAction(_:) -> Bool`, `hasNativeWindowControls`,
`isZoomed`), `PlatformWindowAction` and the portable `ChromeHitSnapshot`/`ChromeHit` in `MetalUIPlatform`;
`MetalUITesting` gains `Options.sdlChrome`, `usesWindowDragRegions`, `hasNativeWindowControls`, `isZoomed`,
`hiddenTitleBarInsets`, `TestWindow.windowDragRegions` and `.windowActions`. Human checks: group CW, unrun.

**Background window drag** (`BG-G`...`BG-J`, record §144;
[`superpowers/2026-10-22-presentation-extras-decisions.md`](superpowers/2026-10-22-presentation-extras-decisions.md);
probe `probes/swiftui-presentation-extras.swift`, the `D` arms). `WindowInteractionBehavior` (A; `.automatic`,
`.enabled`, `.disabled`, SwiftUI's macOS 15 spelling) and `Window.backgroundDragBehavior` (default `.automatic`;
M, divergence 736: SwiftUI's `windowBackgroundDragBehavior(_:)` is a `Scene` modifier and MetalUI has no `Scene`).
Only `.enabled` drags: a single primary press no element claims asks AppKit for the title bar's drag (never
`isMovableByWindowBackground`, a double click does nothing), and on SDL the content rect carved by every control
becomes a hit-test region, dropped whole past the 64-rect cap and while a popover, alert or menu is up or the
window is zoomed (D 737: hover, wheel and pointer-style events in it are lost). A control, a text field, a
scroller or a `WindowDragGesture` handle never drags from the background; the title band is unchanged.
Human checks `BG2`, `BG4`.

**Key and focus scoping** (`KF-`, record §88;
[`superpowers/2026-10-08-key-focus-decisions.md`](superpowers/2026-10-08-key-focus-decisions.md);
probe `probes/swiftui-key-focus.swift`). SwiftUI's `onKeyPress` family — `(_
key:action:)`, `(_:phases:action:)`, `(keys:phases:action:)`,
`(characters:phases:action:)`, `(phases:action:)` — with `KeyPress`
(`.key`, `.characters`, `.modifiers`, `.phase`; made by MetalUI only),
`KeyPress.Phases`, `KeyPress.Result` (A), on a `StyledElement` (returning
`Self`) and on proposal content (returning `KeyboardModifier<Self>`, M). Keys
need focus and walk the chain **outermost first**, after the window's
`Keymap` and before a focused field's editing keys, `onKey`, a `Button`'s
shortcut and Tab; `.handled` stops the walk; a keystroke an app command binds
runs the command and never reaches `onKeyPress` (`KF-B`, `KF-C`, `KF-X`). A
typed character on a focused field is offered as `.down` (D 187); a native-only
menu item's ⌘-key is offered too (D 188). `focusable(_:)` (replacing
`focusable()`, which still resolves) and `focusable(_:interactions:)` with
`FocusInteractions` (A): `.edit` and `.automatic` (what a plain `.focusable()` records) focus on a
primary press (SwiftUI's FC3 and FC1), `.activate` does not (FC2); the first `.focusable()` is focused when the
window first draws, never a `TextField` or a `List`'s rows (D 186, narrowed); a removed focused
`.focusable()` leaves nothing focused (D 217). **MetalUI-only**: `.hoverKeyRegion(_:)` — with nothing
focused, keys (and the `Keymap`'s contexts) go to the key region under the
pointer; a press in it clears a field's focus (`KF-D`, `KF-E`); a press
elsewhere never resigns focus (`KF-G`, SwiftUI's answer). **MetalUI-only**: `.resignsFocusOnPress(_:)` (on an element and on proposal
content, where it joins the one `KeyboardModifier` layer) — an opt-in container
modifier: a primary press inside it resigns a focused field **without** routing
keys by hover (a text field or `.focusable(interactions: .edit)` inside takes
focus directly, no `nil` between; a secondary press never resigns; SwiftUI has
no equivalent, `RF-A`). Put it on an app root so a press on inert chrome ends
in-place editing. On proposal content
— a `MetalView`, a `GPUSurface` — the keyboard modifiers (`onKeyPress`,
`focusable`, `keyContext`, `focused`, `hoverKeyRegion`) wrap once in a
**`KeyboardModifier`** and every later one joins that layer, so focus, the
binding, the context and the handlers sit on one id: `MetalView { … }
.focusable(interactions: .edit).keyContext("Viewport").onKeyPress("f") { … }`
(`KF-H`); on one layer `onKeyPress` and `.focusable()` are order-free (D 185).
**A `TextEditor`'s commit key**: `.onKeyPress(keys: [.return]) { press in
press.modifiers.contains(commitModifier) ? commit() : .ignored }`, where
`commitModifier` is `.command` on macOS and `.control` on Linux and Windows
(an app's own `#if os(macOS)`; MetalUI exposes no constant) — ⌘↩ (⌃↩ off
macOS) is not one of a `TextEditor`'s editing keys, so a declined one reaches
the window; plain Return still breaks the line (`KF-Z` item 2). The demo:
`METALUI_KEY_FOCUS_DEMO=1`.

**Key capture** (`TRM-U`..`TRM-Y`, record 338, M; Alloy's terminal gap 3).
`keyCapture(except: [KeyboardShortcut] = [], optionAsMeta: Bool = false)` joins the keyboard
layer of the `onKeyPress` handlers it is written with, on every conformer family `onKeyPress`
joins (`StyledElement`, `KeyboardModifier`, a proposal chain, any `ElementGroup`). While the
focus chain holds that layer its handlers hear every key **first**: before the keymap, the
command decline, a field's keys, `onKey`, the clipboard, `Button` and `CommandMenu` shortcuts,
F10, Tab and, on AppKit, the main menu. `.handled` ends the event; `.ignored` sends it through
the unchanged pipeline (the handler is offered it once). A key matching `except` (`.primary`
per platform) and any key while marked text composes skip capture. `optionAsMeta: true` hints
the platform (`PlatformWindow.setRawOptionKeys`, a defaulted no-op) to bypass dead keys for
both Option keys while the layer is focused. `PlatformWindow.setRawKeypadKeys` (also a defaulted no-op) is the
same kind of hint for the numeric keypad, driven by a terminal's DECKPAM. It does not make the element focusable.

**Text selection** (`SL-`, record §96;
[`superpowers/2026-10-12-text-selection-decisions.md`](superpowers/2026-10-12-text-selection-decisions.md);
probe `probes/swiftui-text-selection.swift`). `TextSelection` (A, macOS 15: `indices`, `isInsertion`,
`init(range:)`, `init(insertionPoint:)`, `init(ranges:)`) and `TextField(_:text:selection:)` /
`TextEditor(_:text:selection:)` over `Binding<TextSelection?>` (A), plus the controlled spellings with
`selection:` and `onSelectionChange:` (M). The field writes the binding after each input that moved the
selection and applies a value it did not write on the next frame; nil is never an instruction.
Divergences 265 (a field focused from code keeps its caret) and 266 (nothing is written at focus or
resign). The demo: `METALUI_SELECTION_DEMO=1`.

**Overlays and coordinates** (`OV-`, record §92;
[`superpowers/2026-10-10-overlays-coords-decisions.md`](superpowers/2026-10-10-overlays-coords-decisions.md);
probe `probes/swiftui-overlays-coords.swift`). **Coordinates** (A): `CoordinateSpace` gains
`.named(AnyHashable)` and `NamedCoordinateSpace.named(_:)` (SwiftUI's, `@unchecked Sendable`,
`OV-L`); `.coordinateSpace(_:)` on both vocabularies is a transparent scope (no node, no identity
level) whose content resolves `.named` against the **nearest ancestor so named**, moving with
scrolls and effects, a rotated space reporting the unrotated frame, a name nobody declares
reading `.global` (`OV-E`, `OV-M`); `GeometryProxy.frame(in:)`, `DragGesture(coordinateSpace:)`,
`SpatialTapGesture(coordinateSpace:)` and `onTapGesture(coordinateSpace:)` accept it, and
`onContinuousHover(coordinateSpace:perform:)` (default `.local`) reports in it (`OV-F`, `OV-H`).
**Suggestion overlay** (M, `SOC-A`..`SOC-D`, record 234): `.suggestionOverlay(isPresented:edge:alignment:spacing:content:)`
on both vocabularies shows `content` `spacing` (4) off this element's frame on `edge`'s side
(`VerticalEdge`, default `.top`), its `alignment` edge flush with the element's, flipped or capped
where it would leave the window and clamped horizontally. It takes **no focus and no key** and is
**never dismissed by input** (the app writes `isPresented`; route ↑ ↓ Return Tab Esc with
`.onKeyPress` on the field); a press on it keeps the focused field focused and never reaches what
lies beneath, rows and a `ScrollView` work, and its nodes are ordinary siblings, not a popover.
**Tab strip** (M, `TBS-A`..`TBS-J`, `TBS-M`..`TBS-O`, records 238, 246, 294, 299 and 323; `.tabContextMenu { id in ... }` gives each tab a context menu built from its id (a secondary press selects nothing); `.selectedTabShape(_:)` draws the selected tab as a `.capsule` or `.roundedRectangle(radius:)` pill, `.rectangle` by default; `.stripBackground(_:)` and `.selectedTabFill(_:)` take a `TabStripPaint`, `.automatic` (today's `.surfaceSecondary` bar and `.background` tab), `.clear` (the bar draws no rectangle, for a glass bar behind it), `.color(_:)` or `.material(_:)`): `TabStrip(selection:tabs:)` over `TabStripItem(id:title:icon:isDirty:isClosable:accent:accessibilityIdentifier:closeAccessibilityIdentifier:)`
(the last two, `TBS-J`, are the identifiers of the tab button and its close button; `nil` sets none and none is derived from `id`),
an editor's closable tab bar. A click on a tab writes `selection`; the × (on a hovered or selected tab) and a middle click call
`.onCloseTab { id in }` and select nothing (the app removes the tab); a drag of more than 4 points calls
`.onMoveTab { from, to in }` once at the release, `to` being the index after `insert(remove(at: from), at: to)`. A dirty tab shows a
dot where the × goes until hovered; `accent` draws a short bar in that colour. Tabs are 96...220 wide (the title truncates) and the
strip scrolls sideways past the bar, scrolling the selected tab into view whenever `selection` changes. **No key is bound** (⌃Tab,
⌘1-9 are the app's, writing `selection`). `Equatable` over its data (`.equatable()` replays; closures are not compared).
Accessibility: a "Tabs" group of buttons titled with the file (selected, valued "edited" when dirty) and "Close <title>" buttons.
**Image types** (M, `SOC-E`..`SOC-H`): `ContentType.image`/`.png`/`.tiff`/`.jpeg`,
`Clipboard.readData(of:)` (by type or parent, no format conversion) and `ImageData`
(`dropDestination(for: ImageData.self)`, `Clipboard.read(ImageData.self)`; told the format that
arrived); a dropped image file is a `URL`.
**MetalUI-only**: `EnvironmentValues.windowSize` — the window's content size, drawn chrome
included, read-only (`OV-G`, `OV-O`; SwiftUI has none). **Presentation**: `.popover` takes
SwiftUI's `attachmentAnchor: PopoverAttachmentAnchor` (`.rect(.bounds)` default, `.rect(.rect(r))`,
`.point(_:)`; a zero-size rect at the unit point, the popover centred across `arrowEdge`, D 225,
`OV-B`); **`anchoredOverlay(isPresented:at:in:anchor:content:)`** and `(item:…)` on both
vocabularies (M, `OV-A`) put the content's `anchor` corner (default top-leading) at a point in
`.local`, `.global` or a named space — **no panel, border, shadow or padding**, flipped per axis
when it would leave the window then clamped, replaced on a window resize, and dismissed by an
outside press of **any** button (the press still lands on what is beneath, a context menu
included; a press on the declarer dismisses and reaches the declarer) and by Escape; a press or
wheel on the overlay never reaches beneath, keys still reach a field inside it. The point
resolves at layout, so a `.local`/`.named` overlay waits one frame for its declarer's space
(`OV-K`, `OV-S`). `presentationBackground(_:)` is built for the popover panel (record §144, `BG-A`...`BG-F`; below), and
inside a popover's content `presentationCornerRadius(_:)` (D, default 10; SwiftUI ignores it on macOS) and
`popoverContentPadding(_:)` (M, default 12; SwiftUI adds none) shape its panel (record 532, `MN-AZ`); the content is not
clipped to the panel's corners. The demo:
`METALUI_OVERLAYS_DEMO=1`.

## Drag and drop — A / D

`Transferable` and `ContentType` — MetalUI's own synchronous, `Data`-based
protocol with SwiftUI's call-site spellings; `String`, `URL` and `Data`
conform (A; the conformer spelling `transferRepresentation` is not offered,
`DN-B`, `DN-S`). `.draggable(_:)`, `.draggable(_:preview:)` and
`.dropDestination(for:action:isTargeted:)` on both vocabularies (A): a drag
begins on the first pointer move from a press, outranks a tap, long press or
click and yields to a `DragGesture` that outranks it; the destination is the
topmost one by the one hit ranking; the preview is the source's own
primitives replayed above everything at 70% opacity; Escape cancels (`DN-D`…
`DN-J`). A disabled source or destination does nothing (100); a drag leaving
the window becomes an `NSDraggingSession` on AppKit and stops at the edge on
SDL (101); external drops arrive from Finder and other apps through
`NSDraggingDestination` on AppKit and SDL's drop events, where the types are
unknown until the drop (102). At the seam: `InputEvent.drop` (`DropEvent`,
`DropItem`, `PasteboardType`) and `PlatformWindow.beginExternalDrag`
(`DragRepresentation`), defaultless (`DN-C`). Accessibility publishes
nothing for either, as SwiftUI's does not (`DN-N`). `.onDrag`, the closure
`.onDrop(of:isTargeted:perform:)` and the `DropSession` family are not offered
(`DN-A`).

`DropDelegate`, `DropProposal`, `DropOperation` (`cancel`, `forbidden`, `copy`,
`move`) and `.onDrop(of:delegate:)` on both vocabularies (A; `DropInfo` and the
`onDrop` overloads D, 1055-1056, `DE-A`…`DE-J`): only `performDrop` is
required; entering runs `validateDrop`, `dropEntered`, `dropUpdated`, a move
one `dropUpdated`, a release `dropUpdated` and `performDrop`, leaving
`dropExited`; the proposal decides the cursor and whether a release performs. The
outermost drop modifier on a view wins. `DropInfo` carries a destination-local
`Point<Pixels>`, `ContentType`s and synchronous `DropItem`s. At the seam: the
defaultless `PlatformWindow.setDropOperation(_:)` (`PlatformDropOperation`).

## GPU surfaces — M / D

App-owned GPU rendering composited into the UI (spec §7.7, rulings `MV-A`…
`MV-Q`). `GPUSurface(redraw:draw:)` and `GPUSurface(redraw:value:draw:)` — a
portable proposal leaf sized like `Canvas` (the proposal, 10 on a nil axis;
probe G1) whose closure encodes into an offscreen render target of the
element's laid-out bounds × the window's scale (`bgra8Unorm`, never sRGB;
D1). MetalUI composites the target exactly as an `Image` — the active clip and
its corner radii, opacity, layer, transitions, drag preview (C1–C3) — and the
element takes input and accessibility from the ordinary modifiers, with no
hitbox of its own (`MV-I`). `RedrawPolicy`: `.onDemand` draws on a new target
(first sight, resize, rescale) or a changed `value:` — not whenever the tree
rebuilds, unlike a `Canvas` (103); `.continuous` draws every painted frame and
keeps the display link awake. A hidden, zero-size, fully clipped or
transparent surface does no GPU work and its target is released. The closure
gets `any GPUSurfaceContext` (`pixelSize`, `scaleFactor`, `time`,
`frameIndex`, `isNewTarget`, the portable `clear(red:green:blue:alpha:)`) and
downcasts to its backend's context: **`MetalDrawContext`** on the Metal
renderer (`device`, the frame's own `commandBuffer`, `target`,
`renderPassDescriptor(loadAction:clearColor:)`; `MetalView` is the Apple
spelling whose closure takes it directly) and **`SDLGPUDrawContext`** on the
SDL renderer (`device`, `commandBuffer`, `target` as SDL3 pointers;
`Backends/SDL`'s `MetalUISDL`). The draw runs on the main actor inside the
renderer's `finishFrame`, before MetalUI's own pass, into the frame's own
command buffer; it must not commit, submit, present or wait on it — Metal
traps if it does, SDL cannot tell (`MV-F` item 5). **`drawText(_:at:anchor:width:color:)`** (M; `DT-A`,
`DT-D`) is an extension of `GPUSurfaceContext`: it draws a `TextMeasurer.ResolvedText` into the surface's
target through the one resolution a `Text` uses (`DT-C`) — `GraphicsContext.draw(_:at:anchor:)`'s arithmetic
(probe `swiftui-draw-text.swift`), with the surface context as receiver — recording glyph sprites that MetalUI
draws in one pass of its own **after the closure returns, over everything it drew**; plain text only (a rich
one traps naming `DT-E`). It saves nothing a user can see over a `Text` overlay (`DT-I`); the label is part of
the surface (its opacity, blur, clip, transitions, an `.onDemand` target that is not redrawn). At the seam: `SurfaceTextSink`
(`package`), no new public requirement. At the seam, too:
`PrimitiveKind.surface`, `SurfaceID`, `SurfaceTarget`, `SurfaceDrawRequest`,
`SurfaceTargetTable` (the one per-window target lifecycle both renderers use)
and the defaultless `WindowRenderer.finishFrame(scene:atlas:surfaces:)`
(migration note in [`migration.md`](migration.md)). Not offered: a depth
attachment, EDR targets, `NSViewRepresentable` (see
[`divergences.md`](divergences.md#not-offered)).


**`SurfaceRedrawTrigger`** (M; `TRM-P`…`TRM-T`, record 337; draft until the terminal's Phase 5): `GPUSurface(redraw:value:trigger:draw:)`
and `GPUSurface(redraw:trigger:draw:)`. `trigger.requestRedraw()` (any thread, coalesced) redraws that surface in a
**surface-only frame** — the window re-encodes its last scene and runs only the invalidated surfaces' `draw`s, with
0 builds and 0 element requests (`FrameWork.surfaceOnlyFrames`); a full frame does the same draws when anything else
dirtied the window, an animation or timer runs, or the scale, size or glyph-atlas layout changed.
`requestRedraw(after:)` keeps the earliest deadline per surface on the window's frame clock (the simulated one in a
`TestWindow`). A trigger whose surface the last frame did not paint does nothing and starts no timer.
`TestWindow.runsSurfaceDraws` makes a headless frame call the draws it would run; `surfaceDrawCount` counts them.

## Native views — A / M

`NSViewRepresentable` and `NSViewRepresentableContext` (macOS, `#if canImport(MetalUIAppKit)`; rulings `NV-A`..`NV-K`, records 488
to 494): hosts a real `NSView` — a `WKWebView` is the first customer — placed by MetalUI layout like any element. SwiftUI's hooks
in SwiftUI's order (probe `swiftui-nsviewrepresentable-app.swift` `R0`): `makeCoordinator`, `makeNSView(context:)`, one
`updateNSView(_:context:)`, then `sizeThatFits(_:nsView:context:)` (a `ProposedSize`, divergence 1139); `dismantleNSView(_:coordinator:)`
runs with the view still in its window when the element is no longer built or the window closes. `updateNSView` runs after the make and then only
when an `Equatable` value changed or the environment (`colorScheme`, `isEnabled`, `layoutDirection`, `locale`, `dynamicTypeSize`, `displayScale`,
`controlSize`) did (divergence 1135). A view with no intrinsic size takes the proposal; one with an intrinsic size follows its hugging and
compression-resistance priorities (`NV-C`).

On AppKit the view sits in a wrapper above the Metal host view, clipped to the clip in force where it paints, with the painted opacity (`NV-F`;
only translation and opacity reach native pixels, divergence 1137). MetalUI's hitbox order decides every click, wheel and cursor (`NV-G`). What MetalUI paints over
the view — a popover, a drawn alert, a sheet's wash, a tooltip, a ZStack sibling — is drawn into a transparent layer above it, only on a frame
where it overlaps (`NV-D`, divergences 1142 to 1144). A view with a key view is a Tab stop and `.focused` follows native focus; ⌘ keys reach `Button`
shortcuts and commands before the view (`NV-H`, divergence 1145). Accessibility: the bridge vends the view's own elements in place of its node,
after a client activates it, and the view's parent is the node's parent (`NV-I`). On Linux, Windows and under the SDL backend the protocol does not
exist or the element lays out and shows nothing (divergence 1138). Demo: `METALUI_NATIVE_VIEW_DEMO=1`.

## `MetalUITerminal` — M

The UI-free terminal core (M; `TRM-A`; Foundation and Dispatch only, so it builds on macOS, Linux and Windows and a host can
use it without MetalUI). Alloy's gaps 1, 3, 4 and 5 are **frozen** (`TRM-B`).

- **`TerminalEmulator(cols:rows:scrollback:payloadCap:)`** (`TRM-F`..`TRM-J`, `TRM-Z`..`TRM-AH`): the in-house VT parser
  and screen. `feed(_:)` takes bytes in any chunking and gives the same state; `rowText(_:)`, `firstRow`, `modes`,
  `resize(cols:rows:)` (soft-wrap reflow, `TRM-AM`..`TRM-AP`), `selection`, `selectedText()`, `search(_:from:backwards:)`
  (`TRM-AQ`..`TRM-AT`), `scrollViewport(toOffset:)`, `defaultCursorStyle` (`TRM-BF`), `drainEvents()` and
  `publishSnapshot()`. It is not thread-safe: one owning queue. Scrollback is compact (10 000 x 120 ASCII columns is 1.9 MB,
  `TRM-BK`).
- **`TerminalSnapshot`** (immutable, `Sendable`): `version`, `size`, `viewportOffset`, `damagedRows` (`TerminalDamagedRow`:
  index and `TerminalRow`), `isFullFrame`, `cursor` (`TerminalCursor`), `modes` (`TerminalModes`), `selection`, `links` and
  `reflowGeneration`. Undamaged rows are not listed and share their storage by identity with the emulator's, so a publish
  costs O(damaged rows). `TerminalRow` exposes `text`, `cell(at:)` and `graphemes` (`TerminalCell`, `TerminalAttributes`,
  `TerminalColor`, `TerminalUnderlineStyle`).
- **`TerminalSnapshotSource(emulator:queue:)`** (`TRM-AE`..`TRM-AH`): owns the feed, the merge-and-publish of damage, the
  view's wake and the hand-off between the emulator's queue and the main actor: `feed(_:)`, `resize(_:)`,
  `perform(_:)`, `onReply` (bytes to write back to the pty) and `onEvents` (`TerminalEvent`: titles, working directory,
  bell, links, and the like).
- **`PseudoTerminal`** (`TRM-K`..`TRM-O`, `TRM-AX`, `TRM-AY`): `spawn(executable:argv:env:cwd:cols:rows:)` (a POSIX pty that is the
  child's controlling terminal, or ConPTY on Windows), `onReadable(queue:_:)`, `read(into:)`, `write(_:)`, `resize(cols:rows:)`,
  `signalGroup(_:)`, `foregroundProcessGroup()`, `processID`, `exitStatus` and `close()` (drain-safe, no callback after).
  Errors are `PseudoTerminalError`.
- **Input encoders** (`TRM-AI`..`TRM-AL`): `TerminalEncoder.encodeKey(_:modes:optionAsMeta:)` (`TerminalKey` with
  `TerminalModifiers`), `encodeMouse(_:at:modes:)` (`TerminalMouseEvent`), `encodePaste(_:modes:)` and
  `encodeFocus(_:modes:)`. Pure functions of their arguments and the program's modes.
- **Geometry**: `TerminalSize`, `TerminalPosition`, `TerminalRange`, `TerminalSelection` (linear and block).

**Costs and budgets** (`TRM-BK`, record 381). Counted CI guards: an output, blink or selection frame of a `TerminalView` is 0
builds and 0 element requests and one surface draw whatever the number of feeds; glyph instances are at most damaged rows
x columns plus rects; a snapshot lists only damaged rows; `onResize` fires only on a change in cell count; idle (unfocused,
steady or past the blink idle limit) is 0 timers and 0 frames; the scrollback census fits its budget; a steady `feed`
allocates nothing (release, macOS). The timed targets are measured by the gated bench, not asserted
(`METALUI_RUN_TERMINAL_BENCH=1 swift test -c release --filter TerminalBench`).

## `TerminalFallbackFont` — M

`TerminalFallbackFont(contentsOf:)` and `TerminalFallbackFont(data:)`, set on `TerminalPalette.fallbackFonts` (M; `TRM-BS`,
record 464; `MetalUITerminalUI`, macOS, Linux and Windows), name a font file an app supplies for the clusters the
terminal's font and the platform cascade have no glyph for, chiefly Nerd Font symbols (a powerline prompt's U+E0A0, Font
Awesome, Devicons, Material Design), which otherwise draw as an empty box. MetalUI bundles none. *Symbols Nerd Font Mono*
is in the Nerd Fonts project's "NerdFontsSymbolsOnly" release (nerdfonts.com); an app that ships the font must check and
comply with the licenses included in that release. The file is read and registered the first time a cluster needs it,
once; the font joins no other text; a terminal with none costs what it did (it lives on the palette because a new stored
property on `TerminalView` cost every frame an allocation). U+E0B0..E0BF are always drawn by the terminal itself.

## `TerminalView` — M

`TerminalView(snapshotSource:theme:keyCaptureExceptions:optionAsMeta:cursorBlink:blinkStopsAfterIdle:boldIsBright:cursorStyle:accessibilityLabel:onInput:onResize:onLink:onPaste:)`
(M; `TRM-BA`, record 357; Alloy gap 2, **frozen**; product `MetalUITerminalUI`, macOS, Linux and Windows). It draws a
`TerminalSnapshotSource`'s grid on a `GPUSurface` in the environment's `.font` (default the system face's monospaced
design) and reports the grid of whole cells that fits through `snapshotSource.resize(_:)` and then `onResize`, once per
real change. Output is a surface-only frame (0 builds, 0 element requests) that redraws only the damaged rows over an
opaque background. The cursor is a block, bar or underline, a hollow block when unfocused, blinks every 500 ms for a
blinking style and stops 30 s after the last activity (`blinkStopsAfterIdle`). `TerminalPalette` (`ansi` x 16,
`foreground`, `background`, `cursor`, `cursorText`, `selection`, `boldIsBright`, `.xterm`); `TerminalLinkQuery` and
`TerminalLinkTarget`. `onInput` (the encoded bytes for the pty), `keyCaptureExceptions`, `optionAsMeta` (both ⌥ keys), `onLink` and `cursorStyle` (`TRM-BF`) are live since Phases 5.4 and 5.5 (`TRM-BC`, `TRM-BD`); a primary press focuses the view (`TRM-BE`). `accessibilityLabel` (`TRM-BH`, record 379, default "Terminal") names the one read-only text area the view
publishes while an accessibility client is present: the viewport's rows, trailing blanks trimmed, one line per row, kept
current after output without a build (no cursor position: the node model has none). `METALUI_TERMINAL_DEMO=1 swift run
MetalUIDemo` shows the view over `$SHELL` on macOS (`TRM-BI`). `onPaste` (`TRM-BG`, record 378, default nil) is called with the clipboard text and the
newest `TerminalModes` before the default paste on every route; `true` means the host handled it and nothing is sent.

## Application icon — M

`App.icon: [ImageBitmap]` (M; `AI-A`): the application's icon, settable
before or after windows open and at runtime; `[]` (the default) leaves the
platform's own icon alone. Several sizes of one picture are welcome — the list
reaches the platform smallest first with repeated `width × height` dropped
(`AI-C`). AppKit sets `NSApplication.applicationIconImage`; SDL sets every open
and later window's icon (`AI-E`, `AI-F`); on SDL `[]` cannot restore the
default. SwiftUI has no runtime icon API — a SwiftUI app's icon is its
bundle's — so this is MetalUI-only by design and has no divergence row. At the
seam, `Platform.setApplicationIcon(_:)` over `ImageTexture`s, defaultless
(`AI-B`). Shipping an icon with the application itself is build-side:
[`packaging.md`](packaging.md).

## App shell — M / A / D

The close veto, the terminate hook, the window title and edited marker, a
hidden title bar and open-document events (rulings `AS-A`…`AS-Q`,
[`superpowers/2026-10-08-app-shell-decisions.md`](superpowers/2026-10-08-app-shell-decisions.md),
whose "Final spellings" table is the short form).

- **Close veto** (M, `AS-B`; SwiftUI has none): `Window.onCloseRequest:
  (@MainActor () -> CloseRequestReply)?` is asked by the close button, ⌘W,
  SDL's `SDL_EVENT_WINDOW_CLOSE_REQUESTED` and `Window.performClose()` —
  `.now` closes, `.cancel` keeps, `.later` waits for
  `Window.replyToCloseRequest(_:)` (show an `.alert` from the handler, reply
  from its buttons; `isCloseRequestPending` while waiting, and a repeated
  request asks nobody). `Window.close()` closes without asking. A window's
  `onDisappear` runs only when it really closes.
- **Terminate hook** (M, `AS-C`, `AS-K`): `App.onTerminateRequest` answers
  ⌘Q, a logout or shutdown (AppKit's `applicationShouldTerminate`, `.later` →
  `.terminateLater`), `SDL_EVENT_QUIT` and `App.terminate()`; after `.later`,
  `App.replyToTerminateRequest(_:)`. **With no handler a quit asks each
  window's `onCloseRequest` in turn**, so a one-window app sets only the
  window's. An approved quit closes every window first (each `onDisappear`
  once); the last window's own close ends the app asking nobody; closing one
  of several windows no longer quits.
- **Title and document** (`AS-D`): `Window.title` (M, settable);
  `.navigationTitle(_:)` (A; inner beats outer, the first sibling wins, in the
  first presented frame; probe `swiftui-app-shell.swift` `N1`–`N5`) and
  `.navigationTitle(Text)`/`(LocalizedStringKey)` (A; the plain string, `AE-A`),
  `.navigationSubtitle(_:)` (A; `NSWindow.subtitle`, outer beats inner, SDL shows
  none, `AE-B`), `.windowDismissBehavior(_:)` (A; `.disabled` disables the close
  button and the user's close, `AE-D`), `.windowTitleBarMetrics(height:controlsLeading:)`
  (M; the hidden title bar's band and the window buttons' left inset, `AS-R`),
  `.containerBackground(_:for: .window)` (D; a `Material` is the behind-window
  blur of the desktop on AppKit and the opaque grey on SDL, a `Color` the window's
  background; first report wins from any depth, Reduce Transparency is the grey;
  `WB-A`..`WB-H`, divergence 241) and
  `.navigationDocument(_ url: URL)` (A; the proxy icon, never the title) in
  the tree win while present; `Window.representedURL` and
  `Window.isDocumentEdited` (M; AppKit's edited dot). SDL records the edited
  marker and represented file and shows nothing.
- **Hidden title bar** (D, divergence 175; `AS-E`, `AS-J`):
  `App.openWindow(…, windowStyle: .hiddenTitleBar, …)` or `Window.windowStyle`
  (`WindowStyle` `.automatic`, `.titleBar`, `.hiddenTitleBar`) — SwiftUI's
  `.windowStyle(_:)` scene modifier as window state. The content lays out
  **under** the bar; `@Environment(\.titleBarInsets)` (M, `Edges<Pixels>`:
  `top` the band's height, `left` the window buttons' right edge) says what to
  pad by; a press nothing claims in the band drags the window, a double-click
  there zooms or minimises as System Settings says. On SDL the window is
  borderless, the insets read the band (32) and the drawn buttons' cluster
  edge (`right` 138, `left` 70 under macOS), and the window draws close,
  minimise and zoom buttons over the corner (`CW-`, below).
- **Open-document events** (A / D, divergence 176; `AS-G`, `AS-M`, `AS-Q`):
  `.onOpenURL { url in }` in the tree; `App.onOpenURL` when no window has one;
  `App.open(_ urls: [URL])` delivers as the platform does — the launch
  arguments recipe in [`packaging.md`](packaging.md). AppKit delivers Finder,
  `open -a`, Dock drops, Open Recent and URL schemes (the bundle declares its
  document types and schemes); SDL delivers a file dropped on the application
  (window 0). MetalUI never opens a window for an open.
  On SDL, `SingleInstance.claim(id:forwarding:)` (trait `SDL`, MetalUI-only, `Backends/SDL`, outside the census) makes a second launch hand its
  arguments to the running instance, which delivers them as an open event (`SN-A`…`SN-P`, `packaging.md` "One instance on Linux and Windows").
- **Seam** (`AS-H`, `AS-J`; defaultless, `docs/migration.md`): seven
  `PlatformWindow` requirements (`onCloseRequest`, `close()`,
  `setDocumentEdited(_:)`, `setRepresentedFilePath(_:)`,
  `setTitleBarStyle(_:) -> Bool`, `titleBarInsets`,
  `performTitleBarPress(clickCount:) -> Bool`) and four `Platform` ones
  (`onTerminateRequest`, `replyToTerminateRequest(_:)`, `terminate()`,
  `onOpenURLs`); `CloseRequestReply` and `PlatformTitleBarStyle` live in
  `MetalUIPlatform`.

## Menus, popovers and tooltips — A / D / M

**Context menus (A; 110, 114).** `.contextMenu { }` on both vocabularies, over a
closed `MenuContent` builder: `Button` (with `.keyboardShortcut` shown, `.disabled`
greyed), `Toggle` (a checked item), `Menu("Sub") { }` (a submenu), `Divider()`,
and `if`/`for`; evaluated at each open (`MN-D`). Opened by a right press (a
control-click on AppKit), the menu key or Shift-F10 off Apple, or VoiceOver's
show-menu. A native `NSMenu` on AppKit, MetalUI's drawn menu (keyboard, hover,
submenus, outside click) where the platform declines — SDL — through the
defaultless `PlatformWindow.presentMenu(_:at:)`; the choice returns as
`InputEvent.menuAction`. A secondary press never presses a `Button` (D 110).
`Section` is not offered (a `.menu`-style `Picker` is a view, below). Image items are (`MN-AP`): `Button(_:systemImage:)`, `Button { } label: { Label(_:systemImage:) }`, `Toggle(_:systemImage:isOn:)` and `Menu(_:systemImage:content:)` show the symbol beside the title (an `NSMenuItem.image` on AppKit, a drawn icon column elsewhere); `.tint` colours it, `.foregroundStyle` does not, as in SwiftUI's menu; `Label(_:systemImage:)` is also a view (an icon, 8 points, the title; no `labelStyle`, divergence 242).

**A list's selection-typed context menu and primary action (A; `OG-G`, `OG-N`).**
`.contextMenu(forSelectionType: I.self, menu: { (ids: Set<I>) in … }, primaryAction:)`
on a `List` (either form), or over proposal content holding one. A secondary press
on a row builds the menu for that row, or for the whole selection when the row is
in it, without selecting; on the list's empty space the set is `[]`. Double-clicking
a row selects it and runs `primaryAction([row])` on the second click (a folder does
not toggle); Return runs it with the selection. Inert for another identifier type.

**Pull-down (A).** `Menu("Title") { }` as a view: a button that opens its items
below itself, published as a menu button.

**Opening a `Menu` from code (M, `MN-AK`, Alloy gap G9).** `Menu(isPresented: $open) { } label: { }`,
`Menu("Model", isPresented: $open) { }` and `Menu("Model") { }.menuPresented($open)`: writing `true` from input (a key
press, a submit, a button's action) opens the menu exactly as a click on its label does, at the same anchor and by the same
native-or-drawn path, after the frame that read it; every dismissal (an item chosen, Escape, an outside click, the native
menu closing) writes `false`; a click on the label writes `true`; writing `false` while it is open closes it. A menu that
cannot open (disabled, empty) writes `false` back. SwiftUI has no such API. A `Menu` used as a submenu item ignores it.

**Menu bar (A / M).** `App.commands { CommandMenu("Name") { }; CommandGroup(after:/before:/replacing:) { } }`
with `CommandGroupPlacement` (`.appInfo`, `.appSettings` (empty by default), `.systemServices` (the Services submenu), `.newItem`, `.saveItem` (File ▸ Close; replace it to supply Close Tab, Close Window, Save), `.undoRedo`, `.pasteboard`, …).
Every AppKit app installs the standard main menu (About, Hide, Quit, File ▸ Close,
Edit, Window); Edit reaches a focused `TextField`/`TextEditor` as its keys.
`Platform.setMenuBar(_:)` and `PlatformMenuBar` are the seam (M). SDL's `setMenuBar` answers
`false`, so every window draws the bar itself: a 25-point strip across its top, above a drawn
toolbar strip, the root laid out below (divergence 195, `SG-A`); command shortcuts fire through the same window shortcut pipeline as a `Button`'s.

**Popovers (A / D 111, 112, 115).** `.popover(isPresented:arrowEdge:content:)` and
`.popover(item:arrowEdge:content:)`: anchored to the declaring element, placed on
`arrowEdge`'s side (default `.top`), flipped then clamped inside the window, no
arrow; an outside press or Escape writes the binding false from input, and the
outside press then reaches what it lands on. Published as a non-modal popover.
`.presentationBackground(_:)` (A; a `Color`, a `ColorToken`, a `Material`, a `LinearGradient`, a
`RadialGradient`; no `ShapeStyle` generic, so a leading-dot `.secondary` here is `Color.secondary`, carried in `SS-G`) written inside the popover's content fills its
panel (`BG-C`): the innermost report wins, one on the declarer or elsewhere outside the content does
nothing, and the 1-pt border, the radius 10 and the shadow stay; a `Material` panel draws through
`Frame.fillMaterial` and has no drop shadow (`BG-P`). `presentationBackground(alignment:content:)` draws content
proposed the panel's size and placed by the alignment, cut to the panel, under a named child
`$presentationbackground` (`BG-E`). An `anchoredOverlay`, an alert and a menu ignore it (`BG-A`). Human check `BG1`.

**Tooltips (A / D 113).** `.help("text")` publishes `accessibilityHint`'s tree on
both bridges and shows a drawn tooltip after 1.0 s of display-link time, hidden by
a press, wheel, key or leaving. `.help { location in String? }` (M, `MN-AJ`) is a model-driven
tooltip for a hit-testing surface whose app does its own hit testing under
`.allowsHitTesting(false)` children: the closure gets the pointer in the element's local space,
runs in input on each pointer move (never in a phase), a changed text hides the bubble and restarts
the delay, `nil` shows none, and it publishes no accessibility hint.
`.helpOnKeyboardFocus()` (M, `MN-AY`, any content, off by default) also shows `.help("text")`'s
tooltip for the control Tab or Shift-Tab lands on, under the control, after the same 1.0 s; SwiftUI
shows none for keyboard focus. Any key, press, wheel, focus move or a pointer entering another help
region hides it; a click, `focus(_:)` and `@FocusState` never show it.

## Dialogs, alerts and hover — A / D / M

**File dialogs** (`SV-C`, `SV-D`, `SV-E`; probe `swiftui-platform-services.swift`
`D1`–`D5`, `X1`–`X5`): `.fileImporter(isPresented:allowedContentTypes:allowsMultipleSelection:onCompletion:)`,
the one-file `.fileImporter(isPresented:allowedContentTypes:onCompletion:)` and
`.fileExporter(isPresented:item:contentTypes:defaultFilename:onCompletion:onCancellation:)`
(D: MetalUI's `ContentType` in place of `UTType` and its synchronous
`Transferable`; off Apple a type filters by filename extension only, 129) on
every element group, each returning `PresentationScope<Content>` (D:
transparent, its record in the window's registry; a legacy decoration after it
does not compile, 120). Presented after the frame in which `isPresented` turned
`true`, one per window at a time; `isPresented` is written `false` before the
callback; a cancelled import calls nothing, a cancelled export calls
`onCancellation`; a `nil` item still presents; the exporter writes the
representation conforming to the chosen type, else the first.
`FileExportError.noItem`. **The async call** (M): `FileDialogs.openFiles(allowedContentTypes:allowsMultipleSelection:) async throws -> [URL]`
and `saveFile(contentTypes:defaultFilename:) async throws -> URL?` (`[]`/`nil` on
cancel; `FileDialogError` `.noWindow`, `.unavailable`, `.busy`, `.platform`;
a cancelled task dismisses), `@MainActor`, holding its window weakly — read
`@Environment(\.fileDialogs)` (get-only outside MetalUI, stamped by the window)
or `Window.fileDialogs` from a menu command. `ContentType(_:conformingTo:filenameExtensions:)`,
`preferredFilenameExtension` and `ContentType.json` (D, 129). **Folders**
(`SV-AM`, record 170): `ContentType.folder` and `.directory` (UTType's);
`allowedContentTypes: [.folder]` chooses a folder and completes with a
directory URL; beside a file type it chooses both on AppKit, files only on
Linux and Windows (D, 209). The seam reads it as
`PlatformFileDialog.canChooseDirectories`/`canChooseFiles` (M), which a
`MetalUITesting` test reads off `presentedFileDialog`. **Label and message**
(`SV-AO`, record 179; probe `swiftui-dialog-extras.swift` `F1`–`F4`; D 935):
`.fileDialogConfirmationLabel(_:)` and `.fileDialogMessage(_:)` (`Text` and
`StringProtocol` spellings, on `ElementGroup`, an environment write) set the
confirming button's title and the panel's explanatory text of every importer or
exporter **above** which they are written (inside the presenter they reach
nothing, as in SwiftUI); the label replaces an exporter's own "Export".
`PlatformFileDialog.message` (M) is the new seam field beside `prompt`. AppKit
sets `NSSavePanel.prompt`/`message`; SDL shows the message as the dialog's
title and passes the label as its accept label. The async `FileDialogs` calls
read neither. **Starting directory** (`SV-AQ`, record 432; probe
`swiftui-file-dialog-directory.swift` `D1`–`D7`; D 936):
`.fileDialogDefaultDirectory(_ defaultDirectory: URL?)` (A, on `ElementGroup`,
an environment write read at the presenter like the label: a writer above it
reaches it, one inside does not, the nearest wins) sets where every importer or
exporter below it starts; `nil` or a non-file URL leaves the system's choice.
For a menu command, which has no view environment, `FileDialogs.openFiles` and
`saveFile` take a trailing `directory: URL? = nil` (M; the modifier does not
reach them). `PlatformFileDialog.directory` (M) is the seam's path. AppKit sets
`NSSavePanel.directoryURL`; SDL passes it as `default_location` (a save dialog
with a name passes `<directory>/<name>`), which a desktop's dialog may ignore.

**Alerts** (`SV-I`, `SV-X`, `SV-Y`; probes `swiftui-platform-services.swift`
`A1`–`A9`, `C1` and `swiftui-alert-presenting.swift` `R0`–`R4`, `K0`–`K3`; A):
`.alert(_:isPresented:actions:)`, `.alert(_:isPresented:actions:message:)`,
`.alert(_:isPresented:presenting:actions:)` and with `message:`,
`.confirmationDialog(_:isPresented:titleVisibility:actions:)` and with `message:`
(`Visibility`, `SV-AO`: accepted, and the title shows for all three, as on
AppKit); actions are the closed `AlertActions` — `Button`, `role: .cancel` or
`.destructive`, its title the first `Text` in its label (a `Row` of a shape and a
`Text`; a label with no `Text` is left out, and none left shows one "OK") — through `@AlertActionsBuilder` (`if`, `if`/`else`, `for`;
`AlertActionItems`). SwiftUI's buttons: the cancel button last and on Escape,
a synthesized "Cancel" beside a lone destructive (in a **confirmation dialog**
beside any actions without a cancel button, and then no default), one "OK" for
none, Return on the first plain button only when none is destructive;
`presenting: nil` still
presents the title and "OK". Any button writes `isPresented = false`, then runs
its action. An `NSAlert` sheet on AppKit; drawn in the window where the platform
declines (SDL). Not offered: alert text fields (`TextField`/`SecureField` in the
actions; carried, `SV-AO` item 5).

**Window toolbar** (`MD-I`, `MD-J`, `MD-S`, `MD-X`; probes `swiftui-toolbar.swift`
`TB1`, `UP`, `SR` and `swiftui-toolbar-nested.swift` `NT1`, `PO`; D 135, 120):
`.toolbar { … }` with `ToolbarItem(id:placement:content:)` and
`ToolbarItemGroup(placement:content:)` (`ToolbarItemPlacement` `.automatic`,
`.navigation`, `.principal`, `.primaryAction`, `.status`; `@ToolbarContentBuilder`
with `if`/`switch`/`for`), and `.searchable(text:prompt:)`, on every element
group, each returning the transparent `ToolbarScope<Content>` — not an
`Element`, so write it inside the root's first container (120). Items are a
closed set (135): `Button` with a `Text` or `Image` label (`ToolbarButtonLabel`),
`Toggle`, `Picker` (`.menu` and the automatic style a pop-up, else segmented), `TextField`, `Text`, under
`.disabled`/`.help`. Every `.toolbar` in the main tree merges in pre-order, a
popover's or `Deferred` presentation's is ignored, the search field last. On
AppKit a real `NSToolbar` of native controls, updated in place (the window
grows; content keeps its size); the platform seam (M) is the defaultless
`PlatformWindow.setToolbar(_:) -> Bool` with `PlatformToolbar`/`PlatformToolbarItem`/
`PlatformToolbarControl`, outcomes as `InputEvent.toolbarAction(ToolbarActionEvent)`
run under `StateDispatch`. SDL answers `false` (the window draws the toolbar,
lane 3 of port gaps (medium)). Not offered: customization, `.toolbarRole`,
`.toolbar(removing:)`, `.windowToolbarStyle`, `ToolbarSpacer`, search
suggestions/scopes/tokens/`placement:` (`MD-L`).

**Hover** (`SV-N`, `SV-Z`; A — SwiftUI's spellings, MetalUI's semantics, its
probe arms `H1`–`H11` a broken instrument): `.onHover(perform:)` and
`.onContinuousHover(perform:)` with `HoverPhase` (`.active(Point<Pixels>)` in
the element's own space, `.ended`) on both vocabularies — `Self` on a
`StyledElement`, `HoverModifier<Content>` on typed content. A non-opaque
region, inside the disabled and `allowsHitTesting` gates; hovered while nothing
opaque or another hover region covers it on its layer (nested regions all
hover); callbacks from input and after a frame in which content moved under a
still pointer, leavings innermost first, then enterings outermost first; empty
while an in-window menu or a drawn alert is up.

**The drawn alert** (`SV-J` items 2–4, `SV-X`; M look, A rules): where the
platform declines an alert (SDL), the window draws it above everything — a
scrim, a 260-wide panel 24 from the top, the title, the message, the buttons
(two side by side with the resolver's first trailing, three or more stacked),
only the Return default accented. It is modal: Return, Escape, Tab/arrows and
Space, a click on a button; every other event is swallowed; an open drawn menu
closes. Published as one `.alert` node with `.button` children.

**`Divider()` as a view** (`SV-O`; A, D 127): in an element builder a 1-point
line across the nearest `HStack`/`Row` (vertical) or `VStack`/`Column`
(horizontal; also outside any stack and in a `ZStack`/`Grid`), its proposal (or
10) along; the theme's `.separator`; no accessibility node. In a menu builder it
is still a separator.

**Menu picker** (`SV-P`, `SV-AA`, `SV-Q`, `SR-B`; A, D 128; the automatic style is this one):
`.pickerStyle(.menu)` — the title, 8, a pull-down button showing the selected
option's title (`""` when no tag matches), as wide as the widest option, opening
every option as a checked-or-not item (a native `NSMenu`, else the drawn panel,
which scrolls when taller than the window and opens on the selection); choosing
writes the tag. Options are recorded without layout (hundreds cost one record
each); a non-`Text` option is titled by its tag (128). Published as
`.popUpButton`. `.automatic` is this style (`SR-B`).

## Accessibility — A / M

On both vocabularies: `.accessibilityLabel`, `.accessibilityValue`,
`.accessibilityHint`, `.accessibilityIdentifier`, `.accessibilityHidden`,
`.accessibilityElement(children:)`, `.accessibilityAddTraits`/
`.accessibilityRemoveTraits` (`AccessibilityTraits`),
`.accessibilityAction(_:)`, `.accessibilityAction(named:_:)`,
`.accessibilityAdjustableAction` (A; 29–31, 33, 34, 82, 95). A `Component` takes
`.accessibilityLabel` and `.accessibilityValue` too (`AB-AH`): a layout-transparent `AccessibilityGroup`, distributed to its
texts. `AXNode`/`AXRole`/
`AXTrait` are the neutral record a `StyledElement` declares (M); `AXNode.actions`
and `AXActionKind` are deprecated (X). Bridged to NSAccessibility on macOS and
AccessKit through `Backends/SDL`.

## Lifecycle — A / D

`.onAppear(perform:)`, `.onDisappear(perform:)` and `.onChange(of:initial:_:)`
in both closure forms (`{ oldValue, newValue in }` and `{ }`, over an
`Equatable` value) on every element group of both vocabularies (A; `LC-B`,
`LC-G`; probe `swiftui-lifecycle.swift`). Each returns `LifecycleScope<Content>`
— layout- and identity-transparent, typed `ProposalElementGroup` over proposal
content; `LifecycleScopeLayout` is its group layout (M). **Presence is
membership in a build**, keyed on the scope's position: hidden, transparent,
zero-sized and clipped content is present; an `if` removing content, an `.id`
change inside the modifier, and a `List` row leaving its window are
disappearances; a modifier on a `ForEach` or group fires once for the group,
while it has content (`LC-C`, `LC-P`). **Actions run after the build, outside
every phase, under the element's `StateDispatch`** — a `@State`, `Binding` or
`@Observable` write there is legal; one settle build presents the first level
of writes in the same frame (`LC-E`). `onChange` compares against the previous
build's value for the same identity, coalesces writes between frames, and fires
on first sight only with `initial: true`. Order: changes, then appears, then
disappears, each children first (`LC-F`). A disappearance under a removal
transition waits for the fade to end; `onDisappear` reads its element's state
as it was (`LC-H`, `LC-I`). Closing a window runs every present `onDisappear`
once; a headless `renderFrame` runs no action (`LC-J`). Divergences 120–124: a
legacy decoration after the scope does not compile, and a scope cannot be a
window's root (120); the settle bound (121); one fixed order (122); re-inserted
mid-fade content is fresh (123); a `List`'s first frame appears every row
(124). (125, a never-written `@State` default re-seeded by every build, is retired: a `@State` keeps its first value, `FV-A`.)

`.task(name:priority:file:line:_:)` and `.task(id:name:priority:file:line:_:)`
(A; `PX-F`, `PX-G`; probe `swiftui-task.swift`) — SwiftUI's spelling and
closure type (`@_inheritActorContext sending @escaping @isolated(any) () async
-> Void`, main-actor in an element), on the same `LifecycleScope`: the start
is an appearance (the body runs synchronously until its first `await`, under
the element's `StateDispatch`, so a write there is in the first frame), the
cancel a disappearance (parked under a removal transition; a re-inserted
element keeps its task), an id change a change event that cancels, then
starts. Closing a window cancels every task; a headless `renderFrame` starts
none. Priority defaults to `.userInitiated`, the name to `"View.task @
<file>:<line>"`. On macOS 14–25 the body starts on the next main-queue turn
(137). Under `SDLPlatform` a task progresses through the loop's main-queue
drain (`SV-H`).

**Geometry and time** (`KF-J`, `KF-K`, `KF-L`, `KF-S`, `KF-T`, record §88).
`.onGeometryChange(for:of:action:)` in both action forms (`{ new in }`, `{
old, new in }`) with `GeometryProxy` (`.size`, `.frame(in: .local / .global)`)
(A; wider than SwiftUI on concurrency — no `@Sendable`, no `Sendable` `T`,
`KF-S`): a transparent `GeometryChangeScope` (M) whose value is computed in
prepaint and whose action runs in the lifecycle drain, before the build's
lifecycle events — the initial value is in the first presented frame, a live
resize reports every frame; a legacy decoration after it does not compile (D
120). `TimelineView(_:content:)` with `TimelineSchedule`,
`TimelineScheduleMode`, `.animation`, `.animation(minimumInterval:paused:)`,
`.periodic(from:by:)`, `.everyMinute`, `.explicit(_:)`,
`TimelineViewDefaultContext` (`.date`, `.cadence`, always `.live`) and its
`Context` typealias (A): identity- and layout-transparent; `.animation` keeps
the display link running exactly while it is built, other schedules rebuild
through one wake at their next date.

## Animation and transitions — A

`Animation` (`linear`, `easeIn`, `easeOut`, `easeInOut`, `timingCurve`,
`spring`), `withAnimation`, `Transaction`, `withTransaction`,
`.transaction(_:)`, `.animation(_:value:)`, `Binding.animation(_:)`,
`AnyTransition` (`identity`, `opacity`, `move(edge:)`, `slide`, `offset`,
`scale`, `push(from:)`, `asymmetric`, `combined`), `Edge`, `.transition(_:)`
(96–99). **Matched geometry and custom transitions (`MG-`, record §175, divergences 895–898)**:
`matchedGeometryEffect(id:in:properties:anchor:isSource:)` with `MatchedGeometryProperties` (`.position`, `.size`,
`.frame`) over the existing `@Namespace`: a newcomer starts at a source leaver's frame under the transaction, a
follower is drawn at the source's frame, paint only; the `Transition` protocol (`body(content:phase:)` over
`TransitionContent`'s `opacity`, `scaleEffect`, `offset`; `TransitionPhase`), `AnyTransition(_:)` and
`.transition(_:)` over it. Not offered: `contentTransition`, `.blurReplace`, `.modifier(active:identity:)`, the
`glassEffectID` morph (`MG-H`).

## Controls and looks — A / D / M

Rulings `LK-A`…, record §85 (C10). **Controls**: `Slider(value:in:step:onEditingChanged:)` —
`true` at the press or the first key of an edit, `false` at its end (the release,
a lost release ended by the next press, a close or a disabled gate; one pair per
gesture, SwiftUI's order — `LK-B`, `LK-Q`); `ColorPicker(_:selection:supportsOpacity:)` and
`ColorPicker(selection:supportsOpacity:label:)` over MetalUI's `Color`, a 48 × 24
well beside its label that opens a **drawn** panel on every platform — a
saturation–brightness square, a hue bar, an opacity bar, a swatch and a hex
field (165: not `NSColorPanel`; `LK-C`, `LK-D`); `ProgressView()` (the spinner,
sizes 32/16/10 by `controlSize`), `ProgressView(value:total:)` (a greedy 20-tall
bar; indeterminate when the value is `nil`), the `_ title:` and label /
current-value-label spellings, `.progressViewStyle(.automatic/.linear/.circular)`
on the view or a container (`LK-E`, `LK-F`, `LK-V`). Three accessibility roles
join `AccessibilityRole` (`.progressIndicator`, `.busyIndicator`, `.colorWell`; `LK-G`) — M.

**`labelsHidden()`** (any element group; D, divergences 1025–1026; `LB-A`, record §189, probe `swiftui-labels-hidden.swift`): a labelled
control's separate label — every `Picker` style, the checkbox and switch `Toggle`, `Stepper`, `ColorPicker`, `ProgressView`'s title — is removed from
layout with its gap and stays the accessibility label; an empty title keeps the gap (`ColorPicker("")` now too).
**Phases** (`GS-H`…`GS-K`, record §135, A): `phaseAnimator(_:trigger:content:animation:)`,
`phaseAnimator(_:content:animation:)` and `PhaseAnimator`, in both vocabularies. A transparent scope (no node, no identity
level) whose record lives in `AnimationStore` as `$phase<depth>`; the first phase is built with no animation call, then
(no trigger) `1, 2, 0, 1, …` forever, or (trigger) one run through the phases back to the first per change, each held for
its animation's duration, a nil animation snapping and the next step following at once. Reduce Motion is not changed
(unmeasured in SwiftUI, `GS-K`, human check GS3); an empty phase list traps.
**Animation**: `keyframeAnimator(initialValue:trigger:content:keyframes:)`,
`keyframeAnimator(initialValue:repeating:content:keyframes:)`, `KeyframeAnimator`,
`KeyframeTimeline`, `KeyframeTrack`, `LinearKeyframe`, `CubicKeyframe`,
`SpringKeyframe` (`duration:` required, 168), `MoveKeyframe`, `Spring`, `UnitCurve`
and `VectorArithmetic` (169; a zero-duration keyframe reads its target, 171);
`phaseAnimator` and `PhaseAnimator` (A; `GS-H`…`GS-K`). **Looks**: `Gradient`, `LinearGradient` and
`RadialGradient` (colours, stops or a `Gradient`; views, `ShapeStyle`-like `fill`,
`stroke` and `background` overloads in both vocabularies, rasterized on the CPU
through the image path with a one-texel strip fast path, no shader change —
`LK-J`), `.blur(radius:)` (per leaf, sigma = radius, the shadow pipeline in colour;
a GPU surface leaf is blurred offscreen, 167 retired; `LK-K`, `GF-A`) and `Material` (`ultraThinMaterial`
… `ultraThickMaterial`, `bar`) as `.background`/`fill` — a **tint over a real
backdrop blur** of what is already drawn beneath it, GPU surfaces included, on both
renderers (item C21, record §94: sigma 52 pt, rounded rectangle or ellipse, clip,
transform, opacity and transitions; the flat tint of `LK-L` remains for a path
fill, inside a CPU-rasterized `.shadow`/`.blur`/`.compositingGroup()` leaf and where
a renderer cannot blur; divergences 166, 245–248, Reduce Transparency 315; `BB-A`…`BB-T`); `Material.tint(in:)`
reads a material's tint as a `Color` (MetalUI-only, class M; C27, `MT-B`; a material takes
no colour, `MT-C`). Not built:
`AngularGradient`, `EllipticalGradient`, `Gradient.colorSpace(_:)`,
`.foregroundStyle(gradient)`, `.blur(radius:opaque:)`, a native
`NSColorPanel` route, a material that takes a colour or an opacity (`MT-C`), saturation lift — each a
named deferral (`LK-A`, `BB-I`).

**Liquid Glass** (user request 2026-10-23, item LG, not a plan task; record §153, rulings `LG-A`…`LG-V`, probe
`swiftui-liquid-glass.swift`; divergences 825-829): `glassEffect(_ glass: Glass = .regular, in shape: some Shape = Capsule())` on proposal
content and on `StyledElement` (A/D; **no `isEnabled:`, the SDK has none**), `Glass` (`.regular`, `.clear`, `.identity`,
`tint(_:)`, `interactive(_:)`; `Equatable`, `Sendable`, not `Hashable`, no initialiser), `GlassEffectContainer(spacing: Pixels?, content:)`
(shapes closer than `spacing / 2` merge by a smooth minimum, four members to a blob, 826), `glassEffectID(_:in:)`,
`glassEffectUnion(id:namespace:)`, `GlassEffectTransition` with `glassEffectTransition(_:)` (an opacity transition, no morph, 828),
`@Namespace`/`Namespace.ID` and `.buttonStyle(.glass)`/`.glassProminent` (`GlassButtonStyle`, `GlassProminentButtonStyle`). A glass is one backdrop record behind its content on both
renderers: the blurred backdrop under the fitted tint, a lens read from a sharp copy of the backdrop at the edge and a specular rim (the
look's lens and rim are MetalUI's own, 825); a `Path` shape, a CPU-rasterized `.shadow`/`.blur`/`.compositingGroup()` and a renderer that
cannot blur draw the flat tint (829), Reduce Transparency an opaque grey, `.interactive()` lifts the tint on a pressed control only (827). The
demo is `METALUI_GLASS_DEMO=1`. Human checks: group `LG`, unrun. Carried: the 1 px outer hairline, the morph, more than four members to a
blob, a real blur on a `Path` (`LG-Q`).

## Testing — M

`MetalUITesting` (a library product for test targets, portable; rulings
`HT-A`…, [`superpowers/2026-10-09-test-harness-decisions.md`](superpowers/2026-10-09-test-harness-decisions.md)):
`TestApp` and `TestWindow` run the real `App` and `Window` over
`HeadlessPlatform`/`HeadlessPlatformWindow`/`HeadlessWindowRenderer`, with a
simulated clock (`tick`, `advance(by:)`, `advanceFrames`, `runUntilIdle`, `runUntil`),
input by point and by element in XCUITest's names (`click`, `typeText`,
`scroll`, `drag`, …), accessibility queries (`element(label:)`,
`element(identifier:)`, `elements(role:)`, `TestElement`), laid-out frames
(`frame(ofID:)`), presentations answered at the seam (`respondToAlert`,
`chooseMenuItem`, `performToolbarItem`, the menu bar's `performMenuBarItem`,
`MenuEvaluation`; `HeadlessPlatform` options such as `presentsMenusNatively` and `showsMenuBarNatively` choose whether the platform or the window draws) and per-frame work counters (`FrameWork`) for benchmarks
that count work, and an input-method driver beside `typeText` (M; `IM-A`, record §102: `setMarkedText(_:selectedRange:)`, `commitMarkedText()`, `commitMarkedText(_:)`, `cancelMarkedText()`, `markedText`, `markedSelection`, sending the platforms' own composition events through `onInput`) and the clipboard read-backs (M; `CB-K`: `clipboardRepresentations`, `setClipboard(_:)`, `setClipboard(text:)`). SwiftUI tests UI out of process, so this is MetalUI-only.
How an app uses it: [`testing.md`](testing.md).

On macOS the separate library `MetalUITestingSnapshot` adds `TestWindow.snapshot() -> CGImage` and `snapshotPNG() -> Data` (the last presented frame through the Metal renderer, text included; `TestWindow.glyphAtlas` and `HeadlessWindowRenderer.lastAtlas` are the portable half; class M, ruling `HT-AB`, record §254).

A complete app that uses only this surface, with its own tests over `MetalUITesting`: [`Examples/Jotter`](../Examples/Jotter/README.md) (a separate package, no new API; record §136).

## Backends and infrastructure — M

`MetalUICore` (geometry, units — `Pixels`, `Length`, `Dimension` — colours,
`Appearance`, `ControlActiveState` (A), `LayoutDirection` (A; 1045)),
`MetalUILayout` (the layout kernel: `LayoutTree`, `ProposalLayout`,
`ProposedSize`, rounding — 77), `MetalUIPlatform` (`Platform`,
`PlatformWindow`, `WindowRenderer`, input events, the accessibility tree; the
platform-services seam, `SV-B`: `PlatformFileType`, `PlatformFileDialog`,
`FileDialogResultEvent`, `PlatformAlert`, `PlatformAlertButton`,
`AlertResultEvent`, `InputEvent.pointerExited`/`.fileDialogResult`/`.alertResult`,
`AccessibilityRole.popUpButton`/`.alert`),
`MetalUIScene` (`Scene` — with its per-instance `MUITransform` table,
`Scene.transforms`/`insert(_:…transform:)`, `GX-F` — the glyph atlas,
`FontKey`, `ImageTexture`),
`MetalUIRender` (the Metal renderer), `MetalUIAppKit` (the AppKit platform),
`MetalUIPrimitives`, `MetalUITextSystem`, `MetalUIText`, `MetalUIFreeType`,
`MetalUIHarfBuzz`, `MetalUIPortableText`, `MetalUISystemFonts`,
`MetalUIPath` (paths, strokes, exact-area coverage, blur — `package` API,
no product, imports nothing, `GX-B`), and
`MetalUIDemoContent` (the demo trees, importable by tests).

## Frame timing — M

`Window.frameTiming: FrameTiming?` (off by default), `FrameTiming` (a ring of `FrameTimingSample`s, `samples`, `last`, `framesRecorded`, `removeAll()`, `onFrame`, `onPresented`, `FrameTiming.now()`, optional `os` signposts under `com.metalui`), `FrameTimingSample` and `FrameInputKind`; the renderer seams `WindowRenderer.setPresentationObserver(_:)` and `setGPUTimeObserver(_:)` (`FrameTimingSample.gpuNanos`, the trace's `gpu` column, `FP-P`); the headless renderer's `reportsPresentation`, `deliverPresentations(at:)`, `reportsGPUTime` and `deliverGPUTimes(nanos:)`. MetalUI-only (`FP-A`..`FP-H`, record 222); guide [`frame-timing.md`](frame-timing.md).

## Block Markdown — M

`MetalUIMarkdown` (also re-exported by `MetalUI`; imports nothing, so it builds on Linux and Windows) parses the block structure of Markdown, such as a chat reply, into values. The parse is CommonMark 0.31 block structure as cmark-gfm reads it plus GFM tables, not SwiftUI's (SwiftUI has no block Markdown); link reference definitions, HTML blocks, task-list boxes, footnotes and math read as paragraph text (`BM-B`). A view for it comes in a later PR; today it is the model.

- `MarkdownDocument()`, `MarkdownDocument(parsing:)`, `append(_:)`, `blocks`, `version`. `append` re-parses only the last top-level block (plus the one above it while the text ends in a half-typed structure line, `BM-C`), so streaming a reply token by token costs the length of its last block, not of the reply; the result always equals parsing the whole text. A copy of a document shares the tail bytes until one copy appends.
- `MarkdownBlock` (`id`, `kind`): `id` is the block's ordinal among its siblings and never changes while the document grows, even when the block changes kind (`BM-D`). `MarkdownBlock.Kind`: `.paragraph(String)`, `.heading(level:text:)`, `.codeBlock(language:code:isClosed:)`, `.blockQuote([MarkdownBlock])`, `.list(ordered:start:tight:items:)`, `.thematicBreak`, `.table(alignments:header:rows:)`. Text is raw inline Markdown (a paragraph's lines are joined with `"\n"`); `MarkdownTableAlignment` is `.none`, `.left`, `.center`, `.right`.

- `MarkdownDocument.sourceTree(parsing:) -> [MarkdownSourceNode]` (`BM-N`, `BM-P`): the same block structure with each block's UTF-8 byte `range` (whole lines, terminators included; blank lines between siblings belong to neither) and a list's items as `.listItem(task:)` nodes (`task` is nil, false for `[ ]`, true for `[x]`/`[X]`; the box is removed from the first paragraph's text, and `.blocks` still reads it as text). `MarkdownSourceNode` is `kind`, `range`, `children`; `Kind` is `.paragraph`, `.heading`, `.codeBlock`, `.blockQuote`, `.list(ordered:start:tight:)`, `.listItem(task:)`, `.thematicBreak`, `.table`. For an editor that must write untouched blocks back byte for byte. It parses the whole text once and does not touch the streaming path.
- `markdownInlineRuns(_:) -> [MarkdownInlineRun]` (`BM-O`): inline Markdown as the runs `Text` shows (`text`, `bold`, `italic`, `strikethrough`, `code`, `link`), from `MetalUIMarkdown`, which now holds the inline parser.

Typical use: keep one `MarkdownDocument` per reply, `append` each streamed token, and render `blocks` (the last one changes; the rest are stable).

## Markdown views — M

`MarkdownView`, `MarkdownBlockView`, `MarkdownTheme` and the code highlighter hook (in `MetalUI`; record 235, rulings `BM-E`..`BM-J`) draw a `MarkdownDocument` as a stack of blocks, built from existing views. SwiftUI has no block Markdown, so this is MetalUI-only; the parse is cmark-gfm's block structure, and the inline styles are `Text`'s own Markdown (bold, italic, strikethrough, code, links).

- `MarkdownView(_ document: MarkdownDocument)` and `MarkdownView(_ source: String)`. Hold a document and `append` per token (O(token)), or pass the whole string: when a later string extends the earlier one only the added text is parsed. Equality is O(1) (the document's identity and version, the theme, the highlighter's identity), so `.equatable()` skips a settled reply. Each block is its own equatable component: a token changes the last block alone, in a transcript of 10 or of 200 replies alike (2 content evaluations).
- Code, bold, italic and strikethrough inside a link are drawn in a `MarkdownView` and a `MarkdownBlockView` (`BM-V`; code keeps its background, in the link colour), and the link stays one link to click and to VoiceOver. `Text` literals and `markdownInlineRuns` drop them, as SwiftUI's `Text`.
- `MarkdownView.markdownImageProvider(_:)` and `MarkdownBlockView.markdownImageProvider(_:)` (`MarkdownImageProvider`, `MarkdownImage`; `BM-S`): a paragraph that is one image `![alt](url "title")` is drawn by the provider's `AnyElement`, whose `@State` survives the stream; compared by identity; an image inside a sentence keeps drawing its alt text; with no provider (the default) an image is its alt text, as SwiftUI's `Text`.
- `MarkdownBlockView(_ block: MarkdownBlock)`: one block, public so an app can put blocks straight into its own `LazyVStack` (`ForEach(document.blocks, id: \.id) { MarkdownBlockView($0).equatable() }`).
- `.markdownTheme(_:)` with a `MarkdownTheme` **value** (fonts, heading fonts, code and quote and table colours, spacing, `codeWraps`, `tableScrolls`, `softBreak`, `showsCodeCopyButton`, `codeCopyButtonIdentifierPrefix`, `codeCaptionForeground`), never an environment key, so settled blocks stay replayable. `MarkdownSoftBreak` is `.space` (default) or `.lineBreak`. A table whose header cells are all empty is drawn without a header row or header rule (`BM-T`, record 540; GitHub draws an empty one). `codeCaptionForeground` colours a fence's language caption and its copy button's icon, the "Copied" checkmark included (`BM-W`, record 551); `nil`, the default, is `Color.secondary`. Set it with a `codeBlockBackground` the secondary grey does not read on.
- `.codeHighlighter(_:)` with a `MarkdownCodeHighlighter` (`highlight(code:language:isClosed:) -> [MarkdownCodeRun]`, a pure read, called once per changed fence and compared by identity); `MarkdownCodeRun` is a UTF-8 `range` and a `CodeStyle`. Code is cut into chunks of at most 32 lines, so streaming a long fence shapes the last chunk only. A highlighter that also conforms to `MarkdownIncrementalCodeHighlighter` (`highlight(code:language:isClosed:from:state:checkpointsAt:) -> MarkdownIncrementalRuns`, with `MarkdownCodeResumeState`, `MarkdownCodeCheckpoint`) is asked only for the last chunk's lines while a fence streams in, from the state it returned for that line start; `BasicCodeHighlighter` is one. Its `Palette` has eight further styles, `nil` by default (`BM-X`, record 552): `function`, `decorator`, `parameter`, `operator`, `selfReference`, `constant`, `escape`, `interpolation`; a `nil` one draws as without it, and setting any of them lexes more closely (parameter lists, members after a `.`, values inside strings).
- Links open through `\.openURL`; headings are accessibility headings (no level is published); a code block is an accessibility group named by its language. `showsCodeCopyButton` (default off, `BM-K`, record 240) puts a copy glyph (label "Copy code") over each fence's top trailing corner that writes the whole fence through `\.clipboard`, then shows a checkmark and the label "Copied" for 1.5 s (a press restarts it, `BM-L`, record 248). The button's help is "Copy code", "Copied" while the checkmark shows, and the wait draws no frame (`BM-U`, record 542). `codeCopyButtonIdentifierPrefix` (default nil) names each button `prefix + index`, the index counting code blocks only, in source order. **Not in v1:** text selection, a copy accessory closure, reference links, HTML blocks, task-list boxes. **Code wraps and tables do not scroll by default**: a horizontal scroller takes a vertical wheel for itself, so `codeWraps = false` / `tableScrolls = true` stop the transcript from scrolling while the pointer is over the block. Demo: `METALUI_MARKDOWN_DEMO=1`.

## Code buffer — M

`MetalUICodeBuffer` (also re-exported by `MetalUI`; imports only `Observation`, so it builds on Linux and Windows) is the text model behind a code view: all offsets are UTF-8 bytes (`CV-C`).

- `CodeBuffer(_ text:)`, `CodeBuffer(utf8:)` (O(n); invalid bytes become U+FFFD and set `hadInvalidUTF8`), `lineEnding`, `isReadOnly`, `version` (observable, +1 per edit event), `utf8Count`, `lineCount`, `snapshot()`.
- Editing: `replace(_:with:origin:)`, `transaction { }`, `replaceSelections(with:origin:)`, `undo()`, `redo()`, `canUndo`, `canRedo`, `breakUndoCoalescing()`, `undoByteLimit`. Typing and deletion coalesce into one undo step; undo restores the selections from before the step.
- Selections: `selections` (sorted, merged, observable), `primarySelection`, `select(_:reveal:)`, `revealSerial`. Edits move them (`CV-D`).
- Per-view selections (`CV-AV`..`CV-AX`, record 327): `CodeSelectionState(buffer:selections:)` is one view's selection (`selections`, `primarySelection`, `revealSerial`, `select(_:reveal:)`, and `replace`, `replaceSelections`, `transaction`, `undo`, `redo` made through it). `buffer.selectionState` is the default state the buffer's own selection API forwards to. The buffer holds states weakly and moves each over every edit: the state that edits keeps the caret after typed text, any other state follows the text (a caret at an insertion point moves after it, a range the edit touches collapses to a caret); undo and redo put the step's selections into the state that called them; typing in two states is two undo steps. The view wiring is `CodeView.selectionState(_:)` (`CV-AY`, `CV-AZ`, record 329): `CodeView(buffer:decorations:).selectionState(state)` gives that view `state`'s caret, range, reveal (`state.select(_:reveal:)` centres only the views of that state), copy, find, undo target and `CodeTextAnchor.caret`, and an edit made in either view moves the other's caret without scrolling it. A view without the modifier uses `buffer.selectionState` (so two such views still share one caret) and costs exactly what it did; giving a view another state reveals nothing. A new split is `CodeSelectionState(buffer: buffer, selections: source.selections)` plus a copy of the scroll position. An edit made through another state ends and commits a view's marked text. Primary and batching (`CV-BE`, `CV-BF`, record 333): `primaryIndex` and `primarySelection` (`selections[primaryIndex]`), `setSelections(_:primary:)`, `selectionLimit` (10,000), `replaceSelections(withEach:origin:)` on the state and the buffer; assigning `selections` makes the first element primary; a multi-selection edit is one batched edit (every state moved once) and multi-caret typing is one undo step that restores every selection and the primary.
- Outside edits: `applyExternalEdits(_:expectingVersion:)` (highest range first, off the undo stack, throws `CodeBufferError`) and `applyExternalReplacement(_:expectingVersion:)` (a line diff for a reload). Undo steps an external edit touches are dropped (`CV-F`).
- The stream: `makeEditCursor()`, `CodeEditCursor.drain()` giving `CodeEditBatch.edits` or `.resync`, `map(_:from:bias:)`. A `CodeEdit` carries the replaced byte and scalar ranges, tree-sitter points and the new text, in pre-edit coordinates.
- `CodeSnapshot` (O(1), `Sendable`): `text`, `text(in:)`, `utf8(in:)`, `line(_:)`, `lineRange(_:)`, `offset(of:)`, `point(at:)`, scalar and UTF-16 conversions, `longestLineScalars`, `ranges(of:options:limit:)`.

Typical use: keep one `CodeBuffer` per open file; make an edit cursor and `drain()` it when `version` changes (an autosave, a CRDT feed); hand `snapshot()` to a background parser; apply an agent's patch with `applyExternalEdits(_:expectingVersion:)`; search with `snapshot().ranges(of:options:limit:)` when the query changes.

## Code view — M

`CodeView(buffer:decorations:)` draws a `CodeBuffer` as one leaf element, **editable by default** (`CV-J`, record 227; editing `CV-W`..`CV-AD`, record 228): a gutter of line numbers, syntax colours and tints, mouse selection (character, word, line) and copy, its own vertical and horizontal scrolling, and a two-frame line-layout cache, so open and scroll cost the visible rows at any file size (100 000 lines open shaping one screenful). Modifiers: `font(family:size:)` (the system's monospaced face by default), `showsLineNumbers(_:)`, `tabWidth(_:)`, `scrollState(_:)`, `onScroll(_:)`, and for editing `codeViewEditable(_:)`, `indentUsingSpaces(_:)`, `codeCaretBlink(_:)`, `onGutterBarClick(_:)` and `gutterBarContextMenu(_:)`. A `CodeStyle` may carry an `underline` (`CodeUnderline`: a straight line in a `Text.LineStyle.Pattern`, or `.wavy` for a diagnostic's squiggle; the highest layer wins per stretch; an empty range draws one character, at a line's end one space past the last glyph, `CV-AM`, `CV-AN`, record 271). It sizes to its proposal, ignores the layout direction (the gutter stays left), and publishes one `.textArea` accessibility node whose value is the visible rows (capped at 64 KB, built only while a client is active; no selection range, a named limit).

- `CodeDecorations(buffer:)` holds everything drawn over the text, and follows the buffer's edits itself in O(log n): `theme` (`CodeTheme`), `register(_:)` (`CodeStyle`: a foreground and/or background colour, an underline, and `italic: Bool?` and `weight: Font.Weight?` drawn with the font's real faces, `CV-BY`, record 397: `nil` keeps the layer below's, `false` and `.regular` turn the face off, a family without the face keeps its upright or regular one, and a view that sets none pays nothing) giving a `CodeStyleID`, `setHighlights(_:in:layer:asOf:)` with `CodeStyleRun`s (UTF-8 byte ranges) per `CodeHighlightLayer` (`annotations` under `syntax`, `semantic`, `diagnostics`; a later layer's foreground wins, backgrounds paint in order), `invalidateHighlights(in:layer:)`, `setLineDecorations(_:asOf:)` with `CodeLineDecoration`s (a gutter bar and a tint over buffer rows), and `highlightProvider` (a `CodeHighlightProvider`, asked after the frame for the rows shown that are unknown or stale, once, never inside a phase). Anything given `asOf` an older buffer version is mapped forward through the edits since.
- Virtual rows (`CV-S`): `setVirtualRows(_:asOf:)` with `CodeVirtualRow`s anchored `.before(line:)` or `.after(line:)` a buffer row: `lines`, per-line `styleRuns`, `gutterBar`, `background` and a `CodeGutterMarker` (text and colour in the number column), or `CodeVirtualRow.filler(_:at:)` for blank rows that keep the two sides of a side-by-side diff aligned. They are not text of the buffer (no line number, not selectable or copyable), scroll with it and follow its edits; `virtualLineCount` reads how many lines are shown.
- Scroll sync (`CV-T`): `CodeScrollState` (`@Observable`, `position: CodeScrollPosition(row:x:)`, the row a display row plus a fraction, `x` in points) shared with `scrollState(_:)`; `onScroll(_:)` is called after a frame in which the view scrolled itself; an assigned `position` scrolls the view without being reported back, so two views that set each other's `position` from `onScroll` do not echo.
- Geometry (`CV-AJ`, `CV-AK`, record 270): `CodeViewGeometry` shared with `geometry(_:)` answers for the last drawn frame, in view-local points (the space of `onContinuousHover(.local)` and `PopoverAttachmentAnchor.rect(.rect(r))`) and that frame's `version`'s offsets: `hit(at:)` is a `CodeHit` (`offset`, the nearest boundary a press places; `character`, the grapheme under the point; `row`; `region` `.text`/`.pastLineEnd`/`.virtualRow`/`.gutter`), `rects(for:)` one rectangle per shown row segment, `caretRect()`, `visibleRows`, `scrollRow(forLine:) -> Int?` and `line(forScrollRow:) -> Int?` (`CV-BM`: convert `CodeScrollPosition.row`, which counts shown display rows, and a buffer line; sync two views by line, not by row). Stale between an edit and the next frame; map older offsets with `CodeBuffer.map`.
- Text click (`CV-AL`, record 281): `onTextClick(modifiers: = .primary) { (hit: CodeHit) in }` (⌘ on Apple, Ctrl elsewhere) runs when a press lands on the text of a buffer row with exactly those modifiers held (shift-⌘ does not match), for go to definition; the press moves no caret, changes no selection and starts no drag. A press past a line's end, on a virtual row, in the gutter or with other modifiers is a normal click.
- Text anchors (`CV-AQ`, `CV-AR`, record 282; chained `CV-BC`/`CV-BD`, record 332): `popover(isPresented:attachmentAnchor:arrowEdge:content:)`, `popover(item:attachmentAnchor:arrowEdge:content:)` and `suggestionOverlay(isPresented:attachmentAnchor:edge:alignment:spacing:content:)` on `CodeView`, with a `CodeTextAnchor` (`.caret`, or `.range(r, asOf: version)` in UTF-8 offsets of that version, mapped through the edit log) that has no default. The view resolves it in the frame (the caret rectangle or the range's first shown row segment, an empty rectangle at the nearest visible edge when it is off screen), so the presentation follows typing, edits and scrolls within a frame; a press on the anchored text dismisses a popover and places the caret. A suggestion overlay takes no keys: `onKeyPress` on the view sees ↑ ↓ Return Tab Esc and typed characters before the view edits (`.handled` consumes), and an open popover takes Escape first. Any number chain directly on the view, in either order (`codeView.suggestionOverlay(...).popover(item:...)`; the spellings are on the framework protocol `_CodeTextAnchoring`, which the view and a presentation over it conform to), each at its own anchor; a `.frame` or `.onKeyPress` between two ends the chain. With a popover and an overlay open, the first Escape dismisses the popover and the second reaches `onKeyPress`; only a popover holds the text hover's grace.
- Text hover (`CV-AS`, record 283): `onTextHover(delay: = .milliseconds(500)) { (phase: CodeHoverPhase) in }` reports `.active(hit)` once after the pointer has rested on the text of a buffer row for `delay`, `.moved(hit)` at once when it moves onto another character while active, and `.ended` when the hover ends: the pointer leaves the text or the view, a press, a key or typed text, an edit of the buffer, a wheel scroll, Escape. Moving before the delay restarts it with no callback. With a text-anchored popover of the view open, `.ended` is held 150 ms after the pointer leaves the text, and for as long as the pointer is inside the popover. The delay and the grace use no display link and the callback runs outside a frame, so it may write state; a view without a handler does nothing.
- `select(_:reveal: true)` on the buffer centres the head's display row in every view showing it (`CV-V`).
- Editing (`CV-W`..`CV-AD`, record 228): the view is a text target in the window, so the keys, the clipboard, the input method and the mouse reach the live `CodeBuffer` from input and every edit is one `replaceSelections`/`replace` with an `origin` (typing, paste, deletion), undone with `buffer.undo()` (⌘Z, ⇧⌘Z, ⌃Y off Apple) which restores the selections. Keys: arrows by grapheme, word (⌥ on a Mac, ⌃ elsewhere), smart Home/End, document ends, Page Up/Down (the caret moves), Shift extends, delete by grapheme, break, word and to line start, Return with the file's line ending and the line's indent, Tab/Shift-Tab (a tab, or spaces to the next stop with `indentUsingSpaces(true)`, or the indent of every selected line), ⌘A, ⌘C/X/V (with nothing selected, copy and cut take the whole line with its break; paste is normalised to the buffer's line ending). Control-Tab leaves the view; Tab into it selects nothing. `codeViewEditable(false)` (or `buffer.isReadOnly`) selects, moves the caret and copies but edits nothing and leaves Tab to move focus.
- Inactive selection (`CV-BB`, record 331): `CodeTheme.inactiveSelection` is the selection colour while the view is not the focused element of a key window (another split has the focus, or the window is not key); default #DCDCDC light and #464646 dark, AppKit's unemphasized selection. `selection` otherwise.
- Find (`CV-AE`, record 229): the find bar is the app's. It runs `buffer.snapshot().ranges(of:options:limit:)` when the query changes and assigns the result to `decorations.findMatches` (UTF-8 offsets, sorted, disjoint), optionally `decorations.currentMatch` (an index). The view paints the matches as a background under the selection in `CodeTheme.findMatch` and the current one in `CodeTheme.currentFindMatch`, visiting only the shown rows' matches however many there are, and keeps them in place through edits (a match an edit touches is dropped; `currentMatch` follows or becomes `nil`). ⌘G and ⇧⌘G (⌃G and ⌃⇧G off Apple) select the next or previous match with wrap and centre it in every view of the buffer; the key is not claimed while there are no matches, so the app's own binding still sees it. `CodeTheme.currentLine` (default `nil`) tints the caret's row. A typical bar: `onChange(of: query) { decorations.findMatches = buffer.snapshot().ranges(of: query, options: .caseInsensitive, limit: 10_000) }`, with the bar's Return calling `buffer.select(decorations.findMatches[i], reveal: true)` for the match it wants.
- The input method: marked text is drawn at the caret (underlined, the selected clause doubly) and **never reaches the buffer or its edit stream until committed**, so `version` does not move while composing; the candidate window follows the caret. The caret blinks twice a second while the view is focused (`codeCaretBlink(.off)` for a solid one) at the cost of two frames a second and no display link. A drag past the view's edge scrolls and extends the selection at a speed that grows with the distance.
- Gutter bars (`CV-AB`): `CodeLineDecoration` and `CodeVirtualRow` take a `tag: UInt64?`; `onGutterBarClick { (hit: CodeGutterHit) in }` runs when a bar is pressed and `gutterBarContextMenu { hit in Button(...) }` builds the context menu for it, each handed `CodeGutterHit(lines:tag:source:displayRow:)` (`lines` the whole bar's buffer lines, or a virtual row's anchor line; `source` `.lineDecoration` or `.virtualRow`). The bars of virtual rows (a diff's removed lines) are hit like any other. A press in the gutter off a bar selects the line.
- Reading decorations back (`CV-AT`, record 284): `decorations.highlights(in:layer:)` answers the `CodeStyleRun`s a layer stores over a byte range (clipped, in order, offsets of the buffer's current version; `style(_:)` resolves an id), and `paintedRuns(in:)` the merged `[CodePaintedRun]` (`range`, resolved `CodeStyle`) `CodeView` paints there, from the paint path's own per-line styling, so a test can assert "bytes 0..<3 are painted with the keyword colour". Read-only, no cost when unused.
- Reading a row's decoration back (`CV-BZ`, record 402): `decorations.paintedLineDecoration(row:)` answers the `CodePaintedLineDecoration` `CodeView` paints on a buffer row, merged across owners by the paint path's own resolution: `background`, `gutterBar` (`CodePaintedGutterBar`: `color`, the whole `lines` span, `tag`, `owner`), `gutterMarker` and `changeBar`, each with the name of the owner that won it (`nil` for the default owner; the owners can differ per field), `nil` when nothing paints there. Rows are buffer rows (virtual rows and a folded header's merged marker are not read back). Read-only, no cost when unused.
- Reading virtual rows back (`CV-CA`, record 405): `decorations.paintedVirtualRows(at: .before(line: n))` (or `.after(line: n - 1)`, the same gap) answers the `[CodePaintedVirtualRow]` painted there in display order (lower priority first): `lines`, `background`, `gutterBar`, `gutterMarker`, `tag`, and the `owner` name (`nil` for the default owner). Read-only, no cost when unused; a read schedules no frame.
- Gutter tooltips (`CV-BT`, record 370): `gutterHelp { (hit: CodeGutterHit) -> String? in }` answers the tooltip of a bar or marker under the pointer (the view's model-driven `.help`, in input only); other points fall back to the view's own `.help`, if any.
- Owner-keyed highlights (`CV-BV`, record 373): `setHighlights(_:in:layer:asOf:owner:)` and `highlights(in:layer:owner:)` give a named `CodeDecorationOwner` a sub-layer of its own in each layer, so a language server's and a plugin's underlines coexist. Sub-layers merge by (layer, priority, name), the higher priority winning each field with no blending; a named owner's runs are push-only and always valid (the provider is never asked for them) and follow edits; `removeDecorations(of:)` drops them in every layer. No named owner, no cost.
- Decoration owners and gutter markers (`CV-AO`, `CV-AP`, record 272): `setLineDecorations(_:asOf:owner:)` and `setVirtualRows(_:asOf:owner:)` take a `CodeDecorationOwner("lsp", priority: 5)` (default `.default`; owners are told apart by name), `removeDecorations(of:)` clears only that owner's. Where owners overlap the higher priority wins each of tint, gutter bar (with its tag) and marker, with no blending (ties: the later name); virtual groups at one gap sit in ascending priority, so a diff's removed lines come before a diagnostic's note. `CodeLineDecoration(lines:gutterBar:background:gutterMarker:tag:)` marks buffer rows in the gutter; the marker draws in a lane two space advances wide at the gutter's left. `gutterMarkerLane(_:)`: `true` reserves the lane from the first frame (the text never moves), unset reserves it once any owner has given a marker and keeps it (the text moves once), `false` has no lane and a marker replaces its row's number. A press on a marker is `CodeGutterHit(source: .gutterMarker)` with the row, tag and `owner` (`nil` for the default owner) in `onGutterBarClick` and `gutterBarContextMenu`. A set costs time linear in the owners' runs and groups, an edit O(log n) per owner, a frame no merge.
- Change lane (`CV-BS`, record 375): `CodeLineDecoration(lines:changeBar:)` takes a `CodeChangeBar` (`.added(Color)`, `.modified(Color)`, `.deletedAbove(Color)`, the last drawn as a triangle at the row's top edge) shown in a 4 pt lane between the line numbers and the fold chevrons, beside `gutterBar`; the lane appears once any owner gives a change bar and stays, `CodeView.changeLane(true)` reserves it from the first frame, `changeLane(false)` removes it and the bars. A press is a `CodeGutterHit` with `source: .changeBar` (`Source` may gain cases: switch with `default`), the run of rows with the same bar and tag, the tag and the owner.

Typical use: one buffer and one decorations object per open file; give highlights from a provider or a background parse, authorship as `annotations` highlights, a diff as line decorations plus virtual rows for the removed lines, and sync two views with `onScroll`. Demo: `METALUI_CODE_DEMO=1 swift run MetalUIDemo` (a generated 100 000-line file with all of it). No guide yet (a guide needs compiled mirrors in `MetalUITestingTests`); the doc comments are the reference.
- Selection helpers (`CV-BJ`, record 346): on `CodeSelectionState`, `addNextOccurrence(limit:)` (⌘D: a caret selects its word, later calls add the next whole-word match, a selection adds its next exact match; wraps, skips what is selected, the new one is primary), `skipToNextOccurrence()`, `selectAllOccurrences(limit:)`, `addCaret(lineDelta:tabWidth:limit:)` (the primary's visible column, graphemes and tabs, kept across short lines, skipping rows a registered `CodeFoldState` hides) and `collapseToPrimary()`. Each is a selection write (no undo step) and reveals the primary with the least scroll; the `Bool` is `false` only when the limit stopped it.
- Folds (`CV-BL`, record 343): `CodeFoldState(selectionState:folded:)` in `MetalUICodeBuffer` holds folded line ranges (0-based; `lowerBound` is the shown header, `lowerBound+1..<upperBound` hidden; nested allowed): `folded` (get/set, normalised), `foldableRanges` and `setFoldableRanges(_:asOf:)` (ranges computed at an older buffer version are mapped through later edits, dropped when unmappable), `fold`/`unfold`/`toggle` (return whether anything changed), `unfold(containing:)`, `unfoldAll`, `isHidden(line:)`. The buffer moves it over every edit by line deltas (an edit inside a folded body keeps the fold; one crossing a boundary or breaking the header line opens it; undo never re-folds); `fold` moves carets out of hidden rows; explicit selection writes (and undo/redo restores) open the folds hiding a selection end, edits never do. `CodeGutterMarker(_:color:severity:)` gains `severity` (default 0). The view layout is `CodeView.foldState(_:)` (`CV-BM`, record 354): hidden rows are not built or counted, the scroll position is in shown rows, a folded header ends in a `⋯` whose press unfolds (`CodeHit.foldedLines`, `CodeViewGeometry.foldPlaceholderRect(line:)`; the region stays `.pastLineEnd`), up/down/left/right step over hidden rows, the header shows the strongest hidden `CodeGutterMarker` (by `severity`, owner priority, earlier row) and an accessibility button `fold-placeholder-<line>` exists while accessibility is collected.
- Marker lane width (`CV-BU`, record 372): `CodeView.gutterMarkerLane(width:)` sets the lane's width in space advances (clamped 1...16, default 2, so unchanged views are byte-identical) and reserves it; markers stay centred, are clipped to the lane, and a press anywhere in the lane hits the marker.
- Fold chevron lane (`CV-BN`, record 358): `CodeView.foldGutter(showsOnHover:onToggle:)` reserves a lane of two space advances between the line numbers and the text (only with `foldState`), with ▾ on every line that starts a `CodeFoldState.foldableRanges` entry (open ones drawn only while the pointer is over the gutter) and ▸ on a folded one (always shown); a press toggles the innermost range starting on the line, calls `onToggle(line)` and is not an `onGutterBarClick`. `CodeViewGeometry.foldChevronRect(line:)` is the line's cell; the accessibility buttons are `fold-chevron-<line>` (value `expanded` or `collapsed`).
- Snippets (`CV-BP`, record 376): `CodeSnippet(text:tabStops:)` and `CodeSnippet(parsing:)` in `MetalUICodeBuffer`; `text` plus `tabStops: [CodeSnippet.TabStop]` (`index`, UTF-8 `range`, nested or disjoint, ordered by start; index 0 is the final stop). `init(parsing:)` reads LSP/TextMate syntax and never throws: `$n`, `${n}`, `${n:default}` (nested), `\$ \} \\`, `${n|a,b|}` (first option), variables as their default or nothing, transforms dropped, malformed text literal, a `$0` appended when absent, mirrors of an index sharing its first non-empty default. The session that inserts and walks them is a later PR.
- Snippet sessions (`CV-BQ`, `CV-BR`, record 377): `CodeSelectionState.insertSnippet(_:replacing:indentUnit:)` inserts a `CodeSnippet` in place of a range as one undo step and starts a session at its first placeholder (the selections become that placeholder's ranges, every mirror of it); `isSnippetActive` (observable), `nextSnippetPlaceholder()` and `previousSnippetPlaceholder()` (selection writes, `false` when no session or at the first stop), `endSnippet()` (keeps the selections). Lines after the first take the insertion line's leading whitespace, and each of their leading tabs becomes `indentUnit`, or when `nil` the unit of the `CodeView` showing the state (its `tabWidth` spaces under `indentUsingSpaces`). In a `CodeView`, Tab and ⇧Tab step the placeholders (⇧Tab at the first outdents), Escape ends the session (then collapses several selections), after `onKeyPress`; the session ends on a selection outside every placeholder or an undo of the insertion. `CodeTheme.snippetPlaceholder` tints the non-current placeholders (`nil`: none).
