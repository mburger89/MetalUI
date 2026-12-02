#if os(Windows)
import Dispatch
import Foundation
import Testing
@testable import MetalUITerminal

// Ruling TRM-BR on Windows: `cpw_write` copies into the engine's own chunk list, so a completion reports the
// engine's acceptance. Every wait is bounded. Run with `--no-parallel`.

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
        #expect(seen.wait(for: 26, timeout: 30))
        #expect(!seen.wait(for: 27, timeout: 0.3))
        #expect(seen.all == [0] + stride(from: 1, to: 50, by: 2).map { $0 } + [50])
        #expect(observed.isSet)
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
