import CoreText
import Foundation
import MetalUITextSystem

extension Shaper {
    /// `attributed`, a string about to be typeset, changed as `TextLayoutOptions.leftToRightWords` changes it
    /// (ruling TE-BA; probe `swiftui-text-word-isolation.swift`): each bidi formatting character becomes
    /// `LeftToRightWords.inert` with its own attributes, the paragraphs run left to right, and each word holding a
    /// right-to-left character is embedded left to right. A string with neither is left alone.
    ///
    /// An embedding attribute, not isolate characters: CoreText places the same glyphs, and no index or line break moves.
    static func orderWordsLeftToRight(_ attributed: NSMutableAttributedString) {
        guard let words = LeftToRightWords(attributed.string) else { return }
        let inert = String(decoding: [LeftToRightWords.inert], as: UTF16.self)
        for (index, unit) in words.string.utf16.enumerated() where unit == LeftToRightWords.inert {
            attributed.replaceCharacters(in: NSRange(location: index, length: 1), with: inert)
        }
        var direction = CTWritingDirection.leftToRight
        let paragraph = withUnsafeMutablePointer(to: &direction) { pointer in
            var setting = CTParagraphStyleSetting(spec: .baseWritingDirection,
                                                  valueSize: MemoryLayout<CTWritingDirection>.size, value: pointer)
            return CTParagraphStyleCreate(&setting, 1)
        }
        attributed.addAttribute(NSAttributedString.Key(kCTParagraphStyleAttributeName as String), value: paragraph,
                                range: NSRange(location: 0, length: attributed.length))
        let embedding = [Int(CTWritingDirection.leftToRight.rawValue) | kCTWritingDirectionEmbedding]
        for word in words.rightToLeftWords {
            attributed.addAttribute(NSAttributedString.Key(kCTWritingDirectionAttributeName as String), value: embedding,
                                    range: NSRange(location: word.lowerBound, length: word.count))
        }
    }

    /// `string` in `font` as CoreText shapes it, under `leftToRightWords`.
    static func attributed(_ string: String, font: ResolvedFont, leftToRightWords: Bool) -> NSAttributedString {
        let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font.ctFont]
        guard leftToRightWords, LeftToRightWords.applies(to: string) else {
            return NSAttributedString(string: string, attributes: attributes)
        }
        let result = NSMutableAttributedString(string: string, attributes: attributes)
        orderWordsLeftToRight(result)
        return result
    }
}
