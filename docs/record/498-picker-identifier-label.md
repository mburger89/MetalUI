# 498 - A titled menu Picker's identifier names the control, not its title (`DA-F`)

Branch `fix/picker-identifier-label`, on master `f00e1dea`. Bismuth (peer app): `Picker("Permission", selection: $level) { ... }.pickerStyle(.menu).accessibilityIdentifier("permission-level")` put the identifier on the
title text and on the pop-up button, so a UI test querying it matched two elements; its workaround was `.labelsHidden()`. It believed SwiftUI puts it on the control alone.

## Probe

`docs/probes/swiftui-picker-identifier.swift` (compile with `swiftc -O`; `swift file.swift` fails to materialize symbols), two runs identical but for one object address. Bismuth is right about SwiftUI: the identifier is the control's
alone in every arm.

| Arm | Where SwiftUI puts the identifier |
|---|---|
| `M1` menu Picker, id after `.pickerStyle`; `M2` before it; `M4` in a `Form`; `M5` default style | the `AXPopUpButton` (value One); the title `AXStaticText` has none |
| `M3` menu + `.labelsHidden()` | one element, the `AXPopUpButton`, labelled `Permission` |
| `M6` menu, empty title | the `AXPopUpButton` |
| `S1` segmented; `R1` radio group | the `AXRadioGroup`; the title static text and the segments / buttons have none |
| `T1`, `T2` Toggle | the one `AXCheckBox` |
| `F1` TextField; `F2` in a `Form` | the `AXTextField` (a Form adds an unidentified title static text) |
| `L1` Slider with a label | the `AXSlider`; the label static text has none |
| `X1` `HStack { Text; Picker }.id(c)` | both children (a container overwrites, `DA-A`) |

## MetalUI before

Measured with the harness (`accessibilityClientActive`): `.menu` (`M1`, `M2`) published the identifier on the title static text and the pop-up button; `M3` already one element. Segmented and radio group named the radio
group only (`c`, options `c.1`, `c.2` by `SE-A`); Toggle, TextField, Slider one node each. So only the menu style was wrong: its box carried the picker's declarations as a plain generic node and the record 477
distribution handed the identifier to every leaf below it, the title included.

## Change

`Picker.requestMenuLayout` records the identifier in `PickerScope.identifier`; the menu branch of `Picker.prepaint` hands the box handlers with the identifier cleared; `PickerMenuButton.prepaint` writes
`scope.identifier` onto the button's node. Three lines; no element request; nothing per frame. No divergence.

## Cost

A menu Picker, 9 element requests on master and after, with and without an identifier and an accessibility client. Allocations (`SWIFT_DETERMINISTIC_HASHING=1`, idle redraw), master `f00e1dea`: no id 1241 /
1381 with a client, with an id 1251 / 1428; pinned `<=` those in `aMenuPickerCostsWhatItDid`; after the change none exceeds them.

## Tests and mutations

`PickerIdentifierTests`: `M1`/`M2` (one match, role, label, the title unidentified), `M3`, `S1`/`R1`, the Bismuth query across five styles, `X1`, `T1`/`F1`/`L1`, and the cost rule.
Mutations: reverting both source edits (the master run) reddened `aMenuPickersIdentifierNamesThePopUpButtonAlone` (both arms) and `theIdentifierMatchesExactlyOneElement` (styles 0, 1); keeping the identifier on the
box handlers (clear removed) reddened the same; the button not writing the identifier is the second batch below.
