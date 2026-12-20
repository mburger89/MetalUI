#if !os(Windows)
import Dispatch
import Foundation
import Testing
@testable import MetalUITerminal

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Ruling TRM-BX: a pty released without `close()` does close's job in `deinit` and never lets `self` escape it.
// Each scenario runs in an exit test, so a trap fails the test instead of ending the suite's process. Run with
// `--no-parallel`.

/// Counts completions; one instance per scenario.
private final class Counted: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var count: Int { lock.lock(); defer { lock.unlock() }; return n }
    func bump() { lock.lock(); n += 1; lock.unlock() }
}

/// True once `fd` is no longer open, polled for at most `seconds`.
private func descriptorClosed(_ fd: Int32, within seconds: Double) -> Bool {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline {
        if fcntl(fd, F_GETFD) == -1 && errno == EBADF { return true }
        usleep(UInt32(0.01 * 1_000_000))
    }
    return false
}

/// Spawns `script`, queues `writes` 16 KiB writes with completions, and drops the pty without `close()`.
private func spawnAndDrop(_ script: String, writes: Int, reaped: Bool, counted: Counted) async -> (fd: Int32, pid: Int32)? {
    guard let pty = try? shell(script) else { return nil }
    if reaped { _ = await pty.exitStatus }
    let chunk = [UInt8](repeating: 0x61, count: 16 * 1024)
    for _ in 0..<writes { pty.write(chunk) { counted.bump() } }
    return (pty.masterDescriptor, pty.processID)
}

@Suite(.serialized) struct PseudoTerminalDeinitTests {
    @Test func aReapedPtyDroppedWithoutCloseDoesNotTrapAndClosesWhatCloseCloses() async {
        await #expect(processExitsWith: .success) {
            let counted = Counted()
            guard let dropped = await spawnAndDrop("exit 0", writes: 1, reaped: true, counted: counted) else { exit(2) }
            guard descriptorClosed(dropped.fd, within: 5) else { exit(3) }   // the master closed
            let deadline = Date(timeIntervalSinceNow: 5)
            while counted.count < 1, Date() < deadline { usleep(UInt32(0.01 * 1_000_000)) }
            usleep(UInt32(0.2 * 1_000_000))
            if counted.count != 1 { exit(4) }   // the completion ran exactly once
        }
    }

    @Test func aRunningPtyDroppedWithoutCloseCompletesEveryWriteOnceHangsUpAndIsReaped() async {
        await #expect(processExitsWith: .success) {
            let counted = Counted()
            let writes = 64   // 1 MiB: a child that never reads holds most of them pending
            guard let dropped = await spawnAndDrop("sleep 30", writes: writes, reaped: false, counted: counted)
            else { exit(2) }
            guard descriptorClosed(dropped.fd, within: 5) else { exit(3) }
            let deadline = Date(timeIntervalSinceNow: 5)
            while counted.count < writes, Date() < deadline { usleep(UInt32(0.01 * 1_000_000)) }
            usleep(UInt32(0.2 * 1_000_000))
            if counted.count != writes { exit(4) }   // each completion exactly once
            // The hangup ends `sleep`, and nothing holds the pty, so the reaper still collects it: no zombie.
            let end = Date(timeIntervalSinceNow: 10)
            while Date() < end {
                if kill(dropped.pid, 0) == -1 && errno == ESRCH { return }
                usleep(UInt32(0.02 * 1_000_000))
            }
            exit(5)
        }
    }
}
#endif
