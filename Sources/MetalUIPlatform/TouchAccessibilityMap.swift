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
    /// nil: the platform simulates a touch, unless the element is `notEnabled`, which answers `false` and sends nothing.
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
    /// What took the place of an outline row's folded cell and triangle (5.1 item 1).
    private var folded: [AccessibilityNodeID: [TouchAccessibilityKey]]

    package func item(_ key: TouchAccessibilityKey) -> TouchAccessibilityItem? { items[key] }
    package func parent(of key: TouchAccessibilityKey) -> TouchAccessibilityKey? { parents[key] }

    /// The first element at or under `id`: where a cursor sent to that node lands.
    package func element(for id: AccessibilityNodeID) -> TouchAccessibilityKey? {
        var pending = [TouchAccessibilityKey(id)]
        while let key = pending.popLast() {
            if let own = items[TouchAccessibilityKey(key.id, .itself)], own.isElement { return TouchAccessibilityKey(key.id, .itself) }
            guard let item = items[key] else {
                pending.append(contentsOf: (folded[key.id] ?? []).reversed())
                continue
            }
            if item.isElement { return key }
            pending.append(contentsOf: item.children.reversed())
        }
        return nil
    }

    /// The map of `tree` (`UV-B`, spec §5): one pass from the roots.
    package init(_ tree: AccessibilityTree) {
        var builder = TouchAccessibilityBuilder(tree: tree)
        var roots: [TouchAccessibilityKey] = []
        var modal: AccessibilityNodeID?
        if let last = tree.roots.last, let node = tree.nodes[last], node.role == .menu || node.role == .alert {
            modal = last
            roots = builder.build(last, .init())
        } else {
            for id in tree.roots { roots += builder.build(id, .init()) }
        }
        self.roots = roots
        modalRoot = modal
        items = builder.items
        folded = builder.folded
        var parents: [TouchAccessibilityKey: TouchAccessibilityKey] = [:]
        for (key, item) in builder.items { for child in item.children { parents[child] = key } }
        self.parents = parents
    }

    /// A map made by hand, for the bridge's tests; parents are derived.
    package init(roots: [TouchAccessibilityKey], items: [TouchAccessibilityKey: TouchAccessibilityItem]) {
        self.roots = roots
        self.items = items
        folded = [:]
        var parents: [TouchAccessibilityKey: TouchAccessibilityKey] = [:]
        for (key, item) in items { for child in item.children { parents[child] = key } }
        self.parents = parents
    }
}

/// The English words the map says; not localised (divergence 1199).
package enum TouchAccessibilityWords {
    package static let increment = "Increment"
    package static let decrement = "Decrement"
    package static let expand = "Expand"
    package static let collapse = "Collapse"
    package static let showMenu = "Show Menu"
    package static let ascending = "Ascending"
    package static let descending = "Descending"
    package static let secureCharacter: Character = "\u{2022}"
}

/// What a `.row` hands to the elements inside it (5.3). A class: `expanded` goes to the first element only.
private final class TouchRowScope {
    let selected: Bool
    let disabled: Bool
    let press: AccessibilityRequest?
    let pressIsExpansion: Bool
    let actions: [TouchAccessibilityAction]
    let extraAction: TouchAccessibilityAction?
    let expanded: Bool?
    /// An outline row's first element is a header (spec 2.3: SwiftUI gives button and header).
    let isOutline: Bool
    var expandedTaken = false

    init(selected: Bool, disabled: Bool, press: AccessibilityRequest?, pressIsExpansion: Bool,
         actions: [TouchAccessibilityAction], extraAction: TouchAccessibilityAction?, expanded: Bool?, isOutline: Bool = false) {
        self.selected = selected
        self.disabled = disabled
        self.press = press
        self.pressIsExpansion = pressIsExpansion
        self.actions = actions
        self.extraAction = extraAction
        self.expanded = expanded
        self.isOutline = isOutline
    }
}

private struct TouchAccessibilityBuilder {
    struct Scope {
        var row: TouchRowScope?
        var dataTable = false
        var tableRow: Int?
    }

    let tree: AccessibilityTree
    var items: [TouchAccessibilityKey: TouchAccessibilityItem] = [:]
    var folded: [AccessibilityNodeID: [TouchAccessibilityKey]] = [:]
    private var visited: Set<AccessibilityNodeID> = []

