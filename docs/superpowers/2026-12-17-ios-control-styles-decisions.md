# iOS control styles (stage 3) — decisions

Rulings for the iOS look of the controls Foil and Alloy use. Prefix `UC-`. Spec:
`specs/2026-12-17-ios-stage3-control-styles.md`; plan: `plans/2026-12-17-ios-stage3-control-styles.md`. Branch
`ios/control-styles` from `mobile` at `8826425a`. Each task fills in only its own section; the divergences, rules and human
checks each section lists are placed by the closeout task, not by the task that rules.

**Next unused id: `UC-M`.** (`UC-C` to `UC-L` are reserved by the spec's §3; a section below is empty until its task lands.)

## UC-A — one `PlatformInterfaceTraits` crosses the platform seam, and controls ask `usesTouchStyles` (class M)

`PlatformWindow.interfaceTraits` (`.desktop` by default) and `onInterfaceTraitsChange` (ignored by default) say what a window
is shown on: an `Idiom` (`.desktop` or `.touch`), whether its width is compact, and the system's text size (twelve cases, one
per `DynamicTypeSize`). `Window` copies it as it copies `scenePhase` (`UK-C`): a guarded `didSet` marks the window dirty, the
platform's handler is installed with the others, and the root environment is stamped **only when the traits are not
`.desktop`**, so a desktop frame does no new work. The stamp writes the internal custom key `InterfaceTraitsKey` (a
`.value(traits)` reading, so a retained subtree's fingerprint sees a change; no field of the 38-field fingerprint or of `Frame`
is added) and the public `dynamicTypeSize` when the app has left it at `.large`.

A control asks `environment.usesTouchStyles` where it resolves its style, and nowhere else; on `false` it runs today's code. There
is no `#if os(iOS)` in `Sources/MetalUI`: `HeadlessPlatformWindow.Options.interfaceTraits` and `TestWindow.setInterfaceTraits(_:)`
show any look on macOS, and only `MetalUIUIKit` is compiled for iOS alone. `UIKitWindow` answers `.touch`, the size class from
`traitCollection.horizontalSizeClass` and the text size from `preferredContentSizeCategory`, and reports a change of either
through `registerForTraitChanges`.

Rejected: `#if os(iOS)` in each control (untestable on macOS), a global theme switch (two windows in one process would share
it), a public `.controlIdiom(_:)` modifier (nobody asks; it can come later over the same key), styles the app installs (the
user decided the iOS look is the default), real UIKit controls hosted in the view (clipping, opacity and retained replay are
left behind; used for menus alone, `UC-D`).

Cost: no stored property on `Frame`, `Handlers` or a pinned element; a desktop window's idle frame asks and allocates what it did
(`aDesktopFrameCostsWhatItDid`).

