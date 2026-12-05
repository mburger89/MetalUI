import Testing
@testable import MetalUI

// The Markdown source tree and the public inline runs (ruling BM-N): the tree is the block structure plus
// byte ranges and item nodes, the streaming path costs what it did, and `markdownInlineRuns` is the parser
// `Text` renders with.

/// Block-structure fixtures covering every block kind, nesting, laziness, tables and the half-typed shapes.
private let fixtures: [String] = [
    "", "\n\n", "a", "a\nb", "a\n\nb", "  a  \n\n\n  b\n", "# a\n## b\n\ntext", "a\n===\n\nb\n---\n\nc",
    "```swift\nlet a = 1\n```\n", "```\nunclosed\n\nmore", "```\nunclosed\n\n\n", "~~~\na\n~~~\nafter", "    indented\n    more\n\nx",
    "> a\n> b\n\nc", "> a\nlazy\n\nc", ">\n> a\n>\n", "> > deep\n> back\n\n> next",
    "- a\n- b\n- c", "- a\n\n- b\n", "1. a\n2. b\n\ntext", "3) a\n4) b", "- a\n  - b\n    - c\n- d",
    "- a\n\n  b\n- c", "- a\n  ```\n  code\n  ```\n- b", "-\n- b", "- a\n\n\n- b", "- a\n  lazy\nlazy2\n\nx",
    "* a\n+ b\n- c", "---\n***\n___", "a\n---\nb", "- a\n---\n- b",
    "|a|b|\n|-|-|\n|1|2|\n|3|4|\n\nafter", "x\n|a|b|\n|:-|-:|\n|1|2|", "a | b\n--|--\nc | d",
    "> - a\n>   b\n> - c\n\n1. > q\n   > r", "- > a\n  > b\n- c", "text\n- list after text\n\n# h\n> q\n\n```\nc\n```\n---\n",
    "a\r\nb\r\n\r\n- c\r\n- d\r\n", "# h\r\n\r\n```\r\nx\r\n```\r\n", "- a\r\n\r\n- b", "x   \n   \ny",
    "\t- tab item\n\t\tnested", "- [ ] a\n- [x] b\n- [X] c\n- d"
]

/// The 13 line kinds the block-parser suites draw their exhaustive corpus from, every three-line source.
private let lineKinds = ["# a", "a", "", "- a", "1. a", "  - a", "> a", "```", "    a", "---", "===", "|a|b|", "|-|-|"]

private let corpus: [String] = {
    var result: [[String]] = [[]]
    for _ in 0..<3 { result = result.flatMap { prefix in lineKinds.map { prefix + [$0] } } }
    return result.map { $0.joined(separator: "\n") }
}()

private func crlf(_ text: String) -> String { text.split(separator: "\n", omittingEmptySubsequences: false).joined(separator: "\r\n") }

/// The tree with its ranges and item nodes dropped: what `MarkdownDocument.blocks` should be.
private func blocks(_ nodes: [MarkdownSourceNode]) -> [MarkdownBlock] {
    nodes.enumerated().map { index, node in
        let kind: MarkdownBlock.Kind
        switch node.kind {
        case .paragraph(let text): kind = .paragraph(text)
        case .heading(let level, let text): kind = .heading(level: level, text: text)
        case .codeBlock(let language, let code, let isClosed): kind = .codeBlock(language: language, code: code, isClosed: isClosed)
        case .blockQuote: kind = .blockQuote(blocks(node.children))
        case .list(let ordered, let start, let tight):
            kind = .list(ordered: ordered, start: start, tight: tight, items: node.children.map { blocks($0.children) })
        case .listItem: kind = .paragraph("")  // never reached: a list's items are consumed above
        case .thematicBreak: kind = .thematicBreak
        case .table(let alignments, let header, let rows): kind = .table(alignments: alignments, header: header, rows: rows)
        }
        return MarkdownBlock(id: index, kind: kind)
    }
}

/// Every node with its depth, parents before children.
private func walk(_ nodes: [MarkdownSourceNode], _ visit: (MarkdownSourceNode) -> Void) {
    for node in nodes {
        visit(node)
        walk(node.children, visit)
    }
}

