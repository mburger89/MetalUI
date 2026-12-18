#if canImport(UIKit)
import UIKit
import MetalUIPlatform

/// One accessibility element of the window: a node or a container's self element (`UV-C`). It stores no data: every property
/// reads the bridge's current map and geometry, so the object stays valid across publishes and VoiceOver's cursor holds still.
@MainActor
class UIKitAccessibilityElement: UIAccessibilityElement {
    let key: TouchAccessibilityKey
    weak var bridge: UIKitAccessibilityBridge?
    private(set) var isDetached = false

    /// Overrides the locale a percent value is formatted in; a test's seam.
    static var localeOverride: Locale?

    /// `UIAccessibilityTraitIsEditing` (0x200000), which UIKit's own fields carry while they have the keyboard; the Swift overlay has no name for it.
    static let isEditingTrait = UIAccessibilityTraits(rawValue: 0x0020_0000)

    enum TextKind { case field, secureField, view }

    /// The system's own traits for a text kind, asked of a fresh `UITextField` or `UITextView`. UIKit returns `[]` for them until
    /// an accessibility client has loaded its accessibility support, so a first read before that (XCUITest, Voice Control) must not
    /// stay the answer: only a non-empty answer is kept (Task 6, note 1). A test replaces `systemTextTraits`.
    static var systemTextTraits: (TextKind) -> UIAccessibilityTraits = { kind in
        switch kind {
        case .field: return UITextField().accessibilityTraits
        case .secureField:
            let field = UITextField()
            field.isSecureTextEntry = true
            return field.accessibilityTraits
        case .view: return UITextView().accessibilityTraits
        }
    }
    private static var keptTextTraits: [TextKind: UIAccessibilityTraits] = [:]
    /// Forgets what was kept, so a test starts from nothing.
    static func forgetKeptTextTraits() { keptTextTraits = [:] }

    /// What an element says for a text kind: the kept answer, else a fresh one, kept when it is not empty. A test replaces it.
    static var textTraits: (TextKind) -> UIAccessibilityTraits = { kind in
        if let kept = UIKitAccessibilityElement.keptTextTraits[kind] { return kept }
        let asked = UIKitAccessibilityElement.systemTextTraits(kind)
        UIKitAccessibilityTrace.log("TEXTTRAITS \(kind) \(asked.rawValue)")
        if !asked.isEmpty { UIKitAccessibilityElement.keptTextTraits[kind] = asked }
        return asked
    }

    init(key: TouchAccessibilityKey, bridge: UIKitAccessibilityBridge) {
        self.key = key
        self.bridge = bridge
        super.init(accessibilityContainer: bridge.hostView as Any)
    }

    /// The class for the item's shape: a data table or one of its cells and headers needs its protocol.
    static func make(key: TouchAccessibilityKey, bridge: UIKitAccessibilityBridge) -> UIKitAccessibilityElement {
        if let item = bridge.map.item(key) {
            if item.rowCount != nil || item.columnCount != nil { return UIKitAccessibilityTableElement(key: key, bridge: bridge) }
            if item.rowIndex != nil || item.columnIndex != nil { return UIKitAccessibilityCellElement(key: key, bridge: bridge) }
            if item.traits.contains(.textArea) { return UIKitAccessibilityTextAreaElement(key: key, bridge: bridge) }
        }
        return UIKitAccessibilityElement(key: key, bridge: bridge)
    }

    /// The node left the tree: the object stays valid for whoever holds it and answers nothing (`UV-C`).
    func detach() { isDetached = true }

    var item: TouchAccessibilityItem? {
        guard !isDetached, let bridge else { return nil }
        return bridge.map.item(key)
    }

    private var isEnabled: Bool { !(item?.traits.contains(.notEnabled) ?? true) }

    // MARK: Identity and tree

    override var isAccessibilityElement: Bool {
        get { item?.isElement ?? false }
        set {}
    }

    override var accessibilityContainer: AnyObject? {
        get {
            guard !isDetached, let bridge else { return nil }
            if let parent = bridge.map.parent(of: key) ?? (key.facet == .itself ? TouchAccessibilityKey(key.id) : nil) {
                return bridge.element(for: parent)
            }
            return bridge.hostView
        }
        set {}
    }

    /// The container's children in order, the self element first (a hand-made map may leave it out of `children`).
    func childKeys() -> [TouchAccessibilityKey] {
        guard let item, let bridge, !item.isElement else { return [] }
        let itself = TouchAccessibilityKey(key.id, .itself)
        if key.facet == .node, !item.children.contains(itself), bridge.map.item(itself)?.isElement == true {
            return [itself] + item.children
        }
        return item.children
    }

