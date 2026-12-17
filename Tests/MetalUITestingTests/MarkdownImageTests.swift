import MetalUI
import MetalUIMarkdown
import MetalUIScene
import MetalUITesting
import MetalUITestSupport
import Observation
import Testing

// The Markdown image hook (`BM-S`, record 503), through public API only (no `@testable`, so this file is also the compile
// guard for the new surface): a paragraph that is one image is drawn by the provider's view, whose `@State` outlives the
// stream; everything else keeps drawing alt text.

/// A provider whose view is a click-to-load card, and a log of what it was asked for.
@MainActor private final class CardProvider: MarkdownImageProvider {
    var asked: [MarkdownImage] = []
    func view(for image: MarkdownImage) -> AnyElement {
        asked.append(image)
        return AnyElement(VStack(alignment: .leading, spacing: Pixels(0)) { LoadCard(image: image) })
    }
}

/// The host's view: a button that loads on a press, its state its own.
private struct LoadCard: Component {
    let image: MarkdownImage
    @State private var loaded = false

    var content: some ElementGroup {
        Button(loaded ? "loaded \(image.alt)" : "load \(image.alt)") { loaded = true }
    }
}

@Observable @MainActor private final class ReplyModel {
    var document = MarkdownDocument()
    var source = ""
}

@MainActor private func replyWindow(_ model: ReplyModel, provider: (any MarkdownImageProvider)?, useString: Bool = false) throws -> TestWindow {
    try harnessWindow(size: sz(300, 500)) {
        VStack(alignment: .leading, spacing: Pixels(0)) {
            if useString {
                MarkdownView(model.source).markdownImageProvider(provider)
            } else {
                MarkdownView(model.document).markdownImageProvider(provider)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

@MainActor private func texts(_ window: TestWindow) throws -> [String] {
    try window.elements(role: .staticText).compactMap { $0.value ?? $0.label }
}

private let imageParagraph = "![A chart](https://example.com/chart.png \"Requests\")"

/// An image-only paragraph is replaced by the provider's view, asked with the URL, the alt text and the title; the
/// text around it stays text. Mutations: the `where image != nil` arm removed (the alt text is drawn and no button
/// exists); the title dropped from the parse (the asked title is nil).
@Test @MainActor func anImageOnlyParagraphIsDrawnByTheProvidersView() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.document = MarkdownDocument(parsing: "Before.\n\n\(imageParagraph)\n\nAfter.")
    let window = try replyWindow(model, provider: provider)
    markdownSettle(window, frames: 3)
    let wanted = MarkdownImage(url: "https://example.com/chart.png", alt: "A chart", title: "Requests")
    #expect(!provider.asked.isEmpty && provider.asked.allSatisfy { $0 == wanted }, "\(provider.asked)")
    _ = try window.element(label: "load A chart")
    let values = try texts(window)
    #expect(!values.contains("A chart"), "the alt text is the host's, not drawn beside it: \(values)")
    #expect(values.contains("Before.") && values.contains("After."), "\(values)")
}

/// With no provider an image draws its alt text, as master did, and an empty alt draws nothing.
/// Mutation: the provider consulted when nil (a crash or a card).
@Test @MainActor func withNoProviderAnImageDrawsItsAltText() throws {
    let model = ReplyModel()
    model.document = MarkdownDocument(parsing: "\(imageParagraph)\n\nSee ![the icon](https://example.com/i.png) here.")
    let window = try replyWindow(model, provider: nil)
    markdownSettle(window, frames: 3)
    let values = try texts(window)
    #expect(values == ["A chart", "See the icon here."], "\(values)")
}

/// An image in a sentence, two images in one paragraph and an image with text after it are not image-only: the provider
/// is not asked and the alt text is drawn. Mutation: the lone-image check relaxed to "starts with an image" (the first
/// two ask the provider).
@Test @MainActor func onlyAParagraphOfOneImageIsRouted() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.document = MarkdownDocument(parsing: "Look ![inline](u1) here.\n\n![one](u2) ![two](u3)\n\n![three](u4) and text\n\n![four](u5) text ![five](u6)")
    let window = try replyWindow(model, provider: provider)
    markdownSettle(window, frames: 3)
    #expect(provider.asked.isEmpty, "\(provider.asked)")
    let values = try texts(window)
    #expect(values == ["Look inline here.", "one two", "three and text", "four text five"], "\(values)")
}

/// Titles in all three delimiters, an empty alt, markup in the alt and a title with an escape.
/// Mutation: the title taken from the wrong span (an off-by-one keeps a quote).
@Test @MainActor func theImageValueCarriesUrlAltAndTitleAsParsed() {
    #expect(markdownLoneImage("![a](u)") == MarkdownImage(url: "u", alt: "a", title: nil))
    #expect(markdownLoneImage("![a](u 't')") == MarkdownImage(url: "u", alt: "a", title: "t"))
    #expect(markdownLoneImage("![a](u (t))") == MarkdownImage(url: "u", alt: "a", title: "t"))
    #expect(markdownLoneImage("![](u \"a \\\" b\")") == MarkdownImage(url: "u", alt: "", title: "a \" b"))
    #expect(markdownLoneImage("![some **bold** alt](<a b.png>)") == MarkdownImage(url: "a b.png", alt: "some bold alt", title: nil))
    #expect(markdownLoneImage("![a](u) text") == nil)
    #expect(markdownLoneImage("text ![a](u)") == nil)
    #expect(markdownLoneImage("[a](u)") == nil)
    #expect(markdownLoneImage("![a](u)![b](v)") == nil)
    #expect(markdownLoneImage("![a](u") == nil)
}

/// The host's `@State` survives the stream: after a press, appends to the paragraphs after the image and a rewrite of the
/// paragraph before it leave the card loaded. Mutation: the image block keyed by something that changes per build (the
/// card is made again, "load" returns); the provider view re-created under a new `.id`.
@Test @MainActor func theHostViewKeepsItsStateWhileTheReplyStreams() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.document = MarkdownDocument(parsing: "Intro\n\n\(imageParagraph)\n\nThe tail is")
    let window = try replyWindow(model, provider: provider)
    markdownSettle(window, frames: 3)
    try window.click(window.element(label: "load A chart"))
    markdownSettle(window, frames: 2)
    _ = try window.element(label: "loaded A chart")
    let builtBefore = provider.asked.count
    for token in 0..<12 {
        model.document.append(" token\(token)")
        markdownSettle(window, frames: 2)
    }
    model.document.append("\n\nA new paragraph.\n\n```swift\nlet x = 1\n```")
    markdownSettle(window, frames: 2)
    _ = try window.element(label: "loaded A chart")
    #expect(try texts(window).contains { $0.hasSuffix("token11") })
    // Verify mode builds a replayed frame twice, so a count of builds is not its to read (`BM-M`).
    #expect(rsVerifying || layoutMemoVerifying || provider.asked.count == builtBefore, "the image block is not built again for a token: \(builtBefore) then \(provider.asked.count)")
}

/// The same with the paragraph before the image changing (a `String` source whose earlier text is rewritten): blocks keep
/// their ordinals, so the card keeps its state. Mutation: as above.
@Test @MainActor func theHostViewKeepsItsStateWhenAnEarlierParagraphChanges() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.source = "Intro one\n\n\(imageParagraph)\n\nTail"
    let window = try replyWindow(model, provider: provider, useString: true)
    markdownSettle(window, frames: 3)
    try window.click(window.element(label: "load A chart"))
    markdownSettle(window, frames: 2)
    model.source = "Intro one rewritten and longer\n\n\(imageParagraph)\n\nTail grows"
    markdownSettle(window, frames: 3)
    _ = try window.element(label: "loaded A chart")
    #expect(try texts(window).contains("Intro one rewritten and longer"))
}

