import Testing
import Metal
import MetalUICore
import MetalUIPlatform
import MetalUIText
import MetalUITextSystem
@testable import MetalUI

// `MD-AB`: highlights on right-to-left and mixed lines, on the CoreText system (real bidi layout and system Hebrew).

private let hebrew1 = "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", hebrew2 = "\u{5E2}\u{5D5}\u{5DC}\u{5DD}"

@MainActor
private func scene(_ text: String, token: String) throws -> Scene {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let (w, _) = try makeFakeWindow(device: device, size: 300) {
        Box {
            TextEditor("", text: .constant(text)).textEditorHighlights { text in
                guard let range = text.range(of: token) else { return [] }
                return [TextEditorHighlight(range, foreground: Color(hex: 0x00FF00), background: Color(hex: 0x0000FF))]
            }
        }
    }
    w.drawFrameIfNeeded()
    return w.lastScene
}

private func isInk(_ glyph: MUIGlyph) -> Bool { abs(glyph.color.h - 1 / 3) < 0.01 && glyph.color.s > 0.9 }
private func isFill(_ rect: MUIRect) -> Bool { abs(rect.background.h - 2 / 3) < 0.01 && rect.background.a > 0.9 }

@Test(arguments: [
    "\(hebrew1) {{tik}} \(hebrew2)",
    "abc {{\(hebrew1)}} def",
    "\(hebrew1) \(hebrew2) {{xyz}}"
])
@MainActor func aRightToLeftLineIsNeverMiscolouredOnCoreText(line: String) throws {
    let scene = try scene(line + "\n{{tok}}", token: "{{tok}}")
    // `highlightsFollow...`: the closure finds the first `{{tok}}`; with the token only on the second line, it is that line's.
    let ink = scene.glyphs.filter(isInk), fills = scene.rects.filter(isFill)
    let top = scene.glyphs.map { $0.bounds.origin.y }.min() ?? 0
    #expect(ink.count == 7, "only the left-to-right line's token is coloured, got \(ink.count)")
    #expect(fills.count == 1)
    #expect(ink.allSatisfy { $0.bounds.origin.y > top + 5 }, "and it is on the second line")
}
