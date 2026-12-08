# 493 — Native view hosting, stage 4: focus and the keyboard (`NV-H`)

Branch `feat/native-view-hosting-4`, stacked on stage 3 (`feat/native-view-hosting-3`, record 492), which stacks on stages 2 and 1
(records 490, 488). Design: `docs/superpowers/specs/2026-12-07-native-view-hosting-design.md` §4.6, §8 stage 4; decisions
`docs/superpowers/2026-12-07-native-view-hosting-decisions.md` (`NV-H`). **Stage 4 of five.** Tab, Shift-Tab, clicks and
`@FocusState` now cross between MetalUI and a hosted view; a key equivalent reaches the window's shortcut stage first.

## Probe
`docs/probes/swiftui-nsviewrepresentable-focus-app.swift` (new; arms `R8` and `R9`), two identical runs (diff empty), header records
the output. Events are posted into the probe's own key window (`NSApp.sendEvent`, `NSWindow.sendEvent`); nothing goes to another app.
- **R8.** One key loop: `TextField`, representable `NSTextField`, representable focusable `NSView`, `TextField`, wrapping; Shift-Tab
  reversed. `.focused($f, equals:)` on a representable follows a click, Tab and Shift-Tab; a click on a SwiftUI field resigns the
  representable; `focus = value` focuses it, `nil` leaves the window first responder. A focusable view reads `keyViewSelectionDirection`
  as next on Tab in, previous on Shift-Tab in, direct on a click and on a write; leaving by Tab resigns with next or previous.
- **R9.** A `Button` ⌘-shortcut fires and **wins over a native text view's select-all and copy** (the view's `performKeyEquivalent` is
  never called); a plain key reaches the view and an ancestor `onKeyPress`, which sees it first and can keep it (`.handled`); a Button
  shortcut with no modifier did not fire. This reverses the design's "native responder first": SwiftUI's order is followed.
- Unmeasured (human checks `NVH16`..`NVH18`): Full Keyboard Access, a real web page, IME.

## Design (as shipped)
- **Registration** (`NativeViewCore.prepaint`): `Handlers.isFocusable` when the view subtree has a key view (`NativeViewDriver.acceptsKeyFocus`,
  asked on make and on each update; `nsViewHasKeyView`) or while `Entry.holdsFocus`. No `FocusRegistry` field.
- **Seam** (`NativeViewHosting`): `focusNativeView(token:direction:) -> Bool` (was `Void`), `resignNativeFocus()`, `onNativeFocus`,
  new `onNativeKeyEquivalent`.
- **Window:** `reconcileNativeFocus()` after `finishNativeViews()` (enter, resign, skip a view that takes none in the direction of travel,
  the drawn alert resigns and clears), `handleNativeFocus`, `moveFocusInTabOrder` (extracted from `dispatchFocusTraversal`; records the
  direction on the registry, `?.` nil without a hosted view), `dispatchNativeKeyEquivalent`, `nativeViewToken(at:)` answers `nil` under the alert.
- **AppKit:** KVO of `NSWindow.firstResponder` and `HostContainerView.nativeKeyEquivalent`, both installed by the first attached view;
  `hostedToken(for:)` (field editor to its hosted ancestor), idempotent reports, the transient window state ignored, `left` with the
  key loop's direction, key views re-pointed on entry, `focusNativeView` by `selectKeyView(following:/preceding:)` or
  `makeFirstResponder` with a key-descendant fallback, `resignNativeFocus` by `makeFirstResponder(hostView)`.
- **Keys:** a ⌘ or ⌃ key goes to Button shortcuts then commands, a plain key to `onKeyPress`, before the hosted view (divergence 1145).
- **Sheet interplay:** a sheet seats focus inside itself, which the general "focus is elsewhere, resign" rule handles; the base has no
  sheet, so it is tested with the drawn alert (resigns, takes the pointer). **The sheet arm was checked at the merge-up (below).**

## Divergence labels
The block 1135–1144 had only 1137 left. Extended to **1135–1154** (`docs/rules/divergence-labels.md`); 1145–1154 collide with no label on
master or any remote branch's `divergence-labels.md`. 1145 used (keys); 1146–1154 unused. Live divergences 259 to 260.

## Tests
- `NativeViewFocusTests` (new, headless, 12): a Tab stop only with a key view; a holder is always a stop; Tab in asks forward, Shift-Tab
  backward, a write direct; one request while it holds; a refusing view is skipped; forward and backward left with wrap; direct left and a stale
  report; `@FocusState` both ways; resign when focus moves; the drawn alert; the key equivalent order; no call for a window without it.
- `AppKitNativeViewHostingTests` +5 (real unordered `NSWindow`, NVA-13 to NVA-17): the bridge only after the first view; the recording view's
  `keyViewSelectionDirection` on forward, backward and direct entry and the reports on leaving; KVO for `makeFirstResponder` incl. a field
  editor and a hand-over; `performKeyEquivalent` order through `NSWindow`; the click-resign order (the two AppKit steps made by hand: an
  off-screen window drops `sendEvent` for a mouse press).

