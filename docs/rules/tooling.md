# Tooling, tests, guides, sample app

Sharded from `CLAUDE.md` on 2026-10-29; paragraphs are verbatim. "(above)"/"(below)" refer to the
old single-file order: find a prefix with `grep -n '<PREFIX>-' docs/rules/*.md`. Detail, pinning tests and
history for each paragraph: record §69 (same heading), §19, §01; newer ones cite their own record.

**Scaffolding** (`SC-`, record §72, `docs/getting-started.md`): `metalui new`
is the `MetalUICLI` executable over `MetalUIScaffold` — Foundation only, every
declaration `package` (a tool, not API: no inventory row). `--cross-platform`
works from any source, `--local` or the URL (the SDL backend is a root-package product behind traits, `PX-J`, which supersedes `SC-C`). **A change to
`docs/packaging.md`'s recipe, `App`'s initialisers or the starter's API
changes the generated text too** — re-run
`METALUI_RUN_SCAFFOLD_BUILD_TEST=1 swift test --filter aGeneratedPackageBuildsAgainstThisCheckout`.
The default dependency is **pinned** (`SC-I`): `revision:` the merge base of
HEAD and `origin/master` in the checkout `#filePath` names, falling back to
`branch: "master"` with a note; the lookup is injected, so a test never runs
git on the checkout's history. **A refused name is a measured build failure**
(`SC-H`): add one only after generating and building a package with it. **A release build with no checkout asks for its own release** (`SC-J`): `metaluiVersion` in `Sources/MetalUIScaffold/Version.swift` is the single source; the order is checkout pin, then `.upToNextMinor(from:)` (0.x) or `from:` for a `MAJOR.MINOR.PATCH` version on the default URL, then the branch; a tag `vX.Y.Z` must equal `v` + `metaluiVersion` (`.github/workflows/release.yml`).

**Sample app (`EX-`, record §136, `Examples/Jotter/README.md`).** `Examples/Jotter` is the repo's one real app: a notes app in **its own SwiftPM
package** (library `JotterKit`, executable, `JotterTests`) depending on the checkout by path with the scaffold's products and traits (`EX-A`, `EX-B`;
not a root target, so no PC-A list, census or CI build of the root grows), built and tested on macOS and in the Linux image with the SDL trait. It uses
only existing API: no `Sources/` change, no divergence, no public declaration. Its tests run over `MetalUITesting` the way `docs/testing.md` tells an
author (21, 20 off Darwin). **A change to `docs/packaging.md`'s recipe, `App`'s initialisers, the scaffold's manifest or an API the app uses can break
it**: run `METALUI_RUN_SAMPLE_APP_TEST=1 swift test --filter aSampleAppBuildsAndItsTestsPassAgainstThisCheckout` (the root's two manifest/docs tests run always,
CI runs `swift test --package-path Examples/Jotter` on macOS and in the Linux image). Every section is its own `Component` (1 MB stacks); a `List` row is one
`Element` (a `Column` around an `.equatable()` component); `.focused($flag)` goes on the control before any wrapper (`EX-N`). Rough edges are findings in
record §136 §2, not fixes.

