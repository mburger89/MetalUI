# 509 — a frame's allocations no longer follow where two lazy-stack keys land in a `Set` (`fix/markdown-image-cost-flake`)

Date 2026-12-19, master `8a2a27ef` (merged up onto record 507). No ruling, class M, no divergence, no probe. Source change: smaller allocation counts only.

## Symptom
`aMarkdownViewWithNoImageProviderCostsWhatItDid` (record 503) failed on CI's macOS runner (`build` job, `SWIFT_DETERMINISTIC_HASHING=1`, Swift 6.4.0) a different line each run, always over its absolute pin by exactly 2: master `8a2a27ef` rules idle 27,704 and token 37,173 (pins 27,702 and 37,171), #527 plain idle 24,093 (24,091), #525 with images idle 27,408 (27,406), #528 (after a min-of-three) with images and rules idle. Locally every run was exact. A diagnostic commit printing every sample showed CI's counts moving by 2 between samples of one process (rules idle 27,702, 27,702, 27,700) and between processes.

## Cause
Found by locally recording the allocation call stacks of every sample (a temporary `backtrace` hook in `AllocationCounter`, not committed) under random hashing, where this test jitters by 2 locally too (idle 24,089 to 24,093 over 28 processes), and diffing a low sample's stacks against a high one's. One stack differs: two allocations of 64 bytes under `swift_allocBox`, `_AnyHashableBox._canonicalBox`, `AnyHashable.==`, `Set.insert`, `LazyStackEngine.requestLayout`.

`requestLayout` dedupes the realised window with a `Set<AnyHashable>` of `table.key(unit)`, which is `AnyHashable(LazyUnitKey(segment:id:))`. `LazyUnitKey` is wider than an existential's inline buffer, so `AnyHashable.==` on it boxes both sides (two allocations) every time the set compares two keys. A set compares two keys when they fall in the same bucket, and the stdlib seeds each table with its own address, so which keys collide follows where the set's storage landed: the same code allocated two more or two fewer on a sample. Under `SWIFT_DETERMINISTIC_HASHING=1` the global seed is fixed but the per-table address seed is not, which is why a machine whose heap lays out the same way every run (this one) reads exact counts and CI's does not. Every lazy stack and grid frame paid this, a window of two keys here and of many in an app.

## Fix
`LazyUnitTable.unitKey(_:)` answers the `LazyUnitKey` unboxed; `key(_:)` boxes it as before (every other consumer unchanged). `LazyStackEngine` (two inserts) and `LazyGridEngine` keep `seen` as a `Set<LazyUnitKey>`, whose `==` compares the segment and the id (an `Int` or a `String`, inline) and allocates nothing. Same equality, same dedupe, same order. A frame of this test costs nine allocations fewer, idle and token, in every configuration (24,091 to 24,082, 27,406 to 27,397, 27,702 to 27,693 idle; 32,468 to 32,411 plain token with the first-window effect below removed by the least of three, 36,558 to 36,549, 37,171 to 37,162), and the same on every run: 36 samples over 12 processes each with random hashing and under `SWIFT_DETERMINISTIC_HASHING=1` read identical counts.

The test's pins move down to those counts (nothing rises) and stay absolute; `leastCost` stays (least of three fresh windows, requests equal on all) for a different reason now: the first window of a process pays a one-off 47 allocations on a streamed token (32,458 then 32,411), which is not state any test can reset.

## Verification
Mutations: an eighth `switch` arm in `MarkdownBlockView` and a stored field beside `hooks` on `MarkdownView` each redden the test as in record 503; `seen` as a `Set<AnyHashable>` again reddens it (idle +9, and the jitter returns under random hashing).
