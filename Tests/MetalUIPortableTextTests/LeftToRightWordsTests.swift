#if canImport(CoreText)
import Foundation
import MetalUIPortableText
import MetalUIText
import MetalUITextSystem
import Testing

// `TextLayoutOptions.leftToRightWords` (ruling TE-BA, record 536; probe `docs/probes/swiftui-text-word-isolation.swift`)
// on both text systems, through the seam: the words of a string draw left to right in string order, its line breaks and
// indices do not move, and a string with no right-to-left or formatting character is laid out as before.

private let command = "rm א /b ב 12"

/// Strings whose words the Unicode algorithm, left alone or with isolate characters, would not draw in string order.
private let hostile = [
    command, "א rm ב 12", "cp مل 34 /x", "ls ١٢ 34 -l", "مل12 34 مل 56", "א -> ב | 12",
    "rm \u{2068}א ב 12", "rm \u{202C}א 12", "rm \u{202E}abc 12", "rm a\u{202E} bb 12", "rm \u{202B}א ב 12",
    "ב a\u{202C}ג 12", "ב \u{2069}\u{2069}א 12", "rm \u{200F}12 34", "rm \u{061C}12 34", "rm \u{2067}abc 12",
]

private enum System: String, CaseIterable { case coreText, portable }

@MainActor private func textSystem(_ system: System) throws -> any TextSystem {
    switch system {
    case .coreText:
        return CoreTextTextSystem()
    case .portable:
        let resolver = try PortableFontResolver(defaultFont: fontBytes("NotoSans-Regular.ttf"))
        try resolver.register(fontBytes("NotoSansArabic-Regular.ttf"))
        return PortableTextSystem(resolver: resolver)
    }
}

/// `string`'s words and the gaps between them, each a run of its own in one style, so a placed glyph names its word.
private func wordRuns(_ string: String, font: FontKey) -> (text: StyledText, words: [Int]) {
    var pieces: [String] = []
    for scalar in string.unicodeScalars {
        let gap = scalar == " "
        if let last = pieces.last, (last.first == " ") == gap {
            pieces[pieces.count - 1].unicodeScalars.append(scalar)
        } else {
            pieces.append(String(Character(scalar)))
        }
    }
    let runs = pieces.map { StyledTextRun(length: $0.utf16.count, style: TextRunStyle(font: font)) }
    return (StyledText(keepingNeighbours: string, runs: runs), pieces.indices.filter { pieces[$0].first != " " })
}

/// Per drawn line, the words (their run indices) from left to right.
@MainActor private func drawnOrder(_ system: any TextSystem, _ string: String, width: Double? = nil,
                                   options: TextLayoutOptions) -> [[Int]] {
    let font = system.resolveFont(FontDescriptor(size: 20))
    let (text, words) = wordRuns(string, font: font)
    let layout = system.layOut(text, wrappingAt: width, options: options, origin: (0, 0), scaleFactor: 4)
    let rows = Set(layout.glyphs.map(\.glyph.baselineY)).sorted()
    // Truncation's ellipsis takes the run of a removed word: it is not that word.
    let ellipsis = system.layOut(StyledText("\u{2026}", style: TextRunStyle(font: font)), wrappingAt: nil,
                                 options: TextLayoutOptions(), origin: (0, 0), scaleFactor: 4).glyphs[0].glyph.key.glyph
    return rows.map { row in
        var left: [Int: Int] = [:]
        for placed in layout.glyphs where placed.glyph.baselineY == row && words.contains(placed.run)
            && placed.glyph.key.glyph != ellipsis {
            left[placed.run] = min(left[placed.run] ?? .max, placed.glyph.pixelX)
        }
        return left.sorted { $0.value < $1.value }.map(\.key)
    }
}

private func ascends(_ order: [Int]) -> Bool { order == order.sorted() }

private let on = TextLayoutOptions(leftToRightWords: true)

