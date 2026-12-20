# iOS stage 3: iOS control styles — design

Date 2026-12-17. Builds on the approved iOS design (`2026-12-05-ios-ipados-design.md`, §1-§4 and §6) and stage 1
(record 519 on `mobile`, `docs/ios.md`). Plan: `docs/superpowers/plans/2026-12-17-ios-stage3-control-styles.md`.
Rulings take the prefix `UC-` (`docs/superpowers/2026-12-17-ios-control-styles-decisions.md`), divergences the labels
1175 to 1194, the record is 521.

File and line citations are to `mobile` at `8826425a` (master merged in), not to the older base of `ios/control-styles`.

## 1. Goal and scope

On iOS and iPadOS a control with no style written takes the look and metrics of SwiftUI's iOS control. On macOS, Linux
and Windows nothing changes: not a pixel, not a pin, not a byte.

Only controls that Foil or Alloy use are in scope. Foil has no interface yet (`Sources/Foil/main.swift` is one `Text`), so
its needs are read from its design (`2026-11-28-foil-design.md`) and phase 2 plan; Alloy's are counted in its source.

| Order | Control | Foil (planned) | Alloy (uses) | Why here |
|---|---|---|---|---|
| 1 | Text styles, default font, Dynamic Type | headings, body, every label | most text has an explicit size (11, 12, 13 pt) | 13-point body text on an iPad is the first thing that is wrong |
| 2 | `Menu`, `contextMenu` | page rows, block handle, slash menu | `Menu` 10, `contextMenu` 3 | the main way to act on a page or block by touch |
| 3 | `List`, outline rows, `DisclosureGroup` | page tree, favourites, recents, results | `List` 4, `DisclosureGroup` 4 | the sidebar is half of Foil's window; 32-point rows are too small for a finger |
| 4 | `Button` | back, forward, new page, open vault | 225 (32 `.plain`, 9 custom style) | used everywhere |
| 5 | `TextField`, `SecureField` chrome | title, quick open, one field per block | 34 | a boxed field per block would be wrong in Foil |
| 6 | `HSplitView` divider | sidebar and editor | 9 | a 6-point target cannot be dragged by finger |
| 7 | `popover` | possible | 5 | |
| 8 | `Toggle` | to-do items (Foil draws its own box) | 31 (6 `.button`) | |
| 9 | `Picker` | none | 12 (9 or 10 `.segmented`) | |
| 10 | `Slider`, `Stepper`, `ColorPicker` | none | 1 each | |

**44-point targets already exist.** Stage 1 grows the touch target of every control to 44 points when nothing else is
under the finger (`TouchInput.swift:27-30`, `:384-420`). No control needs its own padding for it.

**Alerts are already native** (`UIKitAlert.swift`, `UK-I`).

### Left out, because neither app uses it

