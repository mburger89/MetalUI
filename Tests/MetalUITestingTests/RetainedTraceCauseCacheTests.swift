import Foundation
@testable import MetalUI
import MetalUITesting
import Testing

// `RK-AV` (record 496): the trace's fire cause is cached on the call stack's return addresses, so a writer already met costs a stack
// capture and not a dyld symbolication. Counts and strings, never time.

enum CauseWriters {
    @inline(never) static func alpha() -> String { RetainedTrace.writerCause() }
    @inline(never) static func beta() -> String { RetainedTrace.writerCause() }
    @inline(never) static func deep(_ depth: Int) -> String { depth > 0 ? deep(depth - 1) + "" : RetainedTrace.writerCause() }
}

@Suite(.serialized) @MainActor
struct RetainedTraceCauseCacheTests {
    /// The same writer fired twice gives the same string and the second fire does not symbolicate. **Mutation:** skip the cache lookup
    /// (the second fire symbolicates: `symbolications` 2).
    @Test func theSameWriterFiredTwiceSymbolicatesOnce() {
        RetainedTrace.resetCauseCache()
        var causes: [String] = []
        var counts: [Int] = []
        for _ in 0..<2 {   // one call site: the cache keys on the stack, so two sites are two writers
            causes.append(CauseWriters.alpha())
            counts.append(RetainedTrace.symbolications)
        }
        #expect(causes[0] == causes[1])
        #expect(counts == [1, 1], "the second fire reads the cache: \(counts)")
    }

    /// Two writers keep their own causes: the key separates their stacks. **Mutation:** key the cache on a constant (the second writer
    /// answers the first's cause).
    @Test(.enabled(if: symbolicatedStacks, "Windows stacks carry no names: every cause is `?`"))
    func twoWritersKeepTheirOwnCauses() {
        RetainedTrace.resetCauseCache()
        var alphas: [String] = []
        var betas: [String] = []
        for _ in 0..<2 {
            alphas.append(CauseWriters.alpha())
            betas.append(CauseWriters.beta())
        }
        #expect(alphas[0] != betas[0], "alpha \(alphas[0]) beta \(betas[0])")
        #expect(alphas[0].contains("alpha"), "\(alphas[0])")
        #expect(betas[0].contains("beta"), "\(betas[0])")
        #expect(alphas[1] == alphas[0] && betas[1] == betas[0])
        #expect(RetainedTrace.symbolications == 2)
    }

    /// The cache never holds more than its bound after more distinct stacks than the bound. **Mutation:** never clear on overflow
    /// (the count passes the bound).
    @Test func theCacheStaysWithinItsBound() {
        RetainedTrace.resetCauseCache()
        let saved = RetainedTrace.causeCacheBound
        RetainedTrace.causeCacheBound = 8   // the bound is the real one's logic; symbolicating 296 stacks in debug takes a minute
        defer { RetainedTrace.causeCacheBound = saved }
        for depth in 0..<(RetainedTrace.causeCacheBound + 40) {
            _ = CauseWriters.deep(depth)
            #expect(RetainedTrace.causeCacheCount <= RetainedTrace.causeCacheBound)
        }
        #expect(RetainedTrace.symbolications == 48, "every depth was a distinct stack")
        #expect(RetainedTrace.causeCacheCount > 0)
    }

    /// A thousand fires from one site symbolicate at most twice, counted not timed. **Mutation:** as the first test.
    @Test func manyFiresFromOneSiteSymbolicateAtMostTwice() {
        RetainedTrace.resetCauseCache()
        var causes = Set<String>()
        for _ in 0..<1000 { causes.insert(CauseWriters.alpha()) }
        #expect(causes.count == 1)
        #expect(RetainedTrace.symbolications <= 2, "\(RetainedTrace.symbolications)")
    }

    /// With nothing listening no fire asks for a cause: the cache is untouched and nothing symbolicates. **Mutation:** drop the
    /// `RetainedTrace.active` guard at `ContentMemo`'s fire (the counter moves).
    @Test func aTraceThatIsOffNeverTouchesTheCache() throws {
        RetainedTrace.sink = nil
        RetainedTrace.resetCauseCache()
        let (window, model) = try doubleMissWindow(.observed)
        _ = doubleMissStep(window, model, arm: .observed, changed: [2], to: 4)
        #expect(RetainedTrace.symbolications == 0)
        #expect(RetainedTrace.causeCacheCount == 0)
        RetainedTrace.sink = { _ in }
        defer { RetainedTrace.sink = nil }
        let (onWindow, onModel) = try doubleMissWindow(.observed)
        _ = doubleMissStep(onWindow, onModel, arm: .observed, changed: [2], to: 5)
        #expect(RetainedTrace.symbolications > 0, "with a sink the same step asks for causes")
    }
}
