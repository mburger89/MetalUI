# Segmented picker accessibility - decisions

Rulings for the per-segment accessibility elements of `Picker` (MetalFlow clicks a segment by identifier). Prefix `SE-`. Branch `feat/mf-segments`. Code: `Sources/MetalUI/Picker.swift`
(`PickerScope.identifier`, `TaggedElement.makeChrome`), `Sources/MetalUI/AXNode.swift` (`AXDeclarations.derivedIdentifier`), `Sources/MetalUI/AccessibilityTreeBuilder.swift`; tests:
`Tests/MetalUITestingTests/SegmentAccessibilityTests.swift` (plain imports). **Next unused: `SE-D`.** No divergence label was taken (SE-B).

## SE-A - segments were already elements; the gap was the identifier

**Ruling.** On the base, a segmented (and radio-group) `Picker` already published a `.radioGroup` node (the picker's label, its own identifier) with one `.radioButton` child per option: label from
the content's text, value `"1"`/`"0"`, `.selected` on the chosen one, a `press` action (the option's `onClick`, which writes the tag from input), the option chrome's rect as frame
(`DD-U`, test 1.17). That already matches AppKit (radio-button children). What was missing was an identifier: the content's `.accessibilityIdentifier` was folded away with the content, and the picker's
identifier reached the group only. Now an option publishes, in order: (1) the first identifier declared inside its content (put it on the content before `.tag`, e.g.
`Text("A").accessibilityIdentifier("a").tag(x)`; the fold is in `combine`, for the `.radioButton` role only, so `Button` and `Toggle` are unchanged); (2) `"<picker identifier>.<tag>"` where the
picker identifier is the one declared directly on the `Picker` and the tag is `String(describing: tag.base)` (an enum case is its name; `"mode.beta"`), carried as the internal
`AXDeclarations.derivedIdentifier` so it is a fallback an explicit identifier or a distributing ancestor beats; (3) none. Role: the existing `.radioButton` (not a new role). No public API
(the derivation is documented on `Picker`'s doc comment), so no inventory row.
**Pins.** `eachSegmentIsARadioButtonElementUnderTheGroup`, `aSegmentTakesTheIdentifierItsContentDeclared`, `aSegmentWithoutAnIdentifierDerivesOneFromThePickersAndItsTag`,
`aPickerWithoutAnIdentifierDerivesNone`, `clickingASegmentFoundByIdentifierSelectsIt` (a `MetalUITesting` `element(identifier:)` then `click`), `pressingASegmentElementSelectsIt`.
**Cost if wrong.** An identifier string tests depend on. No new handler-registering site (the option's existing `onClick` and `axNode`), so no D2 arm.

## SE-B - no divergence

**Ruling.** AppKit exposes segments as radio-button children and so do we, so nothing differs; the derived `<picker>.<tag>` identifier is an addition (SwiftUI derives none), not a difference in
an existing behaviour. The content-identifier fold on a radio button is unprobed against SwiftUI. Label 207 is unused; the header count is untouched.

## SE-C - a per-option `.help` is honoured, a per-option `.disabled` is ignored (record 469)

**Ruling.** Probe `docs/probes/swiftui-segment-disabled-help.swift` on macOS 27.2 (two identical runs): in SwiftUI's segmented `Picker`, `.help` written on one option is that segment's `toolTip(forSegment:)` and its
`AXRadioButton`'s `AXHelp` (arms H1, DH), the other segments none; `.disabled(true)` on one option changes nothing (`isEnabled(forSegment:)` true and `AXEnabled` 1 for every segment, D1, DH, and with the selected option
disabled, SD); `.disabled` on the whole `Picker` disables the control and every element (WD). MetalUI matches: `Text("B").help("...").tag(1)` lifts the content's help onto the segment's chrome (a new `StyledElement.tag(_:)`
overload carries the text, `TaggedElement.help`), which registers the tooltip over the segment's whole hit area (padding included, no other segment) and declares the segment's accessibility hint; a `.disabled` on an
option is ignored, nothing is built for it; the whole-picker `.disabled` already disabled every segment and is pinned now. Segmented style only: `.menu` and `.radioGroup` were not measurable under an `NSHostingView`
(the probe found no control), so they are carried. Click and arrow-key behaviour on a disabled option is unmeasured (a synthesized `mouseDown` selected nothing even when enabled), moot as SwiftUI leaves it enabled.
**Pins.** `Tests/MetalUITestingTests/SegmentHelpTests.swift`: `aSegmentsHelpIsItsAccessibilityHelpAndOnlyItsOwn`, `aSegmentsHelpShowsOverItsWholeHitAreaAndNoOtherSegments`, `aDisabledOptionIsStillEnabledAndSelectable`,
`aDisabledPickerDisablesEverySegment`, `aPickerWithoutOptionHelpCostsWhatItDid` (12 element requests, 2236 idle and 2201 after a selection change allocations, equal to master `b8fc6144`).
**Cost if wrong.** A picker with no per-option help pays one `String?` field per option and nothing else; a dynamic `as? any StyledElement` in `Element.tag` instead cost 3 more allocations a frame (so the overload).
No divergence (label 260 unused).

## SE-D - a menu Picker option's title is its `Text` through any wrapper, and its `.help` is the item's tooltip (record 474)

**Ruling.** Probe `docs/probes/swiftui-menu-picker-help.swift` on macOS 27.2 (two identical runs; a `.menu` Picker draws itself and could not be opened headlessly, so its options are read as the items of `Menu { Picker { ... } }`):
the item title is the option `Text`'s string whatever wraps it (`.help`, `.foregroundStyle`, `.font`, `.accessibilityLabel`, `.disabled`, T1-T6), and `.help` on the option is the `NSMenuItem.toolTip` (T1, T6, T9, also with `.disabled`);
`.disabled` on one option leaves the item enabled (T5, T6). MetalUI matches: `optionTitle` reads the `Text` through `OptionTextCarrying` wrappers (`EnvironmentScope`, `ModifiedContent`) with one shared lookup
`optionText(of:)` (a plain `Text` is the one cast it was), `TaggedElement.help` (`SE-C`'s overload) is recorded with the option (`PickerScope.options` gains `help`) and `PickerMenuOptions` sets `MenuNode.help`, which both
the native item (`PlatformMenuItem.help`, `NSMenuItem.toolTip`) and the drawn row (accessibility hint, usual tooltip, `MN-AL`) already carry. Before: `.disabled` after `.help` made the title the tag's description ("4"), and no menu
Picker option carried its help. **Carried:** a `Label` option's title is still the tag's description (SwiftUI shows its text, T7); `.foregroundStyle`/`.font` styling on an item (attributed title, T2/T3) is not built;
`.radioGroup`'s option help is unmeasurable (no control found); the standalone menu Picker's own pop-up was not read (human check).
**Pins.** `Tests/MetalUITests/MenuPickerHelpTests.swift` (6 tests) and `Tests/MetalUITestingTests/MenuPickerHelpCostTests.swift`: a menu Picker of plain `Text` options costs 11 element requests idle and open, 1420 and 1859
allocations at most (master `b70544ee`'s numbers on the same fixture).
**Cost if wrong.** A first version took the content as `Any`: boxing the option's content was +3 allocations a frame, so the lookup is generic. One `String?` per recorded option.
No divergence (label 260 unused).

## Mutations

Each applied to the declaration named, one at a time, against the six tests above (the radio-group arguments run both styles).

| # | Mutation | Reddened |
|---|---|---|
| SE-M1 | option `axNode` role `.radioButton` -> `.generic` | `eachSegmentIsARadioButtonElementUnderTheGroup`, `aSegmentTakesTheIdentifierItsContentDeclared`, `aSegmentWithoutAnIdentifierDerivesOneFromThePickersAndItsTag`, `aPickerWithoutAnIdentifierDerivesNone`, `clickingASegmentFoundByIdentifierSelectsIt` |
| SE-M2 | drop the radio-button fold of the content's identifier | `aSegmentTakesTheIdentifierItsContentDeclared`, `aSegmentWithoutAnIdentifierDerivesOneFromThePickersAndItsTag`, `clickingASegmentFoundByIdentifierSelectsIt` |
| SE-M3 | never set `derivedIdentifier` | `aSegmentWithoutAnIdentifierDerivesOneFromThePickersAndItsTag`, `clickingASegmentFoundByIdentifierSelectsIt`, `pressingASegmentElementSelectsIt` |
| SE-M4 | derived identifier wins over the content's | `aSegmentTakesTheIdentifierItsContentDeclared`, `aSegmentWithoutAnIdentifierDerivesOneFromThePickersAndItsTag`, `clickingASegmentFoundByIdentifierSelectsIt` |
| SE-M5 | option `onClick` writes nothing | `clickingASegmentFoundByIdentifierSelectsIt`, `pressingASegmentElementSelectsIt` |
| SE-M7 | option `value` always `"0"` | `eachSegmentIsARadioButtonElementUnderTheGroup` |

Not mutated: the frame (the existing `aSegmentedPickerMakesEverySegmentAsWideAsTheWidest` pins the rect arithmetic; the new test pins only distinct, ordered, non-empty rects).

## Carried

- `.accessibilityIdentifier` after `.tag(_:)` does not compile (`TaggedElement` is not a `StyledElement`); the identifier goes on the content first. SwiftUI accepts either order.
- The derivation reads the identifier declared directly on the `Picker`; one set by a wrapper around it (`.padding().accessibilityIdentifier(...)`) is not seen.
- Menu-style pickers record options without nodes (`SV-P`); no per-option element or identifier.
- A human VoiceOver run of `voiceover-script.md` C10a.
- `docs/rules/` and `CLAUDE.md` untouched (orchestrator); the rule to add: "a `Picker` option's identifier is the content's, else `<picker id>.<tag>`; the fold is `.radioButton` only".
