# 474 - Menu Picker option title and help (`SE-D`)

Branch `fix/menu-picker-help`, on master `b70544ee`. Alloy: in a `.pickerStyle(.menu)` Picker an option written `Text("Side by side").help("...").tag(x)` showed the tag's description as its title and lost its help.

## Probe

`docs/probes/swiftui-menu-picker-help.swift` (two identical runs, output recorded in it). A `.menu` Picker draws itself under an `NSHostingView` (no `NSPopUpButton`, nothing opens headlessly), so the options were read as the items of
`Menu { Picker { ... } }`. SwiftUI's item title is the option `Text`'s string through `.help`, `.foregroundStyle`, `.font`, `.accessibilityLabel` and `.disabled`; the option's `.help` is the item's `toolTip` (also under `.disabled`);
a `.disabled` option stays enabled. A `Label` option's title is its text. Unmeasured: the standalone Picker's own pop-up.

## Design

Master already read a plain `Text.help(..)` (`Text` is a `StyledElement`, `help` returns `Text`) correctly; what broke was `.disabled` (an `EnvironmentScope<Text>`, title "4") and the help never reaching the item. `optionText(of:)` is
the one lookup (`Text`, else an `OptionTextCarrying` wrapper: `EnvironmentScope`, `ModifiedContent`); `PickerScope.options` carries `help` from `TaggedElement.help` (`SE-C`'s overload); `PickerMenuOptions` sets `MenuNode.help`, which
the native `PlatformMenuItem.help` and the drawn row's hint and tooltip (`MN-AL`) already read. A generic parameter, not `Any`, so the content is not boxed (+3 allocations a frame otherwise). The toolbar picker shares `optionTitle`.

## Cost

Menu Picker of three plain `Text` options, harness window drawing its menus: 11 element requests idle and open; master 1420 idle and 1859 open allocations, this branch the same or fewer (pins `<=` master's).

## Tests and mutations

`MenuPickerHelpTests` (6: the Alloy shape on the native request, every wrapper, no `Text`, the drawn row's hint, the drawn row's tooltip, a segmented Picker unchanged) and `MenuPickerHelpCostTests` (1).
With the whole change reverted (master): the Alloy-shape test (help nil), the wrapper test (titles "4", "5", help nil) and the drawn hint test go red. Single mutations: drop `help: option.help` in `PickerMenuOptions` reddened the Alloy-shape,
wrapper, drawn-hint and drawn-tooltip tests; remove the `EnvironmentScope: OptionTextCarrying` conformance reddened `everyWrapperAroundAnOptionsTextKeepsItsTitle`; the fallback returning `""` reddened
`anOptionWithNoTextFallsBackToTheTagDescription`; `optionText(of: Any)` (boxing) reddened both allocation pins of `aMenuPickerOfPlainTextCostsWhatItCostOnMaster`.

Carried: `Label` option title, attributed item styling, `.radioGroup` help.
