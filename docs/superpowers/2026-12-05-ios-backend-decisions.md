# iOS and iPadOS backend — decisions

Rulings for the native UIKit backend (`MetalUIUIKit`), designed in
[`specs/2026-12-05-ios-ipados-design.md`](specs/2026-12-05-ios-ipados-design.md); the boundary
reversal is `PB-B` in [`2026-09-30-platform-boundary-decisions.md`](2026-09-30-platform-boundary-decisions.md).

Prefix **`UK-`**, lettered. **Next unused: `UK-B`.** (`UK-B`..`UK-I` are reserved for the stage 1 tasks
that follow; this line moves in the commit that appends a ruling; read the last `## UK-` heading.)

---

## UK-A — package shape, the iOS test host, and one scene

**Decision.**

1. `MetalUIUIKit` is a target and library product built on iOS only (empty elsewhere: its files are
   `#if canImport(UIKit)`); `MetalUIAppKit` builds on macOS only. `MetalUI` depends on exactly one of
   them, so `canImport(MetalUIAppKit)` and `canImport(MetalUIUIKit)` are never both true in one build.
   On iOS `App()` builds the Metal device and pipelines as the macOS `init()` does (`BackgroundPipelines`)
   and opens a `UIKitPlatform(renderer:)`. Root test targets that import `MetalUIAppKit` take it on macOS only.
2. The PTY (`CPseudoTerminal`, `PseudoTerminal`, `PseudoTerminalTypes`, the terminal demo session) is
   compiled out under `TARGET_OS_IPHONE` / `os(iOS)`; the emulator and the rest of `MetalUITerminal` stay.
3. `Examples/iOSDemo` is the iOS test host and demo app: every iOS-only test lives in its `iOSBackendTests`
   target and runs on a simulator through `scripts/ios-ci.sh` (CI job `ios`; `IOS_SIMULATOR` names the
   simulator, so parallel worktrees use their own). `build-app.sh simulator` assembles the `.app` by
   hand; no project generator. The root `MetalUI` scheme must build for the simulator and a device.
4. **One scene** (implemented by Task 3): stage 1 supports one `UIWindowScene`, and so one MetalUI
   window; `UIKitPlatform.run()` owns `UIApplicationMain` with scene lifecycle. iPad multiple windows are later.
5. Present times: the iPhoneOS SDK declares `MTLDrawable.addPresentedHandler` (iOS 10.3); the
   iPhoneSimulator SDK (27.2) header does not, so `UIKitLayerSurface` reports present times on device
   only and the simulator reports none.
6. A layout pass that changes the view's size or scale (rotation, Stage Manager, a fold) resizes the
   drawable, reports `onResize` once, and draws a frame synchronously, as AppKit does in a live resize.

## UK-I — platform services: clipboard, file dialogs, alerts

**Decision.**

1. **Clipboard** (`UIKitClipboard.swift`) is `UIPasteboard.general` with the AppKit backend's semantics: a
   write replaces everything, zero-byte `.now` representations are dropped, `false` with the pasteboard
   untouched when nothing remains. A `.later` representation is exported at write time (the pasteboard's
   `items` API takes no lazy provider). An item's identifiers are listed sorted (a dictionary has no order).
   The change handler fires once after an own write and on `UIPasteboard.changedNotification` when
   `changeCount` differs from the last seen. `setClipboardCommands` is a no-op until stage 2 (the Edit menu).
2. **File dialogs** (`UIKitFileDialog.swift`): `UIDocumentPickerViewController`. Open: `forOpeningContentTypes:`
   with `asCopy: false` (in place); `.folder` for a directory request (`PlatformFileDialog.canChooseDirectories`),
   `.item` for no type or `public.data`/`public.item`; `allowsMultipleSelection` and `directoryURL` as asked.
   Save: `forExporting:` a temporary empty file named `defaultFilename`, removed with the answer. The answer
   is `.fileDialogResult` with the picked URLs' **paths**, queued after the delegate returns; each URL has had
   `startAccessingSecurityScopedResource()` called and **it is left open** for the app (Task 10's `docs/ios.md`
   says so and tells apps to keep a bookmark). UIKit has no confirming-button title: `prompt` is not shown;
   `message` is the picker's title when `title` is `nil`.
3. **Alerts** (`UIKitAlert.swift`): `UIAlertController`, buttons added in the seam's order, `isCancel` →
   `.cancel` (the first only; UIKit allows one), `isDestructive` → `.destructive`, `isDefault` → preferred
   action. The pressed button's index is queued as `.alertResult` after the handler returns, so the core runs
   the action before `isPresented` flips (`SV-AS`). `makeAlertController(for:style:)` builds `.actionSheet`
   anchored by a popover at the window centre, but the seam carries no style, so `presentAlert` uses `.alert`
   for every request; a confirmation dialog's sheet needs a `PlatformAlert` field (later).
4. One presentation at a time, as AppKit's one sheet: `presentFileDialog`/`presentAlert` answer `false` while
   one is shown or the view is in no window. The presenter is `hostView.window?.rootViewController`, else the
   host view's responder-chain controller. `dismissPresentation(token:)` dismisses the controller and
   suppresses its answer. The services' state is one stored property on `UIKitWindow` (`services`).
