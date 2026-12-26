# Button, toggle and picker styles — decisions (prefix `BY-`)

Rulings for round 3, item R3-1: `ButtonStyle` and `PrimitiveButtonStyle` as open protocols, `.borderedProminent`,
`.link`, `toggleStyle(_:)` with an open `ToggleStyle`, and `.pickerStyle(.inline)`. Branch `feat/button-styles`. Code:
`Sources/MetalUI/ButtonStyle.swift`, `ToggleStyle.swift`, `Button.swift`, `Toggle.swift`, `PasteButton.swift`,
`Picker.swift`, `Frame.pointerOwner` (stamped in `Window.swift`). Tests: `ButtonStyleTests.swift`, `ToggleStyleTests.swift`,
`StyleCompileGuards.swift`. **Next unused: `BY-S`.** Divergence 885 (reserved 885–894; 886–894 unused). Supersedes `IX-E` item 2
(the closed `ButtonStyle` struct) and `DD-AB` item 7 / `IX-M` (the absent toggle styles and `.inline`).
**None of the looks is measured** (the probe capture draws no text and SwiftUI's chrome for these styles was not probed
in this round): sizes, fills and the pressed looks are MetalUI's, human check group BY.

## BY-A: `ButtonStyle` is SwiftUI's protocol, applied through the environment

