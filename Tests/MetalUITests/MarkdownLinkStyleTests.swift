import Testing
import Foundation
import Metal
import MetalUICore
import MetalUIMarkdown
import MetalUIPlatform
import MetalUITextSystem
@testable import MetalUI

// Styles inside a Markdown link (`BM-V`, record 547; probe `docs/probes/swiftui-markdown-link-styles.swift`). A Markdown
// view keeps code, bold, italic and strikethrough inside a link's text, and **one link is the adjacent runs with the same
// destination**: one click id, one accessibility link. Windows are 300 x 300 over `FakePlatformWindow`, which records
// `openURL` and opens nothing.

private func pt(_ x: Float, _ y: Float) -> Point<Pixels> { Point(x: Pixels(x), y: Pixels(y)) }

@MainActor
private func linkWindow<Root: Element>(_ content: @escaping @MainActor () -> Root) throws -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let (window, platform) = try makeFakeWindow(device: device, size: 300, content: content)
    window.drawFrameIfNeeded()
    for _ in 0..<4 where window.needsRedraw { window.drawFrameIfNeeded() }
    return (window, platform)
}

@MainActor
private func linkBoxes(_ window: Window) -> [Hitbox] {
    window.lastHitboxes.filter { hit in
        if case .named(let name) = hit.id.component, name.name.hasPrefix("$link") { return hit.handlers.onClick != nil }
        return false
    }
}

private func centre(_ rect: Bounds<Pixels>) -> Point<Pixels> {
    pt(rect.origin.x.value + rect.size.width.value / 2, rect.origin.y.value + rect.size.height.value / 2)
}

@MainActor
private func click(_ platform: FakePlatformWindow, _ point: Point<Pixels>) {
    platform.simulateInput(.mouseDown(MouseEvent(position: point)))
    platform.simulateInput(.mouseUp(MouseEvent(position: point)))
}

/// The published accessibility tree of a window showing `content`.
@MainActor
private func published<Root: Element>(_ content: @escaping @MainActor () -> Root) throws -> (AccessibilityTree, FakePlatformWindow, Window) {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let (window, platform) = try makeFakeWindow(device: device, size: 300, content: content)
    _ = platform.onAccessibilityRequest?(.activate)
    window.drawFrameIfNeeded()
    for _ in 0..<3 where window.needsRedraw { window.drawFrameIfNeeded() }
    return (try #require(platform.publishedAccessibilityTrees.last), platform, window)
}

private let styledSource = "[a **b** c](https://x.org)"
private let codeSource = "[`a/b.txt`](x:y)"

@MainActor
private func markdownView(_ source: String) -> MarkdownView { MarkdownView(MarkdownDocument(parsing: source)) }

/// A Markdown view's runs keep the styles inside a link, code with the theme's background; a `Text` literal drops them,
/// as SwiftUI's does (`R3`, `R4`). Mutation: turn the flag off in `MarkdownInlineLowering` (one plain run each).
@MainActor
@Test func aMarkdownViewKeepsTheStylesInsideALink() throws {
    let theme = MarkdownTheme()
    let code = MarkdownInlineLowering.requests(codeSource, theme: theme)
    #expect(code.map(\.string) == ["a/b.txt"])
    #expect(code.first?.monospaced == true && code.first?.link == "x:y" && code.first?.background == theme.inlineCodeBackground)
    let styled = MarkdownInlineLowering.requests(styledSource, theme: theme)
    #expect(styled.map(\.string) == ["a ", "b", " c"])
    #expect(styled.map(\.link) == Array(repeating: "https://x.org", count: 3))
    #expect(styled.map(\.weight) == [nil, .bold, nil])
    let literal = Text("[`a/b.txt`](x:y)")
    guard case .runs(let runs) = literal.content else { Issue.record("a literal link is runs"); return }
    #expect(runs.map(\.string) == ["a/b.txt"])
    #expect(runs.first?.monospaced == nil && runs.first?.link == "x:y", "Text drops the code: \(runs)")
}

/// Every piece of a styled link opens it, under one id, and a press on one piece released on another still opens it.
/// Mutation: id each run by its own index (three ids; the cross-piece press opens nothing).
@MainActor
@Test func aClickOnAnyPieceOfAStyledLinkOpensIt() throws {
    let (window, platform) = try linkWindow { Column { markdownView(styledSource) }.alignItems(.flexStart) }
    let boxes = linkBoxes(window).sorted { $0.bounds.origin.x.value < $1.bounds.origin.x.value }
    try #require(boxes.count == 3, "three pieces: \(boxes.map(\.bounds))")
    #expect(Set(boxes.map(\.id)).count == 1, "one link, one id")
    for box in boxes { click(platform, centre(box.bounds)) }
    #expect(platform.openedURLs == Array(repeating: "https://x.org", count: 3), "\(platform.openedURLs)")
    platform.openedURLs.removeAll()
    platform.simulateInput(.mouseDown(MouseEvent(position: centre(boxes[0].bounds))))
    platform.simulateInput(.mouseUp(MouseEvent(position: centre(boxes[2].bounds))))
    #expect(platform.openedURLs == ["https://x.org"], "press on one piece, release on another: \(platform.openedURLs)")
    withExtendedLifetime(window) {}
}

/// A styled link wrapped over two lines has one hitbox per piece under one id: the text beside it on either line is not
/// part of it. Mutation: one hitbox of the union (the clicks off the pieces open).
@MainActor
@Test func aWrappedStyledLinkIsHitOnItsPiecesOnly() throws {
    let text = Text(content: .runs([TextRunRequest(string: "aa "),
                                    TextRunRequest(string: "bb ", link: "https://w.org"),
                                    TextRunRequest(string: "cc", weight: .bold, link: "https://w.org"),
                                    TextRunRequest(string: " dd", link: "https://w.org"),
                                    TextRunRequest(string: " ee")]))
    let (window, platform) = try linkWindow { Row { text.frame(width: Pixels(60)) }.alignItems(.flexStart) }
    let boxes = linkBoxes(window)
    #expect(Set(boxes.map(\.id)).count == 1, "\(boxes.map(\.id))")
    let lineTops = Set(boxes.map { $0.bounds.origin.y.value }).sorted()
    try #require(lineTops.count == 2, "two lines: \(boxes.map(\.bounds))")
    for box in boxes { click(platform, centre(box.bounds)) }
    #expect(platform.openedURLs == Array(repeating: "https://w.org", count: boxes.count), "\(platform.openedURLs)")
    platform.openedURLs.removeAll()
    let first = try #require(boxes.filter { $0.bounds.origin.y.value == lineTops[0] }.map { $0.bounds.origin.x.value }.min())
    let secondEnd = try #require(boxes.filter { $0.bounds.origin.y.value == lineTops[1] }
        .map { $0.bounds.origin.x.value + $0.bounds.size.width.value }.max())
    click(platform, pt(first - 4, lineTops[0] + 3))       // "aa " before the link on line 1
    click(platform, pt(secondEnd + 4, lineTops[1] + 3))   // " ee" after it on line 2
    #expect(platform.openedURLs == [], "off the pieces: \(platform.openedURLs)")
    withExtendedLifetime(window) {}
}

