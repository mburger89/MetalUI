# 511 — `CodeBuffer.prepare`: build a buffer's text off the main actor (`feat/code-buffer-prepare`)

Date 2026-12-18, master `6f208591`. Ruling `CV-CD` (next `CV-CE`), class M, no divergence (label 263 unused), no probe (MetalUI-only API).

## Request (Bismuth)
`CodeBuffer` is `@MainActor`; `init(utf8:)` and `init(_:)` build the rope in O(n) on main, so opening a 10 MB file stalls it. Wanted: build the contents off the main actor as a `Sendable` value and adopt it on main in O(1).

## Design
See `CV-CD`. `CodeBuffer.prepare(utf8:)` and `prepare(_:)` (`nonisolated static`) return `CodeBufferContents`; `CodeBuffer(prepared:)` is the designated initialiser; `init(_:)` and `init(utf8:)` became convenience initialisers over `prepare`. `Rope` is `Sendable` by the copy-on-write rule (`Node` is `@unchecked Sendable`, never mutated once shared; mutation goes through `Rope.unique`), the same value `CodeSnapshot` already hands to other threads. `MetalUICodeBufferTests` now depends on `MetalUITestSupport` for `countAllocations` (its use is under `#if canImport(Darwin)`).

## Tests
`PreparedContentsTests`, 7 functions (11 cases): the 10 MB, invalid-UTF-8, CRLF, LF-after-text and empty inputs prepared in a `Task.detached` equal the same bytes built on main and an independent expectation (text, count, lines, line ending, flag); the flags; the `String` form; `prepare` compiles and runs in a detached task with no hop to the main actor and off the main thread; one contents value seeding two buffers whose edits do not meet; an edit-and-undo round trip on an adopted buffer equal to a built one; adoption allocates the same for 1 KB and 10 MB in one process (`countAllocations`, under 50).

## Mutations (each reverted)
- `init(prepared:)` rebuilds the rope from the contents' bytes: `adoptingDoesNotScaleWithTheSize` red (both expectations).
- `prepare(utf8:)` reports `hadInvalidUTF8: false`: `theFlagsAreTheFilesOwn` red (2 issues).
- `prepare(utf8:)` reports `.lf` always: `aBufferPreparedInADetachedTaskEqualsOneBuiltOnMain` red for the CRLF input (the first version compared only with `init(utf8:)`, which shares the path, and stayed green; the test now computes the expected ending from the bytes).

## Cost
No frame path touched. `init(utf8:)` and `init(_:)` do the same work as before (the same functions, one call deeper).
