# 502 — `App.terminatesAfterLastWindowClosed` (`feat/app-stays-open-without-windows`)

Date 2026-12-11, master `20268605`. Ruling `AS-X` (amends `AS-C` item 5), class M, no divergence. Probe `docs/probes/appkit-terminate-after-last-window.swift`.

## Request
Bismuth serves its model to other apps over a local API. While serving, closing its main window must leave the app running with its Dock icon, and a Dock click (`App.onReopen`, `AS-W`) must open a fresh window. `App.windowDidClose` ended every app on the last close; Bismuth hid its window with `orderOut`.

## Design
- `App.terminatesAfterLastWindowClosed: Bool`, default `true`. `windowDidClose` calls `platform.terminate()` for the last window only when it is `true` (and no termination is being decided or approved, as before).
- `Platform.keepsRunningWithoutWindows` (get/set, default reads `false`, stores nothing) set by the `App` setter on every assignment. `HeadlessPlatform` stores it; `SDLPlatform.run` loops `while running && (keepsRunningWithoutWindows || !windows.isEmpty)`. AppKit ignores it.
- No AppKit delegate change: the delegate does not implement `applicationShouldTerminateAfterLastWindowClosed`, which the probe measured equal to answering `false`.
- `App.openWindow`'s "Closing" doc names the flag.

## Probe findings (macOS 27.2, two identical runs of every arm, screen locked; full output in the probe header)
- Delegate answering `false` and delegate without the method: after the only window closes the app keeps running (`windows=0`); `open -a` of the running app calls `applicationShouldHandleReopen` with `hasVisibleWindows=false`; a window made in that handler shows (`visibleWindows=1`).
- Delegate answering `true`: asked at the close, then `applicationWillTerminate`.
- SwiftUI `WindowGroup` app with the default: stays running after the last close, reopen flag `false` and a new window opens. No `docs/divergences.md` row concerns the last close, and none is added (`AS-X` item 2).

## Tests (7 functions in `TerminatesAfterLastWindowClosedTests` and `SDLAppShellTests` +1, `AppKitAppShellTests` +1)
Default `true` still ends the app on the last close (existing `theLastWindowsCloseEndsTheAppWithoutAsking` and `closingOneOfTwoWindowsDoesNotTerminate` hold); `false` calls no `platform.terminate()` and a window opened from `onReopen` works and closes without ending; closing one of several unchanged in both settings; `terminate()` ends a windowless and an open app with the flag `false`, and `onTerminateRequest` (`.cancel` then `.now`) works windowless; the closed `Window` is released on the next main-queue turn and the platform window presents no more frames; the real AppKit delegate does not implement the after-last-window method; SDL: a windowless loop dispatches a pushed quit only with the flag set.
No frame path is touched (one `Bool` read in a window's close), so no steady-frame cost test is owed (record 500's precedent). Performance of a windowless app: no display link, no timer; SDL's loop waits in `mui_wait_event` with its existing idle timeout (at most 250 ms, which also drains cross-thread main-queue work), as an SDL app with an idle window does.

## Mutations (each reddened the named tests)
- Drop the flag test in `windowDidClose`: `falseKeepsTheAppRunningAfterTheLastClose`, `terminateStillEndsAWindowlessAppAndAnOpenOne`, `onTerminateRequestWorksWithNoWindowOpen`.
- End on every close when the flag is `false`: `closingOneOfSeveralIsUnchangedInBothSettings` and the same three.
- Default the flag to `false`: `theDefaultStillEndsTheAppOnTheLastClose` (and nothing else: the default arm alone).
- Drop the forward to the platform in the setter: `falseKeepsTheAppRunningAfterTheLastClose` (the platform never hears the value).
- Keep retired windows when `false`: `aWindowlessAppReleasesTheClosedWindowAndDrawsNothing` (the closed `Window` stays alive).
- SDL loop without `keepsRunningWithoutWindows ||`: `sdlAWindowlessLoopWaitsForEventsWhenToldTo` (SDL package).
- AppKit delegate implementing the method answering `true`: `appKitDelegateLeavesTheLastWindowsEndToTheApp`.

Human check `ASX` (a real app: close the last window, Dock icon stays, Dock click reopens).
