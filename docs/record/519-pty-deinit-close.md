# 519 — a pty dropped without `close()` no longer traps (`fix/pty-deinit-close`)

Date 2026-12-20, master `1601c215`. Ruling `TRM-BX`, class M, no divergence, no probe (a crash fix, no SwiftUI counterpart). Found while verifying #536.

## Bug
`PseudoTerminal.deinit` called `close()`, whose `writeQueue.async { [self] in ... }` retains the object being deinitialised: Swift traps (`SIGTRAP`, reproduced on macOS; `PseudoTerminal.swift`, `deinit` and `close()`). Every existing test called `close()` first. Two further faults sat behind the trap: the sources' cancel handlers held `self` weakly, so after the pty was gone nothing closed the master (an fd leak), and the reap source's weak handler found no pty, so a still-running child stayed a zombie.

## Fix
`deinit` does `close()`'s work without a queued block that holds `self`: the read source is cancelled, and the write source and the dropped completions are copied into locals that the one block captures (completions run once, in order, on the write queue, outside any lock). A small `DescriptorGate` (the count of sources using the master) replaces `fdUsers` and `sourceFinished()`; the cancel handlers hold it, so the master closes after both sources have finished whether or not the pty is alive. If the child is not yet reaped, `deinit` swaps the reap source's handler for one that holds only the pid and reaps it. `close()` is unchanged. No new work on `write` or read paths; one small object per pty at spawn.

Windows: `PseudoTerminal+Windows.swift`'s `deinit` calls `close()`, which only forwards to `WindowsPTYCore.close()`; nothing is queued and `self` does not escape, so it never had the bug (reasoned, not run here).

## Tests
`PseudoTerminalDeinitTests`, each in an exit test so a trap fails the test: a reaped child's pty dropped (the master fd reads `EBADF`, one pending completion ran exactly once) and a running `sleep` pty dropped with 64 pending writes (fd closed, each completion exactly once, the child hung up and reaped: `kill(pid, 0)` gives `ESRCH`). `package var masterDescriptor` is the hook.

Mutation: `deinit` back to `close()`: both tests fail with `SIGTRAP`; with the fix they pass. Filtered `PseudoTerminal|Terminal` run: 426 tests in 42 suites green.
