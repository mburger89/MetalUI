# 521 — `revealFile`: show a file in the system's file viewer (`feat/reveal-file`)

Date 2026-12-23, master `bd953c74`, merged up onto record 520 (master `7309e327`); written as record 520 and renumbered at
the merge, `lazy-prepend-at-top` having landed that number first. Ruling `AS-Y`, class M, no divergence; Plexus ("Show in Finder" per Library file).
Probe `docs/probes/swiftui-reveal-file.sh` (two identical runs): SwiftUI and SwiftUICore declare no reveal or
file-viewer API.

## Shape
`PlatformWindow.revealFile(_:) -> Bool`, defaulted `false`. AppKit refuses a non-file or missing URL
(`revealTarget(for:)`), else `NSWorkspace.activateFileViewerSelecting`. SDL refuses the same, else `SDL_OpenURL`s the
parent folder through `openURL(_:)`: the folder opens, the file is not selected. Headless records `revealedFiles`,
refused calls included. Apps: `@Environment(\.revealFile)` (`RevealFileAction`, the window's `URLOpener` stamp,
`Equatable` by it) and `Window.revealFile(_:)`.

## Tests
`RevealFileTests` 4 (the environment action from a button, refusals and recording, off a window, an `.equatable()`
row that reads the action stays skipped), `RevealFileSeamTests` 2 (AppKit's predicate; a conformer with no
`revealFile`), `sdlRevealFileOpensTheParentFolderOfAnExistingFile` in `Backends/SDL` (seam replaced: nothing opens),
`RevealFileCostTests` 1 (the control below). **No test opens Finder, a file manager or a browser.**

Cost, as a **same-process control** (`readingTheRevealActionWithoutCallingItCostsNothing`): thirty `.equatable()` text
rows declaring `@Environment(\.revealFile)` against the same rows declaring `@Environment(\.displayScale)`, least of three
fresh windows each. Idle 1 element request both and 5408 allocations both; the frame after an `@Observable` write 61
requests both and 28090 allocations both (this Mac, debug). The test requires reading at or below the control, and the
requests exactly. **Not the control:** rows declaring no `@Environment` cost 4928 / 27580, because any declared property
costs 16 allocations a row (17 after a write), whatever it reads.

**No absolute allocation pin.** Two fixtures pinned master `bd953c74`'s counts, measured on this Mac and equal to the
branch's here (controls and clicks: 51 requests, 6930 / 13220; text rows: 61, 7753 / 20501); both failed CI's macOS
`build` job on allocations only (the first read 6950 / 13672 there). This Mac's toolchain differs from CI's.

## Mutations (each restored)
| Mutation | Red |
|---|---|
| AppKit existence check dropped | `appKitRevealsOnlyAFileURLThatExists` |
| AppKit `isFileURL` check dropped | the same |
| headless existence check dropped | `theWindowRefusesAMissingFileAndANonFileURLAndRecordsEveryCall` |
| headless `isFileURL` check dropped | the same |
| headless recording dropped | `aButtonRevealsAnExistingFileThroughTheEnvironment`, `theWindowRefusesAMissingFileAndANonFileURLAndRecordsEveryCall` |
| getter hands the action no opener | `aButtonRevealsAnExistingFileThroughTheEnvironment` |
| default answers `true` | `aPlatformWindowWithoutAFileViewerAnswersFalse` |
| requirement removed from `PlatformWindow` (static default) | the same two |
| `Equatable` conformance removed | `anEquatableRowThatReadsTheActionIsStillSkipped`, `readingTheRevealActionWithoutCallingItCostsNothing` |
| a `URLOpener` made per frame | `readingTheRevealActionWithoutCallingItCostsNothing` (reading rows not skipped: 61 requests, 14661 against 5590), `anEquatableRowThatReadsTheActionIsStillSkipped` |
| SDL: the file itself sent; existence check dropped; `isFileURL` dropped | `sdlRevealFileOpensTheParentFolderOfAnExistingFile` (each) |

## Counts
Root 8259 tests in 93 suites (+7), full run (`--build-system native`, `--no-parallel`, deterministic hashing) green
except `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` and `aFocusedFieldTakingOptionTypedCharactersCostsWhatItDid`,
load flakes that pass alone. `Backends/SDL` on macOS builds; the open-URL filter is green (3 tests).
