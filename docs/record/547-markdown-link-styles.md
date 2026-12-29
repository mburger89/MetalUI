# 547 — Code, bold, italic and strikethrough inside a Markdown link

2026-12-29, branch `fix/markdown-link-styles`, from master `23a24366b`. Ruling `BM-V`
(`docs/superpowers/2026-11-07-block-markdown-decisions.md`); no divergence.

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

`MarkdownLinkStyleTests` 5, `aLinksStylesAreKeptOnlyWhereAsked`, `MarkdownLinkStyleCostTests` 1.
Red first: the behaviour tests failed on the unchanged sources (`aStyledLinkIsOneAccessibilityLinkWithItsWholeText`
passed there, the flattened run being one link; the mutations below redden it).

Mutations, each reddening the named tests:

1. `keepingLinkStyles: false` in `MarkdownInlineLowering`: `aMarkdownViewKeepsTheStylesInsideALink`,
   `aClickOnAnyPieceOfAStyledLinkOpensIt`, the styled cost pin.
2. No grouping: `aClickOnAnyPieceOfAStyledLinkOpensIt`, `aWrappedStyledLinkIsHitOnItsPiecesOnly`,
   `aStyledLinkIsOneAccessibilityLinkWithItsWholeText`, `onlyAdjacentRunsWithOneDestinationAreOneLink`, the styled cost pin.
3. The label of the first run only: `aStyledLinkIsOneAccessibilityLinkWithItsWholeText`,
   `onlyAdjacentRunsWithOneDestinationAreOneLink`.
4. The inner link wins: `aLinksStylesAreKeptOnlyWhereAsked`.
5. Grouping any adjacent links whatever their destination: `onlyAdjacentRunsWithOneDestinationAreOneLink`.
