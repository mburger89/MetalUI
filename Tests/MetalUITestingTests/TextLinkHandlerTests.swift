import Foundation
@testable import MetalUI
import MetalUIPlatform
import MetalUIScene
@testable import MetalUITesting
import Testing

// `.textLinkHandler` (ruling `LI-H`, record 546; class M, probe `swiftui-text-link-handler.swift`).

@MainActor private final class Links: TextLinkHandler {
    var opened: [String] = []
    var helpAsked: [String] = []
    var menuAsked: [String] = []
    var chosen: [String] = []
    var answer = OpenURLAction.Result.handled
    var helps: [String: String] = [:]
    var menus: [String: [String]] = [:]

    func open(_ url: URL) -> OpenURLAction.Result {
        opened.append(url.absoluteString)
        return answer
    }
    func help(for url: URL) -> String? {
        helpAsked.append(url.absoluteString)
        return helps[url.absoluteString]
    }
    func menu(for url: URL) -> [TextLinkMenuItem] {
        menuAsked.append(url.absoluteString)
        return (menus[url.absoluteString] ?? []).map { title in
            TextLinkMenuItem(title) { self.chosen.append("\(title) \(url.absoluteString)") }
        }
    }
}

private let one = "https://one.org", two = "https://two.org"

/// "see <one, wrapped> or <two> now" at 90 points, so the first link takes more than one line.
@MainActor private func twoLinks() -> Text {
    Text(content: .runs([TextRunRequest(string: "see "), TextRunRequest(string: "a long first link here", link: one),
                         TextRunRequest(string: " or "), TextRunRequest(string: "two", link: two),
                         TextRunRequest(string: " now")]))
}

@MainActor private func window(_ content: @escaping @MainActor () -> some Element) throws -> TestWindow {
    let window = try TestWindow(size: Size(width: Pixels(300), height: Pixels(300))) { content() }
    window.advanceFrames(2)
    return window
}

@MainActor private func pieces(_ window: TestWindow, _ index: Int) -> [Hitbox] {
    let boxes = tlLinkBoxes(window)
    var ids: [GlobalElementID] = []
    for box in boxes where !ids.contains(box.id) { ids.append(box.id) }
    return boxes.filter { $0.id == ids[index] }
}

/// The revealed hover underlines of `scene` and its groups.
private func underlines(_ scene: Scene) -> [MUIRect] {
    scene.rects.filter { $0.borderColor.h == Scene.hoverUnderlineHue && $0.background.a > 0.01 }
        + scene.groupScenes.flatMap(underlines)
}

/// Every piece of the hovered link is underlined, and no other link; off the link, none. Mutations: a key per piece, or
/// one key for the text.
@Test @MainActor func hoveringALinkUnderlinesAllItsPiecesAndOnlyThem() throws {
    let links = Links()
    let window = try window { Column { twoLinks().frame(width: Pixels(90)) }.textLinkHandler(links, underlinesOnHover: true) }
    let first = pieces(window, 0), second = pieces(window, 1)
    #expect(first.count > 1, "set up: the first link wraps")
    #expect(underlines(window.scene).isEmpty, "at rest")
    window.hover(at: tlPoint(first[0]))
    window.advanceFrames(1)
    let shown = underlines(window.scene)
    #expect(shown.count == first.count, "\(shown.count) underlines for \(first.count) pieces")
    let scale = window.platformWindow.scaleFactor
    for (rect, piece) in zip(shown.sorted { $0.bounds.origin.y < $1.bounds.origin.y },
                             first.sorted { $0.bounds.origin.y.value < $1.bounds.origin.y.value }) {
        #expect(rect.bounds.origin.y >= piece.bounds.origin.y.value * scale)
        #expect(rect.bounds.origin.y <= (piece.bounds.origin.y.value + piece.bounds.size.height.value) * scale + 1)
        #expect(rect.bounds.origin.y == rect.bounds.origin.y.rounded(), "snapped to device pixels")
    }
    window.hover(at: tlPoint(second[0]))
    window.advanceFrames(1)
    #expect(underlines(window.scene).count == second.count)
    window.hover(at: Point(x: Pixels(280), y: Pixels(280)))
    window.advanceFrames(1)
    #expect(underlines(window.scene).isEmpty, "off the link")
    window.hover(at: tlPoint(second[0]))
    window.advanceFrames(1)
    window.exitPointer()
    window.advanceFrames(1)
    #expect(underlines(window.scene).isEmpty, "the pointer left the window")
}