`public protocol ButtonStyle { associatedtype Body: ElementGroup; @MainActor @ElementBuilder func makeBody(configuration:) -> Body }`
with `ButtonStyleConfiguration { role, label, isPressed }` (initialiser internal). `.buttonStyle(_:)` is an
`ElementGroup` modifier returning `EnvironmentScope<Self>` (the shape of `.controlSize`): it reaches every `Button` below,
the nearest writer wins, and it is available after a wrapper (`Button(..).padding(8).buttonStyle(.plain)` now compiles,
as in SwiftUI; `PE-R`'s separating arm moved to `.keyboardShortcut`). `Button` also has its own `.buttonStyle(_:)` returning
`Self` (a stored `ownStyle`, nearer than the environment), so `Button(..).buttonStyle(.plain).keyboardShortcut(..)` keeps compiling.
The style is stored in `EnvironmentValues` through a **custom key** (`ButtonStyleKey`), so it needs no fingerprint field:
the reading is the built-in look, or `EnvironmentReading.of(style)` for a custom style (a style that is `Equatable`
compares by `==`, one holding a closure is uncomparable and makes a retained subtree ineligible, `EE-F`).
**The old closed struct `ButtonStyle` is gone** and its call sites (`.plain`, `.bordered`, `.borderless`, `.automatic`,
`.glass`, `.glassProminent`) keep compiling; only code that named the type changes (`[ButtonStyle]` becomes
`[any PrimitiveButtonStyle]`, `docs/migration.md`). The built-ins are public structs — `DefaultButtonStyle`,
`BorderedButtonStyle`, `BorderedProminentButtonStyle`, `BorderlessButtonStyle`, `PlainButtonStyle`, `LinkButtonStyle`,
`GlassButtonStyle`, `GlassProminentButtonStyle` — all `PrimitiveButtonStyle`s with statics on
`PrimitiveButtonStyle where Self == …`, SwiftUI's shape. `Button` recognises them by an internal marker and draws its own
chrome (`ButtonLook`, the old `Kind`); their `makeBody` returns the bare label (delegating to one from a custom style draws the label alone).
A custom body is built **at layout**, every frame the button is laid out, as `ProgressView` builds its body (`ProgressViewStyle`
is the precedent), erased with `AnyElement` and laid out under the button's own id inside one `Box` that carries the
button's handlers, focus ring and (chrome-dropped) decoration. `Button.Layout`/`PrepaintState` are enums
(`Picker`'s precedent): the chrome arm is today's box byte for byte, so every existing `Button` test stands.

## BY-B: `PrimitiveButtonStyle` and `trigger()`

`PrimitiveButtonStyleConfiguration { role, label, trigger() }`. A primitive style owns the click: `Button` registers **no**
`onClick`, so `configuration.label.onClick { configuration.trigger() }` is the usual body and a style that never triggers
runs nothing on a click. `trigger()` runs the action (or a caller's `.onClick`, `DD-R` item 1's replacement rule). It can be
called any number of times. SwiftUI's behaviour for a never-triggering style, and for the accessibility action, is
**unprobed**; the choice here follows from the type (the style gets the interaction).

## BY-C: what `Button` keeps under a custom style

Focusable (Tab reaches it), a focused Space runs the action (`ControlKeys.activatesButton`; Return only off macOS, as before),
the keyboard shortcut, the `.disabled` gate in `registerHandlers`, the 0.5 disabled scope and the 2-point focus ring — all
unchanged, all on the outer `Box`. A `ButtonStyle` (not primitive) also keeps the click and the accessibility press, because
the outer box carries `onClick` (a clickable generic node is a button, `AB-G`). **A primitive style's accessibility press
comes from whatever clickable element its body declares** (its own `onClick`); the outer node is focusable and keyed but
has no `onClick`, so a primitive style that attaches none has no accessibility press (a documented limit, carried to
the human check BY with VoiceOver).

## BY-D: `isPressed` is a layout-time answer from the previous frame's hitboxes

SwiftUI's `isPressed` is true while the pointer is pressed on the button **and** over it (probe `B0`–`B2`). MetalUI resolves
hover only after prepaint (`Frame.resolveHover`), but a style's body is built at layout. `Window` therefore stamps
`Frame.pointerOwner` — the topmost opaque hitbox owner under the **current** pointer position in the **previous** frame's
captured hitboxes (`topmostHitboxOwner`) — and a custom button reads `activeElement == id && pointerOwner == id`. This is exact
while the layout under the pointer did not move; when it did, `paint` compares its own resolved `isActive && isHovered` with the
value the body was built with and calls `requestAnotherFrame()` (a correction frame, not an animation). A bare `Frame`
(no window, no pointer) is never pressed. The built-in chrome keeps its paint-time wash (`IX-E` item 3), unchanged.
`.equatable()` subtrees do not replay under a pressed element (`SB-X`), so a custom pressed look inside one still updates.

## BY-E: `StyleLabel`

`configuration.label` is a `StyleLabel`: a public, MetalUI-only styled element (`StyledElement`, so `.padding`, `.background`,
`.onClick`, `.frame(width:)`… apply as to a `Box`) that holds the button's or toggle's label content erased in an `AnyElement`
built at layout inside one `Box` (so the label is one extra flex node). `ButtonStyleConfiguration.Label` and the other two
configurations' `Label` are typealiases of it, so SwiftUI's `Configuration.Label` spelling compiles. It exists as a named public
type because the configurations are public and `Element` conformances cannot be opaque here.

## BY-F: `ToggleStyleConfiguration` and `isMixed`

`ToggleStyleConfiguration { label, @Binding isOn, @Binding isMixed }`, SwiftUI's shape (`@Binding` is a property wrapper here
too, so `configuration.isOn`, `configuration.isOn.toggle()` and `configuration.$isOn` all work). `isMixed` is `Binding.constant(false)`:
`Toggle(sources:isOn:)` is not built, so a toggle is never mixed. The initialiser is internal.

## BY-G: `.borderedProminent` and `.link`

`.borderedProminent`: the bordered metrics (padding and strut by `controlSize`), the fill `controlAccent` (accent in the key
window, the separator colour out of it, `IX-H`), no border, and a **white** label — the label's `foregroundStyle` is set in a
`withEnvironment` around the box in all three phases (as `EnvironmentScope` does), so a `Text` naming its own colour keeps it.
Pressed it takes the bordered style's `.textPrimary` 12 % wash. `.link`: the plain look (label alone at its own size, 60 % while
pressed) with the label in the accent colour. SwiftUI's pointing-hand cursor and hover underline for links are **not**
drawn (carried: `.pointerStyle(.link)` exists, `CI-J`, but wiring a built-in style to it was not asked and not measured).

