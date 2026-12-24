# 524 — `App` init no longer depends on the GCD pool (`fix/pipeline-join-thread`)

Date 2026-12-23, master `22507742`. Ruling `FP-Y` (amends `FP-V`, record 387), class M, no divergence, no public API.
522 and 523 are reserved by other open branches.

## The bug
`BackgroundPipelines` queued the Metal pipeline build on `DispatchQueue.global(qos: .userInitiated)`; `join()` is an
untimed `group.wait()`. With the screen locked and the display off, AppKit's window order-in and close animations
(`_NSWindowTransformAnimation`, `-[NSAnimation _runBlocking]`) never finish and each holds a GCD worker. After about 64
windows, `kern.wq_max_constrained_threads` (64) is used up, the block never starts and the main thread waits forever. It
hung three full root test runs at `windowDrawsOnlyWhenDirty` (`FrameLoopTests`); an app opening and closing many windows
on a locked Mac could hit it.

## The change
The job runs on one `Thread` per `App` init (`MetalUI.pipelines`, `.userInitiated`), which exits when the work returns.
The overlap with `NSApplication.shared` and `join()` are unchanged. No timeout. The class is internal (was `private`)
for the thread test.

## Tests (`StartupOverlapTests`, +2)
- `anAppInitialisesWhileTheGCDPoolIsExhausted`: an exit test. The child parks 80 blocks at each of four QoS classes on
  one semaphore, checks that a canary block does not run within 2 s (else exit 3), then makes `App(device:)` and
  `App()`. A watchdog thread `_exit(1)`s after 20 s, so a hang fails the test instead of the suite.
- `thePipelineThreadExitsAfterItsWork`: the work runs off the main thread on the named thread, and that thread reaches
  `isFinished` (polled, at most 5 s).

## Mutations
| Mutation | Red |
|---|---|
| the old `DispatchQueue.global` code | `anAppInitialisesWhileTheGCDPoolIsExhausted`: exit code 1 (watchdog) after 20.1 s |
| the thread sleeps 30 s after `group.leave()` | `thePipelineThreadExitsAfterItsWork`: `isFinished` false |

With the fix the exit test passes in 2.1 s (2 s of it the canary wait).

## Run
Filtered (`--build-system native`, `--no-parallel`): `FrameLoopTests`, the `AppKit*Tests` files, `StartupOverlapTests`,
`ScaffoldTests`: 257 tests passed, screen unlocked. No full root run locally (another session was timing on this Mac);
CI is the full run. No frame path touched, so no cost test.
