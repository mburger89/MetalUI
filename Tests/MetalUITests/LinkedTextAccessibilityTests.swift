import Testing
import AppKit
import Foundation
import Metal
import MetalUICore
import MetalUITestSupport
@testable import MetalUIPlatform
@testable import MetalUIAppKit
@testable import MetalUI

// A `Text` with a link that also carries a label, value, hint, identifier or header trait (`LI-J`, record 549).
// SwiftUI's answers are the probe `docs/probes/swiftui-linked-text-identifier.swift`; each test names its arm. The
// link elements are asserted present and unnamed, never counted, so they hold however runs are grouped into links.

@MainActor
private func linkText() -> Text {
    Text(content: .runs([TextRunRequest(string: "see "), TextRunRequest(string: "docs", link: "https://x.org"),
                         TextRunRequest(string: " now")]))
}

@MainActor
private func window<Root: Element>(client: Bool = true,
                                   _ content: @escaping @MainActor () -> Root) throws -> (Window, FakePlatformWindow) {
    let device = try #require(MTLCreateSystemDefaultDevice())
    let (window, platform) = try makeFakeWindow(device: device, size: 300, content: content)
    if client { _ = platform.onAccessibilityRequest?(.activate) }
    window.drawFrameIfNeeded()
    for _ in 0..<4 where window.needsRedraw { window.drawFrameIfNeeded() }
    return (window, platform)
}

@MainActor
private func published<Root: Element>(_ content: @escaping @MainActor () -> Root) throws -> AccessibilityTree {
    let (w, platform) = try window(content)
    defer { withExtendedLifetime(w) {} }
    return try #require(platform.publishedAccessibilityTrees.last, "a tree was published")
}

/// The one node that is not a link and reads `string` as its value or label.
@MainActor
private func textNode(_ tree: AccessibilityTree, _ string: String = "see docs now",
                      sourceLocation: SourceLocation = #_sourceLocation) throws -> AccessibilityNode {
    let found = tree.nodes.values.filter { $0.role != .link && ($0.value == string || $0.label == string) }
    #expect(found.count == 1, "\(tree.nodes.values.map { "\($0.role) \($0.label ?? "-") \($0.value ?? "-")" })",
            sourceLocation: sourceLocation)
    return try #require(found.first, sourceLocation: sourceLocation)
}

/// The text's link children: present, pressable, labelled, and given neither the identifier nor the hint.
@MainActor
private func expectLinks(_ node: AccessibilityNode, _ tree: AccessibilityTree,
                         sourceLocation: SourceLocation = #_sourceLocation) {
    let children = node.children.compactMap { tree.nodes[$0] }
    #expect(!children.isEmpty, "the text keeps its links", sourceLocation: sourceLocation)
    #expect(children.allSatisfy { $0.role == .link && $0.label == "docs" && $0.actions.contains(.press) },
            "\(children)", sourceLocation: sourceLocation)
    #expect(children.allSatisfy { $0.identifier == nil && $0.hint == nil }, "\(children)", sourceLocation: sourceLocation)
}

/// **T0.** A linked text with nothing declared: unchanged.
@MainActor
@Test func aPlainLinkedTextIsAStaticTextOverItsLinks() throws {
    let tree = try published { Column { linkText() } }
    let node = try textNode(tree)
    #expect(node.role == .staticText && node.value == "see docs now" && node.identifier == nil, "\(node)")
    expectLinks(node, tree)
}

/// **T1.** An identifier names the text, which stays with its string and its links.
@MainActor
@Test func anIdentifierOnALinkedTextNamesTheTextNotItsLinks() throws {
    let tree = try published { Column { linkText().accessibilityIdentifier("t") } }
    let node = try textNode(tree)
    #expect(node.role == .staticText && node.value == "see docs now" && node.identifier == "t", "\(node)")
    expectLinks(node, tree)
}

/// **T2, T3.** A container's identifier reaches the linked text as it does any other, over its own, and not its links.
@MainActor
@Test func aContainersIdentifierReachesALinkedTextNotItsLinks() throws {
    for own in [false, true] {
        let tree = try published {
            Column {
                if own { linkText().accessibilityIdentifier("t") } else { linkText() }
                Text("p")
            }.accessibilityIdentifier("c")
        }
        let node = try textNode(tree)
        #expect(node.value == "see docs now" && node.identifier == "c", "own \(own): \(node)")
        #expect(try textNode(tree, "p").identifier == "c")
        expectLinks(node, tree)
    }
}

/// **T7, T8.** A linked heading stays a heading reading its string, over its links: a Markdown heading's shape.
@MainActor
@Test func aMarkdownHeadingWithALinkKeepsItsStringAndLinks() throws {
    let tree = try published { VStack { MarkdownView("# see [docs](https://x.org) now") }.accessibilityIdentifier("c") }
    let node = try textNode(tree)
    #expect(node.role == .heading && node.label == "see docs now" && node.identifier == "c", "\(node)")
    expectLinks(node, tree)
}

