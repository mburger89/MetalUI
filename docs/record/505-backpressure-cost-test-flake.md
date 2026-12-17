# 505 — `theGateAddsNoRequestAndNoAllocationToADrawnFrame` measures one window in one GPU state (`fix/backpressure-cost-test-flake`)

Date 2026-12-11, master `a9df47e9`. No ruling (no behaviour change; `FP-X` stands, next `FP-Y`), class M, no divergence, no probe.

## Symptom
Record 499's cost test failed on CI's macOS runner in two PR runs (#520, #522, neither on the frame path) with `allocations: gate 181, control 180`, `drawableSkips` 0 and no other issue; it passed on #517, #519 and #521. Locally it reads 168 and 168, 30 of 30 runs, and also under `MTL_DEBUG_LAYER=1` and `METAL_DEVICE_WRAPPER_TYPE=1` (291 and 291), `METALUI_FORCE_IN_FLIGHT=1` and a saturating `gpu-load` (an unordered window holds no drawable, so load does not reach it).

## Cause
Not reproduced, so the cause is inferred, and the source was checked for a per-frame cost first: the gate's whole frame-path code is `isBackpressured` (a bounded array read, one `MTLCommandBuffer.status` call, no closure, no array, no box), and `recordCommitted` runs for the control too (`maxFramesInFlight` only decides whether it is read). A gate that allocated on a frame would read one more on every sample, but CI passed three runs with 180 both ways and a mutation that allocates one array in the gate reads 168 against 167 here deterministically. So the one-allocation difference came from the test's comparison: gate and control were two different windows (own drawable pools, own command-buffer history), each sampled after a fixed 20 ms run-loop wait, so on a slow software-ish GPU the two sat in different states of in-flight work and the least of eight differed by one.

## Fix (test and observability only)
`MetalWindowRenderer.waitForRecordedBuffers()` (`package`): `waitUntilCompleted` on the buffers the ring holds. The test now toggles one window's `maxFramesInFlight` (2 for the gate, 0 for the control, master's path), alternating, and every sample starts after `waitForRecordedBuffers()`, so both arms run in the same window in the same GPU state; the comparison stays `least.gate <= least.control`, the requests pin stays 1, no pin or ceiling moved, nothing loosened. Locally gate 167, control 167 (the window-sharing control is one lower than the two-window 168).

## Verification
`theGateAddsNoRequestAndNoAllocationToADrawnFrame` 3 of 3 here; `AppKitDrawableBackpressureTests` and `DrawableBackpressure*` 20 of 20 in a loop. Mutation: an `[Int](repeating:count: 8)` made in `isBackpressured` reddens it (`gate 168, control 167`); reverted.