    init(tree: AccessibilityTree) { self.tree = tree }

    /// The keys `id` contributes to its parent's children: its own, its self element's, or what took its place.
    mutating func build(_ id: AccessibilityNodeID, _ outer: Scope) -> [TouchAccessibilityKey] {
        guard let node = tree.nodes[id], visited.insert(id).inserted else { return [] }
        var scope = outer
        if tree.nativeViews[id] != nil {
            // A hosted native view's node (`NV-I`, `UR-I`): one element in its place among its siblings, with no traits and no
            // children of its own. The bridge vends the view itself for it, else this element (a hidden or detached view).
            var item = element(node, id, scope, own: false)
            item.traits = []
            item.activation = nil
            item.increment = nil
            item.decrement = nil
            item.customActions = []
            let key = TouchAccessibilityKey(id)
            items[key] = item
            return [key]
        }
        if node.role == .table, node.columnCount != nil { scope.dataTable = true }
        if node.role == .row {
            scope.row = rowScope(node, id, dataTable: scope.dataTable)
            if scope.dataTable { scope.tableRow = node.rowIndex }
        }
        if node.role == .incrementor, let keys = buildStepper(node, id, scope) { return keys }
        let key = TouchAccessibilityKey(id)
        if node.role == .cell, scope.dataTable, !hasActionableDescendant(node) {
            var item = element(node, id, scope, own: false)
            if item.label == nil { item.label = joinedTexts(of: node) }
            items[key] = item
            return [key]
        }
        var childKeys: [TouchAccessibilityKey] = []
        var foldedTriangles: [AccessibilityNodeID] = []
        let foldsCells = node.role == .row && node.outlineLevel != nil
        for child in node.children {
            if foldsCells, let cell = tree.nodes[child], cell.role == .cell {
                childKeys += buildFoldedCell(child, cell, scope, &foldedTriangles)
            } else {
                childKeys += build(child, scope)
            }
        }
        for triangle in foldedTriangles { folded[triangle] = childKeys }
        if childKeys.isEmpty {
            if Self.isHidden(role: node.role), !saysOrDoes(node) { return [] }
            items[key] = element(node, id, scope, own: node.role == .row)
            return [key]
        }
        var children: [TouchAccessibilityKey] = []
        var container = TouchAccessibilityItem()
        let own = selfElement(node, id, scope)
        if let own {
            let selfKey = TouchAccessibilityKey(id, .itself)
            items[selfKey] = own
            children.append(selfKey)
        } else {
            container.label = node.label
            container.hint = node.hint
            container.identifier = node.identifier
        }
        container.children = children + childKeys
        container.isModal = node.role == .menu || node.role == .alert || node.role == .sheet
        switch node.role {
        case .row, .cell: container.container = .none
        case .table where node.columnCount != nil:
            container.container = .dataTable
            container.rowCount = node.rowCount
            container.columnCount = node.columnCount
        default: break
        }
        if scope.dataTable {
            container.rowIndex = node.rowIndex ?? scope.tableRow
            container.columnIndex = node.columnIndex
        }
        items[key] = container
        return [key]
    }

    /// A folded outline cell: its children take its place, its triangle is dropped (5.1 item 1).
    private mutating func buildFoldedCell(_ id: AccessibilityNodeID, _ cell: AccessibilityNode, _ scope: Scope,
                                          _ triangles: inout [AccessibilityNodeID]) -> [TouchAccessibilityKey] {
        guard visited.insert(id).inserted else { return [] }
        var keys: [TouchAccessibilityKey] = []
        for child in cell.children {
            if tree.nodes[child]?.role == .disclosureTriangle {
                visited.insert(child)
                triangles.append(child)
            } else {
                keys += build(child, scope)
            }
        }
        folded[id] = keys
        return keys
    }

