# 447: the sweep of writing accessors that only read (`RK-AU`; class M, no divergence)

Branch `perf/read-only-state-sweep`, base master `c6e7a980` (#462, record 445, is in it). No public API, no divergence (243 live, next label 251). Ruling `RK-AU`; next `RK-AV`.

**Question.** Record 445 found `Window.editState` reading through `withState`, which stores the entry back with a new version. Which other `withState` calls in `Sources/` (52 call sites, all targets) only read or store what is already there, run per frame or per input event, and touch an entry a retained record reads?

**Sweep.** Every `withState(` call examined. One fired:

- `Window.setEditState` (the key, drag, press, text-input, composition and focus-move paths): it stored the field's `TextEditState` with a plain `withState` even when the value was equal to what was there. A pointer drag that stays on its boundary stores the same state on every drag event, so each one gave the field a new version and refused the occurrence reading it by `versions`. It compares against `StateTable.stored` and stores nothing when equal. A changed state is written as before.

**Left alone** (one line each):

- `TextField` 470 and 527, `TextEditor` 295, `TableBody` 421, `TableSelection` 56, `List` 740 and 990, `LazyGrid` 311, `LazyCore` 240, `ScrollChrome` 274, `CodeView` 309: already `withState(unchanged:)` (`RW-B`, `RW-I`, `RW-J`), a compared write that is a read when nothing changed.
- `TextField` 494, `TextEditor` 311: written only `if` the value differs (the scroll or caret reveal), converging in one frame.
- `Frame` 1909 (`writeFocusRetention`, `{ _ in }`) and `Frame` 2742, 5168 (`$ax` retention `$0 = resolved`): per frame, but deliberate framework writes under `allowedStateWrites` so write counts match a fresh frame and a ledger replays them (`RK-AQ`, `EL-G`); no record reads these slots (`ownsItsChannel`). Not a read.
- `AnimatedStyle` 375, 519, `AnimatedColor` 599, 607: the animation baseline, rewritten by design (`RK-F`).
- `Frame` 423, 436, `Window` 3019, 2936, 2947, `ListContent` 273, `List` 1197, `TableSelection` 104, `TableBody` 499, 507, `CodeView` 346, 353, `CodeEditSession` 111, `CodeTextHover` 90, `FocusState` 132, `Window` 640 and 4003: bodies that mutate (a one-shot flag, an offset, a lead, a hover); `CodeView` 346 is guarded by a `readState` compare. `Window` 640 runs once per focus loss.
- `TestingHooks` 183: a test hook, not in an app's frame.
- `Window.editState`'s creation of an absent entry stays a `withState` (a creation).

**Numbers** (fixture `FocusedComposerVersionsTests`, focused composer): five drag events on one boundary after a press and a first drag moved the field's version 204 to 209 on master and not at all here.

**Not found.** An arrow key at the start of an empty field does change the state (`revealsCaret`, then the prepaint's compared write clears it): a real change, so it still writes.

**Tests** (`FocusedComposerVersionsTests` 4, `aDragThatStaysOnItsBoundaryGivesTheEditStateNoNewVersion`). Reverting `setEditState` to the plain write reddens it (204 to 209). That a changed state still repaints is test 3 of record 445 (typing, backspace; the retention-off window equal at each step).
