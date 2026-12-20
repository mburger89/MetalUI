# Dashboard accessibility identifiers - decisions

Rulings for three identifier bugs MetalFlow's Dashboard found. Prefix `DA-`. Branch `fix/mfd-ax`. Code: `Sources/MetalUI/AccessibilityTreeBuilder.swift` (unchanged), `Sources/MetalUI/AXNode.swift` (`fillControl`), `TextField.swift`, `TextEditor.swift`; tests `Tests/MetalUITestingTests/IdentifierPropagationTests.swift`; probe
`docs/probes/swiftui-accessibility-identifier-nesting.swift` (header carries the recorded output). **Next unused: `DA-F`.** No divergence label taken.

## DA-A - refuted: SwiftUI overwrites a descendant's identifier; use `.contain`

**Evidence (probed).** `docs/probes/swiftui-accessibility-identifier-nesting.swift`: `VStack { Text(a).id(a); Button(b).id(b) }.accessibilityIdentifier(screen)` publishes both children
as `id=screen` (X1, X3) and the container has no element; with `.accessibilityElement(children: .contain)` the container is a group `id=screen` whose children keep `a` and `b` (X2).
**Ruling.** An earlier DA-A made a plain container yield to descendants' own identifiers. **Withdrawn**: SwiftUI is the design authority, so `IX-W` item 2 / N5 distribution stands exactly as on
the base, the source change and divergence 207 were reverted (207 never merged, so it is unused). An app wanting a findable container with identified children writes `.accessibilityElement(children: .contain)`.
**Pins.** `aContainedContainerIsAGroupWhoseChildrenKeepTheirIdentifiers` (X2; MetalUI's `.contain` already behaves like SwiftUI, no source change) and
`withoutContainTheContainerIdentifierOverwritesTheChildrenAsInSwiftUI` (X1/X3).

## DA-B - modifier order: not reproduced as an identifier loss

**Finding.** Probed against MetalUI on this base with the harness: `.disabled(true).accessibilityIdentifier("x")` and the reverse both publish the identifier, over stacks of text/buttons,
`ProposalText`, `Color`/`Rectangle`, `Spacer`, an empty stack, proposal components, and across a runtime toggle of the disabled flag. SwiftUI keeps it in both orders (M1, M2). The wrapper
modifiers `.opacity`, `.help`, `.onHover`, `.contextMenu`, `.padding`, `.frame`, `.background`, `.clipped`, `.allowsHitTesting`, `.shadow`, `.blur`, `.onTapGesture`, `.onAppear`, `.task`,
`.focusable`, `.id` between a proposal element and the identifier all keep it. Spellings that cannot work are compile errors, not silent: on a legacy element (`Button`, `Text`) `.disabled(_)`
returns `EnvironmentScope<Self>`, which has no `accessibilityIdentifier` (write the identifier first), and `keyboardShortcut` exists on `Button` only (returns `Self`).
**One real asymmetry, not changed.** An identifier wrapper written *outside* a disabled scope registers enabled (its record is not under the scope), so a leaf with no element of its own
(a `Color` marker) reads `isEnabled == true` for `.disabled(true).accessibilityIdentifier` and `false` for the reverse. The identifier is intact; the flag differs; fixing it needs the outer
wrapper to read an inner scope.
**Ruling.** No source change; the order is pinned by `disabledThenIdentifierEqualsIdentifierThenDisabled` (over interactive content) and `anIdentifierSurvivesAWrapperWrittenBeforeIt`
(17 wrappers). If MetalFlow has a failing spelling, it needs the exact expression.

## DA-C - an identified text field keeps its role and text

**Cause.** `TextField` and `TextEditor` published their `.textField`/`.textArea` node (placeholder label, text as value) only `if handlers.axNode.isEmpty`; any declaration (an identifier,
a label, a hint) made the node non-empty, so the element fell back to a generic group with no value. **Ruling.** `AXNode.fillControl(role:label:value:)` fills `role` while `.generic` and
`label`/`value` while `nil`, keeping declarations. So `TextField(...).accessibilityIdentifier("x")` is the `.textField` element, `.value` its text, and `.accessibilityLabel` overrides the
placeholder label. `TextEditor` likewise (`.textArea`). **`SecureField` does not exist in MetalUI** (no secure text rule to follow); nothing is exposed for it, and one added later must pass
`value: nil`. `List` has the same `isEmpty` gate (`AXNode(role: .container)`) and was left alone.
**Pin.** `anIdentifiedTextFieldPublishesItsTextAsValue`. **Cost if wrong.** A declared value on a field is still respected (never overwritten).

## DA-D - an identifier written over a scroller names the scroller, however it is reached (record 477)

**Evidence (probed).** `docs/probes/swiftui-container-identifier.swift`, two identical runs. On a `VStack`, `Group`, a custom view and (over children with and without their own ids, and over `Button` children) the identifier
overwrites every descendant element and the buttons stay `AXButton` (`V1`, `V2`, `G1`, `G2`, `C1`, `C2`, `P1`): **Plexus's belief that SwiftUI keeps the child's own identifier is wrong for these**, and DA-A stands. On a `ScrollView` the
identifier is the `AXScrollArea`'s and every child keeps its own, with or without ids of their own (`S1`, `S2`), and **that holds however the identifier reaches the scroller**: after `.frame` or `.padding`, before `.frame`, on a custom view
whose body is the scroller, on a stack around it, written twice (the outer wins) (`W1`..`W6`). A `Button` with `.accessibilityElement(children: .combine)` in a scroller keeps `AXButton` and its own id (`P3`).
**Cause.** MetalUI's `ScrollView.accessibilityIdentifier(_:)` / `ProposalScrollView`'s (`SP-N`) is a member of the scroller, so only that exact spelling named the scroller; any other (`.frame` first, a stack or component around it) wrote the
generic modifier on a plain container, which distributes onto the leaves. That is Plexus's `inspector`.
**Ruling.** `AccessibilityTreeBuilder` records a **stand-in** for each built-in scroller (a hitbox with `scroll` and a non-zero `scrollContent`) that published no node and has recorded content, only when a plain generic element declared an
identifier (a bool read while collecting the records, so an app with no container identifier pays nothing). The distribution gives a stand-in an identifier that reaches it as its own (a `.contain` group; its content takes none) and drops it
otherwise. No source change to the modifiers, no element request. Geometry is the hitbox's (the clipped viewport).
**Pins.** `ContainerIdentifierTests`; no new divergence (the scroller publishes a group not an `AXScrollArea`: 250).

## DA-E - a clickable element that combines its own text stays what it is (record 477)

**Evidence.** `P3`: `Button("row") {}.accessibilityElement(children: .combine).accessibilityIdentifier("r")` is an `AXButton` with its label and id. MetalUI published a static text (Plexus's report: palette rows lost their button role under
`.combine`). **Ruling.** In `combineElements` the no-interactive-descendant arm keeps the node's own published role when the node itself is interactive (clickable, declared action or focusable), else a static text as before.
**Pin.** `aPaletteOfIdentifiedButtonsKeepsEachIdAndRole`.

## DA-F - a titled Picker's identifier names the control, not its title (record 498)

**Evidence (probed).** `docs/probes/swiftui-picker-identifier.swift`, two identical runs. On a titled `.menu` Picker (`M1`, before or after `.pickerStyle` `M2`, in a `Form` `M4`, default style `M5`) the identifier is the `AXPopUpButton`'s and the title's `AXStaticText` has none; with `.labelsHidden()` one element, the button, labelled by the title (`M3`); `.segmented` and `.radioGroup` name the `AXRadioGroup` alone (`S1`, `R1`); `Toggle`, `TextField` and `Slider` publish the control only (`T1`, `F1`, `L1`). A container still overwrites its children (`X1`, `DA-A` stands). Bismuth's report is right.
**Cause.** A menu Picker's box carried the picker's declarations, a plain generic node, so the record 477 distribution handed the identifier to the title `Text` as well as the pop-up button. The segmented and radio-group pickers already set a role on the box (no distribution); `Toggle`, `TextField`, `Slider` fill one node.
**Ruling.** `Picker.prepaint`'s menu branch clears the identifier from the box's handlers, and `PickerMenuButton` takes it from `PickerScope.identifier` (set in `requestMenuLayout`) onto the button's own node. Only a menu Picker changed; nothing is added per frame and no element request.
**Pins.** `PickerIdentifierTests`.

## Mutations

Each applied to the declaration named, against `IdentifierPropagationTests`.

| # | Mutation | Reddened |
|---|---|---|
| DA-M8 | `ProposalElementGroup.accessibilityElement(children:)` no longer writes `childBehavior` (the `AccessibilityModifier` chained overload is a second site, not mutated) | `aContainedContainerIsAGroupWhoseChildrenKeepTheirIdentifiers` (an earlier mutation of `StyledElement.accessibilityElement` reddened nothing: a stack takes the proposal overload) |
| DA-M9 | distribution skips nodes that already have an identifier | `withoutContainTheContainerIdentifierOverwritesTheChildrenAsInSwiftUI` |
| DA-M6 / DA-M7 | `isEmpty` gate restored in `TextField` / `TextEditor` | `anIdentifiedTextFieldPublishesItsTextAsValue` (one test covers both) |

Withdrawn-rule history: the old DA-M1, M3, M4 belonged to the withdrawn container rule and are dropped.


## DA-G — `Picker(selection:content:label:)` (record 507, class A)
SwiftUI draws a titled `.menu` Picker as the title, 8 points, the pop-up button showing the selected option only, and takes the title from a `label:` closure the same way (probe `swiftui-menu-picker-label.swift` `P1`, `P3`; `.labelsHidden()` removes it and labels the button, `P4`, `P5`). MetalUI already drew the string-title form so; the `label:` initializer takes `@ElementBuilder () -> Text` and shares the string form's private initializer. A `Label` label is carried (divergence 264, `P10`).

## Carried

- Rule for `docs/rules/input-focus.md`: an `accessibilityIdentifier` on a plain container is distributed over its descendants, overwriting theirs, as SwiftUI does (N5, X1); to identify a container and keep the
  children's identifiers write `.accessibilityElement(children: .contain)` (X2). A control that fills its own node (`TextField`, `TextEditor`) uses `AXNode.fillControl` so a declaration never costs it its role or text (`DA-C`).
- DA-B asks MetalFlow for the failing expression; the outer-wrapper-outside-a-disabled-scope enabled flag is open.
- `List`'s `axNode.isEmpty` gate has the same shape as DA-C's cause; `SecureField` must expose no value if added.
