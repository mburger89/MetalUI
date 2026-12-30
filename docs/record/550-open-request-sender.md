# 550 — An open request says which application asked for it

Branch `feat/open-request-sender`. Ruling `AS-Z` (`docs/superpowers/2026-10-08-app-shell-decisions.md`), class M.

## The need

Alloy opens a file another application asks it to open as untrusted until the user clicks Trust. MetalUI's
`onOpenURL` gave URLs only, so Alloy could not tell a Finder open from one a mail or chat app asked for.

## What was built

- `OpenSender` (`MetalUIPlatform`) and `OpenRequest` (`MetalUI`); `.onOpenRequest(perform:)`, `App.onOpenRequest`,
  `App.open(_ request:)`; `Platform.openSender`, defaulted `nil`.
- `AppKitApplicationDelegate` reads the event's `keySenderPIDAttr` inside `application(_:open:)`, the only place
  `currentAppleEvent` is set, and keeps the sender with a batch parked before the app's handler exists.
- `.onOpenRequest` shares `.onOpenURL`'s window preference, so there is no new per-frame work.

## The probe

`docs/probes/appkit-open-event-sender.swift`, two runs; its header holds the table. An application that asks
through `NSWorkspace` is named, cold and warm. `/usr/bin/open` (Terminal, or an app running it) names nobody. A
sender that has quit is often unresolved. A Finder double-click, a Dock drop, Spotlight, Open Recent and Mail were
**not measured** (no test may click in another application): `docs/verification/human-checks.md`, group `OSN`.

The sender is what macOS reports about a process. It is a hint for a trust decision, not proof: an application can
declare any bundle identifier, and no code signature is checked.

## Tests

Eight new: `OpenRequestTests` 3, `AppKitOpenSenderTests` 3, `OpenRequestHeadlessTests` 1, `OpenRequestCostTests` 1.
Red first with the delivery, the sender read and the headless pass stubbed out. `keySenderPIDAttr` cannot be set on
an event a test builds, so `senderPID(reading:)` takes the attribute lookup.

Twelve mutations, each reddening a named test:

| Mutation | Reddened |
|---|---|
| The sender read at hand-over, not at delivery | the delegate test |
| The self mark dropped | `aSenderIsNamedOnlyForARunningApplication` |
| `keyAddressAttr` for the sender PID | `theSenderPIDIsReadFromTheEventsSenderPIDAttribute` |
| The headless platform never clears the sender | the headless test |
| Request handlers run without their owner's dispatch | `anOnOpenRequestWritesItsOwnOccurrencesState` |
| Request handlers in post-order | `anOpenRequestRunsOncePerBatch…` |
| Only a request handler makes a window a target | the `OpenURLTests` routing tests, `anOpenRequestIsRoutedAsAnOpenURLIs` |
| An empty request delivered | `anOpenRequestIsRoutedAsAnOpenURLIs` |
| The platform's sender not passed on | `anOpenRequestRunsOncePerBatch…` |
| The delegate does not clear the sender | the delegate test |
| `App.onOpenRequest` not called | `anOpenRequestIsRoutedAsAnOpenURLIs` |
| The URLs delivered before the request | `anOpenRequestRunsOncePerBatch…`, the routing test |

## Cost

A page of 30 `Text` rows, idle redraw, least of three fresh windows, `SWIFT_DETERMINISTIC_HASHING=1`: 61 element
requests plain, with `.onOpenURL` and with `.onOpenRequest`, as on master's sources. Allocations 6,454 plain and
6,490 with `.onOpenURL`, both as on master; `.onOpenRequest` 6,490. No pin or ceiling moved.
