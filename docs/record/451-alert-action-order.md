# 451: an alert button's action runs before `isPresented = false` (`SV-AS`; class A, no divergence)

Branch `fix/alert-action-order`, base master `3480c3e4`. No public API, no divergence (243 live, next label 251 unchanged). Ruling `SV-AS` (amends `SV-I` item 4); next `SV-AT`.

**Report (Alloy).** A confirmed alert seemed to clear `isPresented` before the pressed button's action ran, swallowing an action that checks the presented state.

**Measured.** `docs/probes/swiftui-alert-action-order.swift` (arm `A8b`, output in its header): for `.alert` and `.confirmationDialog`, on either button, SwiftUI runs the action first (binding reads true, the setter's object still set) and calls the setter with `false` after it. `SV-I` item 4's citation, arm `A8`, printed the log and `isPresented` only after the click, so the old order was never measured.

**Alloy's sites.** `LauncherView.swift`: the Quit prompt's setter calls `answerQuitPrompt(false)` on `false`, and "Quit" calls `answerQuitPrompt(true)`, which starts with `guard quitPrompt != nil`; the untitled prompt's setter calls `untitledPrompt?.answer(.cancel)` and "Save\u{2026}" calls `untitledPrompt?.answer(.save)`. Under MetalUI's old order the setter ran first, cleared the prompt (cancel), and the action found `nil`: Quit and Save did nothing, the prompt just cancelled. A real bug. In SwiftUI the action runs first and the setter's later `answer(false/.cancel)` is a guarded no-op. "Don't Save" and the Cancel buttons were unaffected (the same answer either way). The folder-error alert's `message = nil` setter is idempotent.

**Change.** `Window.handleAlertResult` (`Presentations.swift`) swaps two lines; it is the single funnel for the native `.alertResult`, `chooseAlertButton` (pointer, Return, Escape, Space) and the accessibility press. A synthesized button and a dismissal still run no action; `isPresented = false` while shown still dismisses with no action. File-dialog completion (`isPresented = false; complete(outcome)`) is left: the panels are out of process and cannot be completed headlessly, so its order is unmeasured.

**Tests.** `AlertActionOrderTests` (4 functions, 5 cases): native result for both spellings and both buttons (action sees `getter=true payload=prompt`, then `set(false)`); drawn alert through `chooseAlertButton`, Return, Escape and dismissal, both spellings; a synthesized Cancel and an external dismissal run no action; an idle frame's element requests equal before and after an alert is answered. Seven existing assertions in `AlertTests`, `AlertPanelTests` and `MigratedHarnessTests` that pinned the old log order now read action then `isPresented=false`. Mutation: the two lines swapped back reddens the first two tests (and the moved assertions).

**Cost.** None: the answer path only; no frame work changes.
