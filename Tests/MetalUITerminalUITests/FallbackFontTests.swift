import Foundation
import MetalUIPortableText
import MetalUIScene
import MetalUITextSystem
import Testing
@testable import MetalUITerminalUI
#if os(macOS)
import MetalUIText
#endif

/// A 1.1 KB TrueType font, made for these tests (CC0): "MetalUI Test Symbols", 600/1000 advance, covering only
/// U+E0A0 (a tall box) and U+F0001 (a short box), as base64 so no test font joins `Tests/Fonts` (whose directory
/// scan test lists it). Made with fontTools' `FontBuilder`; the script is in record 464.
private let symbolsBase64 = [
    "AAEAAAAKAIAAAwAgT1MvMiWAWfMAAAEoAAAAYGNtYXAAO6K5AAABkAAAAGRnbHlmoq4UQQAAAfwAAABOaGVhZC+tGYQAAACsAAAA",
    "NmhoZWEEsgJaAAAA5AAAACRobXR4AlgAAAAAAYgAAAAIbG9jYQAaADQAAAH0AAAACG1heHAABQAGAAABCAAAACBuYW1lYu17JgAA",
    "AkwAAAHmcG9zdIVSEhMAAAQ0AAAAOAABAAAAAQAA1pkjrV8PPPUAAQPoAAAAAOc5avQAAAAA5zlq9AAyAAAB9AK8AAAAAwACAAAA",
    "AAAAAAEAAAMg/zgAAAJYAAAAyAGQAAEAAAAAAAAAAAAAAAAAAAABAAEAAAADAAQAAQAAAAAAAgAAAAAAAAAAAAAAAAAAAAAAAwJY",
    "AZAABQAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAEgAAAAQAAAAAAAAAPz8/PwAA4KD//wMg/zgAAAMgAMgA",
    "AAAAAAAAAAAAAAAAAAAgAAACWAAAAAAAAAAAAAMAAAADAAAAHAADAAEAAAAcAAMACgAAADwABAAgAAAABAAEAAEAAOCg//8AAOCg",
    "//8fYQABAAAAAAAMAAAAAAAoAAAAAAAAAAIAAOCgAADgoAAAAAEADwABAA8AAQAAAAIAAAANABoAJwABADIAAAHCArwAAwAAMxEh",
    "ETIBkAK8/UQAAAEAZAAAAfQCvAADAAAzESERZAGQArz9RAAAAQBkAAAB9AFeAAMAADMRIRFkAZABXv6iAAAAAAAADACWAAEAAAAA",
    "AAEAFAAAAAEAAAAAAAIABwAUAAEAAAAAAAMAGgAbAAEAAAAAAAQAFAAAAAEAAAAAAAYAGgAbAAEAAAAAAA0AOwA1AAMAAQQJAAEA",
    "KABwAAMAAQQJAAIADgCYAAMAAQQJAAMANACmAAMAAQQJAAQAKABwAAMAAQQJAAYANACmAAMAAQQJAA0AdgDaTWV0YWxVSSBUZXN0",
    "IFN5bWJvbHNSZWd1bGFyTWV0YWxVSVRlc3RTeW1ib2xzLVJlZ3VsYXJQdWJsaWMgZG9tYWluIHRlc3QgZm9udCBtYWRlIGZvciBN",
    "ZXRhbFVJJ3MgdGVzdHMgKENDMCAxLjApLgBNAGUAdABhAGwAVQBJACAAVABlAHMAdAAgAFMAeQBtAGIAbwBsAHMAUgBlAGcAdQBs",
    "AGEAcgBNAGUAdABhAGwAVQBJAFQAZQBzAHQAUwB5AG0AYgBvAGwAcwAtAFIAZQBnAHUAbABhAHIAUAB1AGIAbABpAGMAIABkAG8A",
    "bQBhAGkAbgAgAHQAZQBzAHQAIABmAG8AbgB0ACAAbQBhAGQAZQAgAGYAbwByACAATQBlAHQAYQBsAFUASQAnAHMAIAB0AGUAcwB0",
    "AHMAIAAoAEMAQwAwACAAMQAuADAAKQAuAAAAAgAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAADAAABAgEDB3VuaUUwQTAH",
    "dTFGMDAwMQ=="
].joined()
private let symbolsBytes = [UInt8](Data(base64Encoded: symbolsBase64) ?? Data())
private let symbolsPostScript = "MetalUITestSymbols-Regular"

@MainActor private func systems() -> [(String, any TextSystem)] {
    var out: [(String, any TextSystem)] = [("portable", portableSystem())]
    #if os(macOS)
    out.append(("coretext", CoreTextTextSystem()))
    #endif
    return out
}

@MainActor private func cache(_ system: any TextSystem, fallback: [TerminalFallbackFont]) -> TerminalGlyphCache {
    TerminalGlyphCache(system: system, family: system is PortableTextSystem ? nil : "Menlo", size: 14, scale: 1,
                       fallbackFonts: fallback)
}

@MainActor private func fontNames(_ cache: TerminalGlyphCache, _ text: String) -> [String] {
    guard case .glyphs(let index) = cache.drawing(for: ArraySlice(Array(text.utf8)), bold: false, italic: false)
    else { return ["not glyphs"] }
    return cache.glyphs(at: index).map { $0.key.font.postScriptName }
}

