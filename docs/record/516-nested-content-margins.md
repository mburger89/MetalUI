# 516 — A content margin does not reach a nested scroller (`fix/nested-hscroll-lazy-row`)

Date 2026-12-20, master `fc403b3f`. Ruling `CMG-H` (amends `CMG-B`; next `CMG-I`), class A, no divergence (label 267 unused). **Numbering:** records 514 and 515 are being used by two parallel branches; this one is 516 and its header says so.

## Request (Bismuth)
An outer vertical `ScrollView` with `.contentMargins(.bottom, n, for: .scrollContent)` (the composer's height) displaced the content of a `ScrollView(.horizontal)` in one of its rows: the strip is 70 points tall, its content was centred in `70 - n`, so it moved up by `(n - 70) / 2` once n passed 70 (-10 at 90, -65 at 200 with a `LazyHStack`, -96 with an `HStack`). An inner `.contentMargins(.bottom, 0, for: .scrollContent)` removed it. Its test (`/private/tmp/.../hscroll-repro.md`) failed on master.

## Probe (`docs/probes/swiftui-nested-content-margins.swift`, two identical runs, macOS 27.2)
| arm | SwiftUI |
|---|---|
| `C1` outer `.contentMargins(.bottom, n, for: .scrollContent)`, n = 0, 40, 90, 200, `HStack` / `LazyHStack` | the first cell's offset from the strip's top is the control's at every n: 12 for `HStack` (47 centred in 70, snapped), 0 for `LazyHStack`; the strip stays 70 tall |
| `C2` the same with `.automatic` and `.scrollIndicators` | the same |
| `C3` outer `.contentMargins(.horizontal, 30, for: .scrollContent)` | dx 0, as the control: no leading or trailing inset on the strip |
| `C4` the margin on a `VStack` above the outer `ScrollView` (bottom 0/90/200; `top 40` shows it reaches the outer scroller, `stripTop` 26 to 66) | the nested strip as the control |
| `C5` `LazyHStack` | in `C1`..`C3`: the same as `HStack`, offset 0 |
| `C6` the margin on the strip itself, `.contentMargins(.bottom, 200, for: .scrollContent)` after `.frame(height: 70)` | applies: the `HStack`'s 47 points centred in `70 - 200 = -130`, dy -88, past the strip's top (not clamped); a `LazyHStack` realises no cell |
| `C0` outer `.contentMargins(.top, 40, ...)` | `stripTop` 26 to 66: the margin takes effect on the scroller it is written for |

SwiftUI hands a scroller's margins to that scroller alone. MetalUI let them through (`CMG-B`'s sentence "the environment propagates, so a nested scroller beneath also receives the margins (as in SwiftUI)" was written from the documentation, never measured): the product was wrong, so a fix, not a parity test of the old behaviour. Bismuth's arm numbers on master: -10 at 90, -65 and -96 at 200; `C6` (the strip's own margin) matches, -88.5 against -88.

## Fix
A scroller reads only the margin edges written at its own scroller level. `Frame.scrollerNesting` (`UInt8`, declared after `collectedDocumentFlags` in the `Bool`'s padding) is bumped by `Frame.inScrollerContent` around the content of `ScrollView` (`ScrollView.swift`, layout, prepaint and paint) and `ProposalScrollView` (the same three); `ContentMargins.write` marks each edge it writes pending in `EdgeStamps` (one `UInt32`, a nibble an edge, in the value and so in the retained fingerprint), `Frame.scopedValues` settles the mark with the level it runs at, and `Frame.contentMarginsInEffect` zeroes an edge stamped at another level. The two scrollers' `resolveMargins` reads, `Frame.paddedForContentMargins` and `CodeView`'s plan (`CodeViewPlan.swift`) read it. A write between the two scrollers or on the nested one applies, an equal-valued rewrite included.

**First version, dropped:** an in-place `environmentTop.contentMargins = ContentMargins()` around the content (the `withIncreasedProminence` shape) cost 6 allocations a margined frame, one per write, so it was not landed. A second version with eight `UInt8` stamps moved `theRedoneWorkFieldsAddNothingToAnIdleFrame` 19,378 to 19,402 bytes; one `UInt32` and a `UInt8` in padding hold 19,378. A nibble loop (`for ... in 0..<8`) cost +11 allocations in a debug build; the two functions are a bit trick and a `while`.

## Tests
`NestedContentMarginsTests` (3 functions, 22 cases): Bismuth's fixture adapted, over `ScrollView` and `ProposalScrollView` outers and `HStack` / `LazyHStack` strips: the offset equals the unmargined control for `.scrollContent`, `.automatic` and `.scrollIndicators` at 40, 90 and 200, a horizontal 30, and the margin on a container; a margin on the strip itself centres in what is left (dy -88.5, dx 0); a `scrollTo(_:anchor: .leading)` in the strip lands on the strip's edge under a horizontal outer margin (it reads the viewport's inset in prepaint). `NestedContentMarginsCostTests` (4 cases): a margined and an unmargined 30-row scroller of each kind, no scroller inside: element requests 62 exact, allocations at most master's under `SWIFT_DETERMINISTIC_HASHING=1`: idle / wheel step flex margined 6,679 / 6,723, proposal margined 6,593 / 6,637, flex plain 6,660 / 6,704, proposal plain 6,574 / 6,618, measured in a detached worktree of `fc403b3f` with the same file and equal on this branch. The earlier untracked `NestedHorizontalScrollerTests.swift` (children of an inner scroller sit as in a plain stack) guarded a hypothesis the margin explained; not kept. `RetainedSubtreeInternalTests.frameChannels` gains `scrollerNesting` (`.frameLocal`).

**Mutations**, each reddening named tests (reverted after): the flex layout call not nested (16 issues), the proposal layout call not nested (16), prepaint and paint of both not nested (2: the `scrollTo` test, both outers), stamps never settled (2: the strip's own margin), the counter never bumped (2), the scroll-content edges not masked (34).

## Not carried into SwiftUI parity
A nested scroller of the **same** axis, `List`, `Table` and `CodeView` nested in a scroller were not probed (they read the same rule); decisions doc "Carried".