    /// 5.1 item 4: two button children become `<label>, Decrement` then `<label>, Increment`; nil when it has no such pair.
    private mutating func buildStepper(_ node: AccessibilityNode, _ id: AccessibilityNodeID, _ scope: Scope) -> [TouchAccessibilityKey]? {
        let buttons = node.children.filter { tree.nodes[$0]?.role == .button }
        guard buttons.count == 2 else { return nil }
        let halves: [(AccessibilityNodeID, String, AccessibilityActions, AccessibilityRequest)] = [
            (buttons[1], TouchAccessibilityWords.decrement, .decrement, .decrement(id)),
            (buttons[0], TouchAccessibilityWords.increment, .increment, .increment(id))
        ]
        var keys: [TouchAccessibilityKey] = []
        for (button, word, action, request) in halves {
            visited.insert(button)
            var item = TouchAccessibilityItem()
            item.isElement = true
            item.container = .none
            item.label = [node.label, word].compactMap { $0 }.joined(separator: ", ")
            item.value = node.value.map(TouchAccessibilityValue.text)
            item.identifier = tree.nodes[button]?.identifier
            item.traits = .button
            let usable = node.isEnabled && node.actions.contains(action)
            item.activation = usable ? request : nil
            if !usable { item.traits.insert(.notEnabled) }
            if let row = scope.row { applyRow(&item, row, own: false) }
            if !usable { item.activation = nil }
            let key = TouchAccessibilityKey(button)
            items[key] = item
            keys.append(key)
        }
        var container = TouchAccessibilityItem()
        container.children = keys
        items[TouchAccessibilityKey(id)] = container
        return [TouchAccessibilityKey(id)]
    }

    // MARK: elements

    private static func isHidden(role: AccessibilityRole) -> Bool {
        switch role {
        case .group, .row, .cell, .table, .menu, .popover, .sheet, .alert, .radioGroup: true
        case .button, .staticText, .image, .textField, .secureTextField, .textArea, .checkBox, .radioButton, .slider,
             .incrementor, .heading, .link, .menuItem, .menuItemCheckBox, .menuButton, .popUpButton, .progressIndicator,
             .busyIndicator, .colorWell, .disclosureTriangle, .splitter, .columnHeader: false
        }
    }

    private func saysOrDoes(_ node: AccessibilityNode) -> Bool {
        node.label != nil || node.value != nil || node.hint != nil || node.identifier != nil || !node.actions.isEmpty
            || !node.customActions.isEmpty || node.isFocusable || node.isSelectable
    }

    private func isText(_ role: AccessibilityRole) -> Bool {
        role == .textField || role == .secureTextField || role == .textArea
    }

    /// The element for a leaf, or for a container's self facet. `own`: the node is the row whose scope this is.
    private func element(_ node: AccessibilityNode, _ id: AccessibilityNodeID, _ scope: Scope, own: Bool) -> TouchAccessibilityItem {
        var item = TouchAccessibilityItem()
        item.isElement = true
        item.container = .none
        item.hint = node.hint
        item.identifier = node.identifier
        item.label = node.label
        item.value = node.value.map(TouchAccessibilityValue.text)
        describe(node, into: &item)
        if node.isSelected { item.traits.insert(.selected) }
        if node.actions.contains(.press) {
            item.activation = .press(id)
        } else if isText(node.role) || node.isFocusable {
            item.activation = .focus(id)
        }
        if node.actions.contains(.increment) { item.increment = .increment(id) }
        if node.actions.contains(.decrement) { item.decrement = .decrement(id) }
        if item.increment != nil || item.decrement != nil || node.role == .slider || node.role == .splitter {
            item.traits.insert(.adjustable)
        }
        // SwiftUI lists the last declared first (spec 2.3); the request keeps the declared index.
        item.customActions = node.customActions.enumerated().map {
            TouchAccessibilityAction(name: $0.element, request: .customAction(id, $0.offset))
        }.reversed()
        if node.actions.contains(.showMenu) {
            if item.activation == nil {
                item.activation = .showMenu(id)
            } else {
                item.customActions.append(.init(name: TouchAccessibilityWords.showMenu, request: .showMenu(id)))
            }
        }
        if node.actions.contains(.press),
           item.traits.isDisjoint(with: [.button, .link, .staticText, .image, .textEntry, .adjustable]) {
            item.traits.insert(.button)
        }
        if scope.dataTable {
            item.rowIndex = node.rowIndex ?? scope.tableRow
            item.columnIndex = node.columnIndex
        }
        if let row = scope.row { applyRow(&item, row, own: own) }
        if !node.isEnabled || (scope.row?.disabled ?? false) { disable(&item) }
        return item
    }

