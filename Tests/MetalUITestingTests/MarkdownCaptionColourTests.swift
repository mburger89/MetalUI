import Testing
@testable import MetalUI
import MetalUICore
import MetalUIScene
import MetalUITesting

// `MarkdownTheme.codeCaptionForeground` (`BM-W`, record 551): the colour of a fence's language caption and of its copy
// button's icon.

private let green = Color(red: 0, green: 1, blue: 0)

/// A fence at the top level, one in a list item and one in a block quote, each captioned "swift", with a copy button.
private let fences = """
```swift
a
```

- item

  ```swift
  b
  ```

> ```swift
> c
> ```
"""

@MainActor private func captionTheme(_ colour: Color?) -> MarkdownTheme {
    var theme = MarkdownTheme()
    theme.showsCodeCopyButton = true
    theme.codeCaptionForeground = colour
    return theme
}

@MainActor private func captionWindow(_ model: MarkdownTranscriptModel) throws -> TestWindow {
    let window = try markdownTranscript(model, size: sz(300, 600))
    markdownSettle(window, frames: 3)
    window.window.testingDisablesLinkTime = true
    return window
}

@MainActor private func captionWindow(_ colour: Color?) throws -> TestWindow {
    let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: fences)])
    model.theme = captionTheme(colour)
    return try captionWindow(model)
}

/// The glyphs drawn pure green (only a caption can be).
@MainActor private func greenGlyphs(_ window: TestWindow) -> Int {
    window.allGlyphs.filter { abs($0.color.h - 1.0 / 3) < 0.001 && $0.color.s > 0.99 }.count
}

/// The colour of each copy button's icon: the most opaque texel of its raster, unpremultiplied, as "r,g,b".
@MainActor private func iconColours(_ window: TestWindow) throws -> [String] {
    let buttons = try window.elements(where: { $0.label == "Copy code" || $0.label == "Copied" })
        .sorted { $0.frame.origin.y.value < $1.frame.origin.y.value }
    return try buttons.map { button in
        let image = try #require(window.images(in: button).first)
        let pixels = window.scene.textures[Int(image.texture)].pixels
        var best = 0
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] > pixels[best + 3] { best = i }
        let alpha = max(Int(pixels[best + 3]), 1)
        return (0..<3).map { String(min(255, Int(pixels[best + $0]) * 255 / alpha)) }.joined(separator: ",")
    }
}

/// **BM-W, test 1.** A set colour reaches the caption of every fence, the ones in a list and in a quote included.
@Test @MainActor func theCaptionColourReachesEveryFencesLanguageLabel() throws {
    #expect(greenGlyphs(try captionWindow(nil)) == 0)
    #expect(greenGlyphs(try captionWindow(green)) == 3 * "swift".count)
}

/// **BM-W, test 2.** A set colour reaches the copy icon, and the checkmark after a press, nested fences included.
@Test @MainActor func theCaptionColourReachesTheCopyIconAndTheCheckmark() throws {
    let window = try captionWindow(green)
    #expect(try iconColours(window) == Array(repeating: "0,255,0", count: 3))
    for label in 0..<3 {
        let buttons = try window.elements(where: { $0.label == "Copy code" })
            .sorted { $0.frame.origin.y.value < $1.frame.origin.y.value }
        try window.click(try #require(buttons.first))
        markdownSettle(window, frames: 2)
        #expect(try window.elements(where: { $0.label == "Copied" }).count == label + 1)
    }
    #expect(try iconColours(window) == Array(repeating: "0,255,0", count: 3))
}

/// **BM-W, test 3.** `nil`, the default, draws exactly what `.secondary` draws: every glyph colour and icon.
@Test @MainActor func noCaptionColourIsSecondary() throws {
    #expect(MarkdownTheme().codeCaptionForeground == nil)
    let unset = try captionWindow(nil), secondary = try captionWindow(.secondary), other = try captionWindow(green)
    let colours = { (window: TestWindow) in window.allGlyphs.map { [$0.color.h, $0.color.s, $0.color.l, $0.color.a] } }
    #expect(colours(unset) == colours(secondary))
    #expect(colours(unset) != colours(other))
    #expect(try iconColours(unset) == iconColours(secondary))
    #expect(try iconColours(unset) != iconColours(other))
}

/// **BM-W, test 4.** The colour changed on a drawn transcript redraws the captions and icons: the theme is part of every
/// equatable block's `==`.
@Test @MainActor func changingTheCaptionColourRedrawsSettledFences() throws {
    let model = MarkdownTranscriptModel(documents: [MarkdownDocument(parsing: fences)])
    model.theme = captionTheme(nil)
    let window = try captionWindow(model)
    model.theme = captionTheme(green)
    markdownSettle(window, frames: 3)
    #expect(greenGlyphs(window) == 3 * "swift".count)
    #expect(try iconColours(window) == Array(repeating: "0,255,0", count: 3))
}