A trait change rebuilds an `.equatable()` occurrence whatever reading the stamp writes (retained trace: a `serial` miss), so
`theStampReachesARetainedSubtree` shows the stamp reaching a retained subtree but cannot tell a constant reading from the
real one; the desktop stamp's condition is likewise not visible to a cost pin, since an environment write allocates nothing
(`scenePhase`'s note, `UK-C`).

**Owes:** divergence 1175 (the default accent is not systemBlue) with Task 3; a row for `PlatformInterfaceTraits` and the two
`PlatformWindow` requirements in `docs/migration.md` (defaulted requirements, as `UK-C`'s); the prefix row in
`docs/rules/decision-prefixes.md`; the three new public types' inventory rows (`PlatformInterfaceTraits` and its two nested
enums, `HeadlessPlatformWindow.Options.interfaceTraits`, `TestWindow.setInterfaceTraits`).

## UC-B — the accent stays `.tint` or the theme's; fills and greys are iOS's own translucent values (class M)

The accent is `.tint`, else the theme's `.accent` token (`controlAccent`), so a themed app keeps its colour; SwiftUI's default is
systemBlue and MetalUI's default theme is not (divergence 1175, owed with `UC-F`). Fills and greys are one internal
`TouchPalette`, translucent so they work over any background, each half read from a probe arm:

| `TouchPalette` | Light | Dark | Read from |
|---|---|---|---|
| `controlFill` (bordered button) | #787880 at 0.16 | #787880 at 0.32 | `IOS-K4` |
| `trackFill` (segmented track, stepper) | #767680 at 0.12 | #767680 at 0.24 | `IOS-K10`, `K12` |
| `sliderTrack` | black at 0.10 | white at 0.10 | `IOS-K11` |
| `switchOff`, `disabledLabel` | #3C3C43 at 0.30 | #EBEBF5 at 0.30 | `IOS-K2` |
| `switchOn` | #34C759 | #30D158 | `IOS-K1` |
| `selectedSegment` | #FFFFFF | #5A5A5F | `IOS-K10` |
| `destructive` | #FF383C | #FF4245 | the `IOS` colours |
| `tintedFill` | tint at 0.18 | tint at 0.18 | `IOS-K8` |

A switch that is on is the tint when one is written, else `switchOn`, as in SwiftUI. `TouchPalette.borderedMetrics(_:)` is the
bordered control padding of spec §3.4 (mini and small 10 by 5 with the small label, regular 12 by 7, large and extra large 20
by 15), shared by buttons and toggles. Each colour is a `Color(light:dark:)` pair, so it follows the window's scheme and
nothing else.

## UC-C — on touch the text styles take iOS's sizes and the default font is `.body` (class A; spec §3.1)

`resolveTextStyle`, the one resolution every text element calls in layout and in paint, asks `environment.usesTouchStyles` once.
On a desktop window it runs today's code (a missed custom-key lookup and one branch: no allocation, no element request). On a
touch window **the default font is `.body`, whatever the `controlSize`** (`IOS-F3`: 17 at all five sizes, where macOS has 9, 11
and 13), and the chosen font goes through `touchFont`: a `.textStyle` becomes the system face at `TouchTextStyles.pointSize` for the
environment's `dynamicTypeSize`, keeping its design, weight override and italic; **a `.headline` with no weight of its own is
semibold** (`IOS-F5`, macOS's is bold) and `caption2` is regular (macOS's is medium). The table is one flat array of 12 rows
(`DynamicTypeSize`, `.xSmall` to `.accessibility5`) by 11 columns (`IOS-F1`), measured on iPad, iOS 27.3, two identical runs; a lookup
allocates nothing. `.system(size:)` does not scale, as in SwiftUI (`IOS-F2`); `.custom(_:size:)` stays fixed, where SwiftUI scales it
with body (divergence 1176). A symbol's size follows, since `SymbolImage` resolves through the same function. `dynamicTypeSize` is
the window's system text size unless the app wrote one (`UC-A`), so no new retained-key field is needed: a trait change reaches an
`.equatable()` occurrence through the stamp (`aTextSizeChangeRelaysOutRetainedText`).

**Not changed, and native on iOS anyway:** text drawn with a bare `EnvironmentValues()` (`MenuPanel.swift:73`, `AlertPanel.swift:54`)
keeps the desktop font; the drawn menu panel and alert are not shown on iOS (`UC-D`, `UK-I`). `Text.fontSize` and its siblings read
back the macOS number, having no environment (divergence 1177).

Cost: a desktop window's frame asks the requests and allocates what it did (`theDesktopTextCostsWhatItDid`: 6 element requests, 967
allocations on `d4d9ee3f`, equal with `dynamicTypeSize` at `.accessibility3`).

**Owes:** divergence 1162 retired (Dynamic Type), 1176 (a custom font does not scale), 1177 (the readbacks give the macOS number).

## UC-D — native menus (spec §3.2)

## UC-E — list rows and disclosure groups (class A; spec §3.3)

A content `List` on a touch window draws SwiftUI's iPad sidebar look. `ListRowMetrics` (`.desktop`, `.touch`) holds the numbers
`ListRowChrome` used to hold as statics; the engine reads the idiom once, in `ListContentEngine.requestLayout`, and `whileActive`
sets the value (and `isTouch`, and `rowToggles`: the list has no selection) for the group rows built under it.

| | Desktop | Touch (`IOS-L4`, `L5`) |
|---|---|---|
| row height, at least | 32 | 52 |
| label x, depth 0 | 16, or 25 in a hierarchy | 32 |
| indent per level | 12 | 20 |
| selection | radius 8, inset 10 | capsule (half the row's height), inset 16 |
| chevron | leading, 13-point cell | trailing, a 44-point cell ending at the capsule's edge |

A group's row on touch is the label, a `Spacer` and the chevron cell (`TouchDisclosureChevron`: the accent colour, white over a
selected row), the content stopping 16 points short of the trailing edge (`ListRowChromeLayout.trailing`). A press on the cell
toggles (a press with ⌥ cascades, as on the desktop) and a press elsewhere is the list's and selects; **in a list with no
selection the whole row toggles**, written as an `if`/`else` of two builder branches so a row-level click exists only where
there is no selection press to swallow. The chevron stays hidden from accessibility, the row's triangle being the client's way
in (`OG-F`).

