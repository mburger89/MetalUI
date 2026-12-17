# 500 — `App.activationPolicy` and `App.onReopen` (`feat/app-activation-policy`)

Date 2026-12-09, master `973ecce1`. Ruling `AS-W`, class M, no divergence. Probe `docs/probes/appkit-activation-policy-reopen.swift`.

## Request
Bismuth ships a `bismuth` CLI over SSH that starts the app `--headless` (no window, no Dock icon, no focus taken); a later Dock click, Finder open or `open -a` should show its window and make it regular. `AppKitPlatform.run()` hard-coded `.regular` plus `activate(ignoringOtherApps:)` and nothing heard a reopen.

## Design
- `AppActivationPolicy` (`.regular`, `.accessory`, `.prohibited`) in `MetalUIPlatform`; `App.activationPolicy` (default `.regular`) forwarded to `Platform.setActivationPolicy(_:)`; `App.onReopen` fed by `Platform.onReopen`. Both platform requirements have default implementations (nothing; handler dropped) so other conformers compile, SDL stores the policy in `App` and ignores it, never reopens.
- `AppKitPlatform.run()` = `prepareToRun()` + `NSApplication.run()`. `prepareToRun()` installs the delegate, applies the stored policy, re-assigns the icon and activates for `.regular` only. `policyApplier` and `launchActivator` are injectable seams, so tests drive the launch without entering `run()` or touching the test process's policy (`AI-K`). A policy set after launch applies at once.
- `AppKitApplicationDelegate.applicationShouldHandleReopen` calls `onReopen(flag)` and answers `true`.
- `HeadlessPlatform` records `activationPolicies` and has `simulateReopen(hasVisibleWindows:)`.

## Probe findings (macOS 27.2, two identical runs, full text in the probe header)
- Menu bar after `.accessory` to `.regular`: with no user event neither the switch, `activate(ignoringOtherApps:)` nor `activate()` makes the app active (isActive false, menu bar owner and frontmost stay the user's app). Through `open -a` of the running app LaunchServices has already set policy 0 and activated it when the handler is entered (menu bar owner the probe). Through `osascript reopen` (no activation) our switch gives policy 0 and nothing more. So no activate is added on a switch; the Dock icon follows the switch, the menu bar the next user activation.
- Reopen return value: no window or ordered-out window, flag false, `true` and `false` identical (nothing happens for a non-document app). Minimised window: flag true, `true` deminiaturizes, `false` leaves it. The delegate answers `true`, AppKit's default with the method absent.
- SwiftUI `WindowGroup` with the default `true` and its window closed: flag false and a new window opens (the scene declares one). MetalUI's `App` declares none, hence the hook (`AS-W` item 6).
- Zero windows: AppKit `run()` keeps running (termination is requested only from a window's close, `AS-C` item 5, `AppShell.swift` `windowDidClose`); unchanged. **SDL's loop exits with no window** (`while running && !windows.isEmpty`), carried.

## Tests (9 cases in 8 functions: `ActivationPolicyTests` 4, `AppKitAppShellTests` +4)
Default policy `.regular` and nothing sent; each assignment reaches the platform in order; reopen reaches `onReopen` with the flag, none without; a default-only conformer stores nothing; a default launch applies `.regular` and activates once; a non-regular launch (two arguments) applies its policy and does not activate; a runtime change applies at once, stored before launch, never activating; the delegate hands the flag over and answers `true`.
No frame path is touched (a stored enum, one delegate method), so no steady-frame cost test is owed.

## Mutations (each reddened the named tests)
- Activate regardless of policy: `aNonRegularLaunch...` (both arguments).
- Apply before launch (drop `hasLaunched`): `aRuntimePolicyChangeAppliesAtOnceWithoutActivating`.
- Delegate answers `false`: `appKitReopenReachesOnReopenAndAnswersTrue`.
- Drop the forward in `App.activationPolicy`: `aPolicyAssignmentReachesThePlatformAtOnce`.
- Never install the platform's `onReopen`: `aReopenCallsOnReopenWithTheFlag`.
- Default `onReopen` returns a closure: `aPlatformWithTheDefaultsStoresAndIgnores`.
- Never activate at launch: `aDefaultLaunchAppliesRegularAndActivates`; default stored `.accessory`: `theDefaultPolicyIsRegularAndNothingIsSentUntilAssigned` (and the default launch test).

Human check `ASW` (Dock icon and menu bar appearing in a real headless start).
