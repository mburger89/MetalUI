# 532 — a popover panel's padding and corner radius (`feat/popover-chrome`)

Date 2026-12-25, master `ffde1707`. Ruling `MN-AZ`, classes D and M, divergence 272. Bismuth: its design wants padding 6 and radius 14, and both were constants (12 and 10).

## SwiftUI
`docs/probes/swiftui-popover-chrome.swift` (two identical runs): no popover padding and no modifier for one; `presentationCornerRadius(_:)` declared and ignored on popovers and sheets; content clipped to the panel's corners (about 20, continuous).

## What was built
`ElementGroup.presentationCornerRadius(_:)` and `popoverContentPadding(_:)`, written inside popover content. Both report into the presentation's existing slot (`PresentationBackgroundSpec.Kind.shape` / `.shaped`, so `Frame` has no new field and there is no new environment write). The radius is read by `AnchoredPresentation` (`panelRadius`); the padding by the chrome box after its children are laid out and before its style is lowered (`PanelChrome`, `Box.requestPanelLayout`; `finishLayout` stays private, `Box.requestLayout` is untouched). Popover only; innermost wins, a written `nil` included; negative is 0; content is not clipped to the corners.

## Cost
One idle frame, `SWIFT_DETERMINISTIC_HASHING=1`: no popover 7 requests / 492 allocations, one closed 7 / 498 (record 485's pins); one open 12 / 850 on this branch and on master's `Sources` in the same build directory (pin 851); open with both modifiers 12 / 851, a popover with two `.presentationBackground` scopes 12 / 851. `theRedoneWorkFieldsAddNothingToAnIdleFrame` reads 215 allocations and 19,098 bytes here, on both (pin 222: this Mac's known low).

## Tests and mutations
`PopoverChromeTests` (8 functions) and `PopoverChromeCostTests` (1). Red first: the tests did not compile without the two modifiers. Green: 94 tests of the popover, sheet, overlay, presentation-background and release-stack suites, but the low pin above.

| mutation | red |
|---|---|
| the reported padding is not applied | `aPopoverTakesBismuthsPaddingAndCornerRadius`, `theOpeningFrameAlreadyHasThePopoversPadding`, composes, innermost, clamp, proposal path |
| the panel keeps radius 10 | Bismuth, proposal path, composes, `thePresentationCornerRadiusIsDrawnOnTheWholePanel` |
| the outer write wins | `theInnermostPopoverShapeWins` |
| no clamp | `aNegativePopoverShapeClampsToZero` |
| a sheet reads the radius | `thePopoverShapeIsIgnoredOutsideAPopoversContent` (the sheet line) |
| an overlay reads the padding | the same (the overlay line) |
| a shape drops the background's fill | `theShapeComposesWithAPresentationBackground` |
| the background's clip keeps 10 | `thePresentationCornerRadiusIsDrawnOnTheWholePanel` (the mask line) |
| the shape report allocates (`indirect case shape`) | `anOpenPopoverWithItsShapeSetCostsNoMoreThanAPresentationBackground` (854 against 851) |
