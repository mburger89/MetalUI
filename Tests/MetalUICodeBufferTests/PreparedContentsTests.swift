import Foundation
import Testing
@testable import MetalUICodeBuffer
#if canImport(Darwin)
import MetalUITestSupport
#endif

// MARK: Contents built off the main actor and adopted in O(1) (`CV-CD`)

/// About `megabytes` MB of distinct lines.
func bigBytes(megabytes: Int) -> [UInt8] {
    var out = [UInt8]()
    out.reserveCapacity(megabytes << 20)
    var i = 0
    while out.count < megabytes << 20 {
        out.append(contentsOf: Array("line \(i) café 日本 \(i &* 7)\n".utf8))
        i += 1
    }
    return out
}

struct Input: Sendable, CustomTestStringConvertible {
    let name: String
    let bytes: [UInt8]
    var testDescription: String { name }
}

let inputs: [Input] = [
    Input(name: "10 MB", bytes: bigBytes(megabytes: 10)),
    Input(name: "invalid UTF-8", bytes: Array("ab".utf8) + [0xFF, 0xC3] + Array("é\nx".utf8) + [0xF0, 0x9F]),
    Input(name: "CRLF", bytes: Array("a\r\nb\r\nc".utf8)),
    Input(name: "LF after text", bytes: Array("a\nb\r\n".utf8)),
    Input(name: "empty", bytes: [])
]

/// A synchronous wrapper: `Thread.isMainThread` is unavailable from an async context.
nonisolated func runsOnMainThread() -> Bool { Thread.isMainThread }

@MainActor
struct PreparedContentsTests {
    @Test(arguments: inputs)
    func aBufferPreparedInADetachedTaskEqualsOneBuiltOnMain(_ input: Input) async {
        let bytes = input.bytes
        let contents = await Task.detached { CodeBuffer.prepare(utf8: bytes) }.value
        let adopted = CodeBuffer(prepared: contents)
        let built = CodeBuffer(utf8: bytes)
        #expect(adopted.snapshot().text == built.snapshot().text)
        #expect(adopted.snapshot().text == String(decoding: bytes, as: UTF8.self))
        #expect(adopted.utf8Count == built.utf8Count)
        #expect(adopted.lineCount == built.lineCount)
        #expect(adopted.lineEnding == built.lineEnding)
        #expect(adopted.hadInvalidUTF8 == built.hadInvalidUTF8)
        // Independent of the build path: the first line feed decides, CRLF when a carriage return precedes it.
        let firstFeed = bytes.firstIndex(of: 0x0A)
        let crlf = firstFeed.map { $0 > 0 && bytes[$0 - 1] == 0x0D } ?? false
        #expect(adopted.lineEnding == (crlf ? .crlf : .lf))
        #expect(adopted.hadInvalidUTF8 == (String(validatingUTF8: bytes.map { CChar(bitPattern: $0) } + [0]) == nil && !bytes.isEmpty))
        #expect(contents.utf8Count == adopted.utf8Count)
        #expect(contents.lineCount == adopted.lineCount)
        #expect(contents.lineEnding == adopted.lineEnding)
        #expect(contents.hadInvalidUTF8 == adopted.hadInvalidUTF8)
    }

    @Test func theFlagsAreTheFilesOwn() async {
        let invalid = await Task.detached { CodeBuffer.prepare(utf8: [0x61, 0xFF]) }.value
        #expect(invalid.hadInvalidUTF8)
        let crlf = await Task.detached { CodeBuffer.prepare("a\r\nb") }.value
        #expect(crlf.lineEnding == .crlf && !crlf.hadInvalidUTF8)
        #expect(CodeBuffer(prepared: crlf).lineEnding == .crlf)
        #expect(CodeBuffer(prepared: invalid).hadInvalidUTF8)
    }

    @Test func aStringPreparedOffMainEqualsTheStringInit() async {
        let text = "x\r\n日本語 é\n😀"
        let contents = await Task.detached { CodeBuffer.prepare(text) }.value
        let adopted = CodeBuffer(prepared: contents)
        let built = CodeBuffer(text)
        #expect(adopted.snapshot().text == built.snapshot().text)
        #expect(adopted.lineEnding == built.lineEnding)
        #expect(adopted.lineCount == built.lineCount)
    }

    @Test func prepareRunsOffTheMainThreadWithNoHopToTheMainActor() async {
        // Compiles inside a detached task with no `await MainActor`: `prepare` is nonisolated.
        let onMain = await Task.detached { () -> Bool in
            _ = CodeBuffer.prepare("abc")
            _ = CodeBuffer.prepare(utf8: [0x61])
            return runsOnMainThread()
        }.value
        #expect(!onMain)
    }

    @Test func oneContentsValueSeedsTwoBuffersThatDoNotShareEdits() {
        let contents = CodeBuffer.prepare("hello")
        let a = CodeBuffer(prepared: contents), b = CodeBuffer(prepared: contents)
        _ = a.replace(0..<0, with: "X")
        #expect(a.snapshot().text == "Xhello")
        #expect(b.snapshot().text == "hello")
        #expect(contents.utf8Count == 5)
    }

    @Test func editsUndoAndSnapshotsOnAnAdoptedBufferBehaveAsOnABuiltOne() async {
        let contents = await Task.detached { CodeBuffer.prepare("one\ntwo\nthree") }.value
        let adopted = CodeBuffer(prepared: contents)
        let built = CodeBuffer("one\ntwo\nthree")
        let before = adopted.snapshot()
        for buffer in [adopted, built] {
            _ = buffer.replace(4..<7, with: "2")
            _ = buffer.replace(0..<0, with: ">")
        }
        #expect(adopted.snapshot().text == ">one\n2\nthree")
        #expect(adopted.snapshot().text == built.snapshot().text)
        #expect(adopted.version == built.version)
        #expect(before.text == "one\ntwo\nthree")
        while adopted.undo() {}
        while built.undo() {}
        #expect(adopted.snapshot().text == "one\ntwo\nthree")
        #expect(built.snapshot().text == adopted.snapshot().text)
        #expect(adopted.redo())
    }

    #if canImport(Darwin)
    /// Adopting costs the same whatever the size, in the same process: a rope rebuilt from bytes would scale.
    @Test func adoptingDoesNotScaleWithTheSize() throws {
        let small = CodeBuffer.prepare(utf8: Array("one KB of text\n".utf8))
        let large = CodeBuffer.prepare(utf8: inputs[0].bytes)
        #expect(large.utf8Count > 10_000_000 && small.utf8Count < 1024)
        var keep = [CodeBuffer]()
        keep.reserveCapacity(4)
        keep.append(CodeBuffer(prepared: small)) // warm the path
        let smallCost = try #require(countAllocations { keep.append(CodeBuffer(prepared: small)) })
        let largeCost = try #require(countAllocations { keep.append(CodeBuffer(prepared: large)) })
        #expect(largeCost == smallCost)
        #expect(largeCost < 50)
    }
    #endif
}