/// Without `underlinesOnHover` no underline is painted and no key is carried. Mutation: the flag ignored.
@Test @MainActor func aHandlerThatAsksForNoUnderlinePaintsNone() throws {
    let links = Links()
    let window = try window { Column { twoLinks() }.textLinkHandler(links) }
    window.hover(at: tlPoint(pieces(window, 0)[0]))
    window.advanceFrames(1)
    #expect(!window.scene.rects.contains { $0.borderColor.h == Scene.hoverUnderlineHue })
    #expect(window.window.hoveredLinkKey == nil)
}

/// A click goes to the handler and not to `\.openURL`; `.systemAction` reaches the platform; an inner `nil` removes it.
/// Mutations: the environment's action used, the opener not carried, `nil` ignored.
@Test @MainActor func aLinkClickGoesToTheNearestHandler() throws {
    let links = Links()
    var fallback: [String] = []
    let action = OpenURLAction { fallback.append($0.absoluteString); return .handled }
    let handled = try window { Column { twoLinks() }.textLinkHandler(links).environment(\.openURL, action) }
    handled.click(at: tlPoint(pieces(handled, 0)[0]))
    #expect(links.opened == [one] && fallback.isEmpty && handled.platformWindow.openedURLs.isEmpty)
    links.answer = .systemAction
    handled.click(at: tlPoint(pieces(handled, 1)[0]))
    #expect(handled.platformWindow.openedURLs == [two])
    let removed = try window {
        Column { twoLinks().textLinkHandler(nil) }.textLinkHandler(links).environment(\.openURL, action)
    }
    links.opened = []
    removed.click(at: tlPoint(pieces(removed, 0)[0]))
    #expect(links.opened.isEmpty && fallback == [one])
}

/// The tooltip is the handler's for the link under the pointer; a link it has no help for shows the text's own.
/// Mutations: the first link's URL asked, no fallback.
@Test @MainActor func theHelpOfTheLinkUnderThePointerIsShown() throws {
    let links = Links()
    links.helps = [two: "the second"]
    // No accessibility client: one would ask every link's help for its hint.
    let window = try TestWindow(size: Size(width: Pixels(300), height: Pixels(300)),
                                options: .init(accessibilityClientActive: false)) {
        Column { twoLinks().help("the text") }.textLinkHandler(links)
    }
    window.advanceFrames(2)
    window.hover(at: tlPoint(pieces(window, 1)[0]))
    window.advance(by: TooltipPlacement.delay)
    #expect(window.window.visibleTooltip?.text == "the second")
    #expect(Set(links.helpAsked) == [two])
    window.hover(at: tlPoint(pieces(window, 0)[0]))
    window.advance(by: TooltipPlacement.delay)
    #expect(window.window.visibleTooltip?.text == "the text")
}

/// A secondary press on a link opens its menu, asked then; an empty one leaves the press to the text's `.contextMenu`,
/// as does a press off the link. Mutations: no fallback, the menu asked at layout.
@Test @MainActor func aSecondaryPressOpensTheMenuOfTheLinkUnderThePointer() throws {
    let links = Links()
    links.menus = [two: ["Copy Link"]]
    let window = try window {
        Column { twoLinks().contextMenu { Button("The text's") {} } }.textLinkHandler(links)
    }
    #expect(links.menuAsked.isEmpty, "asked at each open, never at layout")
    window.rightClick(at: tlPoint(pieces(window, 1)[0]))
    #expect(links.menuAsked == [two])
    #expect(window.window.menuSession?.menu.items.map(\.title) == ["Copy Link"])
    try window.chooseMenuItem("Copy Link")
    #expect(links.chosen == ["Copy Link \(two)"])
    window.rightClick(at: tlPoint(pieces(window, 0)[0]))
    #expect(links.menuAsked == [two, one])
    #expect(window.window.menuSession?.menu.items.map(\.title) == ["The text's"])
}