/// 1 — every word rises in string order. **Mutations:** no base direction, no embedding (CoreText); the words'
/// levels left 0 or resolved as one paragraph (portable); no substitution of the formatting characters.
@Test(arguments: System.allCases) @MainActor
private func theWordsDrawLeftToRightInStringOrder(_ kind: System) throws {
    let system = try textSystem(kind)
    for string in hostile {
        let order = drawnOrder(system, string, options: on)
        #expect(order.count == 1 && order.allSatisfy(ascends), "\(string.debugDescription) drew \(order)")
        #expect(order.first?.count == string.split(separator: " ").count, "\(string.debugDescription) drew \(order)")
    }
    // Without the option the command is out of order: the test above can fail.
    #expect(drawnOrder(system, command, options: TextLayoutOptions()).contains { !ascends($0) })
}

/// 2 — the letters of a Hebrew or Arabic word keep their right-to-left order. **Mutation:** an override instead of
/// an embedding (CoreText); the words' levels forced 0 (portable).
@Test(arguments: System.allCases) @MainActor
private func aRightToLeftWordStillReadsRightToLeft(_ kind: System) throws {
    let system = try textSystem(kind)
    let font = system.resolveFont(FontDescriptor(size: 20))
    let word = "مرحبا"
    let alone = system.placeGlyphs(word, font: font, wrappingAt: nil, options: TextLayoutOptions(), origin: (0, 0),
                                   scaleFactor: 4)
    let ordered = system.placeGlyphs(word, font: font, wrappingAt: nil, options: on, origin: (0, 0), scaleFactor: 4)
    #expect(alone == ordered)
}

/// 3 — a plain string is ordered as the styled one is (the other path through each system).
@Test(arguments: System.allCases) @MainActor
private func thePlainPathPlacesWhatTheStyledPathPlaces(_ kind: System) throws {
    let system = try textSystem(kind)
    let font = system.resolveFont(FontDescriptor(size: 20))
    for string in hostile {
        let plain = system.placeGlyphs(string, font: font, wrappingAt: nil, options: on, origin: (0, 0), scaleFactor: 4)
        let styled = system.layOut(StyledText(string, style: TextRunStyle(font: font)), wrappingAt: nil, options: on,
                                   origin: (0, 0), scaleFactor: 4).glyphs.map(\.glyph)
        #expect(plain == styled, "\(string.debugDescription)")
    }
}

/// 4 — a string with no right-to-left and no formatting character is not touched.
/// **Mutation:** `LeftToRightWords.applies(to:)` answering true for any string.
@Test(arguments: System.allCases) @MainActor
private func aLeftToRightStringIsLaidOutAsWithoutTheOption(_ kind: System) throws {
    let system = try textSystem(kind)
    let font = system.resolveFont(FontDescriptor(size: 20))
    let string = "rm -rf /usr/local/bin AV To. 12 (x) été 漢字 👨‍👩‍👧\nsecond line"
    #expect(LeftToRightWords(string) == nil)
    for width in [nil, 60.0, 200] {
        #expect(system.placeGlyphs(string, font: font, wrappingAt: width, options: on, origin: (0, 0), scaleFactor: 2)
                == system.placeGlyphs(string, font: font, wrappingAt: width, options: TextLayoutOptions(),
                                      origin: (0, 0), scaleFactor: 2))
    }
}

/// 5 — the shaped copy keeps the string's UTF-16 indices and its graphemes, and names the right-to-left words.
/// **Mutations:** U+200B or U+200C as the substitute; a surrogate high half not counted.
@Test func theShapedCopyKeepsIndicesAndGraphemes() throws {
    for string in hostile {
        let plan = try #require(LeftToRightWords(string), "\(string.debugDescription)")
        #expect(plan.string.utf16.count == string.utf16.count)
        #expect(plan.string.count == string.count)
        #expect(!plan.string.unicodeScalars.contains { "\u{202A}\u{202E}\u{2066}\u{2069}\u{200F}".unicodeScalars.contains($0) })
    }
    #expect(LeftToRightWords(command)?.rightToLeftWords == [3..<4, 8..<9])
    #expect(LeftToRightWords("a\tא\n\u{00A0}12 𐤀x")?.rightToLeftWords == [2..<3, 8..<11])
}