**Departures from the plan.** (1) A touch list's groups are flattened by `touchListFlattenBody`, a copy of
`lazyTreeFlattenBody` in `TouchListRows.swift`, entered by one check at the top of the desktop's: a branch or a nested `?:` inside
the desktop's function cost a desktop list allocations a group. (2) `ListRowChromeLayout` keeps three words (`topInset` and
`trailing` are `Float`s): a fourth `Double` cost an allocation a row; the selection's inset and capsule flag ride on the row's
`ListRowGeometry`, not its closures' captures. (3) **A standalone `DisclosureGroup` on touch (`IOS-D`: accent label, trailing
chevron) is not built**: every way of choosing its row inside `DisclosureGroupBody` (an `if` in `header`, in `content`, a stored
`Bool`) moved the desktop list's allocation pin or the outline identity tests; it is carried. (4) An `OutlineGroup` inside a touch
`List` keeps the desktop label row (the outline index calls `listHeader` itself, `OutlineIndex.swift`). (5) `lazyNested` stayed
`private`; the touch copy calls `lazyNestedTable`.

**Cost.** The desktop twin (`theDesktopListCostsWhatItDid`: 100 rows, every fifth a group of two, one selected, a 260 by 400 window,
`SWIFT_DETERMINISTIC_HASHING=1`) asks 28 element requests idle and 29 for a scroll step and at most 17588 and 35631 allocations,
the base `d4d9ee3f`'s values (measured here: 17603 and 35668 on the way, then 17588 and 35631 once the standalone group's branch
was dropped; the branch's HEAD before the task measured 17568 and 35596).

**Owes:** divergences: a touch list's `OutlineGroup` and a standalone `DisclosureGroup` keep the desktop row (above); the chevron
colour unselected (the accent) is not measured; a row with an accessibility-size label keeps its capsule (a half-height radius).
Human check: a selected group row beside SwiftUI's on an iPad.

## UC-F — buttons (class A; spec §3.4)

On a touch window every `Button` whose style is a built-in look but glass is drawn by `TouchButtonStyle`, an internal `ButtonStyle`
handed to `Button`'s custom-style path (`requestCustomLayout`), so the click, the focused Space, the keyboard shortcut, the
focus ring and the caller's own decoration are the ones the built-in chrome has (`aTapPressesAndFires`, `theShortcutStillFires`,
`aCallersBackgroundSurvives`). The desktop path gains one branch and no stored property on `Button`; `ButtonLook` and
`ResolvedButtonStyle` gain `.automatic` (`DefaultButtonStyle.look`), resolved at the top of `requestLayout`: to `.bordered` on a
desktop window and to `.borderless` on touch, so an explicit `.bordered`, `.plain` or custom style is never replaced. The
look's inputs (enabled, accent, tint, a foreground style written above, control size, a font written above, the border shape)
are read once at layout into the style's fields, so `makeBody` is pure.

| Look | Padding (h by v) | Label | Fill | Shape |
|---|---|---|---|---|
| automatic, `.borderless`, `.link` | none | accent | none | none |
| `.plain` | none | inherited | none | none |
| `.bordered` mini, small | 10 by 5 | 15 pt (`.subheadline`), accent | `controlFill`, or `tintedFill` under a tint | capsule |
| `.bordered` regular | 12 by 7 | accent | same | capsule |
| `.bordered` large, extra large | 20 by 15 | accent | same | capsule |
| `.borderedProminent` | as bordered | white | accent (the tint) | capsule |

