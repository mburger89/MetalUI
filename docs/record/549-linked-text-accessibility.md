# 549: a linked `Text` keeps its accessibility node (`LI-J`)

Branch `fix/linked-text-ax`, on master `23a24366b`. Ruling `LI-J` in `docs/superpowers/2026-11-04-text-links-decisions.md`
(amends `LI-E`). Class `A`, no divergence, no public API.
Merged up onto master `9a0999c4` (records 542, 545 and 548; `LI-I` is record 548's, so the next id is `LI-K`; no
divergence label or count changed).

## The bug (Bismuth)

`registerTextLinks` records one `.link` per run under the text's own id, so the text has children. The tree builder's
step A (`distribute`) runs before step B resolves the text, so the text is still `.generic`, and
`distributes(hasChildren:)` did not look at `record.text`: a linked text with a label, value, hint, identifier, header or
selected trait, its own or handed down by a container, handed it to its links and was removed. A Markdown paragraph
under an identified stack, and a Markdown heading with a link, left only the link words in the tree.

## SwiftUI

`docs/probes/swiftui-linked-text-identifier.swift`, two identical runs, one process per arm (`T5`'s process exits 134
after the text's line, before its link lines; its `kids=2` stands).

| arm | on a `Text` with two links | the text | the links |
| --- | --- | --- | --- |
| T1 | identifier | value = string, the identifier | kept, not given it |
| T2/T3 | a `VStack`'s identifier (over the text's own) | the container's | kept, not given it |
| T4/T9 | a label (own / the stack's) | value = the label | **none** |
| T5 | a value | label = string, value | kept |
| T6 | a hint | the hint | kept |
| T7/T8 | header trait (+ identifier) | `AXHeading`, label = string | kept, no label read |
| T10 | selected | selected | kept |

## The change

`AccessibilityTreeBuilder` only: `distributes` requires `record.text == nil`; in `distribute`, a text with a label keeps
no `.isLink` child. `TextLinks.swift` is untouched. Under a heading SwiftUI's link elements read no label; MetalUI's
keep their run's text (`LI-J` item 4).

## Tests

`LinkedTextAccessibilityTests`, 8. They assert links present, pressable and unnamed, never their count. On master's
sources 13 issues in the six arms that declare something. Mutations, each red: `record.text == nil` removed (the
identifier, container, heading, value/hint/selected and AppKit bridge tests); the link filter removed (the label test);
the filter without `node.label != nil` (every test that expects links).

## Cost

The change is in the tree build, which runs only while a client collects; with no client nothing runs and nothing is
published. Element requests of a redrawn frame: 1 and 1 (plain and identified linked text), with and without a client,
on master and here. One tree build, debug allocations, master to branch: plain linked 104 to 93, identified linked 88 to
88, unlinked text 55 to 44, labelled unlinked text 50 to 39 (a text now short-circuits `distributes` before its
trait-set literal, which a debug build allocates). The test pins identified <= plain in one process; the absolute
numbers are not pinned.

Three exact idle-frame pins of windows with the default accessibility client read lower on CI's macOS and were lowered,
by 11 a text: `ScrollThumbCostTests` and `ScrollPhaseCostTests` 6625 to 6295, `TruncationNarrowTests` 888 to 844. No
pin or ceiling was raised.
