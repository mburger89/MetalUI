import CSheenBidi
import MetalUITextSystem

/// A text's Unicode Bidirectional Algorithm (UAX #9) and script runs, through
/// SheenBidi (ruling BD-A). The text is split into UAX #9 paragraphs at each
/// paragraph separator (a newline, U+2029, …); each paragraph's direction is
/// found from its first strong character, left to right when there is none —
/// CoreText's "natural" writing direction.
final class BidiParagraph {
    /// The paragraph's text, owned here: SheenBidi reads it in place.
    private let storage: UnsafeMutableBufferPointer<UInt16>
    /// `nil` for an empty text: SheenBidi refuses a zero-length sequence (it answers NULL).
    private let algorithm: SBAlgorithmRef?
    /// Whether the levels are the words' own (`leftToRightWords`), with no paragraph of SheenBidi's.
    private let wordsAlone: Bool
    /// The paragraphs, in order, covering the text.
    private let paragraphs: [(range: Range<Int>, paragraph: SBParagraphRef)]
    /// Each UTF-16 unit's resolved embedding level; odd is right to left.
    let levels: [UInt8]
    /// Each UTF-16 unit's script (SheenBidi's `SBScript`), common and
    /// inherited characters resolved to their neighbours'.
    let scripts: [UInt8]

    /// Under `leftToRightWords` (ruling TE-BA) the text runs left to right and each word holding a right-to-left
    /// character is resolved as a paragraph of its own, so nothing in it can reach another word; everything else is
    /// level 0. `baseLevel` is the paragraph level: by default the first strong character's.
    init(_ units: [UInt16], baseLevel: SBLevel = SBLevel(SBLevelDefaultLTR), leftToRightWords: Bool = false) {
        // One more than needed when empty, so the pointer is never nil (a zero-capacity buffer has no base address).
        let base = UnsafeMutablePointer<UInt16>.allocate(capacity: max(units.count, 1))
        storage = UnsafeMutableBufferPointer(start: base, count: max(units.count, 1))
        _ = storage.initialize(from: units)
        var sequence = SBCodepointSequence(stringEncoding: SBStringEncoding(SBStringEncodingUTF16),
                                           stringBuffer: UnsafeRawPointer(base),
                                           stringLength: SBUInteger(units.count))
        wordsAlone = leftToRightWords
        let resolves = !units.isEmpty && !leftToRightWords
        let created: SBAlgorithmRef? = resolves ? SBAlgorithmCreate(&sequence) : nil
        if resolves && created == nil { preconditionFailure("SheenBidi could not allocate its algorithm (out of memory)") }
        algorithm = created
        var paragraphs: [(range: Range<Int>, paragraph: SBParagraphRef)] = []
        var levels = [UInt8](repeating: 0, count: units.count)
        var offset = 0
        while offset < units.count, let algorithm = created {
            // SheenBidi answers NULL only when it cannot allocate (the range is inside the text).
            guard let paragraph = SBAlgorithmCreateParagraph(algorithm, SBUInteger(offset),
                                                             SBUInteger(units.count - offset),
                                                             baseLevel),
                  let paragraphLevels = SBParagraphGetLevelsPtr(paragraph) else {
                preconditionFailure("SheenBidi could not resolve a paragraph's levels (out of memory)")
            }
            let length = Int(SBParagraphGetLength(paragraph))
            for unit in 0..<length { levels[offset + unit] = UInt8(paragraphLevels[unit]) }
            paragraphs.append((offset..<offset + length, paragraph))
            offset += max(length, 1)
        }
        if leftToRightWords {
            for word in LeftToRightWords.rightToLeftWords(in: units) {
                levels.replaceSubrange(word, with: BidiParagraph(Array(units[word]), baseLevel: 0).levels)
            }
        }
        self.paragraphs = paragraphs
        self.levels = levels

        var scripts = [UInt8](repeating: 0, count: units.count)
        guard !units.isEmpty else {
            self.scripts = scripts
            return
        }
        guard let locator = SBScriptLocatorCreate() else { preconditionFailure("SheenBidi could not allocate a script locator") }
        SBScriptLocatorLoadCodepoints(locator, &sequence)
        while SBScriptLocatorMoveNext(locator) != 0 {
            // `MoveNext` answered true, so the locator has a current run.
            guard let agentPointer = SBScriptLocatorGetAgent(locator) else { break }
            let agent = agentPointer.pointee
            for unit in Int(agent.offset)..<Int(agent.offset + agent.length) { scripts[unit] = UInt8(agent.script) }
        }
        SBScriptLocatorRelease(locator)
        self.scripts = scripts
    }

    deinit {
        for (_, paragraph) in paragraphs { SBParagraphRelease(paragraph) }
        if let algorithm { SBAlgorithmRelease(algorithm) }
        storage.deallocate()
    }

    /// Whether the paragraph holding `unit` runs right to left.
    func isRightToLeftParagraph(at unit: Int) -> Bool {
        guard let paragraph = paragraphs.first(where: { $0.range.contains(unit) })?.paragraph else { return false }
        return SBParagraphGetBaseLevel(paragraph) % 2 == 1
    }

    /// Whether anything in the paragraph is right to left.
    var isMixed: Bool { levels.contains { $0 != 0 } }

    /// The runs of `range` — one line, which never crosses a paragraph
    /// separator — in visual order, left to right, each with its level, after
    /// UAX #9's L1 (trailing whitespace to the paragraph level) and L2
    /// (reversal).
    func visualRuns(_ range: Range<Int>) -> [(range: Range<Int>, level: UInt8)] {
        // No paragraph of SheenBidi's: the words' levels, reordered by rule L2 alone.
        if wordsAlone { return Self.reordered(levels, range.clamped(to: levels.indices)) }
        guard !range.isEmpty,
              let holder = paragraphs.first(where: { $0.range.contains(range.lowerBound) }) else { return [] }
        let paragraph = holder.paragraph
        let length = min(range.upperBound, holder.range.upperBound) - range.lowerBound
        // NULL when SheenBidi cannot allocate the line: no runs, nothing drawn, rather than a trap.
        guard let line = SBParagraphCreateLine(paragraph, SBUInteger(range.lowerBound), SBUInteger(length)) else { return [] }
        defer { SBLineRelease(line) }
        guard let runs = SBLineGetRunsPtr(line) else { return [] }
        return (0..<Int(SBLineGetRunCount(line))).map {
            let run = runs[$0]
            return (Int(run.offset)..<Int(run.offset + run.length), UInt8(run.level))
        }
    }

    /// The runs of equal level in `range`, reordered by UAX #9's L2. L1 has nothing to do here: every word's gap is
    /// already at the paragraph level, 0.
    private static func reordered(_ levels: [UInt8], _ range: Range<Int>) -> [(range: Range<Int>, level: UInt8)] {
        var runs: [(range: Range<Int>, level: UInt8)] = []
        var start = range.lowerBound
        for unit in range where unit + 1 == range.upperBound || levels[unit + 1] != levels[unit] {
            runs.append((start..<unit + 1, levels[unit]))
            start = unit + 1
        }
        for level in stride(from: runs.map(\.level).max() ?? 0, to: 0, by: -1) {
            var index = 0
            while index < runs.count {
                guard runs[index].level >= level else { index += 1; continue }
                var end = index + 1
                while end < runs.count, runs[end].level >= level { end += 1 }
                runs[index..<end].reverse()
                index = end
            }
        }
        return runs
    }
}
