import MetalUIPlatform

// iOS stage 2, Task 11 (`UT-J`, record 507): selection across fields. Task 1 holds the types and entries the hooks call, each
// answering "not mine", and the environment key a joined member's modifier writes; the bodies are Task 11's.

/// One field that belongs to a joined selection, as its prepaint recorded it on its target (Task 11 adds what the container needs).
struct JoinedMember {
    var id: AnyHashable
}

/// The members the last frame produced, in order, type-erased (Task 11). Hosted by `StateTable.joinedText`, made by
/// `joinedTextSelection(_:source:)`; `nil` on a window with none.
@MainActor final class JoinedTextRegistry {}

/// Written by `joinedTextField(_:)` (Task 11): the id this field has in the joined selection above it.
struct JoinedTextMemberKey: EnvironmentKey { static var defaultValue: AnyHashable? { nil } }

extension EnvironmentValues {
    var joinedTextMemberID: AnyHashable? {
        get { self[JoinedTextMemberKey.self] }
        set { self[JoinedTextMemberKey.self] = newValue }
    }
}

/// The member record of the field whose environment is `environment`, or `nil` when it is in no joined selection.
func joinedMember(in environment: EnvironmentValues) -> JoinedMember? {
    environment.joinedTextMemberID.map { JoinedMember(id: $0) }
}

extension Window {
    /// A pointer event of a joined selection (H7): a press, a drag across members, Shift-click. `false` until Task 11.
    func dispatchJoinedPointer(_ event: InputEvent) -> Bool {
        guard stateTable.joinedText != nil else { return false }
        return false
    }

    /// A key of a joined selection (H8): arrows across members, ⌘A, spanning edits. `false` until Task 11.
    func dispatchJoinedKey(_ event: InputEvent) -> Bool {
        guard stateTable.joinedText != nil else { return false }
        return false
    }

    /// Writes the focused member's selection to the joined binding (H11).
    func publishJoinedSelection() {
        guard stateTable.joinedText != nil else { return }
    }

    /// After each frame (H4): moves the focus to where the joined binding says.
    func settleJoinedFocus() {
        guard stateTable.joinedText != nil else { return }
    }
}
