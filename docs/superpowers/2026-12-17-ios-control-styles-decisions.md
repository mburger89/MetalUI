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

## UC-E — list rows and disclosure groups (spec §3.3)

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

## UC-I — popovers (spec §3.7)

## UC-J — toggle (spec §3.8)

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

**The slider** (Task 11; the stepper and the colour well are Task 10's and are written beside it) (class A for what SwiftUI does,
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

