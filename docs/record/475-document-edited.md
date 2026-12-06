# 475 — `.documentEdited(_:)`, `navigationDocument(_: URL?)` and live title/document (`AS-V`)

Branch `feat/document-edited-modifier`, on master `b70544ee`. Class `M`; no divergence (label 261 unused). Consumer: Plexus, a
document app whose hand-written `withObservationTracking` loop set `window.title`, `isDocumentEdited` and `representedURL`.

## Probe

`docs/probes/swiftui-document-edited.sh` (the macOS SDK's SwiftUI interface, two identical runs): no edited-marker
declaration anywhere (SwiftUI marks only a `DocumentGroup`'s documents); `navigationDocument` has five `Transferable`
overloads and one non-optional `URL`, none optional. So both additions are MetalUI-only.

## What changed

- `.documentEdited(_ edited: Bool)`: a transparent `EnvironmentWrite.documentEdited`, reported post-order, first wins
  (`Frame.collectedDocumentEdited`, a build-only field), journalled like the other window preferences.
- `Window.isDocumentEdited` reads the effective state (tree, else the property), so an `onCloseRequest` handler sees the
  modifier; `reconcileDocumentEdited()` compares with `sentDocumentEdited` and calls the platform on change only (the setter
  and every build adopt). SDL already records `setDocumentEdited`; nothing to add.
- `navigationDocument(_ url: URL?)` (disfavoured overload): `nil` is a report that clears and beats `Window.representedURL`
  (`Frame.collectedNavigationDocument` is `URL??`). Conditional application was rejected: it changes structural identity.
- Item 3 (title and document follow observed values) needed no code; `titleAndDocumentFollowObservedValuesLive` pins it.

## Tests (`DocumentEditedTests`, 9)

The dot follows an observed flag; no platform call when unchanged; nearest writer wins; the modifier beats the property and
removal restores it; the close ask sees the modifier; nil clears (and a non-file URL is ignored); a nil is a report like a
URL; title and document live; cost (`aWindowWithNoWindowPreferencesCostsWhatItDid`: 3 element requests and at most 372
allocations, the same numbers measured on master with the same test).

## Mutations

Each reverted after its run; the tests that went red:

- M1 no `reconcileDocumentEdited()` in `adoptShellPreferences`: the dot, no-call, nearest-writer and beats-property tests.
- M2 the getter reads the property only: the dot, beats-property and close-ask tests.
- M3 send without the comparison: the dot, no-call and beats-property tests.
- M4 a nil document shows the property: both nil tests.
- M5 the last edited report wins: the nearest-writer test.
- M6 the title taken from the first build only: the live title/document test.

The cost test is a pin at master's measured numbers (identical on both), not a mutation target.

M1-M3 and M6 ran against the first form of the report storage (`URL??` and `Bool?`); M4 and M5 were re-run on the packed `collectedDocumentFlags` form and redden the same tests (M4: both nil tests; M5: the nearest-writer test). The first form grew `Frame` by 8 bytes
(`theRedoneWorkFieldsAddNothingToAnIdleFrame` 19,378 to 19,386, a pin that must not move), so the two reports are one `UInt8`
(`collectedDocumentFlags`) declared in `snapsEveryChange`'s padding: 19,378 again. Full run: 7839 tests in 84 suites, green.
