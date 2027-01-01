# 546 — One handler object for a tree's text links (`.textLinkHandler`)

2026-12-29, branch `feat/text-link-handler`, Bismuth's gap G1. Ruling `LI-H` (text-links decisions), class M, no divergence.
From master `23a24366b`. Merged up onto record 542 (master `1bdf4ee5`), then onto record 545 (`4005110d`), record 548
(`9a0999c4`), record 549 (`e63a2b9b`) and record 547 (`959bfd4e`); what the merge-up changed is at the end.
Probe `docs/probes/swiftui-text-link-handler.swift` (two byte-identical runs): SwiftUI has no help, menu or observable hover
underline of a link's own.

## What landed

`ElementGroup.textLinkHandler(_:underlinesOnHover:)`, `TextLinkHandler` (`open`, `help(for:)`, `menu(for:)`) and
`TextLinkMenuItem`. The rules are `LI-H`'s; the code is `Sources/MetalUI/TextLinkHandler.swift`.

## The hover underline, and what was tried

Reading hover in the element rebuilt the hovered row on every frame, so it was dropped. The text paints the underline
invisible, in place and snapped to device pixels, keyed by the link's id; the window finds the key with the pointer style's
own hit test and reveals it in the finished scene. Unsnapped, the hidden rect stopped a moved retained row from replaying.

## Costs (debug, `SWIFT_DETERMINISTIC_HASHING=1`, requests/allocations)

A transcript of six `.equatable()` rows with one link each and a streaming last row, measured against master's sources
(`23a24366b`) on one machine.

- **No handler: master's numbers exactly**, client on: warm 3051 to 3133, idle 3/2624, streamed 5/3069 to 3133, resting
  5/3212 to 3226, click 3/3466. A first version read +26 a frame: a `filter` over the frame's hitboxes allocates per element
  in a debug build. The loop goes by index.
- **Rows built and element requests** with a handler: those with none (0 rows, 5 requests a delta), pointer on a link or not.
- **Entering or leaving a link** draws one frame; resting draws none.
- **The hover underline, pointer on the link, a frame:** 41 allocations over the underline off, the same as the same links
  underlined statically (2267 against 2266, client off). The hover lookup itself costs nothing measurable.
- **A handler at all, pointer resting on a link:** about 49 allocations a frame over no handler (client off), 7 without the
  pointer: each link gains a non-opaque contextual hit region, as `.help` on an element does.

## Tests

`TextLinkHandlerTests` (8 functions, 12 cases) and `TextLinkNoHandlerCostTests` (1), over `TextLinkRowFixture`. The
no-handler test pins element requests; its allocation figures are one machine's, compared by hand with master's above.

## Mutations

Three batches, each reddening the named test:

- One key for the whole text: `hoveringALinkUnderlines...`. The environment's action used instead of the handler's:
  `aLinkClickGoesToTheNearestHandler`. No hint set: `anAccessibilityClientGetsTheLinksHintAndMenu`.
- The underline flag ignored: `aHandlerThatAsksForNoUnderlinePaintsNone`. No fallback help: `theHelpOfTheLinkUnder...`.
  No fallback menu: `aSecondaryPressOpensTheMenu...`. An uncomparable environment write: `aRootHandlerLeaves...`.
- The underline rect not snapped: `hoveringALinkUnderlines...` and `aRootHandlerLeaves...` (bottom anchor). Link menus not
  advertised: `anAccessibilityClient...`. A `nil` handler writing nothing: `aLinkClickGoesToTheNearestHandler`.
- A redraw on a hovered-key change, removed: nothing went red, because a move onto or off a link already redraws. The
  line was deleted.

## Found, not fixed

- A **statically underlined** run in a `.equatable()` row of a bottom-anchored transcript is rebuilt on every streamed delta
  (23 to 148 element requests against 5): the underline rect is not snapped to device pixels, so the moved row is refused.
  Master's code; the underline added here is snapped.
- `TextSelection`'s menu `Copy` is not offered in a link's own menu (`LI-H` item 2).

## Merge-up (records 542, 545, 547, 548 and 549)

- **One link is the adjacent runs with the same destination** (`BM-V`). The click, help and menu already followed
  `registerTextLinks`' grouping; **the hover underline did not**: it was keyed by its own run's index, so only the first
  run of a styled link was underlined, and only with the pointer on that run. `drawStyledText` now keys it by the link's
  head run (`LinkRuns.end(of:in:by:)`).
- **`file:`** (`LI-I`): the refusal is the default `openURL` action's, which a handler replaces below the modifier. A
  handler gets a `file:` URL and decides: `.systemAction` opens it (the opt-in); with no handler it is discarded.
- **Accessibility** (`LI-J`): a linked text with an identifier keeps its node and its links keep the handler's hint and
  menu; a labelled one publishes no link element and takes no menu from them. No code change.

Four tests in `TextLinkHandlerTests`: `aStyledLinkGoesToTheHandlerAsOneLink`,
`hoveringAnyRunOfAStyledLinkUnderlinesTheWholeLink`, `aHandlerDecidesAFileLink` and
`aLinkedTextsAccessibilityKeepsTheHandlersHintAndMenu`. Mutations, each reddening the named tests:

1. The underline keyed by its own run (the code before the merge-up): `hoveringAnyRunOfAStyledLink...`.
2. `environment.openURL` for `linkAction` in `Text.prepaint`: `aStyledLinkGoesToTheHandlerAsOneLink`,
   `aHandlerDecidesAFileLink`, `aLinkClickGoesToTheNearestHandler`.
3. A record with a text distributing to its children: `aLinkedTextsAccessibility...`.
4. Links under a handler left out of the window's menu elements: `aStyledLinkGoesToTheHandlerAsOneLink`,
   `anAccessibilityClientGetsTheLinksHintAndMenu`.
5. A `file:` link refused in its click path: `aHandlerDecidesAFileLink`.

**Off Apple platforms.** The branch's link tests first failed CI on Linux and Windows: the fixture called the Apple-only
`countAllocations`, and `TestWindow` had no text system. They now count only on Apple and use `harnessTextSystem` (the
portable system over Noto Sans) everywhere, so the cost figures above, measured with CoreText, are not what the tests
print. The styled link's runs differ by paint, not weight (the test font has one face). The five mutations were run
again over these fixtures, with the same named tests red.

**CI's readings.** Three CI runs read different numbers from this Mac in `aRootHandlerLeaves...`, and the test compares in
one process instead; no bound was raised (48 and 8 stand):

- Bottom anchor, macOS: the underline on reads 77 allocations over off, with CoreText and with the portable system (41
  here, and 41 at the top anchor on both). There the test now holds what a resting pointer adds to underlined links (161
  on CI and here) to what it adds to links with the underline off. The top anchor's assertion is unchanged.
- Off Apple platforms a frame with the pointer resting on a link asks 3 element requests where one without asks 5, in the
  arm with no handler too. The arm with no pointer is compared with a no-handler arm with no pointer, and the literal 5 is
  pinned on Apple platforms only. Not investigated: it is not the handler's.
