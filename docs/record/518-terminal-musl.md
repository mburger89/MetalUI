# 518 — The terminal builds for musl (`fix/terminal-musl`)

Date 2026-12-20, master `7a56125e2`. Ruling `TRM-BW` (next `TRM-BX`), class M, no divergence. **Numbering:** record 517 is another branch's.

## Request (Alloy)
`swift build -c release --swift-sdk aarch64-swift-linux-musl --product MetalUITerminal` (and `x86_64-swift-linux-musl`) with the swift.org 6.4.2 toolchain and SDK `swift-6.4.2-RELEASE_static-linux-0.1.0` failed: `PseudoTerminal.swift:451: cannot find 'Glibc' in scope` (also 452, 453).

## Audit
The SDK ships musl 1.2.5 (`musl-1.2.5.sdk/{aarch64,x86_64}` in the artifact bundle). Every function the pty path uses was checked against its `usr/include`.

| where | finding | fix |
|---|---|---|
| `PseudoTerminal.swift` 451-453 | `Glibc.read`, `Glibc.write`, `Glibc.close` in the non-Darwin branch | `#elseif canImport(Glibc)` keeps them, `#elseif canImport(Musl)` uses `Musl.` |
| `CPseudoTerminal.c` | `posix_spawn` path needs `addclosefrom_np` (glibc 2.34+ only) | none: `CPT_HAVE_POSIX_SPAWN` needs `__GLIBC__`, so musl uses the fork path |
| `CPseudoTerminal.c` | fork path: `posix_openpt`, `grantpt`, `ptsname_r` (`_GNU_SOURCE` is defined), `pipe`, `F_DUPFD_CLOEXEC`, `TIOCSCTTY`, `TIOCSWINSZ`, `SYS_close_range` (436), `SYS_pidfd_open` (434), `tcgetpgrp`, `sysconf(_SC_OPEN_MAX)`, `extern environ` | all declared by musl 1.2.5; none changed |
| the rest of `MetalUITerminal` | imports Foundation only; `#if os(Windows)` only | none |

`MetalUITerminal` depends only on `CPseudoTerminal` (`Package.swift`). No `linkerSettings`, no `util`.

## Guard
`.github/workflows/swift.yml` job `terminal-musl` installs the static SDK and builds `MetalUITerminal` for `x86_64-swift-linux-musl` and, cross-compiled, `aarch64-swift-linux-musl`. The container is pinned to `swift:6.4.4-noble` and the SDK is `swift-6.4.4-RELEASE_static-linux-0.1.0` (the only static SDK swift.org lists); the two versions must move together. Local verification uses 6.4.2 (Alloy's toolchain and SDK, musl 1.2.5); CI uses 6.4.4.

## Verification
Local toolchain is swift.org 6.4.2 (swiftly) with SDK `swift-6.4.2-RELEASE_static-linux-0.1.0` (Alloy's); CI uses 6.4.4.
- `swift build -c release --swift-sdk aarch64-swift-linux-musl --product MetalUITerminal` and the same for `x86_64-swift-linux-musl`: both complete, no warnings.
- **Runtime.** The static SDK has no `Testing` module, so `MetalUITerminalTests` cannot build for musl. A scratch package (not committed) depending on this one built a static aarch64 musl executable that drives `PseudoTerminal.spawn` on the fork path and ran it in `alpine:3.20` and `ubuntu:24.04` (linux/arm64): the size (33x91) reaches the child, its controlling tty is `/dev/pts/0`, `cwd` is honoured, output is read, exit status 3 is reported, a write reaches the child's stdin, only fds 0-2 reach the child, and a missing executable throws `spawnFailed(code: 2)`. Containers were `--rm`; the two pulled images were removed.
- **Found, not fixed (all platforms):** a `PseudoTerminal` released without `close()` after its child was reaped traps in `deinit` (`close()` queues a block capturing `self` while it deinitializes). Reproduced on macOS too, so not musl's; the tests and the probe call `close()`. Carried.
- Native (macOS, 6.4.4, `--build-system native`): `swift test --no-parallel --filter 'PseudoTerminal|Terminal'` 424 tests in 41 suites green; swiftlint strict with the baseline 0 violations; the two closeout scripts print nothing.