`NavigationStack` and its bars (MetalUI has none), `NavigationSplitView`, `TabView`, `.sheet`, `.confirmationDialog`'s
anchored iPad form, `Form`, `Section`, `GroupBox`, `LabeledContent`, `DatePicker`, `ProgressView`, `Gauge`, `.toolbar`,
`.searchable`, `.swipeActions`, `.refreshable`, `.inspector`, `Link`, `Table` on iOS (Alloy has 1), `TabStrip` (16 in Alloy:
MetalUI's own control, SwiftUI has no look for it). They keep today's drawn look. `.sheet` is the first to
add when an app needs one: the compact popover (§3.7) already draws most of it.

Also out: text editing behaviour and selection (stage 2), VoiceOver (stage 4), default stack spacing (SwiftUI's iOS stacks
put 2 points between two texts and 8 between controls, probe `IOS-X`), and drag-to-flip on switches and segments.

## 2. The style seam (`UC-A`)

### 2.1 Shape

One value says what the window is shown on, and it crosses the platform seam once:

```swift
// MetalUIPlatform
public struct PlatformInterfaceTraits: Equatable, Sendable {
    public enum Idiom: Sendable { case desktop, touch }
    public enum TextSize: Sendable, CaseIterable { case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge,
        accessibility1, accessibility2, accessibility3, accessibility4, accessibility5 }
    public var idiom: Idiom
    public var isHorizontallyCompact: Bool
    public var textSize: TextSize
    public static let desktop: PlatformInterfaceTraits   // .desktop, false, .large
}
// PlatformWindow, both defaulted in the extension at the end of Platform.swift
var interfaceTraits: PlatformInterfaceTraits { get }                                // .desktop
var onInterfaceTraitsChange: ((PlatformInterfaceTraits) -> Void)? { get set }       // ignored
```

`Window` copies it as it copies `scenePhase` and stamps the root environment **only when it is not `.desktop`**
(`Window.swift:2531-2532` is the pattern):

```swift
if interfaceTraits != .desktop { rootEnvironment.stampInterfaceTraits(interfaceTraits) }
```

`EnvironmentValues.interfaceTraits` (internal) is a custom key, as `ScenePhaseKey` is, so the 38-field fingerprint and `Frame`
gain no field. `EnvironmentValues.usesTouchStyles` is `interfaceTraits.idiom == .touch`. The stamp also writes the public
`dynamicTypeSize` when the app has not moved it from `.large`.

`UIKitWindow` answers `.touch` and fills the rest from its traits. `HeadlessPlatformWindow.Options` gains
`interfaceTraits`, so any macOS test writes `TestWindow(options: .init(interfaceTraits: .touch))` and sees iOS styles.
There is **no `#if os(iOS)` in a control**; only `MetalUIUIKit` is compiled for iOS alone.

### 2.2 What a control does with it

A control asks `environment.usesTouchStyles` where it resolves its style and nowhere else. On `false` it runs the code it
runs today. On `true` it hands over to code in a new `Touch….swift` file.

`Button` and `Toggle` need no second drawing path inside them: both already have a path for custom styles
(`Button.requestCustomLayout`, `Toggle.requestCustomLayout`) that registers the same handlers, focus and shortcut. The iOS
looks are internal `ButtonStyle` and `ToggleStyle` values handed to that path. So the desktop path gains one branch and the
stored types, whose sizes and allocations are pinned, do not change.

`.automatic` must be told from an explicit style. Today `DefaultButtonStyle.look` is `.bordered`
(`ButtonStyle.swift:205`) and `DefaultToggleStyle.look` is `.checkbox` (`ToggleStyle.swift:66`), so the two cannot be told
apart. `ButtonLook` and `ToggleLook` each gain a case `.automatic`, resolved at the top of `requestLayout`.

| Written style | Desktop | Touch |
|---|---|---|
| `Button` automatic | bordered | borderless, accent label |
| `Toggle` automatic | checkbox | switch |
| `Toggle` `.checkbox` | checkbox | checkbox, unchanged (SwiftUI's iOS has none) |
| `TextField` automatic | rounded border | no chrome |
| `Picker` automatic | menu button | menu button, iOS look |
| a custom style | its own body | its own body |

### 2.3 Cost

On the desktop the price is one missed lookup in the environment's dictionary of custom keys per control and frame, which
allocates nothing and asks no element. No stored property is added to `Frame`, `Handlers` or any
element whose size is pinned. Each task pins it: element requests and allocations of an idle frame equal to the literals
measured before the change.

### 2.4 Rejected

- **`#if os(iOS)` in each control.** Not testable on macOS, and a simulator run for every look.
- **A theme or a global switch.** Two windows of different kinds in one test process would share it, and the retained cache
  would not see a change.
- **A public `.controlIdiom(_:)` modifier.** Nobody asks for it. It can be added later over the same key.
- **Styles that the app installs (`.buttonStyle(.ios)`).** The user decided the iOS look is the default.
- **Real UIKit controls hosted in the view.** Native view hosting exists on master, but a `UISwitch` per toggle would leave
  clipping, opacity, retained replay and tests on macOS behind. It is used for the menu alone (§3.2), which floats above
  everything.

### 2.5 Colours (`UC-B`)

- The **accent** stays `.tint`, else the theme's `.accent` token (`controlAccent`, `ControlLook.swift:20`). A themed app keeps
  its colour. SwiftUI's default is systemBlue; MetalUI's default theme is not (divergence 1175).
- **Fills and greys** are iOS's own translucent greys, which work over any background: one internal `TouchPalette`.
- A switch that is on is systemGreen, or the tint when one is written, as in SwiftUI.

| `TouchPalette` | Light | Dark | Read from |
|---|---|---|---|
| `controlFill` (bordered button) | #787880 at 0.16 | #787880 at 0.32 | `IOS-K4` |
| `trackFill` (segmented track, stepper) | #767680 at 0.12 | #767680 at 0.24 | `IOS-K10`, `K12` |
| `sliderTrack` | black at 0.10 | white at 0.10 | `IOS-K11` |
| `switchOff`, `disabledLabel` | #3C3C43 at 0.30 | #EBEBF5 at 0.30 | `IOS-K2` |
| `switchOn` | #34C759 | #30D158 | `IOS-K1` |
| `selectedSegment` | #FFFFFF | #5A5A5F | `IOS-K10` |
| `destructive` | #FF383C | #FF4245 | `IOS` colours |
| `tintedFill` | tint at 0.18 | tint at 0.18 | `IOS-K8` |

## 3. The controls

Every number below is in a probe with its recorded output, run twice with identical results on iPad (A16), iOS 27.3:
`docs/probes/swiftui-ios-controls.swift`, `swiftui-ios-text-styles.swift`, `swiftui-ios-list-popover.swift`,
`swiftui-ios-slider-tracking.swift`, `uikit-ios-menu.swift`. `docs/probes/ios/swiftui-ios-control-gallery.swift` draws the
same controls for comparison by eye (run once).

**Arm names repeat between files.** `IOS-F` is a text style in §3.1 and §3.4 (`swiftui-ios-text-styles.swift`) and a text field in
§3.5 (`swiftui-ios-controls.swift`). `IOS-M` is `uikit-ios-menu.swift` in §3.2, except where the controls probe is named. `IOS-P` is
a popover in §3.7 (`swiftui-ios-list-popover.swift`) and a picker in §3.9 (the controls probe). `IOS-L` is in the list and
popover probe, `IOS-SL` in the slider probe, every other letter in the controls probe.

### 3.1 Text styles and the default font (`UC-C`)

- On touch the eleven text styles take the iOS table (`IOS-F1`): at the default size 34, 28, 22, 20, 17 semibold, 15, 17, 16,
  13, 12, 11. The default font is `.body`, whatever the `controlSize` (`IOS-F3`).
- **Dynamic Type is included.** The table has twelve columns, one per size, all measured. It costs nothing more than the one
  column: `dynamicTypeSize` is already in the environment and in the retained key. This retires divergence 1162.
- `.system(size:)` does not scale, as in SwiftUI. Alloy's explicit sizes (11, 12, 13) stay as written.
- `.custom(_:size:)` scales in SwiftUI (13 becomes 17 at `xxxLarge`); MetalUI's `Font` does not keep `relativeTo:` or
  `fixedSize:` apart (`Font.swift:83-90`), so it stays fixed (divergence 1176).
- Where: `resolveTextStyle` is the one resolution function every text element calls (`TextStyleResolution.swift:60`), so the
  change is one line there. `Text.fontSize` and its siblings still read back the macOS number, having no environment
  (divergence 1177).

### 3.2 Menus (`UC-D`)

`Menu`, `contextMenu`, menu pickers and a text selection's menu all reach `PlatformWindow.presentMenu` through one call
(`MenuSession.swift:331`). Answering `true` there makes them all native. Stage 1's `UIKitWindow` answers `false`.

- **Presented from code.** A hidden `UIButton` at the anchor, with the `UIMenu` and `showsMenuAsPrimaryAction`, opened by
  `performPrimaryAction()`. Measured to work: it opens, it opens from a button that takes no touches (`IOS-M3`), it reports
  both display and end, and `dismissMenu()` closes it.
- The order is `.fixed`; otherwise iOS reverses the items when a menu opens upward (`IOS-M5`, `M6`).
- A `Menu` anchors at its button's rectangle, so `PlatformMenu` gains the anchor's width. A context menu anchors at the finger
  in a 1 by 1 rectangle, which centres it there (`IOS-M4`).
- **`Button(role: .destructive)` is red** in an iOS menu. `PlatformMenuItem` gains `isDestructive`; AppKit ignores it (its own
  menus do not style it, `MN-AW`), and so do the drawn panel and SDL.
- The choice comes back as `InputEvent.menuAction`, as from AppKit. A light haptic plays when a long press opens the menu.
- **A `Menu` label has no chevron** on touch (`IOS-M1` of the controls probe).

**Rejected: `UIContextMenuInteraction` on the host view.** It would give the lift preview, the system's timing and sliding to an
item without lifting. But UIKit would then recognise the press itself: the core's press, its scroll delay and its drag arena,
which stage 1 built and tested, would have to yield to a second recogniser through a synchronous question to the core in the
middle of a touch. The preview would need a snapshot of one row out of a Metal layer. The chosen way uses the seam that
exists and the same code for `Menu` and `contextMenu`. What is lost is a divergence (1178, replacing 1156): no lift preview,
and choosing takes a second touch. The other way stays open: nothing here has to be undone for it.

**Not measured:** whether `performPrimaryAction()` opens a menu while the long-pressing finger is still down; a probe cannot
hold a finger. So `UIKitMenu` does not depend on it: if the menu has not displayed when the last touch ends, it is presented
again then.

### 3.3 List rows and disclosure (`UC-E`)

MetalUI's content `List` draws the sidebar look, and on iOS it draws SwiftUI's iPad sidebar look (`IOS-L4`, `L5`, gallery
`side`):

| | Desktop | Touch |
|---|---|---|
| row height, at least | 32 | 52 |
| label x, depth 0 | 16, or 25 in a hierarchy | 32 |
| indent per level | 12 | 20 |
| selection | radius 8, inset 10 | capsule of the row, inset 16 |
| chevron | leading, 13-point cell | trailing, centred 22 from the capsule's trailing edge, in a 44-point cell |

- The selected fill stays the accent with an `.increased` prominence label, which is what SwiftUI's sidebar shows.
- A press on the chevron toggles and a press elsewhere selects. In a list with no selection, the whole label row toggles.
- Rows have no separators: the iPad sidebar has none.
- The data form `List(_:rowHeight:)` keeps the caller's row height and gains nothing.
- Standalone `DisclosureGroup`: the label first, in the accent colour, then the chevron trailing with its centre 6 points from
  the edge; 4 points above and below the label; the row fills the offered width (`IOS-D`).

### 3.4 Buttons (`UC-F`)

| | Padding (h by v) | Label | Fill | Shape |
|---|---|---|---|---|
| automatic, `.borderless`, `.link` | none | accent | none | none |
| `.plain` | none | inherited | none | none |
| `.bordered` mini, small | 10 by 5 | 15 pt (`.subheadline`), accent | `controlFill`, or `tintedFill` under a tint | capsule |
| `.bordered` regular | 12 by 7 | accent | same | capsule |
| `.bordered` large, extraLarge | 20 by 15 | accent | same | capsule |
| `.borderedProminent` | as bordered | white | accent | capsule |

- **Label colour: the nearest writer wins** (`swiftui-ios-label-colours.swift`). The label's own `.foregroundStyle` beats the
  button's, which beats a container's, for every look; on `.borderedProminent` it replaces the white. An explicit style beats
  the role and the tint. With none, a tint colours the label (on prominent it colours the fill and the label stays white).
- `role: .destructive` colours the label red on automatic and bordered; on `.borderedProminent` the **fill** is red and the label
  stays white; `.plain` is unchanged. `.buttonBorderShape` still decides the shape.
- Disabled with no explicit style: the label takes `disabledLabel`; a bordered fill stays; a prominent fill becomes
  `controlFill` (`IOS-K5`, `K7`). Disabled with an explicit style: automatic keeps the full colour, bordered and prominent draw
  it at 0.75 (computed from #FF383C becoming #F96468 in light and #C93B3E in dark). The 0.5 fade is not used.
- The 15-point label of mini and small is a default only: a `.font` on a container, the button or the label wins, and the
  padding does not change with it.
- The padding is padding, not a fixed strut, so a button grows with Dynamic Type (`IOS-F2`).
- A fill, border or radius that the caller wrote survives, as it does today.
- **Pressed looks are not measured**: no program can hold SwiftUI's button down. MetalUI's own stay (60 % for a bare label, the
  12 % wash for a bordered one), divergence 1179, human check.
- `.glass` is unchanged.

### 3.5 Text fields (`UC-G`)

- Automatic is the bare text (`IOS-F1`). `.roundedBorder` and `.squareBorder` are a field of radius 5 with a hairline border,
  text inset 7 by 6.75, which is 34 points tall at the body size (`IOS-F2`).
- No focus ring on a touch field: iOS has none. Other controls keep theirs, which is seen only with a hardware keyboard.
- The height at other font sizes follows the font; SwiftUI keeps 34 (divergence 1180). `TextEditor` keeps 0 above its text
  where iOS has 7 (divergence 1181).
- Only the chrome. Editing is stage 2, which edits the same file, so the change is confined to `resolvedStyle`,
  `chromeInsets` and the one `paintFieldChrome` call.

### 3.6 Split view divider (`UC-H`)

The line is unchanged. The area that takes a drag is 20 points instead of 6 (`SplitView.swift:302`). SwiftUI's iPad has no
`HSplitView`, so 20 is MetalUI's choice: wide enough to find, and it covers only 10 points of each pane's edge. 44 was
rejected: it would take part of the chevron cell of every row beside it.

### 3.7 Popovers (`UC-I`)

- **Regular width (iPad).** Drawn by MetalUI, since the content is MetalUI's: radius 34, an arrow 13 tall that touches the anchor,
  no built-in padding round the content, at least 68 tall, 20 points clear of the window's bottom (`IOS-P1` to `P6`). The fill
  is the surface colour, or `presentationBackground`; SwiftUI's is glass (divergence 1182).
- A popover taller than the room beside its anchor is shortened to that room (`IOS-P5`).
- **Compact width (iPhone, a folded Duo, Slide Over).** SwiftUI shows a popover as a **page sheet, whatever the size of
  the content** (`swiftui-ios-popover-compact.swift`, iPhone 18 Pro: 402 by 812, from the top safe inset to the bottom of the
  window). MetalUI draws that: full width, from the top safe inset down, the two top corners of radius 38, black at 0.2 behind,
  no grabber, the content at its own size and centred in the sheet's safe region, neither shortened nor clipped.
- A compact sheet leaves only the status bar strip to tap outside, so a **downward drag** on it closes it too, as iOS's does: the
  sheet follows the finger and closes when let go past a quarter of its height or while moving down fast, else it springs
  back. A drag that a scroller or a gesture in the content takes is not the sheet's. The thresholds are MetalUI's, not
  measured (human check).

**Rejected: a `UIPopoverPresentationController`.** It would need a second Metal view in another controller, with its own input,
focus and retained tree, for a better background.

### 3.8 Toggle (`UC-J`)

- The automatic toggle is a switch: track 61 by 28 (the control draws 2 points past it), knob 37 by 24 inset 2, the label
  leading and the switch at the trailing edge, the row as wide as the offer, 8 points between them (`IOS-T1`).
- On is `switchOn`, or the tint. Off is `switchOff`. The knob slides on the spring macOS uses. Disabled fades the switch by
  half and leaves the label alone.
- `.switch` is the same control. `.button` is a bordered button: filled with `tintedFill` when on, no fill when off (`IOS-K8`,
  `K9`). `.checkbox` is unchanged.

### 3.9 Picker (`UC-K`)

- Segmented: 31 tall in layout and 32 drawn (48 at `.large`), radius 16, the thumb inset 2 with radius 14, 13 pt labels with the selected one medium,
  equal widths, as wide as the offer (`IOS-P2` to `P5`). `segmentedPickerShape` still wins.
- Menu: the selected title in the accent colour (a `.tint` recolours it, a `.foregroundStyle` does not; under
  `.buttonStyle(.bordered)` it is the plain label colour on `controlFill`), a double chevron after it, 34.5 tall, no title row (`IOS-P1`). It opens the
  native menu.

### 3.10 Slider, stepper, colour well (`UC-L`)

- **Slider**: 31 tall, a 6-point track, a 37 by 24 white thumb (`IOS-S1`). A drag starts only on the thumb and the value does
  not jump to the finger (`IOS-SL1`). A press on the track does nothing, so a list of sliders can be scrolled. That the thumb
  keeps its distance to the finger while dragged is inferred, not measured.
- **Stepper**: 94 by 32, minus then plus, side by side, the label leading (`IOS-S2`).
- **Colour well**: a 36-point ring with a 26-point swatch (`IOS-W1`); 28 and 18 in compact width. It still opens MetalUI's own panel (divergence 1183).

## 4. Risks

1. **Parallel branches.** Master, stage 2 and stage 4 move at the same time. The plan keeps new code in new files and lists
   every shared line. `TextField.swift` and `UIKitWindow.swift` are the likely conflicts.
2. **The native menu and a held finger** (§3.2). The retry at the end of the touch covers it; only a person can confirm it.
3. **iOS 18.** The numbers are from iOS 27. Its looks changed at iOS 26 (capsules, the wide switch knob). MetalUI draws the new
   look on every version, so on iOS 18 to 25 it looks newer than the system (divergence 1184).
4. **iPhone numbers** were taken on iPhone 18 Pro (the probes' headers). Read from `isHorizontallyCompact`: the colour well (§3.10)
   and the popover (§3.7). A phone's `.sidebar` row is inset 16 as in §3.3, with its label at 36 instead of 32; MetalUI keeps 32
   on both. The other controls' sizes match within a third of a point.
5. **Alloy's compact layouts** were tuned for 13-point text and 24-point controls. With iOS metrics some rows will be too
   narrow. That is work in Alloy, not here.

## 5. Testing

- Looks and metrics are tested on macOS through `TestWindow` with touch traits: frames, painted rectangles, hit tests. Every
  test is reddened by a mutation.
- Each control has a twin test that a desktop window is unchanged, with element requests and allocations.
- `UIKitMenu` and the traits are tested in `iOSBackendTests` on the simulator.
- The closeout puts the demo's new iOS page beside the SwiftUI gallery in screenshots.
- People check what programs cannot: pressed looks, the menu under a held finger, haptics, a drag on the slider and divider.
