# 479 - Harness: standard menu items, drawn text and images per element (`HT-AF`)

**Renumbered:** published as record 476; #496 (focused values) merged record 476 first, so this is 479.

Branch `feat/harness-menu-text-images`, on master `64af4b2e`. Plexus (a MetalUI node-editor app with headless UI tests) asked for three `MetalUITesting` queries and an investigation.
Class `M`, no divergence (label 262, reserved for this branch, is unused). No SwiftUI probe: these are harness APIs (SwiftUI tests out of process, `HT-B`); they are modelled on XCUITest and on `drawnTextColors(in:)` (`HT-AE`).

## 1. Standard menu items

`performMenuBarItem` threw `.noMenuItem` for any item with a `standardAction` (`HT-T` item 3: `PlatformMenuBar.perform` never sees one, and the headless platform has no command to run). The reason still holds, so the
item is still never handed to `bar.perform`; the harness now runs what AppKit does for the action (`TestAppMenuBar.performStandardMenuItem`): Close is `simulateCloseRequest()` on the key window (else the last open one),
so `onCloseRequest` is asked; Quit is `platform.simulateTerminateRequest()` (the app's `onTerminateRequest`, else the walk, `SG-M`); Minimize and Zoom send the window action. With no open window Close, Minimize and Zoom throw
`.disabledMenuItem`. Everything else (About, Hide, the Edit commands, Bring All to Front) throws `TestHarnessError.unsupportedStandardMenuItem(path, action:)`, naming the action. The Edit commands are not simulated: AppKit
enables them by responder-chain validation, which the headless platform does not model; a test uses `typeKey` or the clipboard calls.

Calls for Plexus:

```swift
try app.performMenuBarItem("File", "Close")            // asks Window.onCloseRequest, as File > Close does
let quit = try #require(app.menuBar.flatMap(\.items).first { $0.standardAction == .quit })   // titled "Quit <process>"
try app.performMenuBarItem(app.menuBar[0].title, quit.title)   // the app's terminate request: .later keeps the alert up
app.platform.terminateReplies                          // [true] / [false] once the app replies
```

## 2. Drawn text

`window.recordsDrawnText = true`, then `try window.drawnText(in: element) -> [String]` (one string per placed run, in the order the frame placed them) and `try window.allDrawnText`. The scene's glyphs carry atlas keys and
no characters, so the strings come from a tap in the text systems: `TextPlacementTap.sink` (`MetalUITextSystem`, `package`, a static optional closure) called by `CoreTextTextSystem` and `PortableTextSystem` in `placeGlyphs` and `layOut`.
`TestWindow.tick()` installs the sink only for the frame it draws while recording is on. Off, a placed run costs one load and a branch, no string is built or copied, and no hot record has a new field. Recording turns
`Window.testingRetainedSubtrees` off (a replayed `.equatable()` occurrence places no text) and draws one fresh frame; turning it off restores both. A run belongs to the element holding its first glyph's pen position. Covered: `Text`,
`ProposalText`, labels, `TextField` text and placeholder, drawn menus, alerts and tooltips, styled and rich text, code lines. Not covered: text a `GPUSurface` writes (not in the headless scene) and the place of a run under a
scale or rotation effect. Plexus's node titles are plain `Text` inside `.equatable()` cards, so they are covered (the retained-card arm is tested).

## 3. Images per element

`window.images(in: element) -> [MUIImage]`: `allImages` filtered by the quad's centre in the element's frame, `drawnTextColors(in:)`'s rule. Replaces Plexus's hand-written `imagesDrawn(in:)`.

## 4. Investigation: a quit alert answering "terminate" after Cancel (no bug found)

Mapping from button press to action, end to end, for the three-button alert Plexus declares (Save, Discard (destructive), Cancel (`.cancel`)):

- `AlertButtons.resolve` (`Alert.swift:49-70`) builds one `[Resolved]` array, cancel buttons moved last (`:55`); that one array is both the platform's buttons and the actions: `PlatformAlert(buttons: content.buttons.map(\.platform))`
  (`Presentations.swift:317-318`) and `content.buttons[index].action` (`:371-373`). The indices cannot diverge, and a Cancel declared first is still last in both.
- `content` is made once at present (`:315`, `make()`) and kept in `presentations.inFlight` with the token (`:316`); `handleAlertResult` (`:362`) reads that stored content, never a rebuilt one, and drops an answer whose token is not the
  in-flight one (`:363-364`), so a second alert or a stale answer cannot reach another alert's buttons.
- `AppKitPresentations.presentAlert` (`:150-179`) adds the buttons in that order (`:155-157`), maps the response with `response.rawValue - alertFirstButtonReturn` (`:164`) and the count check (`:165`); the key equivalents are set
  per seam role after the sheet begins (`:174-176`) and affect no index. A dismissal (`.abort`) maps to `nil`, which runs no action (`:371`).
- The action then `isPresented = false` order (`SV-AS`, `:374-377`) means Cancel's `cancelPending()` runs first (`replyToTerminate(false)`); the binding's `set(false)` that follows only schedules `alertDismissed()`, a no-op once `pendingAction` is nil.

Nothing in MetalUI maps one press to another button. The remaining explanations are outside it: System Events' `click button "Cancel" of sheet 1` is an AXPress, but for a sheet that is still sliding in it can fall back to a pointer
click at the button's stale position, which on a stacked three-button alert lands on its neighbour (Discard sits directly above Cancel); one failure in fourteen is that shape. `quitLog` in Plexus tells the two apart: a Discard
reached through MetalUI logs no "alert cancelled" line and reaches `resolvePending(_, .discard)`; a real Cancel logs `alert cancelled for quit` first. No test was added (no failing behaviour to pin).

## Cost

Four redrawn frames of a demo window that never records: 48 element requests and 6545 allocations, exactly master's (measured with `TextPlacementTap`'s two bodies emptied, twice each way, then restored); `MUIGlyph` 88, `TextGlyph` 80,
`MUIImage` 64 bytes unchanged. `aWindowThatNeverAsksCostsWhatItDid`. Recording frames cost more (retention off): not pinned, stated at `recordsDrawnText`.

