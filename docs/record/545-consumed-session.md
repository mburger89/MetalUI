# 545 — A descendant's re-arm consumed the enclosing occurrence's observation

2026-12-28, branch `fix/retained-focus-state-read`. Ruling `RK-AX` (retained build skip decisions), class M; no probe, no divergence, no
public API.

## The bug

Bismuth: a retained row drew an old frame after a write it had read. The shape: an `.equatable()` row > a plain component reading an
`@Observable` > an `.equatable()` child owning a `@FocusState`. After a frame in which only the child's state changed, the next write
re-ran neither the plain reader nor the row. `METALUI_RETAINED_GRAFT=0` or `METALUI_RETAINED_PREPAINT=0` drew correctly; verify mode
trapped.

## Cause

Nested `withObservationTracking` merges the inner read list into the outer one, the inner session's `_ = token.tick` included, so an
enclosing occurrence observes its descendants' session tokens. A descendant that re-arms (its state changed) writes its token, which
fires the enclosing occurrence's still-armed session when that window is closed (a complete, clean record). A session fires once.
`RetainedHandle.fire` saw `live && retired` (`RK-AQ`), flagged the entry and asked for no frame; the same frame's paint cleared the
flag, and `DM-L` recorded `coverageBuild = true`, relying on the dead session. Nothing watched what the build had read from then on.

## What changed

- `MemoFlags` keeps a bit per consumed session (`consume`/`rearm`); `observedChange` answers true while any is set, past
  `clearObservedChange`; `RetainedSession.run` clears its bit; `RetainedHandle.fire` sets it on `live && retired`. Build, prepaint and
  paint sessions alike.
- The verify comparison (`RetainedRecord.differences`) knows a fallback record (`FS-Z`, the new `RetainedRecord.fallback`): against a
  canonical one it compares the final stream's primitives and what follows, not the ops, clip list, counts or ranges. Verify mode only.

## The second item: `innerClips nil vs …` under verify

A record made while a nested occurrence replayed its paint inside a seen-through crossing scope is a fallback record; the verify run
paints the nested one afresh and makes the canonical form. A verify-mode false alarm: a fallback record sets `innerScopes`, so no move
takes it, and it replays only at its own key.

## Tests

- `RetainedConsumedSessionTests`: `aDescendantThatReArmsDoesNotConsumeTheEnclosingOccurrencesObservation` (red before), and
  `aDescendantThatNeverReArmsCostsWhatItDid` (8 rows, requests/allocations, against master measured here: idle 1/2165, write 4/4319,
  settle 1/2161 identical; the first frame after a child's click 1/2200 to 4/2349; later frames equal or 2 to 6 allocations lower).
- `RetainedFallbackClipVerifyTests`: the four child kinds verify (trapped before), and a fallback record that really differs still traps.

## Mutations

Each reddened the named tests: `consume` not called; `observedChange` not reading the consumed bits (both: the stale-draw test and the cost
test); `rearm` not clearing (the cost test); the comparison never mixed (the verify test and the trap's message); the mixed comparison
skipping the final stream (the trap test).

## Cost

A consumed occurrence is built once more; its retained descendants still graft. `aStateWriteBelowAGraftedOccurrenceRebuildsIt`'s frame
after the click goes from 3 element requests to 23 (prepaints and paints 4/4 both, content evaluations 0 both, 2 grafts for 1); every
other frame is unchanged. That test's pin moved by user decision 2026-12-29 (2 grafts and 23 requests): the
enclosing session was consumed by the descendant's re-arm, the card's one rebuild registers its own reads again, both nested
occurrences graft inside it, and the old 1 was the bug. Verify mode over the retained, translation, scoped-redo and DM-L suites: no trap, count pins only.

## CI fix: the allocation pins became a same-process control

CI's macOS `build` job failed only `aDescendantThatNeverReArmsCostsWhatItDid`: element requests all matched, but its allocation pins were
this Mac's and CI's macOS reads about 57 to 222 higher (idle 2222 against 2165, write 4541 against 4319). No number is pinned now. The test
measures a second window in the same process with `Window.testingConsumesFiredSessions` off (a new `package` hook: a consumed session's bit
is 0, so the window runs master's code) and requires the idle, write, settle, stream and later click frames to allocate no more than that
control. The first click frame (the rebuild) has only its element requests pinned (4, against the control's 1): its extra allocations
differ by macOS build (149 here, 202 on CI's). The control's click frame is pinned at master's 1, which shows the hook turns the change off.