## BY-H: `ToggleStyle` is SwiftUI's protocol, applied through the environment

As `BY-A`, with a custom key `ToggleStyleKey`, `.toggleStyle(_:)` on every `ElementGroup` (`EnvironmentScope<Self>`) and on `Toggle`
(`Self`, stored `ownStyle`). Built-ins: `DefaultToggleStyle` (`.automatic`, the checkbox on macOS), `CheckboxToggleStyle`,
`SwitchToggleStyle`, `ButtonToggleStyle`, statics on `ToggleStyle where Self == …`. **`.checkbox` is the unstyled `Toggle` byte for
byte.** A custom body keeps the toggle's behaviour: a click, a focused Space and an accessibility press write `!isOn` once
(`DD-S`), the node is published as a `.checkBox` with value `"1"`/`"0"`, the focus ring and disabled scope surround the body.
A style that writes `configuration.isOn` from an `onClick` of its own also works: that element is the topmost hitbox, so
the press reaches it and not the toggle's outer `onClick` (one write, `theConfigurationReportsNotMixedAndItsBindingWrites`).

## BY-I: the `.switch` and `.button` looks

`.switch`: a 38×22 capsule track (accent when on, `.surfaceSecondary` with a 1-point separator border off), an 18-point white
knob inset 2, at the leading end off and the trailing end on, the label 7 after the track. The track is the row's indicator
`Box`; the knob is a `PaintPass.fill` in `paint` positioned from the row's bounds (the track is vertically centred), so it **snaps**
(divergence 885) and no layout id changes: the indicator stays id `[0, 0, 0]` and the label `[0, 0, 1]` in every style.
`.button`: the bordered button's metrics (the indicator is a zero-wide strut of the metrics' height, gap 0), fill `.surfaceSecondary`
with the separator border off and the accent fill with a white label on. No pressed look, no animation of the fill beyond what
the decoration already animates. All metrics are MetalUI's.

## BY-J: `.pickerStyle(.inline)`; `PickerStyle` stays a struct

`PickerStyle.inline` is offered and is `radioGroup`'s kind: on macOS SwiftUI draws `.inline` as the radio-group column, and so
does MetalUI, byte for byte (`anInlinePickerDrawsAsTheRadioGroup`, with the segmented look as the separating arm). The *protocol*
form of `PickerStyle` (a custom picker style) is **carried**, not built: a custom picker style needs the option-scope machinery
(`DD-V` item 2) exposed as a configuration, which is a second design and was not asked. It stays in "Not offered" in
`docs/divergences.md`, with `ProgressViewStyle`/`TextFieldStyle`'s closed forms.

## BY-K: a style struct's `@State` and `@Environment` are bound

A style is not an element, but SwiftUI styles may hold `@Environment` (the common `@Environment(\.isEnabled)`) and `@State`. `Button` and
`Toggle` run `StateBinder.bind(style, in: frame, id: buttonID)` before `makeBody`, the call `AnyElementBox` makes for an
erased element, so a style's `@Environment` reads the button's environment (a `.controlSize(.large)` scope reaches it) and its
`@State` slots are the button's `$state<n>` entries (the button declares none of its own). Pinned by
`aStyleStructsEnvironmentPropertiesAreBound`. No divergence label.

## BY-L: `buttonBorderShape(_:)` and `ButtonBorderShape` (Alloy gap G46, record 294)