/// An accessibility client reads the link's help as its hint and opens its menu. Mutations: no hint, `showMenu` not
/// advertised, the record not made.
@Test @MainActor func anAccessibilityClientGetsTheLinksHintAndMenu() throws {
    let links = Links()
    links.helps = [two: "the second"]
    links.menus = [two: ["Copy Link"]]
    let window = try TestWindow(size: Size(width: Pixels(300), height: Pixels(300))) {
        Column { twoLinks() }.textLinkHandler(links)
    }
    window.advanceFrames(2)
    let link = try window.element(label: "two")
    let node = try #require(window.window.accessibility.lastPublished.nodes[link.id])
    #expect(node.hint == "the second")
    #expect(node.actions.contains(.showMenu))
    #expect(try window.performAccessibilityAction(.showMenu, on: link))
    #expect(window.window.menuSession?.menu.items.map(\.title) == ["Copy Link"])
}

/// The underline is clipped by the scroller as the text is, and drawn under what covers the text. Mutation: the
/// underline appended to the finished scene.
@Test(arguments: [false, true]) @MainActor func theUnderlineIsClippedAndCoveredAsItsTextIs(covered: Bool) throws {
    let links = Links()
    let model = TLModel()
    let window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(400))) {
        VStack(spacing: Pixels(0)) {
            if covered {
                TLTranscript(model: model).frame(width: Pixels(200), height: Pixels(95))
                    .overlay { Rectangle().fill(Color.red).allowsHitTesting(false) }
            } else {
                TLTranscript(model: model).frame(width: Pixels(200), height: Pixels(95))
            }
        }
        .textLinkHandler(links, underlinesOnHover: true)
    }
    window.advanceFrames(2)
    let scroller = try #require(window.window.lastHitboxes.first { $0.scroll != nil }).bounds
    // The fifth row is cut by the scroller's lower edge.
    let box = tlLinkBoxes(window)[4]
    #expect(box.bounds.origin.y.value + box.bounds.size.height.value > scroller.origin.y.value + scroller.size.height.value - 1
            || box.bounds.size.height.value < 20, "set up: the row is cut, \(box.bounds) in \(scroller)")
    window.hover(at: Point(x: Pixels(box.bounds.origin.x.value + 3), y: Pixels(box.bounds.origin.y.value + 2)))
    window.advanceFrames(1)
    let line = try #require(underlines(window.scene).first, "no underline")
    let scale = window.platformWindow.scaleFactor
    #expect(line.contentMask.size.height <= scroller.size.height.value * scale + 0.5, "clipped to the scroller")
    #expect(line.contentMask.origin.y >= scroller.origin.y.value * scale - 0.5)
    if covered {
        let at = try #require(window.scene.rects.firstIndex { $0.borderColor.h == Scene.hoverUnderlineHue && $0.background.a > 0.01 })
        let cover = try #require(window.scene.rects.lastIndex { $0.bounds.size.height >= 90 * scale && $0.background.a > 0.9 })
        #expect(at < cover, "the cover is drawn over the underline")
    }
}

// MARK: - Cost and retention

/// `lined` draws its links underlined with the hover underline off: the paint a hover underline costs, and no hover.
private enum Arm { case none, plain, underlined, lined }

