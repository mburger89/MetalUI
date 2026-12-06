// The inline parser's result as public values (ruling BM-N). The parser itself (`MarkdownInline.swift`) is the
// one `Text` renders with: moved here from MetalUI because it imports nothing, so a UI-free library can read
// inline Markdown the way `Text` does.

/// One run of inline Markdown: its text and the attributes the Markdown gave it.
///
/// What `Text("...")` shows for the same source, run for run: SwiftUI's inline grammar (CommonMark's inline
/// syntax with strikethrough and extended autolinks, whitespace kept as written), not a block parse.
public struct MarkdownInlineRun: Hashable, Sendable {
    /// The run's text, with its markup removed.
    public var text: String
    /// Bold (`**a**`, `__a__`).
    public var bold: Bool
    /// Italic (`*a*`, `_a_`).
    public var italic: Bool
    /// Struck through (`~~a~~`).
    public var strikethrough: Bool
    /// Inline code (`` `a` ``).
    public var code: Bool
    /// A link's destination as `URL.absoluteString` would print it, or nil when the run is not a link.
    public var link: String?

    /// Creates a run.
    public init(text: String, bold: Bool = false, italic: Bool = false, strikethrough: Bool = false,
                code: Bool = false, link: String? = nil) {
        self.text = text
        self.bold = bold
        self.italic = italic
        self.strikethrough = strikethrough
        self.code = code
        self.link = link
    }
}

/// `source` parsed as inline Markdown: the runs `Text` shows for it, in order, neighbours with equal
/// attributes joined and empty runs dropped (`BM-N`).
public func markdownInlineRuns(_ source: String) -> [MarkdownInlineRun] {
    parseInlineMarkdown(source).map {
        MarkdownInlineRun(text: $0.text, bold: $0.bold, italic: $0.italic, strikethrough: $0.strikethrough,
                          code: $0.code, link: $0.link)
    }
}