@Suite struct MarkdownSourceTreeTests {
    /// Reddens when a kind is mapped wrongly, an item node is lost from a list, or the tree's blocks differ
    /// from the streaming parser's for any of the fixtures or the 2,197 three-line sources.
    @Test func theTreeEqualsTheBlocks() {
        var wrong: [String] = []
        for source in fixtures.filter({ !$0.contains("[") }) + corpus {
            let tree = blocks(MarkdownDocument.sourceTree(parsing: source))
            if tree != MarkdownDocument(parsing: source).blocks { wrong.append(source.debugDescription) }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")
    }

    @Test func aListsChildrenAreItsItemsAndAnItemsAreItsBlocks() {
        let tree = MarkdownDocument.sourceTree(parsing: "- a\n- b\n  > q\n")
        #expect(tree.count == 1)
        guard case .list(false, 1, true) = tree[0].kind else { Issue.record("not a tight bullet list: \(tree[0].kind)"); return }
        #expect(tree[0].children.map(\.kind) == [.listItem(task: nil), .listItem(task: nil)])
        #expect(tree[0].children[0].children.map(\.kind) == [.paragraph("a")])
        #expect(tree[0].children[1].children.map(\.kind) == [.paragraph("b"), .blockQuote])
        #expect(tree[0].children[1].children[1].children.map(\.kind) == [.paragraph("q")])
    }

    /// Ranges, written out: whole lines with their terminators, the blank lines between siblings in neither.
    @Test func rangesAreTheLinesABlockOccupies() {
        func ranges(_ text: String) -> [Range<Int>] { MarkdownDocument.sourceTree(parsing: text).map(\.range) }
        #expect(ranges("a\nb\n\nc\n") == [0..<4, 5..<7])
        #expect(ranges("# h\n\n\n---") == [0..<4, 6..<9])
        #expect(ranges("```\nx\n\ny\n```\nz") == [0..<13, 13..<14])
        #expect(ranges("```\nx\n\n\n") == [0..<6])  // an unclosed fence stops at its last non-blank line
        #expect(ranges("a\r\n\r\nb\r\n") == [0..<3, 5..<8])
        #expect(ranges("x\n|a|b|\n|-|-|\n|1|2|\n") == [0..<2, 2..<20])  // the header line belongs to the table
        let list = MarkdownDocument.sourceTree(parsing: "- a\n  b\n\n- c\n")
        #expect(list.map(\.range) == [0..<13])
        #expect(list[0].children.map(\.range) == [0..<8, 9..<13])
        #expect(list[0].children[0].children.map(\.range) == [0..<8])
        let quote = MarkdownDocument.sourceTree(parsing: "> a\nlazy\n\n> b")
        #expect(quote.map(\.range) == [0..<9, 10..<13])
    }

    @Test func rangesAreWholeLinesAscendingAndNested() {
        var wrong: [String] = []
        for source in fixtures + corpus {
            for text in [source, crlf(source)] {
                let bytes = Array(text.utf8)
                func atLineStart(_ i: Int) -> Bool { i == 0 || bytes[i - 1] == 10 }
                func atLineEnd(_ i: Int) -> Bool { i == bytes.count || bytes[i - 1] == 10 }
                var ok = true
                func check(_ nodes: [MarkdownSourceNode], inside parent: Range<Int>) {
                    var previousEnd = parent.lowerBound
                    for node in nodes {
                        let r = node.range
                        if r.isEmpty || r.lowerBound < previousEnd || r.upperBound > parent.upperBound
                            || !atLineStart(r.lowerBound) || !atLineEnd(r.upperBound) { ok = false }
                        previousEnd = r.upperBound
                        check(node.children, inside: r)
                    }
                }
                check(MarkdownDocument.sourceTree(parsing: text), inside: 0..<bytes.count)
                if !ok { wrong.append(text.debugDescription) }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) sources, first \(wrong.prefix(3))")
    }

    @Test func everyByteOutsideARangeIsBlankLineWhitespace() {
        var wrong: [String] = []
        for source in fixtures + corpus {
            for text in [source, crlf(source)] {
                let bytes = Array(text.utf8)
                var covered = [Bool](repeating: false, count: bytes.count)
                for node in MarkdownDocument.sourceTree(parsing: text) { for i in node.range { covered[i] = true } }
                for (i, byte) in bytes.enumerated() where !covered[i] && ![32, 9, 13, 10].contains(byte) {
                    wrong.append("\(text.debugDescription)@\(i)")
                    break
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) sources, first \(wrong.prefix(3))")
    }

    @Test func taskItemsAreRead() {
        let tree = MarkdownDocument.sourceTree(parsing: "- [ ] a\n- [x] b\n- [X] c\n- d\n- [] e\n")
        let items = tree[0].children
        #expect(items.map(\.kind) == [.listItem(task: false), .listItem(task: true), .listItem(task: true),
                                      .listItem(task: nil), .listItem(task: nil)])
        #expect(items.map { $0.children[0].kind } == [.paragraph("a"), .paragraph("b"), .paragraph("c"),
                                                     .paragraph("d"), .paragraph("[] e")])
    }

