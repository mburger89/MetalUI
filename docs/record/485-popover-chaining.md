# 485 — `.popover` chains on one element; the outermost of a chain presents (`MN-AX`)

Branch `fix/popover-chaining`, from master `4694a3f5`. Bismuth reported that `x.popover(isPresented: $a) {..}.popover(isPresented: $b) {..}` does not compile on the legacy vocabulary: `PopoverModifier` is not a `StyledElement`, and the `.popover` overloads lived on `StyledElement` and `ProposalElementGroup` (divergence 115).

## Probe
`docs/probes/swiftui-popover-chain.swift` (two identical runs; the app is inactive so Escape and an outside click dismiss nothing, as `swiftui-menus-popovers.swift` `P3`): each popover opens alone; SwiftUI shows one popover per anchor, the outermost. A later outer one writes the inner binding false (`S1`, `S3`); an inner one opened under an open outer one ends with both false (`S2`, `S4`); written in one turn both bindings stay true and the outer shows (`B1`..`B3`).

## Design
`extension PopoverModifier` with the `isPresented:` and `item:` spellings (one more wrapper, one identity level per popover, the anchor at cursor 0 open or closed). Rejected: conforming `PopoverModifier` to `StyledElement`, which would make `.padding` after `.popover` pad the anchor inside the wrapper and move the popover's anchor rect. `Window.supersedeChainedPopovers` runs after a frame, only while two or more popovers are open, and writes the superseded bindings closed (`MN-AX` item 3). Divergence 259: same-turn opening writes the inner binding false where SwiftUI leaves it true.

## Others checked
Compiled after a legacy and a proposal-path `.popover` (a scratch guard, removed): `.alert`, `.confirmationDialog` and `.fileImporter` compile after both. `.help` and `.padding` compile after a proposal-path popover and are refused after a legacy one (divergence 115, unchanged: they are `StyledElement` members). `.contextMenu` was refused after both in the scratch fixture, whose menu-content spelling was not checked, so it is unverified. The `CodeView` text-anchored `.popover` chains already (`_CodeTextAnchoring`, `CV-BC`) and a plain `.popover` now follows one (guard `popoversChainOnBothVocabularies`).

## Tests (`PopoverChainTests`, `PopoverCompileGuards`)
Each reddened by a reverted mutation: `MC1` (`isPresented` overload never presents) `eachChainedPopoverOpensOnItsOwn` and three more; `MC2` (supersede call removed) `anOuterPopoverOpenedLaterDismissesTheInnerOne`, `anInnerPopoverOpenedAfterTheOuterClosesBoth`, `bothOpenedInOneTurnShowOnlyTheOuterPopover`, `anItemPopoverAndABooleanOneSupersedeEachOther`; `MC3` (item overload never presents) `anItemPopoverAndABooleanOneSupersedeEachOther`; `MC4` (anchor cursor moves while open) `theAnchorsStateSurvivesEitherPopoverToggling`; `MC5` (new inner not dismissed with the open outer) `anInnerPopoverOpenedAfterTheOuterClosesBoth`; `MC6` (inner of a new outer not dismissed) `bothOpenedInOneTurnShowOnlyTheOuterPopover` and two more; `MG3.4` (overloads renamed) fails to compile, `popoversChainOnBothVocabularies`. `aStyledModifierCannotFollowALegacyPopover` now expects the second popover to compile.

## Cost
`aSingleOpenPopoverRunsNoSupersedePass`: one popover closed 9 and open 14 element requests, no binding written; the added code is behind `lastOpenPopovers.count > 1` and the post-frame assignment keeps the old array alive only for that check (no allocation). No pin or ceiling moved.
