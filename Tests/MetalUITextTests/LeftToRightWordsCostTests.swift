#if canImport(Darwin) && canImport(CoreText)
import MetalUITestSupport
import MetalUITextSystem
import Testing
@testable import MetalUIText

// CoreText's shape miss under `leftToRightWords` over a string with no right-to-left and no formatting character
// (ruling TE-BA): the same code as with the option off, so the same allocations.

@Test @MainActor func aLeftToRightShapeMissCostsTheSameWithTheOptionOn() throws {
    let system = CoreTextTextSystem()
    let font = system.resolveFont(FontDescriptor(size: 13))
    let string = "rm -rf /usr/local/bin --force && echo 12, then wrap this line once or twice"
    let on = TextLayoutOptions(leftToRightWords: true)
    func miss(_ options: TextLayoutOptions, _ suffix: Int, _ mark: String) throws -> Int {
        let text = string + String(repeating: mark, count: suffix + 1)
        return try #require(countAllocations { _ = system.measure(text, font: font, wrappingAt: 120, options: options) })
    }
    var off = Int.max, ordered = Int.max, offStyled = Int.max, orderedStyled = Int.max
    for round in 0..<6 {
        off = min(off, try miss(TextLayoutOptions(), round, "."))
        ordered = min(ordered, try miss(on, round, ","))
        let styled = StyledText(string + String(repeating: "!", count: round), style: TextRunStyle(font: font))
        let other = StyledText(string + String(repeating: "?", count: round), style: TextRunStyle(font: font))
        offStyled = min(offStyled, try #require(countAllocations {
            _ = system.measure(styled, wrappingAt: 120, options: TextLayoutOptions())
        }))
        orderedStyled = min(orderedStyled, try #require(countAllocations {
            _ = system.measure(other, wrappingAt: 120, options: on)
        }))
    }
    #expect(ordered <= off, "plain: \(ordered) against \(off)")
    #expect(orderedStyled <= offStyled, "styled: \(orderedStyled) against \(offStyled)")
}
#endif
