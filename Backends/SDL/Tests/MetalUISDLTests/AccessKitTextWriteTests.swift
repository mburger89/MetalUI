import Testing
import MetalUICore
import MetalUIPlatform
@testable import MetalUISDL
import CAccessKit

// An editable field's writes (ruling `AB-AI`): a node with `.setText` offers AccessKit's `SET_VALUE`, and with a published
// selection `REPLACE_SELECTED_TEXT`; each carries a string as action data, copied out of the request. `SET_TEXT_SELECTION`
// is not offered (its positions name text runs). Each assertion reads the `accesskit_node` AccessKit is handed.

private func nid(_ name: String) -> AccessibilityNodeID { AccessibilityNodeID(name) }

private func supports(_ node: AccessKitSnapshot.Node, _ action: some BinaryInteger) -> Bool {
    let c = AccessKitAdapter.cNode(node)
    defer { accesskit_node_free(c) }
    return accesskit_node_supports_action(c, accesskit_action(truncatingIfNeeded: action))
}

/// **Mutations:** `.setText` unmapped; `REPLACE_SELECTED_TEXT` offered without a selection.
@Test func anEditableFieldOffersItsTextWrites() throws {
    var nodes: [AccessibilityNodeID: AccessibilityNode] = [:]
    nodes[nid("editor")] = AccessibilityNode(role: .textArea, value: "ab", actions: [.setText],
                                             textSelection: AccessibilityTextSelection(range: 2..<2))
    nodes[nid("field")] = AccessibilityNode(role: .textField, value: "ab", actions: [.setText])
    nodes[nid("off")] = AccessibilityNode(role: .textField, value: "ab", isEnabled: false)
    let tree = AccessibilityTree(roots: [nid("editor"), nid("field"), nid("off")], nodes: nodes, geometry: [:], focused: nil)
    let ids = AccessKitIDs()
    let snapshot = AccessKitSnapshot.translate(tree, title: "", scale: 1, ids: ids)
    let by = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0) })
    for (name, value, replace) in [("editor", true, true), ("field", true, false), ("off", false, false)] {
        let node = try #require(by[ids.number(for: nid(name))])
        #expect(supports(node, ACCESSKIT_ACTION_SET_VALUE.rawValue) == value, "\(name): SET_VALUE")
        #expect(supports(node, ACCESSKIT_ACTION_REPLACE_SELECTED_TEXT.rawValue) == replace, "\(name): REPLACE")
        #expect(!supports(node, ACCESSKIT_ACTION_SET_TEXT_SELECTION.rawValue), "\(name): no SET_TEXT_SELECTION")
    }
}

/// **Mutations:** the string not copied or mapped to the other request; a request with no data accepted.
@Test func accessKitStringActionsMeanTheWindowsTextRequests() throws {
    let ids = AccessKitIDs()
    let number = ids.number(for: nid("field"))
    for (action, expected) in [
        (ACCESSKIT_ACTION_SET_VALUE, MetalUIPlatform.AccessibilityRequest.setText(nid("field"), "héllo\n👍")),
        (ACCESSKIT_ACTION_REPLACE_SELECTED_TEXT, .replaceSelectedText(nid("field"), "héllo\n👍"))
    ] {
        var raw = accesskit_action_request()
        raw.action = accesskit_action(action.rawValue)
        raw.target_node = number
        #expect(AccessKitAdapter.queued(from: raw) == nil, "no data, no action")
        raw.data.has_value = true
        raw.data.value.tag = ACCESSKIT_ACTION_DATA_VALUE
        raw.data.value.value = nil
        #expect(AccessKitAdapter.queued(from: raw) == nil, "no string, no action")
        // The buffer is freed before the request is read, as AccessKit frees it: the text must be a copy.
        var bytes = Array("héllo\n👍".utf8CString)
        let queued = bytes.withUnsafeMutableBufferPointer { buffer -> AccessKitAdapter.Queued? in
            raw.data.value.value = buffer.baseAddress
            let queued = AccessKitAdapter.queued(from: raw)
            buffer.update(repeating: 0)
            return queued
        }
        #expect(AccessKitSnapshot.request(for: try #require(queued), ids: ids) == expected)
    }
}