@MainActor @Test(arguments: [0, 1]) func aMissingPrivateUseCodePointDrawsFromTheSuppliedFont(which: Int) throws {
    let all = systems()
    guard which < all.count else { return }
    let c = cache(all[which].1, fallback: [TerminalFallbackFont(data: symbolsBytes)])
    #expect(fontNames(c, "\u{E0A0}") == [symbolsPostScript], "the supplied font drew it (\(all[which].0))")
    #expect(fontNames(c, "\u{F0001}") == [symbolsPostScript])
    #expect(c.fallbackFontsLoaded == 1, "one font, registered once")
    #expect(c.fallbackClusters == 2)
}

@MainActor @Test(arguments: [0, 1]) func aCodePointThePrimaryFontHasStillDrawsFromThePrimary(which: Int) {
    let all = systems()
    guard which < all.count else { return }
    let c = cache(all[which].1, fallback: [TerminalFallbackFont(data: symbolsBytes)])
    let names = fontNames(c, "A")
    #expect(names.count == 1 && names[0] != symbolsPostScript)
    #expect(c.fallbackFontsLoaded == 0, "covered text never loads the font")
    #expect(c.fallbackClusters == 0)
}

@MainActor @Test(arguments: [0, 1]) func withNoSuppliedFontAMissingGlyphIsMastersMissingGlyph(which: Int) {
    let all = systems()
    guard which < all.count else { return }
    let c = cache(all[which].1, fallback: [])
    #expect(!fontNames(c, "\u{E0A0}").contains(symbolsPostScript))
    #expect(c.fallbackFontsLoaded == 0 && c.fallbackClusters == 0)
}

@MainActor @Test(arguments: [0, 1]) func aSuppliedFontIsLoadedOnceAndOnlyWhenNeeded(which: Int) throws {
    let all = systems()
    guard which < all.count else { return }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("metalui-symbols-\(UUID()).ttf")
    try Data(symbolsBytes).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let c = cache(all[which].1, fallback: [TerminalFallbackFont(contentsOf: url), TerminalFallbackFont(data: symbolsBytes)])
    _ = fontNames(c, "x")
    try FileManager.default.removeItem(at: url)  // a covered cluster never needed it
    #expect(c.fallbackFontsLoaded == 0)
    #expect(fontNames(c, "\u{E0A0}") == [symbolsPostScript], "the unreadable first source is skipped, the second draws")
    #expect(c.fallbackFontsLoaded == 1)
    // The first font's file is gone, the second font is the same bytes: it draws, and nothing loads again.
    let loaded = c.fallbackFontsLoaded
    _ = fontNames(c, "\u{F0001}")
    #expect(c.fallbackFontsLoaded == loaded)
}

@MainActor @Test(arguments: [0, 1]) func theGlyphIsOnThePrimaryFontsBaselineAndAnUnfoundOneStaysMissing(which: Int) {
    let all = systems()
    guard which < all.count else { return }
    let c = cache(all[which].1, fallback: [TerminalFallbackFont(data: symbolsBytes)])
    guard case .glyphs(let m) = c.drawing(for: ArraySlice(Array("M".utf8)), bold: false, italic: false),
          case .glyphs(let s) = c.drawing(for: ArraySlice(Array("\u{E0A0}".utf8)), bold: false, italic: false)
    else { Issue.record("not glyphs"); return }
    #expect(c.glyphs(at: s)[0].baselineY == c.glyphs(at: m)[0].baselineY)
    #expect(!fontNames(c, "\u{E0A1}").contains(symbolsPostScript), "a code point no supplied font has stays missing")
}

@MainActor @Test(arguments: [0, 1]) func steadyAsciiShapesNothingAndAllocatesNoMoreWithOrWithoutAFont(which: Int) {
    let all = systems()
    guard which < all.count else { return }
    let plain = cache(all[which].1, fallback: []), supplied = cache(all[which].1, fallback: [TerminalFallbackFont(data: symbolsBytes)])
    for c in [plain, supplied] { for _ in 0..<2 { for b in UInt8(0x21)..<0x7F { _ = c.drawing(for: [b], bold: false, italic: false) } } }
    let before = (plain.shapedClusters, supplied.shapedClusters)
    for c in [plain, supplied] { for b in UInt8(0x21)..<0x7F { _ = c.drawing(for: [b], bold: false, italic: false) } }
    #expect(plain.shapedClusters == before.0 && supplied.shapedClusters == before.1, "a warm frame shapes nothing")
    #expect(plain.shapedClusters == supplied.shapedClusters, "the same lookups with or without a font")
    #expect(supplied.fallbackFontsLoaded == 0 && supplied.fallbackClusters == 0)
}

@MainActor @Test func theFallbackListIsPartOfThePalettesEquality() {
    let a = TerminalFallbackFont(data: [1, 2]), same = TerminalFallbackFont(data: [1, 2])
    #expect(a == same)
    #expect(a != TerminalFallbackFont(data: [1, 3]))
    var withFont = TerminalPalette.xterm
    withFont.fallbackFonts = [a]
    let copy = withFont
    #expect(withFont != TerminalPalette.xterm && withFont == copy)
}
