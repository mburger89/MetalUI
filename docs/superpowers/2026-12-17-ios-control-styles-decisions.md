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

## UC-D — native menus (spec §3.2) (class M)

On iOS a menu is a `UIMenu`, whatever opened it: `Menu`, `contextMenu`, a menu `Picker` and a text selection's menu all reach
`PlatformWindow.presentMenu` through the one call in `openContextMenu`, so `UIKitWindow.presentMenu` answers `true` (stage 1
answered `false` and the core drew its own panel). The core's half is two fields and a guard; everything UIKit is in
`MetalUIUIKit/UIKitMenu.swift`.

1. **The seam.** `PlatformMenu.anchorWidth: Float?` is the button's width, set for a menu opened from an element's
   rectangle (a `Menu`, a menu `Picker`, a keyboard or accessibility open) and `nil` for a menu at a press. With `anchorTop` it
   gives UIKit the rectangle `(position.x, anchorTop, anchorWidth, position.y - anchorTop)`; a menu with no width is a 1 by 1
   rectangle at the point, which centres the menu there (`IOS-M4`). `PlatformMenuItem.isDestructive` is `Button(role:
   .destructive)`; only UIKit styles it (red). AppKit's own menus do not (`MN-AW`), and neither does the drawn panel or SDL. Both
   fields default (`nil`, `false`) and are not read by any other platform, so a desktop menu is what it was.
2. **`makeUIMenu(_:choose:)` is pure.** Separators split the items into `.displayInline` groups (a menu with none has no
   group), submenus nest, `isOn` is `.on`, a disabled item or one carrying a `standardAction` (iOS has no Cut, Hide or Quit) is
   disabled, `image` is the SF Symbol baked in its tint, `help` is the subtitle and the accessibility identifier is carried.
   The shortcut is not: a touch device shows none.
3. **Presenting.** A `UIKitMenuAnchor` (a `UIButton` with no picture, `showsMenuAsPrimaryAction`) is added to the host view
   hidden and taking no touch, with `preferredMenuElementOrder = .fixed` (otherwise iOS reverses a menu that opens upward,
   `IOS-M5`), and opened with `performPrimaryAction()` (`IOS-M1` to `M3`). A menu in a view with no window answers `false` and
   the core draws it. A new menu replaces an open one without answering the old one.
4. **The outcome is one answer.** A choice answers `.menuAction` with its item at once. The end of the menu (`willEnd`) answers
   `nil`, but only after the menu is gone and a grace of 0.1 s, so a choice whose handler runs after the end still arrives first;
   whichever comes first removes the open menu from `UIKitServiceState.menu`, so the other finds nothing and the answer is
   never both. The anchor is removed when UIKit reports the end, or 1.5 s after `willEnd` if its animation never completes
   (`menuEndTimeout`), so a window that is not drawing cannot hold the core's session open. The answers go through the run loop as `answerPresentation`'s do.
   Whether UIKit runs the handler before or after `willEnd` is not measured (a probe cannot tap a row): the design does not
   depend on it.
5. **A finger that holds.** Whether `performPrimaryAction()` opens a menu while the finger that long-pressed is still down is not
   measured (a probe cannot hold one). So nothing depends on it: the host view reports when the last touch ends
   (`onTouchesEnded`) and a menu that has not displayed is presented once more then; after `menuDisplayTimeout` (1 s) with no
   finger down it is presented once more too; a second miss answers `nil`, so the core's session cannot stay open for ever.
6. **Closing.** The menu is held in its own property, `UIKitServiceState.menu`: its tokens are counted apart from alerts' and
   dialogs', and `dismissPresentation(token:)` looks there first (`PullDownMenu.swift` calls it with the menu's token). A
   dismissal the core asks for answers nothing (the `isSuppressed` rule). A scene going to the background closes the menu and
   answers `nil`, since the core would otherwise keep a native session no one can end; closing the window answers nothing.
   Cost: a menu token that equals an alert's is taken for the menu (an alert is not open under a menu in practice).
