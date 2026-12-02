#if !os(Windows)
import Dispatch
import Foundation
import Testing
@testable import MetalUITerminal

// Ruling TRM-BR: `write(_:completion:)`. Every wait is bounded; the child that does not read is held by a gate file
// (a shell loop), not by a signal, so the setup is the same on both platforms. Run with `--no-parallel`.

/// The completions seen so far, by the index each write gave its own.
private final class Completions: @unchecked Sendable {
    private let condition = NSCondition()
    private var seen: [Int] = []

    func record(_ index: Int) {
        condition.lock()
        seen.append(index)
        condition.broadcast()
        condition.unlock()
    }

    var all: [Int] { condition.lock(); defer { condition.unlock() }; return seen }

    /// Waits at most `timeout` seconds for `count` completions; true if they came.
    @discardableResult
    func wait(for count: Int, timeout: TimeInterval) -> Bool {
        let deadline = Date(timeIntervalSinceNow: timeout)
        condition.lock()
        defer { condition.unlock() }
        while seen.count < count {
            if !condition.wait(until: deadline) { return seen.count >= count }
        }
        return true
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

private let chunk = [UInt8](repeating: 0x61, count: 16 * 1024)

/// A raw-mode child that reads nothing until `gate` exists, then discards its input. Returns once it is ready.
private func gatedSink(gate: String) throws -> (PseudoTerminal, Capture) {
    let pty = try shell("stty raw -echo; echo ready; while [ ! -e '\(gate)' ]; do sleep 0.05; done; exec cat > /dev/null")
    let out = Capture(pty, keep: true)
    #expect(out.waitFor("ready"))
    return (pty, out)
}

private func temporaryGate() -> String {
    NSTemporaryDirectory() + "pty-gate-\(UUID().uuidString)"
}

private func openGate(_ path: String) {
    FileManager.default.createFile(atPath: path, contents: Data())
}

@Suite(.serialized) struct PseudoTerminalWriteCompletionTests {
    @Test func aChildThatDoesNotReadHoldsTheLaterCompletionsUntilItReads() throws {
        let gate = temporaryGate()
        defer { try? FileManager.default.removeItem(atPath: gate) }
        let (pty, _) = try gatedSink(gate: gate)
        defer { finish(pty) }
        let done = Completions()
        let count = 64   // 1 MiB, far more than a pty holds
        for i in 0..<count { pty.write(chunk) { done.record(i) } }
        #expect(!done.wait(for: count, timeout: 1.0), "every completion fired with nothing reading")
        #expect(done.all.count < count)
        openGate(gate)
        #expect(done.wait(for: count, timeout: 30))
        #expect(done.all == Array(0..<count))
    }

    @Test func aPartialWriteDoesNotCompleteEarly() throws {
        let gate = temporaryGate()
        defer { try? FileManager.default.removeItem(atPath: gate) }
        let (pty, _) = try gatedSink(gate: gate)
        defer { finish(pty) }
        let done = Completions()
        pty.write([UInt8](repeating: 0x62, count: 1 << 20)) { done.record(0) }
        #expect(!done.wait(for: 1, timeout: 1.0), "one entry the pty cannot hold completed")
        openGate(gate)
        #expect(done.wait(for: 1, timeout: 30))
    }

    @Test func manySmallWritesInterleavedWithPlainWritesCompleteOnceEachInOrderAndDeliverInOrder() throws {
        let pty = try shell("stty raw -echo; echo ready; exec cat")
        defer { finish(pty) }
        let out = Capture(pty)
        #expect(out.waitFor("ready"))
        let done = Completions()
        var expected = ""
        var completions = 0
        for i in 0..<200 {
            let token = "<\(i)>"
            expected += token
            if i.isMultiple(of: 3) {
                pty.write(Array(token.utf8))
            } else {
                let index = completions
                completions += 1
                pty.write(Array(token.utf8)) { done.record(index) }
            }
        }
        #expect(done.wait(for: completions, timeout: 30))
        #expect(out.waitFor(expected, timeout: 30), "the bytes did not arrive in call order")
        #expect(done.all == Array(0..<completions))
        // No late second call.
        #expect(!done.wait(for: completions + 1, timeout: 0.2))
    }

    @Test func closeCompletesEveryPendingEntryOnce() throws {
        let gate = temporaryGate()
        defer { try? FileManager.default.removeItem(atPath: gate) }
        let (pty, _) = try gatedSink(gate: gate)
        defer { finish(pty) }
        let done = Completions()
        let count = 40
        for i in 0..<count { pty.write(chunk) { done.record(i) } }
        #expect(done.all.count < count)
        pty.close()
        #expect(done.wait(for: count, timeout: 10))
        #expect(!done.wait(for: count + 1, timeout: 0.3), "a completion ran twice")
        #expect(done.all == Array(0..<count), "completions ran out of order or not once each")
    }

    @Test func aWriteAfterCloseCompletesAndSoDoesAnEmptyWrite() throws {
        let pty = try shell("stty raw -echo; echo ready; exec cat")
        defer { finish(pty) }
        let out = Capture(pty)
        #expect(out.waitFor("ready"))
        let done = Completions()
        pty.write([]) { done.record(0) }
        #expect(done.wait(for: 1, timeout: 10), "an empty write never completed")
        pty.close()
        pty.write(chunk) { done.record(1) }
        pty.write([]) { done.record(2) }
        #expect(done.wait(for: 3, timeout: 10), "a write after close never completed")
        #expect(done.all == [0, 1, 2])
    }

    @Test func anEmptyWriteCompletesAfterTheEntriesBeforeIt() throws {
        let gate = temporaryGate()
        defer { try? FileManager.default.removeItem(atPath: gate) }
        let (pty, _) = try gatedSink(gate: gate)
        defer { finish(pty) }
        let done = Completions()
        pty.write([UInt8](repeating: 0x63, count: 1 << 20)) { done.record(0) }
        pty.write([]) { done.record(1) }
        #expect(!done.wait(for: 1, timeout: 0.5), "the empty write overtook the entry before it")
        openGate(gate)
        #expect(done.wait(for: 2, timeout: 30))
        #expect(done.all == [0, 1])
    }

    @Test func theCompletionNeverRunsInsideTheWriteCall() throws {
        let pty = try shell("stty raw -echo; echo ready; exec cat > /dev/null")
        defer { finish(pty) }
        #expect(Capture(pty).waitFor("ready"))
        for _ in 0..<5 {
            let returned = Flag()
            let observed = Flag()
            let release = DispatchSemaphore(value: 0)
            let done = Completions()
            pty.write(Array("x".utf8)) {
                // Synchronous means the call has not returned, so the signal below never comes within the wait.
                _ = release.wait(timeout: .now() + 2)
                if returned.isSet { observed.set() }
                done.record(0)
            }
            returned.set()
            release.signal()
            #expect(done.wait(for: 1, timeout: 10))
            #expect(observed.isSet, "the completion ran before write returned")
        }
    }

    @Test func aCompletionMayWriteTheNextChunkItself() throws {
        let pty = try shell("stty raw -echo; echo ready; exec cat > /dev/null")
        defer { finish(pty) }
        #expect(Capture(pty).waitFor("ready"))
        let total = 64   // 1 MiB, written by Alloy's pattern: the next chunk from the completion
        let done = Completions()
        @Sendable func send(_ index: Int) {
            if index == total { done.record(index); return }
            pty.write(chunk) { send(index + 1) }
        }
        send(0)
        #expect(done.wait(for: 1, timeout: 30), "the chained writer never finished")
    }

    @Test func aCloseRacingTheDrainCompletesEachEntryExactlyOnce() throws {
        for _ in 0..<10 {
            let pty = try shell("stty raw -echo; echo ready; exec cat > /dev/null")
            defer { finish(pty) }
            #expect(Capture(pty).waitFor("ready"))
            let done = Completions()
            let count = 100
            let writer = Thread {
                for i in 0..<count { pty.write(chunk) { done.record(i) } }
            }
            writer.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(2)) { pty.close() }
            #expect(done.wait(for: count, timeout: 30))
            #expect(!done.wait(for: count + 1, timeout: 0.2), "a completion ran twice")
            #expect(done.all == Array(0..<count))
        }
    }
}
#endif
