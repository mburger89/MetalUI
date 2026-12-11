# 503 — An image-only Markdown paragraph is the host's view (`BM-S`)

Branch `feat/markdown-image-hook`, from master `32c45a14`. Bismuth, a local-LLM chat app on MetalUI, wants to show a picture in a
model's answer: a click-to-load card, then the image, with its `@State` kept while the answer streams. `MarkdownView` drew
`![alt](url)` as its alt text and had no hook.

## Probe
None new: class M. What SwiftUI does is already recorded: `Text("![alt](https://x.org/i.png)")` is the alt text
(`docs/probes/swiftui-rich-text.swift` `M19`, `foundation-markdown-inline.swift` `M19`), so MetalUI's alt-text drawing is
SwiftUI's and no divergence row covers it. The hook has no SwiftUI counterpart; the one third-party precedent is MarkdownUI's
`.markdownImageProvider(_:)`, whose name it takes. No divergence.

## What it is
- `MarkdownImage` (`url`, `alt`, `title`, in `MetalUIMarkdown`) and `MarkdownImageProvider` (`AnyObject`, `@MainActor func
  view(for:) -> AnyElement`); `MarkdownView.markdownImageProvider(_:)` and `MarkdownBlockView.markdownImageProvider(_:)`, a
  stored value like `codeHighlighter(_:)`, compared by identity.
- `markdownLoneImage(_:)` (`package`, in `MarkdownInline.swift`): the one image a paragraph consists of, else nil; the parser's
  `.image` node now carries its URL and title. Only called when a provider is set.
- `MarkdownImageBlock` draws `LegacyContent(provider.view(for:)).id(url)` for such a paragraph, in a list item or quote too.
- Inline images, two images in a paragraph and an image with text around it keep drawing alt text: routing them needs a view of
  unknown size inside a text line's layout, and the parse would cost every paragraph (ruling item 2).

## The cost journey (debug, `SWIFT_DETERMINISTIC_HASHING=1`, master `32c45a14`, `MarkdownImageCostTests` run unchanged on master)
Transcript of two replies, the second a 10-block reply plus (with images) three image paragraphs and an inline image. Idle frame
/ one streamed token, element requests 1 / 6 throughout:

| tree | no images | with images |
| --- | --- | --- |
| master | 24,091 / 32,468 | 27,406 / 36,558 |
| an eighth `switch` arm in `MarkdownBlockView` (a `where` arm first, or the arm last) | 24,181 / 32,571 | 27,496 / 36,664 |
| `if image != nil` inside the paragraph arm | 24,687 / 33,220 | 28,068 / 37,424 |
| the arm removed, a stored `imageProvider` on `MarkdownView` (16-byte existential) | 24,093 / 32,470 | 27,408 / 36,560 |
| the same, one 8-byte reference (stride 440) | 24,093 / 32,467 | 27,408 / 36,560 |
| two 8-byte references in two fields (stride 432) | 24,093 / 32,467 | 27,408 / 36,560 |
| **shipped**: seven arms, the image in the thematic-break arm, `hooks` one field | **24,091 / 32,465** | **27,406 / 36,558** |

A third transcript of three thematic breaks (`---`, `***`, `___`) among paragraphs, no provider: master 27,636 / 37,057,
shipped **27,702 / 37,171** (+66 / +114, requests exact): the one place the unset path costs more than master. Why it cannot be
zero: a `switch` of seven arms is a balanced `buildEither` tree in which only the last arm (`table`) sits at depth 2 and the rest
at 3; an eighth arm moves the table down a level (the +90, four tables), and an `EitherGroup` level costs about 22 allocations
a frame (a branch id, produced/absent notes, a transition note). Sharing an arm with a conditional moves a level onto that arm's
kind instead, so the image shares the rarest kind, the rule; any other shape (an `if` at the top, per row or per container) costs
every block or every container. A reply with no rule is master's exactly. The user accepted this per-rule level on 2026-12-11, so the transcript is pinned at the branch's values (a pin above master's, by that decision). Merging two of master's seven arms to free one was looked at and has no branch-free form (heading adds an
accessibility trait the paragraph lacks, every other pair is a different component); a custom element with an optional child
would reimplement `EitherGroup`'s branch identity.

The result builder's `switch` is a balanced `buildEither` tree: an eighth arm puts the common blocks one level deeper (3
allocations a block), and a field on `MarkdownView` costs per view whatever its size. `FenceStreamingCostTests`,
`aMarkdownViewWithNoHighlighterCostsWhatItDid`, `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` and the
`BasicCodeHighlighterTests` pin hold unchanged.

## Tests
`MarkdownImageTests` (11, public API only, no `@testable`, so it is also the compile guard): the provider's view drawn for an image-only
paragraph with url, alt and title and the alt text not drawn beside it; no provider draws alt text exactly (and an inline image
too); only a paragraph of one image is routed (inline, two images, text after, text between); the parsed value over titles in
the three delimiters, escapes, markup in the alt, `<url with spaces>` and eight non-images; `@State` after a press survives
twelve tokens, a new paragraph and a fence after it, and no new build of the image block per token; it survives a rewrite of the
paragraph before it; another URL at the same ordinal starts fresh; a half-typed image is text and the card when the `)` arrives;
list items and quotes; the provider compared by identity in both views and a window redrawing when it changes;
`MarkdownBlockView` in an app's own stack. `MarkdownImageCostTests` 1 (the table's first and last rows, pinned `<=` master under
`SWIFT_DETERMINISTIC_HASHING=1`, requests exact).

### Mutations (each reddened the named tests; the cost ones are the table's)
- the image arm's `if` made false: `anImageOnlyParagraphIsDrawnByTheProvidersView`, `aBlockViewDrawsTheProvidersView`,
  `anImageStreamsInAsTextThenBecomesTheCard`, `nestedBlocksReachTheProvider`, `theProviderIsComparedByIdentity`, both state tests,
  `anotherUrlAtTheSameOrdinalStartsFresh`
- `.id(image.url)` dropped: `anotherUrlAtTheSameOrdinalStartsFresh`
- `.id` a random string (the block made again every build): both state tests, `anotherUrlAtTheSameOrdinalStartsFresh`
- the provider left out of `MarkdownBlockView.==` and `MarkdownView.==`: `theProviderIsComparedByIdentity`
- the lone-image check without its last-child test: `onlyAParagraphOfOneImageIsRouted`, `theImageValueCarriesUrlAltAndTitleAsParsed`
- the title not read: `anImageOnlyParagraphIsDrawnByTheProvidersView`, `theImageValueCarriesUrlAltAndTitleAsParsed`
- `MarkdownList` passing no provider to its items: `nestedBlocksReachTheProvider`
- a field beside `hooks` on `MarkdownView`: `aMarkdownViewWithNoImageProviderCostsWhatItDid` (+2 idle)
- an eighth `switch` arm: measured in the table (+90 idle), the same cost test's pin

Verify modes: `METALUI_VERIFY_RETAINED=1` and `METALUI_VERIFY_LAYOUT_MEMO=1` over the Markdown, highlighter, fence and lexer suites
(110 tests) and the new ones: no trap. One new expectation counts builds and is skipped under verify (it builds twice), like the cost pins.
