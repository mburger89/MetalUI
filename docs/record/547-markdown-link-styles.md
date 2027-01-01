# 547 — Code, bold, italic and strikethrough inside a Markdown link

2026-12-29, branch `fix/markdown-link-styles`, from master `23a24366b`. Ruling `BM-V`
(`docs/superpowers/2026-11-07-block-markdown-decisions.md`); no divergence. Merged up onto record 542 (master `1bdf4ee5`),
then onto records 545, 548 and 549 (master `e63a2b9b`).

## The gap

Bismuth (G7): `` [`a/b.txt`](x:y) `` in a `MarkdownView` was drawn as plain words.

## Probe

`docs/probes/swiftui-markdown-link-styles.swift` records it: SwiftUI's Markdown parse drops the styles too, but an
`AttributedString` carrying them is drawn styled and published as one link.

## The change

- `MarkdownInline.swift`: `keepingLinkStyles`, used by `MarkdownInlineLowering` only.
- `TextLinks.swift`: **one link is the adjacent runs with the same destination**: one id, one accessibility link, a
  hitbox per laid-out piece. Anything that handles "a link" (a handler, a menu, an underline) should group the same way.

## Cost

Measured with `MarkdownLinkStyleCostTests` (debug, `SWIFT_DETERMINISTIC_HASHING=1`, least of three windows), first on
master's sources at `23a24366b` (element requests / allocations):

| arm | master | branch |
|---|---|---|
| Markdown transcript with plain links, idle | 1 / 28,582 | 1 / 28,582 |
| the same, a streamed token | 6 / 35,723 | 6 / 35,723 |
| eight `Text`s with a plain link, redraw | 8 / 13,741 | 8 / 13,741 |
| transcript with a styled link, idle | 1 / 28,714 (flattened) | 1 / 28,660 |
| the same, a streamed token | 6 / 35,960 (flattened) | 6 / 35,945 |

## Tests and mutations

`MarkdownLinkStyleTests` 5, `aLinksStylesAreKeptOnlyWhereAsked`, `MarkdownLinkStyleCostTests` 3.
Red first: the behaviour tests failed on the unchanged sources (`aStyledLinkIsOneAccessibilityLinkWithItsWholeText`
passed there, the flattened run being one link; the mutations below redden it).

Mutations, each reddening the named tests:

1. `keepingLinkStyles: false` in `MarkdownInlineLowering`: `aMarkdownViewKeepsTheStylesInsideALink`,
   `aClickOnAnyPieceOfAStyledLinkOpensIt`.
2. No grouping: `aClickOnAnyPieceOfAStyledLinkOpensIt`, `aWrappedStyledLinkIsHitOnItsPiecesOnly`,
   `aStyledLinkIsOneAccessibilityLinkWithItsWholeText`, `onlyAdjacentRunsWithOneDestinationAreOneLink`.
3. The label of the first run only: `aStyledLinkIsOneAccessibilityLinkWithItsWholeText`,
   `onlyAdjacentRunsWithOneDestinationAreOneLink`.
4. The inner link wins: `aLinksStylesAreKeptOnlyWhereAsked`.
5. Grouping any adjacent links whatever their destination: `onlyAdjacentRunsWithOneDestinationAreOneLink`.
6. An extra flattening in the keeping branch, 64 times: `keepingLinkStylesAllocatesNoMoreThanFlattening`.

The allocation figures above are this Mac's. The first version pinned them as literals and CI's macOS read about 700 to
3,000 more, so the parser's two paths are compared within one process instead; element requests stay pinned. That
comparison is coarse (one extra allocation stayed under it).

### The grouping walk

The walk to a link's first and last run is `LinkRuns.end(of:in:by:)`. `theLinkGroupingWalkAllocatesNothing` streams a token into a
paragraph of three styled links (a `MarkdownView` transcript, debug, `SWIFT_DETERMINISTIC_HASHING=1`, least of three
windows) and compares the frame with each walk made once (an app) and seventeen times (`LinkRuns.testingWalks`, package):
the two frames differ only in the walk, so equal allocations mean the walk allocates nothing. `LinkRuns.testingSteps` is
checked too, so a frame with no walk cannot pass. Element requests are pinned at 6 in both.

| build | once: allocations / steps | seventeen times: allocations / steps |
|---|---|---|
| the branch | 17,427 / 15 | 17,427 / 255 |
| mutation 7, one array per walk | 17,439 / 15 | 17,631 / 255 |
| mutation 8, 1,024 arrays per walk | 29,715 / 15 | 226,323 / 255 |

7 and 8 each redden `theLinkGroupingWalkAllocatesNothing` (12 walks a frame: +12 and +12,288 a repeat).

On CI's toolchain (Swift 6.4, Xcode 27.1; 6.4.2 here) the first version of `end` allocated once a walk in a debug build:
the test read 19,008 against 19,200 there and was equal here (head `122093884`). That version asked
`paints.indices.contains` and drove the repeats with `for` over a `Range`; which of the two allocated was not separated.
`end` is now integer comparisons and a `repeat`.

An earlier test compared three runs grouped into one link with the same runs as three links, stayed green with 1,024
allocations added to every step of the walk, and was removed; why it did was not found.
