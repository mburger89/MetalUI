# 520 — `revealFile`: show a file in the system's file viewer (`feat/reveal-file`)

Date 2026-12-23, master `bd953c74`. Ruling `AS-Y`, class M, no divergence; Plexus ("Show in Finder" per Library file).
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
`RevealFileCostTests` 1. **No test opens Finder, a file manager or a browser.**

Cost: thirty text rows, idle redraw 61 element requests and 7753 allocations, the frame after an `@Observable` write
61 and 20501, the same on master `bd953c74` (measured with the same test file in a detached worktree) and on this
branch, three runs each, under `SWIFT_DETERMINISTIC_HASHING=1`. **A first fixture failed CI's macOS job**: ten rows
of `Button`s, clicks and accessibility queries counted 6930 / 13220 on this Mac (macOS 27.2) and 6950 / 13672 on the
hosted runner, requests equal (51). Which part differs by host was not isolated; the fixture now has `CMG-H`'s shape
(text rows, no controls, clicks or queries), whose pins agree on both.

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
| `Equatable` conformance removed | `anEquatableRowThatReadsTheActionIsStillSkipped` |
| a `URLOpener` made per frame | `aWindowThatNeverRevealsAFileCostsWhatItDid` (7754 / 20502), `anEquatableRowThatReadsTheActionIsStillSkipped` |
| SDL: the file itself sent; existence check dropped; `isFileURL` dropped | `sdlRevealFileOpensTheParentFolderOfAnExistingFile` (each) |

## Counts
Root 8259 tests in 93 suites (+7), full run (`--build-system native`, `--no-parallel`, deterministic hashing) green
except `aClosedFenceAndAnAppWithNoMarkdownCostWhatTheyDid` and `aFocusedFieldTakingOptionTypedCharactersCostsWhatItDid`,
load flakes that pass alone. `Backends/SDL` on macOS builds; the open-URL filter is green (3 tests).