## Cost
Stage 1 to 3's pins hold exactly under `SWIFT_DETERMINISTIC_HASHING=1`: a hosted frame with nothing over it **36 requests, 3877 allocations**
(stage 3's number), a steady split frame **39 and 3934** (stage 3's pin), `aWindowWithoutNativeViewsCostsWhatItDid`, `aStaticNativeViewIdlesWithNoFrame`,
`aFrameWithAHostedViewCostsItsPinnedAllocations`, `theRedoneWorkFieldsAddNothingToAnIdleFrame`, the `Hitbox` stride and `RetainedRecord`. Hosting a view
without focus therefore costs the stage 3 pin exactly. Two first versions each cost one allocation and were fixed: the key-view query as its own closure in
`NativeViewDriver` (a capturing closure built every build; it now rides the existing `update` closure and is asked only when the view is updated) and the
post-frame reconcile fetching the platform host before its early-out. A window with no hosted view: `SurfaceRegistry.native == nil`, no observation, no
`nativeKeyEquivalent`, no focus call (`aWindowWithoutAFocusedHostedViewMakesNoFocusCall`, `theFocusBridgeIsInstalledByTheFirstHostedViewOnly`). A hosted
view with no key view registers nothing and asks nothing of the platform. A frame with a focused MetalUI element beside a hosted view: one dictionary
walk, no allocation.

## Mutations
Each applied, one filtered run, reverted:
- Registration never / always / without `holdsFocus`: `aViewWithAKeyViewIsATabStopAndOneWithoutIsNot`, `aViewThatHoldsTheFirstResponderIsAlwaysATabStop`, `tabIntoAHostedViewAsksForAForwardEntryAndShiftTabForABackwardOne`, `aWindowWithoutAFocusedHostedViewMakesNoFocusCall`.
- Direction not recorded by the traversal: `tabIntoAHostedViewAsksFor...`, `aViewThatTakesNoFocusIsSkippedInTheDirectionOfTravel`.
- A direct left moving focus on; forward and backward swapped: `aDirectLeftClearsFocusAndAStaleReportChangesNothing`, `aForwardLeftFocusesTheNextElementABackwardOneThePreviousAndBothWrap`.
- The post-frame resign removed: `focusMovingElsewhereResignsTheHostedView`, `focusStateReflectsTheHostedFocusAndAWriteEntersTheView`.
- The alert check removed from the reconcile, and from the pointer hit test: `aDrawnAlertResignsTheHostedViewAndTakesItsPointer` (each).
- A plain key sent to the shortcut stage; `onKeyPress` skipped: `aKeyEquivalentGoesToTheWindowsShortcutStageBeforeTheHostedView` (each).
- AppKit: the transient window state reported as `left`: `firstResponderObservationReportsEntryExitAndHandOverOnce` (after the test gained the field-editor hand-over arm; the first version was not red); the key views not re-pointed and the direction mapping swapped: `theKeyLoopDirectionIsSeenOnEntryAndReportedOnLeaving`; the container's `performKeyEquivalent` hook removed: `aKeyEquivalentIsOfferedToTheShortcutStageBeforeTheHostedResponder`; the bridge never installed: that test, `theFocusBridgeIsInstalledByTheFirstHostedViewOnly`, `theKeyLoopDirection...`, `firstResponderObservation...`, and the click test. Not mutated: the click test's AppKit ordering (the two steps are made by hand); the first-arm "installed eagerly" of `theFocusBridgeIs...` is covered by its nil assertion before hosting.

## Lint, inventory
`swiftlint lint --strict --baseline .swiftlint-baseline.json` prints nothing new; `closeout-inventory-check.sh` and `closeout-undocumented.sh` print nothing (no public declaration added: the seam, the registry and the test hooks are `package` or internal).

## Carried
Stage 5: accessibility (`NV-I`), the demo (`METALUI_NATIVE_VIEW_DEMO=1`), the remaining probe arms. The sheet's interplay (record 484) was checked at the merge-up and needed no code (below). Human checks `NVH16`..`NVH18`.

## Merge-up (master `53ee7089`, with stage 3)
`.sheet` (record 484) arrived on master after this stage was built. Three tests in `NativeViewFocusTests`, over a real `.sheet` with a text field and a `dismiss` button, a hosted view behind it. **No code changed: every arm held first time.**
- `aSheetResignsTheHostedViewAndKeysGoToTheSheet`: a hosted view that is first responder is resigned once when the sheet presents (the sheet seats focus in its first field, so the general "focus is elsewhere" rule applies and the sheet needs no `drawnAlert`-style check); the sheet's field is focused; typed text and a key the parent's `onKeyPress` would take go to the field; the key-equivalent stage claims nothing for the view; the platform is asked to focus no view.
- `aPressOnTheScrimOverAHostedViewIsMetalUIs`: `nativeHitTest` answers the view with no sheet and nothing over it with the sheet up (the scrim's hitbox is the topmost owner).
- `focusIsGivenBackToTheHostedViewAfterASheetCloses` (Escape and `dismiss`, with and without a field in the sheet): `Window.openSheets` stored the hosted element as `restoreTo`; it is focused again after the close and the platform is asked once to make its view first responder (a hosted element is represented as an ordinary focusable element whose `focusedElement` the post-frame reconcile follows, so no native-specific restore exists). With a field in the sheet something besides `reconcileSheets`' restore also returns focus (master's own text-field restore test does not redden without it), so the no-field arms carry the mutation.
Mutations, each reverted: the resign removed from `reconcileNativeFocus` (`aSheetResignsTheHostedViewAndKeysGoToTheSheet`, `focusIsGivenBackToTheHostedViewAfterASheetCloses` x2 of its arms, and the three older resign tests); the hit test ignoring hitboxes (`aPressOnTheScrimOverAHostedViewIsMetalUIs`); `reconcileSheets`' restore removed (`focusIsGivenBackToTheHostedViewAfterASheetCloses`, both no-field arms); `seatFocus` removed (`aSheetResignsTheHostedViewAndKeysGoToTheSheet`, and the restore test).