    /// Label, value, traits and expanded state by role (5.2). No `default`: a new role must be placed.
    private func describe(_ node: AccessibilityNode, into item: inout TouchAccessibilityItem) {
        let on = node.value == "1"
        switch node.role {
        case .staticText:
            item.traits = .staticText
            if node.label == nil { item.label = node.value; item.value = nil }
        case .heading:
            item.traits = [.header, .staticText]
            if node.label == nil { item.label = node.value; item.value = nil }
        case .link:
            item.traits = .link
            if node.label == nil { item.label = node.value; item.value = nil }
        case .button, .menuButton:
            item.traits = .button
        case .image:
            item.traits = .image
        case .checkBox:
            item.traits = [.button, .toggleButton]
        case .radioButton:
            item.traits = .button
            item.value = nil
            if on { item.traits.insert(.selected) }
        case .menuItem:
            item.traits = .button
        case .menuItemCheckBox:
            item.traits = .button
            item.value = nil
            if on { item.traits.insert(.selected) }
        case .slider, .splitter:
            item.traits = .adjustable
        case .textField:
            item.traits = .textEntry
        case .secureTextField:
            item.traits = [.textEntry, .secureTextEntry]
            item.value = node.value.map { .text(String(repeating: TouchAccessibilityWords.secureCharacter, count: $0.count)) }
        case .textArea:
            item.traits = [.textEntry, .textArea]
        case .popUpButton:
            item.traits = .button
            let text = [node.label, node.value].compactMap { $0 }
            item.label = text.isEmpty ? nil : text.joined(separator: ", ")
            item.value = nil
        case .colorWell:
            item.traits = .button
            if let value = node.value, let color = Self.color(value) { item.value = color }
        case .disclosureTriangle:
            item.traits = .button
            item.value = nil
            item.isExpanded = node.value.map { $0 == "1" }
        case .progressIndicator:
            item.traits = .updatesFrequently
            if let text = node.value, let fraction = Double(text) { item.value = .percent(fraction) }
        case .busyIndicator:
            item.traits = .updatesFrequently
            item.value = .text("1")
        case .columnHeader:
            item.traits = node.actions.contains(.press) ? [.button, .header] : .header
            switch node.sortDirection {
            case .ascending: item.value = .text(TouchAccessibilityWords.ascending)
            case .descending: item.value = .text(TouchAccessibilityWords.descending)
            case nil: break
            }
        case .incrementor:
            item.traits = .adjustable
        case .group, .row, .cell, .table, .menu, .popover, .sheet, .alert, .radioGroup:
            break
        }
    }

    private static func color(_ text: String) -> TouchAccessibilityValue? {
        let parts = text.split(separator: " ")
        guard parts.count == 5, parts[0] == "rgb" else { return nil }
        let numbers = parts.dropFirst().compactMap { Double($0) }
        guard numbers.count == 4 else { return nil }
        return .color(red: numbers[0], green: numbers[1], blue: numbers[2], opacity: numbers[3])
    }

    /// The element a container contributes first for its own press or text (5.1 item 3); nil when it has none.
    private func selfElement(_ node: AccessibilityNode, _ id: AccessibilityNodeID, _ scope: Scope) -> TouchAccessibilityItem? {
        switch node.role {
        case .alert:
            guard node.label != nil || node.value != nil else { return nil }
            var item = TouchAccessibilityItem()
            item.isElement = true
            item.container = .none
            item.traits = .staticText
            item.label = node.label ?? node.value
            item.value = node.label == nil ? nil : node.value.map(TouchAccessibilityValue.text)
            item.identifier = node.identifier
            return item
        case .row where !scope.dataTable:
            // A list row's content carries its press, selection and actions (5.3); an element of its own read it twice.
            return nil
        case .group, .row, .cell:
            guard node.actions.contains(.press) else { return nil }
        case .table, .menu, .popover, .sheet, .radioGroup:
            return nil
        case .button, .staticText, .image, .textField, .secureTextField, .textArea, .checkBox, .radioButton, .slider,
             .incrementor, .heading, .link, .menuItem, .menuItemCheckBox, .menuButton, .popUpButton, .progressIndicator,
             .busyIndicator, .colorWell, .disclosureTriangle, .splitter, .columnHeader:
            break
        }
        var item = element(node, id, scope, own: node.role == .row)
        if item.label == nil, item.value == nil { item.label = joinedTexts(of: node) }
        let hasRequest = item.activation != nil || item.increment != nil || item.decrement != nil || !item.customActions.isEmpty
        return item.label == nil && item.value == nil && !hasRequest ? nil : item
    }