    @Test func aTaskBoxIsReadOnlyWhereTheSpecSaysAndTheBlocksStillSeeItAsText() {
        func items(_ text: String) -> [MarkdownSourceNode.Kind] { MarkdownDocument.sourceTree(parsing: text)[0].children.map(\.kind) }
        #expect(items("1. [x]\ttab\n2. [ ]  two spaces") == [.listItem(task: true), .listItem(task: false)])
        #expect(items("- [x]no space\n- [y] other\n- a [ ] b\n- [ x] c\n- [ ]x") == Array(repeating: .listItem(task: nil), count: 5))
        // a box that ends the item's text is a task with no text: Foil's empty to-do, `- [ ]`
        for (source, checked) in [("- [ ]", false), ("- [x]", true), ("- [X]\n", true), ("- [ ] ", false), ("- [ ] \t\n", false)] {
            let tree = MarkdownDocument.sourceTree(parsing: source)
            #expect(tree[0].children.map(\.kind) == [.listItem(task: checked)], "\(source.debugDescription)")
            #expect(tree[0].children[0].children.map(\.kind) == [.paragraph("")], "\(source.debugDescription)")
            #expect(tree[0].range == 0..<source.utf8.count && tree[0].children[0].range == tree[0].range, "\(source.debugDescription)")
        }
        // a box on a later line of the paragraph is text
        #expect(items("- a\n  [ ]") == [.listItem(task: nil)])
        // only the item's first paragraph, and only its start
        let tree = MarkdownDocument.sourceTree(parsing: "- a\n\n  [ ] b\n- > [ ] c\n- # [ ] d\n")
        #expect(tree[0].children.map(\.kind) == Array(repeating: .listItem(task: nil), count: 3))
        let nested = MarkdownDocument.sourceTree(parsing: "- [ ] a\n  - [x] b\n")
        #expect(nested[0].children[0].kind == .listItem(task: false))
        #expect(nested[0].children[0].children[1].children[0].kind == .listItem(task: true))
        // `.blocks` is unchanged (BM-B): the box is paragraph text there
        #expect(MarkdownDocument(parsing: "- [ ] a").blocks
            == [MarkdownBlock(id: 0, kind: .list(ordered: false, start: 1, tight: true,
                                                 items: [[MarkdownBlock(id: 0, kind: .paragraph("[ ] a"))]]))])
    }

    /// The same append sequence the `BM-C` pins use, read before and after building a tree: the counters
    /// are those of master, and the tree adds nothing to them.
    @Test func theStreamingPathCostsWhatItDid() {
        MarkdownParseStats.reset()
        var doc = MarkdownDocument()
        for i in 0..<20 { doc.append("block \(i)\n\n") }
        doc.append("end")
        #expect(MarkdownParseStats.blocksFinalized == 20)
        #expect(MarkdownParseStats.bytesScanned == 383)
        #expect(MarkdownParseStats.bytesCopied == 0)
        let afterStreaming = MarkdownParseStats.bytesScanned
        _ = MarkdownDocument.sourceTree(parsing: "a\n\nb\n")
        #expect(MarkdownParseStats.bytesScanned == afterStreaming, "the tree is a separate path and counts nothing")
        // a token after a thousand final blocks scans the last block and the token, whatever came before
        var big = MarkdownDocument()
        for i in 0..<1000 { big.append("paragraph number \(i) of the reply\n\n") }
        big.append("the block being written")
        MarkdownParseStats.reset()
        big.append(" now")
        #expect(MarkdownParseStats.bytesScanned == "the block being written now".utf8.count)
        #expect(MarkdownParseStats.blocksFinalized == 0)
    }

    @Test func inlineRunsEqualWhatTextParses() {
        let sources = [
            "plain", "**bold** and *italic* and ***both***", "~~gone~~ `code` text", "[a link](https://example.com/a b)",
            "[empty]()", "a\\*b", "line  \nbreak", "<https://x.org> and https://y.org/z", "**unclosed", "", " ",
            "emoji 😀 **é\u{301}**", "![alt](img.png) after", "_a_b_ __c__d"
        ]
        for source in sources {
            let expected = parseInlineMarkdown(source).map {
                MarkdownInlineRun(text: $0.text, bold: $0.bold, italic: $0.italic, strikethrough: $0.strikethrough,
                                  code: $0.code, link: $0.link)
            }
            #expect(markdownInlineRuns(source) == expected, "\(source.debugDescription)")
        }
        // and the values themselves, so a parser and a mapping that agree on nonsense still fail
        #expect(markdownInlineRuns("a **b** *c* ~~d~~ `e` [f](https://x.org/y)") == [
            MarkdownInlineRun(text: "a "), MarkdownInlineRun(text: "b", bold: true), MarkdownInlineRun(text: " "),
            MarkdownInlineRun(text: "c", italic: true), MarkdownInlineRun(text: " "),
            MarkdownInlineRun(text: "d", strikethrough: true), MarkdownInlineRun(text: " "),
            MarkdownInlineRun(text: "e", code: true), MarkdownInlineRun(text: " "),
            MarkdownInlineRun(text: "f", link: "https://x.org/y")
        ])
    }
}