    override var accessibilityElements: [Any]? {
        get {
            guard let bridge, item?.isElement == false else { return nil }
            return childKeys().map { bridge.object(for: $0) }
        }
        set {}
    }

    override var automationElements: [Any]? {
        get { accessibilityElements }
        set {}
    }

    override func accessibilityElementCount() -> Int { childKeys().count }

    override func accessibilityElement(at index: Int) -> Any? {
        let keys = childKeys()
        guard let bridge, keys.indices.contains(index) else { return nil }
        return bridge.object(for: keys[index])
    }

    override func index(ofAccessibilityElement element: Any) -> Int {
        guard let bridge, let key = bridge.key(of: element) else { return NSNotFound }
        return childKeys().firstIndex(of: key) ?? NSNotFound
    }

    override var accessibilityContainerType: UIAccessibilityContainerType {
        get {
            switch item?.container {
            case .semanticGroup: return .semanticGroup
            case .dataTable: return .dataTable
            case .some(.none), nil: return .none
            }
        }
        set {}
    }

    override var accessibilityViewIsModal: Bool {
        get { item?.isModal ?? false }
        set {}
    }

    // MARK: Text

    override var accessibilityLabel: String? {
        get { item?.label }
        set {}
    }

    override var accessibilityValue: String? {
        get {
            switch item?.value {
            case .text(let text): return text
            case .percent(let fraction):
                let formatter = NumberFormatter()
                formatter.numberStyle = .percent
                formatter.locale = Self.localeOverride ?? .autoupdatingCurrent
                return formatter.string(from: NSNumber(value: fraction))
            case .color(let red, let green, let blue, let opacity):
                return UIColor(red: red, green: green, blue: blue, alpha: opacity).accessibilityName
            case nil: return nil
            }
        }
        set {}
    }

    override var accessibilityHint: String? {
        get { item?.hint }
        set {}
    }

    override var accessibilityIdentifier: String? {
        get { item?.identifier }
        set {}
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get {
            guard let traits = item?.traits else { return [] }
            var result: UIAccessibilityTraits = []
            if traits.contains(.button) { result.insert(.button) }
            if traits.contains(.link) { result.insert(.link) }
            if traits.contains(.header) { result.insert(.header) }
            if traits.contains(.image) { result.insert(.image) }
            if traits.contains(.selected) { result.insert(.selected) }
            if traits.contains(.staticText) { result.insert(.staticText) }
            if traits.contains(.notEnabled) { result.insert(.notEnabled) }
            if traits.contains(.updatesFrequently) { result.insert(.updatesFrequently) }
            if traits.contains(.adjustable) { result.insert(.adjustable) }
            if traits.contains(.toggleButton) { result.insert(.toggleButton) }
            if traits.contains(.secureTextEntry) {
                result.formUnion(Self.textTraits(.secureField))
            } else if traits.contains(.textEntry) {
                result.formUnion(Self.textTraits(.field))
            }
            if traits.contains(.textArea) { result.formUnion(Self.textTraits(.view)) }
            // The field that has the keyboard is "editing": XCUITest's `typeText` looks for the element with keyboard focus, and
            // UIKit's own text views say it with this trait (iOS stage 2, Task 13).
            if traits.contains(.textEntry) || traits.contains(.textArea), bridge?.tree.focused == key.id {
                result.insert(Self.isEditingTrait)
            }
            return result
        }
        set {}
    }

    override var accessibilityExpandedStatus: UIAccessibility.ExpandedStatus {
        get {
            guard let expanded = item?.isExpanded else { return .unsupported }
            return expanded ? .expanded : .collapsed
        }
        set {}
    }

    // MARK: Geometry

    /// Converted at the time of the call, so a moved host view is followed (`UV-C`).
    override var accessibilityFrame: CGRect {
        get { isDetached ? .zero : bridge?.screenFrame(of: key) ?? .zero }
        set {}
    }

    override var accessibilityActivationPoint: CGPoint {
        get { isDetached ? .zero : bridge?.activationPoint(of: key) ?? .zero }
        set {}
    }

    override var accessibilityPath: UIBezierPath? {
        get { nil }
        set {}
    }

    // MARK: Requests

