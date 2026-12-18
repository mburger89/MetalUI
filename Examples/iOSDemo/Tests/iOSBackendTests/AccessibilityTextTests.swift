#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

// iOS stage 4, Task 8 (`UV-F`): the focused field's object is the text input view, an unfocused editor is read by line, a secure field
// gives bullets, and nothing runs without a client.

private typealias Item = UIKitAccessibilityTestItem

@MainActor private final class StaticSignal: UIKitAccessibilityClientSignal {
    var isClientRunning = false
    func observe(_ handler: @escaping @MainActor () -> Void) {}
}

@MainActor private final class RecordingPoster: UIKitAccessibilityPosting {
    var posts: [(notification: UIAccessibility.Notification, argument: Any?)] = []
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?) { posts.append((notification, argument)) }
    var layoutPosts: [(notification: UIAccessibility.Notification, argument: Any?)] { posts.filter { $0.notification == .layoutChanged } }
}

private func bounds(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> Bounds<Pixels> {
    Bounds(origin: Point(x: Pixels(x), y: Pixels(y)), size: Size(width: Pixels(w), height: Pixels(h)))
}

/// A tree of `(name, role)` nodes, each 100 x 20 apart, with `focused` as the tree's focused node.
private func tree(_ nodes: [(String, AccessibilityRole)], focused: String? = nil) -> AccessibilityTree {
    var table: [AccessibilityNodeID: AccessibilityNode] = [:]
    var geometry: [AccessibilityNodeID: AccessibilityGeometry] = [:]
    for (index, (name, role)) in nodes.enumerated() {
        table[AccessibilityNodeID(name)] = AccessibilityNode(role: role, label: name)
        let frame = bounds(0, Float(index) * 30, 100, 20)
        geometry[AccessibilityNodeID(name)] = AccessibilityGeometry(frame: frame, visibleFrame: frame)
    }
    return AccessibilityTree(roots: nodes.map { AccessibilityNodeID($0.0) }, nodes: table, geometry: geometry,
                             focused: focused.map { AccessibilityNodeID($0) })
}

private func field(_ label: String, value: String? = nil, hint: String? = nil, _ traits: Set<Item.Trait> = [.textEntry]) -> Item {
    var item = Item.element(label)
    item.value = value.map { .text($0) }
    item.hint = hint
    item.traits = traits
    return item
}

@MainActor private struct Rig {
    let window: UIKitWindow
    let bridge: UIKitAccessibilityBridge
    let poster = RecordingPoster()

    init() throws {
        window = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        bridge = UIKitAccessibilityBridge(hostView: window.hostView, signal: StaticSignal(), poster: poster)
        window.hostView.accessibilityBridge = bridge
        bridge.convertToScreen = { rect, _ in rect }
    }

    func set(_ items: [String: Item], roots: [String], tree: AccessibilityTree) {
        Item.install(items, roots: roots, tree: tree, on: bridge)
    }

    /// Gives the window a client for node `name`.
    @discardableResult func focus(_ client: UIKitFakeTextClient, node name: String) -> UIKitFakeTextClient {
        client.nodeName = name
        window.setTestClient(client)
        return client
    }

    var view: UIKitTextInputView? { window.textInputView }
}

@Suite @MainActor struct AccessibilityTextTests {
    private static let items = ["f": field("Name", value: "Ada", hint: "Your name"), "g": field("Email"), "b": { var i = Item.element("Go"); i.traits = [.button]; return i }()]
    private static let roots = ["f", "g", "b"]
    private static func nodes(focused: String?) -> AccessibilityTree { tree([("f", .textField), ("g", .textField), ("b", .button)], focused: focused) }

    /// **The focused field's object is the text input view, with the element's label, hint, value, traits, frame and place (`UV-F`).**
    /// Without it VoiceOver moves by character and line over an element that is not a `UITextInput`. Only the focused field has it;
    /// the other field and the button keep their elements; the root list, the hit test and the host's index all name the view.
    /// Mutation: `object(for:)` answers the element always (the first expectation fails).
    @Test func theFocusedFieldIsTheTextInputView() throws {
        let rig = try Rig()
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "f"))
        rig.focus(UIKitFakeTextClient("Ada"), node: "f")
        let view = try #require(rig.view)
        #expect(isSame(rig.bridge.testObject("f"), view))
        #expect(isSame(rig.bridge.testObject("g"), rig.bridge.testElement("g")), "another field keeps its element")
        #expect(isSame(rig.bridge.testObject("b"), rig.bridge.testElement("b")), "a button keeps its element")
        let element = rig.bridge.testElement("f")
        #expect(view.isAccessibilityElement)
        #expect(view.accessibilityLabel == "Name" && view.accessibilityLabel == element.accessibilityLabel)
        #expect(view.accessibilityHint == "Your name")
        #expect(view.accessibilityValue == "Ada")
        #expect(view.accessibilityTraits == element.accessibilityTraits)
        #expect(view.accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "the focused field is editing")
        #expect(view.accessibilityFrame == element.accessibilityFrame && !view.accessibilityFrame.isEmpty)
        #expect(view.accessibilityActivationPoint == element.accessibilityActivationPoint)
        let host = rig.window.hostView
        let roots = try #require(host.accessibilityElements)
        #expect(roots.count == 3 && isSame(roots[0] as AnyObject, view), "the root list carries the view")
        #expect(host.index(ofAccessibilityElement: view) == 0)
        #expect(isSame((host.accessibilityHitTest(CGPoint(x: 10, y: 10), event: nil) as AnyObject?), view))
        #expect(host.index(ofAccessibilityElement: rig.bridge.testElement("g")) == 1)
    }

    /// **A blur gives the plain element back (`UV-F`).** The view stops being an element and the object for the node is the element, the
    /// same one as before the focus; so is the field the focus left for another. Mutation: keep `isAccessibilityElement` true after
    /// the client is gone (the second expectation fails).
    @Test func blurGivesTheElementBack() throws {
        let rig = try Rig()
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "f"))
        let before = rig.bridge.testElement("f")
        rig.focus(UIKitFakeTextClient("Ada"), node: "f")
        let view = try #require(rig.view)
        #expect(view.isAccessibilityElement)
        rig.window.setTestClient(nil)
        #expect(!view.isAccessibilityElement && view.accessibilityLabel == nil)
        #expect(isSame(rig.bridge.testObject("f"), before), "the same element as before")
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "f"))
        rig.focus(UIKitFakeTextClient(""), node: "g")
        #expect(isSame(rig.bridge.testObject("f"), before), "a client for another field vends no view for this one")
        #expect(isSame(rig.bridge.testObject("g"), rig.bridge.testElement("g")), "and the other is not focused in the tree yet")
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "g"))
        #expect(isSame(rig.bridge.testObject("g"), view), "the tree catches up")
        #expect(isSame(rig.bridge.testObject("f"), before))
    }

    /// **A secure field never gives its text, only bullets (`UV-F`).** The vended view's value is the map's bullets whatever the client
    /// holds, and a secure item read through the line protocol answers bullets without asking the core for a client.
    /// Mutation: drop the `secureTextEntry` guard of `UIKitAccessibilityTextAreaElement.client` (the area then reads the client).
    @Test func aSecureFieldNeverGivesItsText() throws {
        let rig = try Rig()
        var secure = field("Password", value: "hunter2", [.textEntry, .secureTextEntry])
        secure.value = .text("\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")
        var area = field("Notes", value: "\u{2022}\u{2022}", [.textArea, .secureTextEntry])
        area.value = .text("\u{2022}\u{2022}")
        rig.set(["p": secure, "n": area], roots: ["p", "n"], tree: tree([("p", .secureTextField), ("n", .textArea)], focused: "p"))
        let client = UIKitFakeTextClient("hunter2")
        client.fakeKind = .secure
        client.secure = true
        rig.focus(client, node: "p")
        let view = try #require(rig.view)
        #expect(isSame(rig.bridge.testObject("p"), view))
        #expect(view.accessibilityValue == "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")
        #expect(view.accessibilityValue?.contains("hunter") == false)
        var asked = 0
        rig.bridge.testTextClient { _ in asked += 1; return UIKitFakeTextClient("hunter2") }
        let reader = try #require(rig.bridge.testElement("n") as? UIAccessibilityReadingContent)
        #expect(reader.accessibilityPageContent() == "\u{2022}\u{2022}")
        #expect(reader.accessibilityContent(forLineNumber: 0) == "\u{2022}\u{2022}")
        #expect(reader.accessibilityContent(forLineNumber: 1) == nil)
        #expect(asked == 0, "the client is never asked for a secure item")
    }

    /// **An unfocused editor is read by line from the core's client (`UV-F`).** The line at a screen point, the content and frame of a
    /// line, the whole text; a line past the end answers nothing; a text that ends in a newline has an empty last line.
    /// Mutation: `accessibilityContent(forLineNumber:)` answers the whole text (the second expectation fails).
    @Test func anEditorReadsByLine() throws {
        let rig = try Rig()
        let area = field("Notes", [.textArea])
        rig.set(["n": area], roots: ["n"], tree: tree([("n", .textArea)]))
        let client = UIKitFakeTextClient("one\ntwo\nthree")   // a grid at (20, 100): 20 high a line, 10 wide a character
        var asked: [String] = []
        rig.bridge.testTextClient { name in asked.append(name); return client }
        let reader = try #require(rig.bridge.testElement("n") as? UIAccessibilityReadingContent)
        #expect(reader.accessibilityContent(forLineNumber: 0) == "one")
        #expect(reader.accessibilityContent(forLineNumber: 1) == "two")
        #expect(reader.accessibilityContent(forLineNumber: 2) == "three")
        #expect(reader.accessibilityContent(forLineNumber: 3) == nil)
        #expect(reader.accessibilityLineNumber(for: CGPoint(x: 25, y: 125)) == 1)
        #expect(reader.accessibilityLineNumber(for: CGPoint(x: 25, y: 105)) == 0)
        #expect(reader.accessibilityLineNumber(for: CGPoint(x: 25, y: 500)) == 2, "below the text is the last line")
        #expect(reader.accessibilityFrame(forLineNumber: 1) == CGRect(x: 20, y: 120, width: 30, height: 20))
        #expect(reader.accessibilityFrame(forLineNumber: 9) == .zero)
        #expect(reader.accessibilityPageContent() == "one\ntwo\nthree")
        #expect(asked.allSatisfy { $0 == "n" })
        let trailing = UIKitFakeTextClient("a\n")
        rig.bridge.testTextClient { _ in trailing }
        #expect(reader.accessibilityContent(forLineNumber: 0) == "a")
        #expect(reader.accessibilityContent(forLineNumber: 1)?.isEmpty == true)
        #expect(reader.accessibilityContent(forLineNumber: 2) == nil)
        let empty = UIKitFakeTextClient("")
        rig.bridge.testTextClient { _ in empty }
        #expect(reader.accessibilityContent(forLineNumber: 0)?.isEmpty == true)
        rig.bridge.testTextClient { _ in nil }
        #expect(reader.accessibilityContent(forLineNumber: 0) == nil, "no client: nothing")
        #expect(reader.accessibilityPageContent() == nil)
    }

    /// **A joined selection keeps each block its own element (`UV-F`).** While the selection spans blocks the client reports the
    /// container's id, which names no block, so no block is vended and each keeps its element; once it narrows to one block the client
    /// reports that block's id and the view stands for it alone. Mutation: vend for the focused node without comparing the client's id
    /// (the first block then answers the view while the selection spans).
    @Test func aJoinedSelectionKeepsEachBlock() throws {
        let rig = try Rig()
        let items = ["m1": field("First", [.textEntry]), "m2": field("Second", [.textEntry])]
        rig.set(items, roots: ["m1", "m2"], tree: tree([("m1", .textField), ("m2", .textField)], focused: "m1"))
        let joined = UIKitFakeTextClient("first\nsecond")
        joined.fakeKind = .joined
        rig.focus(joined, node: "doc")   // the selection spans: the container's id
        let view = try #require(rig.view)
        #expect(isSame(rig.bridge.testObject("m1"), rig.bridge.testElement("m1")))
        #expect(isSame(rig.bridge.testObject("m2"), rig.bridge.testElement("m2")))
        #expect(!view.isAccessibilityElement)
        joined.nodeName = "m2"   // narrowed to the second block
        rig.set(items, roots: ["m1", "m2"], tree: tree([("m1", .textField), ("m2", .textField)], focused: "m2"))
        #expect(isSame(rig.bridge.testObject("m2"), view))
        #expect(isSame(rig.bridge.testObject("m1"), rig.bridge.testElement("m1")), "the other block keeps its own")
    }

    /// **Without a client nothing runs (`UV-F`).** A text focus with no VoiceOver, Switch Control or XCUITest builds no map, makes no
    /// element, posts nothing and never asks for a client; the core's closure to the client is not called by a window that nobody reads.
    /// Mutation: drop the `isActive` guard of `textClientDidChange()` (the map is then built).
    @Test func noClientMeansNoTextWork() throws {
        let rig = try Rig()
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "f"))
        var asked = 0
        rig.bridge.testTextClient { _ in asked += 1; return nil }
        let builds = rig.bridge.mapBuildCount, created = rig.bridge.createdElementCount
        let client = rig.focus(UIKitFakeTextClient("Ada"), node: "f")
        rig.window.setTestClient(nil)
        rig.focus(client, node: "f")
        #expect(!rig.bridge.isActive)
        #expect(rig.bridge.mapBuildCount == builds && rig.bridge.createdElementCount == created, "no map and no element")
        #expect(rig.poster.posts.isEmpty && asked == 0)
    }

    /// **A change of object is a focus move (`UV-F`).** The view taking the field after the tree named it, and giving it back at a blur, each post a
    /// layout change naming the object VoiceOver should land on: the view, then the plain element; a switch to another field posts
    /// nothing for the old one. Mutation: remove the `textClientDidChange()` call from `setTextInputClient` (no post).
    @Test func aChangeOfObjectIsAFocusMove() throws {
        let rig = try Rig()
        rig.bridge.clientDidRead()
        rig.bridge.publish(Self.nodes(focused: nil))
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "f"))
        rig.poster.posts.removeAll()
        let client = rig.focus(UIKitFakeTextClient("Ada"), node: "f")
        let view = try #require(rig.view)
        #expect(rig.poster.layoutPosts.count == 1)
        #expect(isSame(rig.poster.layoutPosts.first.map { $0.argument as AnyObject }, view))
        rig.window.setTestClient(nil)
        #expect(rig.poster.layoutPosts.count == 2)
        #expect(isSame(rig.poster.layoutPosts.last.map { $0.argument as AnyObject }, rig.bridge.testElement("f")))
        rig.focus(client, node: "f")
        rig.poster.posts.removeAll()
        rig.focus(UIKitFakeTextClient(""), node: "g")   // the client moved on; the tree has not
        #expect(rig.poster.posts.isEmpty, "no post for the field that was left")
    }

    /// **A focused field is left to stage 2's own reveal while the keyboard is up (`UV-F`).** VoiceOver's cursor arriving at the view
    /// asks the core for no scroll then, since the keyboard's reveal keeps the field above it; with the keyboard down, or at another
    /// element, the cursor reveals as before. Mutation: drop the keyboard guard in `reveal(_:)` (the first count is 1).
    @Test func aFocusedFieldIsLeftToTheKeyboardsReveal() throws {
        let rig = try Rig()
        rig.set(Self.items, roots: Self.roots, tree: Self.nodes(focused: "f"))
        rig.focus(UIKitFakeTextClient("Ada"), node: "f")
        var requests = 0
        rig.bridge.testOnScroll { _ in requests += 1; return nil }
        rig.bridge.keyboardIsUp = { true }
        rig.bridge.testReveal("f")
        #expect(requests == 0, "the keyboard's reveal owns the focused field")
        rig.bridge.testReveal("g")
        #expect(requests == 1, "another element is revealed as before")
        rig.bridge.keyboardIsUp = { false }
        rig.bridge.testReveal("f")
        #expect(requests == 2, "with no keyboard the cursor reveals the field")
    }
}
#endif
