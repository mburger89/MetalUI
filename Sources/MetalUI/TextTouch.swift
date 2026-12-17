import MetalUIPlatform

// iOS stage 2, Task 7 (`UT-E`, record 507): touch in text. Task 1 holds the entries the hooks call, each answering "not mine", and
// the state box `TextInputRuntime` carries; the bodies are Task 7's.

/// What a touch on hosted text keeps between events (Task 7).
struct TextTouchState {}

extension Window {
    /// Whether a touch press on `target` belongs to the host: the press neither focuses nor moves the caret (H5). `false` until Task 7.
    func textHostOwnsPress(_ mouse: MouseEvent, on id: GlobalElementID, target: TextInputTarget) -> Bool {
        guard stateTable.textInput != nil else { return false }
        return false
    }

    /// Whether a drag started on hosted text belongs to the host (H6). `false` until Task 7.
    func textHostOwnsDrag() -> Bool {
        guard stateTable.textInput != nil else { return false }
        return false
    }

    /// A text scroll's coast, at each tick (H2).
    func advanceTextTouch(to time: Double) {
        guard stateTable.textInput != nil else { return }
    }
}
