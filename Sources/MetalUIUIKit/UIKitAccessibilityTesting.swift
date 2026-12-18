#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// A test seam: the iOSDemo tests are another package and cannot name the `package` map types, so they build a map from these
/// plain values. Nothing in the backend uses it.
struct UIKitAccessibilityTestItem {
    enum Trait: CaseIterable {
        case button, link, header, image, selected, staticText, notEnabled, updatesFrequently, adjustable, toggleButton,
             textEntry, secureTextEntry, textArea
    }
    enum Container { case none, semanticGroup, dataTable }
    enum Value { case text(String), percent(Double), color(red: Double, green: Double, blue: Double, opacity: Double) }

    var isElement = true
    var children: [String] = []
    var container = Container.none
    var isModal = false
    var label: String?
    var value: Value?
    var hint: String?
    var identifier: String?
    var traits: Set<Trait> = []
    var isExpanded: Bool?
    var activation: MetalUIPlatform.AccessibilityRequest?
    var increment: MetalUIPlatform.AccessibilityRequest?
    var decrement: MetalUIPlatform.AccessibilityRequest?
    var customActions: [(name: String, request: MetalUIPlatform.AccessibilityRequest)] = []
    var rowIndex: Int?, columnIndex: Int?, rowCount: Int?, columnCount: Int?

    /// An element with a label.
    static func element(_ label: String? = nil) -> UIKitAccessibilityTestItem {
        var item = UIKitAccessibilityTestItem()
        item.label = label
        return item
    }

    /// A container of the named children.
    static func group(_ children: [String]) -> UIKitAccessibilityTestItem {
        var item = UIKitAccessibilityTestItem()
        item.isElement = false
        item.children = children
        item.container = .semanticGroup
        return item
    }

    fileprivate static func key(_ name: String) -> TouchAccessibilityKey {
        name.hasSuffix("#self") ? TouchAccessibilityKey(AccessibilityNodeID(String(name.dropLast(5))), .itself)
                                : TouchAccessibilityKey(AccessibilityNodeID(name))
    }

    fileprivate var resolved: TouchAccessibilityItem {
        var item = TouchAccessibilityItem()
        item.isElement = isElement
        item.children = children.map(Self.key)
        item.container = switch container { case .none: .none; case .semanticGroup: .semanticGroup; case .dataTable: .dataTable }
        item.isModal = isModal
        item.label = label
        item.value = switch value {
        case .text(let text): .text(text)
        case .percent(let fraction): .percent(fraction)
        case .color(let red, let green, let blue, let opacity): .color(red: red, green: green, blue: blue, opacity: opacity)
        case nil: nil
        }
        item.hint = hint
        item.identifier = identifier
        let table: [Trait: TouchAccessibilityTraits] = [
            .button: .button, .link: .link, .header: .header, .image: .image, .selected: .selected, .staticText: .staticText,
            .notEnabled: .notEnabled, .updatesFrequently: .updatesFrequently, .adjustable: .adjustable,
            .toggleButton: .toggleButton, .textEntry: .textEntry, .secureTextEntry: .secureTextEntry, .textArea: .textArea
        ]
        for trait in traits { if let mapped = table[trait] { item.traits.insert(mapped) } }
        item.isExpanded = isExpanded
        item.activation = activation
        item.increment = increment
        item.decrement = decrement
        item.customActions = customActions.map { TouchAccessibilityAction(name: $0.name, request: $0.request) }
        item.rowIndex = rowIndex
        item.columnIndex = columnIndex
        item.rowCount = rowCount
        item.columnCount = columnCount
        return item
    }

    /// Replaces the bridge's map and tree with a hand-made one. A name ending in `#self` is that node's self element.
    @MainActor static func install(_ items: [String: UIKitAccessibilityTestItem], roots: [String], tree: AccessibilityTree = .empty,
                                   on bridge: UIKitAccessibilityBridge) {
        var resolved: [TouchAccessibilityKey: TouchAccessibilityItem] = [:]
        for (name, item) in items { resolved[key(name)] = item.resolved }
        bridge.setMapForTesting(TouchAccessibilityMap(roots: roots.map(key), items: resolved), tree: tree)
    }
}

extension UIKitAccessibilityBridge {
    /// The object for a node name, or `name#self` for a self element.
    func testElement(_ name: String) -> UIKitAccessibilityElement { element(for: UIKitAccessibilityTestItem.key(name)) }

    func testReveal(_ name: String) { reveal(UIKitAccessibilityTestItem.key(name)) }

    func testScroll(_ name: String?, _ direction: UIAccessibilityScrollDirection) -> Bool {
        scroll(name.map(UIKitAccessibilityTestItem.key), direction)
    }
}

extension UIKitAccessibilityBridge {
    /// The object UIKit is given for a node name (`UV-F`): the text input view or the element.
    func testObject(_ name: String) -> AnyObject { object(for: UIKitAccessibilityTestItem.key(name)) }

    /// Installs the core's client entry for an unfocused text node: `handler` answers the node's name.
    func testTextClient(_ handler: @escaping (String) -> UIKitFakeTextClient?) {
        onTextClient = { handler("\($0.base)") }
    }
}

/// The scroll entry's request and answer in plain values.
enum UIKitAccessibilityTestScroll: Equatable {
    enum Side { case below, above, right, left }
    case reveal(String)
    case page(String?, Side)
}

extension UIKitAccessibilityBridge {
    /// Installs the window's scroll entry: `handler` answers `(offset, viewport, content)`, or nil when nothing moved.
    func testOnScroll(_ handler: @escaping (UIKitAccessibilityTestScroll) -> (offset: Double, viewport: Double, content: Double)?) {
        onScroll = { request in
            let plain: UIKitAccessibilityTestScroll
            switch request {
            case .reveal(let id): plain = .reveal("\(id.base)")
            case .page(let id, let side):
                let mapped: UIKitAccessibilityTestScroll.Side = switch side {
                case .below: .below
                case .above: .above
                case .right: .right
                case .left: .left
                }
                plain = .page(id.map { "\($0.base)" }, mapped)
            }
            return handler(plain).map { AccessibilityScrollStatus(offset: $0.offset, viewport: $0.viewport, content: $0.content) }
        }
    }
}

extension UIKitAccessibilityElement {
    /// The node name, with `#self` for a self element.
    var testName: String { "\(key.id.base)" + (key.facet == .itself ? "#self" : "") }
}
#endif
