#if os(iOS)
import Testing
import MetalUI
import MetalUIPlatform
import UIKit
@testable import MetalUIUIKit

private typealias Item = UIKitAccessibilityTestItem

@MainActor private final class StaticSignal: UIKitAccessibilityClientSignal {
    var isClientRunning = false
    func observe(_ handler: @escaping @MainActor () -> Void) {}
}

@MainActor private final class NullPoster: UIKitAccessibilityPosting {
    func post(_ notification: UIAccessibility.Notification, _ argument: Any?) {}
}

private func bounds(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> Bounds<Pixels> {
    Bounds(origin: Point(x: Pixels(x), y: Pixels(y)), size: Size(width: Pixels(w), height: Pixels(h)))
}

private func element(_ label: String? = nil, _ configure: (inout Item) -> Void = { _ in }) -> Item {
    var item = Item.element(label)
    configure(&item)
    return item
}

private func group(_ children: [String], _ configure: (inout Item) -> Void = { _ in }) -> Item {
    var item = Item.group(children)
    configure(&item)
    return item
}

private func shape(_ x: Float, _ y: Float, _ w: Float, _ h: Float, visible: Bounds<Pixels>? = nil) -> AccessibilityGeometry {
    let frame = bounds(x, y, w, h)
    return AccessibilityGeometry(frame: frame, visibleFrame: visible ?? frame)
}

/// A tree of buttons with the given geometry; `children` fills the published tree's parents.
private func tree(_ nodes: [(String, AccessibilityGeometry)], children: [String: [String]] = [:], roots: [String]? = nil) -> AccessibilityTree {
    var table: [AccessibilityNodeID: AccessibilityNode] = [:]
    var geometry: [AccessibilityNodeID: AccessibilityGeometry] = [:]
    for (name, value) in nodes {
        var node = AccessibilityNode(role: .button, label: name)
        node.children = (children[name] ?? []).map { AccessibilityNodeID($0) }
        table[AccessibilityNodeID(name)] = node
        geometry[AccessibilityNodeID(name)] = value
    }
    return AccessibilityTree(roots: (roots ?? nodes.map(\.0)).map { AccessibilityNodeID($0) }, nodes: table, geometry: geometry, focused: nil)
}

@MainActor private struct Rig {
    let window: UIKitWindow
    let bridge: UIKitAccessibilityBridge
    final class Log { var requests: [MetalUIPlatform.AccessibilityRequest] = [] }
    let log = Log()

    init() throws {
        window = try UIKitTestSupport.window(points: CGSize(width: 390, height: 844), scale: 2)
        bridge = UIKitAccessibilityBridge(hostView: window.hostView, signal: StaticSignal(), poster: NullPoster())
        window.hostView.accessibilityBridge = bridge
    }

    /// Answers `answer` to every request and logs them.
    func install(answer: Bool = true) {
        let log = log
        bridge.onRequest = { log.requests.append($0); return answer }
    }

    func set(_ items: [String: Item], roots: [String], tree: AccessibilityTree = .empty) {
        Item.install(items, roots: roots, tree: tree, on: bridge)
    }

    func element(_ name: String) -> UIKitAccessibilityElement { bridge.testElement(name) }
}

@Suite @MainActor struct AccessibilityElementTests {
    /// **The cursor does not jump: the same node is the same object, and it reads the new label and frame (`UV-C`).**
    /// Mutation: make a new object on every `element(for:)`.
    @Test func anElementIsTheSameObjectAcrossPublishes() throws {
        let rig = try Rig()
        rig.set(["n": element("A")], roots: ["n"], tree: tree([("n", shape(0, 0, 10, 10))]))
        let first = rig.element("n")
        let firstFrame = first.accessibilityFrame
        rig.set(["n": element("B")], roots: ["n"], tree: tree([("n", shape(30, 0, 10, 10))]))
        let second = rig.element("n")
        #expect(first === second)
        #expect(second.accessibilityLabel == "B")
        #expect(second.accessibilityFrame.minX == firstFrame.minX + 30)
        #expect(rig.bridge.createdElementCount == 1)
    }

    /// **A removed node's object is detached and answers nothing; an id that returns is a new object (`AB-D`).**
    /// Mutation: do not call `detach()` in `publish`.
    @Test func aRemovedElementIsDetached() throws {
        let rig = try Rig()
        rig.install()
        let node = AccessibilityNodeID("n")
        let item = element("A") {
            $0.activation = .press(node)
            $0.customActions = [(name: "X", request: .showMenu(node))]
        }
        rig.set(["n": item], roots: ["n"], tree: tree([("n", shape(0, 0, 10, 10))]))
        let old = rig.element("n")
        #expect(old.isAccessibilityElement)
        rig.bridge.publish(AccessibilityTree.empty)
        #expect(old.isDetached)
        #expect(!old.isAccessibilityElement)
        #expect(old.accessibilityLabel == nil)
        #expect(old.accessibilityFrame == .zero)
        #expect(old.accessibilityActivate() == false)
        #expect(rig.log.requests.isEmpty)
        rig.set(["n": item], roots: ["n"])
        #expect(rig.element("n") !== old)
    }

    /// **Objects are made when read, not when published: a container of 1,000 rows makes the rows one at a time.**
    /// Mutation: make every child in `accessibilityElementCount()`.
    @Test func onlyReadElementsAreMade() throws {
        let rig = try Rig()
        var items: [String: Item] = [:]
        let rows = (0..<1000).map { "row\($0)" }
        for row in rows { items[row] = element("r") }
        items["list"] = group(rows)
        rig.set(items, roots: ["list"])
        let view = rig.window.hostView
        #expect(view.accessibilityElementCount() == 1)
        let root = try #require(view.accessibilityElement(at: 0) as? UIKitAccessibilityElement)
        #expect(root.accessibilityElementCount() == 1000)
        let row = try #require(root.accessibilityElement(at: 500) as? UIKitAccessibilityElement)
        #expect(row.accessibilityLabel == "r")
        #expect(root.index(ofAccessibilityElement: row) == 500)
        #expect(rig.bridge.createdElementCount <= 2)
    }

    /// **Every trait, value and state reaches UIKit.** Mutation: drop `.toggleButton` from the mapping.
    @Test func traitsValuesAndStatesReachUIKit() throws {
        let rig = try Rig()
        let pairs: [(Item.Trait, UIAccessibilityTraits)] = [
            (.button, .button), (.link, .link), (.header, .header), (.image, .image), (.selected, .selected),
            (.staticText, .staticText), (.notEnabled, .notEnabled), (.updatesFrequently, .updatesFrequently),
            (.adjustable, .adjustable), (.toggleButton, .toggleButton)
        ]
        var items: [String: Item] = [:]
        for (index, pair) in pairs.enumerated() { items["t\(index)"] = element { $0.traits = [pair.0] } }
        items["none"] = element()
        items["pct"] = element { $0.value = .percent(0.4) }
        items["text"] = element { $0.value = .text("hello") }
        items["color"] = element { $0.value = .color(red: 1, green: 0, blue: 0, opacity: 1) }
        items["open"] = element { $0.isExpanded = true }
        items["shut"] = element { $0.isExpanded = false }
        items["hint"] = element { $0.hint = "Does it"; $0.identifier = "the.id" }
        items["modal"] = group([]) { $0.isModal = true }
        rig.set(items, roots: [])
        for (index, pair) in pairs.enumerated() {
            #expect(rig.element("t\(index)").accessibilityTraits == pair.1, "trait \(index)")
        }
        #expect(rig.element("none").accessibilityTraits.isEmpty)
        #expect(rig.element("none").accessibilityValue == nil)
        #expect(rig.element("text").accessibilityValue == "hello")
        UIKitAccessibilityElement.localeOverride = Locale(identifier: "en_US")
        #expect(rig.element("pct").accessibilityValue == "40%")
        UIKitAccessibilityElement.localeOverride = Locale(identifier: "de_DE")
        #expect(rig.element("pct").accessibilityValue == "40\u{A0}%")
        UIKitAccessibilityElement.localeOverride = nil
        let name = try #require(rig.element("color").accessibilityValue)
        #expect(name == UIColor(red: 1, green: 0, blue: 0, alpha: 1).accessibilityName)
        #expect(!name.isEmpty)
        #expect(rig.element("open").accessibilityExpandedStatus == .expanded)
        #expect(rig.element("shut").accessibilityExpandedStatus == .collapsed)
        #expect(rig.element("none").accessibilityExpandedStatus == .unsupported)
        #expect(rig.element("hint").accessibilityHint == "Does it")
        #expect(rig.element("hint").accessibilityIdentifier == "the.id")
        #expect(rig.element("modal").accessibilityViewIsModal)
        #expect(rig.element("modal").accessibilityContainerType == .semanticGroup)
        #expect(rig.element("none").accessibilityContainerType == .none)
        #expect(rig.element("none").accessibilityPath == nil)
        #expect(rig.element("none").accessibilityElements == nil)
    }

    /// **Text elements carry the system's traits for a field, a secure field and a text view.** The source is replaced by marker
    /// bits, since UIKit gives the real ones only once an accessibility client runs. Mutation: answer `[]` for them.
    @Test func textTraitsAreTheSystemsOwn() throws {
        let rig = try Rig()
        let marker: (UIKitAccessibilityElement.TextKind) -> UIAccessibilityTraits = {
            switch $0 {
            case .field: UIAccessibilityTraits(rawValue: 1 << 50)
            case .secureField: UIAccessibilityTraits(rawValue: 1 << 51)
            case .view: UIAccessibilityTraits(rawValue: 1 << 52)
            }
        }
        let original = UIKitAccessibilityElement.textTraits
        UIKitAccessibilityElement.textTraits = marker
        defer { UIKitAccessibilityElement.textTraits = original }
        rig.set(["f": element { $0.traits = [.textEntry] },
                 "s": element { $0.traits = [.textEntry, .secureTextEntry] },
                 "a": element { $0.traits = [.textArea, .notEnabled] },
                 "b": element { $0.traits = [.button] }], roots: [])
        #expect(rig.element("f").accessibilityTraits == marker(.field))
        #expect(rig.element("s").accessibilityTraits == marker(.secureField))
        #expect(rig.element("a").accessibilityTraits == marker(.view).union(.notEnabled))
        #expect(rig.element("b").accessibilityTraits == .button)
        UIKitAccessibilityElement.textTraits = original
        // The default source asks the system's own classes.
        #expect(rig.element("f").accessibilityTraits == UITextField().accessibilityTraits)
        #expect(rig.element("a").accessibilityTraits == UITextView().accessibilityTraits.union(.notEnabled))
    }

    /// **The text field that has the focus says it is editing, so XCUITest's `typeText` finds the keyboard's owner (iOS stage 2, Task 13).**
    /// Without the trait `typeText` fails with "Neither element nor any descendant has keyboard focus". Only the focused text node has
    /// it, never a button. Mutation: insert the trait for every text node, or never.
    @Test func theFocusedTextFieldCarriesTheEditingTrait() throws {
        let rig = try Rig()
        let items = ["f": element { $0.traits = [.textEntry] }, "g": element { $0.traits = [.textEntry] },
                     "b": element { $0.traits = [.button] }]
        let nodes = tree([("f", shape(0, 0, 100, 20)), ("g", shape(0, 30, 100, 20)), ("b", shape(0, 60, 100, 20))])
        rig.set(items, roots: ["f", "g", "b"], tree: nodes)
        #expect(!rig.element("f").accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "nothing is focused")
        var focused = nodes
        focused.focused = AccessibilityNodeID("f")
        rig.set(items, roots: ["f", "g", "b"], tree: focused)
        #expect(rig.element("f").accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "the focused field is editing")
        #expect(!rig.element("g").accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "another field is not")
        focused.focused = AccessibilityNodeID("b")
        rig.set(items, roots: ["f", "g", "b"], tree: focused)
        #expect(!rig.element("b").accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "a button is never editing")
        #expect(!rig.element("f").accessibilityTraits.contains(UIKitAccessibilityElement.isEditingTrait), "focus moved away")
    }

    /// **An empty answer from the system is not kept (Task 6, note 1).** UIKit returns `[]` for a text field's traits until an
    /// accessibility client has loaded its support; a first read before that (XCUITest, Voice Control) must not leave the process
    /// with `[]` for good. The first ask is empty, the second real, and the real one is then kept without asking again.
    /// Mutation: keep whatever was asked first (the second assertion reads `[]`).
    @Test func anEmptySystemAnswerForTextTraitsIsNotKept() throws {
        let original = UIKitAccessibilityElement.systemTextTraits
        UIKitAccessibilityElement.forgetKeptTextTraits()
        defer {
            UIKitAccessibilityElement.systemTextTraits = original
            UIKitAccessibilityElement.forgetKeptTextTraits()
        }
        let real = UIAccessibilityTraits(rawValue: 1 << 50)
        var asked = 0
        UIKitAccessibilityElement.systemTextTraits = { _ in
            asked += 1
            return asked == 1 ? [] : real
        }
        let traits = UIKitAccessibilityElement.textTraits
        #expect(traits(.field).isEmpty, "before UIKit's support is loaded")
        #expect(traits(.field) == real, "after it is")
        #expect(traits(.field) == real && asked == 2, "kept once it is not empty")
        #expect(traits(.view) == real && asked == 3, "each kind on its own")
    }

    /// **Activation sends the item's request and answers the window's answer; no request or no handler answers `false`, and a
    /// disabled element sends nothing.** Mutation: always answer `true`.
    @Test func activationSendsItsRequestAndAnswersTheWindowsAnswer() throws {
        let rig = try Rig()
        let node = AccessibilityNodeID("b")
        rig.set(["b": element { $0.activation = .press(node) },
                 "none": element(),
                 "off": element { $0.activation = .press(node); $0.traits = [.notEnabled] },
                 "field": element { $0.activation = .focus(node) }], roots: [])
        #expect(rig.element("b").accessibilityActivate() == false, "no handler")
        rig.install(answer: true)
        #expect(rig.element("b").accessibilityActivate() == true)
        #expect(rig.log.requests == [.press(node)])
        #expect(rig.element("none").accessibilityActivate() == false, "UIKit simulates a touch")
        #expect(rig.element("off").accessibilityActivate() == false)
        #expect(rig.element("field").accessibilityActivate() == true)
        #expect(rig.log.requests == [.press(node), .focus(node)])
        rig.install(answer: false)
        #expect(rig.element("b").accessibilityActivate() == false, "the window's answer")
        rig.set(["adj": element { $0.increment = .increment(node); $0.decrement = .decrement(node); $0.traits = [.adjustable] },
                 "none": element()], roots: [])
        rig.install()
        rig.element("adj").accessibilityIncrement()
        rig.element("adj").accessibilityDecrement()
        #expect(rig.log.requests.suffix(2) == [.increment(node), .decrement(node)])
        #expect(rig.element("adj").accessibilityRespondsToUserInteraction)
        #expect(!rig.element("none").accessibilityRespondsToUserInteraction)
    }

    /// **A custom action sends its request; a detached element's does nothing.** Mutation: do not check detachment.
    @Test func customActionsSendTheirRequests() throws {
        let rig = try Rig()
        rig.install()
        let node = AccessibilityNodeID("n")
        rig.set(["n": element { $0.customActions = [(name: "One", request: .customAction(node, 0)),
                                                    (name: "Two", request: .customAction(node, 1))] }], roots: ["n"],
                tree: tree([("n", shape(0, 0, 10, 10))]))
        let target = rig.element("n")   // held, as VoiceOver holds what it was given
        let actions = try #require(target.accessibilityCustomActions)
        #expect(actions.map(\.name) == ["One", "Two"])
        #expect(actions[1].actionHandler?(actions[1]) == true)
        #expect(rig.log.requests == [.customAction(node, 1)])
        rig.bridge.publish(AccessibilityTree.empty)
        #expect(target.isDetached)
        #expect(actions[0].actionHandler?(actions[0]) == false)
        #expect(rig.log.requests.count == 1)
    }

    /// **Frames are converted when asked, so a moved host view is followed; the activation point is in the visible part.**
    /// Mutation: cache the converted frame at first read.
    @Test func framesAreConvertedWhenAsked() throws {
        let rig = try Rig()
        rig.set(["n": element("n")], roots: ["n"], tree: tree([("n", shape(10, 20, 100, 100, visible: bounds(10, 20, 100, 20)))]))
        // A window outside a scene converts nothing, so the conversion is a stand-in that follows a moving origin.
        var offset: CGFloat = 0
        rig.bridge.convertToScreen = { rect, _ in rect.offsetBy(dx: offset, dy: 0) }
        let target = rig.element("n")
        let before = target.accessibilityFrame
        let point = target.accessibilityActivationPoint
        #expect(before.size == CGSize(width: 100, height: 100))
        #expect(abs(point.x - (before.minX + 50)) < 0.01)
        #expect(abs(point.y - (before.minY + 10)) < 0.01, "the middle of the visible 20 points")
        offset += 50
        let after = target.accessibilityFrame
        #expect(abs(after.minX - (before.minX + 50)) < 0.01)
        #expect(after.size == before.size)
        #expect(abs(target.accessibilityActivationPoint.x - (point.x + 50)) < 0.01)
    }

    /// **A hit finds the topmost element by layer and order, goes up from a non-element to the nearest one, and uses the visible
    /// frame.** Mutation: test `frame` instead of `visibleFrame` in `hitTest`.
    @Test func aHitFindsTheTopmostElement() throws {
        let rig = try Rig()
        var above = shape(0, 0, 100, 100)
        above.layer = 1
        var decoration = shape(0, 0, 100, 100)
        decoration.order = 9
        let clipped = shape(0, 200, 100, 100, visible: bounds(0, 200, 0, 0))
        let published = tree([("under", shape(0, 0, 100, 100)), ("over", above), ("card", shape(0, 0, 100, 100)), ("art", decoration), ("row", clipped)],
                             children: ["card": ["art"]], roots: ["under", "over", "card", "row"])
        let names = ["under", "over", "card", "row"]
        rig.set(names.reduce(into: [:]) { $0[$1] = element($1) }, roots: names, tree: published)
        let topmost = rig.bridge.hitTest(CGPoint(x: 10, y: 10)) as? UIKitAccessibilityElement
        #expect(topmost?.testName == "over", "layer 1 beats order 9 on layer 0")
        #expect(rig.bridge.hitTest(CGPoint(x: 10, y: 250)) == nil, "a clipped row is not hit")
        // Without the upper layer the decoration's parent answers.
        let flat = tree([("under", shape(0, 0, 100, 100)), ("card", shape(0, 0, 100, 100)), ("art", decoration)],
                        children: ["card": ["art"]], roots: ["under", "card"])
        rig.set(["under": element("under"), "card": element("card")], roots: ["under", "card"], tree: flat)
        let nearest = rig.bridge.hitTest(CGPoint(x: 10, y: 10)) as? UIKitAccessibilityElement
        #expect(nearest?.testName == "card")
    }

    /// **Containers and children agree both ways: the child's container lists it, and count, `at` and index match.**
    /// Mutation: answer the host view as every child's container.
    @Test func theContainersTalkBothWays() throws {
        let rig = try Rig()
        rig.set(["root": group(["mid"]), "mid": group(["mid#self", "l1", "l2"]), "mid#self": element("mid"),
                 "l1": element("1"), "l2": element("2")], roots: ["root"])
        #expect(isSame(rig.element("root").accessibilityContainer as AnyObject?, rig.window.hostView))
        for name in ["root", "mid"] {
            let parent = rig.element(name)
            let count = parent.accessibilityElementCount()
            let listed = try #require(parent.accessibilityElements)
            #expect(listed.count == count)
            for index in 0..<count {
                let child = try #require(parent.accessibilityElement(at: index) as? UIKitAccessibilityElement)
                #expect(child === (listed[index] as AnyObject))
                #expect(isSame(child.accessibilityContainer as AnyObject?, parent))
                #expect(parent.index(ofAccessibilityElement: child) == index)
            }
            #expect(parent.accessibilityElement(at: count) == nil)
        }
        #expect(rig.element("mid").accessibilityElementCount() == 3, "the self element first")
        #expect(isSame(rig.element("mid#self").accessibilityContainer as AnyObject?, rig.element("mid")))
        #expect(rig.element("mid").index(ofAccessibilityElement: NSObject()) == NSNotFound)
    }

    /// **A data table answers counts, and cells and headers of realised rows only.** Mutation: answer the row count as the
    /// number of realised rows.
    @Test func aDataTableAnswersForRealisedCellsOnly() throws {
        let rig = try Rig()
        func cell(_ row: Int?, _ column: Int?, header: Bool = false) -> Item {
            element("\(row ?? -1),\(column ?? -1)") {
                $0.rowIndex = row
                $0.columnIndex = column
                if header { $0.traits = [.header] }
            }
        }
        let names = ["h0", "h1", "c00", "c01", "c10", "c11"]
        let items: [String: Item] = [
            "h0": cell(nil, 0, header: true), "h1": cell(nil, 1, header: true),
            "c00": cell(0, 0), "c01": cell(0, 1), "c10": cell(1, 0), "c11": cell(1, 1),
            "t": group(names) { $0.container = .dataTable; $0.rowCount = 100; $0.columnCount = 2 }
        ]
        rig.set(items, roots: ["t"])
        let table = try #require(rig.element("t") as? UIKitAccessibilityTableElement)
        #expect(table.accessibilityRowCount() == 100)
        #expect(table.accessibilityColumnCount() == 2)
        let found = try #require(table.accessibilityDataTableCellElement(forRow: 1, column: 0) as? UIKitAccessibilityCellElement)
        #expect(found.testName == "c10")
        #expect(found.accessibilityRowRange() == NSRange(location: 1, length: 1))
        #expect(found.accessibilityColumnRange() == NSRange(location: 0, length: 1))
        #expect(table.accessibilityDataTableCellElement(forRow: 50, column: 0) == nil, "an unrealised row")
        let header = try #require(table.accessibilityHeaderElements(forColumn: 1)?.first as? UIKitAccessibilityCellElement)
        #expect(header.testName == "h1")
        #expect(header.accessibilityRowRange().location == NSNotFound)
        #expect(table.accessibilityHeaderElements(forRow: 0) == nil)
        #expect(table.accessibilityHeaderElements(forColumn: 7) == nil)
    }
}
#endif
