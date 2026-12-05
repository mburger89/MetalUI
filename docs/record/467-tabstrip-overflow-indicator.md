# 467 — TabStrip overflow indicator (`TBS-S`)

Branch `feat/tabstrip-overflow`, on master `b8fc6144`. Alloy's chat pane showed its first tab cut to "rmat.py" with nothing
to say that more tabs lay past the edge: it asked for (a) an edge fade or mark on a clipped side and (b) an overflow
control listing the hidden tabs (the Safari / Xcode pattern). Class M (SwiftUI has no tab strip), no divergence, no
label used (258 stays unused).

## Evidence: there is no platform precedent

`docs/probes/appkit-tab-overflow.swift` (macOS 27.2.1, Swift 6.4, 1x display; arms `N1 N2 S1 S2 S3 T1` run twice,
stdout byte-identical):

- `NSTabView` (`.topTabsBezelBorder`), 14 tabs in 320 pt: a hosted SwiftUI `AppKitSegmentedControl` (298 x 24) that shrinks
  and truncates every title to "T…" and clips the last segment. No chevron, no menu, no fade. The AX tree is an
  `AXTabGroup` of the 14 `NSTabViewItem`s.
- The window tab bar (24 tabbed `NSWindow`s, 520 pt): `NSTabBarScrollView` 500 x 24 over a 2903-wide document view and an
  `_NSInvisibleScroller`; tabs keep a minimum width and the bar scrolls; the fifth is cut at the edge. No chevron, no
  menu, no fade.
- A horizontal SwiftUI `ScrollView` with `scrollEdgeEffectStyle(.soft, for: .horizontal)`, 14 80-pt squares in 320 pt, at
  offsets 0, 500 and 800: every sampled column to the very edge is the squares' own colour, interior and edge identical.
  The effect needs an adjacent bar or safe-area edge.

The coordinator's premise (NSTabView's overflow chevron and menu) was false on this macOS. I stopped and reported; the user
then decided to build MetalUI's own design, **opt-in** (the default look is unchanged).

## Design

`TabStrip.tabOverflowIndicator(_ visibility: Visibility) -> OverflowTabStrip<ID>` (`.visible` on; `.automatic` and `.hidden`
off). With it on:

1. **Edge fade**, static: over the last 24 points of each end whose content is clipped at the offset the scroller paints with
   (`offset > 0.5` for the start end, `offset + viewport < content - 0.5` for the finish end), the bar's own colour at the
   edge easing to clear, as 12 flat 2-point strips of falling alpha (`ScrollEdgeFade`, internal, painted by
   `ProposalScrollView.paint` after the indicator from numbers it already has). No gradient raster, no cache, no timer,
   no `noteActiveAnimation`. A `.clear` or material bar has no flat colour: no fade (the button still shows).
2. **"More tabs" button**, 28 points wide at the trailing end, a `Menu` showing "»" (its pull-down caret follows), with the
   accessibility label "More tabs", shown while the tabs' laid-out widths (the strip's existing `onGeometryChange` per tab)
   exceed the bar's width. The width is measured on the whole bar (the scroller is the narrower for the button), so the
   button cannot flip its own condition. The menu lists **every** tab by title with the selected one a checked `Toggle`
   (a hidden tab is reachable and the selection is visible; NSTabView has no menu to copy), and choosing one writes
   `selection`; the strip's `onChange(of: selection)` then scrolls it into view as a click does.

## Why a wrapper type (the cost rule)

The rule: a strip without the modifier, fitting or overflowing, costs master's element requests and allocations on idle, a
selection change and a scroll step. Measured on master `b8fc6144` (a throwaway worktree), `SWIFT_DETERMINISTIC_HASHING=1`
and without, identical (requests / allocations; the selection write redraws twice so its requests are 2x):

| shape | idle | select | scroll step |
| --- | --- | --- | --- |
| 3 tabs (fits) | 70 / 4649 | 140 / 9422 | 72 / 7274 |
| 14 tabs (overflows) | 279 / 16673 | 558 / 32415 | 281 / 23994 |

Three first attempts, all measured against those rows:

- A `Bool` stored on `TabStrip` (nothing else): +1 allocation idle, +2 on a selection write, +1 on a scroll step (3 tabs).
  Adding a field to `TabStrip` is not free for every strip, because the value is copied through the tree.