@MainActor private func run(_ arm: Arm, anchor: UnitPoint, cells: Int, hover: Bool, links: Links)
    throws -> (deltas: [TLCost], idle: TLCost, builds: Int, frames: (enter: Int, rest: Int, leave: Int), underlines: Int) {
    let model = TLModel()
    let window = try TestWindow(size: Size(width: Pixels(400), height: Pixels(400))) {
        VStack(spacing: Pixels(0)) {
            if arm == .none {
                TLTranscript(model: model, anchor: anchor, cells: cells)
            } else {
                TLTranscript(model: model, anchor: anchor, cells: cells, lined: arm == .lined)
                    .textLinkHandler(links, underlinesOnHover: arm == .underlined)
            }
        }
    }
    window.advanceFrames(2)
    _ = tlStream(window, model)
    tlRowBuilds = 0
    var enter = 0, rest = 0, leave = 0
    let box = tlLinkBoxes(window)[3]
    if hover {
        let before = window.framesDrawn
        window.hover(at: tlPoint(box))
        window.advanceFrames(3)
        enter = window.framesDrawn - before
        let still = window.framesDrawn
        window.advanceFrames(20)
        rest = window.framesDrawn - still
    }
    let idle = tlCost(window) {
        window.window.setNeedsRedraw()
        window.advanceFrames(1)
    }
    let deltas = tlStream(window, model)
    let shown = underlines(window.scene).count
    if hover {
        let before = window.framesDrawn
        window.hover(at: Point(x: Pixels(390), y: Pixels(390)))
        window.advanceFrames(3)
        leave = window.framesDrawn - before
    }
    return (deltas, idle, tlRowBuilds, (enter, rest, leave), shown)
}

/// A handler at a window's root leaves unchanged `.equatable()` rows skipped, also with the pointer on an underlined
/// link: no row is built, requests are those with no handler, entering and leaving draw one frame each and resting none.
/// Mutations: an uncomparable environment write; the row reading `isHovered`; the underline rect not snapped.
@Test(arguments: [(UnitPoint.top, 0), (.bottom, 0), (.top, 20), (.bottom, 20)])
@MainActor func aRootHandlerLeavesUnchangedRowsSkipped(anchor: UnitPoint, cells: Int) throws {
    let links = Links()
    let none = try run(.none, anchor: anchor, cells: cells, hover: true, links: links)
    let plain = try run(.plain, anchor: anchor, cells: cells, hover: true, links: links)
    let under = try run(.underlined, anchor: anchor, cells: cells, hover: true, links: links)
    let still = try run(.underlined, anchor: anchor, cells: cells, hover: false, links: links)
    let lined = try run(.lined, anchor: anchor, cells: cells, hover: true, links: links)
    print("TLHANDLER \(anchor == .top ? "top" : "bottom") cells \(cells) none \(none) plain \(plain) under \(under) still \(still) lined \(lined)")
    for (name, side) in [("plain", plain), ("underlined", under), ("no pointer", still)] {
        #expect(side.builds == 0, "\(name): \(side.builds) rows built")
        #expect(side.deltas.map(\.requests) == none.deltas.map(\.requests), "\(name): \(side.deltas) against \(none.deltas)")
        #expect(side.idle.requests == none.idle.requests, "\(name)")
    }
    #expect(none.deltas.allSatisfy { $0.requests == 5 }, "\(none.deltas)")
    #expect(under.frames == (1, 0, 1), "\(under.frames)")
    #expect(plain.underlines == 0)
    if anchor == .top { #expect(under.underlines == 1) }
    // A streamed delta with the pointer on an underlined link allocates within a few of one over the same links
    // underlined statically: the hover itself costs nothing, only the underline's paint (about 7 a link drawn).
    // A statically underlined row that moves is rebuilt (its underline is not snapped), so only the top anchor has
    // that control; both anchors are held near the arm with the underline off.
    for (a, b) in zip(under.deltas, lined.deltas) where a.allocations >= 0 && anchor == .top {
        #expect(a.allocations <= b.allocations + 8, "underlined \(under.deltas) against lined \(lined.deltas)")
    }
    for (a, b) in zip(under.deltas, plain.deltas) where a.allocations >= 0 {
        #expect(a.allocations <= b.allocations + 48, "underlined \(under.deltas) against plain \(plain.deltas)")
    }
}