/// A block that becomes another image (another URL at the same ordinal) is another element with fresh state.
/// Mutation: the `.id(image.url)` dropped (the card stays loaded).
@Test @MainActor func anotherUrlAtTheSameOrdinalStartsFresh() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.source = "![A chart](https://a.example/1.png)"
    let window = try replyWindow(model, provider: provider, useString: true)
    markdownSettle(window, frames: 3)
    try window.click(window.element(label: "load A chart"))
    markdownSettle(window, frames: 2)
    _ = try window.element(label: "loaded A chart")
    model.source = "![A chart](https://a.example/2.png)"
    markdownSettle(window, frames: 3)
    _ = try window.element(label: "load A chart")
}

/// A line still being typed is text, and becomes the card when its closing parenthesis arrives.
@Test @MainActor func anImageStreamsInAsTextThenBecomesTheCard() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.document = MarkdownDocument(parsing: "![A chart](https://exa")
    let window = try replyWindow(model, provider: provider)
    markdownSettle(window, frames: 3)
    #expect(provider.asked.isEmpty)
    #expect(try texts(window) == ["![A chart](https://exa"])
    model.document.append("mple.com/c.png)")
    markdownSettle(window, frames: 3)
    _ = try window.element(label: "load A chart")
    #expect(!provider.asked.isEmpty)
}

