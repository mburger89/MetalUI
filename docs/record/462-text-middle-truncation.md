# 462: a cluster wider than its frame is clipped at the frame (`TE-AX`; no divergence)

Branch `fix/text-middle-truncation`, base master `108a3e86`. Alloy's `HStack { Text("weather/format.py").lineLimit(1).truncationMode(.middle); Text("Pyright not installed").layoutPriority(1) }`, 120 pt wide, drew the path as a bare "w" with no ellipsis.

**Probe** (`docs/probes/swiftui-truncation-narrow.swift`, three identical runs, header holds the output). SwiftUI draws the same bare cluster: a lone path given 4, 8 or 10 pt shows "w" (clipped at the frame) in every mode, and from 11 pt (the token's width) the token alone; no token is ever drawn narrower than itself (`TE-T` item 4, already ruled). In Alloy's stack at the default spacing SwiftUI gives the path (HStack width: path / priority text): 20: 0/12, 60: 1/51, 70: 11/51, 90: 7/75, 100 and 110: 11/75, 120: 35/75, 130: 0/122, 140: 10/122, 150: 11/122, 160: 28/122, 200: 70/122. So "w" is SwiftUI's answer at 20 to 60 and 130 too.

**MetalUI before** (same stack, a scratch test, CoreText): 20: 0/12, 40: 1/31, 60: 1/51, 70: 10/51, 80: 2/70, 90: 10/71, 100: 10/71, 110: 27/71, 120: 35/70, 130: 1/121, 140: 10/122, 150: 10/122, 160: 27/121, 200: 69/121. The path widths agree with SwiftUI within a few points except 80 (2 vs 11) and 110 (27 vs 11); the cause is SwiftUI counting a wrapped line's trailing space ("Pyright not " is 75 pt, MetalUI's 71, probe `N7`), not the truncation. The 120 pt stack of the report gives 35 pt in both, so "w" there needs a narrower stack than the one reported (Alloy is fixing its priorities).

**The bug found.** At 1 pt (130) MetalUI drew the whole 8 pt "w" (the glyph's contentMask was the window's), over the priority text. SwiftUI clips the cluster at the frame. `TE-T` item 4 had recorded exactly this as an ink difference with no divergence number.

**Fix.** `PaintPass.drawTextGlyphs` (`TextStyleResolution.swift`), used by `Text.paintGlyphs` and `ProposalText.paint`: a limited text whose `laid.measured.widestLine > width + 0.5` paints inside `clipped(to:)` of its box's width (a tall box, so ascenders and descenders are kept); anything else takes the old two lines. Both text systems (the test runs CoreText and portable). After: the path's glyph mask at 1 pt ends at 0.85 pt, the frame's edge.

**Cost.** An idle frame of a plain text, a limited text that fits, a middle-truncated path in 60 pt and a wrapped two-line text: 6 element requests and 888 allocations with the clip forced off (master's drawing), the same with it on (`aTextThatNeverTruncatesToAClusterCostsWhatItCost`, pinned, run twice under `SWIFT_DETERMINISTIC_HASHING=1`). Layout measure calls are untouched: paint reuses the measurement it already made.

**Tests** (`TruncationNarrowTests`, 4 functions, 6 cases): `aClusterWiderThanItsFrameIsClippedAtTheFrame`, `aNarrowFrameClipsItsClusterInBothSystems` (tail, head, middle; CoreText and portable), `aTextThatFitsItsFrameIsNotClipped`, `aTextThatNeverTruncatesToAClusterCostsWhatItCost`.

**Mutations** (each applied, run, reverted): the clip never taken (`guard false`): `aClusterWiderThanItsFrameIsClippedAtTheFrame` and the three `aNarrowFrameClipsItsClusterInBothSystems` cases red; the clip taken for every limited text (`widestLine > 0`): `aTextThatFitsItsFrameIsNotClipped` (4 issues) and the cost test (allocations over 888) red.

**Carried.** SwiftUI's wrapped-line width counts the trailing space (`N7`); MetalUI's does not, so a priority-1 wrapped text beside a truncated one is a few points narrower and the truncated one wider. A measurement change for every wrapped `Text`, not made here.