/// **T5, T6, T10.** A value, a hint and the selected trait stay on the text.
@MainActor
@Test func aValueHintOrSelectedTraitStaysOnTheLinkedText() throws {
    let valued = try published { Column { linkText().accessibilityValue("V") } }
    let v = try textNode(valued)
    #expect(v.label == "see docs now" && v.value == "V", "\(v)")
    expectLinks(v, valued)
    let hinted = try published { Column { linkText().accessibilityHint("H") } }
    let h = try textNode(hinted)
    #expect(h.value == "see docs now" && h.hint == "H", "\(h)")
    expectLinks(h, hinted)
    let selected = try published { Column { linkText().accessibilityAddTraits(.isSelected) } }
    let s = try textNode(selected)
    #expect(s.value == "see docs now" && s.isSelected, "\(s)")
    expectLinks(s, selected)
}

/// **T4.** A label replaces the string, and the link elements go with it.
@MainActor
@Test func aLabelOnALinkedTextReplacesItsStringAndItsLinks() throws {
    let tree = try published { Column { linkText().accessibilityLabel("L") } }
    let node = try textNode(tree, "L")
    #expect(node.role == .staticText && node.value == "L" && node.children.isEmpty, "\(node)")
    #expect(!tree.nodes.values.contains { $0.role == .link }, "no link is published")
}

@MainActor private final class LinkRunning: AccessibilityClientSignal {
    func observe(_ handler: @escaping @MainActor (Bool) -> Void) { handler(true) }
}
@MainActor private final class LinkPoster: AccessibilityNotificationPosting {
    func post(_ notification: NSAccessibility.Notification, for element: Any) {}
}

/// The fixed tree through the AppKit bridge: the static text keeps its identifier and vends its links.
@MainActor
@Test func theAppKitBridgeVendsAnIdentifiedLinkedTextWithItsLinks() throws {
    let tree = try published { Column { linkText().accessibilityIdentifier("t") } }
    let id = try #require(tree.nodes.first { $0.value.identifier == "t" }?.key, "an identified node")
    let bridge = AppKitAccessibilityBridge(signal: LinkRunning(), poster: LinkPoster())
    bridge.publish(tree)
    let element = bridge.element(for: id)
    #expect(element.accessibilityRole() == .staticText)
    #expect(element.accessibilityIdentifier() == "t")
    #expect(element.accessibilityValue() as? String == "see docs now")
    let children = (element.accessibilityChildren() ?? []).compactMap { $0 as? AppKitAccessibilityElement }
    #expect(!children.isEmpty && children.allSatisfy { $0.accessibilityRole() == .link }, "\(children)")
}

/// The allocations one tree build of `element`'s collecting frame makes, after a warming build.
@MainActor
private func buildAllocations<E: Element>(_ element: E) throws -> Int {
    var element = element
    let frame = Frame(contentSize: Size(width: Pixels(300), height: Pixels(300)), scaleFactor: 1,
                      theme: Theme.forAppearance(.light), collectsAccessibility: true)
    frame.render(&element)
    func build() {
        _ = AccessibilityTreeBuilder.build(emissions: frame.axEmissions, focused: nil, hitboxes: frame.hitboxes,
                                           focusRegistry: frame.focusRegistry)
    }
    build()
    return try #require(countAllocations { build() })
}

/// **Cost.** An identified linked text asks the plain linked text's element requests with a client and without one,
/// and without a client nothing is published; its tree build allocates no more than the plain one's.
@MainActor
@Test func anIdentifiedLinkedTextCostsWhatAPlainOneDoes() throws {
    for client in [false, true] {
        var requests: [Int] = []
        for identified in [false, true] {
            let (w, platform) = try window(client: client) {
                Column { if identified { linkText().accessibilityIdentifier("t") } else { linkText() } }
            }
            var frame = 0
            w.testingOnFrameAdopted { frame = $0.elementRequests }
            w.setNeedsRedraw()
            w.drawFrameIfNeeded()
            requests.append(frame)
            #expect(platform.publishedAccessibilityTrees.isEmpty == !client)
            withExtendedLifetime(w) {}
        }
        print("LI-J cost client \(client): requests \(requests)")
        #expect(requests[0] > 0 && requests[0] == requests[1], "client \(client): \(requests)")
    }
    let plain = try buildAllocations(Column { linkText() })
    let identified = try buildAllocations(Column { linkText().accessibilityIdentifier("t") })
    let unlinked = try buildAllocations(Column { Text("see docs now") })
    let labelled = try buildAllocations(Column { Text("see docs now").accessibilityLabel("L") })
    print("LI-J build allocations: plain \(plain) identified \(identified) unlinked \(unlinked) labelled \(labelled)")
    #expect(identified <= plain, "\(identified) vs \(plain)")
}