/// An image-only paragraph in a list item and in a block quote reaches the provider too, through the nested blocks.
/// Mutation: the provider not threaded into `MarkdownList`/`MarkdownQuote` (no card).
@Test @MainActor func nestedBlocksReachTheProvider() throws {
    let provider = CardProvider()
    let model = ReplyModel()
    model.document = MarkdownDocument(parsing: "- item\n\n  ![in list](u1)\n\n> ![in quote](u2)")
    let window = try replyWindow(model, provider: provider)
    markdownSettle(window, frames: 3)
    _ = try window.element(label: "load in list")
    _ = try window.element(label: "load in quote")
}

/// Another provider instance redraws the block; the same instance does not; `MarkdownBlockView` too.
/// Mutation: the identity left out of `==` (the view stays equal, the second provider is never asked).
@Test @MainActor func theProviderIsComparedByIdentity() throws {
    let a = CardProvider(), b = CardProvider()
    let document = MarkdownDocument(parsing: "x\n\n\(imageParagraph)")
    let viewA = MarkdownView(document).markdownImageProvider(a)
    #expect(viewA == MarkdownView(document).markdownImageProvider(a))
    #expect(viewA != MarkdownView(document).markdownImageProvider(b))
    #expect(viewA != MarkdownView(document))
    let block = document.blocks[1]
    let blockA = MarkdownBlockView(block).markdownImageProvider(a)
    #expect(blockA == MarkdownBlockView(block).markdownImageProvider(a))
    #expect(blockA != MarkdownBlockView(block).markdownImageProvider(b))

    let model = ReplyModel()
    model.document = document
    var current: CardProvider = a
    let window = try harnessWindow(size: sz(300, 300)) {
        VStack { MarkdownView(model.document).markdownImageProvider(current) }
    }
    markdownSettle(window, frames: 3)
    #expect(!a.asked.isEmpty && b.asked.isEmpty)
    let builtByA = a.asked.count
    current = b
    markdownSettle(window, frames: 3)
    #expect(!b.asked.isEmpty, "the second provider was never asked")
    #expect(a.asked.count == builtByA, "the first provider is not asked again")
}

/// A `MarkdownBlockView` in an app's own stack takes the provider too.
@Test @MainActor func aBlockViewDrawsTheProvidersView() throws {
    let provider = CardProvider()
    let document = MarkdownDocument(parsing: imageParagraph)
    let window = try harnessWindow(size: sz(300, 200)) {
        VStack { MarkdownBlockView(document.blocks[0]).markdownImageProvider(provider) }
    }
    markdownSettle(window, frames: 3)
    _ = try window.element(label: "load A chart")
}