**The label colour is the nearest writer's** (`swiftui-ios-label-colours.swift`): a `.foregroundStyle` on the label, the button or a
container beats the look, the role and the tint, and replaces prominent's white; it is read from the environment's
`foregroundStorage`, so a style written above the button is a colour and nothing else is. With none written, `role: .destructive`
makes the label `TouchPalette.destructive` on automatic and bordered and the **fill** red on prominent (the label stays white); `.plain`
ignores the role. Disabled with none written: the label is `disabledLabel`, a bordered fill stays and a prominent fill becomes
`controlFill`; disabled with one written: automatic keeps the full colour and bordered and prominent draw it at 0.75. The built-in
0.5 fade is not used: `Layout.Inner.custom` gains `fades`, true for every style but `TouchButtonStyle`, so a caller's custom style
still fades on touch. A caller's `.font` (on the button, its label or a container) beats the small label of `.mini` and `.small`
and the padding does not change with it; the padding is a padding, so a button grows with Dynamic Type. `.buttonBorderShape`
decides the shape (`Capsule` unless a rounded rectangle is asked for). `.glass` is unchanged. A `Menu` and a menu `Picker`
have no indicator text on touch (`menuIndicatorText` is empty), a `Menu` being a `Button`; the picker's own chevron is `UC-K`'s.

**Pressed looks are not measured** (no program can hold SwiftUI's button down): a bare label is drawn at 60 % and a bordered one
under a 12 % `textPrimary` wash, as the desktop's are (divergence 1179, human check).

**Departures from the plan.** `TouchButtonStyle` is `init(look:environment:)` rather than `struct { let look }`, because
`makeBody` has no environment and the colour rules need the tint, the written style and the enabled state; `.automatic` answers
`isBordered` as `.bordered` does, as the plan said. A caller's `.onKey` ordering and the activation keys are untouched; a focused
Return activates a button only where `ControlKeys.activatesButton` says so (not on macOS), so only Space is tested.

Cost: ten buttons of every look in a desktop window ask 31 element requests and allocate 4194 on `d4d9ee3f`, and the same now
(`theDesktopButtonsCostWhatTheyDid`).

**Owes:** divergence 1175 (the default accent is not systemBlue, with `UC-B`), 1179 (pressed looks are MetalUI's) and its human
check (pressed buttons beside SwiftUI's); an iPhone's compact numbers are the iPad's (spec §4 item 4).

## UC-G — text fields (spec §3.5)

## UC-H — the split view divider (spec §3.6)

On a touch window the divider's drag area is 20 points wide, centred on the line, instead of 6 (class M; SwiftUI's iPad has no
`HSplitView`, so there is nothing to measure: 20 is MetalUI's choice, the order of a finger's pad). The drawn line is unchanged.
It is a field of `SplitDividerStyle` (`hitExtent`, 6 by default) written in `SplitView.requestLayout` when `usesTouchStyles` holds,
so a desktop window reads the same constant it did and does no new work. A press 10 points from the line is taken, 11 is not; a
row beside the divider keeps its own tap past the 10th point.

## UC-I — popovers (spec §3.7)

Two looks, chosen in `Popover.layOutPopover` from the root environment's `interfaceTraits` (a desktop window never reads them
for an open popover and a closed one does not look: the cost twin pins it).

**Regular width (iPad): a bubble with an arrow** (`PopoverLook.touch`, probe `swiftui-ios-list-popover.swift` `IOS-P1`..`P6`): radius
34, no padding and no outline, at least 68 by 68 (`P1`: a 39.5 by 20.5 text sits in a 68 by 68 panel, centred), 13 points from the
anchor with a 13-point-tall, 26-wide arrow whose rounded tip is on the anchor's edge at its centre (kept where the panel's straight
edge begins, so an anchor near a corner still gets its arrow). The panel keeps a 20-point margin from the window and, at the bottom,
the safe area's bottom inset when that is more (`PopoverLook.touch.margin` is the one constant; `P5`'s output shows 8 clear of the
bottom edge while its header says 20: a human check). A popover that fits neither above nor below goes where there is more room and
is cut to it (`P5`: 900 asked, 553.5 given), never over the anchor. The fill is the theme's surface (SwiftUI's is a glass material,
divergence 1182); the arrow is the same fill, unshadowed. The arrow is part of the popover for input: a press on it neither
dismisses nor reaches the window (`OpenPopover.arrow`, `holds(_:)`).