7. **The touch under a menu.** A long press opens the menu at the finger (`UK-D`); in the core's `.menu` touch state a move does
   nothing while the session is native (the menu is UIKit's, and the core has no row to follow), and the lift still sends
   `.rightMouseUp`, which clears `menuClaimsRelease`. A light `UIImpactFeedbackGenerator` tap plays when a menu at a point opens
   while a finger is down.

Rejected: `UIContextMenuInteraction` on the host view (spec §3.2): its lift preview and its sliding to an item without lifting
are lost, so choosing takes a second touch (divergence 1178, replacing 1156); nothing here has to be undone for it.

**Owes:** divergence 1178 (no lift preview; choosing takes a second touch after a long press; replaces 1156); the inventory
rows of `PlatformMenu.anchorWidth` and `PlatformMenuItem.isDestructive` (class M); a row in `docs/migration.md` for the two
defaulted fields; the human checks below. **Human checks:** (a) long-press a row and keep the finger down: the menu should appear
under it, or at the latest as the finger lifts; (b) lift and tap a row of the menu: its action runs once, and the next tap on the
app works; (c) a `Menu` button's menu covers the button on an iPad; (d) a destructive item is red; (e) rotate the iPad with a
menu open: the app is not left in a menu session.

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

## UC-G — text fields (class A; spec §3.5)

A `TextField` or `SecureField` on a touch window resolves its style in `TextField.resolvedStyle`, which asks
`environment.usesTouchStyles` once; a desktop window runs today's code (`theDesktopFieldsCostWhatTheyDid`). **`.automatic` is
`.plain` on touch** (`IOS-F4`): the bare text, no box, no inset, no focus ring. **`.roundedBorder` and `.squareBorder` are one look**
(`IOS-K13`, the iPad reading, two identical runs): radius 5 (`.squareBorder` keeps it, as SwiftUI's does on iOS), an edge of
half a point in `TouchPalette.fieldEdge` (#CCCCCC light, #333333 dark) and the text inset 7 by 6.75 at every control size. **A
focused touch field draws no ring** (the caret and the keyboard say it); `FieldChrome.cornerRadius` stays 6 for the desktop. A
caller's `.textFieldStyle(.plain)` or `.roundedBorder` is honoured as written and a caller's background survives. A vertical
field grows without chrome, a secure field matches the text field's chrome, and a press aims at the drawn text (the caret index
reads the inset).

**Cost.** The desktop twin (`theDesktopFieldsCostWhatTheyDid`: five fields idle and each focused) asks 5 element requests and
draws 4 rects idle (6, 5, 6, 6 and 6 with each of the five fields focused) with at most 1135 allocations idle and 1186, 1174, 1185, 1185 and 1190
focused, the values of the base `2d9ab9c9` (= `d4d9ee3f` for the field).

**Owes:** divergence 1180 (a bordered touch field is the font's line plus 13.5 tall, SwiftUI's is 34 at every size, `IOS-F4`),
1181 (a `TextEditor` keeps its zero top inset on touch: iOS 7), 1189 (a disabled plain field's text is not dimmed: carried).
Human checks: a rounded field beside SwiftUI's (height, the hairline light and dark, no ring); a disabled plain field's text
colour; a vertical field growing beside a bordered one. A secure field is about a point taller than a text field in the harness
(the bullets' line height): not measured on a device.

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
edge begins, so an anchor near a corner still gets its arrow). The panel keeps **8 points from the window's edge on every side** (`PopoverLook.touch.margin`, the one constant): `IOS-P5` measured the
bottom only (a 900-point popover on a 1180-point window ends at 1172 and is 553.5 tall), and **ignoring the bottom safe inset**, which
is 20 there (the probe's header said 20 points; it was corrected). The top and the two sides are not measured; the same 8 is applied there
(divergence 1182, carried). A popover that fits neither above nor below goes where there is more room and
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

**Button** (`IOS-T3`, `T4`, `K8`, `K9`): a bordered button, built on `TouchPalette.borderedMetrics` (12 by 7 padding for regular, 10 by 5
with a 15-point label for mini and small, 20 by 15 for large), `tintedFill` of the tint (or the accent) in a `Capsule` background
while on and no fill while off, the label in the accent. **At the integration it was reconciled with `UC-F`'s bordered `Button`:**
the same padding, capsule and colour, so an on toggle and a bordered button of one label measure the same
(`theButtonStyleIsTheBorderedButtonsLook`). The first version drew its fill as a `Decoration` with corner radius 1000, which drew
nothing on a device (the screenshot finding of record 522); it is a `Capsule` background now (`theButtonStyleFillsOnlyWhenOn`).
**A toggle inside a `Menu`** is the native item whatever the look (`aToggleInAMenuIsUnchanged`, `aToggleInATappedMenuIsUnchanged`:
`Toggle._menuNodes` reports its state, `isOn`, to the item).

**Cost.** The three looks (`theThreeLooksCostTheDesktopWhatItDid`: an automatic, a switch and a button toggle) ask 10 element requests
and at most 1344 allocations in a desktop window; **measured on the base `d4d9ee3f` at closeout: 10 requests and 1346 allocations**, so
the pin is two under the base. The touch frame asks 17.

## UC-K — picker (class A for the numbers `IOS-P1` to `P6` measured, class M for the edges they could not read; spec §3.9)

On a touch window `Picker` reads `usesTouchStyles` where it lays out and hands its measures to a value, so the desktop path is
the same code with the old numbers (`theDesktopPickersCostWhatTheyDid`).

1. **Segmented.** `SegmentMetrics` (`.desktop`: 24, inset 0, radii 6 and 5; `.touch(controlSize)`: 31, or 48 at `.large` and
   `.extraLarge`, inset 2, radii 16 and 14) is carried by `PickerScope`; `segmentRadii(_:metrics:)` and the segment's strut read it.
   The track is `TouchPalette.trackFill` with its padding set to the inset, so the selected segment (`selectedSegment`, no edge) is
   the thumb at 2 inside it, 27 tall in 31, as UIKit's 28 in 32; `.segmentedPickerShape` still decides the radii (a capsule is half
   the height, a rounded rectangle's radius for the track and the inset less for the thumb). The segments share the offer equally
   (`EqualWidthRow.fillsOffer`), so the control is as wide as its offer and `.fixedSize()` is the labels' natural width. Labels are
   `.footnote` (13), the selected one `.medium`, written into the environment around each segment's chrome
   (`Frame.withSegmentLabel`, in all three phases, from a one-byte `TouchSegmentLabel` stored on `TaggedElement`).
2. **No title row on touch.** A segmented or menu `Picker` draws no title (`IOS-P1`, `P2` probed with an empty title, so this is inferred;
   `IOS-P6` shows the title in a `LabeledContent`), so the touch window treats the title as `labelsHidden()`
   does: the title is the accessibility label of the group or the pop-up button, nothing is drawn, no gap. A radio group keeps
   its title.
3. **Menu.** `PickerMenuLabel` has a second layout state, `.touch(AnyElement)`: a row of the selected title in a box as wide as
   the widest option, 4.5 points, and the 12 by 15 `chevron.up.chevron.down` (`IOS-P1`), padded 12 by 7 round it. The title is the
   accent (`environment.tint`, else the theme's), written onto the `Text` itself: a `.tint` recolours it and a `.foregroundStyle`
   does not. Under `.buttonStyle(.bordered)` it is the plain label colour (`textPrimary`) on the button's `controlFill` capsule,
   under `.borderedProminent` white, disabled `TouchPalette.disabledLabel`; a bordered button adds the 12 by 7 itself, so the
   picker's own padding is left out there and the size is the same either way. It opens the native menu (`UC-D`), the selected
   option on.
4. **Not measured.** The segmented track is drawn 31 where UIKit draws 32 in a 31-point layout (half a point each side); a
   bordered or prominent menu picker's size and its tint under `.bordered` are inferred from the plain one's and the spec's
   sentence; the chevron's weight and size (a 13-point semibold symbol in a 12 by 15 frame); the pressed look (the button's, 12 %
   wash, divergence 1179); the `.small` segmented control's label size (`IOS-P3` shows the same 31 tall).
5. **A touch button takes its handlers at prepaint.** `UC-F` gave every built-in button look the custom-style path, whose `Box`
   snapshots `Button.handlers` at layout; `Menu` and the menu picker write their click, role, label and value in prepaint, so on
   touch neither opened nor published a pop-up button (`aMenuPickerShowsItsValueAndNoTitle`, `choosingFromTheNativeMenuWrites`).
   `Button.prepaint` now hands a touch look's body (`fades == false`) the handlers as they stand then
   (`AnyElement.replaceHandlers`); a desktop button and a user's own style are untouched.
6. **Cost.** A window with no touch traits: 41 element requests, at most 6780 allocations and 11 rects for a segmented, a menu,
   a radio and a labels-hidden segmented picker, as on `e12574e6` (`SWIFT_DETERMINISTIC_HASHING=1`).

**Owes:** divergence wording (Task 12): "On iOS the segmented track is drawn 31 points tall, not 32; a bordered menu picker's
colours and the label sizes at `.small` are inferred, not measured; a touch `Picker` draws no title (inferred: the probe's
titles were empty), the title staying its accessibility label." Human checks: a segmented control and a menu
picker beside SwiftUI's (screenshots at 1x and 2x, light and dark); a menu picker under `.bordered` and `.tint`; the double
chevron's size.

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

**The slider** (Task 11) (class A for what SwiftUI does,
class M for the drawing's unmeasured edges):

1. **Size and drawing.** On touch a `Slider` is 31 tall and greedy, as before (`IOS-S1`), with a 37 by 24 white capsule thumb
   (a half-point hairline edge, black at 0.08, which the probe could not read) over a 6-point capsule track: the accent (`.tint`,
   else the theme's, `UC-B`) up to the thumb's centre, `TouchPalette.sliderTrack` beyond it (`IOS-K11`). The track runs the
   whole width under the thumb; a probe has not measured whether UIKit's stops half a thumb short, as the desktop's does.
   The disabled look, the focus ring and the accessibility node are the desktop's.
2. **A drag starts only on the thumb, and the value does not jump** (`IOS-SL1`: a press on the thumb at 182, 200 and 218 tracks
   and leaves the value alone, a press 22 points off its edge starts nothing). `ValueTrackTarget` gains `thumbOnly` and the
   thumb's `fraction`, declared after `step`, in its padding, so the target stays 72 bytes and `Handlers` 480
   (`handlersKeepTheirSize`). `takesPress(atWindowX:)` is true anywhere for a desktop slider and within 22 points of the thumb's
   centre for a touch one (the thumb's own half-width is 18.5). A press that is not taken makes `dispatchValueTrack` answer
   `false`, begins no edit, writes nothing and arms nothing; a touch drag that began off the thumb finds no open edit and
   writes nothing.
3. **The thumb keeps its distance to the finger.** A taken touch press begins the edit, writes nothing and remembers how far the
   finger is from the thumb's centre (`sliderEdit`'s third member); each drag writes the value under the finger less that
   distance. SwiftUI's `UISlider` was inspected by a faked press that moves nothing, so this is *inferred* from the press that
   does not jump (`IOS-SL1`'s note), not read: a human check.
4. **A press off the thumb scrolls the list.** `TouchSession.blocksScroll` is true only when the press is the slider's
   (`takesPress`), so a finger that goes down on the track and drags is a scroll, and a list of sliders can be scrolled.
5. **Desktop.** `thumbOnly` is false, `fraction` unread, the press writes the value under the pointer and a drag writes it
   again, as `DD-W` ruled: `aDesktopPressStillJumps`, and the idle and clicked frame cost what they did
   (`aDesktopSliderCostsWhatItDid`: 2 element requests, at most 282 and 698 allocations; the layout's measuring closure is two
   closures that capture nothing, since one capturing the `Bool` cost the desktop frame an allocation).

**Owes:** a divergence (the touch slider has no thumb shadow and the finger-to-thumb distance is inferred; the track's ends
are unmeasured); the human checks: (a) drag a slider on an iPad and see the thumb stay under the finger at the distance it was
grabbed; (b) the feel of a press on the track in a scrolling list; (c) the thumb's look against SwiftUI's (shadow, edge).


## Carried

Not done in stage 3, each with where it is recorded:

- **A standalone `DisclosureGroup` and an `OutlineGroup` in a touch `List` keep the desktop row** (`IOS-D`: accent label, trailing
  chevron). Every way of choosing the row inside `DisclosureGroupBody` moved the desktop list's allocation pin or the outline identity
  tests; a later stage needs its own body type or a changed pin. Divergence 1187.
- **A disabled plain field's text is not dimmed** (`UC-G`); iOS probably dims it, no probe arm exists. Divergence 1189, human check `IOS3-8`.
- **The popover's top and side margins are unmeasured** (`IOS-P5` read the bottom only); the 8 points are applied on every edge.
  Divergence 1182, human check `IOS3-9`.
- **The compact page sheet's drag thresholds** (a quarter of its height, 800 points a second) are MetalUI's, not measured.
- **Pressed looks** of buttons, toggles and the menu picker are MetalUI's (`UC-F`), not SwiftUI's: divergence 1179.
- **The colour well opens MetalUI's panel**, not `UIColorPickerViewController`: divergence 1183.
- **A `ColorPicker` row is not as wide as the offer, and a `Stepper` at the end of its range keeps both marks** (screenshot findings,
  divergences 1193 and 1194). The first needs the well's box type to take a greedy title without costing the desktop frame an
  allocation; the second needs the valued stepper to know its range at layout.
- **A secure field's bullets are the small `•` of the text font**, where SwiftUI draws larger discs (screenshot finding); no divergence label was left (the block is used up), so it
  is carried here. A secure field is also about a point taller than a text field in the harness.
- **SF symbols outside the bundled table draw nothing on iOS** (`chevron.left`, `folder`; divergence 1192); stage 1 chose the
  bundled route for every non-AppKit platform.
- **The slider's track ends and thumb shadow**, the chevron colour of an unselected group row and its accessibility handling,
  and the iPhone's compact numbers (the iPad's are used, spec §4 item 4) are unmeasured.
- **A custom font's Dynamic Type scaling** (divergence 1176) and the `Text.fontSize` readbacks (1177).
- **`.checkbox` `Toggle`** is kept on touch when asked for (SwiftUI's iOS has none).

**Next unused id: `UC-M`.**