/// VoiceOver sees one link with the whole text (probe `A2`, `A3`), and its press opens it. Mutations: one record per run
/// (three links); label it with the first run only.
@MainActor
@Test func aStyledLinkIsOneAccessibilityLinkWithItsWholeText() throws {
    for (source, label) in [(styledSource, "a b c"), ("see [run `a/b` now](https://x.org)", "run a/b now")] {
        let (tree, platform, window) = try published { Column { markdownView(source) }.alignItems(.flexStart) }
        let links = tree.nodes.filter { $0.value.role == .link }
        #expect(links.map(\.value.label) == [label], "\(links.map(\.value.label))")
        #expect(platform.onAccessibilityRequest?(.press(try #require(links.first).key)) == true)
        #expect(platform.openedURLs == ["https://x.org"], "\(platform.openedURLs)")
        withExtendedLifetime(window) {}
    }
}

/// A hand-built run list (a `Text(AttributedString)`) groups the same way; two destinations stay two links, and the same
/// destination apart from each other stays two.
@MainActor
@Test func onlyAdjacentRunsWithOneDestinationAreOneLink() throws {
    let text = Text(content: .runs([TextRunRequest(string: "aa", link: "https://a.org"),
                                    TextRunRequest(string: "bb", weight: .bold, link: "https://a.org"),
                                    TextRunRequest(string: "cc", link: "https://b.org"),
                                    TextRunRequest(string: " and "),
                                    TextRunRequest(string: "dd", link: "https://b.org")]))
    let (tree, _, window) = try published { Row { text }.alignItems(.flexStart) }
    let labels = tree.nodes.values.filter { $0.role == .link }.map { $0.label ?? "" }.sorted()
    #expect(labels == ["aabb", "cc", "dd"], "\(labels)")
    #expect(Set(linkBoxes(window).map(\.id)).count == 3)
    withExtendedLifetime(window) {}
}
