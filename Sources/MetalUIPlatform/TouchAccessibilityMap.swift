import MetalUICore

/// What a touch platform's accessibility should show for one `AccessibilityTree` (`UV-B`). Pure; no UIKit.
package struct TouchAccessibilityKey: Hashable {
    /// `itself`: the element a container contributes for its own press or text, before its children.
    package enum Facet: Hashable { case node, itself }
    package var id: AccessibilityNodeID
    package var facet: Facet
    package init(_ id: AccessibilityNodeID, _ facet: Facet = .node) {
        self.id = id
        self.facet = facet
    }
}

package struct TouchAccessibilityTraits: OptionSet, Hashable, Sendable {
    package let rawValue: UInt32
    package init(rawValue: UInt32) { self.rawValue = rawValue }
    package static let button = TouchAccessibilityTraits(rawValue: 1 << 0)
    package static let link = TouchAccessibilityTraits(rawValue: 1 << 1)
    package static let header = TouchAccessibilityTraits(rawValue: 1 << 2)
    package static let image = TouchAccessibilityTraits(rawValue: 1 << 3)
    package static let selected = TouchAccessibilityTraits(rawValue: 1 << 4)
    package static let staticText = TouchAccessibilityTraits(rawValue: 1 << 5)
    package static let notEnabled = TouchAccessibilityTraits(rawValue: 1 << 6)
    package static let updatesFrequently = TouchAccessibilityTraits(rawValue: 1 << 7)
    package static let adjustable = TouchAccessibilityTraits(rawValue: 1 << 8)
    package static let toggleButton = TouchAccessibilityTraits(rawValue: 1 << 9)
    package static let textEntry = TouchAccessibilityTraits(rawValue: 1 << 10)
    package static let secureTextEntry = TouchAccessibilityTraits(rawValue: 1 << 11)
    package static let textArea = TouchAccessibilityTraits(rawValue: 1 << 12)
}

package enum TouchAccessibilityContainer: Sendable { case none, semanticGroup, dataTable }

package enum TouchAccessibilityValue: Equatable {
    case text(String)
    /// A fraction; the bridge formats it in the user's locale.
    case percent(Double)
    case color(red: Double, green: Double, blue: Double, opacity: Double)
}

package struct TouchAccessibilityAction: Equatable {
    package var name: String
    package var request: AccessibilityRequest
    package init(name: String, request: AccessibilityRequest) {
        self.name = name
        self.request = request
    }
}

package struct TouchAccessibilityItem: Equatable {
    package var isElement: Bool
    /// `[]` for an element.
    package var children: [TouchAccessibilityKey]
    package var container: TouchAccessibilityContainer
    package var isModal: Bool
    package var label: String?
    package var value: TouchAccessibilityValue?
    package var hint: String?
    package var identifier: String?
    package var traits: TouchAccessibilityTraits
    package var isExpanded: Bool?
    /// nil: the platform simulates a touch.
    package var activation: AccessibilityRequest?
    package var increment: AccessibilityRequest?
    package var decrement: AccessibilityRequest?
    package var customActions: [TouchAccessibilityAction]
    /// Data table cells and headers.
    package var rowIndex: Int?
    package var columnIndex: Int?
    /// The data table itself.
    package var rowCount: Int?
    package var columnCount: Int?

    /// An empty container.
    package init() {
        isElement = false
        children = []
        container = .semanticGroup
        isModal = false
        traits = []
        customActions = []
    }
}

package struct TouchAccessibilityMap {
    package private(set) var roots: [TouchAccessibilityKey]
    private var items: [TouchAccessibilityKey: TouchAccessibilityItem]
    private var parents: [TouchAccessibilityKey: TouchAccessibilityKey]
    /// The one root that hides the rest (a menu or alert drawn over the window), else nil. `roots` is then just it.
    package private(set) var modalRoot: AccessibilityNodeID?

    package func item(_ key: TouchAccessibilityKey) -> TouchAccessibilityItem? { items[key] }
    package func parent(of key: TouchAccessibilityKey) -> TouchAccessibilityKey? { parents[key] }

    /// The first element at or under `id`: where a cursor sent to that node lands.
    package func element(for id: AccessibilityNodeID) -> TouchAccessibilityKey? {
        var pending = [TouchAccessibilityKey(id)]
        while let key = pending.popLast() {
            if let own = items[TouchAccessibilityKey(key.id, .itself)], own.isElement { return TouchAccessibilityKey(key.id, .itself) }
            guard let item = items[key] else { continue }
            if item.isElement { return key }
            pending.append(contentsOf: item.children.reversed())
        }
        return nil
    }

    /// The map of `tree`. A stub until Task 3 (`UV-B`): empty.
    package init(_ tree: AccessibilityTree) {
        roots = []
        items = [:]
        parents = [:]
    }

    /// A map made by hand, for the bridge's tests; parents are derived.
    package init(roots: [TouchAccessibilityKey], items: [TouchAccessibilityKey: TouchAccessibilityItem]) {
        self.roots = roots
        self.items = items
        var parents: [TouchAccessibilityKey: TouchAccessibilityKey] = [:]
        for (key, item) in items { for child in item.children { parents[child] = key } }
        self.parents = parents
    }
}
