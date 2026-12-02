#if os(Windows)
import Dispatch
import Foundation
import Testing
@testable import MetalUITerminal

// Ruling TRM-BR on Windows: the engine retires a chunk when its last byte is in the console's input pipe (or it is
// dropped) and reports it (`CPW_EVENT_WRITTEN`). A child that does not read, `ping -n 600`, holds the later
// completions back. Every wait is bounded. Run with `--no-parallel`.

private final class Seen: @unchecked Sendable {
    private let condition = NSCondition()
    private var values: [Int] = []
    func record(_ value: Int) { condition.lock(); values.append(value); condition.broadcast(); condition.unlock() }
    var all: [Int] { condition.lock(); defer { condition.unlock() }; return values }
    func wait(for count: Int, timeout: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        condition.lock()
        defer { condition.unlock() }
        while values.count < count { if !condition.wait(until: deadline) { return values.count >= count } }
        return true
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

private func cmdExe() throws -> PseudoTerminal {
    let comSpec = ProcessInfo.processInfo.environment["ComSpec"] ?? "C:\\Windows\\System32\\cmd.exe"
    return try PseudoTerminal.spawn(executable: comSpec, argv: ["cmd.exe"], env: ProcessInfo.processInfo.environment,
                                    cwd: "C:\\", size: TerminalSize(cols: 80, rows: 24))
}

@Suite(.serialized) struct PtyWriteCompletionWindowsTests {
    @Test func completionsRunOnceEachInOrderAndNeverInsideTheCall() throws {
        let pty = try cmdExe()
        defer { finish(pty) }
        _ = Capture(pty)
        let seen = Seen()
        let returned = Flag()
        let observed = Flag()
        let release = DispatchSemaphore(value: 0)
        pty.write(Array("rem a\r\n".utf8)) {
            _ = release.wait(timeout: .now() + 2)
            if returned.isSet { observed.set() }
            seen.record(0)
        }
        returned.set()
        release.signal()
        for i in 1..<50 {
            if i.isMultiple(of: 2) { pty.write(Array("rem b\r\n".utf8)) } else { pty.write(Array("rem c\r\n".utf8)) { seen.record(i) } }
        }
        pty.write([]) { seen.record(50) }
        #expect(seen.wait(for: 27, timeout: 30))   // 0, the 25 odd writes, 50
        #expect(!seen.wait(for: 28, timeout: 0.3))
        #expect(seen.all == [0] + stride(from: 1, to: 50, by: 2).map { $0 } + [50])
        #expect(observed.isSet)
    }

    /// `ping -n 600` never reads its console input
    /// (ConPTY's input pipe is finite, so 4 MiB cannot all be accepted).
    private func nonReader() throws -> PseudoTerminal {
        let comSpec = ProcessInfo.processInfo.environment["ComSpec"] ?? "C:\\Windows\\System32\\cmd.exe"
        return try PseudoTerminal.spawn(executable: comSpec, argv: ["cmd.exe", "/c", "ping -n 600 127.0.0.1 > nul"],
                                        env: ProcessInfo.processInfo.environment, cwd: "C:\\",
                                        size: TerminalSize(cols: 80, rows: 24))
    }

    @Test func aChildThatDoesNotReadHoldsTheLaterCompletionsUntilItIsKilled() throws {
        let pty = try nonReader()
        defer { finish(pty) }
        _ = Capture(pty)
        let seen = Seen()
        let chunk = [UInt8](repeating: 0x61, count: 64 * 1024)
        let count = 64   // 4 MiB
        for i in 0..<count { pty.write(chunk) { seen.record(i) } }
        #expect(!seen.wait(for: count, timeout: 2.0), "every completion fired with the child not reading")
        pty.signalGroup(.kill)
        #expect(seen.wait(for: count, timeout: 30), "the dropped writes never completed")
        #expect(!seen.wait(for: count + 1, timeout: 0.3), "a completion ran twice")
        #expect(seen.all == Array(0..<count))
    }

    @Test func closeWithPendingWritesCompletesEachOnceInOrder() throws {
        let pty = try nonReader()
        defer { finish(pty) }
        _ = Capture(pty)
        let seen = Seen()
        let chunk = [UInt8](repeating: 0x62, count: 64 * 1024)
        let count = 64
        for i in 0..<count { pty.write(chunk) { seen.record(i) } }
        #expect(seen.all.count < count)
        pty.write([]) { seen.record(count) }
        pty.close()
        #expect(seen.wait(for: count + 1, timeout: 60))
        pty.write(chunk) { seen.record(count + 1) }
        #expect(seen.wait(for: count + 2, timeout: 10))
        #expect(!seen.wait(for: count + 3, timeout: 0.3), "a completion ran twice")
        #expect(seen.all == Array(0...(count + 1)))
    }

    @Test func aChainedWriterFinishesWhileTheChildReads() throws {
        let pty = try cmdExe()
        defer { finish(pty) }
        _ = Capture(pty)
        let seen = Seen()
        let chunk = [UInt8](repeating: 0x20, count: 16 * 1024)
        @Sendable func send(_ index: Int) {
            if index == 32 { seen.record(index); return }
            pty.write(chunk) { send(index + 1) }
        }
        send(0)
        #expect(seen.wait(for: 1, timeout: 60), "the chained writer never finished")
    }

    @Test func aCompletionMayWriteAgainAndAfterCloseCompletes() throws {
        let pty = try cmdExe()
        defer { finish(pty) }
        _ = Capture(pty)
        let seen = Seen()
        @Sendable func send(_ index: Int) {
            if index == 32 { seen.record(index); return }
            pty.write(Array("rem x\r\n".utf8)) { send(index + 1) }
        }
        send(0)
        #expect(seen.wait(for: 1, timeout: 30))
        pty.close()
        pty.write(Array("rem y\r\n".utf8)) { seen.record(100) }
        #expect(seen.wait(for: 2, timeout: 10))
        #expect(seen.all == [32, 100])
    }
}
#endif
