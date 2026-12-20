# 517 - `sidebarRowSize` (`OG-R`)

Branch `feat/sidebar-list-style`, on master `f5070e66`, merged up onto records 478 to 516 (master `7a56125e`). This was record 477 until master's record 477 (`477-container-identifier.md`) took it, and divergence 259 until master's 259 took it; it is record 517 and divergence 267 now. Foil's page tree needs 28 point rows; the outline and content `List` were fixed at the `.sidebar` look `OG-J` measured (32 points).

## Probe

`docs/probes/swiftui-sidebar-row-size.swift` (arms `S` sidebar in a `NavigationSplitView`, `H` plain `List` in an `HSplitView`, `X` extras; two identical runs, output in its header, and the system setting through
`-NSTableViewDefaultSizeMode`). Sidebar rows are 24, 32 and 40 points at `.small`, `.medium`, `.large`; indent 12, label x 25/37/49, chevron cell 13 wide x row height at x 12 (ink 8.5 x 5), highlight inset 10 and the same
corner profile (radius 8) do not change; the label line is 14, 16, 19 points and an icon `Label` scales. Unwritten follows `NSTableViewDefaultSizeMode` (unset is medium; 1 and 3 gave 24 and 40). A non-sidebar list ignores the
value (24 points, indent 13); `defaultMinListRowHeight` does nothing on the sidebar list and sets the other's height (28, 60); `listRowInsets(leading: 30)` adds 30 to the label's x. `SidebarRowSize` has no `.default` case.

## Design

`SidebarRowSize` and `EnvironmentValues.sidebarRowSize` (`Sources/MetalUI/SidebarRowSize.swift`): a custom comparable key holding `.system` or `.fixed`, the getter answering a lock-guarded cache of the system value (dropped on
`UserDefaults.didChangeNotification`). `ListContentEngine.requestLayout` reads it once, passes it to `ListRowChrome.whileActive(size:)` (the disclosure header's chevron cell, built by the flatten, takes `rowHeight` from it) and
captures the height for the unit wrapper's minimum row height. The indent, inset and radius are unchanged constants. Divergence 267: the row's font and icon do not scale; no `listStyle`, `defaultMinListRowHeight` or `listRowInsets`.
28 points is not a sidebar size; carried: those two modifiers (or a class M row-height modifier).

## Cost

Outline of 40 groups x 5 leaves, 300 x 400, `SWIFT_DETERMINISTIC_HASHING=1`: no size written, idle 76 element requests / 10,779 allocations and a wheel step 86 / 28,565, **the same numbers before and after the change**;
`.medium` written 76 / 10,783 idle and 86 / 28,501 a step. Without deterministic hashing the allocations wander by about 16, so the ceilings leave 40.

## Tests and mutations

`SidebarRowSizeTests` (8 functions, 17 cases) and `SidebarRowSizeCostTests` (2). Red before the wiring (the small and large arms, the system arms, the Component and later-write arms; the medium arms and the windowing guard passed).
Mutations, each run against the filter: the environment ignored in `requestLayout` (later-write, per-size, content-list, highlight, Component and system arms red); the header's chevron cell fixed at 32 (the same set: row heights and the
bottom-edge chevron click); `whileActive` not setting the size (same set); the highlight inset and the radius scaled by the size (`theHighlightIsInsetTenAndRoundedEightAtEverySize`); the unwritten default `.small` (the no-size cost
pin, the medium-default, the system-follow and the medium-cost tests); the system value never read (`unwrittenFollowsTheSystemSidebarIconSize`). Survived: a per-row environment read (rows are realised only on a window change, inside
the 40-allocation slack); the windowing test has no mutation of its own (it holds on master too and guards the row count).