- The bar in `TabStrip.content` behind an `if`/`else` (at the root or as the `VStack`'s first child): +4 idle, +8 select,
  +44 scroll with 3 tabs and +174 scroll with 14 tabs (the same 72/281 requests). A branch changes how the scroller replays.
- The same with the bar's fields behind one class reference: unchanged, so it is not the size of the branch.

So `TabStrip.content` stays the code it was (its body moved to `body(drag:dragBinding:widths:fade:)` over the states it
reads and is called with `fade: nil`), and the indicator is a separate `Component`, `OverflowTabStrip`, which the modifier
returns. It owns the `widths` and `drag` states, builds `strip.body(..., fade: colour)` beside the button in an `HStack`, and
with the indicator off is the strip it wraps. The one stored addition outside it is `ProposalScrollView.edgeFade:
ScrollEdgeFade?`, a final class (one word), `nil` for every scroller but this one; with it, the plain rows above are exact.
The price: the modifier must be written **last** (it returns another type), and one new public type.

## Cost with the modifier

Opt-in numbers (requests / allocations, idle frame, same harness): 3 tabs 71 / 4806 (+1, +157 over the plain strip); 14
tabs 291 / 17394 (+12, +721). They pay for the wrapper component, the `HStack`, the bar-width and width-sum reads, the
button column and the menu button. An idle frame is zero CPU: nothing is animated (`needsRedraw` and `hasActiveAnimations`
are false after the strip settles, pinned), and the fade is a pure function of the offset already resolved, so a frame that
changes nothing repeats nothing. The fade adds at most 24 rects (12 per clipped end) to a frame that paints; none while the
tabs fit or at an end with nothing past it. A wheel step over an opted-in overflowing strip redraws as any scroll step
does, plus those strips.

## Tests

`Tests/MetalUITestingTests/TabStripOverflowTests.swift`, 10 tests, all green; each reddened by a reverted mutation (the
mutation script applied one change, ran the file, and restored it):

| mutation | red |
| --- | --- |
| the clipped-end test returns `(true, true)` | `aStripThatFitsShowsNeitherFadeNorButton`, `atTheStartOnlyTheTrailingEndFades`, `aScrolledStripFadesEachClippedEndOnly` |
| the button always shows | `aStripThatFitsShowsNeitherFadeNorButton` |
| the menu skips the first tab | `theMenuListsAllTabsAndChoosingOneSelectsAndShowsIt` (2 issues) |
| `TabStrip.content` passes a fade colour | `aStripWithoutTheModifierCostsWhatItDid` (6 issues), `withoutTheModifierNothingIsAdded` |
| a clear bar fades to the surface colour | `theFadeUsesTheBarsColourAndNoneOnAClearBar` |
| the fade calls `noteActiveAnimation` | `anOverflowingStripIsIdleAtRest` |
| choosing writes nothing | `theMenuListsAllTabsAndChoosingOneSelectsAndShowsIt` |
| the button's label changed | four tests that find "More tabs" |
| the two ends swapped | `atTheStartOnlyTheTrailingEndFades`, `aScrolledStripFadesEachClippedEndOnly` |
| `startIsLeft` ignores `mirrored` | `underRightToLeftTheFadeSitsOnThePhysicallyClippedEnd` |

The existing `TabSplitSteadyCostTests` (70 requests, 76 shaped) and the other `TabStrip` suites pass unchanged.

## Right to left and the pins

Under `.environment(\.layoutDirection, .rightToLeft)` the content starts at the physical right, so at the start only the
physical left end of the scroller (beside the button) fades, both ends after a step, and the button sits at the strip's
physical left: correct as built, pinned by `underRightToLeftTheFadeSitsOnThePhysicallyClippedEnd`. The plain-strip
allocation pins are `<=` master's numbers (requests exact; the full run's jitter was downward, 9421 against 9422), and the
with-modifier numbers are pinned the same way (fitting 71 requests, at most 4806 allocations; overflowing 291, at most 17,394).

## Carried

The demo (`TabStripDemo`) does not opt in (the default demo frame's golden hashes are not to move); the pull-down's own button chrome (a bordered
`Menu` button, 28 x 31) is the platform's default for a `Menu`, not a borderless tab-bar glyph; and no human check ran (the
fade's look over a real theme is for a person to judge).
