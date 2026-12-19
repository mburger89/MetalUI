# 507 — a menu Picker's label: `Picker(selection:content:label:)` (`feat/menu-picker-label`)

Date 2026-12-18, master `90fa8285`. Ruling `DA-G` (class A), divergence 264 (a `Label` label is not carried). Probe `docs/probes/swiftui-menu-picker-label.swift`, two identical runs.

## Report
MetalFlow: `Picker("Repo", selection:)` with `.pickerStyle(.menu)` shows only the selected item's title, and `Picker(selection:) { } label: { Text("Repo:") }` was wanted; its stand-in was item titles "Repo: <name>".

## What was found
MetalUI already draws a titled menu Picker as SwiftUI does: the title, 8 points, the pop-up button showing only the selected option, the title centred on the button, `.labelsHidden()` removing the title and naming the button (`PickerTitleRow`, `PickerTitleLayout`, `SR-G`, `LB-A`). The report was not reproducible for the string-title form; MetalFlow's own uses write `Picker("", ...)` (an empty title draws none, probe `P9`). What was missing is the `label:` form.

## Probe (SwiftUI, macOS 27.2)
`P1`/`P2`/`P8`: the static text "Repo" 32 x 16 at x 0, the pop-up button 73 x 24 at x 40 (gap 8), value = the selected title, no label; `P3`: "Repo:" 35 wide then the button; `P4`/`P5`: `.labelsHidden()` leaves the button alone, labelled by the title; `P9`: an empty title draws none; `P10`: a `Label` label draws its title only; `P6`: a grouped `Form` puts the title at the row's leading edge and the button at its trailing edge (MetalUI has no `Form`); `T1`/`T2`: a toolbar item draws the button alone, the title is the `NSToolbarItem` label (MetalUI's toolbar picker already carries `title`, `MD-I` item 3).

## Change
`Picker.init(selection:content:label:)` with `@ElementBuilder label: () -> Text`, calling the private initializer the string forms use, so every draw, measure and accessibility path is the title form's. MetalUI's menu button is 61 wide against SwiftUI's 73 and its title 31 x 18 against 32 x 16 (font metrics and chrome, unchanged and not this item's).

## Cost
No frame path changed. Fixture (a menu Picker of two `Text` options in a `VStack`, no accessibility client, `SWIFT_DETERMINISTIC_HASHING=1`), master `90fa8285` and this branch: title string 9 requests / 1193 allocations, label closure 9 / 1202, `.labelsHidden()` 8 / 869. The test pins requests exactly and allocations `<=` those.

## Tests (`MenuPickerLabelTests`, 5 functions, 9 cases)
Title before the button 8 apart and centred (string title, in an HStack); the label closure is the title; `.labelsHidden()` removes it for both forms; an empty title draws none; the cost pin. Mutations: the closure ignored reddened `aLabelClosureIsTheTitle`; `.labelsHidden()` ignored reddened `labelsHiddenRemovesTheTitle` and the cost test's third case; `PickerTitleLayout.gap` 8 to 4 reddened `aTitledMenuPickerDrawsItsTitleBeforeTheButton` (see the full run line for the result).

## Carried
A `Label` label (title only in SwiftUI) and a `Form`'s leading/trailing split.