SwiftUI's `buttonBorderShape(_:)` (iOS 15, macOS 12) writes an environment value that the bordered button styles read; `ButtonBorderShape` has `.automatic`, `.capsule` and `.roundedRectangle(radius:)` (macOS 14), `.roundedRectangle` and `.circle` (macOS 14), read from the macOS 27 SDK's `SwiftUI.swiftinterface`. MetalUI offers all five spellings as a `Hashable, Sendable` value (`radius:` is `Pixels`) and `ElementGroup.buttonBorderShape(_:)`, an environment write (`EnvironmentValues.buttonBorderShape`, internal as SwiftUI's `_buttonBorderShape` is), the nearest writer winning, reaching a retained subtree through the key's `Equatable` value (`EE-F`).

**Who reads it.** A `Button` drawing the **bordered chrome** (`.bordered`, `.borderedProminent`, the automatic style) writes the radius at paint from its own bounds, so the fill, the 1-point border, the pressed wash and the 2-point focus ring all follow it: `.capsule` and `.circle` are half the shorter side, `.roundedRectangle` is 5 (the chrome's), `.roundedRectangle(radius:)` is the radius clamped to half the shorter side. `.glass` and `.glassProminent` already drew a capsule: `.automatic`, `.capsule` and `.circle` keep it (the same `GlassBox`, so `.automatic` is byte-identical) and `.roundedRectangle` draws a `RoundedRectangle` glass (the radius written to the decoration for the fallback). `.plain`, `.borderless`, `.link` and a custom `ButtonStyle`/`PrimitiveButtonStyle` draw no border of the button's own and ignore it. A caller's own `.cornerRadius(_:)` on a bordered `Button` outranks it (the shape applies only where the radius is still the chrome's own, as `dropChrome` treats the other chrome fields); a glass button has no such field and always follows the shape. Metrics (padding, strut height) are unchanged by the shape. Hit areas stay the button's rectangle: MetalUI's hitboxes are rectangles for every rounded control (a corner's few pixels are the only difference).

**`.automatic` is today's look**, pinned by `anAutomaticBorderShapeDrawsTheSameSceneAsNoModifier`.

**Absent (class R, `docs/divergences.md` "Not offered").** SwiftUI's `ButtonBorderShape` is also a `Shape` (macOS 14) and `Shape.buttonBorder` returns the environment's shape; MetalUI's `Shape` protocol is main-actor isolated, so a `Shape` cannot be the default of an environment key, and a shape cannot read the environment. `ButtonBorderShape` is a plain value there. `.circle` on a non-square button: SwiftUI's is unmeasured (a probe capture is blank on macOS 27, `swiftui-segmented-thumb.swift`'s record); MetalUI draws half the shorter side, a circle on a square label and a capsule on a wider one.

**Cost if wrong.** One environment key and one paint-time radius; deleting it restores the old fixed radii.

## BY-M: which controls read it (Alloy gap G46)

`Menu` and the menu `Picker` (`.pickerStyle(.menu)`, the automatic one) are drawn by an internal bordered `Button` reading the environment's style (`MN-H` item 1, `SV-P`), so both honour `buttonBorderShape` with no code of their own; `.menuStyle(_:)` does not exist in MetalUI, so the "button" menu is the only menu. The pressed look and the focus ring follow the shape. The radio-group and inline pickers, `Toggle` and `Stepper` have no border shape and ignore it. The segmented `Picker` ignores it and has its own MetalUI-only option (`SD-E`): SwiftUI's segmented control on macOS is an `NSSegmentedControl`, which the macOS 27 SDK documents no `buttonBorderShape` for, and a capture to read it is blank, so MetalUI does not guess that a container's `.buttonBorderShape(.capsule)` reshapes it. Probe evidence for which SwiftUI controls honour it on macOS: none could be captured (every offscreen capture is blank, record 260); the declarations and availability above are the evidence.

## BY-N: a menu `Picker` is exactly its ideal at or above it, and its chevron never wraps (Alloy composer pills, record 302)

Alloy's composer row (`HStack { Picker("Mode", ...).buttonBorderShape(.capsule); Menu("Model") { ... }.buttonBorderShape(.capsule) }`) drew the picker 36 tall beside a 24-tall `Menu`, its value at the top left and the chevron wrapped under it at the bottom right. **Not the shape's**: `.automatic` drew the same. Two causes, both fixed:

1. **The title row was the generic flex row.** A labelled menu `Picker` laid its title and button as a legacy row whose children were compressed by an even share, so a lone picker proposed 200 (ideal 152.2: the title, 8 and a 109-wide button) came out 98 wide. It now uses the segmented picker's title row (`PickerTitleRow`, `SR-G`, probe SG3): the title at its ideal, the button the remainder; a proposal of at least the ideal gives exactly the ideal (109 x 24 button), below it the title is squeezed last, the floors unchanged (the `Picker.menu` pins at 0 and 50 stay 67 and 67 x 64).
2. **The chevron wrapped.** ` ⌄` is a separate text in the label row; when the button was narrower than title plus chevron it wrapped under the value (36 tall). It is `lineLimit(1)`: a compressed button stays one line (24 tall, the chevron on the value's line), so a picker is as tall as a `Menu` at every width.

**What remains, and matches SwiftUI.** An `HStack` serves its least flexible child first and offers it half the remaining width. The probe-measured pins give the picker 67 to 112.56 (flexibility 45.6) and `Menu(Actions)` 24 to 80.66 (56.7); in the Alloy row the numbers are 106 to 152.2 (46.2) and 24 to 73.5 (49.5). The picker goes first and is offered (W - 8) / 2, so for a row narrower than 2 x 152.2 + 8 (about 312) it is narrower than its ideal even though the leftover after the Menu would fit it (W = 300: 101 wide). That is the algorithm on SwiftUI's own measured flexibilities, so it stands; an app that wants the ideal writes `.fixedSize()` on the picker (verified: 109 x 24 at every width). `.automatic` and every shape draw the same scene as before at and above the ideal.

**Stack (`PE-K`).** CI's Windows job overflowed its 1 MB test thread on the beside-a-Menu row: a debug build holds a slot for every copy of the options (three are about 12 KB, a `Picker` was 16.7 KB) in every frame. The options now live on the heap with copy-on-write (`OptionRow` over `HeapContent`; the menu's `OptionSink` holds a fresh heap copy per frame, built out of line) and the menu's box and layout sit in a `MenuState` object the picker's `Layout` owns: a `Picker` is 4.9 KB. `StackMeter` through `stackHighWater`, macOS debug, a tree of a `VStack` over the picker: lone 482 to 239 KB, beside a `Menu` 1 017 to 340 KB, segmented 283 to 179 KB. No behaviour change. Pinned by `aMenuPickersStackStaysWellUnderAWindowsThread`.

Pinned by `aMenuPickerBesideAMenuIsOneLineAndAsTallAsTheMenu` and `aMenuPickerGivenItsIdealWidthIsExactlyItsIdeal`. No divergence label.

**Cost if wrong.** The menu `Picker`'s title row is the segmented one and its chevron has a line limit; reverting both restores the 98 x 36.

## BY-O: a menu `Picker`'s chevron does not shrink (Alloy composer pills, record 306)

With `BY-N` merged, Alloy's row (`HStack { Picker(...); Menu(...); Menu(...) }`, all `.capsule`) drew the picker's capsule as "Auto" and empty space, no chevron, while both `Menu`s showed theirs. **Cause (measured):** `PickerMenuLabel` is a flex row of the fixed-width title box (the widest option) and the ` \u{2304}` text, and both had the default `flexShrink` of 1. A row too narrow for the three controls compresses the picker (98 against its 109 ideal at row widths 200 to 340); the row's deficit was shared in proportion to base size and the chevron's `lineLimit(1)` text was left narrower than its glyph, so no glyph was painted (probe: the picker's last glyph "o" at x 44 in a capsule 12 to 110; the chevron glyph was absent, not clipped or filled in the capsule's colour). At 600 wide (ideal) it painted at 261 in a 172 to 281 capsule. **Fix:** the chevron sits in a `Box` with `flexShrink = 0`, and the title (`lineLimit(1)`) is a frame with `idealWidth`/`maxWidth` the widest option and `minWidth` that less the chevron's measured width. Squeezed, the title truncates and the indicator stays, as SwiftUI's macOS menu `Picker`; the floors are the old ones (`Picker.menu` 67, the lone picker about 98 at its widest) and the ideal is unchanged (109 x 24, `BY-N`). A rigid title with a rigid chevron was tried first: it never compressed (110 at a 60 frame) and moved the `Picker.menu` pin to 78.4.

Pinned by `aMenuPickerBesideMenusAlwaysPaintsItsChevronInsideItsCapsule` (widths 600 to 200, red on the old row at 340 to 200: the rightmost glyph in the capsule has width, lies within it and ends within 16 of its right edge). No divergence label.

**Cost if wrong.** Reverting the row restores a chevron-less capsule in any row narrower than about 340.

## BY-P: a menu `Picker`'s title never wraps; the selected value's title gives way first (Alloy composer pills, record 307)

Alloy's row (`HStack { Picker("Mode", ...); Menu("Model"); Menu("Effort") }`, all `.capsule`) in a 300 to 320 wide column drew the picker's own title "Mode" as "Mod" / "e". **Probe (`docs/probes/swiftui-picker-label-compression.swift`, macOS 27):** SwiftUI's picker keeps its title whole on one line and shortens the capsule first (the capsule 123 wide at the ideal, 54 at a 97-wide picker, 41 at 75), and the picker is 24 tall down to 280; only below that, with the capsule at its floor, does the title wrap. It is never given less than the leftover after the menus. **Cause:** `BY-O`'s title floor (the widest option less the chevron, about 70 in the capsule) was higher than the capsule SwiftUI allows, so `PickerTitleLayout` squeezed the title to 12 wide. **Fix:** the selected-value title's `minWidth` is the old floor capped at 24 (it truncates, `lineLimit(1)`; the chevron stays, `BY-O`), so the capsule is 62 wide at its floor and the picker's own title keeps its line down to a picker about 105 wide; ideal 109 x 24 is unchanged (`BY-N`). A floor of 0 matched SwiftUI's capsule even closer but moved the probe-measured `Picker.menu` zero floor 67 to 43.4 (`ProposalControlsTests`), so the cap is the smallest that keeps that pin (the old floor of the short `Alpha`/`Beta` titles there is 23.6). Below a row that cannot give the picker 105 the title still wraps, as SwiftUI's at about 85; MetalUI's `Menu`s are narrower than SwiftUI's, so its rows fit where SwiftUI's compress. Plain `Text` squeezed in an `HStack` breaks mid-word in SwiftUI as in MetalUI ("sourcekit-" / "lsp", then character by character), so that case is not a divergence.

Pinned by `aMenuPickersTitleNeverWrapsWhenTheRowIsNarrow` (`Mode`, `Model`, `Effort`, widths 600 to 280; red on the `BY-O` floor at 360 to 280). No divergence label.

**Cost if wrong.** Restoring the floor brings back the wrapped title in any row narrower than about 360 (Alloy's row at 300 to 320).

## BY-Q: the checkbox draws a checkmark when it is on (Alloy Settings, record 466)

Alloy's Settings page showed an on checkbox as a bare accent square, indistinguishable from an off one at a glance. **Probe (`docs/probes/swiftui-checkbox-checkmark.swift` C1-C4, macOS 27.2, 1x, light and dark, key and not key, enabled and disabled; two identical runs):** SwiftUI's on checkbox is a 16 by 16 flat box with a round-capped checkmark stroke inside it, ink spanning x 3...12 and y 3...12; `#FFFFFF` on the accent while the window is key, the primary label colour on the grey box (`#2C2C2C` light, `#E8E7E7` dark) while it is not, a dim mark on a grey box when disabled. A least-squares fit of a round-capped stroke to the key-window pixels gives (4.05, 8.73), (6.81, 11.99), (11.69, 4.82), width 2.13, in the 16-point box.

**Ruling.** `Toggle.paintCheckmark` draws that stroke over an on `.checkbox` box as **one cached image quad**: `CheckmarkImage` rasterizes it once (`PathRaster.stroke` through `RasterCache.tint`) per box device size, colour and direction and `pass.drawImage` places it, scaled by 14/16 to MetalUI's 14-point box (`DD-S`), at the indicator's place (leading edge, vertically centred, snapped to a device pixel, reflected under right-to-left, `LD-A`). Colour: white while `controlActiveState` is `.key`, `textPrimary` otherwise (the box is `controlAccent`'s grey then). A disabled on box is the `separator` token under the control's 0.5 scope (not the accent) and its mark `textPrimary` at 0.6, so 0.3 under the scope (the probe's `#BDBDBD` on `#F0F0F0` is 0.26 of the way to the label, `#757575` on `#3E3C3C` 0.32; the theme's tokens are MetalUI's palette, not SwiftUI's greys). An off box draws nothing; `.switch` and `.button` have no mark. The cache holds 16 textures at most and clears at the limit. The box itself (14 points, the separator border when off) is untouched: SwiftUI's 16-point flat box is divergence 257. The mixed dash is not drawn: `isMixed` is never true (`Toggle(sources:)` is carried). A first version drew a `Path` per box per frame and cost about 60 allocations a box; a path's raster key and its translated geometry were the bulk.

**Cost.** No element, no layout node: a window of 20 checkboxes asks 60 element requests off or on, as master. A rebuilt frame (`SWIFT_DETERMINISTIC_HASHING=1`): all off 8337 as master; all on 8908 against master's 8603 (+305, about 15 a box); a lone on box 491 against 480 (+11). One texture is rasterized per scale, colour and direction, never per box or per frame. Under a `scaleEffect` the texture is resampled like any image. A frame in which nothing changes does not redraw.

Pinned by `anOnCheckboxDrawsOneMarkInsideItsBoxAndAnOffBoxNone`, `theMarkIsWhiteInAKeyWindowAndTheTextColourOtherwise`, `theMarkFollowsTheBoxUnderRightToLeft`, `aWindowOfCheckboxesCostsMastersElementRequests`, `aDisabledOnBoxIsGreyWithADimMark` and `theMarkIsRasterizedOnceAndTheCacheIsBounded`.

**Cost if wrong.** Reverting restores the bare accent square: an on checkbox cannot be told from an off one in a window that is not key, where the grey box is nearly the off box's colour.

## BY-R: the mark on a light accent is black, and `.controlAccentForeground` (Bismuth, record 533; amends `BY-Q`)

Bismuth's lilac accent (`#BD93F9`) put a white checkmark on it at 2.4:1. **Probe (`docs/probes/swiftui-control-tint.swift`, two identical runs):** SwiftUI's key-window mark is `#FFFFFF` for every tint of relative luminance up to 0.469 (including `#BD93F9`, 0.385) and `#000000` from 0.515, over 26 tints. So SwiftUI's lilac mark is white too.

**Ruling.** Two parts. (1) Class A: in a key window an enabled on box's mark is black when the accent's luminance is above 0.49 and white otherwise (`prefersDarkMark(on:)`, shared with `SD-F`'s segment label). The theme's default accents (0.15 light, 0.36 dark) stay white; a custom theme with a light accent now draws a black mark. Not key and disabled are `BY-Q`'s. (2) Class M: `.controlAccentForeground(_ color: Color?)` on `ElementGroup` sets the mark's colour and the tinted selected segment's label; `nil`, the default, is the rule. It is a custom environment key (no fingerprint field, `BY-A`), for an app like Bismuth whose lilac needs black where SwiftUI's rule says white.

**Cost.** No element: 60 requests for 20 boxes off or on, and record 466's allocation pins hold (8337 / 8908 / 491). The luminance check allocates nothing. The mark's cache stays at most 16 textures.

**Cost if wrong.** Reverting (1) returns white marks on yellow (1.5:1); (2) is the only way to a black mark on a mid-luminance accent.

## Carried

- A custom `PickerStyle` protocol, and `ProgressViewStyle`/`TextFieldStyle`/`LabeledContentStyle` as protocols.
- A pressed look for `.button` toggles and for `.link`'s hover cursor; a sliding switch knob (885).
- `ToggleStyleConfiguration.isMixed` ever being true (`Toggle(sources:)`).
