# 534 — `.help(_:)` no longer stops a moved retained row from replaying (`RK-AW`)

Branch `perf/help-retained`, on master `ffde1707`. Bismuth's top priority: every frame of a streaming reply.

**Report.** Any element with `.help`, `.help("")` included, made the enclosing `.equatable()` component be requested again every frame; `.accessibilityHint` did not (it registers no hitbox).

**Cause.** `.help` puts a `ContextualAttachment` on the element, which registers a non-opaque contextual hitbox (`Frame.registerHandlers`). `Frame.movedHitbox` (`RetainedTranslation.swift`) refused any hitbox with `contextual != nil` as `hitboxHandlers`, so an occurrence that had moved by layout or scroll could not replay: it was redone, then quarantined. A row that did not move was never affected.

**Fix.** Refuse only when `contextual?.menu != nil` (`RK-AW`). No API or behaviour change.

**Numbers** (`HelpRetainedTests`, a lazy transcript anchored at its end, six rows each with a plain icon `Button`, the seventh growing every frame; debug, `SWIFT_DETERMINISTIC_HASHING=1`):

| Streamed frame | element requests | allocations |
|---|---|---|
| no help (master and here) | 5 | 4106 |
| `.help` on each button, master | 41 | 4915 |
| `.help` on each button, here | 5 | 4143 |

Bismuth's own rows are larger (27 requests without help, 171 with, on their count). An app with no `.help` or `.contextMenu` is untouched: the changed condition is read only for a hitbox of a moved ledger, and the plain rows' numbers are master's exactly.

**Tests.** `HelpRetainedTests` (Tests/MetalUITestingTests): requests (rows alone and inside a retained transcript, `.help` and `.help("")`, a quiet frame), allocations, a wheel scroll, the tooltip over a moved row (text, placement, streaming under it, hidden by a press), a resting pointer as rows move under it, a help provider's local point, a context-menu row still refused with its menu working, and the regions against a fresh window. No full local run (CI's is the full one).

**Mutations.** Each in `RetainedTranslation.swift`, `HelpRetainedTests` run, then restored:

- **M1** the old refusal (`contextual != nil`): `helpOnARetainedRowsButtonCostsNoElementRequest` (both arms), `aScrolledRowWithHelpReplaysAndShowsItsTooltip`, `helpOnARetainedRowsButtonCostsFewAllocations`, `theTooltipShowsOverAMovedRowAndHidesAsBefore`, `aHelpProviderIsAskedInTheMovedRegionsSpace`.
- **M3** `Hitbox.moved` leaves `origin`: `aHelpProviderIsAskedInTheMovedRegionsSpace`.
- **M4** both menu refusals removed (the hitbox's and `movedPrepaintLedger`'s `contextMenus`): `aRowWithAContextMenuIsStillRefusedAndItsMenuWorks`. The hitbox's `menu != nil` clause alone is a second guard behind `contextMenus` (a menu that registers a hitbox also registers a record), so removing only it reddens nothing.
- **M5** `Hitbox.moved` drops the contextual attachment: the request, scroll, tooltip, provider and fresh-window tests.

**Verify mode.** `METALUI_VERIFY_RETAINED=1`, filtered to the retained, translation, graft, hover, redo, replay, tooltip, help, clipped and fence tests (771 tests): no trap. The ten issues are count pins that verify mode cannot hold (it builds twice): the four `Table…BesideARedrawingSiblingReplays`, `aResizedTableBesideARedrawingSiblingReplays`, `equatableCellsReplayTranslatedOnAScrollStep` and `theRedoneWorkFieldsAddNothingToAnIdleFrame` (which also reads lower than its pin, 215 against 222, outside verify mode on this Mac, record 520's list).

**Found, not fixed.** A row with `.contextMenu` still cannot move (`contextMenus`): see `RK-AW` carried.