    // MARK: rows

    private func rowScope(_ node: AccessibilityNode, _ id: AccessibilityNodeID, dataTable: Bool) -> TouchRowScope {
        var press: AccessibilityRequest?
        var isExpansion = false
        if node.actions.contains(.press) {
            press = .press(id)
        } else if node.isSelectable {
            press = .select(id)
        } else if node.actions.contains(.expand) {
            press = .expand(id)
            isExpansion = true
        } else if node.actions.contains(.collapse) {
            press = .collapse(id)
            isExpansion = true
        }
        if dataTable {
            return TouchRowScope(selected: false, disabled: false, press: press, pressIsExpansion: isExpansion,
                                 actions: [], extraAction: nil, expanded: nil)
        }
        var extra: TouchAccessibilityAction?
        if press != nil, !isExpansion {
            if node.actions.contains(.expand) {
                extra = .init(name: TouchAccessibilityWords.expand, request: .expand(id))
            } else if node.actions.contains(.collapse) {
                extra = .init(name: TouchAccessibilityWords.collapse, request: .collapse(id))
            }
        }
        let declared = node.customActions.enumerated().map {
            TouchAccessibilityAction(name: $0.element, request: .customAction(id, $0.offset))
        }.reversed() as [TouchAccessibilityAction]
        return TouchRowScope(selected: node.isSelected, disabled: !node.isEnabled, press: press, pressIsExpansion: isExpansion,
                             actions: declared, extraAction: extra, expanded: node.isExpanded, isOutline: node.outlineLevel != nil)
    }

    /// 5.3. `own`: the element is the row itself, which has its own selection and actions already.
    private func applyRow(_ item: inout TouchAccessibilityItem, _ row: TouchRowScope, own: Bool) {
        if !own {
            if row.selected { item.traits.insert(.selected) }
            if row.disabled { item.traits.insert(.notEnabled) }
            item.customActions += row.actions
        }
        if let extra = row.extraAction { item.customActions.append(extra) }
        if item.activation == nil, let press = row.press {
            item.activation = press
            if row.pressIsExpansion { item.traits.insert(.button) }
        }
        if !row.expandedTaken, let expanded = row.expanded {
            item.isExpanded = expanded
            if row.isOutline { item.traits.formUnion([.button, .header]) }   // SwiftUI: button and header (spec 2.3)
            row.expandedTaken = true
        }
    }

    private func disable(_ item: inout TouchAccessibilityItem) {
        item.traits.insert(.notEnabled)
        item.activation = nil
        item.increment = nil
        item.decrement = nil
        item.customActions = []
    }

    // MARK: helpers

    private func hasActionableDescendant(_ node: AccessibilityNode) -> Bool {
        var pending = node.children
        var seen: Set<AccessibilityNodeID> = []
        while let id = pending.popLast() {
            guard seen.insert(id).inserted, let child = tree.nodes[id] else { continue }
            if !child.actions.isEmpty || child.isFocusable { return true }
            pending += child.children
        }
        return false
    }

    /// The labels of the non-interactive texts under `node`, in order, joined by `, `.
    private func joinedTexts(of node: AccessibilityNode) -> String? {
        var texts: [String] = []
        var seen: Set<AccessibilityNodeID> = []
        func walk(_ ids: [AccessibilityNodeID]) {
            for id in ids {
                guard seen.insert(id).inserted, let child = tree.nodes[id] else { continue }
                if child.actions.contains(.press) || child.isFocusable { continue }
                if child.role == .staticText || child.role == .heading, let text = child.label ?? child.value, !text.isEmpty {
                    texts.append(text)
                }
                walk(child.children)
            }
        }
        walk(node.children)
        return texts.isEmpty ? nil : texts.joined(separator: ", ")
    }
}
