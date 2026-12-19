# 509 — `aMarkdownViewWithNoImageProviderCostsWhatItDid` pins the least of three windows (`fix/markdown-image-cost-flake`)

Date 2026-12-18, master `8a2a27ef`. No ruling (`BM-S` stands, next `BM-T`), class M, no divergence, no probe, no source change.

## Symptom
Record 503's cost test failed on CI's macOS runner (`build` job, `SWIFT_DETERMINISTIC_HASHING=1`) in several runs, each a different line and each exactly +2 over its pin: master `8a2a27ef` withRules idle 27,704 and token 37,173 (pins 27,702 and 37,171), #527 plain idle 24,093 (24,091), #525 with images idle 27,408 (27,406). Other runs of the same code on the same toolchain pass every pin exactly (#526's run included, record 503's own), and locally it passes every run. Element requests were exact in every failing run.

## Cause
Not reproduced, so inferred from the numbers: the noise is upward-only (+2, never below a pin), occasional, and lands on one sample of the six the test takes (two per configuration, idle and token), while the same configuration passes in the next run. That is a stray allocation from something outside the measured frame's own work (a one-time lazy initialisation or a cache entry made by the process in that run), not a cost of the code: a real regression raises every measurement, as the record 503 mutations show. The counter is already filtered to the calling thread (`PA-J`), so the stray is on the test's thread.

## Fix (test only)
`leastCost` runs `measureCost` (a fresh window and transcript each time) three times per configuration (plain, with images, with rules) and returns the least of each allocation field; every sample's element requests must equal the first's, and the request pins stay exact. No pin or ceiling moved: the numbers are record 503's (24,091 / 32,468, 27,406 / 36,558, 27,702 / 37,171). A one-off +2 on one sample is dropped; a regression, which raises all three samples, still reddens.

## Verification
Alone, three runs green locally under `SWIFT_DETERMINISTIC_HASHING=1`. Mutations (each reverted):
- the `.thematicBreak, .paragraph` arm split into two (an eighth `switch` arm): reddened the test (5 issues: plain idle and token, with images idle and token, rules idle)
- `var extraMutation = false` beside `hooks` on `MarkdownView` (a stored field): reddened the test (5 issues: plain idle, with images idle and token, rules idle and token)

Other pins of this kind: only this test in `MarkdownImageCostTests.swift` pins absolute allocations.
