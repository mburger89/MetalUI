# 486 — A ready-made fence highlighter, opt-in (`BM-Q`)

Branch `feat/markdown-fence-highlighter`, from master `4694a3f5`. Bismuth (a local-LLM chat app) renders replies with `MarkdownView`;
`.codeHighlighter(_:)` (`BM-F`) existed but MetalUI shipped no conformer, so fences were plain monospace.

## Probe
None: class M. SwiftUI has no block Markdown and no highlighter API, so there is nothing to measure; the ruling says so.

## Change
- `Sources/MetalUIMarkdown/CodeLexer.swift` (`package`, imports nothing): `CodeLexer.tokens(in:language:punctuation:)` returns
  `(kind, UTF-8 range)` for swift, python, javascript/typescript, json, shell and markdown; `CodeLanguage(infoString:)` maps the
  fence's first word, any case, with the aliases of the brief. One pass, a keyword table per language, bounded look-aheads.
- `Sources/MetalUI/Markdown/BasicCodeHighlighter.swift` (public): the `final class`, `Sendable`, and `BasicCodeHighlighter.Palette`
  (a `CodeStyle?` per token kind, `Palette()` = GitHub's colours as `Color(light:dark:)`, punctuation `nil` by default and then not
  lexed). Unknown or nil language answers `[]`.
- Placement: the lexer is in the pure target so it needs no UI and a UI-free library can use it, and so its tests (exact tokens,
  fuzz) run in the small `MetalUIMarkdownTests`; the palette is `CodeStyle`, which is `MetalUI`'s.
- The Markdown demo uses it (the demo's own Swift-only highlighter is deleted; `MarkdownDemoTests` reads it).
- Docs: `BM-Q`, `docs/rules/text.md`, `decision-prefixes.md` (next `BM-R`), the inventory row (`markdown-views`), README row.

## Cost
Release (`swiftc -O` over the lexer file alone, 2,000-line fences, best of 20, one thread): Swift 123 KB 887 us (7 us/KB), Python 64 KB
171 us (2), JS 107 KB 359 us (3), JSON 103 KB 137 us (1), shell 85 KB 739 us (8), Markdown 43 KB 44 us (1); 4x the text keeps us/KB
flat (3, 2, 3, 2, 5, 1), punctuation on adds under 10 %. An adversarial set (60,000 repeats of `*a `, `` `a ``, `[a `, `_a `, `${a`,
`` `${ ``, `/*`, `"`, `\`, `#"` in all six languages) runs without a slow case after the shell `${` look-ahead was bounded (it was
quadratic: 3.9 s for 200 KB, now under 50 ms).
Called once per changed fence on the whole code (`BM-F`): a streamed token on a 100 KB fence re-lexes it for about 1 ms.
No highlighter set: the view path is unchanged (`git diff` touches only new files, the demo and docs), measured
(`aMarkdownViewWithNoHighlighterCostsWhatItDid`, a three-reply fenced transcript, debug, harness text system): idle frame 1 element
request and 53,342 allocations, a streamed token 6 requests and 68,076, under `SWIFT_DETERMINISTIC_HASHING=1` (three identical
runs); a plain run's random hash seed moves the allocations by up to 4, so they are pinned only under that variable, at those
values, as `RowTapMenuTests` does; the requests are pinned always. These are the tree's own numbers with the new files unreferenced
by the view.

## Tests (+14)
`CodeLexerTests` 10: `theInfoStringNamesTheLanguageWithAliasesInAnyCase`, `swiftTokens`, `pythonTokens`, `javaScriptTokens`, `jsonTokens`,
`shellTokens`, `markdownTokens` (exact token lists per language fixture), `malformedInputEndsWhereTheTextOrLineDoes` (28 cases:
unterminated strings, comments, template, fence, link, a lone backslash, empty text), `randomTextNeverBreaksAnyLanguage` (1,500 rounds
of tricky-character text and a third of them random bytes, six languages, punctuation on and off: ascending, non-empty, in range, on
scalar boundaries), `unmatchedOpenersStayLinear`. `BasicCodeHighlighterTests` 4: `anUnknownOrMissingLanguageAnswersPlainText`,
`eachKindTakesItsPalettesStyleAndNilDropsTheRun`, `everyLanguageAnswersWellFormedRunsForEveryPrefix` (every prefix of a multi-byte fixture
per language), `aMarkdownViewWithNoHighlighterCostsWhatItDid`.

## Mutations (each reverted)
Lexer: nested Swift comments off reddens `swiftTokens`; the JSON key test removed reddens `jsonTokens` and `malformedInput...`; the
Python string-prefix check off reddens `pythonTokens`; the shell backslash's continuation-byte skip removed reddens
`randomTextNeverBreaksAnyLanguage` (a first version of this fuzz found it, and the quadratic shell `${`); the template `${` start
changed reddens `javaScriptTokens`; the info string not lower-cased reddens the alias test; the shell command flag never set reddens
`shellTokens`; Swift's single-line newline stop removed reddens `malformedInput...`; the Markdown heading test changed reddens
`markdownTokens`. Highlighter: the style table indexed one kind off reddens the palette test; the language guard replaced by a Swift
default reddens the unknown-language test; punctuation always lexed reddens the cost test's allocations; `MarkdownCodeFence`
calling a default `BasicCodeHighlighter` when none is set reddens the cost test (54,158 and 68,380 against the pins, measured before the pins were tightened).

## Carried
A regex literal in JS, shell heredocs and `$(..)` inside double quotes, Python's `match` soft keywords, TypeScript generics and
JSX tags are not told apart; a language is a table row and a scanner. An app that wants tree-sitter writes its own conformer.