**Test harness (`HT-`, record §91, `docs/testing.md`).** `MetalUITesting` is a portable library
product for test targets only (`MetalUI` never links it): `TestApp`/`TestWindow` run the **real**
`App.openWindow` and `Window` over `HeadlessPlatform`/`HeadlessPlatformWindow`/
`HeadlessWindowRenderer`, which implement every platform requirement honestly (options default to
AppKit's answers). Input is XCUITest's names with AppKit's key routing; a **simulated clock**
(`tick`, `advance(by:)`, `runUntilIdle()` — four quiet yields, bounded at 64 rounds, a closed window counting as clean, and work only the clock can finish (a fade, an animation, a held long press, a tooltip's delay) never dirtying it, `HT-Z`; `runUntil(timeout:_:)` waits for work off the main actor by its effect, the real-time bound only a failure bound, `HT-Y`); **an action
draws one frame, `tick` draws the next**, and a test's model is a plain class plus
`setNeedsRedraw()` or `@Observable` with `runUntilIdle()` (the observation hop is asynchronous off
macOS); queries read the accessibility tree (`element(label:)` also matches a static text's string)
and `frame(ofID:)` is the laid-out rect before scroll and effects; presentations are read and
answered at the seam, or driven through the tree where the option makes the window draw them
(`presentsAlertsNatively`, `presentsMenusNatively`, `showsToolbarNatively`,
`HeadlessPlatform.showsMenuBarNatively`); **while a native menu is presented `typeKey`/`typeText` deliver nothing (Escape dismisses it), as AppKit's modal tracking; raw `send` is unaffected (`HT-AA`)**; `FrameWork` counts a frame's work (benchmarks count work,
never time; `maskScopesPushed` and `groupsMasked` read `Frame`'s `CM-A` counters, 0 for a tree with no crossing rounded clip and no shape-clipped group, so a test can guard that no mask group is drawn, record 436). `FrameWork`'s other counters read the adopted attempt alone, so a redone frame's work in the dropped attempts is in the `redoneElementRequests`, `redoneElementPrepaints`, `redoneElementPaints` and `redoneLayout*` fields (add them to the matching field to compare a tree with redos against one without, record 441). `frame(ofID:)` finds an `.id` on proposal content too: an `IdentifiedGroup` records the union of its nodes' rects in a recording frame only and is never a `scrollTo` target (`TW-A`…`TW-C`, record §108). `MetalUI` gains only `package` read-back hooks in `TestingHooks.swift` and
`TestingMenuHooks.swift` (plain-import guards 3.1–3.4 pin them unreachable); no pixels, no GPU
surface draws. `metalui new` generates a test target over it, and `Testing` is a refused name
(`HT-V`). MetalUI-only by class `M`: SwiftUI tests out of process. **`typeText` delivers `"\n"`/`"\r"`/`"\r\n"` as `typeKey(.return)` and `"\t"` as `typeKey(.tab)`, caret or not, as AppKit sends them as key events (`HT-AD`, record 396).** **`performMenuBarItem` on a standard item runs AppKit's command (Close asks the key window's `onCloseRequest`, Quit the app's terminate request, Minimize and Zoom send the window action) and any other standard item throws `unsupportedStandardMenuItem` naming its action; never `bar.perform` (`HT-AF`, amends `HT-T` item 3, record 479). `TestWindow.drawnText(in:)`/`allDrawnText` read the strings a frame placed, only while `recordsDrawnText` is on (a test-installed tap in the text systems, nil and free otherwise, retention off while recording), and `images(in:)` the quads by centre (`HT-AF`); all three per-element queries read where a thing is drawn, under `.offset`, `.scaleEffect`, rotation and a scroll (`HT-AG`, record 481).** **`TestWindow.drawnTextColors(in:)` answers the colours an element's text was drawn in (one per run, from the frame's scene at query time, nothing recorded: `HT-AE`, record 400).** **A menu item is chosen by `.accessibilityIdentifier` as by title** (`chooseMenuItem(accessibilityIdentifier:)`, `performMenuBarItem(accessibilityIdentifier:)`, `MenuEvaluation.item/perform(accessibilityIdentifier:)`; depth-first, the title variant's refusals; `HT-AC`, record 258). **A test window renders to pixels through `MetalUITestingSnapshot`, a macOS-only target (`TestWindow.snapshot()`/`snapshotPNG()`), over the portable `TestWindow.glyphAtlas`/`HeadlessWindowRenderer.lastAtlas`; the harness itself still imports no Metal (`HT-AB`).**

**Developer guides (`DG-`, record §103, `docs/guides/README.md`).** Six task-led guides (layout, state
and identity, input, presentations and the app shell, drawing and GPU, cross-platform) for an author
coming from SwiftUI. **Every `swift` block is compiled**: copied by hand, byte for byte, into a
`// guide: <file> #<n>` region of `Tests/MetalUITestingTests/GuideMirrors*.swift` (an ordinary
target, so no build system skips it, `DG-C`), and `GuideDocCheck.swift` fails on a differing byte,
an unmirrored block, a fence other than `swift`/`text`/`sh`, a dead pin, divergence label or link,
an unmerged-API name and a behaviour word with no `(pin: \`test\`)`. **A new block is written in the
guide, then copied by hand** (no generator, `DG-D`); SDL snippets are `text` fences (`DG-L`); a
mirror test settles with `setNeedsRedraw()` and `tick()`, never `runUntilIdle()` after a click
(`DG-P`). The C23/C24/C27/C28 sections are in (record §107): `frame(ofID:)` does not see a proposal
element's `.id`, so a guide test reads an accessibility frame (`DG-T`). No public API.

**Small items carried (`SM-`, record §147).** No code, no public API, no divergence (765-774 untouched). **`IH-K` image decode cancellation stays carried** (stb's callback EOF saves nothing on a PNG, about two thirds of a JPEG decode on an early cancel, and a JPEG returns a zero-filled full-size image, never `nil`, so a wrapper must discard: `SM-A`); **`SN-L` stays carried**: an activation token cannot be forwarded because SDL's raise ignores the environment (`SM-B`) and D-Bus activation does not fit the pure-C transport (`SM-C`); **`P3c` R8 coverage with a shader tint stays carried** on `PN-D`'s reading and the absent shader toolchain (`SM-D`; critic review `SM-E`). Re-open each only on the evidence its ruling names.

**`metalui bundle` (`BU-`, record §165).** The command is a pure planner (`parseBundleCommand`, `bundlePlan`, tested as text) over a thin executor (`performBundle`) with every process behind `BundleProcessRunner`, so a unit test never runs `swift build`; the `.app` is ad-hoc signed, not notarized, and the end-to-end test is env-gated (`METALUI_RUN_BUNDLE_TEST=1`).

**Harness timeline clock (`DX-A`, record §166).** A `TestWindow`'s `TimelineView` clock is simulated from the window's first build, so `advance(by:)` alone re-evaluates a periodic timeline; a new timeline-wake path must go through `TimelineStore.scheduler` so the harness can hold it.

**Test hygiene (`TK-`, record 176).** A test that opens a real `NSOpenPanel`/`NSAlert` sheet carries `.enabled(if:)` on the window-server session (`CGSessionCopyCurrentDictionary`: on console, screen not locked), evaluated before the body: `NSOpenPanel.init` blocks about 60 s per call in a locked unfiltered run, and a guard inside the body is too late (`TK-A`, `TK-B`). A test that waits for work the harness's own turns cannot see finished uses `runUntil(timeout:_:)`, never a fixed number of `runUntilIdle()` calls: the count is a bet on executor scheduling and lost 4 in 40 under load in the Linux image (`TK-C`). An SDL test on macOS that counts window-0 drops records only the URLs it pushed: the Cocoa driver reports the process's launch arguments as drops (`TK-D`).

**Opened URLs in the harness (`LI-D`, record §216).** A link click's default action reaches `HeadlessPlatformWindow.openURL(_:)`, which records the string in `openedURLs` (read it as `TestWindow.platformWindow.openedURLs`) and answers `true`; nothing is opened. **No test reaches `NSWorkspace` or `SDL_OpenURL`**: a test of the AppKit seam stops at `AppKitWindow.workspaceURL(for:)`, a test of the SDL seam replaces `SDLWindow.openURLRequest`.

**Frame timing (`FP-`, record §222, `docs/frame-timing.md`).** `Window.frameTiming` is off by default and costs one optional check per input event and per frame; a new stamp site is a clock read into `FrameTiming`'s current sample, never a write to tracked state, and `onFrame`/`onPresented` run after the frame, outside every phase (`FP-D`). A new `WindowRenderer` presentation seam stays defaulted (`FP-F`); a test of timing asserts order, count and identity, never a wall-clock threshold, and pins the allocation count off against on (`recordingAndNotRecordingAllocateTheSame`). The frame's work counters ride on its sample (`FrameTimingWork`, `FP-W`), read from the one `Window.buildWork(of:)` the harness also uses and only while a `FrameTiming` is installed; a retained-trace line starts `frame=<index>`, the sample's `frameIndex`.

**GPU backpressure (`FP-X`, record 499).** `MetalWindowRenderer.beginFrame()` answers `nil` without calling `nextDrawable()` while the buffer committed two frames ago has not completed, so the main thread never blocks behind a busy GPU; a new per-frame acquire, wait or `addCompletedHandler` on the draw path must keep that and allocate nothing.

**CI build cache (`.github/actions/swift-cache`, 2026-11-09).** The slow compiling jobs (macOS `build` with `Examples/Jotter`, Windows root and portable, the SDL Linux and Windows jobs) restore and save their SwiftPM `.build` keyed by OS/arch, job, Swift toolchain, `Package.resolved` and the UTC date (a per-sha key filled the 10 GB repo limit and evicted the Docker layer cache), falling back to the newest cache for the branch, then master; the action first stamps every checked-out source with a content-derived mtime, without which a fresh checkout makes the build system rebuild everything (the Linux root and portable jobs gained nothing and are not cached). **A stale cache looks like the "impossible" errors under `swift package clean`: rule it out with one rerun that skips the restore** (`workflow_dispatch` input `no_cache=true`, or `[no cache]` in the PR title or a pushed head commit message); to purge it bump `v1` in the action. A new slow compiling job uses the composite action. A superseded run of a pull request or non-master branch is cancelled (`concurrency`); master pushes never cancel one another.

**Glyphs in a harness test (`CT-A`, record 291).** `TestWindow.scene.glyphs` is the root target's glyphs only: text inside an offscreen group (an ellipse or path clip, two crossing rounded clips, `opacity`, a blur, a shadow) is in `scene.groupScenes`. A test asking what colour or where the window's text is reads `TestWindow.allGlyphs`.

**Real windows in a test call `installAppKitEventSignal()` first (record 304).** Without HIToolbox's enqueue-signal block the event thread stops the main run loop (`CFRunLoopStop`), and one stop outside a nested run ends the whole test process with exit 0 and no summary line; every helper that builds an `AppKitPlatform` or `AppKitWindow` calls it, and a new one does too.

**Website and API reference.** The site lives in `site/` and the DocC API reference is built by `scripts/build-docs.sh`; both deploy from master through `.github/workflows/pages.yml` to `https://mburger89.github.io/MetalUI/` (API at `/api/`, MetalUITesting at `/api/testing/`).

**Windows STL/Clang mismatch (CI, 2026-11-19).** `windows-latest` images from `20261116` ship MSVC 14.52, whose STL wants Clang 22 (`STL1000`) while Swift 6.4.0 ships Clang 21; `CHarfBuzz` (the only C++ target) defines `_ALLOW_COMPILER_AND_STL_VERSION_MISMATCH` on Windows in `Package.swift`, so consumers need no `-Xcc` flag. Drop it once Swift ships Clang 22. No record: a CI/build-setting change (commit message carries the reason).
