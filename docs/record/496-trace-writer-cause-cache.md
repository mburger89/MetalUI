# 496 — the retained trace's fire cause is cached (`perf/trace-writer-cause`)

Date 2026-12-08, master `53ee7089`. Ruling `RK-AV`, class M (a diagnostic), no divergence, no SwiftUI probe (no counterpart).

## Bug
Bismuth (release build, a streamed reply with a 3.5 kB Swift fence): with `METALUI_TRACE_RETAINED=1`, 26 to 35 frames a run took 43 to 82 ms, each `dirty=observation`, `builds=1`, their work counters equal to a fast ~4 ms frame. An 8 s main-thread sample put 620 of ~1,130 build-phase samples in `RetainedTrace.writerCause()`, mostly dyld `findClosestDefinedSymbol`. Trace off: no frame over 16.67 ms, median 2.8 ms. `writerCause()` called `Thread.callStackSymbols` (symbolicates and then demangles every frame) on every observation fire.

## Fix
`writerCause()` captures `Thread.callStackReturnAddresses` and looks the `[UInt]` up in a lock-guarded cache (`NSLock`; fires may come from any thread). A miss runs the old symbolication and the unchanged pure rule `writerCause(from:)`, then stores the string. 256 stacks at most (`causeCacheBound`); a store at the bound clears the cache whole. Output is identical: the same stack gives the same frames. Both callers (`ContentMemo`, `RetainedSubtree`) already sit behind `RetainedTrace.active`, so the trace off costs what it did. Package counters: `symbolications` (misses), `causeCacheCount`, `resetCauseCache()`.

Not done: symbolicating only the frames the rule needs (the rule's machinery run and writer frame are found by scanning, so a prefix cannot be known in advance; once per distinct stack is the cost). A site reached through many different outer stacks symbolicates once per distinct stack.

## Tests (`RetainedTraceCauseCacheTests`, 5)
- `theSameWriterFiredTwiceSymbolicatesOnce`; `twoWritersKeepTheirOwnCauses`; `theCacheStaysWithinItsBound` (bound set to 8 for the test: symbolicating 296 stacks in debug takes a minute); `manyFiresFromOneSiteSymbolicateAtMostTwice` (1,000 fires, counted); `aTraceThatIsOffNeverTouchesTheCache` (a fixture step with no sink leaves counter and cache at 0, with a sink it asks).
- The cache keys on the stack, so two call sites of one function are two keys; the tests fire from one site in a loop.

## Mutations (each reverted)
1. No cache lookup: reddens `theSameWriterFiredTwiceSymbolicatesOnce`, `twoWritersKeepTheirOwnCauses`, `manyFiresFromOneSiteSymbolicateAtMostTwice`.
2. Key a constant: reddens `twoWritersKeepTheirOwnCauses`, `theCacheStaysWithinItsBound`.
3. Never clear at the bound: reddens `theCacheStaysWithinItsBound`.
4. Drop the `RetainedTrace.active` guard at `ContentMemo`'s fire: reddens `aTraceThatIsOffNeverTouchesTheCache`.

## Cost
1,000 fires from one site, debug build (a release build was not made): before 12.4 s (12 ms a fire, the report's 43 to 82 ms frames hold several), after 15 ms (one symbolication, then a stack capture and a hash). Trace off: unchanged.

## Run
See the Counts line in `CLAUDE.md`. `RetainedTraceTests`, `RedoAttributionTests` and the other trace tests are unchanged and green; lint and inventory print nothing.