`arrowEdge` is read as MetalUI reads it everywhere (the popover on that edge's side of the anchor); iOS puts the popover on the
opposite side for `.top` (`P4`), which is not remapped (divergence 1182).

**Compact width (iPhone, Slide Over): a page sheet** (`swiftui-ios-popover-compact.swift` `IOS-C1`..`C4`, `PresentationPlacement.compactSheet`): from the top safe
inset to the window's bottom, whatever the content's size (402 by 812 on an iPhone with a 62-point inset), the content centred at
its own size in the safe region, radius 38 on the top corners, black at 0.2 behind it, no grabber, no shadow, no outline. It is
not modal: a tap above it closes it through the binding. A downward drag closes it (`TouchPopover.swift`, `CompactSheetDrag`): it
starts on a vertical-dominant downward move that no scroller or `DragGesture` of the content wants (`dragMinimum(onChainOf:)`, a
scroller's own drag wins), the sheet follows the finger (an environment value, `compactSheetOffset`, so the layout moves it and no
state is written), and on release it closes when it was pulled past a quarter of its height or left at over 800 points a second,
else springs back in 0.25 s. Those two numbers are MetalUI's, not measured (human check). Turning the window regular unfolds the sheet
into the bubble with the content's state kept.

Cost: a desktop popover reads no look, no safe area and no arrow (cost twin: the chain test's 7 / 492, 7 / 498 and 12 / 851 hold).

## UC-J — toggle (spec §3.8)

On a touch window `Toggle`'s automatic and `.switch` styles are one `TouchSwitchStyle`, `.button` is `TouchButtonToggleStyle`, and
`.checkbox` stays the checkbox (SwiftUI's iOS has none and an explicit request is honoured); a desktop window resolves
`.automatic` to the checkbox as before (`ToggleLook.automatic` is the new default look, resolved at the top of
`Toggle.requestLayout`, so `ResolvedToggleStyle.automatic` and `DefaultToggleStyle` are unchanged for a custom reader). Both iOS
styles go through `Toggle.requestCustomLayout`, so the click, Space and the accessibility press are the toggle's own.

**Switch** (probe `swiftui-ios-controls.swift` `IOS-T1`, `T2`, `T5`, `T6`, `K1`, `K2`): a 61 by 28 track (radius 14) and a white 37 by 24
knob inset 2, the label leading and the switch at the trailing edge, a row as wide as the offer (the body is a row with a
`Spacer`, least 8, so 110.5 is 41.5 + 8 + 61 at an infinite proposal), `controlSize` and the label's font changing nothing. On is
the tint when one is written, else `TouchPalette.switchOn`; off is `switchOff`. The knob slides on `Toggle.knobSpring` through
`animatedNumbers` (the desktop switch's own track, reduced motion and a no-animation transaction snap it) and is mirrored under
right-to-left. A disabled toggle fades its switch by half and leaves its label as it was (`paintControl(disabled:)` is applied to
the switch alone; the desktop custom-style fade over the whole row is unchanged). `labelsHidden` removes the label from layout
(only the switch remains) and passes it on as the accessibility label.

**Button** (`IOS-T3`, `T4`, `K8`, `K9`): a bordered button built here on `TouchPalette.borderedMetrics` (12 by 7 padding for regular,
10 by 5 with a 15-point label for mini and small, 20 by 15 for large), capsule, `tintedFill` of the tint (or the accent) while on and
no fill while off, the label in the accent. It does not use Task 3's `Button` style, which was being written beside this one, so
the two may differ by a point until `UC-F` and this ruling are reconciled.

## UC-K — picker (spec §3.9)

## UC-L — slider, stepper, colour well (spec §3.10)

**Stepper** (probe `swiftui-ios-controls.swift` `IOS-S2`, `K12`): on a touch window the same boxes take other styles (`Stepper.applyTouchStyle`), so the public
`Layout` type does not change: the control is 94 by 32 (the probe's 41.5 + 7 + 94 = 142.5 ideal), a capsule on `trackFill` with two
47-point halves, the minus left and the plus right (the increment is the first child of a `rowReverse` control), a 0.5-point
hairline between them, the title leading and the control trailing, the row as wide as the offer unless `labelsHidden`. A direction
with no action draws its mark in `disabledLabel`; no new stored property. The marks are two thin bars (iOS draws glyphs; human check).

**Colour well** (probe `swiftui-ios-controls.swift` `IOS-W1`): on a touch window it is round, 36 points (28 in compact width, 18-point swatch), a 3-point hue ring
(a cached `ImageBitmap`, `TouchColorRing`, one per size and scale, drawn as one quad) round a circular swatch inset 5 (a
translucent colour shows the checkerboard on its right half). It still opens MetalUI's own colour panel, not iOS's (divergence 1183,
owed to Task 12); the gap to its label (8) is kept.

