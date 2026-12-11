import MetalUICore
import MetalUIMarkdown

/// Draws the images of a Markdown document: set one with ``MarkdownView/markdownImageProvider(_:)`` (`BM-S`).
///
/// A paragraph that is only an image (`![alt](url "title")`, nothing else in the paragraph) is replaced by the
/// view `view(for:)` returns. The view is an ordinary component: its `@State` lives as long as the image's
/// block does, so a click-to-load card that has loaded stays loaded while the reply streams on, and while an
/// earlier paragraph changes. An image inside a sentence, two images in one paragraph and an image in a heading
/// or a table cell still draw their alt text: routing them would cost every paragraph a parse and an inline
/// layout seam, and a picture in a line of text has no SwiftUI shape to follow.
///
/// The view holds the provider strongly and compares it **by identity** (as ``MarkdownCodeHighlighter``): keep
/// one instance, and give the view another to change what is drawn. `view(for:)` runs while the block is built,
/// once per change of that block or of the provider, never on a frame where nothing changed, so it must be a
/// pure read of its argument. The view is returned as an ``AnyElement``, which wraps an `Element`: write
/// `AnyElement(VStack { ImageCard(image) })` for your own component. Return the same view type for every image to keep state across a change of the
/// image's URL in one block; a different type is a different element with fresh state. The block is keyed by the
/// URL, so a block that becomes another image starts fresh.
///
/// Accessibility is the returned view's own: nothing is added around it, so give the view an accessibility label
/// (for example `image.alt`); an image view with none is silent, as in SwiftUI. MetalUI-only.
public protocol MarkdownImageProvider: AnyObject {
    /// The view that draws `image`.
    @MainActor func view(for image: MarkdownImage) -> AnyElement
}

/// A provider's identity, `nil` for none: the view compares providers by instance.
func markdownImageProviderIdentity(_ provider: (any MarkdownImageProvider)?) -> ObjectIdentifier? {
    guard let provider else { return nil }
    return ObjectIdentifier(provider)
}

/// The image `block` consists of when a provider is set to draw it: a paragraph of one image and nothing else.
/// `nil` without a provider, so a document with none never pays for the parse.
func markdownLoneImage(of block: MarkdownBlock, provider: (any MarkdownImageProvider)?) -> MarkdownImage? {
    guard provider != nil, case .paragraph(let text) = block.kind else { return nil }
    return MetalUIMarkdown.markdownLoneImage(text)
}

/// A paragraph that is one image, drawn by the provider's view (`BM-S`). Its own component so the provider's
/// view sits one level below it and keeps its `@State` for as long as the block's ordinal and the image's URL
/// do; the URL is the view's explicit identity.
struct MarkdownImageBlock: Component, ProposalElementGroup {
    let provider: (any MarkdownImageProvider)?
    let image: MarkdownImage?

    var content: some ProposalElementGroup {
        if let provider, let image {
            LegacyContent(provider.view(for: image)).id(image.url)
        }
    }
}