/// The wrapping sweep's strings: Hebrew and Arabic words, digits, paths and punctuation a line can break at.
private func long(_ words: [String]) -> String {
    Array(repeating: words, count: 4).flatMap { $0 }.joined(separator: " ")
}

/// 6 — the line breaks do not move, at every whole width. A formatting character's own reordering is not the
/// baseline: an unterminated U+202E reverses the rest of the string without the option, so the string with controls
/// is compared with itself holding a lone U+202C, which reorders nothing. **Mutation:** U+200B as the substitute.
@Test(arguments: System.allCases) @MainActor
private func theLineBreaksAreTheSameWithAndWithoutTheOption(_ kind: System) throws {
    let system = try textSystem(kind)
    let font = system.resolveFont(FontDescriptor(size: 20))
    let words = ["rm", "א", "/usr/local/bin", "ב", "12", "a-b.c,d(e)", "مل", "x", "مرحبا،", "١٢٣"]
    for (string, baseline) in [(long(words), long(words)),
                               (long(words + ["a\u{202E}b", "\u{2068}ג"]), long(words + ["a\u{202C}b", "\u{202C}ג"]))] {
        var differing: [Int] = []
        for width in 8...600 {
            let off = system.lineRanges(baseline, font: font, wrappingAt: Double(width), options: TextLayoutOptions())
            let with = system.lineRanges(string, font: font, wrappingAt: Double(width), options: on)
            if off != with { differing.append(width) }
        }
        #expect(differing.isEmpty, "\(differing.count) widths differ, first \(differing.prefix(8))")
    }
}

/// 7 — each wrapped line draws its words in string order, the word carried over a wrap included.
@Test(arguments: System.allCases) @MainActor
private func eachWrappedLineDrawsItsWordsInStringOrder(_ kind: System) throws {
    let system = try textSystem(kind)
    for width in stride(from: 40.0, through: 200, by: 10) {
        let order = drawnOrder(system, "rm א /b ב 12 ג ד مل 34 rm", width: width, options: on)
        #expect(order.allSatisfy(ascends), "width \(width): \(order)")
    }
}

/// 8 — a truncated line's kept words are in string order too. CoreText's middle truncation is left out: it gives its
/// ellipsis the level of a removed right-to-left character, which joins the words beside it into one run (record 536,
/// carried). **Mutation:** the truncation path shaped without the option.
@Test(arguments: System.allCases) @MainActor
private func aTruncatedLineKeepsStringOrder(_ kind: System) throws {
    let system = try textSystem(kind)
    for mode in [TextTruncation.tail, .head] + (kind == .portable ? [.middle] : []) {
        let options = TextLayoutOptions(maxLines: 1, truncation: mode, leftToRightWords: true)
        for width in stride(from: 80.0, through: 260, by: 20) {
            let order = drawnOrder(system, "rm א /b ב 12 ג ד مل 34 rm ה 56", width: width, options: options)
            #expect(order.allSatisfy(ascends), "\(mode) width \(width): \(order)")
        }
    }
}

/// 9 — CoreText's caret offsets move with the words: the boundaries of the command's words rise, and "12" spans its own
/// width. One value per grapheme boundary with a control in the string. **Mutation:** the offsets taken without the
/// option.
@Test @MainActor func theCaretOffsetsFollowTheDrawnWords() throws {
    let system = CoreTextTextSystem()
    let font = system.resolveFont(FontDescriptor(size: 20))
    let offsets = system.caretOffsets(command, font: font, options: on)
    #expect(offsets.count == command.count + 1)
    let starts = [0, 3, 5, 8, 10].map { offsets[$0] }
    #expect(starts == starts.sorted(), "\(offsets)")
    #expect(offsets[12] > offsets[10] + 10, "\(offsets)")
    #expect(offsets != system.caretOffsets(command, font: font))
    let controlled = "rm \u{202E}abc"
    #expect(system.caretOffsets(controlled, font: font, options: on).count == controlled.count + 1)
}
#endif