    override var accessibilityRespondsToUserInteraction: Bool {
        get {
            guard let item, isEnabled else { return false }
            return item.activation != nil || item.increment != nil || item.decrement != nil || !item.customActions.isEmpty
        }
        set {}
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard let item, isEnabled, !item.customActions.isEmpty else { return nil }
            return item.customActions.map { action in
                UIAccessibilityCustomAction(name: action.name) { [weak self] _ in
                    guard let self, !self.isDetached else { return false }
                    return self.bridge?.send(action.request) ?? false
                }
            }
        }
        set {}
    }

    /// Sends the item's activation and answers the window's answer; `false` lets UIKit simulate a touch at the activation point.
    override func accessibilityActivate() -> Bool {
        guard isEnabled, let request = item?.activation, let bridge else { return false }
        if case .focus(let id) = request { bridge.notifier.clientAskedForFocus(id) }
        let answer = bridge.send(request)
        UIKitAccessibilityTrace.log("ACTIVATE \(accessibilityLabel ?? accessibilityValue ?? "-") -> \(answer)")
        return answer
    }

    override func accessibilityIncrement() {
        guard isEnabled, let request = item?.increment else { return }
        bridge?.send(request)
    }

    override func accessibilityDecrement() {
        guard isEnabled, let request = item?.decrement else { return }
        bridge?.send(request)
    }

    override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
        guard !isDetached else { return false }
        return bridge?.scroll(key, direction) ?? false
    }

    override func accessibilityPerformEscape() -> Bool {
        guard !isDetached else { return false }
        return bridge?.performEscape() ?? false
    }

    /// VoiceOver's cursor arrived: the core brings the element on screen (`UV-D`).
    override func accessibilityElementDidBecomeFocused() {
        guard !isDetached else { return }
        bridge?.reveal(key)
        bridge?.notifier.cursorDidArrive(at: key)
        if UIKitAccessibilityTrace.isOn, let bridge {
            let host = bridge.hostView.map { bridge.convertToScreen($0.bounds, $0) } ?? .zero
            UIKitAccessibilityTrace.log("FOCUS \(key.id.base) label=\(accessibilityLabel ?? accessibilityValue ?? "-") traits=\(accessibilityTraits.rawValue) "
                + "frame=\(UIKitAccessibilityTrace.rect(accessibilityFrame)) window=\(UIKitAccessibilityTrace.rect(host))")
        }
    }
}

/// The element of a data table: counts, and cells and headers of realised rows only (`UV-B`).
final class UIKitAccessibilityTableElement: UIKitAccessibilityElement, UIAccessibilityContainerDataTable {
    func accessibilityRowCount() -> Int { item?.rowCount ?? 0 }
    func accessibilityColumnCount() -> Int { item?.columnCount ?? 0 }

    func accessibilityDataTableCellElement(forRow row: Int, column: Int) -> UIAccessibilityContainerDataTableCell? {
        find { $0.rowIndex == row && $0.columnIndex == column }.first
    }

    /// Column headers carry a column and no row, row headers the reverse.
    func accessibilityHeaderElements(forRow row: Int) -> [UIAccessibilityContainerDataTableCell]? {
        let found = find { $0.traits.contains(.header) && $0.rowIndex == row && $0.columnIndex == nil }
        return found.isEmpty ? nil : found
    }

    func accessibilityHeaderElements(forColumn column: Int) -> [UIAccessibilityContainerDataTableCell]? {
        let found = find { $0.traits.contains(.header) && $0.columnIndex == column && $0.rowIndex == nil }
        return found.isEmpty ? nil : found
    }

    /// The cell elements among the table's descendants that match; unrealised rows are not in the map, so they are not found.
    private func find(_ matches: (TouchAccessibilityItem) -> Bool) -> [UIKitAccessibilityCellElement] {
        guard let bridge else { return [] }
        let map = bridge.map
        var found: [UIKitAccessibilityCellElement] = []
        var pending = childKeys().reversed() as [TouchAccessibilityKey]
        while let next = pending.popLast() {
            guard let item = map.item(next) else { continue }
            if matches(item), let element = bridge.element(for: next) as? UIKitAccessibilityCellElement { found.append(element) }
            pending.append(contentsOf: item.children.reversed())
        }
        return found
    }
}

/// A cell or header of a data table.
final class UIKitAccessibilityCellElement: UIKitAccessibilityElement, UIAccessibilityContainerDataTableCell {
    func accessibilityRowRange() -> NSRange { range(item?.rowIndex) }
    func accessibilityColumnRange() -> NSRange { range(item?.columnIndex) }
    private func range(_ index: Int?) -> NSRange { index.map { NSRange(location: $0, length: 1) } ?? NSRange(location: NSNotFound, length: 0) }
}
#endif