## Tests

`HarnessStandardMenuTests` 6 (and the 2.28 test in `HarnessMenuTests` moved from `.noMenuItem` to the new error), `DrawnTextTests` 8, `ImagesInElementTests` 4.

## Mutations (each reverted; the failing tests named)

`HarnessStandardMenuTests`: Close calling `close()` for `requestClose()` reddened `fileCloseAsksTheWindowsCloseRequest`; the key window ignored (`open.last`) `fileCloseActsOnTheKeyWindow`; Quit closing every window directly
`quitAsksTheAppsTerminateRequestAndAPendingOneIsAnswered` and `quitWalksTheWindowsAsAQuitDoes`; Zoom sending `.minimize` `minimizeAndZoomSendTheWindowAction`; the unsupported arm throwing `.noMenuItem`
`aStandardItemTheHarnessCannotSimulateNamesItsAction` and `aStandardMenuBarItemIsNotPerformed`.
`DrawnTextTests`: the frame ignored reddened six tests (the element, container, scale, retained, group/control, idle-tick and CoreText ones); the runs reversed `anElementAnswersItsOwnTextAndAContainerAllOfItInOrder` and `theScaleFactorIsApplied`;
retention left on `aRetainedOccurrenceAndANewFrameAreBothRecorded` and `recordingEndsCleanly`; the scale ignored `theScaleFactorIsApplied`; the sink left installed `recordingEndsCleanly` and `aWindowThatNeverAsksCostsWhatItDid`; the recording replaced by an idle
tick `anIdleTickKeepsTheLastFramesRecording`; the tap dropped from `CoreTextTextSystem.placeGlyphs` `coreTextPlacesTheSameStrings`, from `PortableTextSystem.placeGlyphs` five tests; the tap copying the glyphs while no sink is installed
(`junk = glyphs.map { $0 }`, 6741 allocations against 6545) `aWindowThatNeverAsksCostsWhatItDid` (a first version of this mutation, one string appended to a static array, reddened nothing: the array's growth fell outside the measured frames, so the mutation was
changed, not the test).
`ImagesInElementTests`: every quad returned reddened all three of the first tests; the quad's corner for its centre the same three; the scale ignored `theScaleFactorIsAppliedToTheFrame`.

## Full run

Root 7858 tests in 86 suites on this branch (`--build-system native`, `--no-parallel`; 18 new: `HarnessStandardMenuTests` 6, `DrawnTextTests` 8, `ImagesInElementTests` 4): green except `aWindowWithNoBackdropCostsTheSameSteadyFrameAsBefore`, the known load flake
(144 allocations against a control of 140; it failed in the full run and once alone, and passed in two of three further runs alone; an AppKit window with a `Box`, no text, untouched by this change). Lint and both inventory scripts print nothing.
