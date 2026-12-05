# 469 - Segmented Picker option help (`SE-C`)

Branch `feat/segment-disabled-help`, on master `b8fc6144`. Alloy asked to disable one segment ("Side by side" in a narrow pane) with help text.

## Probe

`docs/probes/swiftui-segment-disabled-help.swift` (two identical runs, output recorded in it). SwiftUI's segmented `Picker` ignores `.disabled(true)` on an option (`isEnabled(forSegment:)` true, `AXEnabled` 1, also for the selected
option) and honours `.help` (`toolTip(forSegment:)` and the segment's `AXHelp`); `.disabled` on the whole Picker disables the control and every element. So only the help was implemented, as the coordinator ruled.

## Design

`TaggedElement.help` is set by a new `StyledElement.tag(_:)` overload from `handlers.contextual?.help` (a styled option such as `Text`); `makeChrome` for a segmented option registers
`ContextualAttachment(help:)` and `axNode.declarations.hint` on the segment chrome, so the tooltip covers the padding and no neighbour. The first version read the help with `(self as? any StyledElement)` inside
`Element.tag`: +3 allocations per frame (boxing), so the overload. A non-styled option content gets no help (carried). `.menu`, `.radioGroup` carried (unmeasurable in the probe).

## Cost

Segmented picker, three options, no help, headless harness: 12 element requests idle and after a selection change; 2236 idle and 2201 after-change allocations on master `b8fc6144` and on this branch, exactly. With one help:
12 requests, +9 idle and +18 after-change allocations (measured on the earlier fixture, 2238 to 2247 and 2203 to 2221).

## Tests and mutations

`SegmentHelpTests` (5). Mutations: drop the `axNode` hint line reddened `aSegmentsHelpIsItsAccessibilityHelpAndOnlyItsOwn` and `aDisabledOptionIsStillEnabledAndSelectable`; drop the `contextual` line reddened
`aSegmentsHelpShowsOverItsWholeHitAreaAndNoOtherSegments`; the dynamic cast in `Element.tag` reddened `aPickerWithoutOptionHelpCostsWhatItDid`.
