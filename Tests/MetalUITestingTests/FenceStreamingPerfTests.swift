import Foundation
import MetalUI
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import Observation
import Testing

// Per-token cost of a streaming code fence (`BM-R`, record 487): the same shape as Bismuth's `FenceHighlightPerfTests`, a
// `MarkdownBlockView` over a document whose open Swift fence grows by four bytes a token, timed as one `window.tick()`.
// Gated on METALUI_FENCE_PERF=1 and meant for `swift test -c release`; it prints `PERF fence ...` lines and asserts nothing.

@MainActor @Observable private final class FencePerfModel {
    var document = MarkdownDocument()
}

private struct FencePerfReply: Component {
    let model: FencePerfModel
    let highlighter: (any MarkdownCodeHighlighter)?

    var content: some ElementGroup {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            ForEach(model.document.blocks, id: \.id) { block in
                MarkdownBlockView(block).codeHighlighter(highlighter).equatable()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Realistic Swift of at least `bytes` bytes (the source of Bismuth's perf test).
func fencePerfSwiftSource(bytes: Int) -> String {
    var out = "import Foundation\n\n"
    var n = 0
    while out.utf8.count < bytes {
        out += """
        /// Handles request \(n) and returns a summary.
        public struct Handler\(n): Sendable, Hashable {
            public let id: Int
            public var name: String = "handler-\(n)"
            private var cache: [String: Int] = [:]

            public init(id: Int) { self.id = id }

            public mutating func process(_ items: [String], limit: Int = \(n % 50 + 10)) throws -> Int {
                var total = 0
                for (index, item) in items.enumerated() where index < limit {
                    // Count the characters, skipping empty items.
                    guard !item.isEmpty else { continue }
                    if let hit = cache[item] { total += hit } else {
                        let value = item.count * \(n % 7 + 2) + 0x1F
                        cache[item] = value
                        total += value
                    }
                }
                switch total {
                case 0: throw NSError(domain: "Handler\(n)", code: 1)
                case 1..<100: return total
                default: return total / 2
                }
            }
        }


        """
        n += 1
    }
    return out
}

@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["METALUI_FENCE_PERF"] == "1"))
struct FenceStreamingPerfTests {
    private func percentile(_ sorted: [Double], _ p: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }

    private func rep(highlighter: (any MarkdownCodeHighlighter)?, source: String, tokens: Int) throws -> [Double] {
        let model = FencePerfModel()
        let window = try TestWindow(size: Size(width: Pixels(800), height: Pixels(600))) {
            VStack(spacing: 0) { FencePerfReply(model: model, highlighter: highlighter) }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        let bytes = Array(source.utf8)
        let head = String(decoding: bytes[0..<(bytes.count - tokens * 4)], as: UTF8.self)
        model.document.append("Here is the code:\n\n```swift\n" + head)
        window.tick(); window.tick()
        var times: [Double] = []
        var offset = bytes.count - tokens * 4
        for _ in 0..<tokens {
            model.document.append(String(decoding: bytes[offset..<(offset + 4)], as: UTF8.self))
            offset += 4
            let start = ContinuousClock.now
            window.tick()
            let d = ContinuousClock.now - start
            times.append(Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15)
        }
        if ProcessInfo.processInfo.environment["METALUI_FENCE_PROBE"] == "1" {
            let f = window.lastFrameWork
            print("PROBE last frame: element requests \(f.elementRequests) prepaints \(f.elementPrepaints) paints \(f.elementPaints) "
                + "layout measure \(f.layoutMeasureCalls) hits \(f.layoutCacheHits) misses \(f.layoutCacheMisses)")
        }
        return times
    }

    /// `METALUI_FENCE_KB` (default `20,100`), `METALUI_FENCE_MODE` (`on`, `off`; both by default) and `METALUI_FENCE_REPS`
    /// (default 5, of 100 tokens each) choose what runs, so a profiler can sit on one case.
    @Test func perTokenCost() throws {
        let environment = ProcessInfo.processInfo.environment
        let sizes = (environment["METALUI_FENCE_KB"] ?? "20,100").split(separator: ",").compactMap { Int($0) }
        let reps = Int(environment["METALUI_FENCE_REPS"] ?? "") ?? 5
        for kb in sizes {
            let source = fencePerfSwiftSource(bytes: kb * 1024)
            for (name, highlighter) in [("on", BasicCodeHighlighter() as (any MarkdownCodeHighlighter)?), ("off", nil)]
            where environment["METALUI_FENCE_MODE"] == nil || environment["METALUI_FENCE_MODE"] == name {
                _ = try rep(highlighter: highlighter, source: source, tokens: 30)
                var all: [Double] = []
                for _ in 0..<reps { all += try rep(highlighter: highlighter, source: source, tokens: 100) }
                all.sort()
                print(String(format: "PERF fence %3dKB %-4@ median %.3f p95 %.3f max %.3f ms (n=%d)", kb, name as NSString,
                             percentile(all, 0.5), percentile(all, 0.95), all.last ?? 0, all.count))
            }
        }
    }
}
