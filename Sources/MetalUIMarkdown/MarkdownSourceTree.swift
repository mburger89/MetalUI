// The Markdown source tree (ruling BM-N): the same block structure as `MarkdownDocument`, with every block's
// byte range in the text and the list items kept as nodes. A separate entry point over the same parser: the
// streaming path (`MarkdownDocument.append`) records nothing and costs what it did.

/// One block of a Markdown text with the bytes it occupies: what an editor needs to write untouched blocks
/// back byte for byte.
///
/// The structure is the one `MarkdownDocument` reads (CommonMark 0.31 as cmark-gfm parses it, with GFM
/// tables), with two differences: a list's items are nodes, and a list item may be a GFM task item (`BM-N`).
/// A block quote's and a list item's children are their blocks; a list's children are its items.
public struct MarkdownSourceNode: Hashable, Sendable {
    /// What the node is.
    public enum Kind: Hashable, Sendable {
        /// A paragraph: its raw inline Markdown, as `MarkdownBlock.Kind.paragraph`.
        case paragraph(String)
        /// An ATX or setext heading of `level` 1 through 6, with its raw inline text.
        case heading(level: Int, text: String)
        /// A fenced or indented code block, as `MarkdownBlock.Kind.codeBlock`.
        case codeBlock(language: String?, code: String, isClosed: Bool)
        /// A block quote; its children are the quote's blocks.
        case blockQuote
        /// A bullet or ordered list; its children are its ``listItem(task:)`` nodes. `start` is the first
        /// item's number (1 for a bullet list); `tight` is false when a blank line separates items or the
        /// blocks of an item.
        case list(ordered: Bool, start: Int, tight: Bool)
        /// One item of a list; its children are the item's blocks. `task` is nil for an ordinary item, false
        /// for a GFM task item written `[ ]`, true for `[x]` or `[X]`. The box is followed by a space, a tab or
        /// the end of the item's text (`- [ ]` is a task with no text) and sits at the start of the item's first
        /// paragraph, whose text does not include it.
        case listItem(task: Bool?)
        /// A thematic break (`---`, `***`, `___`).
        case thematicBreak
        /// A GFM table, as `MarkdownBlock.Kind.table`.
        case table(alignments: [MarkdownTableAlignment], header: [String], rows: [[String]])
    }

    /// What the node is.
    public var kind: Kind
    /// UTF-8 byte offsets into the parsed text: whole lines, line terminators included. Siblings ascend and
    /// never overlap, a child lies inside its parent, and the blank lines between siblings belong to neither.
    /// A block that starts on a line a container opened (`- a`, `> a`) starts at that line's first byte.
    public var range: Range<Int>
    /// The node's blocks (a quote or item) or items (a list); empty for every other kind.
    public var children: [MarkdownSourceNode]

    /// Creates a node.
    public init(kind: Kind, range: Range<Int>, children: [MarkdownSourceNode] = []) {
        self.kind = kind
        self.range = range
        self.children = children
    }
}

extension MarkdownDocument {
    /// The blocks of `text` as a tree of nodes with their byte ranges (`BM-N`).
    ///
    /// Dropping the ranges and the item nodes gives `MarkdownDocument(parsing: text).blocks`, except that a
    /// task item's paragraph text has lost its box. The whole text is parsed once; use ``append(_:)`` for
    /// text that grows.
    public static func sourceTree(parsing text: String) -> [MarkdownSourceNode] {
        var parser = BlockParser(bytes: Array(text.utf8))
        parser.records = true
        parser.ends = [0]
        parser.run()
        return parser.sourceChildren(of: 0)
    }
}

extension BlockParser {
    func sourceChildren(of parent: Int) -> [MarkdownSourceNode] {
        var result: [MarkdownSourceNode] = []
        var child = nodes[parent].firstChild
        while child >= 0 {
            result.append(sourceNode(child))
            child = nodes[child].next
        }
        return result
    }

    func sourceNode(_ n: Int) -> MarkdownSourceNode {
        let node = nodes[n]
        let range = node.startOffset..<max(ends[n], node.startOffset)
        switch node.kind {
        case .blockQuote:
            return MarkdownSourceNode(kind: .blockQuote, range: range, children: sourceChildren(of: n))
        case .list:
            return MarkdownSourceNode(kind: .list(ordered: node.ordered, start: node.start, tight: node.tight),
                                      range: range, children: sourceChildren(of: n))
        case .item:
            var children = sourceChildren(of: n)
            var task: Bool?
            if node.firstChild >= 0, nodes[node.firstChild].kind == .paragraph, let box = taskBox(in: node.firstChild) {
                task = box.checked
                children[0].kind = .paragraph(Self.string(nodes[node.firstChild].content[box.textStart..<box.textEnd]))
            }
            return MarkdownSourceNode(kind: .listItem(task: task), range: range, children: children)
        case .document:
            return MarkdownSourceNode(kind: .paragraph(""), range: range)
        case .paragraph, .heading, .code, .thematicBreak, .table:
            let kind: MarkdownSourceNode.Kind
            switch self.kind(of: n) {
            case .paragraph(let text): kind = .paragraph(text)
            case .heading(let level, let text): kind = .heading(level: level, text: text)
            case .codeBlock(let language, let code, let isClosed):
                kind = .codeBlock(language: language, code: code, isClosed: isClosed)
            case .thematicBreak: kind = .thematicBreak
            case .table(let alignments, let header, let rows): kind = .table(alignments: alignments, header: header, rows: rows)
            case .blockQuote, .list: kind = .blockQuote  // not reachable: handled above
            }
            return MarkdownSourceNode(kind: kind, range: range)
        }
    }

    /// The task box at the start of paragraph `p`'s text (`[ ]`, `[x]` or `[X]` followed by a space, a tab or the
    /// end of the paragraph),
    /// and where the paragraph's text continues once the box and the whitespace after it are gone.
    func taskBox(in p: Int) -> (checked: Bool, textStart: Int, textEnd: Int)? {
        let content = nodes[p].content
        var end = content.count
        while end > 0, content[end - 1] == 10 || content[end - 1] == 32 || content[end - 1] == 9 { end -= 1 }
        guard end >= 3, content[0] == 91, content[2] == 93 else { return nil }
        let mark = content[1]
        guard mark == 32 || mark == 120 || mark == 88 else { return nil }
        // the box ends the paragraph (`- [ ]`, trailing whitespace included): a task with no text
        if end == 3 { return (mark != 32, 3, 3) }
        guard content[3] == 32 || content[3] == 9 else { return nil }
        var start = 4
        while start < end, content[start] == 32 || content[start] == 9 { start += 1 }
        if start < end, content[start] == 10 { start += 1 }
        return (mark != 32, start, end)
    }
}
