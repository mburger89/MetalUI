import Testing
import MetalUI
import MetalUITestSupport

// The cost of the folded find (`CV-CB`, record 471): an ASCII query over ASCII text, folded or whole word, keeps the
// byte scan and master's allocations; only a search of text with a non-ASCII scalar decodes scalars.

#if canImport(Darwin)
@MainActor
@Suite struct CodeFindUnicodeCostTests {
    private static let ascii = (0..<20_000).map { "func Foo_bar\($0)(x: Int) -> Int { return x &+ \($0) } // the quick brown fox" }.joined(separator: "\n")

    private func allocations(_ text: String, _ query: String, _ options: CodeFindOptions, limit: Int? = nil) throws -> (Int, Int) {
        let snapshot = CodeBuffer(text).snapshot()
        var matches = 0
        let count = try #require(countAllocations { matches = snapshot.ranges(of: query, options: options, limit: limit).count })
        return (count, matches)
    }

    /// Master's counts, measured with the old scan on this text (record 471). **Mutation:** taking the scalar path
    /// for every folded search (`isASCII` forced false in `scan`) reddens the folded and whole-word arms.
    @Test func anASCIISearchOfASCIITextAllocatesWhatItDid() throws {
        // No match, so the count is the scan's own (the results array's growth is realloc-dependent); then a capped one.
        let cases: [(String, CodeFindOptions, Int?, Int)] = [
            ("foo_baz", .caseInsensitive, nil, 8), ("QUACK", [.caseInsensitive, .wholeWord], nil, 6), ("zz", .wholeWord, nil, 3),
            ("Foo_baz", [], nil, 8), ("foo_bar", .caseInsensitive, 5, 12), ("QUICK", [.caseInsensitive, .wholeWord], 5, 10), ("x", .wholeWord, 5, 6)
        ]
        _ = try allocations(Self.ascii, "warm", .caseInsensitive)  // first-call runtime caches are not the scan's
        for (query, options, limit, master) in cases {
            let (count, _) = try allocations(Self.ascii, query, options, limit: limit)
            #expect(count <= master, "\(query) \(options.rawValue) limit \(limit ?? -1): \(count) against master's \(master)")
        }
    }

    /// The scalar path allocates the query's tables and nothing per byte: a 20,000-line text with a non-ASCII
    /// scalar costs the byte scan's allocations of the same text and a dozen for the folded query's tables, and twice the
    /// non-ASCII scalars cost no more. **Mutation:** the per-scalar `for index in 0..<count` loop in `scanScalars`
    /// (it allocated once per decoded scalar) reddens the second.
    @Test func aFoldedSearchOfMixedTextAllocatesNothingPerByte() throws {
        let mixed = Self.ascii + "\nstraße über 日本語 😀"
        let doubled = mixed + "\n" + mixed
        _ = try allocations(mixed, "warm", .caseInsensitive)
        let (once, onceMatches) = try allocations(mixed, "QUACK", .caseInsensitive)
        let (twice, twiceMatches) = try allocations(doubled, "QUACK", .caseInsensitive)
        let (bytes, _) = try allocations(doubled, "QUACK", [])
        #expect(onceMatches == 0 && twiceMatches == 0)
        #expect(once <= bytes + 12, "the scalar scan made \(once) allocations against the byte scan's \(bytes)")
        #expect(twice <= once, "doubling the non-ASCII scalars cost \(twice - once) more allocations")
        let (whole, matches) = try allocations(mixed, "STRASSE", [.caseInsensitive, .wholeWord])
        #expect(matches == 1)
        #expect(whole <= once + 8)
        let (capped, cappedMatches) = try allocations(mixed, "foo_bar", .caseInsensitive, limit: 5)
        #expect(cappedMatches == 5)
        #expect(capped <= once + 12)
    }
}
#endif
