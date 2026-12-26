# 532 — a popover panel's padding and corner radius (`feat/popover-chrome`)

Date 2026-12-25, master `ffde1707`. Ruling `MN-AZ`, classes D and M, divergence 272. Bismuth: its design wants padding 6 and radius 14, and both were constants (12 and 10).

## SwiftUI
`docs/probes/swiftui-popover-chrome.swift` (two identical runs): no popover padding and no modifier for one; `presentationCornerRadius(_:)` declared and ignored on popovers and sheets; content clipped to the panel's corners (about 20, continuous).

## What was built
`ElementGroup.presentationCornerRadius(_:)` and `popoverContentPadding(_:)`, written inside popover content. Both report into the presentation's existing slot (`PresentationBackgroundSpec.Kind.shape` / `.shaped`, so `Frame` has no new field and there is no new environment write). The radius is read by `AnchoredPresentation` (`panelRadius`); the padding by the chrome box after its children are laid out and before its style is lowered (`PanelChrome`, `Box.requestPanelLayout`; `finishLayout` stays private, `Box.requestLayout` is untouched). Popover only; innermost wins, a written `nil` included; negative is 0; content is not clipped to the corners.

## Cost
COSTLINE

## Tests and mutations
`PopoverChromeTests` (8 functions) and `PopoverChromeCostTests` (1). TESTLINE

MUTATIONTABLE
