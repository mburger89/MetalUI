// Compiled only under the `AccessKit` trait (ruling PX-H item 2): without it
// SDLPlatform has no screen-reader bridge.
#if AccessKit
import CAccessKit
import Foundation
import MetalUIPlatform
import SDLBridge

/// One window's AccessKit adapter (ruling AX-C): AT-SPI on Linux, UI
/// Automation on Windows, NSAccessibility on macOS, all from the same
/// ``AccessKitSnapshot``.
///
/// AccessKit asks for the tree when a screen reader appears and sends
/// actions back — on Linux from its own thread. So the snapshot and the
/// queue of actions sit behind a lock, the callbacks only read the one and
/// append to the other, and the main thread drains the queue in
/// ``SDLPlatform/pumpEvents()`` (woken through `mui_wake_for_accessibility`).
final class AccessKitAdapter: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: AccessKitSnapshot
    private var queued: [Queued] = []
    private let windowID: UInt32
    private var adapter: OpaquePointer?

    enum Queued: Equatable {
        case activate
        case action(AccessKitSnapshot.Action, UInt64)
        /// A custom action on a node, with its index (`IX-AD`).
        case customAction(UInt64, Int)
        /// A `SET_VALUE` on a node, with its numeric value (`HS-K`).
        case setValue(UInt64, Double)
        /// A `SET_VALUE` on a node, with a string (`AB-AI`).
        case setText(UInt64, String)
        /// A `REPLACE_SELECTED_TEXT` on a node, with its text (`AB-AI`).
        case replaceSelectedText(UInt64, String)
    }

    /// `nativeWindow` is `mui_window_native_handle`'s answer — required on
    /// macOS and Windows, ignored on Linux (AT-SPI needs no window handle).
    init(windowID: UInt32, title: String, nativeWindow: UnsafeMutableRawPointer?) {
        self.windowID = windowID
        snapshot = .empty(title: title)
        let me = Unmanaged.passUnretained(self).toOpaque()
        #if os(Linux)
        adapter = accesskit_unix_adapter_new(Self.activation, me, Self.action, me, Self.deactivation, me)
        #elseif os(macOS)
        if let nativeWindow {
            Self.installFocusForwarder
            adapter = accesskit_macos_subclassing_adapter_for_window(nativeWindow, Self.activation, me,
                                                                     Self.action, me)
        }
        #elseif os(Windows)
        if let nativeWindow {
            adapter = accesskit_windows_subclassing_adapter_new(HWND(OpaquePointer(nativeWindow)), Self.activation, me,
                                                                Self.action, me)
        }
        #endif
    }

    deinit {
        #if os(Linux)
        if let adapter { accesskit_unix_adapter_free(adapter) }
        #elseif os(macOS)
        if let adapter { accesskit_macos_subclassing_adapter_free(adapter) }
        #elseif os(Windows)
        if let adapter { accesskit_windows_subclassing_adapter_free(adapter) }
        #endif
    }

    /// Whether the platform's adapter exists — false on macOS or Windows when
    /// SDL gave no native window.
    var isConnected: Bool { adapter != nil }

    /// Replaces the tree and, if a screen reader is listening, sends it.
    func publish(_ next: AccessKitSnapshot) {
        lock.lock()
        let changed = snapshot != next
        snapshot = next
        lock.unlock()
        guard changed, let adapter else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        #if os(Linux)
        accesskit_unix_adapter_update_if_active(adapter, Self.factory, me)
        #elseif os(macOS)
        if let events = accesskit_macos_subclassing_adapter_update_if_active(adapter, Self.factory, me) {
            accesskit_macos_queued_events_raise(events)
        }
        #elseif os(Windows)
        if let events = accesskit_windows_subclassing_adapter_update_if_active(adapter, Self.factory, me) {
            accesskit_windows_queued_events_raise(events)
        }
        #endif
    }

    /// The window's frame on screen, in physical pixels — AT-SPI has no
    /// window handle to ask, so Linux is told (`set_root_window_bounds`).
    func setWindowBounds(x: Double, y: Double, width: Double, height: Double) {
        #if os(Linux)
        guard let adapter else { return }
        let rect = accesskit_rect(x0: x, y0: y, x1: x + width, y1: y + height)
        accesskit_unix_adapter_set_root_window_bounds(adapter, rect, rect)
        #endif
    }

    func setFocused(_ focused: Bool) {
        #if os(Linux)
        guard let adapter else { return }
        accesskit_unix_adapter_update_window_focus_state(adapter, focused)
        #endif
    }

    /// Everything the callbacks queued since the last drain, oldest first.
    func drain() -> [Queued] {
        lock.lock()
        defer { lock.unlock() }
        let out = queued
        queued = []
        return out
    }

    /// AccessKit's own rendering of the tree it holds (Linux only) — the one
    /// place a test can read what a screen reader would.
    var debugDescription: String? {
        #if os(Linux)
        guard let adapter, let text = accesskit_unix_adapter_debug(adapter) else { return nil }
        defer { accesskit_string_free(text) }
        return String(cString: text)
        #else
        return nil
        #endif
    }

    // MARK: - Callbacks (any thread)

    func enqueueForTesting(_ item: Queued) { enqueue(item) }

    fileprivate func enqueue(_ item: Queued) {
        lock.lock()
        queued.append(item)
        lock.unlock()
        _ = mui_wake_for_accessibility(windowID)
    }

    fileprivate func currentUpdate() -> OpaquePointer {
        lock.lock()
        let current = snapshot
        lock.unlock()
        return Self.treeUpdate(current)
    }

    /// The adapter AccessKit hands back: the pointer this adapter registered for itself, never nil.
    private static func adapter(_ userdata: UnsafeMutableRawPointer?) -> AccessKitAdapter {
        guard let userdata else { preconditionFailure("AccessKit called back without the adapter it was given") }
        return Unmanaged<AccessKitAdapter>.fromOpaque(userdata).takeUnretainedValue()
    }

    private static let factory: accesskit_tree_update_factory = { userdata in
        adapter(userdata).currentUpdate()
    }

    private static let activation: accesskit_activation_handler_callback = { userdata in
        let me = adapter(userdata)
        me.enqueue(.activate)
        return me.currentUpdate()
    }

    private static let action: accesskit_action_handler_callback = { request, userdata in
        guard let request else { return }
        defer { accesskit_action_request_free(request) }
        let me = adapter(userdata)
        guard let queued = queued(from: request.pointee) else { return }
        me.enqueue(queued)
    }

    /// What an AccessKit action request queues, if MetalUI has an action for
    /// it. Pure, so a test can hand it a request as AccessKit builds one.
    static func queued(from request: accesskit_action_request) -> Queued? {
        guard let action = AccessKitSnapshot.action(request.action) else { return nil }
        // A set-value names the number (`HS-K`) or the string (`AB-AI`) in the action data; one without either names no
        // action at all. The string is copied here: the request frees it.
        if action == .setValue {
            guard request.data.has_value else { return nil }
            if request.data.value.tag == ACCESSKIT_ACTION_DATA_NUMERIC_VALUE {
                return .setValue(request.target_node, request.data.value.numeric_value)
            }
            return string(request).map { .setText(request.target_node, $0) }
        }
        if action == .replaceSelectedText { return string(request).map { .replaceSelectedText(request.target_node, $0) } }
        guard action == .customAction else { return .action(action, request.target_node) }
        // A custom action names its index in the action data (`IX-AD`); one
        // without it names no action at all.
        guard request.data.has_value, request.data.value.tag == ACCESSKIT_ACTION_DATA_CUSTOM_ACTION
        else { return nil }
        return .customAction(request.target_node, Int(request.data.value.custom_action))
    }

    private static func string(_ request: accesskit_action_request) -> String? {
        guard request.data.has_value, request.data.value.tag == ACCESSKIT_ACTION_DATA_VALUE,
              let value = request.data.value.value else { return nil }
        return String(cString: value)
    }

    private static let deactivation: accesskit_deactivation_handler_callback = { _ in }

    #if os(macOS)
    /// SDL's `NSWindow` subclass must forward focus to the adapter's view;
    /// AccessKit patches the class once per process.
    private static let installFocusForwarder: Void = {
        accesskit_macos_add_focus_forwarder_to_window_class("SDL3Window")
    }()
    #endif

    // MARK: - Snapshot → C

    /// A full `accesskit_tree_update` for `snapshot`; ownership passes to
    /// AccessKit.
    static func treeUpdate(_ snapshot: AccessKitSnapshot) -> OpaquePointer {
        guard let update = accesskit_tree_update_with_capacity_and_focus(snapshot.nodes.count, snapshot.focus) else {
            preconditionFailure("AccessKit could not allocate a tree update")
        }
        accesskit_tree_update_set_tree_info(update, accesskit_tree_info_new(AccessKitSnapshot.rootID))
        for node in snapshot.nodes {
            accesskit_tree_update_push_node(update, node.id, cNode(node))
        }
        return update
    }

    /// One snapshot node as an `accesskit_node`; ownership passes to the
    /// caller (the update, or a test that frees it).
    static func cNode(_ node: AccessKitSnapshot.Node) -> OpaquePointer {
        guard let out = accesskit_node_new(role(node.role)) else { preconditionFailure("AccessKit could not allocate a node") }
        if let label = node.label { accesskit_node_set_label(out, label) }
        if let value = node.value { accesskit_node_set_value(out, value) }
        if let (x0, y0, x1, y1) = node.bounds {
            accesskit_node_set_bounds(out, accesskit_rect(x0: x0, y0: y0, x1: x1, y1: y1))
        }
        node.children.withUnsafeBufferPointer {
            accesskit_node_set_children(out, $0.count, $0.baseAddress)
        }
        for action in node.actions.sorted(by: { code($0) < code($1) }) {
            accesskit_node_add_action(out, code(action))
        }
        if node.isDisabled { accesskit_node_set_disabled(out) }
        if let selected = node.selectedState { accesskit_node_set_selected(out, selected) }
        if let toggled = node.toggled {
            accesskit_node_set_toggled(out, accesskit_toggled(
                toggled ? ACCESSKIT_TOGGLED_TRUE.rawValue : ACCESSKIT_TOGGLED_FALSE.rawValue))
        }
        if let number = node.numericValue { accesskit_node_set_numeric_value(out, number) }
        if node.numericRange {   // LK-G: a determinate progress indicator's 0…1
            accesskit_node_set_min_numeric_value(out, 0)
            accesskit_node_set_max_numeric_value(out, 1)
        }
        if let range = node.range {   // HS-K: a split divider's 0...(its pair's total)
            accesskit_node_set_min_numeric_value(out, range.lowerBound)
            accesskit_node_set_max_numeric_value(out, range.upperBound)
        }
        if let orientation = node.orientation {
            accesskit_node_set_orientation(out, UInt8(orientation == .vertical ? ACCESSKIT_ORIENTATION_VERTICAL.rawValue
                                                                              : ACCESSKIT_ORIENTATION_HORIZONTAL.rawValue))
        }
        if let rowCount = node.rowCount { accesskit_node_set_row_count(out, rowCount) }
        if let rowIndex = node.rowIndex { accesskit_node_set_row_index(out, rowIndex) }
        if let columnCount = node.columnCount { accesskit_node_set_column_count(out, columnCount) }   // `TBL-T`
        if let columnIndex = node.columnIndex { accesskit_node_set_column_index(out, columnIndex) }
        if let direction = node.sortDirection {
            accesskit_node_set_sort_direction(out, UInt8((direction == .ascending ? ACCESSKIT_SORT_DIRECTION_ASCENDING
                                                                                  : ACCESSKIT_SORT_DIRECTION_DESCENDING).rawValue))
        }
        if let level = node.level { accesskit_node_set_level(out, level) }          // `OG-F`: a tree item's level
        if let expanded = node.expanded { accesskit_node_set_expanded(out, expanded) }   // and a group row's state
        if let hint = node.hint { accesskit_node_set_description(out, hint) }
        if let authorID = node.authorID { accesskit_node_set_author_id(out, authorID) }
        if node.hasPopupMenu {
            accesskit_node_set_has_popup(out, accesskit_has_popup(UInt8(ACCESSKIT_HAS_POPUP_MENU.rawValue)))
        }
        for (index, name) in node.customActions.enumerated() {
            guard let action = accesskit_custom_action_new(Int32(index)) else {
                preconditionFailure("AccessKit could not allocate a custom action")
            }
            accesskit_custom_action_set_description(action, name)
            accesskit_node_push_custom_action(out, action)   // takes ownership
        }
        return out
    }

    static func role(_ role: AccessKitSnapshot.Role) -> UInt8 {
        let value = switch role {
        case .window: ACCESSKIT_ROLE_WINDOW.rawValue
        case .genericContainer: ACCESSKIT_ROLE_GENERIC_CONTAINER.rawValue
        case .button: ACCESSKIT_ROLE_BUTTON.rawValue
        case .label: ACCESSKIT_ROLE_LABEL.rawValue
        case .image: ACCESSKIT_ROLE_IMAGE.rawValue
        case .table: ACCESSKIT_ROLE_TABLE.rawValue
        case .row: ACCESSKIT_ROLE_ROW.rawValue
        case .textInput: ACCESSKIT_ROLE_TEXT_INPUT.rawValue
        case .passwordInput: ACCESSKIT_ROLE_PASSWORD_INPUT.rawValue
        case .multilineTextInput: ACCESSKIT_ROLE_MULTILINE_TEXT_INPUT.rawValue
        case .checkBox: ACCESSKIT_ROLE_CHECK_BOX.rawValue
        case .radioButton: ACCESSKIT_ROLE_RADIO_BUTTON.rawValue
        case .radioGroup: ACCESSKIT_ROLE_RADIO_GROUP.rawValue
        case .slider: ACCESSKIT_ROLE_SLIDER.rawValue
        case .spinButton: ACCESSKIT_ROLE_SPIN_BUTTON.rawValue
        case .heading: ACCESSKIT_ROLE_HEADING.rawValue
        case .link: ACCESSKIT_ROLE_LINK.rawValue
        case .menu: ACCESSKIT_ROLE_MENU.rawValue
        case .menuItem: ACCESSKIT_ROLE_MENU_ITEM.rawValue
        case .menuItemCheckBox: ACCESSKIT_ROLE_MENU_ITEM_CHECK_BOX.rawValue
        case .dialog: ACCESSKIT_ROLE_DIALOG.rawValue
        case .comboBox: ACCESSKIT_ROLE_COMBO_BOX.rawValue
        case .alertDialog: ACCESSKIT_ROLE_ALERT_DIALOG.rawValue
        case .progressIndicator: ACCESSKIT_ROLE_PROGRESS_INDICATOR.rawValue
        case .colorWell: ACCESSKIT_ROLE_COLOR_WELL.rawValue
        case .tree: ACCESSKIT_ROLE_TREE.rawValue
        case .treeItem: ACCESSKIT_ROLE_TREE_ITEM.rawValue
        case .cell: ACCESSKIT_ROLE_CELL.rawValue
        case .splitter: ACCESSKIT_ROLE_SPLITTER.rawValue
        case .columnHeader: ACCESSKIT_ROLE_COLUMN_HEADER.rawValue
        }
        return UInt8(value)
    }

    static func code(_ action: AccessKitSnapshot.Action) -> UInt8 {
        let value = switch action {
        case .click: ACCESSKIT_ACTION_CLICK.rawValue
        case .focus: ACCESSKIT_ACTION_FOCUS.rawValue
        case .increment: ACCESSKIT_ACTION_INCREMENT.rawValue
        case .decrement: ACCESSKIT_ACTION_DECREMENT.rawValue
        case .customAction: ACCESSKIT_ACTION_CUSTOM_ACTION.rawValue
        case .showContextMenu: ACCESSKIT_ACTION_SHOW_CONTEXT_MENU.rawValue
        case .expand: ACCESSKIT_ACTION_EXPAND.rawValue
        case .collapse: ACCESSKIT_ACTION_COLLAPSE.rawValue
        case .setValue: ACCESSKIT_ACTION_SET_VALUE.rawValue
        case .replaceSelectedText: ACCESSKIT_ACTION_REPLACE_SELECTED_TEXT.rawValue
        }
        return UInt8(value)
    }
}

extension AccessKitSnapshot {
    /// The snapshot action an AccessKit action code means, if MetalUI has one.
    static func action(_ code: UInt8) -> Action? {
        [Action.click, .focus, .increment, .decrement, .customAction, .showContextMenu, .expand, .collapse,
         .setValue, .replaceSelectedText]
            .first { AccessKitAdapter.code($0) == code }
    }
}
#endif
