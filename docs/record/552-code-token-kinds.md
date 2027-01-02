# 552: eight more token kinds in the ready-made code highlighter (`BM-X`)

Branch `feat/code-token-kinds`, on master `959bfd4e`, merged up onto record 551 (master `310e41396`). Ruling `BM-X` in
`docs/superpowers/2026-11-07-block-markdown-decisions.md` (`BM-W` is record 551's). Class `M`: SwiftUI has no block
Markdown, so no probe and no divergence.

## Why

Bismuth's iPhone app took `CodeLexer` and colours more of a fence than the Mac side could: function names, `@name`,
declared parameters, operators, `self`, constants, escapes and the values inside a string
(`BismuthMobileKit/.../Model/CodeLexer.swift` at `f7a894f`, read only).

## What

- `CodeTokenKind` gains `function`, `decorator`, `parameter`, `operator`, `selfReference`, `constant`, `escape`,
  `interpolation`; `BasicCodeHighlighter.Palette` gains a style of each name, all `nil` by default.
- **Two paths.** With all eight `nil` the plain scanner runs as before. With any set, `CodeLexerRich.swift` runs, and
  each token carries `base`, the plain scanner's kind for those bytes; it draws `palette[kind] ?? palette[base]`.
- The rich scan asks only for what is styled: values need `interpolation`, string cuts need `escape`, a plain member
  needs `function`, punctuation needs `punctuation`.
- `punctuation` is kept (Bismuth dropped it).
- Resume: `CodeRichState` holds the plain state, the open string, up to 32 levels (the rest counted), the declaring and
  list flags, the last significant byte. `CodeLexState` stays 12 bytes, so the plain path's boxed state is unchanged; the
  rich state boxes once per checkpoint.

## The four differences from Bismuth's lexer (for the phone to follow)

Bismuth accepted all four (2027-01-01) and will set all eight styles.

1. A `__dunder__` name and Python's `super` were plain here: with `selfReference` `nil` they stay plain, not keyword.
2. A shell `$x` inside double quotes is a `variable` only with `interpolation` set, else part of the string.
3. A keyword or literal word after a single `.` that is not called draws plain only when `function` is set; without it,
   it keeps its colour. Called, it is a `function` whose base is the keyword.
4. A declared name the plain scanner colours (`func Foo`) keeps that colour when `function` is `nil`.

## Parity with Bismuth's samples

Every lexer test of `CodeColoursTests.swift` is ported with its expected tokens copied (`CodeLexerRichTests`: the
Python, Swift, JavaScript and shell samples, Swift declarations, members, Python names and strings, what never ends, and
the deep-nesting sample's expected tokens), run with values, escapes and plain members on and punctuation off. **No
sample differs.** `coloursAndPiecesFollowTheTheme` is their theme type's and has no counterpart.

## Tests

20 new test functions: `CodeLexerRichTests` 15, `CodeHighlighterGoldenTests` 1 (every prefix of twelve fixtures under a
palette with no new style gives master's runs; the digests were recorded on unmodified master),
`CodeHighlighterRichTests` 3, and one cost test in `FenceStreamingCostTests`.

## Mutations

Each applied alone to the sources, built, run over the filtered suites, and reverted.

| mutation | reddened |
| --- | --- |
| no `base` fallback | `eachNewStyleAloneChangesOnlyItsKind` |
| rich path always taken | `aPaletteWithNoNewStyleDrawsMastersRuns`, `aRichPaletteResumesThroughThePublicProtocol` |
| no member rule | `members`, `swiftDeclarations`, `theJavaScriptSample`, `eachNewStyle…` |
| level stack not in the checkpoint | both resume tests, `deepNestingStaysQuickAndCapped`, the public resume |
| last byte not in the checkpoint | `everyLineStartOfARichConstructResumesToTheWholeScan` |
| no dunder rule | `members`, `pythonNames`, `theUsersPythonSample`, `eachNewStyle…` |
| Swift `\(` read as an escape | `aStringIsCutOnlyWhereAsked` |
| no depth cap | `deepNestingStaysQuickAndCapped` |
| shell command place kept after a string | `aStringIsCutOnlyWhereAsked`, `theShellSample`, both resume tests |
| the same, in a resumed string only | both resume tests |
| escapes flag not restored on resume | `everyLineStartOfARichConstructResumesToTheWholeScan` |
| `interpolation` ignored | `aStringIsCutOnlyWhereAsked`, `eachNewStyle…` |
| `function` ignored for plain members | `members`, `eachNewStyle…` |
| rich path lexing the fence from its top on every token | `aStreamedTokenUnderARichPaletteCostsItsPinnedAllocations`, the public resume and others |

## Cost

`FenceStreamingCostTests` numbers, debug, `SWIFT_DETERMINISTIC_HASHING=1`, three streamed tokens each.

| arm | element requests | allocations |
| --- | --- | --- |
| 20 KB, highlighter, master | 15 | 68,100 / 68,278 / 68,457 |
| 20 KB, highlighter, this branch | 15 | 68,100 / 68,278 / 68,457 |
| 20 KB, every new style | 15 | 81,952 / 82,228 / 82,960 (pinned at most 88,000) |
| 100 KB, highlighter, master | 15 | 71,449 / 70,664 / 72,174 |
| 100 KB, highlighter, this branch | 15 | 71,448 / 70,663 / 72,173 |
| 100 KB, every new style | 15 | 78,049 / 78,592 / 77,937 (pinned at most 85,000) |
| idle closed fence (off, plain, every style) | 4 | 5,969, master's |
| app with no Markdown, idle / write | 3 / 3 | 2,011 / 3,802, master's |

A second run of the same tree read one allocation more or less on some rows; the plain path is master's code. Boxing 100 rich resume states allocates 100 more than 100 plain ones (0 and 100 locally, 100 and 200 on CI's macOS). A rich
palette costs about a fifth more allocations a token at 20 KB and under a tenth at 100 KB; only an app that sets a new
style pays. No existing pin or ceiling moved.
