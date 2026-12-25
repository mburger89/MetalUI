# 529 — a macOS pty child has a controlling terminal (`fix/pty-controlling-tty`)

Date 2026-12-24, master `bcfce5a2`. Ruling `TRM-BY` (amends `TRM-K`), class M, no divergence. Reported by Alloy. 528 is held by an open branch.

## Bug
On macOS `.automatic` spawned with `posix_spawn` and `POSIX_SPAWN_SETSID`, opening the slave as a file action. The child was a session leader with **no controlling terminal**: `ps -o tty` printed `??`, a resize sent no `SIGWINCH` (zsh kept its starting `$COLUMNS` and line editing garbled), and ^C interrupted nothing. Every Alloy terminal running zsh was affected. The `fork` path was correct all along.

## Why the spike said otherwise
The Phase 2.1 spike (record 336, `TRM-K`) checked `getsid`, `echo > /dev/tty` and `tcgetpgrp` on the master, and every one of its children was `/bin/sh -c`. macOS's `sh` is bash, and bash opens its own tty at startup (`/dev/tty`, and failing that its stdin's device by name), which gives a session leader its controlling terminal. The spike measured bash, not the spawn. `tty` in `ttyNamesAPty` could not tell either: it names fd 0's device with or without a controlling terminal.

Measured with the unchanged C file, from a parent with no terminal, a C child and three shells under each mechanism:

| child | `posix_spawn` | `fork` |
|---|---|---|
| C probe, `dash`, `zsh -f` | no controlling terminal (`tcgetpgrp(0)` -1, `/dev/tty` fails) | the pty |
| `/bin/sh` (bash) | the pty | the pty |
| C probe after its own `open(ttyname(0))` | the pty | the pty |

So XNU does give a session leader the tty it opens itself; the open a spawn file action makes for it does not count. There is no file action for `TIOCSCTTY`, so `posix_spawn` cannot be made to do it without a helper program in the child.

## Fix
- `CPT_HAVE_POSIX_SPAWN` is glibc 2.34+ only. Apple uses the `fork` path, under `.automatic` and under a forced `.posixSpawn` (as musl and old glibc already did); `mechanismUsed` says `.fork`. The Apple `posix_spawn` code is removed.
- The `fork` path closed every number up to the descriptor limit: 99 ms at a limit of 1 048 576 (this machine's shell). On Apple the child now lists its own descriptors (`proc_pidinfo`, `PROC_PIDLISTFDS`, a bare system call) into a buffer the parent allocates before the fork, and closes those; a failed or full list falls back to the loop. Guarded descriptors are not inherited by `fork` (measured: the child reads `EBADF`), so closing raises no `EXC_GUARD`.
- Cost (a scratch C program, not a test): fork and exec of `/usr/bin/true` 1.0 to 1.2 ms against `posix_spawn`'s 0.5 ms, the same with 0, 512 and 1024 MB resident. One allocation of 8 bytes per open descriptor per spawn; nothing per frame or per byte.
- Linux glibc stays on `posix_spawn`: its file actions run in the child, so the open takes the terminal. CI's Linux jobs run the new tests under `.automatic` (`posix_spawn` there) to show it.

## Tests
`PseudoTerminalControllingTerminalTests` (7 functions, 21 cases on macOS; `.automatic`, `.posixSpawn`, `.fork`), with no child run through `sh` or `bash`: a C probe compiled from the test reports `getsid`, `tcgetpgrp(0)` and `/dev/tty`; a resize reaches its `SIGWINCH` handler with the new size; ^C ends it with `SIGINT`; `ps -o tty` names a `zsh -f`'s terminal (macOS); a running `zsh -f` sees the new `$COLUMNS`; ^C ends it under `sleep 30` (both only where `/bin/zsh` exists, which CI's Linux images may lack); a descriptor at 200 and 700 does not reach the child. `automaticUsesPosixSpawnAndThatGivesAControllingTerminal` became `theMechanismThatRunsIsThePlatforms`.

Red before the fix: the six controlling-terminal tests under `.automatic` and `.posixSpawn` (12 issues), green under `.fork`. The descriptor test passed then too.

Mutations (each on the fixed source, `--filter 'PseudoTerminalControlling|PseudoTerminalTests'`):

| mutation | result |
|---|---|
| master's C file (`.automatic` picks `posix_spawn` again) | the six red under two mechanisms, `theMechanismThatRunsIsThePlatforms` red |
| `fork` path opens with `O_NOCTTY` and no `TIOCSCTTY` | the six red under all three |
| `TIOCSCTTY` removed only | green: the open alone takes the terminal |
| `O_NOCTTY` open, `TIOCSCTTY` kept | green: the `ioctl` alone takes it |
| the descriptor list closes nothing | `aHighDescriptorDoesNotReachTheChild`, `onlyDescriptorsZeroToTwoReachTheChild` red |
| the list forced to fail (the loop) | green |
| the result reports `posix_spawn` | `theMechanismThatRunsIsThePlatforms` red |

## Found, not fixed
The `fork` path's exec-error pipe is made with `pipe` and marked close-on-exec afterwards (Darwin has no `pipe2`). A process another thread spawns in that window, without closing inherited descriptors, would hold the write end and `spawn` would wait for it to exit. `PseudoTerminal`'s own children close theirs. It was musl's and old glibc's before; it is now macOS's too.
